import AppKit
import Darwin
import Foundation
import OSLog

private let chatGPTBundleID = "com.openai.codex"
private let port = "9341"
private let launchLog = Logger(subsystem: "app.codexacceptance.launcher", category: "startup")

private func localized(_ chinese: String, _ english: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("zh") == true ? chinese : english
}

private struct LaunchError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private struct CommandResult {
    let status: Int32
    let output: String
}

private func run(_ executable: URL, _ arguments: [String]) throws -> CommandResult {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = executable
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = pipe
    try process.run()
    pipe.fileHandleForWriting.closeFile()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return CommandResult(status: process.terminationStatus, output: String(decoding: output, as: UTF8.self))
}

private func listeners() throws -> [pid_t] {
    let result = try run(URL(fileURLWithPath: "/usr/sbin/lsof"), ["-nP", "-t", "-iTCP:\(port)", "-sTCP:LISTEN"])
    if result.status == 1 && result.output.isEmpty { return [] }
    guard result.status == 0 else { throw LaunchError(message: result.output) }
    return result.output.split(whereSeparator: \.isNewline).compactMap { pid_t($0) }
}

private func hasExited(_ pid: pid_t) -> Bool {
    // Signal 0 checks process existence without delivering a signal.
    kill(pid, 0) == -1 && errno == ESRCH
}

private func reportPortConflict(_ pids: [pid_t]) -> LaunchError {
    let details = pids.map { pid in
        let command = try? run(URL(fileURLWithPath: "/bin/ps"), ["-p", String(pid), "-o", "comm="])
        let cwd = try? run(URL(fileURLWithPath: "/usr/sbin/lsof"), ["-a", "-p", String(pid), "-d", "cwd", "-Fn"])
        let directory = cwd?.output.split(whereSeparator: \.isNewline).first { $0.hasPrefix("n") }?.dropFirst()
        return ["PID \(pid)", command?.output.trimmingCharacters(in: .whitespacesAndNewlines), directory.map(String.init)]
            .compactMap { $0 }.joined(separator: "\n")
    }
    return LaunchError(message: ([localized("Orbit 的端口 \(port) 已被占用。", "Orbit’s port \(port) is already in use.")] + details)
        .joined(separator: "\n\n"))
}

private struct OrbitInstallation {
    let node: URL
    let entry: URL
    let config: URL

    init() throws {
        let fileManager = FileManager.default
        let root = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Orbit")
        entry = root.appendingPathComponent("orbit.mjs")
        config = root.appendingPathComponent("loader.json")
        guard let nodeFile = Bundle.main.url(forResource: "orbit-node", withExtension: "txt"),
              let nodePath = try? String(contentsOf: nodeFile, encoding: .utf8).trimmingCharacters(in: .newlines),
              fileManager.isExecutableFile(atPath: nodePath),
              fileManager.isReadableFile(atPath: entry.path),
              let data = try? Data(contentsOf: config),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let plugins = manifest["plugins"] as? [[String: Any]],
              plugins.contains(where: { $0["id"] as? String == "codex-acceptance" && $0["enabled"] as? Bool == true }) else {
            throw LaunchError(message: localized("找不到可用的 Orbit 或已启用的 ThreadOK 插件。请检查本机安装。", "An enabled ThreadOK plugin and a working Orbit installation are required."))
        }
        node = URL(fileURLWithPath: nodePath)
    }

    func attach() throws {
        let result = try run(node, [entry.path, "start", "--config", config.path, "--port", port, "--attach"])
        guard result.status == 0 else {
            throw LaunchError(message: result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

@MainActor
private final class Launcher: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                try await openWithAcceptance()
            } catch {
                launchLog.error("Unable to connect the acceptance extension: \(error.localizedDescription)")
                showError(error)
            }
            NSApp.terminate(nil)
        }
    }

