import AVFoundation

/// Inspect the scheduler's 240 ms packets in 20 ms frames. The original WAV
/// remains authoritative, including quiet speech and the unfinished tail.
struct BreezePauseDetector {
    private var audio = Data()
    private var voiced = 0
    private var quiet = 0
    private var skipping = false

    mutating func accept(_ packet: Data) -> Data? {
        let frameBytes = 320 * MemoryLayout<Float>.size
        var segment: Data?
        packet.withUnsafeBytes { bytes in
            let samples = bytes.bindMemory(to: Float.self)
            for i in stride(from: 0, to: samples.count - 319, by: 320) {
                var energy: Float = 0
                for value in samples[i..<(i + 320)] { energy += value * value }
                if energy > 320 * 0.003 * 0.003 {
                    voiced += 1
                    quiet = 0
                } else {
                    quiet += 1
                }
                if !skipping {
                    audio.append(bytes.bindMemory(to: UInt8.self).baseAddress! + i * 4, count: frameBytes)
                    if voiced == 0, audio.count > frameBytes * 8 {
                        audio.removeFirst(frameBytes)
                    }
                    if audio.count >= 15 * 16000 * 4 {
                        skipping = true
                        audio = Data()
                    }
                }
                if quiet >= 20 && voiced > 0 {
                    if !skipping && voiced >= 12 { segment = audio }
                    self = BreezePauseDetector()
                }
            }
        }
        return segment
    }
}

/// Main queue. No preview result can complete a dictation or trigger a paste.
final class BreezePreview {
    private var detector = BreezePauseDetector()
    private let worker: SpeechWorker
    private let preview: (String) -> Void
    private var text = ""
    private var active = true
    private var busy = false
    private var file: URL?
    private var onIdle: (() -> Void)?
    lazy var scheduler = CohereAudioScheduler(onChunk: { [weak self] data, _ in
        self?.receive(data)
    }, onFailure: { [weak self] in self?.cancel() })

    init(worker: SpeechWorker, preview: @escaping (String) -> Void) {
        self.worker = worker
        self.preview = preview
    }

    private func receive(_ packet: Data) {
        guard active, let segment = detector.accept(packet) else { return }
        // Don't accumulate a queue of stale previews behind a slow worker.
        guard !busy, !worker.hasExited else { cancel(); return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let url = try? Self.write(segment)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active, let url else {
                    if let url { Self.remove(url) }
                    self?.cancel()
                    return
                }
                self.file = url
                self.worker.transcribe(audioURL: url) { [weak self] result in
                    Self.remove(url)
                    guard let self, self.active else { return }
                    self.file = nil
                    self.busy = false
                    if let resume = self.onIdle {
                        self.onIdle = nil
                        self.cancel()
                        resume()
                        return
                    }
                    guard case .success(let part) = result else { self.cancel(); return }
                    self.text += part
                    self.preview(self.text)
                }
            }
        }
    }

    private static func write(_ segment: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BreezePreview-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent("preview.wav")
        do {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
                  let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(segment.count / 4)),
                  let samples = pcm.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
            pcm.frameLength = pcm.frameCapacity
            segment.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: segment.count))
            let output = try AVAudioFile(forWriting: url, settings: format.settings)
            try output.write(from: pcm)
            return url
        } catch {
            remove(url)
            throw error
        }
    }

    private static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    /// Reuse the warm worker if the last preview is still being decoded.
    /// Its own request deadline also covers this handoff.
    func finish(_ ready: @escaping () -> Void) {
        scheduler.cancel()
        guard active, file != nil, worker.isBusy else {
            cancel()
            ready()
            return
        }
        onIdle = ready
    }

    func cancel() {
        onIdle = nil
        guard active else { return }
        active = false
        scheduler.cancel()
        if let file {
            CoreAITranscriber.shared.cancelPreview(worker)
            Self.remove(file)
            self.file = nil
        }
    }
}
