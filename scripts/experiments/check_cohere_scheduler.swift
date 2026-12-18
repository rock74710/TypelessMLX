import AVFoundation

@main struct SchedulerTest {
    static func main() async throws {
        for (rate, count) in [(16000,3840), (48000,48000), (44100,44100), (16000,4097)] {
            await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
                var sizes = [Int]()
                let scheduler = CohereAudioScheduler(onChunk: { data, final in
                    sizes.append(data.count/4)
                    if final {
                        print(rate, count, sizes)
                        precondition(sizes.dropLast().allSatisfy { $0 == 3840 })
                        precondition(abs(sizes.reduce(0,+) - count * 16000 / rate) <= 2)
                        precondition(sizes.last! < 3840)
                        done.resume()
                    }
                }, onFailure: {fatalError("conversion failed")})
                let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2)!
                let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
                for i in stride(from: 0, to: count, by: 1024) {
                    b.frameLength = UInt32(min(count-i,1024))
                    for j in 0..<2 { b.floatChannelData![j].update(repeating: 0.1, count: Int(b.frameLength)) }
                    scheduler.append(b)
                }
                scheduler.finish()
                scheduler.finish()
            }
        }
        let aborted = CohereAudioScheduler(onChunk: {_,_ in fatalError("late callback")}, onFailure: {fatalError()})
        aborted.cancel()
        aborted.finish()
        try await Task.sleep(nanoseconds: 50_000_000)
    }
}
