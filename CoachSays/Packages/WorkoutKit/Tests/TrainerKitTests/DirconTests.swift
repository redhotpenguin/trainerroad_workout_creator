import XCTest
@testable import TrainerKit

final class DirconTests: XCTestCase {
    func testEncodeDiscoverServices() {
        let m = Dircon.Message(id: .discoverServices, sequence: 1)
        XCTAssertEqual(m.encoded, Data([1, 1, 1, 0, 0, 0]))
    }

    func testEnableNotificationsBody() {
        let body = Dircon.uuidBytes(GATT.indoorBikeData) + Data([1])
        let m = Dircon.Message(id: .enableNotifications, sequence: 7, body: body)
        XCTAssertEqual(m.encoded.prefix(6), Data([1, 5, 7, 0, 0, 17]))
        XCTAssertEqual(Dircon.uuid(from: m.encoded.dropFirst(6)), GATT.indoorBikeData)
    }

    func testDecoderHandlesSplitAndCoalescedMessages() {
        let notify = Dircon.Message(id: .notification, sequence: 0,
                                    body: Dircon.uuidBytes(GATT.indoorBikeData) + Data([0x44, 0, 0, 0, 0, 0, 0, 0]))
        let reply = Dircon.Message(id: .read, sequence: 3, body: Dircon.uuidBytes(GATT.ftmsFeature))
        let stream = notify.encoded + reply.encoded
        var d = Dircon.Decoder()
        XCTAssertEqual(d.feed(stream.prefix(10)), [])
        let out = d.feed(stream.dropFirst(10))
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].messageID, .notification)
        let (uuid, value) = Dircon.splitValue(out[0].body)!
        XCTAssertEqual(uuid, GATT.indoorBikeData)
        XCTAssertEqual(IndoorBikeData(value)?.power, 0)
        XCTAssertEqual(out[1].sequence, 3)
    }

    func testParseServicesAndCharacteristics() {
        let services = Dircon.parseServices(Dircon.uuidBytes(GATT.cyclingPower) + Dircon.uuidBytes(GATT.fitnessMachine))
        XCTAssertEqual(services, [GATT.cyclingPower, GATT.fitnessMachine])
        let body = Dircon.uuidBytes(GATT.fitnessMachine)
            + Dircon.uuidBytes(GATT.indoorBikeData) + Data([0x04])
            + Dircon.uuidBytes(GATT.ftmsControlPoint) + Data([0x06])
        let chars = Dircon.parseCharacteristics(body)
        XCTAssertEqual(chars.map(\.uuid), [GATT.indoorBikeData, GATT.ftmsControlPoint])
        XCTAssertTrue(chars[0].canNotify)
        XCTAssertTrue(chars[1].canWrite && chars[1].canNotify)
        XCTAssertEqual(GATT.shortForm(GATT.indoorBikeData), 0x2AD2)
    }
}
