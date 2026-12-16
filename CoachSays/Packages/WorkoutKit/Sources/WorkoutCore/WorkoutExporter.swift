import Foundation

/// Serializes workouts into formats other training apps can import, so the
/// library outlives TrainerRoad access.
///
/// - `.zwo`  Zwift workout XML. Also read by TrainerDay, MyWhoosh, Rouvy,
///           Golden Cheetah, intervals.icu, etc. Power is a fraction of FTP.
/// - `.mrc`  The original MRC text, verbatim (% FTP).
/// - `.erg`  Absolute watts; only written when an FTP is known.
/// - `workouts.json`  One catalog with every workout's metadata, power
///           points, segments, named intervals, cues and raw MRC.
public enum WorkoutExporter {

    public struct Segment: Codable, Equatable {
        public var startSeconds: Int
        public var durationSeconds: Int
        public var pctFrom: Double
        public var pctTo: Double
        public var isRamp: Bool { pctFrom != pctTo }
    }

    public struct Cue: Codable, Equatable {
        public var seconds: Int
        public var durationSeconds: Int
        public var text: String
    }

    public struct Summary {
        public var written: Int
        public var failed: [String]
        public var folder: URL
    }

    // MARK: - Shape conversion

    /// MRC points are a piecewise-linear curve in minutes. Convert to whole-
    /// second segments: equal endpoints → steady, unequal → ramp. Zero-length
    /// pairs (step transitions) are dropped and adjacent equal steadies merged.
    public static func segments(from points: [WorkoutPoint]) -> [Segment] {
        let secs = points.map { (t: Int(($0.minutes * 60).rounded()), p: $0.ftpPercent) }
        var result: [Segment] = []
        for (a, b) in zip(secs, secs.dropFirst()) where b.t > a.t {
            if a.p == b.p, var last = result.last, !last.isRamp, last.pctTo == a.p,
               last.startSeconds + last.durationSeconds == a.t {
                last.durationSeconds += b.t - a.t
                result[result.count - 1] = last
                continue
            }
            result.append(Segment(startSeconds: a.t, durationSeconds: b.t - a.t,
                                  pctFrom: a.p, pctTo: b.p))
        }
        return result
    }

    /// Cues are stored interval-relative in the editor; flatten to absolute.
    public static func cues(from details: WorkoutDetails) -> [Cue] {
        details.intervals.flatMap { iv in
            iv.cues.map { Cue(seconds: iv.startSeconds + $0.offsetSeconds,
                              durationSeconds: $0.durationSeconds, text: $0.text) }
        }
        .sorted { $0.seconds < $1.seconds }
    }

    // MARK: - Formats

    public static func zwo(name: String, description: String?, details: WorkoutDetails) -> String {
        let segs = segments(from: details.workoutPoints)
        var pending = cues(from: details)
        var out = """
        <workout_file>
            <author>Coach Says</author>
            <name>\(xml(name))</name>
            <description>\(xml(description ?? ""))</description>
            <sportType>bike</sportType>
            <tags/>
            <workout>

        """
        for (i, s) in segs.enumerated() {
            let isLast = i == segs.count - 1
            let end = s.startSeconds + s.durationSeconds
            let mine = pending.filter { $0.seconds >= s.startSeconds && ($0.seconds < end || isLast) }
            pending.removeAll { $0.seconds >= s.startSeconds && ($0.seconds < end || isLast) }

            let tag = s.isRamp ? "Ramp" : "SteadyState"
            let attrs = s.isRamp
                ? "Duration=\"\(s.durationSeconds)\" PowerLow=\"\(num(s.pctFrom / 100))\" PowerHigh=\"\(num(s.pctTo / 100))\""
                : "Duration=\"\(s.durationSeconds)\" Power=\"\(num(s.pctFrom / 100))\""
            if mine.isEmpty {
                out += "        <\(tag) \(attrs)/>\n"
            } else {
                out += "        <\(tag) \(attrs)>\n"
                for c in mine {
                    out += "            <textevent timeoffset=\"\(c.seconds - s.startSeconds)\" message=\"\(xml(c.text))\" duration=\"\(c.durationSeconds)\"/>\n"
                }
                out += "        </\(tag)>\n"
            }
        }
        out += "    </workout>\n</workout_file>\n"
        return out
    }

