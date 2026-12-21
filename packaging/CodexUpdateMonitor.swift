import AppKit
import Foundation
import OSLog

struct CodexBuild: Codable, Equatable {
    let version: String
    let build: String

    init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    init?(contentsOf application: URL) {
        let url = application.appendingPathComponent("Contents/Info.plist")
        guard let bytes = try? Data(contentsOf: url),
              let info = (try? PropertyListSerialization.propertyList(from: bytes, format: nil)) as? [String: Any],
              let version = info["CFBundleShortVersionString"] as? String, !version.isEmpty,
              let build = info["CFBundleVersion"] as? String, !build.isEmpty else { return nil }
        self.init(version: version, build: build)
    }

    func isNewer(than previous: CodexBuild) -> Bool {
        let versionOrder = version.compare(previous.version, options: .numeric)
        if versionOrder != .orderedSame { return versionOrder == .orderedDescending }
        return build.compare(previous.build, options: .numeric) == .orderedDescending
    }
}

enum CodexLaunchAction: Equatable {
    case ignore, remember, reopen

    static func decide(
        previous: CodexBuild?, launched: CodexBuild, launchAge: TimeInterval, usesThreadOK: Bool,
        reopenEveryLaunch: Bool = false, recoveringAfterBoot: Bool = false
    ) -> Self {
        let maximumLaunchAge: TimeInterval = reopenEveryLaunch && recoveringAfterBoot ? 300 : 20
        guard (0...maximumLaunchAge).contains(launchAge) else { return .ignore }
        if reopenEveryLaunch && !usesThreadOK { return .reopen }
        guard previous != launched else { return .ignore }
        guard let previous, launched.isNewer(than: previous), !usesThreadOK else { return .remember }
        return .reopen
    }
}

struct CodexBootRecovery {
    static func shouldRecover(previousSession: String?, currentSession: String?, uptime: TimeInterval) -> Bool {
        // A new boot can precede GUI login by hours. Use uptime only when a boot session is unavailable.
        if let previousSession, let currentSession {
            return previousSession != currentSession
        }
        return (0...600).contains(uptime)
    }
}

struct CodexReopenGate {
    private var attemptedPID: pid_t?
    private var retryAfter: TimeInterval = 0

    mutating func begin(pid: pid_t, now: TimeInterval) -> Bool {
        guard pid != attemptedPID, now >= retryAfter else { return false }
        attemptedPID = pid
        return true
    }

    mutating func recordFailure(now: TimeInterval) {
        // A fallback ordinary launch should remain usable if ThreadOK could not start.
        retryAfter = now + 60
    }
}

struct OrbitRepairGate {
    private var previousFailure: pid_t?
    private var nextAttempt: TimeInterval = 0

    mutating func shouldRepair(failedPID: pid_t?, now: TimeInterval) -> Bool {
        defer { previousFailure = failedPID }
        // Give Orbit's built-in reconnection a chance and avoid restart loops.
        guard let failedPID, previousFailure == failedPID, now >= nextAttempt else { return false }
        nextAttempt = now + 120
        return true
    }
}

@MainActor
final class CodexUpdateMonitor {
    private let log = Logger(subsystem: "app.codexacceptance.launcher", category: "update-monitor")
    private let preferences = UserDefaults(suiteName: "app.codexacceptance.update-monitor")
    private let buildKey = "lastObservedCodexBuild"
    private let bootSessionKey = "lastObservedBootSession"
    private let workspace = NSWorkspace.shared
    private let reopenEveryLaunch: Bool
    private let reopen: (NSRunningApplication) async throws -> Void
    private var observer: NSObjectProtocol?
    private var reopening = false
    private var repairGate = OrbitRepairGate()
    private var reopenGate = CodexReopenGate()

    init(reopenEveryLaunch: Bool, reopen: @escaping (NSRunningApplication) async throws -> Void) {
        self.reopenEveryLaunch = reopenEveryLaunch
        self.reopen = reopen
    }

