import XCTest
@testable import WorkoutCore

final class UnitSystemTests: XCTestCase {
    func testImperialAndMetricConversions() {
        XCTAssertEqual(UnitSystem.imperial.speed(metersPerSecond: 10).value, 22.369, accuracy: 0.001)
        XCTAssertEqual(UnitSystem.metric.speed(metersPerSecond: 10).value, 36, accuracy: 0.001)
        XCTAssertEqual(UnitSystem.imperial.distance(meters: 1609.344).value, 1, accuracy: 1e-9)
        XCTAssertEqual(UnitSystem.imperial.weight(kilograms: 1).value, 2.20462, accuracy: 1e-5)
        XCTAssertEqual(UnitSystem.imperial.temperature(celsius: 100).value, 212, accuracy: 1e-9)
        XCTAssertEqual(UnitSystem.imperial.elevation(meters: 0.3048).value, 1, accuracy: 1e-9)
    }
}
