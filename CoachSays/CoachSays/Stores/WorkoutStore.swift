import Persistence
import WorkoutCore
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

    /// Adds a workout from a `.mrc` or `.zwo` file and selects it.
    /// Returns false (with `lastError` set) if the file can't be read.
    @discardableResult
    func importFile(at url: URL, memberID: Int) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            var workout: WorkoutFile
            switch url.pathExtension.lowercased() {
            case "zwo":
                let zwo = try ZWOImporter.parse(data)
                workout = WorkoutFile.make(name: zwo.name, description: zwo.description,
                                           details: zwo.details, memberID: memberID)
            default:
                guard let text = String(data: data, encoding: .utf8)
                        ?? String(data: data, encoding: .isoLatin1) else {
                    throw CocoaError(.fileReadInapplicableStringEncoding)
                }
                workout = try WorkoutFile.make(mrc: text, memberID: memberID)
            }
            try repo.save(&workout)
            workoutList.insert(workout, at: 0)
            select(workout)
            return true
        } catch {
            report("Could not import \(url.lastPathComponent)", error)
            return false
        }
    }

    #if os(macOS)
    func importLegacyDatabase(memberID: Int) throws -> Int {
        try repo.importLegacyDatabase(memberID: memberID)
    }
    #endif

    func load(memberID: Int?) {
        addStockWorkouts(memberID: memberID ?? 0)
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

    /// Stock workouts (Easy 30/45/60) go in once per device; deleting one
    /// keeps it gone. Remembered in UserDefaults, since TrainerRoad sync may
    /// remove a deleted row entirely.
    private func addStockWorkouts(memberID: Int) {
        let key = "stockWorkoutsAdded"
        let done = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let missing = StockWorkouts.all.filter { !done.contains($0.guid) }
        guard !missing.isEmpty else { return }
        do {
            try repo.addMissingStock(missing.map { StockWorkouts.workout($0, memberID: memberID) })
            UserDefaults.standard.set(Array(done.union(missing.map(\.guid))), forKey: key)
        } catch {
            report("Could not add the stock workouts", error)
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

    /// Saves a workout the coach built from "Coach says …" and selects it.
    func addCoachWorkout(name: String, description: String, details: WorkoutDetails,
                         prompt: String, memberID: Int) {
        var workout = WorkoutFile.make(name: name, description: description, details: details, memberID: memberID)
        workout.coachPrompt = WorkoutPrompt.stripLead(prompt)
        do {
            try repo.save(&workout)
            workoutList.insert(workout, at: 0)
            select(workout)
        } catch {
            report("Could not save the workout", error)
        }
    }

    /// "Coach says …" for a workout: the prompt it was built from, else a
    /// description of its intervals.
    static func coachPrompt(for workout: WorkoutFile, details: WorkoutDetails?) -> String? {
        if let p = workout.coachPrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty { return p }
        let parsed = details ?? workout.fileContents.flatMap { try? MRCParser.parse($0).details }
        guard let parsed else { return nil }
        let text = WorkoutPrompt.describe(parsed)
        return text.isEmpty ? nil : text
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

    // Zone naming lives in WorkoutCore so imports and AI drafts share it.
    static func powerZoneName(for power: Double) -> String { PowerZones.name(forPercent: power) }
    static func isAutoIntervalName(_ name: String) -> Bool { PowerZones.isAutoIntervalName(name) }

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
