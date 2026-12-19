import XCTest
@testable import WorkoutCore

final class FanAutoTests: XCTestCase {
    /// Heart rate 100–150 bpm, power 50–100 % FTP, lowest speed 20 %.
    let standard = FanAuto.Settings.standard

    func testPowerMapping() {
        XCTAssertEqual(FanAuto.speed(powerFraction: 0), 20)
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.5), 20)
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.75), 60)
        XCTAssertEqual(FanAuto.speed(powerFraction: 1.0), 100)
        XCTAssertEqual(FanAuto.speed(powerFraction: 1.3), 100)
    }

    func testPowerMappingFollowsSettings() {
        var s = standard
        s.fullPowerPercent = 90          // full speed sooner
        s.minimum = 0                    // off when easy
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.4, settings: s), 0)
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.7, settings: s), 50)
        XCTAssertEqual(FanAuto.speed(powerFraction: 0.9, settings: s), 100)
    }

    func testHeartRateMapping() {
        XCTAssertEqual(FanAuto.speed(heartRate: 90), 20)
        XCTAssertEqual(FanAuto.speed(heartRate: 125), 60)
        XCTAssertEqual(FanAuto.speed(heartRate: 150), 100)
        XCTAssertEqual(FanAuto.speed(heartRate: 180), 100)
    }

    func testSendsFirstSpeedThenOnlyRealChanges() {
        var fan = FanAuto(source: .power, ftp: 200)
        XCTAssertEqual(fan.update(power: 150, heartRate: 0), 60)   // 75 % FTP
        for _ in 0..<30 { XCTAssertNil(fan.update(power: 150, heartRate: 0)) }
    }

    func testBigChangeGoesAtOnceSmallChangeWaits() {
        var fan = FanAuto(source: .heartRate, ftp: 200)
        XCTAssertEqual(fan.update(power: 0, heartRate: 125), 60)
        XCTAssertEqual(fan.update(power: 0, heartRate: 135), 75)   // +15: at once
        // +5 (138 bpm → 80 %) waits settleSeconds.
        var sent: [Int] = []
        for _ in 0..<FanAuto.settleSeconds { if let s = fan.update(power: 0, heartRate: 138) { sent.append(s) } }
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

    func testEffortTakesTheHigherSpeed() {
        // Start of a hard interval: power is high, heart rate still low.
        var fan = FanAuto(source: .effort, ftp: 200)
        XCTAssertEqual(fan.update(power: 200, heartRate: 100), 100)
        // Recovery: power easy, heart rate still up → heart rate wins.
        var recovering = FanAuto(source: .effort, ftp: 200)
        XCTAssertEqual(recovering.update(power: 80, heartRate: 140), 85)
        // No heart rate: power alone.
        var noStrap = FanAuto(source: .effort, ftp: 200)
        XCTAssertEqual(noStrap.update(power: 150, heartRate: 0), 60)
    }
}
