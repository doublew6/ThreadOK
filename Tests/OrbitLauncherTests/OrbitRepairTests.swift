import XCTest
@testable import OrbitLauncher

final class OrbitRepairTests: XCTestCase {
    func testRepeatedInactiveSidebarRequestsRepairWithCooldown() {
        var gate = OrbitRepairGate()
        XCTAssertFalse(gate.shouldRepair(failedPID: 42, now: 10))
        XCTAssertTrue(gate.shouldRepair(failedPID: 42, now: 18))
        XCTAssertFalse(gate.shouldRepair(failedPID: 42, now: 26))
        XCTAssertTrue(gate.shouldRepair(failedPID: 42, now: 138))
    }

    func testARecoveredOrReplacedWindowDoesNotTriggerRepair() {
        var gate = OrbitRepairGate()
        XCTAssertFalse(gate.shouldRepair(failedPID: 42, now: 10))
        XCTAssertFalse(gate.shouldRepair(failedPID: nil, now: 18))
        XCTAssertFalse(gate.shouldRepair(failedPID: 42, now: 26))
        XCTAssertFalse(gate.shouldRepair(failedPID: 43, now: 34))
    }

    func testOrbitStatusOnlyFlagsItsInactivePluginOrAnUnownedDaemon() throws {
        func check(_ json: String, _ expected: Bool) throws {
            let status = try JSONDecoder().decode(OrbitStatus.self, from: Data(json.utf8))
            XCTAssertEqual(status.needsRepair, expected)
        }
        try check(#"{"daemon":{"running":true},"windows":[{"plugins":[{"id":"codex-acceptance","state":"inactive"}]}]}"#, true)
        try check(#"{"daemon":{"running":true},"windows":[{"plugins":[{"id":"another-plugin","state":"inactive"},{"id":"codex-acceptance","state":"active"}]}]}"#, false)
        try check(#"{"daemon":{"running":false},"windows":[]}"#, true)
        try check(#"{"daemon":{"running":false,"conflict":true},"windows":[]}"#, false)
    }
}
