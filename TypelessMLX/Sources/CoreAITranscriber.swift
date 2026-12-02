import AVFoundation
import Darwin
import Foundation

/// Runs the bundled Breeze helper. Call start and cancel on the main queue.
final class CoreAITranscriber {
    static let shared = CoreAITranscriber()
    static let modelType = "coreai"
    private static let modelDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/share/typelessmlx/coreai-prototype", isDirectory: true)
    static let modelURL = modelDirectory.appendingPathComponent("Breeze-ASR-25_float16.aimodel")
    private static let cachedSplitDirectory = modelDirectory.appendingPathComponent("Breeze-ASR-25_split_kv_float16")
    private static let shortSplitDirectory = modelDirectory.appendingPathComponent("Breeze-ASR-25_split_kv_15s_float16")
    private static let splitDirectory = modelDirectory.appendingPathComponent("Breeze-ASR-25_split_float16")
    static let tokenizerURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cache/huggingface/hub/models--MediaTek-Research--Breeze-ASR-25/snapshots/cffe7ccb404d025296a00758d0a33468bec3a9d0")
    static var helperURL: URL? { Bundle.main.url(forAuxiliaryExecutable: "typeless-coreai") }

    private var process: Process?
    private var cancelled = false
    private var fastWorker: CoreAIFastWorker?

    static var preparationError: String? {
        availabilityError ?? missingAssets
    }

    static var availabilityError: String? {
        guard #available(macOS 27, *) else { return "需要 macOS 27 或更新版本" }
        guard let helperURL, FileManager.default.isExecutableFile(atPath: helperURL.path) else {
            return "此版本未包含 Core AI 語音辨識工具"
        }
        return nil
    }

    private static func hasModelAsset(at url: URL) -> Bool {
        ["metadata.json", "main.mlirb", "main.hash"].allSatisfy {
            CoreAIModelAssets.isPresent(url.appendingPathComponent($0))
        }
    }

    private static var splitAssets: (encoder: URL, decoder: URL)? {
        splitAssets(in: cachedSplitDirectory) ?? splitAssets(in: splitDirectory)
    }

    private static func splitAssets(in directory: URL) -> (encoder: URL, decoder: URL)? {
        let encoder = directory.appendingPathComponent("encoder.aimodel")
        let decoder = directory.appendingPathComponent("decoder.aimodel")
        guard hasModelAsset(at: encoder), hasModelAsset(at: decoder) else { return nil }
        return (encoder, decoder)
    }

    func prewarmFastWorker() {
        guard fastWorker == nil, Self.preparationError == nil, let helperURL = Self.helperURL,
              let split = Self.splitAssets(in: Self.shortSplitDirectory) else { return }
        fastWorker = try? CoreAIFastWorker(helperURL: helperURL, encoder: split.encoder, decoder: split.decoder)
    }

    func stopFastWorker() {
        fastWorker?.cancel()
        fastWorker = nil
    }

    private static var missingAssets: String? {
        guard splitAssets != nil || hasModelAsset(at: modelURL) else {
            return "請在模型設定下載 Breeze Core AI 模型"
        }
        guard ["tokenizer.json", "tokenizer_config.json"].allSatisfy({
            CoreAIModelAssets.isPresent(tokenizerURL.appendingPathComponent($0))
        }) else { return "找不到 Breeze Core AI tokenizer，請在模型設定下載" }
        return nil
    }

    static func recognitionTimeout(for audioURL: URL) -> Int {
        // Keep the original allowance for each additional 30 seconds of audio.
        guard let duration = audioDuration(at: audioURL), duration > 30 else { return 300 }
        return Int(ceil(duration / 30)) * 300
    }

    private static func audioDuration(at url: URL) -> TimeInterval? {
        guard let audio = try? AVAudioFile(forReading: url),
              audio.length > 0, audio.fileFormat.sampleRate > 0 else { return nil }
        return Double(audio.length) / audio.fileFormat.sampleRate
    }

    func transcribe(
        audioURL: URL,
        helperURL: URL? = CoreAITranscriber.helperURL,
        modelURL: URL? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let helperURL else {
            completion(.failure(TranscriptionError("找不到 Core AI 語音辨識工具")))
            return
        }
        guard process == nil, fastWorker?.isBusy != true else {
            completion(.failure(TranscriptionError("Core AI 正在辨識")))
            return
        }
        if modelURL == nil, helperURL == Self.helperURL, let fastWorker, fastWorker.isReady,
           let duration = Self.audioDuration(at: audioURL), duration <= 15 {
            fastWorker.transcribe(audioURL: audioURL) { result in
                switch result {
                case .success:
                    completion(result)
                case .failure:
                    self.transcribeFull(audioURL: audioURL, helperURL: helperURL, modelURL: modelURL,
                        completion: completion)
                }
            }
            return
        }
        transcribeFull(audioURL: audioURL, helperURL: helperURL, modelURL: modelURL, completion: completion)
    }

