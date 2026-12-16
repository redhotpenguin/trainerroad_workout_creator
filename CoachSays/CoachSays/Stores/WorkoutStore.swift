import Foundation
import Observation

@Observable
final class WorkoutStore {
    var workoutList: [WorkoutFile] = []
    var snippetList: [WorkoutFile] = []
    var currentWorkout: WorkoutFile?
    var currentDetails: WorkoutDetails?
    var selectedWorkoutID: Int?
    /// Last database error, shown to the user as an alert.
    var lastError: String?

    private let repo: WorkoutRepository

    init(repo: WorkoutRepository) {
        self.repo = repo
    }

    func importLegacyDatabase(memberID: Int) throws -> Int {
        try repo.importLegacyDatabase(memberID: memberID)
    }

    func load(memberID: Int) {
        do {
            var list = try repo.fetchAll(memberID: memberID)
            // Heal stale Duration values from the MRC (source of truth) so the
            // sidebar shows the real workout length, not the blank-template 3600.
            for i in list.indices {
                guard let contents = list[i].fileContents,
                      let result = try? MRCParser.parse(contents),
                      let lastEnd = result.details.intervals.last?.endSeconds,
                      lastEnd > 0
                else { continue }
                list[i].duration = Double(lastEnd)
            }
            workoutList = list
            snippetList = try repo.fetchSnippets()
        } catch {
            workoutList = []
            snippetList = []
            report("Could not load workouts", error)
        }
    }

    func select(_ workout: WorkoutFile) {
        currentWorkout = workout
        selectedWorkoutID = workout.id
        if let contents = workout.fileContents,
           let result = try? MRCParser.parse(contents) {
            currentDetails = result.details
        } else {
            currentDetails = WorkoutDetails(workoutPoints: [], intervals: [])
        }
    }

    func save() {
        guard var workout = currentWorkout,
              var details = currentDetails,
              let memberID = Optional(workout.memberID)
        else { return }

        // Auto-name intervals that haven't been given a custom name. Names follow
        // the legacy TR pattern: "<Zone> <N>" where N is the sequence within
        // that zone in time order. Anything that doesn't match the empty /
        // "<Zone>"  / "<Zone> <digits>" shape is treated as user-customized and
        // left alone (but still counted so auto siblings stay sequential).
        var byStart = details.intervals.sorted { $0.startSeconds < $1.startSeconds }
        var counts: [String: Int] = [:]
        for i in byStart.indices {
            let zone = Self.powerZoneName(for: byStart[i].power)
            counts[zone, default: 0] += 1
            if Self.isAutoIntervalName(byStart[i].name) {
                byStart[i].name = "\(zone) \(counts[zone]!)"
            }
        }
        details.intervals = byStart

        // Derive the power curve from intervals (sorted by start time).
        // Always emit both start and end points per interval. Two points at the
        // same minute encode a step transition in MRC; collapsing them makes the
        // player interpolate linearly between intervals (producing a ramp).
        let sorted = byStart
        var points: [WorkoutPoint] = []
        for interval in sorted {
            let startMin = Double(interval.startSeconds) / 60
            let endMin   = Double(interval.endSeconds)   / 60
            points.append(WorkoutPoint(minutes: startMin, ftpPercent: interval.power))
            points.append(WorkoutPoint(minutes: endMin, ftpPercent: interval.power))
        }
        // Always overwrite — deleting an interval needs to be reflected, even
        // when `points` shrinks (or becomes empty for an emptied workout).
        details.workoutPoints = points

        let mrc = MRCWriter.write(
            name: workout.name,
            intensityFactor: workout.intensityFactor,
            tss: workout.tss,
            memberID: memberID,
            details: details,
            restThreshold: workout.intervalRestThreshold ?? 50
        )
        workout.fileContents = mrc

        let metrics = PowerMetrics.calculate(details.workoutPoints)
        workout.intensityFactor = metrics.intensityFactor * 100
        workout.tss = metrics.tss
        // Duration is what TR shows in its UI — derive from the last interval's end.
        if let lastEnd = sorted.last?.endSeconds {
            workout.duration = Double(lastEnd)
        }
        workout.hasText = details.intervals.contains { !$0.cues.isEmpty }
        workout.isDirty = true
        workout.lastUpdate = ISO8601DateFormatter().string(from: Date())

        do {
            try repo.save(&workout)
            currentWorkout = workout
            currentDetails = details          // update chart data with derived points
            if let id = workout.id {
                if let idx = workoutList.firstIndex(where: { $0.id == id }) {
                    workoutList[idx] = workout
                }
            }
        } catch {
            report("Could not save the workout", error)
        }
    }

