import Foundation

/// The MLX model stays resident between dictations. All calls run on the main queue.
final class CohereTranscriber {
    static let shared = CohereTranscriber()
    static let modelType = "cohere-mlx"
    private static let home = FileManager.default.homeDirectoryForCurrentUser
    private static let python = home.appendingPathComponent(".local/share/typelessmlx/cohere-mlx/bin/python")
    private static let snapshot = home
        .appendingPathComponent(".cache/huggingface/hub/models--mlx-community--cohere-transcribe-2.0-8bit/snapshots")
        .appendingPathComponent("062c60e1cbad7fdb2591235b569fb8ba6b709f8b")
    private static var script: URL? {
        Bundle.main.url(forResource: "cohere_worker", withExtension: "py")
    }

    static var preparationError: String? {
        #if arch(arm64)
        let packages = python.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib/python3.12/site-packages")
        guard script != nil, FileManager.default.isExecutableFile(atPath: python.path),
              ["mlx_audio", "opencc", "transformers"].allSatisfy({
                  CoreAIModelAssets.isPresent(packages.appendingPathComponent($0 + "/__init__.py"))
              }) else {
            return "找不到 Cohere MLX 執行環境，請至「偏好設定 → 模型」下載"
        }
        let files = ["config.json", "model.safetensors", "tokenizer.json", "processor_config.json",
                     "tokenizer_config.json", "generation_config.json", "chat_template.jinja"]
        let weights = snapshot.appendingPathComponent("model.safetensors").resolvingSymlinksInPath()
        guard (try? weights.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 2_567_665_059,
              files.allSatisfy({ CoreAIModelAssets.isPresent(snapshot.appendingPathComponent($0)) }) else {
            return "找不到 Cohere 2B 8-bit 權重，請至「偏好設定 → 模型」下載"
        }
        return nil
        #else
        return "Cohere MLX 需要 Apple Silicon"
        #endif
    }

    private var worker: SpeechWorker?

    func prewarm() {
        if worker?.hasExited == true { worker = nil }
        guard worker == nil, Self.preparationError == nil, let script = Self.script else { return }
        worker = try? SpeechWorker(executable: Self.python,
            arguments: ["-I", "-u", script.path, Self.snapshot.path], prefix: "COHERE ", timeout: 120)
    }

    func transcribe(audioURL: URL, completion: @escaping (Result<String, Error>) -> Void) {
        prewarm()
        guard let worker else {
            let message = Self.preparationError ?? "無法啟動 Cohere MLX"
            completion(.failure(NSError(domain: Self.modelType, code: 1,
                userInfo: [NSLocalizedDescriptionKey: message])))
            return
        }
        worker.transcribe(audioURL: audioURL, completion: completion)
    }

    func startStream(id: UUID, preview: @escaping (String) -> Void) -> CohereStream? {
        prewarm()
        guard let worker, !worker.isBusy else { return nil }
        return CohereStream(id: id, worker: worker, preview: preview)
    }

    func discard(_ old: SpeechWorker) {
        if worker === old { cancel() }
    }

    func cancel() {
        worker?.cancel()
        worker = nil
    }
}
