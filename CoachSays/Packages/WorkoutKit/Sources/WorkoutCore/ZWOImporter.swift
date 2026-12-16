import Foundation

/// Reads a Zwift `.zwo` workout into `WorkoutDetails`.
///
/// Supported elements: `Warmup`, `Cooldown`, `Ramp` (PowerLow→PowerHigh),
/// `SteadyState` (Power), `IntervalsT` (Repeat × On/Off), `FreeRide` and
/// `MaxEffort` (no target; written as 50% and 150% FTP), plus nested
/// `textevent` cues (`timeoffset`, `message`). Powers are fractions of FTP
/// in the file and become % FTP here.
public enum ZWOImporter {
    public struct Workout {
        public var name: String
        public var description: String
        public var details: WorkoutDetails
    }

    public enum ImportError: LocalizedError {
        case notAWorkout, empty
        public var errorDescription: String? {
            switch self {
            case .notAWorkout: "This file isn't a Zwift workout (.zwo)."
            case .empty: "The workout has no intervals."
            }
        }
    }

    public static func parse(_ data: Data) throws -> Workout {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), delegate.sawRoot else { throw ImportError.notAWorkout }
        guard !delegate.intervals.isEmpty else { throw ImportError.empty }
        return Workout(
            name: delegate.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Imported Workout" : delegate.name.trimmingCharacters(in: .whitespacesAndNewlines),
            description: delegate.desc.trimmingCharacters(in: .whitespacesAndNewlines),
            details: WorkoutDetails(workoutPoints: delegate.points,
                                    intervals: PowerZones.autoName(delegate.intervals)))
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var name = "", desc = ""
        var points: [WorkoutPoint] = []
        var intervals: [WorkoutInterval] = []
        var sawRoot = false
        private var t = 0                    // seconds elapsed
        private var text = ""
        private var current: [Int] = []      // indices of intervals the open element created

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String]) {
            text = ""
            func num(_ k: String) -> Double? { a.first { $0.key.lowercased() == k.lowercased() }.flatMap { Double($0.value) } }
            switch element.lowercased() {
            case "workout_file": sawRoot = true
            case "warmup", "cooldown", "ramp":
                let d = Int(num("Duration") ?? 0)
                let lo = (num("PowerLow") ?? num("Power") ?? 0.5) * 100
                let hi = (num("PowerHigh") ?? num("Power") ?? lo / 100) * 100
                current = [segment(d, from: lo, to: hi, name: element)]
            case "steadystate":
                let p = (num("Power") ?? 0.5) * 100
                current = [segment(Int(num("Duration") ?? 0), from: p, to: p, name: "")]
            case "freeride":
                current = [segment(Int(num("Duration") ?? 0), from: 50, to: 50, name: "Free Ride")]
            case "maxeffort":
                current = [segment(Int(num("Duration") ?? 0), from: 150, to: 150, name: "Max Effort")]
            case "intervalst":
                let reps = max(1, Int(num("Repeat") ?? 1))
                let on = Int(num("OnDuration") ?? 0), off = Int(num("OffDuration") ?? 0)
                let onP = (num("OnPower") ?? num("PowerOnHigh") ?? 1) * 100
                let offP = (num("OffPower") ?? num("PowerOffHigh") ?? 0.5) * 100
                current = []
                for _ in 0..<reps {
                    current.append(segment(on, from: onP, to: onP, name: ""))
                    current.append(segment(off, from: offP, to: offP, name: ""))
                }
            case "textevent":
                guard let msg = a["message"], let offset = num("timeoffset"), !current.isEmpty else { return }
                addCue(text: msg, at: Int(offset))
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?,
                    qualifiedName: String?) {
            switch element.lowercased() {
            case "name": if name.isEmpty { name = text }
            case "description": if desc.isEmpty { desc = text }
            default: break
            }
        }

        /// Appends a segment; returns its interval index.
        private func segment(_ seconds: Int, from lo: Double, to hi: Double, name: String) -> Int {
            let start = t, end = t + max(seconds, 0)
            points.append(WorkoutPoint(minutes: Double(start) / 60, ftpPercent: lo.rounded()))
            points.append(WorkoutPoint(minutes: Double(end) / 60, ftpPercent: hi.rounded()))
            let label = ["warmup": "Warm Up", "cooldown": "Cool Down", "ramp": "Ramp"][name.lowercased()] ?? name
            intervals.append(WorkoutInterval(startSeconds: start, endSeconds: end, name: label,
                                             power: ((lo + hi) / 2).rounded()))
            t = end
            return intervals.count - 1
        }

        /// A cue's offset is relative to the start of its element; place it
        /// on whichever of the element's intervals contains that moment.
        private func addCue(text: String, at offset: Int) {
            let absolute = intervals[current[0]].startSeconds + offset
            let idx = current.last { intervals[$0].startSeconds <= absolute } ?? current[0]
            intervals[idx].cues.append(
                CuePoint(offsetSeconds: absolute - intervals[idx].startSeconds, text: text))
        }
    }
}

public extension WorkoutFile {
    /// A new, unsaved workout built from decoded details (import, AI drafts).
    /// Writes the MRC text and computes TSS, IF and duration.
    static func make(name: String, description: String?, details: WorkoutDetails,
                     memberID: Int) -> WorkoutFile {
        var w = WorkoutFile.blank(memberID: memberID)
        w.name = name
        w.description = description?.isEmpty == true ? nil : description
        let metrics = PowerMetrics.calculate(details.workoutPoints)
        w.intensityFactor = metrics.intensityFactor * 100
        w.tss = metrics.tss
        w.fileContents = MRCWriter.write(name: name, intensityFactor: metrics.intensityFactor,
                                         tss: w.tss, memberID: memberID, details: details)
        w.duration = Double(details.intervals.last?.endSeconds ?? 0)
        w.hasText = details.intervals.contains { !$0.cues.isEmpty }
        return w
    }

    /// A new, unsaved workout from MRC text (kept verbatim).
    static func make(mrc text: String, memberID: Int) throws -> WorkoutFile {
        let parsed = try MRCParser.parse(text)
        var w = WorkoutFile.blank(memberID: memberID)
        w.name = parsed.name
        w.fileContents = text
        let metrics = PowerMetrics.calculate(parsed.details.workoutPoints)
        w.intensityFactor = metrics.intensityFactor * 100
        w.tss = metrics.tss
        w.duration = Double(parsed.details.intervals.last?.endSeconds ?? 0)
        w.hasText = parsed.details.intervals.contains { !$0.cues.isEmpty }
        return w
    }
}
