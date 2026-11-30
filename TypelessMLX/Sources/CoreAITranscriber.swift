import Foundation

/// Runs the bundled Breeze helper. Call start and cancel on the main queue.
final class CoreAITranscriber {
    static let shared = CoreAITranscriber()
    static let modelType = "coreai"
    private static let modelDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/share/typelessmlx/coreai-prototype", isDirectory: true)
    static let modelURL = modelDirectory.appendingPathComponent("Breeze-ASR-25_float16.aimodel")
    private static let splitDirectory = modelDirectory.appendingPathComponent("Breeze-ASR-25_split_float16")
    static let tokenizerURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cache/huggingface/hub/models--MediaTek-Research--Breeze-ASR-25/snapshots/cffe7ccb404d025296a00758d0a33468bec3a9d0")
    static var helperURL: URL? { Bundle.main.url(forAuxiliaryExecutable: "typeless-coreai") }

    private var process: Process?
    private var cancelled = false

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
        let encoder = splitDirectory.appendingPathComponent("encoder.aimodel")
        let decoder = splitDirectory.appendingPathComponent("decoder.aimodel")
        guard hasModelAsset(at: encoder), hasModelAsset(at: decoder) else { return nil }
        return (encoder, decoder)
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
        guard process == nil else {
            completion(.failure(TranscriptionError("Core AI 正在辨識")))
            return
        }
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
                result = .failure(TranscriptionError("Core AI 無法完成辨識。請試用較短的錄音。狀態碼 \(child.terminationStatus)"))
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
