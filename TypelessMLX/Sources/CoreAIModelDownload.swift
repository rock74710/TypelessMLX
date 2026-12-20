import Combine
import CryptoKit
import Foundation

enum CoreAIModelAssets {
    static func isPresent(_ file: URL) -> Bool {
        let resolved = file.resolvingSymlinksInPath()
        let attributes = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        return attributes?.isRegularFile == true && (attributes?.fileSize ?? 0) > 0
            && FileManager.default.isReadableFile(atPath: resolved.path)
    }
}

@MainActor
final class CoreAIModelDownload: ObservableObject {
    static let shared = CoreAIModelDownload()

    @Published private(set) var downloading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var message: String?

    private var task: Task<Void, Never>?

    func start() {
        guard task == nil, CoreAITranscriber.availabilityError == nil else { return }
        let modelURL = CoreAITranscriber.modelURL
        let tokenizerURL = CoreAITranscriber.tokenizerURL
        downloading = true
        progress = 0
        message = nil
        task = Task {
            defer {
                downloading = false
                task = nil
            }
            do {
                try await Self.install(modelURL: modelURL, tokenizerURL: tokenizerURL) { fraction in
                    self.progress = max(self.progress, fraction)
                }
                message = "Breeze Core AI 模型已安裝"
            } catch {
                message = Task.isCancelled ? "已取消下載" : "下載失敗：\(error.localizedDescription)"
            }
        }
    }

    func cancel() {
        task?.cancel()
    }

    private struct Asset: Sendable {
        /// Path inside the Hugging Face repo. Also the path under the destination root.
        let path: String
        let sha256: String
        /// Weight used for the progress fraction. Small files report no progress.
        let bytes: Int64

        var isLarge: Bool { bytes > 0 }
    }

    private nonisolated static let sourceURL = URL(string:
        "https://huggingface.co/schsu/breeze-asr-25-coreai-fp16/resolve/545051cf9fd88f2a11a265dd8bfd30288f112e95"
    )!

    /// The 15-second window set drives GPU fast mode. The 30-second set covers
    /// longer recordings and the fast-path fallback. Both supersede the single
    /// monolithic model, so new installs no longer download it.
    private nonisolated static let shortWindowFolder = "Breeze-ASR-25_split_kv_15s_float16"
    private nonisolated static let fullWindowFolder = "Breeze-ASR-25_split_kv_float16"

    private nonisolated static let assets: [Asset] = [
        // Small files first. The large weights land last so a partial download
        // never looks like a usable model.
        Asset(path: "\(shortWindowFolder)/encoder.aimodel/metadata.json",
              sha256: "7e60de1e35982ed8d4916f01563f96ecacd0f48dc4f872b58d907547c587d3ed", bytes: 0),
        Asset(path: "\(shortWindowFolder)/encoder.aimodel/main.hash",
              sha256: "887317baf2d41295246d4213e063fe0784b4c370dbc62401f9e11efc33bab0ba", bytes: 0),
        Asset(path: "\(shortWindowFolder)/decoder.aimodel/metadata.json",
              sha256: "6bca3933f080314978c0689caf36efcbe7295d922a1906dd671c7530ce37376c", bytes: 0),
        Asset(path: "\(shortWindowFolder)/decoder.aimodel/main.hash",
              sha256: "e0dd8416ad19f2c8dd482157aa8b7f4e2a04fc8e178d0f3baa888d80493b2237", bytes: 0),
        Asset(path: "\(fullWindowFolder)/encoder.aimodel/metadata.json",
              sha256: "a5b27742c3dd62fabe79b9268a368728d09b9ff193e677ea34c9d99082fa382e", bytes: 0),
        Asset(path: "\(fullWindowFolder)/encoder.aimodel/main.hash",
              sha256: "303c90f11eaef0a88b3226d7f88ed3de15ebc7c17fc2f516dd7015700a2500a0", bytes: 0),
        Asset(path: "\(fullWindowFolder)/decoder.aimodel/metadata.json",
              sha256: "b38cfb3892c97fc253c0d59203f35f53ef36e99ca3ff4407133fac0ae0bc04d4", bytes: 0),
        Asset(path: "\(fullWindowFolder)/decoder.aimodel/main.hash",
              sha256: "ad03ff68fcda65ee64bd9b3c6068623d1db107858033ee775bc6cabcc1d34982", bytes: 0),
        Asset(path: "tokenizer/tokenizer.json",
              sha256: "ad9d585ff6f7948ae7687f0fbcccf52c9e0ab8105729e542e47a11e2e5f05071", bytes: 0),
        Asset(path: "tokenizer/tokenizer_config.json",
              sha256: "4a5b5d589336cefaef5fd27995c030a42d7fab3de5ac19b6c6fa0afbcbcc4309", bytes: 0),
        Asset(path: "\(shortWindowFolder)/encoder.aimodel/main.mlirb",
              sha256: "e3650875fde67fb60ed4865cc0ab7268a7ed0e934cc92aefa8ecbeaeed8a4a64", bytes: 1_481_637_987),
        Asset(path: "\(shortWindowFolder)/decoder.aimodel/main.mlirb",
              sha256: "d30e30788fc82757ae1c61c217f843a2d82550b7b36f85cd3be52e94f3072c9f", bytes: 1_603_514_878),
        Asset(path: "\(fullWindowFolder)/encoder.aimodel/main.mlirb",
              sha256: "0226d9722d200fe8bb42179d3ac9fdd73eeef8b85a26b6aab94c546717cdb70e", bytes: 1_483_558_009),
        Asset(path: "\(fullWindowFolder)/decoder.aimodel/main.mlirb",
              sha256: "1a81965a4347f0efbac4c663bae8c806a3869c1392efe960013668dcff9f90fd", bytes: 1_603_514_896),
    ]

