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

    // Use only the local v1.1.1 hybrid helper when its complete asset set exists.
    static var aneAssets: URL? {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/typelessmlx/ane-experiment")
        let paths = ["front.aimodel/main.mlirb", "tail.aimodel/main.mlirb",
                     "layer/program.mil", "layer/weights.bin", "libTypelessANE.dylib"]
        guard FileManager.default.isExecutableFile(atPath: root.appendingPathComponent("speech-recognizer").path),
              paths.allSatisfy({ CoreAIModelAssets.isPresent(root.appendingPathComponent($0)) }) else { return nil }
        return root
    }

    private var process: Process?
    private var cancelled = false
    private var fastWorker: SpeechWorker?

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
        if fastWorker?.hasExited == true { fastWorker = nil }
        guard fastWorker == nil, Self.preparationError == nil, let helperURL = Self.helperURL,
              let split = Self.splitAssets(in: Self.shortSplitDirectory) else { return }
        let assets = Self.aneAssets
        fastWorker = try? SpeechWorker(
            executable: assets?.appendingPathComponent("speech-recognizer") ?? helperURL,
            arguments: ["--breeze-worker", "--model", split.decoder.path, "--encoder-model", split.encoder.path],
            prefix: "BREEZE ", timeout: assets == nil ? 5 : 20, aneAssets: assets)

    }

    static var supportsPausePreview: Bool {
        splitAssets(in: shortSplitDirectory) != nil
    }

    var previewReady: Bool { fastWorker?.isReady == true && fastWorker?.hasExited == false }

    func startPreview(_ preview: @escaping (String) -> Void) -> BreezePreview? {
        prewarmFastWorker()
        guard let fastWorker, previewReady, !fastWorker.isBusy else { return nil }
        return BreezePreview(worker: fastWorker, preview: preview)
    }

    func cancelPreview(_ worker: SpeechWorker) {
        if fastWorker === worker && worker.isBusy { stopFastWorker() }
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
           let duration = Self.audioDuration(at: audioURL), (fastWorker.usesANE ? duration < 30 : duration <= 15) {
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
final class SpeechWorker {
    private struct Response: Decodable {
        var ready: Bool?
        var text: String?
        var error: String?
    }

    private let process = Process()
    private let input = Pipe()
    private var pending: ((Result<String, Error>) -> Void)?
    private var deadline: DispatchWorkItem?
    private(set) var isReady = false
    var isBusy: Bool { pending != nil }

    var hasExited: Bool { !process.isRunning }
    let usesANE: Bool
    private let requestTimeout: Int

    init(executable: URL, arguments: [String], prefix: String, timeout: Int, aneAssets: URL? = nil) throws {
        requestTimeout = timeout
        usesANE = aneAssets != nil
        let tag = Data(prefix.utf8)
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        if let aneAssets {
            var env = ProcessInfo.processInfo.environment
            env["TYPELESS_ANE_ASSETS"] = aneAssets.path
            process.environment = env
        }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw WorkerError.unavailable
        }
        try process.run()
        armTimeout(seconds: usesANE ? 90 : 45)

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
                    guard line.starts(with: tag),
                          let response = try? JSONDecoder().decode(Response.self, from: line.dropFirst(tag.count))
                    else { continue }
                    DispatchQueue.main.async { [weak self] in self?.receive(response) }
                }
            }
            DispatchQueue.main.async { [weak self] in self?.failAndStop() }
            child.waitUntilExit()
        }
    }

    private let writer = DispatchQueue(label: "Typeless.SpeechWorker.input")
    private var acceptsEmpty = false

    func transcribe(audioURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
        request(["path": audioURL.path], completion: completion)
    }

    func request<T: Encodable>(_ payload: T, partial: Bool = false,
                               completion: @escaping (Result<String, Error>) -> Void) {
        guard process.isRunning, !isBusy else {
            completion(.failure(WorkerError.unavailable))
            return
        }
        acceptsEmpty = partial
        pending = completion
        armTimeout(seconds: requestTimeout)
        let handle = input.fileHandleForWriting
        // PCM packets can exceed a pipe buffer, especially during model startup.
        writer.async { [weak self] in
            do {
                var data = try JSONEncoder().encode(payload)
                data.append(10)
                try handle.write(contentsOf: data)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.failAndStop() }
            }
        }
    }

    func cancel() {
        deadline?.cancel()
        deadline = nil
        pending = nil
        isReady = false
        if process.isRunning { process.terminate() }
        let handle = input.fileHandleForWriting
        writer.async { try? handle.close() }
    }

    private func receive(_ response: Response) {
        if response.ready == true, process.isRunning {
            if !isBusy {
                deadline?.cancel()
                deadline = nil
            }
            isReady = true
        } else if let error = response.error {
            complete(.failure(NSError(domain: "SpeechWorker", code: 1,
                userInfo: [NSLocalizedDescriptionKey: error])))
        } else if let text = response.text, acceptsEmpty || !text.isEmpty {
            complete(.success(text))
        } else {
            complete(.failure(WorkerError.unavailable))
        }
    }

    private func armTimeout(seconds: Int) {
        deadline?.cancel()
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

    private enum WorkerError: LocalizedError {
        case unavailable
        var errorDescription: String? { "語音辨識程序未就緒或無法取得文字" }
    }
}
