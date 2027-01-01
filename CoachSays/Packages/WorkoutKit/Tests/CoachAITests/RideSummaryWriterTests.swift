import XCTest
import WorkoutCore
@testable import CoachAI

final class RideSummaryWriterTests: XCTestCase {
    private func ride() -> (Ride, RideHighlights) {
        var samples: [RideSample] = []
        for t in 0..<1800 {
            let hard = t >= 600 && t % 360 < 180
            samples.append(RideSample(t: t, target: hard ? 240 : 100, power: hard ? 242 : 100, cadence: 90,
                                      heartRate: hard ? 160 : 120))
        }
        let ride = Ride(workoutGUID: nil, name: "5x3", workoutMRC: nil,
                        workoutPrompt: "warmup, then 5x3 min @120% FTP", ftp: 200, status: .completed,
                        elapsedSeconds: 1800, plannedSeconds: 1800,
                        summary: RideSummary(averagePower: 150, normalizedPower: 180, intensityFactor: 0.9, tss: 40,
                                             kilojoules: 270, averageHeartRate: 135, maxHeartRate: 165, averageCadence: 90))
        return (ride, RideHighlights(samples: samples, ftp: 200, wPrimeJoules: 20_000, thresholdHeartRate: 165))
    }

    func testRequestShapeAndFacts() throws {
        let (ride, h) = ride()
        let r = RideSummaryWriter.request(ride: ride, highlights: h)
        XCTAssertEqual(r["model"] as? String, "claude-haiku-5-5")
        XCTAssertEqual((r["output_config"] as? [String: Any])?["effort"] as? String, "low")
        let content = try XCTUnwrap((r["messages"] as? [[String: Any]])?.first?["content"] as? String)
        XCTAssertTrue(content.contains("Workout: 5x3"))
        XCTAssertTrue(content.contains("Plan: Coach says warmup, then 5x3 min @120% FTP"))
        XCTAssertTrue(content.contains("Ridden: 30:00 of 30:00 (complete)"))
        XCTAssertTrue(content.contains("NP 180 W"))
        XCTAssertTrue(content.contains("Power zones: "))
        XCTAssertTrue(content.contains("Heart-rate zones: "))
        XCTAssertTrue(content.contains("Lowest W′: "))
        XCTAssertFalse(content.contains("DFA"))   // no beat data
    }

    func testWriteReturnsTrimmedText() async throws {
        let (ride, h) = ride()
        let body = WorkoutBuilderTests.response(text: "  Solid **work**. Try six reps next time.\n")
        var client = AnthropicClient(apiKey: "sk-test") { request in
            (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!)
        }
        client.maxRetries = 0
        let text = try await RideSummaryWriter(client: client).write(ride: ride, highlights: h)
        XCTAssertEqual(text, "Solid work. Try six reps next time.")
    }
}
