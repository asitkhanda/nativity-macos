import XCTest

final class HotkeyGestureTests: XCTestCase {
    private var g = HotkeyGesture()

    override func setUp() { g = HotkeyGesture() }

    func testPressWhileSettledBeginsHeldRecording() {
        XCTAssertEqual(g.keyDown(at: 10, stage: .settled, mode: .hold), .begin(locked: false))
    }

    func testPressInToggleModeBeginsLockedRecording() {
        XCTAssertEqual(g.keyDown(at: 10, stage: .settled, mode: .toggle), .begin(locked: true))
    }

    func testLongHoldThenReleaseFinishes() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        XCTAssertEqual(g.keyUp(at: 11, stage: .listening, mode: .hold), .requestFinish)
    }

    func testReleaseInToggleModeDoesNothing() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .toggle)
        XCTAssertEqual(g.keyUp(at: 10.1, stage: .listening, mode: .toggle), .none)
    }

    func testQuickTapArmsTheWindowAndLaterCancels() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        XCTAssertEqual(g.keyUp(at: 10.1, stage: .listening, mode: .hold), .armTapWindow)
        XCTAssertTrue(g.tapPending)
        XCTAssertEqual(g.tapWindowExpired(), .cancel)
        XCTAssertFalse(g.tapPending)
        XCTAssertEqual(g.tapWindowExpired(), .none)
    }

    func testDoubleTapLocksHandsFree() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        _ = g.keyUp(at: 10.1, stage: .listening, mode: .hold)
        XCTAssertEqual(g.keyDown(at: 10.25, stage: .listening, mode: .hold), .lock)
        XCTAssertFalse(g.tapPending)
        // The release of that second tap is swallowed, and does not finish the recording.
        XCTAssertEqual(g.keyUp(at: 10.3, stage: .listening, mode: .hold), .none)
    }

    func testDoubleTapWhileStartingLocksOnceStarted() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        _ = g.keyUp(at: 10.1, stage: .starting, mode: .hold)
        XCTAssertEqual(g.keyDown(at: 10.25, stage: .starting, mode: .hold), .none)
        XCTAssertTrue(g.takeLockWhenStarted())
        XCTAssertFalse(g.takeLockWhenStarted())
    }

    func testSecondTapTooLateDoesNotLock() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        _ = g.keyUp(at: 10.1, stage: .listening, mode: .hold)
        XCTAssertEqual(g.keyDown(at: 10.1 + HotkeyGesture.doubleTapSeconds + 0.2, stage: .listening, mode: .hold), .none)
    }

    func testPressAgainWhileStartingCancels() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        XCTAssertEqual(g.keyDown(at: 10.05, stage: .starting, mode: .hold), .cancel)
    }

    func testPressWhileLockedFinishesAndIgnoresItsRelease() {
        XCTAssertEqual(g.keyDown(at: 20, stage: .locked, mode: .hold), .finish)
        XCTAssertEqual(g.keyUp(at: 20.1, stage: .settled, mode: .hold), .none)
    }

    func testChordSoonAfterPressCancels() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        XCTAssertEqual(g.chord(at: 10.2, stage: .starting), .cancel)
    }

    func testChordLateOrWhenSettledDoesNothing() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        XCTAssertEqual(g.chord(at: 12, stage: .listening), .none)
        XCTAssertEqual(g.chord(at: 10.2, stage: .settled), .none)
    }

    func testStartedFromMenuIgnoresOldPressTime() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        g.startedElsewhere()
        XCTAssertEqual(g.chord(at: 10.2, stage: .listening), .none)
    }

    func testCancelForgetsAPendingTap() {
        _ = g.keyDown(at: 10, stage: .settled, mode: .hold)
        _ = g.keyUp(at: 10.1, stage: .listening, mode: .hold)
        g.cancelled()
        XCTAssertEqual(g.tapWindowExpired(), .none)
        XCTAssertEqual(g.keyDown(at: 10.2, stage: .listening, mode: .hold), .none)
    }
}