    func start() {
        if previousBuild == nil,
           let url = installedCodexURL(), let build = CodexBuild(contentsOf: url) {
            remember(build)
        }
        observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in await self?.didLaunch(app) }
        }
        if reopenEveryLaunch {
            log.notice("Watching all Codex launches and stalled ThreadOK connections.")
        } else {
            log.notice("Watching for new Codex builds and stalled ThreadOK connections.")
        }
        Task { await watchOrbitConnection() }
        // Codex may already have started while macOS was loading login agents.
        let recoveringAfterBoot = reopenEveryLaunch && beginBootRecovery()
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: chatGPTBundleID) {
            Task { @MainActor in await self.didLaunch(app, recoveringAfterBoot: recoveringAfterBoot) }
        }
    }

    private func beginBootRecovery() -> Bool {
        let result = try? run(URL(fileURLWithPath: "/usr/sbin/sysctl"), ["-n", "kern.bootsessionuuid"])
        let output = result?.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentSession = result?.status == 0 && output?.isEmpty == false ? output : nil
        let previousSession = preferences?.string(forKey: bootSessionKey)
        if let currentSession {
            preferences?.set(currentSession, forKey: bootSessionKey)
        }
        return CodexBootRecovery.shouldRecover(
            previousSession: previousSession, currentSession: currentSession,
            uptime: ProcessInfo.processInfo.systemUptime
        )
    }

    private func watchOrbitConnection() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(8))
                guard !reopening else { continue }
                let failedPID: pid_t? = try await Task.detached {
                    guard let pid = try ownedCodexOrbitPID(), try OrbitInstallation().needsRepair() else { return nil }
                    return pid
                }.value
                guard !reopening,
                      repairGate.shouldRepair(failedPID: failedPID, now: ProcessInfo.processInfo.systemUptime),
                      let failedPID else { continue }
                let repaired = try await Task.detached {
                    guard try ownedCodexOrbitPID() == failedPID else { return false }
                    let orbit = try OrbitInstallation()
                    guard try orbit.needsRepair() else { return false }
                    try orbit.attach()
                    return true
                }.value
                if repaired { log.notice("Repaired a stalled ThreadOK connection.") }
            } catch is CancellationError {
                return
            } catch {
                log.error("ThreadOK connection check or repair failed: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    private var previousBuild: CodexBuild? {
        guard let data = preferences?.data(forKey: buildKey) else { return nil }
        return try? JSONDecoder().decode(CodexBuild.self, from: data)
    }

    private func remember(_ build: CodexBuild) {
        guard let data = try? JSONEncoder().encode(build) else { return }
        preferences?.set(data, forKey: buildKey)
    }

    private func didLaunch(_ app: NSRunningApplication, recoveringAfterBoot: Bool = false) async {
        guard !reopening, !app.isTerminated, app.bundleIdentifier == chatGPTBundleID,
              let url = app.bundleURL?.standardizedFileURL, url == installedCodexURL(),
              let launched = CodexBuild(contentsOf: url),
              let launchAge = app.launchDate.map({ Date().timeIntervalSince($0) }) else { return }
        let previous = previousBuild
        let action = CodexLaunchAction.decide(
            previous: previous, launched: launched,
            launchAge: launchAge, usesThreadOK: launchedWithThreadOK(app.processIdentifier),
            reopenEveryLaunch: reopenEveryLaunch, recoveringAfterBoot: recoveringAfterBoot
        )
        guard action != .ignore else { return }
        if previous != launched { remember(launched) }
        guard action == .reopen,
              reopenGate.begin(pid: app.processIdentifier, now: ProcessInfo.processInfo.systemUptime) else { return }
        reopening = true
        defer { reopening = false }
        do {
            log.notice("Ordinary Codex launch detected. Reopening with ThreadOK.")
            try await reopen(app)
            log.notice("Codex reconnected to ThreadOK after launch.")
        } catch {
            reopenGate.recordFailure(now: ProcessInfo.processInfo.systemUptime)
            log.error("Automatic reopen did not complete: \(error.localizedDescription, privacy: .private)")
            if NSRunningApplication.runningApplications(withBundleIdentifier: chatGPTBundleID).isEmpty {
                _ = try? await workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    private func launchedWithThreadOK(_ pid: pid_t) -> Bool {
        let command = try? run(URL(fileURLWithPath: "/bin/ps"), ["-p", String(pid), "-o", "command="])
        return command?.output.split(whereSeparator: \.isWhitespace).contains("--remote-debugging-port=9341") == true
    }
}
