import AVFoundation
@main struct Replay {
    @MainActor static func main() async throws {
        let wav = URL(fileURLWithPath: CommandLine.arguments[1])
        let service = CohereTranscriber.shared
        if let error = CohereTranscriber.preparationError { fatalError(error) }
        service.prewarm()
        let base = try await withCheckedThrowingContinuation { c in service.transcribe(audioURL: wav) {c.resume(with:$0)} }
        var updates = 0
        let stream = service.startStream(id: UUID()) { _ in updates += 1 }!
        let file = try AVAudioFile(forReading: wav)
        let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:1024)!
        repeat {
            try file.read(into:buffer)
            stream.scheduler.append(buffer)
            try await Task.sleep(nanoseconds: UInt64(Double(buffer.frameLength) * 1e9 / file.processingFormat.sampleRate))
        } while file.framePosition < file.length
        stream.scheduler.finish()
        let start = Date()
        let text = await withCheckedContinuation { c in stream.collect(wav: wav) { c.resume(returning:$0) } }
        print("updates",updates,"end ms",Int(Date().timeIntervalSince(start)*1000),"match",text==base,"text",text ?? "FALLBACK")
        precondition(text == base && updates > 0)
        // A short stream cannot stand in for the complete WAV.
        let truncated = service.startStream(id: UUID()) { _ in }!
        file.framePosition = 0
        try file.read(into: buffer)
        truncated.scheduler.append(buffer)
        truncated.scheduler.finish()
        let rejected = await withCheckedContinuation { c in
            truncated.collect(wav: wav) { c.resume(returning: $0) }
        }
        precondition(rejected == nil)
        let abandoned = service.startStream(id: UUID()) { _ in fatalError("late preview") }!
        for _ in 0..<5 { abandoned.scheduler.append(buffer) }
        abandoned.cancel()
        let recovered = try await withCheckedThrowingContinuation { c in
            service.transcribe(audioURL: wav) { c.resume(with: $0) }
        }
        precondition(recovered == base)
        print("truncation rejected; WAV after cancellation matched")
        service.cancel()
    }
}
