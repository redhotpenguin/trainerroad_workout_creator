import Foundation
import WorkoutCore

/// Asks Claude for a 2–3 sentence write-up of a finished ride, from the
/// same numbers the summary card shows. Plain text, no markdown.
public struct RideSummaryWriter: Sendable {
    let client: AnthropicClient

    public init(client: AnthropicClient) {
        self.client = client
    }

    public func write(ride: Ride, highlights: RideHighlights) async throws -> String {
        let text = try await client.createMessage(Self.request(ride: ride, highlights: highlights)).finishedText()
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "**", with: "")
        guard !clean.isEmpty else { throw CoachAIError.badResponse("Claude didn't write a summary.") }
        return clean
    }

    // MARK: Request

    static func request(ride: Ride, highlights: RideHighlights) -> [String: Any] {
        [
            "model": AnthropicClient.model,
            "max_tokens": 400,
            "system": systemPrompt,
            "messages": [["role": "user", "content": facts(ride: ride, highlights: highlights)]],
            "output_config": ["effort": "low"],
        ]
    }

    static let systemPrompt = """
    You are the coach in Coach Says, an indoor cycling app. After each ride you \
    write a short note for the rider's summary card, which they may post to \
    Strava.

    Write 2 or 3 sentences, at most 55 words, in plain text (no markdown, lists \
    or emoji), speaking to the rider as "you". Say how the session went, point \
    to the one or two numbers that matter most for this workout, and end with \
    one concrete suggestion for next time. Use only the numbers given, and don't \
    repeat the workout description. If the ride was cut short, say so kindly.

    Terms: W′ is the rider's anaerobic reserve (100% is full); a "match" is a \
    hard effort that used at least a quarter of it. "On target" is the share of \
    time within 5% of the target power. HR recovery is the heart-rate drop in \
    the minute after hard reps (A is 40+ bpm, D under 20). DFA α1 zones: EASY is \
    below the aerobic threshold, AeT–AnT between thresholds, AnT+ at or above \
    the anaerobic threshold.
    """

    /// The ride as lines of facts.
    static func facts(ride: Ride, highlights h: RideHighlights) -> String {
        func clock(_ s: Int) -> String {
            s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                      : String(format: "%d:%02d", s / 60, s % 60)
        }
        func zones(_ names: [String], _ seconds: [Int]) -> String {
            zip(names, seconds).filter { $0.1 > 0 }.map { "\($0.0) \(clock($0.1))" }.joined(separator: ", ")
        }
        let s = ride.summary
        var lines = ["Workout: \(ride.name)"]
        if let p = ride.workoutPrompt, !p.isEmpty { lines.append("Plan: Coach says \(WorkoutPrompt.stripLead(p))") }
        let done = ride.elapsedSeconds >= ride.plannedSeconds - 5
        lines.append("Ridden: \(clock(ride.elapsedSeconds)) of \(clock(ride.plannedSeconds))\(done ? " (complete)" : " (stopped early)")")
        if ride.intensity != 1 { lines.append("Intensity: \(Int((ride.intensity * 100).rounded()))% of plan") }
        lines.append("FTP: \(ride.ftp) W")
        lines.append("NP \(s.normalizedPower) W, average \(s.averagePower) W, IF \(String(format: "%.2f", s.intensityFactor)), TSS \(s.tss), \(s.kilojoules) kJ")
        var avg: [String] = []
        if let hr = s.averageHeartRate { avg.append("average HR \(hr) bpm") }
        if let hr = s.maxHeartRate { avg.append("max HR \(hr) bpm") }
        if let c = s.averageCadence { avg.append("cadence \(c) rpm") }
        if !avg.isEmpty { lines.append(avg.joined(separator: ", ").prefix(1).uppercased() + avg.joined(separator: ", ").dropFirst()) }
        let peaks = RideHighlights.peakWindows.compactMap { w in
            h.peakPower[w].map { "\(w < 60 ? "\(w) s" : "\(w / 60) min") \($0) W" }
        }
        if !peaks.isEmpty { lines.append("Peak power: " + peaks.joined(separator: ", ")) }
        lines.append("Power zones: " + zones((1...7).map { "Z\($0)" }, h.powerZoneSeconds))
        if let hz = h.heartRateZoneSeconds { lines.append("Heart-rate zones: " + zones((1...5).map { "Z\($0)" }, hz)) }
        if !h.alpha1Seconds.isEmpty {
            lines.append("DFA α1 zones: " + zones(DFAAlpha1.Zone.all.map(\.shortName),
                                                  DFAAlpha1.Zone.all.map { h.alpha1Seconds[$0] ?? 0 }))
        }
        lines.append("Lowest W′: \(h.lowestWPrime)%, matches burned: \(h.matches)")
        if let p = h.onTargetPercent { lines.append("On target: \(p)%") }
        if let r = h.heartRateRecovery, let g = h.recoveryGrade {
            lines.append("HR recovery: \(r) bpm in 1 min, grade \(g.rawValue), average of \(h.hardReps) reps")
        }
        return lines.joined(separator: "\n")
    }
}