    public static func erg(name: String, details: WorkoutDetails, ftp: Int) -> String {
        var lines = [
            "[COURSE HEADER]", "VERSION = 2", "UNITS = ENGLISH",
            "DESCRIPTION = \(name)", "FILE NAME = \(name).erg", "FTP = \(ftp)",
            "MINUTES WATTS", "[END COURSE HEADER]", "[COURSE DATA]",
        ]
        lines += details.workoutPoints.map {
            "\(num($0.minutes))\t\(Int(($0.ftpPercent * Double(ftp) / 100).rounded()))"
        }
        lines.append("[END COURSE DATA]")
        let cs = cues(from: details)
        if !cs.isEmpty {
            lines.append("[COURSE TEXT]")
            lines += cs.map { "\($0.seconds)\t\($0.text)\t\($0.durationSeconds)" }
            lines.append("[END COURSE TEXT]")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - JSON catalog

    public struct CatalogEntry: Codable {
        public struct Interval: Codable { var startSeconds: Int; var endSeconds: Int; var name: String; var pctFTP: Double }
        public struct Point: Codable { var seconds: Double; var pctFTP: Double }

        public var id: Int?
        public var file: String
        public var name: String
        public var description: String?
        public var goals: String?
        public var durationSeconds: Int
        public var tss: Double
        public var intensityFactor: Double
        public var memberId: Int
        public var createdDate: String?
        public var lastUpdate: String?
        public var isFavorite: Bool
        public var points: [Point]
        public var segments: [Segment]
        public var intervals: [Interval]
        public var cues: [Cue]
        public var mrc: String
    }

    // MARK: - Bulk export

    /// Writes every workout into `folder` as mrc/, zwo/, (erg/), workouts.json.
    public static func exportAll(_ workouts: [WorkoutFile], to folder: URL, ftp: Int?) throws -> Summary {
        let fm = FileManager.default
        var subdirs = ["mrc", "zwo"]
        if ftp != nil { subdirs.append("erg") }
        for d in subdirs {
            try fm.createDirectory(at: folder.appendingPathComponent(d), withIntermediateDirectories: true)
        }

        var catalog: [CatalogEntry] = []
        var failed: [String] = []
        for w in workouts where !w.isSnippet {
            guard let text = w.fileContents, let parsed = try? MRCParser.parse(text) else {
                failed.append(w.name)
                continue
            }
            let details = parsed.details
            let stem = fileStem(name: w.name, id: w.id)
            do {
                try text.write(to: folder.appendingPathComponent("mrc/\(stem).mrc"), atomically: true, encoding: .utf8)
                try zwo(name: w.name, description: w.description, details: details)
                    .write(to: folder.appendingPathComponent("zwo/\(stem).zwo"), atomically: true, encoding: .utf8)
                if let ftp {
                    try erg(name: w.name, details: details, ftp: ftp)
                        .write(to: folder.appendingPathComponent("erg/\(stem).erg"), atomically: true, encoding: .utf8)
                }
            } catch {
                failed.append(w.name)
                continue
            }
            let segs = segments(from: details.workoutPoints)
            catalog.append(CatalogEntry(
                id: w.id, file: stem, name: w.name, description: w.description, goals: w.goals,
                durationSeconds: segs.last.map { $0.startSeconds + $0.durationSeconds } ?? 0,
                tss: w.tss, intensityFactor: w.intensityFactor, memberId: w.memberID,
                createdDate: w.createdDate, lastUpdate: w.lastUpdate, isFavorite: w.isFavorite,
                points: details.workoutPoints.map { .init(seconds: $0.minutes * 60, pctFTP: $0.ftpPercent) },
                segments: segs,
                intervals: details.intervals.map {
                    .init(startSeconds: $0.startSeconds, endSeconds: $0.endSeconds, name: $0.name, pctFTP: $0.power)
                },
                cues: cues(from: details),
                mrc: text
            ))
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(catalog).write(to: folder.appendingPathComponent("workouts.json"))
        return Summary(written: catalog.count, failed: failed, folder: folder)
    }

    // MARK: - Helpers

    /// Names aren't unique (duplicates are allowed), so the id disambiguates.
    public static func fileStem(name: String, id: Int?) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        var base = name.components(separatedBy: bad).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        if base.isEmpty { base = "Untitled" }
        return id.map { "\(base) (\($0))" } ?? base
    }

    private static func num(_ x: Double) -> String {
        var s = String(format: "%.4f", x)
        while s.contains(".") && (s.hasSuffix("0") || s.hasSuffix(".")) { s.removeLast() }
        return s
    }

    private static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
