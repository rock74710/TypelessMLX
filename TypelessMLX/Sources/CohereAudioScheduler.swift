import AVFoundation

/// The tap owns its buffer only until it returns. Serialize copies and the end marker.
final class CohereAudioScheduler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Typeless.Cohere.convert", qos: .userInitiated)
    private let lock = NSLock()
    private var accepting = true
    private var cancelled = false
    private var queuedSeconds = 0.0
    private let onChunk: (Data, Bool) -> Void
    private let onFailure: () -> Void
    private var converter: AVAudioConverter?
    private var pending = Data()
    private let packetBytes = 3840 * MemoryLayout<Float>.size

    init(onChunk: @escaping (Data, Bool) -> Void, onFailure: @escaping () -> Void) {
        self.onChunk = onChunk
        self.onFailure = onFailure
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        guard accepting else { return }
        let duration = Double(buffer.frameLength) / buffer.format.sampleRate
        guard duration + queuedSeconds <= 2,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength)
        else { failLocked(); return }
        copy.frameLength = buffer.frameLength
        let src = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let dst = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        guard src.count == dst.count else { failLocked(); return }
        for i in src.indices {
            guard let from = src[i].mData, let to = dst[i].mData,
                  src[i].mDataByteSize == dst[i].mDataByteSize else { failLocked(); return }
            memcpy(to, from, Int(src[i].mDataByteSize))
        }
        queuedSeconds += duration
        queue.async { [self] in
            convert(copy)
            lock.withLock { queuedSeconds -= duration }
        }
    }

    func finish() {
        lock.withLock {
            guard accepting else { return }
            accepting = false
            queue.async { [self] in convert(nil) }
        }
    }

    func cancel() {
        lock.withLock { accepting = false; cancelled = true }
    }

    private func failLocked() {
        guard !cancelled else { return }
        cancelled = true
        accepting = false
        DispatchQueue.main.async(execute: onFailure)
    }

    private func deliver(_ bytes: Data, final: Bool) {
        DispatchQueue.main.async { [self] in
            if !lock.withLock({ cancelled }) { onChunk(bytes, final) }
        }
    }

    private func convert(_ input: AVAudioPCMBuffer?) {
        guard !lock.withLock({ cancelled }) else { return }
        if converter == nil, let input,
           let target = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1) {
            converter = AVAudioConverter(from: input.format, to: target)
        }
        guard let converter, input == nil || converter.inputFormat == input?.format,
              let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 4096)
        else { lock.withLock { failLocked() }; return }
        var supplied = false
        for _ in 0..<16 {
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, flag in
                guard let input else { flag.pointee = .endOfStream; return nil }
                if supplied { flag.pointee = .noDataNow; return nil }
                supplied = true
                flag.pointee = .haveData
                return input
            }
            guard status != .error, error == nil, let samples = output.floatChannelData?[0]
            else { break }
            pending.append(Data(bytes: samples, count: Int(output.frameLength) * 4))
            while pending.count >= packetBytes {
                deliver(pending.prefix(packetBytes), final: false)
                pending.removeFirst(packetBytes)
            }
            if status == .endOfStream || status == .inputRanDry {
                if input == nil { deliver(pending, final: true); pending = Data() }
                return
            }
        }
        lock.withLock { failLocked() }
    }
}
