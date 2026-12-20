import AVFoundation
import Foundation

/// Main queue. Keep one inference in flight and coalesce subsequent PCM, never drop samples.
final class CohereStream {
    private struct Packet: Encodable {
        let stream: UUID
        let pcm: Data
        let final: Bool
    }
    private let id: UUID
    private let worker: SpeechWorker
    private let preview: (String) -> Void
    private var pending = Data()
    private var samples = 0
    private var ended = false
    private var stopped = false
    private var result: String?
    private var complete: ((String?) -> Void)?
    private var deadline: DispatchWorkItem?
    lazy var scheduler = CohereAudioScheduler(onChunk: { [weak self] data, final in
        self?.append(data, final: final)
    }, onFailure: { [weak self] in self?.abort() })

    init(id: UUID, worker: SpeechWorker, preview: @escaping (String) -> Void) {
        self.id = id
        self.worker = worker
        self.preview = preview
    }

    private func append(_ data: Data, final: Bool) {
        guard !stopped, !ended else { return }
        samples += data.count / 4
        pending.append(data)
        ended = final
        guard pending.count <= 4 * 16000 * 4 else { abort(); return }
        pump()
    }

    private func pump() {
        guard !stopped, !worker.isBusy, ended || !pending.isEmpty else { return }
        let packet = Packet(stream: id, pcm: pending, final: ended)
        pending = Data()
        worker.request(packet, partial: !packet.final) { [weak self] response in
            guard let self, !self.stopped else { return }
            guard case .success(let text) = response else { self.abort(); return }
            if packet.final {
                self.result = text
                self.stopped = true
                self.resolve()
            } else {
                if !text.isEmpty { self.preview(text) }
                self.pump()
            }
        }
    }

    func collect(wav: URL, completion: @escaping (String?) -> Void) {
        complete = { [weak self] text in
            guard let self, let text, let file = try? AVAudioFile(forReading: wav),
                  abs(Double(file.length) * 16000 / file.fileFormat.sampleRate - Double(self.samples)) <= 2
            else { completion(nil); return }
            completion(text)
        }
        if stopped { resolve(); return }
        let item = DispatchWorkItem { [weak self] in self?.abort() }
        deadline = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: item)
    }

    private func resolve() {
        deadline?.cancel()
        let callback = complete
        complete = nil
        callback?(result)
    }

    func cancel() {
        complete = nil
        abort()
    }

    private func abort() {
        guard !stopped else { return }
        stopped = true
        scheduler.cancel()
        pending = Data()
        CohereTranscriber.shared.discard(worker)
        resolve()
    }
}