    func newWorkout(memberID: Int) {
        var workout = WorkoutFile.blank(memberID: memberID)
        // Start empty — the user builds the workout by adding intervals.
        let details = WorkoutDetails(workoutPoints: [], intervals: [])
        let mrc = MRCWriter.write(
            name: workout.name,
            intensityFactor: 0,
            tss: 0,
            memberID: memberID,
            details: details
        )
        workout.fileContents = mrc
        workout.duration = 0
        do {
            try repo.save(&workout)
            workoutList.insert(workout, at: 0)
            select(workout)
        } catch {
            report("Could not create a workout", error)
        }
    }

    func duplicate(_ workout: WorkoutFile) {
        var copy = workout
        copy.id = nil                 // nil ⇒ repo.save INSERTs a fresh row; didInsert assigns new id
        copy.name = workout.name + " Copy"
        copy.snippetGUID = nil        // clone is a normal workout, never a snippet
        copy.workoutGUID = nil        // fresh identity; assigned on insert
        copy.isDirty = true           // needs sync push as a new workout
        copy.isFavorite = false
        copy.sortOrder = 0
        let now = ISO8601DateFormatter().string(from: Date())
        copy.createdDate = now
        copy.lastUpdate = now
        copy.lastUpdateTicks = 0      // sync treats it as new (isNew == true)
        // fileContents (the MRC blob), duration, tss, intensityFactor, thresholds copy verbatim.
        do {
            try repo.save(&copy)
            workoutList.insert(copy, at: 0)
            select(copy)
        } catch {
            report("Could not duplicate the workout", error)
        }
    }

    // Coggan / TrainingPeaks 7-level power training zones.
    static let zoneNames = [
        "Active Recovery", "Endurance", "Tempo",
        "Lactate Threshold", "VO2 Max", "Anaerobic Capacity", "Neuromuscular"
    ]

    static func powerZoneName(for power: Double) -> String {
        switch power {
        case ..<56:     return "Active Recovery"
        case 56..<76:   return "Endurance"
        case 76..<91:   return "Tempo"
        case 91..<106:  return "Lactate Threshold"
        case 106..<121: return "VO2 Max"
        case 121..<151: return "Anaerobic Capacity"
        default:        return "Neuromuscular"
        }
    }

    static func isAutoIntervalName(_ name: String) -> Bool {
        if name.isEmpty { return true }
        for zone in zoneNames {
            if name == zone { return true }
            let prefix = "\(zone) "
            if name.hasPrefix(prefix),
               Int(name.dropFirst(prefix.count)) != nil {
                return true
            }
        }
        return false
    }

    func delete(_ workout: WorkoutFile) {
        guard let id = workout.id else { return }
        do {
            try repo.softDelete(id: id)
            workoutList.removeAll { $0.id == id }
            if currentWorkout?.id == id {
                currentWorkout = nil
                currentDetails = nil
            }
        } catch {
            report("Could not delete the workout", error)
        }
    }

    private func report(_ message: String, _ error: Error) {
        lastError = "\(message): \(error.localizedDescription)"
        NSLog("Coach Says: \(message): \(error)")
    }
}