    private func openWithAcceptance() async throws {
        let orbit = try OrbitInstallation()
        // Match Orbit's installation lookup so the app we start is the app it can attach to.
        let appLocations = [
            URL(fileURLWithPath: "/Applications/Codex.app"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Codex.app"),
            URL(fileURLWithPath: "/Applications/ChatGPT.app"),
        ]
        guard let appURL = appLocations.first(where: { Bundle(url: $0)?.bundleIdentifier == chatGPTBundleID }) else {
            throw LaunchError(message: localized("请先安装官方 ChatGPT 桌面应用。", "Install the official ChatGPT desktop app first."))
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: chatGPTBundleID).filter {
            $0.bundleURL?.standardizedFileURL.path == appURL.standardizedFileURL.path
        }
        let owners = try listeners()
        if !owners.isEmpty {
            guard running.contains(where: { owners.contains($0.processIdentifier) }) else {
                throw reportPortConflict(owners)
            }
            try await Task.detached { try orbit.attach() }.value
            launchLog.notice("Orbit attached to an existing instance.")
            running.first(where: { owners.contains($0.processIdentifier) })?.activate()
            return
        }
        if !running.isEmpty {
            launchLog.notice("Waiting for confirmation to reopen ChatGPT.")
            let alert = NSAlert()
            alert.messageText = localized("重新打开 ChatGPT？", "Reopen ChatGPT?")
            alert.informativeText = localized(
                "ChatGPT 已经打开。手头的任务结束后，可以重新打开来启用侧栏验收标签。",
                "ChatGPT is already open. When your active tasks are done, reopen it to enable acceptance labels."
            )
            alert.addButton(withTitle: localized("重新打开", "Reopen"))
            alert.addButton(withTitle: localized("稍后", "Later"))
            guard present(alert) == .alertFirstButtonReturn else {
                launchLog.notice("Reopening deferred.")
                return
            }
            let pids = running.map(\.processIdentifier)
            guard running.allSatisfy({ hasExited($0.processIdentifier) || $0.terminate() }) else {
                throw LaunchError(message: localized("ChatGPT 未退出。可以用 ⌘Q 退出后再点这个图标。", "ChatGPT did not quit. You can press ⌘Q and try this launcher again."))
            }
            for _ in 0..<60 {
                if pids.allSatisfy(hasExited) { break }
                try await Task.sleep(for: .milliseconds(250))
            }
            guard pids.allSatisfy(hasExited) else {
                throw LaunchError(message: localized("ChatGPT 仍在等待退出。请检查它有没有弹窗。", "ChatGPT is still waiting to quit. Check whether it has an open prompt."))
            }
        }
        let newOwners = try listeners()
        guard newOwners.isEmpty else { throw reportPortConflict(newOwners) }

        let config = NSWorkspace.OpenConfiguration()
        config.allowsRunningApplicationSubstitution = false
        config.arguments = ["--remote-debugging-address=127.0.0.1", "--remote-debugging-port=\(port)"]
        launchLog.notice("Opening ChatGPT through Launch Services.")
        let app = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
        let appPID = app.processIdentifier
        try await Task.detached {
            for _ in 0..<50 {
                let owners = try listeners()
                if owners.contains(appPID) {
                    try orbit.attach()
                    launchLog.notice("Orbit attached to the newly launched instance.")
                    return
                }
                if !owners.isEmpty { throw reportPortConflict(owners) }
                try await Task.sleep(for: .milliseconds(400))
            }
            throw LaunchError(message: localized("ChatGPT 已打开，但侧栏扩展连接超时。", "ChatGPT opened, but its sidebar extension connection timed out."))
        }.value
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = localized("无法启用验收标签", "Could not enable acceptance labels")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: localized("好", "OK"))
        _ = present(alert)
    }

    private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        return alert.runModal()
    }
}

@main
@MainActor
private enum OrbitLauncher {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--check" {
            do {
                _ = try OrbitInstallation()
                print("Orbit and the enabled acceptance plugin are available.")
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
            return
        }
        let app = NSApplication.shared
        let launcher = Launcher()
        app.delegate = launcher
        withExtendedLifetime(launcher) { app.run() }
    }
}