    private func transcribeFull(
        audioURL: URL, helperURL: URL, modelURL: URL?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let child = Process()
        let output = Pipe()
        child.executableURL = helperURL
        let split = modelURL == nil ? Self.splitAssets : nil
        let model = modelURL ?? split?.decoder ?? Self.modelURL
        var arguments = ["--model", model.path, "--audio-path", audioURL.path]
        if let split {
            arguments += ["--encoder-model", split.encoder.path]
        }
        child.arguments = arguments
        child.standardOutput = output
        // The Core AI runtime can emit large volumes of diagnostics on stderr.
        child.standardError = FileHandle.nullDevice
        do {
            try child.run()
            process = child
            cancelled = false
        } catch {
            completion(.failure(error))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            child.waitUntilExit()
            let result: Result<String, Error>
            if child.terminationStatus != 0 {
                result = .failure(TranscriptionError("Core AI 無法完成辨識。可從歷史重試。狀態碼 \(child.terminationStatus)"))
            } else if let text = Self.transcript(from: data) {
                result = .success(text)
            } else {
                result = .failure(TranscriptionError("Core AI 未回傳辨識結果"))
            }
            DispatchQueue.main.async {
                guard self.process === child else { return }
                self.process = nil
                if !self.cancelled { completion(result) }
            }
        }
    }

    func cancel() {
        if fastWorker?.isBusy == true {
            stopFastWorker()
        }
        guard let process, !cancelled else { return }
        cancelled = true
        if process.isRunning { process.terminate() }
    }

    private static func transcript(from data: Data) -> String? {
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines)
        guard let marker = lines.lastIndex(where: { $0.hasPrefix("── Transcription ──") }) else {
            return nil
        }
        return lines[(marker + 1)...]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    private struct TranscriptionError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}

/// Owns one warmed helper. All request state is confined to the main queue.
private final class CoreAIFastWorker {
    private struct Response: Decodable {
        var ready: Bool?
        var text: String?
    }

    private let process = Process()
    private let input = Pipe()
    private var pending: ((Result<String, Error>) -> Void)?
    private var deadline: DispatchWorkItem?
    private(set) var isReady = false
    var isBusy: Bool { pending != nil }

    init(helperURL: URL, encoder: URL, decoder: URL) throws {
        let output = Pipe()
        process.executableURL = helperURL
        process.arguments = ["--breeze-worker", "--model", decoder.path, "--encoder-model", encoder.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw WorkerError.unavailable
        }
        try process.run()
        armTimeout(seconds: 45)

        let child = process
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            let reader = output.fileHandleForReading
            let descriptor = reader.fileDescriptor
            defer { try? reader.close() }
            while true {
                let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                bytes.append(contentsOf: buffer.prefix(count))
                while let end = bytes.firstIndex(of: 10) {
                    let line = Data(bytes[..<end])
                    bytes.removeSubrange(...end)
                    let prefix = Data("BREEZE ".utf8)
                    guard line.starts(with: prefix),
                          let response = try? JSONDecoder().decode(Response.self, from: line.dropFirst(prefix.count))
                    else { continue }
                    DispatchQueue.main.async { [weak self] in self?.receive(response) }
                }
            }
            DispatchQueue.main.async { [weak self] in self?.failAndStop() }
            child.waitUntilExit()
        }
    }

    func transcribe(audioURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
        guard process.isRunning else {
            isReady = false
            completion(.failure(WorkerError.unavailable))
            return
        }
        pending = completion
        armTimeout(seconds: 5)
        do {
            var data = try JSONEncoder().encode(["path": audioURL.path])
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf: data)
        } catch {
            failAndStop()
        }
    }

    func cancel() {
        deadline?.cancel()
        deadline = nil
        pending = nil
        isReady = false
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    private func receive(_ response: Response) {
        if response.ready == true, process.isRunning {
            deadline?.cancel()
            deadline = nil
            isReady = true
        } else if let text = response.text, !text.isEmpty {
            complete(.success(text))
        } else {
            complete(.failure(WorkerError.unavailable))
        }
    }

    private func armTimeout(seconds: Int) {
        let timeout = DispatchWorkItem { [weak self] in self?.failAndStop() }
        deadline = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: timeout)
    }

    private func failAndStop() {
        let completion = pending
        cancel()
        completion?(.failure(WorkerError.unavailable))
    }

    private func complete(_ result: Result<String, Error>) {
        deadline?.cancel()
        deadline = nil
        let completion = pending
        pending = nil
        completion?(result)
    }

    private enum WorkerError: Error {
        case unavailable
    }
}
