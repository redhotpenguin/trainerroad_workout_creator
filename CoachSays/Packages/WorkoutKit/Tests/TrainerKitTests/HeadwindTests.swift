import XCTest
@testable import TrainerKit

final class HeadwindTests: XCTestCase {
    func testCommandBytes() {
        XCTAssertEqual(HeadwindCommand.manualMode.bytes, Data([0x04, 0x04]))
        XCTAssertEqual(HeadwindCommand.speed(40).bytes, Data([0x02, 0x28]))
        XCTAssertEqual(HeadwindCommand.speed(140).bytes, Data([0x02, 100]))
        XCTAssertEqual(HeadwindCommand.speed(-5).bytes, Data([0x02, 0]))
    }

    /// Captured from the rider's Headwind (firmware 2.0.43).
    func testStatus() {
        let s = HeadwindStatus(Data([0xFD, 0x01, 0x28, 0x04]))
        XCTAssertEqual(s?.speed, 40)
        XCTAssertEqual(s?.isManual, true)
        XCTAssertNil(HeadwindStatus(Data([0xFE, 0x02, 0x01, 0x28])))   // an ack, not status
        XCTAssertNil(HeadwindStatus(Data()))
    }
}
