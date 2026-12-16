import Foundation

/// What a workout asks for at each moment: target % FTP (with ramps),
/// the current and next interval, and any cue on screen.
public struct WorkoutTimeline {
    public struct Point: Sendable { public let seconds: Double; public let percent: Double }
    public struct Cue: Sendable { public let start: Int; public let end: Int; public let text: String }

    public let points: [Point]
    public let intervals: [WorkoutInterval]
    public let cues: [Cue]
    /// Seconds.
    public let duration: Int
    public static let minimumCueSeconds = 10

    public init(details: WorkoutDetails) {
        let pts = details.workoutPoints
            .map { Point(seconds: $0.minutes * 60, percent: $0.ftpPercent) }
        intervals = details.intervals.sorted { $0.startSeconds < $1.startSeconds }
        // A cue stays up for its duration, at least `minimumCueSeconds`, and
        // never past the start of the next cue.
        let starts = intervals.flatMap { i in
            i.cues.map { (start: i.startSeconds + $0.offsetSeconds, length: $0.durationSeconds, text: $0.text) }
        }.sorted { $0.start < $1.start }
        cues = starts.enumerated().map { n, c in
            var end = c.start + max(c.length, Self.minimumCueSeconds)
            if n + 1 < starts.count { end = min(end, max(starts[n + 1].start, c.start + 1)) }
            return Cue(start: c.start, end: end, text: c.text)
        }
        let end = max(intervals.last?.endSeconds ?? 0, 0)
        duration = end > 0 ? end : Int(pts.last?.seconds ?? 0)
        // Without course points, fall back to flat interval steps.
        points = pts.isEmpty
            ? intervals.flatMap { [Point(seconds: Double($0.startSeconds), percent: $0.power),
                                   Point(seconds: Double($0.endSeconds), percent: $0.power)] }
            : pts
    }

    /// Target % FTP at `t` seconds. Two points at the same time are a step;
    /// different values at different times are a ramp.
    public func targetPercent(at t: Double) -> Double {
        guard let first = points.first else { return 0 }
        if t <= first.seconds { return first.percent }
        guard let i = points.lastIndex(where: { $0.seconds <= t }) else { return first.percent }
        guard i + 1 < points.count else { return points[i].percent }
        let a = points[i], b = points[i + 1]
        guard b.seconds > a.seconds else { return b.percent }
        return a.percent + (b.percent - a.percent) * (t - a.seconds) / (b.seconds - a.seconds)
    }

    public func intervalIndex(at t: Int) -> Int? {
        intervals.lastIndex { $0.startSeconds <= t && t < $0.endSeconds }
    }

    /// The cue on screen at `t`, if any (latest one that has started).
    public func cue(at t: Int) -> Cue? {
        cues.last { $0.start <= t && t < $0.end }
    }
}
