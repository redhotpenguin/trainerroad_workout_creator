import XCTest
@testable import TrainerKit

final class TrainerDecoderTests: XCTestCase {
    func testFTMSWinsAndCyclingPowerFillsInWhenFTMSIsQuiet() {
        var d = TrainerDecoder()
        let t0 = Date(timeIntervalSince1970: 1000)
        let ftms = Data([0x44, 0x00, 0x8a, 0x0c, 0xb4, 0x00, 0xfb, 0x00])
        let r = d.decode(characteristic: GATT.indoorBikeData, value: ftms, at: t0)
        XCTAssertEqual(r?.power, 251)
        XCTAssertEqual(r?.cadence, 90)
        // Cycling Power right after FTMS is ignored…
        let cp = Data([0x20, 0x00, 0xf0, 0x00, 0x14, 0x00, 0x00, 0x00])   // crank data, 240 W
        XCTAssertNil(d.decode(characteristic: GATT.cyclingPowerMeasurement, value: cp, at: t0.addingTimeInterval(1)))
        // …but used once FTMS has been silent for 3 s.
        let later = d.decode(characteristic: GATT.cyclingPowerMeasurement, value: cp, at: t0.addingTimeInterval(5))
        XCTAssertEqual(later?.power, 240)
    }

    func testMoreDataIsHeldUntilTheSampleIsComplete() {
        var d = TrainerDecoder()
        XCTAssertNil(d.decode(characteristic: GATT.indoorBikeData, value: Data([0x45, 0x00, 0xb4, 0x00, 0xfb, 0x00])))
        let r = d.decode(characteristic: GATT.indoorBikeData, value: Data([0x00, 0x00, 0x8a, 0x0c]))
        XCTAssertEqual(r?.power, 251)
        XCTAssertEqual(r?.speedKmh ?? 0, 32.1, accuracy: 0.001)
    }
}
