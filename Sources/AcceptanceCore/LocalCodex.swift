import Darwin
import Foundation

public struct CodexChat: Decodable, Identifiable, Sendable {
    public let id: String
    public let createdAt: Int64?
    public let source: String?
    private let name: String?
    private let preview: String?

    public var title: String? { savedName ?? nonblank(preview) }
    public var canRename: Bool { savedName != nil }
    var savedName: String? { nonblank(name) }

    private func nonblank(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}

public enum CodexFailure: Error, Equatable, Sendable {
    case missingExecutable
    case launchFailed
    case timeout
    case invalidReply
    case requestFailed
    case missingTitle
    case renameUnconfirmed
    case openFailed
}

public actor LocalCodex {
    private let executable: URL?
    private let environment: [String: String]

    public init(executable: URL? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.executable = executable ?? Self.findExecutable(environment)
        self.environment = environment
    }

    public func recentChats(stateOnly: Bool = false) throws -> [CodexChat] {
        let server = try connect()
        let response: ThreadPage = try server.request("thread/list", ListThreads(useStateDbOnly: stateOnly))
        return response.data.filter { $0.title != nil && UUID(uuidString: $0.id) != nil }
    }

    public func setAcceptance(_ accepted: Bool, for chatID: String, in language: LabelLanguage) throws -> CodexChat {
        let server = try connect()
        let lookup = ReadThread(threadId: chatID)
        let before: ThreadResult = try server.request("thread/read", lookup)
        guard let title = before.thread.savedName else { throw CodexFailure.missingTitle }

        let updated = AcceptanceTitle(title).formatted(accepted: accepted, in: language)
        if updated == title { return before.thread }

        let _: Empty = try server.request("thread/name/set", SetName(threadId: chatID, name: updated))
        let after: ThreadResult = try server.request("thread/read", lookup)
        guard after.thread.savedName == updated else { throw CodexFailure.renameUnconfirmed }
        return after.thread
    }

    private func connect() throws -> AppServer {
        guard let executable else { throw CodexFailure.missingExecutable }
        let server = try AppServer(executable: executable, environment: environment)
        let _: Empty = try server.request(
            "initialize",
            Initialize(clientInfo: .init(name: "codex_acceptance", version: "0.1.0"))
        )
        try server.notifyInitialized()
        return server
    }

    private static func findExecutable(_ environment: [String: String]) -> URL? {
        let fileManager = FileManager.default
        if let override = environment["CODEX_ACCEPTANCE_CODEX_PATH"] {
            return fileManager.isExecutableFile(atPath: override) ? URL(fileURLWithPath: override) : nil
        }

        let appDirectories = ["/Applications", fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        let bundled = appDirectories.flatMap { directory in
            ["ChatGPT.app", "Codex.app"].flatMap { app in
                let prefix = "\(directory)/\(app)/Contents/Resources"
                return ["\(prefix)/codex-cli/CodexCLI.app/Contents/MacOS/codex", "\(prefix)/codex"]
            }
        }
        let pathDirectories = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let candidates = bundled + (pathDirectories + ["/opt/homebrew/bin", "/usr/local/bin"]).map { "\($0)/codex" }
        return candidates.first(where: fileManager.isExecutableFile(atPath:)).map { URL(fileURLWithPath: $0) }
    }
}

private struct Empty: Codable {}
private struct Initialize: Encodable {
    struct ClientInfo: Encodable {
        let name: String
        let version: String
    }
    let clientInfo: ClientInfo
}

private struct ListThreads: Encodable {
    let archived = false
    let limit = 40
    let sortKey = "recency_at"
    let sourceKinds = ["cli", "vscode", "appServer"]
    let modelProviders: [String] = []
    let useStateDbOnly: Bool
}

private struct ThreadPage: Decodable { let data: [CodexChat] }
private struct ThreadResult: Decodable { let thread: CodexChat }
private struct ReadThread: Encodable {
    let threadId: String
    let includeTurns = false
}
private struct SetName: Encodable {
    let threadId: String
    let name: String
}

final class AppServer {
    private struct Message<Params: Encodable>: Encodable {
        var id: Int?
        let method: String
        var params: Params?
    }

    private struct Envelope: Decodable {
        let id: Int?
    }

    private struct Reply<Result: Decodable>: Decodable {
        let result: Result?
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private var nextID = 0

    init(executable: URL, environment: [String: String]) throws {
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() }
        catch { throw CodexFailure.launchFailed }
        let inputDescriptor = input.fileHandleForWriting.fileDescriptor
        _ = fcntl(inputDescriptor, F_SETNOSIGPIPE, 1)
        _ = fcntl(inputDescriptor, F_SETFL, O_NONBLOCK)
    }

    deinit {
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }

    func notifyInitialized() throws {
        try send(Message<Empty>(method: "initialized"))
    }

    func request<Params: Encodable, Result: Decodable>(_ method: String, _ params: Params) throws -> Result {
        nextID += 1
        let id = nextID
        try send(Message(id: id, method: method, params: params))
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        let decoder = JSONDecoder()

        while ProcessInfo.processInfo.systemUptime < deadline {
            let line = try receiveLine(until: deadline)
            guard (try? decoder.decode(Envelope.self, from: line))?.id == id else { continue }
            guard let reply = try? decoder.decode(Reply<Result>.self, from: line) else {
                throw CodexFailure.invalidReply
            }
            guard let result = reply.result else { throw CodexFailure.requestFailed }
            return result
        }

        throw CodexFailure.timeout
    }

    private func send<Params: Encodable>(_ message: Message<Params>) throws {
        var bytes = try JSONEncoder().encode(message)
        bytes.append(0x0A)
        do { try input.fileHandleForWriting.write(contentsOf: bytes) }
        catch { throw CodexFailure.invalidReply }
    }

    private func receiveLine(until deadline: TimeInterval) throws -> Data {
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = Data(buffer[..<newline])
                buffer.removeSubrange(...newline)
                return line
            }

            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { throw CodexFailure.timeout }
            let handle = output.fileHandleForReading
            var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(max(1, remaining * 1000)))
            if ready == 0 { throw CodexFailure.timeout }
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw CodexFailure.invalidReply }

            let bytes = handle.availableData
            guard !bytes.isEmpty, buffer.count + bytes.count < 8_000_000 else { throw CodexFailure.invalidReply }
            buffer.append(bytes)
        }
    }
}
