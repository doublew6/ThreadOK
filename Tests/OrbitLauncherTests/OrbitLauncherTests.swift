import XCTest
@testable import OrbitLauncher

final class OrbitLauncherTests: XCTestCase {
    func testFreshAttachmentDoesNotRestartOrbit() throws {
        try check([
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"running"}"#)),
        ])
    }

    func testAlreadyRunningOrbitReconnectsToTheOpenCodexWindow() throws {
        try check([
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"already-running"}"#)),
            (["stop"], CommandResult(status: 0, output: "")),
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"running"}"#)),
        ])
    }

    func testReconnectContinuesIfOrbitReleasedOwnershipAfterStopTimedOut() throws {
        try check([
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"already-running"}"#)),
            (["stop"], CommandResult(status: 1, output: "Loader did not stop")),
            (["status"], CommandResult(status: 0, output: #"{"daemon":{"running":false,"pid":null}}"#)),
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"running"}"#)),
        ])
    }

    func testReconnectStopsOnAnOrbitOwnershipConflict() throws {
        try check([
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"already-running"}"#)),
            (["stop"], CommandResult(status: 1, output: "Ownership conflict")),
            (["status"], CommandResult(status: 0, output: #"{"daemon":{"running":false,"conflict":true}}"#)),
        ], expectedError: "Ownership conflict")
    }

    func testReconnectWaitsForTheDaemonToReleaseItsConnection() throws {
        try check([
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"already-running"}"#)),
            (["stop"], CommandResult(status: 1, output: "Loader did not stop")),
            (["status"], CommandResult(status: 0, output: #"{"daemon":{"running":true}}"#)),
            (["status"], CommandResult(status: 0, output: #"{"daemon":{"running":false}}"#)),
            (["start", "--attach"], CommandResult(status: 0, output: #"{"status":"running"}"#)),
        ])
    }

    private func check(
        _ steps: [([String], CommandResult)], expectedError: String? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        var commands: [[String]] = []
        do {
            try attachOrbit(waitBetweenChecks: {}) { command, arguments in
                let index = commands.count
                commands.append([command] + arguments)
                guard steps.indices.contains(index) else {
                    throw CocoaError(.fileReadUnknown)
                }
                return steps[index].1
            }
            XCTAssertNil(expectedError, "Expected attachment to fail", file: file, line: line)
        } catch {
            guard let expectedError else { throw error }
            XCTAssertEqual(error.localizedDescription, expectedError, file: file, line: line)
        }
        XCTAssertEqual(commands, steps.map { $0.0 }, file: file, line: line)
    }
}
