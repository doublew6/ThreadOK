import Foundation
import XCTest
@testable import AcceptanceCore

final class AcceptanceCoreTests: XCTestCase {
    func testRoundTripPreservesTitleAndReplacesPrefix() {
        let source = AcceptanceTitle("滑动添加活动 ✅")
        XCTAssertFalse(source.isMarked)
        XCTAssertEqual(source.formatted(accepted: true, in: .chinese), "【已验收】 滑动添加活动 ✅")

        let accepted = AcceptanceTitle("【已验收】 滑动添加活动 ✅")
        XCTAssertTrue(accepted.accepted)
        XCTAssertEqual(accepted.formatted(accepted: false, in: .english), "[Pending review] 滑动添加活动 ✅")
        XCTAssertEqual(
            AcceptanceTitle("[Pending review] 滑动添加活动 ✅").formatted(accepted: true, in: .english),
            "[Accepted] 滑动添加活动 ✅"
        )
    }

    func testLegacyMarkersAndOrdinaryTitles() {
        XCTAssertEqual(AcceptanceTitle("未检验 自动获取地点天气").original, "自动获取地点天气")
        XCTAssertTrue(AcceptanceTitle("已验收 滑动添加活动").accepted)
        XCTAssertEqual(AcceptanceTitle("已验收：滑动添加活动").original, "已验收：滑动添加活动")
        XCTAssertEqual(AcceptanceTitle("已验收任务列表").original, "已验收任务列表")
        XCTAssertEqual(AcceptanceTitle("Inspect [Accepted] status").original, "Inspect [Accepted] status")
        XCTAssertEqual(AcceptanceTitle("【待验收】   Keep indent").original, "  Keep indent")
    }

    func testDetectsNewDesktopChatOnceAfterItHasAName() throws {
        var detector = NewChatDetector(startedAt: 1_000)
        let old = try testChat(id: "old", createdAt: 999)
        let untitled = try testChat(id: "new", createdAt: 1_010, name: nil)
        let live = try testChat(id: "new", createdAt: 1_010)
        let cli = try testChat(id: "cli", createdAt: 1_020, source: "cli")

        XCTAssertNil(detector.newest(in: [cli, untitled, old], now: 1_021))
        XCTAssertEqual(detector.newest(in: [cli, live, old], now: 1_024)?.id, "new")
        XCTAssertNil(detector.newest(in: [live], now: 1_035))
    }

    func testIgnoresNewChatsWithStaleCreationTimes() throws {
        var detector = NewChatDetector(startedAt: 1_000)
        let stale = try testChat(id: "stale", createdAt: 1_010)
        XCTAssertNil(detector.newest(in: [stale], now: 1_300))
    }

    private func testChat(
        id: String, createdAt: Int64, name: String? = "Example chat", source: String = "vscode"
    ) throws -> CodexChat {
        var record: [String: Any] = ["id": id, "createdAt": createdAt, "source": source, "preview": "Example preview"]
        record["name"] = name
        return try JSONDecoder().decode(CodexChat.self, from: JSONSerialization.data(withJSONObject: record))
    }

    func testActualAppServerPersistsTitleInIsolatedHome() async throws {
        guard let executable = ProcessInfo.processInfo.environment["CODEX_ACCEPTANCE_TEST_CLI"] else {
            throw XCTSkip("Set CODEX_ACCEPTANCE_TEST_CLI to test against a real Codex CLI.")
        }

        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: fixture, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: fixture) }

        let environment = [
            "HOME": fixture.path,
            "CODEX_HOME": fixture.path,
            "CODEX_SQLITE_HOME": fixture.path,
            "PATH": "/usr/bin:/bin"
        ]
        let binary = URL(fileURLWithPath: executable)
        let threadID = try seedThread(binary: binary, environment: environment, fixture: fixture)
        let codex = LocalCodex(executable: binary, environment: environment)

        let accepted = try await codex.setAcceptance(true, for: threadID, in: .chinese)
        XCTAssertEqual(accepted.title, "【已验收】 Example chat")
        let pending = try await codex.setAcceptance(false, for: threadID, in: .english)
        XCTAssertEqual(pending.title, "[Pending review] Example chat")
        struct Read: Encodable {
            let threadId: String
            let includeTurns = false
        }
        let reopened = try fixtureServer(binary: binary, environment: environment)
        let persisted: ThreadReply = try reopened.request("thread/read", Read(threadId: threadID))
        XCTAssertEqual(persisted.thread.title, "[Pending review] Example chat")
    }

    private struct Empty: Codable {}
    private struct ThreadReply: Decodable { let thread: CodexChat }

    private func fixtureServer(binary: URL, environment: [String: String]) throws -> AppServer {
        struct Initialize: Encodable {
            struct ClientInfo: Encodable {
                let name = "codex_acceptance_test"
                let version = "0.1.0"
            }
            let clientInfo = ClientInfo()
        }

        let server = try AppServer(executable: binary, environment: environment)
        let _: Empty = try server.request("initialize", Initialize())
        try server.notifyInitialized()
        return server
    }

    private func seedThread(binary: URL, environment: [String: String], fixture: URL) throws -> String {
        struct Start: Encodable { let cwd: String }
        struct SetName: Encodable {
            let threadId: String
            let name: String
        }
        let server = try fixtureServer(binary: binary, environment: environment)
        let result: ThreadReply = try server.request("thread/start", Start(cwd: fixture.path))
        let _: Empty = try server.request("thread/name/set", SetName(threadId: result.thread.id, name: "Example chat"))
        return result.thread.id
    }
}
