import Foundation

public struct MRCWriter {
    public static func write(
        name: String,
        intensityFactor: Double,
        tss: Double,
        memberID: Int,
        details: WorkoutDetails,
        restThreshold: Int = 50
    ) -> String {
        var lines: [String] = []

        lines.append("[COURSE HEADER]")
        lines.append("VERSION = 0")
        lines.append("UNITS = ENGLISH")
        lines.append(String(format: "DESCRIPTION = %@,%.2f,%.0f. Created by %d.", name, intensityFactor, tss, memberID))
        lines.append("FILE NAME = none")
        lines.append("MINUTES\tFTP")
        lines.append("[END COURSE HEADER]")
        lines.append("")

        // TR's player reads ahead past the last point at the end of the workout
        // (see the 4x4 w/ 4 rest analysis — un-padded native files crashed TR
        // at the finish line). One extra sample at +1s satisfies the read-ahead
        // without TR displaying a phantom trailing minute at the last interval's
        // power. TR-authored files don't add an explicit pad — they end COURSE
        // DATA at a clean round duration via the cooldown ramp.
        let lastInterval = details.intervals.last
        let lastEndSec = lastInterval?.endSeconds ?? 0
        let padMin = Double(lastEndSec + 1) / 60.0
        let padPower = lastInterval?.power ?? 0

        lines.append("[COURSE DATA]")
        for point in details.workoutPoints {
            lines.append("\(formatMinutes(point.minutes))\t\(Int(point.ftpPercent))")
        }
        if lastInterval != nil {
            lines.append("\(formatMinutes(padMin))\t\(Int(padPower))")
        }
        lines.append("[END COURSE DATA]")
        lines.append("")

        lines.append("[COURSE TEXT]")
        // TR's format: start\ttext\t<font/color fields>. We round-trip the
        // suffix verbatim so the rendering stays consistent with what TR shipped.
        // Cues live on intervals as offsets; flatten to absolute seconds here.
        let flatCues = details.intervals
            .flatMap { interval in
                interval.cues.map { (start: interval.startSeconds + $0.offsetSeconds, cue: $0) }
            }
            .sorted { $0.start < $1.start }
        for item in flatCues {
            lines.append("\(item.start)\t\(item.cue.text)\t\(item.cue.formatSuffix)")
        }
        lines.append("[END COURSE TEXT]")
        lines.append("")

        lines.append("[INTERVAL DATA]")
        // Meta-interval matches the legacy TR pattern: spans from 0 past the
        // last interval end. Without it TR has no fallback when its state
        // machine looks up "what interval is active" past the last sub-interval.
        if lastInterval != nil {
            // Meta interval spans the named-interval range only — matches what
            // TR-authored files do (e.g. Spencer: meta ends at total workout
            // duration, not last_interval_end + 60).
            lines.append("0\t\(lastEndSec)\tWorkout")
        }
        // Filter out rest intervals (power ≤ restThreshold) so TR's player
        // sees gaps between work intervals — that's what triggers "Up next"
        // preview cards during recoveries. Mirrors the legacy ERGHelper
        // filter (ffdec_export/.../ERGHelper.as:707, threshold default 50).
        for interval in details.intervals where Int(interval.power) > restThreshold {
            lines.append("\(interval.startSeconds)\t\(interval.endSeconds)\t\(interval.name)")
        }
        lines.append("[END INTERVAL DATA]")
        lines.append("")

        lines.append("[MODE DATA]")
        lines.append("[END MODE DATA]")
        lines.append("")

        return lines.joined(separator: "\r\n")
    }

    private static func formatMinutes(_ minutes: Double) -> String {
        if minutes == Double(Int(minutes)) {
            return "\(Int(minutes))"
        }
        return String(format: "%.4f", minutes)
    }
}
