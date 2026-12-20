import Foundation
import Combine

@MainActor
final class CohereModelDownload: ObservableObject {
    static let shared = CohereModelDownload()
    @Published private(set) var downloading = false
    @Published private(set) var message: String?
    private var installer: Process?
    private var cancelled = false

    func start() {
        guard installer == nil else { return }
        guard let script = Bundle.main.url(forResource: "setup-cohere", withExtension: "sh") else {
            message = "找不到安裝程式，請重新安裝 App。"
            return
        }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path]
        process.environment = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "LANG": "en_US.UTF-8",
            "HF_HUB_DISABLE_PROGRESS_BARS": "1"
        ]
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch {
            message = "無法啟動安裝程式，請重新安裝 App。"
            return
        }
        installer = process
        cancelled = false
        downloading = true
        message = "準備下載"
        Task {
            do {
                for try await line in output.fileHandleForReading.bytes.lines {
                    if !cancelled, line.hasPrefix("階段：") { message = String(line.dropFirst(3)) }
                }
            } catch { cancel() }
            while process.isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
            if cancelled {
                message = "已取消安裝，可重新下載。"
            } else if process.terminationStatus != 0 || CohereTranscriber.preparationError != nil {
                message = (message ?? "安裝") + "失敗。請檢查網路和磁碟空間後重試。"
            } else {
                message = nil
            }
            installer = nil
            downloading = false
        }
    }

    func cancel() {
        guard let installer, installer.isRunning else { return }
        cancelled = true
        message = "正在取消"
        // Include curl, uv and Python only when the installer owns its process group.
        let pid = installer.processIdentifier
        if getpgid(pid) == pid {
            killpg(pid, SIGTERM)
        } else {
            installer.terminate()
        }
    }
}
