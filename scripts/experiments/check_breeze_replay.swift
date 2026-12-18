import AVFoundation

@main struct BreezeReplay {
    @MainActor static func main() async throws {
        checkPauses()
        let wav = URL(fileURLWithPath: CommandLine.arguments[1])
        let service = CoreAITranscriber.shared
        if let problem = CoreAITranscriber.preparationError { fatalError(problem) }
        let warm = Date()
        service.prewarmFastWorker()
        for _ in 0..<900 {
            if service.previewReady { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        print("warm ms", Int(Date().timeIntervalSince(warm)*1000))
        let start = Date()
        var previews = [String]()
        guard let preview = service.startPreview({ text in
            print("preview ms", Int(Date().timeIntervalSince(start)*1000), text)
            previews.append(text)
        }) else { fatalError("missing short model") }
        let file = try AVAudioFile(forReading: wav)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
        while file.framePosition < file.length {
            try file.read(into: buffer)
            preview.scheduler.append(buffer)
            try await Task.sleep(nanoseconds: UInt64(Double(buffer.frameLength)*1e9/file.processingFormat.sampleRate))
        }
        let stop = Date()
        await withCheckedContinuation { done in preview.finish { done.resume() } }
        let final = try await withCheckedThrowingContinuation { c in
            service.transcribe(audioURL: wav) { c.resume(with: $0) }
        }
        print("final ms", Int(Date().timeIntervalSince(stop)*1000), final)
        print("preview count", previews.count, "exact prefix", previews.first.map { final.hasPrefix($0) } ?? false)
        service.stopFastWorker()
        if previews.isEmpty || final.isEmpty { exit(1) }
    }
}
