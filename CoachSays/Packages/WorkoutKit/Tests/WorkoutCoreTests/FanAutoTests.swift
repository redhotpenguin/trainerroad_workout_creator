import XCTest
@testable import WorkoutCore

final class FanAutoTests: XCTestCase {
    func testPowerMapping() {
        XCTAssertEqual(FanAuto.speed(powerFraction: 0), 20)
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.5), 20)
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.75), 60)
        XCTAssertEqual(FanAuto.speed(powerFraction: 1.0), 100)
        XCTAssertEqual(FanAuto.speed(powerFraction: 1.3), 100)
    }

    func testHeartRateMapping() {
        XCTAssertEqual(FanAuto.speed(heartRate: 90, low: 100, high: 170), 20)
        XCTAssertEqual(FanAuto.speed(heartRate: 135, low: 100, high: 170), 60)
        XCTAssertEqual(FanAuto.speed(heartRate: 180, low: 100, high: 170), 100)
    }

    func testSendsFirstSpeedThenOnlyRealChanges() {
        var fan = FanAuto(source: .power, ftp: 200)
        XCTAssertEqual(fan.update(power: 150, heartRate: 0), 60)   // 75 % FTP
        for _ in 0..<30 { XCTAssertNil(fan.update(power: 150, heartRate: 0)) }
    }

    func testBigChangeGoesAtOnceSmallChangeWaits() {
        var fan = FanAuto(source: .heartRate, ftp: 200)
        XCTAssertEqual(fan.update(power: 0, heartRate: 135), 60)
        XCTAssertEqual(fan.update(power: 0, heartRate: 150), 75)   // +15: at once
        // +5 (152 bpm → 80 %) waits settleSeconds.
        var sent: [Int] = []
        for _ in 0..<FanAuto.settleSeconds { if let s = fan.update(power: 0, heartRate: 152) { sent.append(s) } }
        XCTAssertEqual(sent, [80])
        XCTAssertEqual(fan.lastSent, 80)
    }

    func testPowerIsAveraged() {
        var fan = FanAuto(source: .power, ftp: 200)
        for _ in 0..<FanAuto.powerWindow { _ = fan.update(power: 100, heartRate: 0) }   // 50 % → 20
        // One 400 W second: the 10 s average is 130 W (65 %), so 45 %, not 100 %.
        XCTAssertEqual(fan.update(power: 400, heartRate: 0), 45)
    }

    func testNoHeartRateLeavesFanAlone() {
        var fan = FanAuto(source: .heartRate, ftp: 200)
        XCTAssertNil(fan.update(power: 200, heartRate: 0))
    }
}
