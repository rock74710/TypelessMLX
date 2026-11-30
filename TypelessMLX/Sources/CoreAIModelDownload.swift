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
        let folder: String
        let name: String
        let sha256: String
    }

    private nonisolated static let modelFolder = "Breeze-ASR-25_float16.aimodel"
    private nonisolated static let sourceURL = URL(string:
        "https://huggingface.co/schsu/breeze-asr-25-coreai-fp16/resolve/ba2d48ad75560cff60c74777584c2b006d5a3edc"
    )!
    private nonisolated static let assets = [
        Asset(folder: modelFolder, name: "metadata.json",
              sha256: "75f10804f52cf23220b8d0782c5d4b3797dedb8325341e76d53ffb2c72ed33b1"),
        Asset(folder: modelFolder, name: "main.hash",
              sha256: "fb4331e10f5b43ee31da14eb102cb3805befa76ad6cb041d80e3ee14744010c8"),
        Asset(folder: "tokenizer", name: "tokenizer.json",
              sha256: "ad9d585ff6f7948ae7687f0fbcccf52c9e0ab8105729e542e47a11e2e5f05071"),
        Asset(folder: "tokenizer", name: "tokenizer_config.json",
              sha256: "4a5b5d589336cefaef5fd27995c030a42d7fab3de5ac19b6c6fa0afbcbcc4309"),
        Asset(folder: modelFolder, name: "main.mlirb",
              sha256: "ebc515c2829ec629cb9ede5442cdc9becf23236906190ac8aff4b7e07fd337a5"),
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

        var installs: [(file: URL, destination: URL)] = []
        for asset in assets {
            let destinationFolder = asset.folder == modelFolder ? modelURL : tokenizerURL
            let destination = destinationFolder.appendingPathComponent(asset.name)
            if CoreAIModelAssets.isPresent(destination) { continue }
            if files.fileExists(atPath: destination.path) {
                throw DownloadError("請先移開無效檔案：\(destination.path)")
            }

            let source = sourceURL.appendingPathComponent(asset.folder).appendingPathComponent(asset.name)
            let stagedFile = staging.appendingPathComponent(asset.name)
            try await download(source, to: stagedFile,
                               updateProgress: asset.name == "main.mlirb" ? updateProgress : nil)
            try verify(stagedFile, expected: asset.sha256)
            installs.append((stagedFile, destination))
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
