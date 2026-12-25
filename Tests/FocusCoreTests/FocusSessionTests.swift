import XCTest
@testable import FocusCore

final class FocusSessionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1000)

    func testCountdownUsesDeadline() throws {
        let session = try XCTUnwrap(FocusSession(task: "Read", minutes: 25, now: start))
        XCTAssertEqual(session.remaining(at: start), 1500)
        XCTAssertEqual(session.remaining(at: start.addingTimeInterval(59.1)), 1441)
        XCTAssertEqual(session.remaining(at: start.addingTimeInterval(1500)), 0)
        XCTAssertEqual(session.remaining(at: start.addingTimeInterval(7200)), 0)
        XCTAssertEqual(session.progress(at: start.addingTimeInterval(750)), 0.5)
        XCTAssertEqual(session.progress(at: start.addingTimeInterval(7200)), 1)
        XCTAssertEqual(session.remaining(at: start.addingTimeInterval(-60)), 1500)
    }

    func testResumePreservesRemainingSeconds() throws {
        let session = try XCTUnwrap(FocusSession(task: "Read", minutes: 25, now: start))
        let remaining = session.remaining(at: start.addingTimeInterval(75))
        let resumed = try XCTUnwrap(FocusSession(task: "Read", seconds: remaining,
                                                now: start.addingTimeInterval(600)))
        XCTAssertEqual(resumed.remaining(at: start.addingTimeInterval(600)), 1425)
        XCTAssertEqual(resumed.remaining(at: start.addingTimeInterval(601)), 1424)
        XCTAssertNil(FocusSession(task: "Read", seconds: 0))
    }

    func testValidationAndFormatting() {
        XCTAssertNil(FocusSession(task: "   ", minutes: 25, now: start))
        XCTAssertNil(FocusSession(task: "Read", minutes: 0, now: start))
        XCTAssertNil(FocusSession(task: "Read", minutes: 721, now: start))
        XCTAssertEqual(FocusSession(task: "  Read  ", minutes: 1, now: start)?.task, "Read")
        XCTAssertEqual(FocusSession.displayTime(1500), "25:00")
        XCTAssertEqual(FocusSession.displayTime(61), "01:01")
        XCTAssertEqual(FocusSession.displayTime(0), "00:00")
    }
}
