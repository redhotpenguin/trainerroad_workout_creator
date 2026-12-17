import XCTest
@testable import TrainerKit

/// Byte fixtures captured from the rider's KICKR BIKE and TICKR FIT
/// (docs/DEVICES.md), plus hand-built frames for fields they didn't send.
final class MeasurementTests: XCTestCase {
    private func hex(_ s: String) -> Data {
        Data(stride(from: 0, to: s.count, by: 2).map {
            UInt8(s[s.index(s.startIndex, offsetBy: $0)...].prefix(2), radix: 16)!
        })
    }

    func testIndoorBikeDataFromKickrBikeIdle() {
        let d = IndoorBikeData(hex("4400000000000000"))!
        XCTAssertFalse(d.moreData)
        XCTAssertEqual(d.speedKmh, 0)
        XCTAssertEqual(d.cadence, 0)
        XCTAssertEqual(d.power, 0)
        XCTAssertNil(d.heartRate)
    }

    func testIndoorBikeDataRiding() {
        // flags 0x0044; speed 32.10 km/h (0x0C8A), cadence 90 rpm (180 = 0x00B4), power 251 W (0x00FB)
        let d = IndoorBikeData(hex("44008a0cb400fb00"))!
        XCTAssertEqual(d.speedKmh!, 32.10, accuracy: 0.001)
        XCTAssertEqual(d.cadence, 90)
        XCTAssertEqual(d.power, 251)
    }

    func testIndoorBikeDataMoreDataMergesAndTruncationFails() {
        let first = IndoorBikeData(hex("4500b400fb00"))!          // more data; cadence + power, no speed
        XCTAssertTrue(first.moreData)
        XCTAssertNil(first.speedKmh)
        let second = IndoorBikeData(hex("0002" + "8a0c" + "96"))!  // speed + HR 150
        let merged = first.merging(second)
        XCTAssertEqual(merged.power, 251)
        XCTAssertEqual(merged.heartRate, 150)
        XCTAssertEqual(merged.cadence, 90)
        XCTAssertNil(IndoorBikeData(hex("4400000000")))
    }

    func testCyclingPowerFromKickrBike() {
        let m = CyclingPowerMeasurement(hex("3c000000a3183c00000083a71400854e"))!
        XCTAssertEqual(m.power, 0)
        XCTAssertEqual(m.crankRevolutions, 20)
        XCTAssertEqual(m.crankEventTime, 0x4E85)
    }

    func testCrankCadenceIncludingWraparoundAndStop() {
        var c = CrankCadence()
        _ = c.update(revolutions: 65535, eventTime: 65000)
        // 1.5 revs per second → 90 rpm; both counters wrap.
        XCTAssertEqual(c.update(revolutions: 2, eventTime: UInt16((65000 + 2048) % 65536)), 90, accuracy: 0.01)
        for _ in 0..<7 { _ = c.update(revolutions: 2, eventTime: 1512) }
        XCTAssertEqual(c.update(revolutions: 2, eventTime: 1512), 0)
    }

    func testHeartRateFromTickrFit() {
        let m = HeartRateMeasurement(hex("0645"))!
        XCTAssertEqual(m.bpm, 69)
        XCTAssertEqual(m.contact, true)
        XCTAssertEqual(m.rrIntervals, [])
        // 16-bit HR with RR intervals (chest strap).
        let s = HeartRateMeasurement(hex("11" + "9600" + "0004" + "0002"))!
        XCTAssertEqual(s.bpm, 150)
        XCTAssertEqual(s.rrIntervals, [1000, 500])
    }

    func testFeaturesAndPowerRangeFromKickrBike() {
        let f = FTMSFeatures(hex("0240000008600000"))!
        XCTAssertTrue(f.reportsCadence)
        XCTAssertTrue(f.reportsPower)
        XCTAssertTrue(f.supportsPowerTarget)
        XCTAssertTrue(f.supportsSimulation)
        let r = PowerRange(hex("0000c4090100"))!
        XCTAssertEqual(r.maximum, 2500)
        XCTAssertEqual(r.clamp(3000), 2500)
        XCTAssertEqual(r.clamp(-5), 0)
        XCTAssertEqual(r.clamp(276), 276)
    }

    func testControlPointCommandsAndResponses() {
        XCTAssertEqual(FTMSCommand.requestControl.bytes, Data([0x00]))
        XCTAssertEqual(FTMSCommand.setTargetPower(276).bytes, Data([0x05, 0x14, 0x01]))
        XCTAssertEqual(FTMSCommand.stop.bytes, Data([0x08, 0x01]))
        XCTAssertEqual(FTMSCommand.simulation(windSpeed: 0, grade: 5, crr: 0.004, cw: 0.51).bytes,
                       Data([0x11, 0, 0, 0xF4, 0x01, 40, 51]))
        let ok = FTMSResponse(Data([0x80, 0x05, 0x01]))!
        XCTAssertEqual(ok.opCode, 0x05)
        XCTAssertEqual(ok.result, .success)
        XCTAssertNil(FTMSResponse(Data([0x05, 0x01])))
    }
}