    private nonisolated static func install(
        modelURL: URL,
        tokenizerURL: URL,
        updateProgress: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws {
        let files = FileManager.default
        let parent = modelURL.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(".breeze-download-\(UUID())", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staging) }

        var pending: [(asset: Asset, file: URL, destination: URL)] = []
        for asset in assets {
            let destination = Self.destination(for: asset, modelParent: parent, tokenizerURL: tokenizerURL)
            if CoreAIModelAssets.isPresent(destination) { continue }
            if files.fileExists(atPath: destination.path) {
                throw DownloadError("請先移開無效檔案：\(destination.path)")
            }
            let stagedName = asset.path.replacingOccurrences(of: "/", with: "_")
            pending.append((asset, staging.appendingPathComponent(stagedName), destination))
        }

        // Report one fraction across every large file still missing.
        let totalBytes = pending.reduce(Int64(0)) { $0 + $1.asset.bytes }
        var doneBytes: Int64 = 0

        var installs: [(file: URL, destination: URL)] = []
        for item in pending {
            let source = sourceURL.appendingPathComponent(item.asset.path)
            if item.asset.isLarge, totalBytes > 0 {
                let base = doneBytes
                let weight = item.asset.bytes
                try await download(source, to: item.file) { fraction in
                    updateProgress(Double(base + Int64(fraction * Double(weight))) / Double(totalBytes))
                }
                doneBytes += weight
            } else {
                try await download(source, to: item.file, updateProgress: nil)
            }
            try verify(item.file, expected: item.asset.sha256)
            installs.append((item.file, item.destination))
        }
        try Task.checkCancellation()

        // Install tokenizers first. Keep the last model file unavailable until the assets are ready.
        for install in installs {
            try files.createDirectory(at: install.destination.deletingLastPathComponent(),
                                      withIntermediateDirectories: true)
            if !files.fileExists(atPath: install.destination.path) {
                try files.moveItem(at: install.file, to: install.destination)
            } else if !CoreAIModelAssets.isPresent(install.destination) {
                throw DownloadError("無法安裝 \(install.destination.lastPathComponent)，請先移開原有的無效檔案")
            }
        }
    }

    /// Tokenizer files live in the shared Hugging Face cache. Model files keep
    /// their repo-relative layout under the Core AI model directory.
    private nonisolated static func destination(
        for asset: Asset, modelParent: URL, tokenizerURL: URL
    ) -> URL {
        if asset.path.hasPrefix("tokenizer/") {
            return tokenizerURL.appendingPathComponent(
                String(asset.path.dropFirst("tokenizer/".count)))
        }
        return asset.path.split(separator: "/").reduce(modelParent) {
            $0.appendingPathComponent(String($1))
        }
    }

    private nonisolated static func verify(_ file: URL, expected: String) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 4 * 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected else {
            throw DownloadError("\(file.lastPathComponent) 的 SHA-256 驗證失敗")
        }
    }

    private nonisolated static func download(
        _ source: URL,
        to destination: URL,
        updateProgress: (@MainActor @Sendable (Double) -> Void)?
    ) async throws {
        let completed = AsyncThrowingStream<Void, Error> { continuation in
            let task = URLSession.shared.downloadTask(with: source) { temporaryFile, response, error in
                do {
                    if let error { throw error }
                    guard let temporaryFile, let http = response as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode) else {
                        throw DownloadError("伺服器無法提供 \(destination.lastPathComponent)")
                    }
                    try FileManager.default.moveItem(at: temporaryFile, to: destination)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            let observation = updateProgress.map { update in
                task.progress.observe(\.fractionCompleted, options: [.old, .new]) { _, change in
                    let fraction = change.newValue ?? 0
                    guard fraction >= 0, fraction <= 1,
                          Int(fraction * 100) > Int((change.oldValue ?? 0) * 100) else { return }
                    Task { await update(fraction) }
                }
            }
            continuation.onTermination = { termination in
                observation?.invalidate()
                if case .cancelled = termination { task.cancel() }
            }
            task.resume()
        }
        for try await _ in completed {}
        try Task.checkCancellation()
    }

    private struct DownloadError: LocalizedError {
        let errorDescription: String?
        init(_ description: String) { errorDescription = description }
    }
}
