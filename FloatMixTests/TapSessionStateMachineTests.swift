import XCTest
@testable import FloatMix

final class TapSessionStateMachineTests: XCTestCase {
    func testHappyPath() throws {
        var sm = TapSessionStateMachine()
        try sm.beginStart()
        try sm.tapCreated()
        try sm.aggregateCreated()
        try sm.ioStarted()
        XCTAssertEqual(sm.phase, .running)
        try sm.beginStop()
        sm.finishedStop()
        XCTAssertEqual(sm.phase, .idle)
    }

    func testFailureFromCreateThenCleanup() throws {
        var sm = TapSessionStateMachine()
        try sm.beginStart()
        sm.fail("tap create failed")
        XCTAssertTrue(sm.isFailed)
        try sm.beginStop()
        sm.finishedStop()
        XCTAssertEqual(sm.phase, .idle)
    }

    func testInvalidDoubleStart() {
        var sm = TapSessionStateMachine()
        XCTAssertNoThrow(try sm.beginStart())
        XCTAssertThrowsError(try sm.beginStart())
    }
}
