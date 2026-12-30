import Foundation

public enum MRCParseError: Error {
    case missingSectionBoundary(String)
    case invalidDescriptionFormat
    case invalidDataRow(String)
}

public struct MRCParser {
    public struct Result {
        public var name: String
        public var intensityFactor: Double
        public var tss: Double
        public var memberID: Int
        public var details: WorkoutDetails
    }

    public static func parse(_ text: String) throws -> Result {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }

        let headerLines = try extractSection(lines, start: "[COURSE HEADER]", end: "[END COURSE HEADER]")
        let (name, intensityFactor, tss, memberID) = try parseHeader(headerLines)

        let dataLines = try extractSection(lines, start: "[COURSE DATA]", end: "[END COURSE DATA]")
        var workoutPoints = try parseDataLines(dataLines)
        // Drop the +1 s read-ahead pad MRCWriter appends for TR's player (a
        // last point at most ~1 s after the one before): it isn't part of
        // the workout, and kept it made every workout end at x:01. The
        // writer adds it back.
        if workoutPoints.count >= 2,
           (workoutPoints[workoutPoints.count - 1].minutes - workoutPoints[workoutPoints.count - 2].minutes) * 60 <= 1.5 {
            workoutPoints.removeLast()
        }

        let intervalLines = (try? extractSection(lines, start: "[INTERVAL DATA]", end: "[END INTERVAL DATA]")) ?? []
        var intervals = try parseIntervalLines(intervalLines)
        // Drop the leading meta-"Workout" interval (legacy MRC pattern that
        // MRCWriter now also emits): when intervals[0] is named "Workout" and
        // overlaps intervals[1]'s start, it's a span/fallback, not a real one.
        if intervals.count >= 2,
           intervals[0].name == "Workout",
           intervals[0].endSeconds > intervals[1].startSeconds {
            intervals.removeFirst()
        }
        // Populate power for each interval from the course data (step-end: power = last point at or before interval start)
        for i in intervals.indices {
            let startMin = Double(intervals[i].startSeconds) / 60
            let point = workoutPoints.last(where: { $0.minutes <= startMin + 0.01 }) ?? workoutPoints.first
            intervals[i].power = point?.ftpPercent ?? 50
        }

        // TR-authored MRCs (and our writer, after the rest-filter change) omit
        // rest periods from [INTERVAL DATA] — they're implicit gaps between
        // work intervals, derivable from [COURSE DATA]. Synthesize a blank-
        // named interval per gap (before the first, between, and after the
        // last) so the editor still shows the full timeline as editable rows.
        // Blank names get auto-named by WorkoutStore.save() on next save.
        intervals = Self.fillGaps(in: intervals, workoutPoints: workoutPoints)

        let textLines = (try? extractSection(lines, start: "[COURSE TEXT]", end: "[END COURSE TEXT]")) ?? []
        attachCues(parseCueLines(textLines), to: &intervals)

