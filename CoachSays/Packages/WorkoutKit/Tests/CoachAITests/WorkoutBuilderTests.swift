import XCTest
import WorkoutCore
@testable import CoachAI

final class WorkoutBuilderTests: XCTestCase {
    /// Claude's reply for "warmup, then 4x4 @120% FTP" (recorded shape).
    static let draftJSON = """
    {"name":"4x4 VO2","description":"Four VO2 max reps.","blocks":[
     {"repeat":1,"steps":[{"name":"Warmup","durationSeconds":600,"powerPercentStart":45,"powerPercentEnd":70,"cue":"Easy spin"}]},
     {"repeat":4,"steps":[
       {"name":"VO2 rep","durationSeconds":240,"powerPercentStart":120,"powerPercentEnd":120,"cue":"Go!"},
       {"name":"Recovery","durationSeconds":240,"powerPercentStart":50,"powerPercentEnd":50,"cue":""}]},
     {"repeat":1,"steps":[{"name":"Cooldown","durationSeconds":600,"powerPercentStart":40,"powerPercentEnd":40,"cue":""}]}
    ]}
    """

    static func response(text: String, stop: String = "end_turn") -> Data {
        let body: [String: Any] = ["id": "msg_1", "type": "message", "role": "assistant",
                                   "content": [["type": "text", "text": text]], "stop_reason": stop]
        return try! JSONSerialization.data(withJSONObject: body)
    }

    private func client(status: Int = 200, body: Data, headers: [String: String] = [:],
                        seen: (@Sendable (URLRequest) -> Void)? = nil) -> AnthropicClient {
        var c = AnthropicClient(apiKey: "sk-test") { request in
            seen?(request)
            return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        c.maxRetries = 0
        return c
    }

    func testRequestShape() throws {
        let r = WorkoutBuilder.request(prompt: "Coach says warmup, then 4x4 @120% FTP", ftp: 250)
        XCTAssertEqual(r["model"] as? String, "claude-haiku-5-5")
        let messages = try XCTUnwrap(r["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.first?["content"] as? String, "My FTP is 250 W.\n\nCoach says warmup, then 4x4 @120% FTP")
        let config = try XCTUnwrap(r["output_config"] as? [String: Any])
        XCTAssertEqual(config["effort"] as? String, "low")
        let format = try XCTUnwrap(config["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: r))
    }

    func testBuildSendsHeadersAndDecodesDraft() async throws {
        let box = RequestBox()
        let builder = WorkoutBuilder(client: client(body: Self.response(text: Self.draftJSON), seen: { box.request = $0 }))
        let draft = try await builder.build(prompt: "warmup, then 4x4 @120% FTP", ftp: 250)
        XCTAssertEqual(draft.name, "4x4 VO2")
        let request = try XCTUnwrap(box.request)
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "sk-test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
    }

    func testDraftBecomesARideableWorkout() throws {
        let draft = try WorkoutDraft.decode(Self.draftJSON)
        let details = try draft.details()
        XCTAssertEqual(details.intervals.count, 10)
        XCTAssertEqual(details.intervals.last?.endSeconds, 600 + 8 * 240 + 600)
        XCTAssertEqual(details.intervals[1].name, "VO2 rep 1")
        XCTAssertEqual(details.intervals[1].cues.first?.text, "Go!")
        XCTAssertEqual(details.intervals[0].power, 58)   // ramp 45→70
        // Describing it gives back the request, near enough to ask again
        // (the last recovery runs into the cooldown).
        XCTAssertEqual(WorkoutPrompt.describe(details),
                       "10 min warmup, then 4x4 min @120% FTP w/ 4 min easy, then 14 min cooldown")
    }

    func testInvalidDraftsAreRejected() throws {
        var draft = try WorkoutDraft.decode(Self.draftJSON)
        draft.blocks[0].steps[0].durationSeconds = 0
        XCTAssertThrowsError(try draft.details())
        draft = try WorkoutDraft.decode(Self.draftJSON)
        draft.blocks[1].repeatCount = 100
        draft.blocks[1].steps[0].durationSeconds = 600
        XCTAssertThrowsError(try draft.details()) { XCTAssertEqual($0 as? CoachAIError, .invalidWorkout("it's longer than 6 hours.")) }
    }

    func testStopReasonsAndHTTPErrors() async {
        let refused = WorkoutBuilder(client: client(body: Self.response(text: "", stop: "refusal")))
        await assertThrows(.refused) { _ = try await refused.build(prompt: "x", ftp: 200) }
        let cut = WorkoutBuilder(client: client(body: Self.response(text: "{\"name\"", stop: "max_tokens")))
        await assertThrows(.truncated) { _ = try await cut.build(prompt: "x", ftp: 200) }
        let badKey = client(status: 401, body: Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8))
        await assertThrows(.invalidKey) { try await badKey.testKey() }
        await assertThrows(.noKey) { try await AnthropicClient(apiKey: "  ").testKey() }
    }

    private func assertThrows(_ expected: CoachAIError, _ body: () async throws -> Void,
                              file: StaticString = #filePath, line: UInt = #line) async {
        do { try await body(); XCTFail("no error", file: file, line: line) }
        catch { XCTAssertEqual(error as? CoachAIError, expected, file: file, line: line) }
    }
}

private final class RequestBox: @unchecked Sendable { var request: URLRequest? }
