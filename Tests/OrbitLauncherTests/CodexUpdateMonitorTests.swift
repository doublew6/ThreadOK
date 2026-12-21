import XCTest
@testable import OrbitLauncher

final class CodexUpdateMonitorTests: XCTestCase {
    private let previous = CodexBuild(version: "26.1204.9", build: "90")
    private let updated = CodexBuild(version: "26.1204.10", build: "100")

    func testFirstLaunchEstablishesBaselineWithoutReopening() {
        XCTAssertEqual(action(previous: nil, launched: updated), .remember)
    }

    func testFreshUpgradeRequestsReopenAndSameBuildDoesNotRepeatIt() {
        XCTAssertEqual(action(previous: previous, launched: updated), .reopen)
        XCTAssertEqual(action(previous: updated, launched: updated), .ignore)
    }

    func testNewBuildWithTheSameVersionAlsoRequestsReopen() {
        let rebuilt = CodexBuild(version: previous.version, build: "101")
        XCTAssertEqual(action(previous: previous, launched: rebuilt), .reopen)
    }

    func testLaunchThroughThreadOKConsumesTheUpgradeWithoutReopeningAgain() {
        XCTAssertEqual(action(previous: previous, launched: updated, usesThreadOK: true), .remember)
    }

    func testDoesNotReopenAnOlderBuildOrAnAlreadyRunningWindow() {
        XCTAssertEqual(action(previous: updated, launched: previous), .remember)
        XCTAssertEqual(action(previous: previous, launched: updated, launchAge: 60), .ignore)
    }

    func testAlwaysModeReopensAnOrdinaryManualLaunchOfTheSameBuild() {
        XCTAssertEqual(action(previous: updated, launched: updated, reopenEveryLaunch: true), .reopen)
        XCTAssertEqual(action(previous: nil, launched: updated, reopenEveryLaunch: true), .reopen)
        XCTAssertEqual(action(previous: updated, launched: updated, usesThreadOK: true, reopenEveryLaunch: true), .ignore)
        XCTAssertEqual(action(previous: updated, launched: updated, launchAge: 60, reopenEveryLaunch: true), .ignore)
    }

    func testBootRecoveryRecognizesNewSessionEvenAfterDelayedLogin() {
        XCTAssertTrue(CodexBootRecovery.shouldRecover(previousSession: "previous", currentSession: "current", uptime: 7200))
        XCTAssertFalse(CodexBootRecovery.shouldRecover(previousSession: "current", currentSession: "current", uptime: 120))
        XCTAssertTrue(CodexBootRecovery.shouldRecover(previousSession: nil, currentSession: "current", uptime: 240))
        XCTAssertFalse(CodexBootRecovery.shouldRecover(previousSession: nil, currentSession: "current", uptime: 7200))
    }

    func testStartupRecoveryIncludesCodexRestoredBeforeTheLoginAgent() {
        XCTAssertEqual(action(previous: updated, launched: updated, launchAge: 120, reopenEveryLaunch: true, recoveringAfterBoot: true), .reopen)
        XCTAssertEqual(action(previous: previous, launched: updated, launchAge: 120, usesThreadOK: true, reopenEveryLaunch: true, recoveringAfterBoot: true), .remember)
        XCTAssertEqual(action(previous: updated, launched: updated, launchAge: 301, reopenEveryLaunch: true, recoveringAfterBoot: true), .ignore)
        XCTAssertEqual(action(previous: previous, launched: updated, launchAge: 120, recoveringAfterBoot: true), .ignore)
        XCTAssertEqual(action(previous: updated, launched: updated, launchAge: 120, reopenEveryLaunch: true), .ignore)
    }

    func testAutomaticReopenIgnoresDuplicateEventsAndBacksOffAfterFailure() {
        var gate = CodexReopenGate()
        XCTAssertTrue(gate.begin(pid: 42, now: 10))
        XCTAssertFalse(gate.begin(pid: 42, now: 11))
        XCTAssertTrue(gate.begin(pid: 43, now: 20))
        gate.recordFailure(now: 70)
        XCTAssertFalse(gate.begin(pid: 44, now: 75))
        XCTAssertTrue(gate.begin(pid: 45, now: 130))
    }

    private func action(
        previous: CodexBuild?, launched: CodexBuild, launchAge: TimeInterval = 2, usesThreadOK: Bool = false,
        reopenEveryLaunch: Bool = false, recoveringAfterBoot: Bool = false
    ) -> CodexLaunchAction {
        CodexLaunchAction.decide(
            previous: previous, launched: launched, launchAge: launchAge, usesThreadOK: usesThreadOK,
            reopenEveryLaunch: reopenEveryLaunch, recoveringAfterBoot: recoveringAfterBoot
        )
    }
}
