import Foundation

func checkPauses() {
    var detector = BreezePauseDetector()
    func send(_ value: Float) -> Data? {
        let samples = Array(repeating: value, count: 3840)
        return samples.withUnsafeBytes { detector.accept(Data($0)) }
    }
    for _ in 0..<80 { precondition(send(0) == nil) }
    precondition(send(0.1) == nil)
    precondition(send(0) == nil)
    let segment = send(0)
    // 160 ms pre-roll, 240 ms speech, 400 ms pause.
    precondition(segment?.count == 12800 * 4)
    precondition(send(0) == nil)
    for _ in 0..<65 { precondition(send(0.1) == nil) }
    precondition(send(0) == nil)
    precondition(send(0) == nil)
    precondition(send(0.1) == nil)
    precondition(send(0) == nil)
    precondition(send(0) != nil)
    print("silence, pause boundary, long utterance and next segment passed")
}