        return Result(
            name: name,
            intensityFactor: intensityFactor,
            tss: tss,
            memberID: memberID,
            details: WorkoutDetails(
                workoutPoints: workoutPoints,
                intervals: intervals
            )
        )
    }

    private static func extractSection(_ lines: [String], start: String, end: String) throws -> [String] {
        guard let startIdx = lines.firstIndex(where: { $0.uppercased() == start.uppercased() }),
              let endIdx = lines.firstIndex(where: { $0.uppercased() == end.uppercased() }),
              endIdx > startIdx
        else {
            throw MRCParseError.missingSectionBoundary(start)
        }
        return Array(lines[(startIdx + 1)..<endIdx]).filter { !$0.isEmpty }
    }

    private static func parseHeader(_ lines: [String]) throws -> (name: String, if: Double, tss: Double, memberID: Int) {
        guard let descLine = lines.first(where: { $0.uppercased().hasPrefix("DESCRIPTION") }) else {
            throw MRCParseError.invalidDescriptionFormat
        }
        // Format: DESCRIPTION = Name,IF,TSS. Created by MemberID.
        guard let eqRange = descLine.range(of: "=") else {
            throw MRCParseError.invalidDescriptionFormat
        }
        let value = String(descLine[eqRange.upperBound...]).trimmingCharacters(in: .whitespaces)

        // Split on comma
        let parts = value.components(separatedBy: ",")
        guard parts.count >= 3 else {
            throw MRCParseError.invalidDescriptionFormat
        }
        let name = parts[0].trimmingCharacters(in: .whitespaces)
        let ifValue = Double(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0

        // TSS may be followed by ". Created by N."
        let tssRaw = parts[2].components(separatedBy: ".").first?.trimmingCharacters(in: .whitespaces) ?? ""
        let tssValue = Double(tssRaw) ?? 0

        // Extract memberID: "... Created by 3238."
        var memberID = 0
        if let range = value.range(of: "Created by ") {
            let afterPrefix = value[range.upperBound...]
            let idStr = afterPrefix.components(separatedBy: CharacterSet(charactersIn: ".")).first ?? ""
            memberID = Int(idStr.trimmingCharacters(in: .whitespaces)) ?? 0
        }

        return (name, ifValue, tssValue, memberID)
    }

    private static func parseDataLines(_ lines: [String]) throws -> [WorkoutPoint] {
        // Skip the "MINUTES FTP" header line
        let dataLines = lines.filter { line in
            let lower = line.lowercased()
            return !lower.hasPrefix("minutes") && !lower.hasPrefix("version") &&
                   !lower.hasPrefix("units") && !lower.hasPrefix("description") &&
                   !lower.hasPrefix("file name")
        }
        return try dataLines.map { line in
            let parts = line.components(separatedBy: CharacterSet.whitespaces.union(.init(charactersIn: "\t")))
                .filter { !$0.isEmpty }
            guard parts.count >= 2,
                  let minutes = Double(parts[0]),
                  let ftp = Double(parts[1])
            else {
                throw MRCParseError.invalidDataRow(line)
            }
            return WorkoutPoint(minutes: minutes, ftpPercent: ftp)
        }
    }

    private static func fillGaps(
        in intervals: [WorkoutInterval],
        workoutPoints: [WorkoutPoint]
    ) -> [WorkoutInterval] {
        guard !intervals.isEmpty else { return intervals }

        func powerAt(_ seconds: Int) -> Double {
            let min = Double(seconds) / 60
            let pt = workoutPoints.last(where: { $0.minutes <= min + 0.01 }) ?? workoutPoints.first
            return pt?.ftpPercent ?? 50
        }

        var result: [WorkoutInterval] = []

        // Leading gap (workout starts at 0, first named interval may not).
        if let first = intervals.first, first.startSeconds > 0 {
            result.append(WorkoutInterval(
                startSeconds: 0,
                endSeconds: first.startSeconds,
                name: "",
                power: powerAt(0)
            ))
        }

        for i in intervals.indices {
            result.append(intervals[i])
            if i + 1 < intervals.count {
                let gapStart = intervals[i].endSeconds
                let gapEnd = intervals[i + 1].startSeconds
                if gapStart < gapEnd {
                    result.append(WorkoutInterval(
                        startSeconds: gapStart,
                        endSeconds: gapEnd,
                        name: "",
                        power: powerAt(gapStart)
                    ))
                }
            }
        }

        // Trailing gap (e.g. Spencer's cooldown ramp in COURSE DATA past the
        // last named interval). Ignore sub-grid slivers: MRCWriter appends a
        // +1s read-ahead pad point to [COURSE DATA] for TR's player, and that
        // pad must not resurface as an editable ~1-second interval. Editor
        // intervals snap to a 5s grid, so a shorter tail is pad noise, not a
        // real period.
        let trailingGapFloor = 5
        if let lastInterval = intervals.last,
           let lastPointMin = workoutPoints.last?.minutes {
            let endSec = Int(lastPointMin * 60)
            if endSec - lastInterval.endSeconds >= trailingGapFloor {
                result.append(WorkoutInterval(
                    startSeconds: lastInterval.endSeconds,
                    endSeconds: endSec,
                    name: "",
                    power: powerAt(lastInterval.endSeconds)
                ))
            }
        }

        return result
    }

    private static func parseIntervalLines(_ lines: [String]) throws -> [WorkoutInterval] {
        return try lines.map { line in
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 3,
                  let start = Int(parts[0].trimmingCharacters(in: .whitespaces)),
                  let end = Int(parts[1].trimmingCharacters(in: .whitespaces))
            else {
                throw MRCParseError.invalidDataRow(line)
            }
            let name = parts[2...].joined(separator: "\t").trimmingCharacters(in: .whitespaces)
            return WorkoutInterval(startSeconds: start, endSeconds: end, name: name)
        }
    }

    // A [COURSE TEXT] cue at its absolute workout time, before it's been
    // assigned to an owning interval.
    private struct AbsoluteCue {
        public var startSeconds: Int
        public var cue: CuePoint
    }

    // Skips lines we can't decode rather than failing the whole MRC parse —
    // cues are decorative and TR's actual format varies (legacy
    // `start\tduration\ttext` vs newer `start\ttext\t<font fields>`).
    private static func parseCueLines(_ lines: [String]) -> [AbsoluteCue] {
        lines.compactMap { line in
            let parts = line.components(separatedBy: "\t")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 2, let start = Int(parts[0]) else { return nil }
            // Legacy: parts[1] is duration (an Int), text follows.
            if let duration = Int(parts[1]), parts.count >= 3 {
                let text = parts[2...].joined(separator: "\t").trimmingCharacters(in: .whitespaces)
                return AbsoluteCue(
                    startSeconds: start,
                    cue: CuePoint(offsetSeconds: 0, durationSeconds: duration, text: text)
                )
            }
            // TR format: parts[1] is the cue text; parts[2...] are opaque font/
            // color fields we round-trip verbatim.
            let text = parts[1]
            let suffix = parts.count > 2
                ? parts[2...].joined(separator: "\t")
                : "8\t0\t0\t72\t16777215\t0"
            return AbsoluteCue(
                startSeconds: start,
                cue: CuePoint(offsetSeconds: 0, durationSeconds: 5, text: text, formatSuffix: suffix)
            )
        }
    }

    // Cues are owned by intervals in the editor but stored at absolute seconds
    // in the MRC. Attach each cue to the last interval starting at or before
    // it; fillGaps has already made the timeline contiguous, so this is the
    // containing interval (or the last one, for cues past the workout end —
    // an offset beyond the interval's length still round-trips exactly).
    private static func attachCues(_ cues: [AbsoluteCue], to intervals: inout [WorkoutInterval]) {
        guard !intervals.isEmpty else { return }   // no timeline to attach to
        for item in cues {
            let idx = intervals.lastIndex(where: { $0.startSeconds <= item.startSeconds }) ?? 0
            var cue = item.cue
            cue.offsetSeconds = max(0, item.startSeconds - intervals[idx].startSeconds)
            intervals[idx].cues.append(cue)
        }
    }
}
