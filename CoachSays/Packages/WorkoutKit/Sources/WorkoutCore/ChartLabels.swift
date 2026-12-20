import Foundation

/// Which interval starts get a "%/W" label on the workout chart, so labels
/// don't pile up:
/// - only the first of a repeated set: an interval at the same power as
///   either of the two before it (a steady block, or on/off repeats like
///   3 × sprint/recovery) is left unlabeled;
/// - a label that would sit almost on top of the last one shown is dropped.
public enum ChartLabels {
    public struct Start: Equatable, Sendable {
        public let minutes: Double
        public let percent: Double
        public init(minutes: Double, percent: Double) {
            self.minutes = minutes
            self.percent = percent
        }
    }

    /// Indices into `starts` to label. `minSpacing` is the share of the
    /// chart's width a label needs from the previous one when their heights
    /// are close (within `closePercent`).
    public static func visible(_ starts: [Start], totalMinutes: Double,
                               minSpacing: Double = 0.035, closePercent: Double = 20) -> [Int] {
        var shown: [Int] = []
        for (i, s) in starts.enumerated() {
            let repeatsRecent = starts[max(0, i - 2)..<i].contains { $0.percent == s.percent }
            if repeatsRecent { continue }
            if let last = shown.last {
                let p = starts[last]
                let tooClose = (s.minutes - p.minutes) < totalMinutes * minSpacing
                if tooClose && abs(s.percent - p.percent) < closePercent { continue }
            }
            shown.append(i)
        }
        return shown
    }
}
