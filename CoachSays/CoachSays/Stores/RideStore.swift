import Foundation
import Observation
import WorkoutCore
import Persistence

/// Saved rides for the Rides screens, and the recorders that save new ones.
@Observable @MainActor
final class RideStore {
    private(set) var rides: [Ride] = []
    var lastError: String?
    private let repo: RideRepository

    init(repo: RideRepository) {
        self.repo = repo
        reload()
    }

    func reload() {
        do { rides = try repo.fetchAll() } catch { lastError = error.localizedDescription }
    }

    func samples(for ride: Ride) -> [RideSample] {
        (try? repo.samples(rideID: ride.id)) ?? []
    }

    func delete(_ ride: Ride) {
        do { try repo.delete(rideID: ride.id) } catch { lastError = error.localizedDescription }
        reload()
    }

    /// A recorder for a ride of `workout`; nothing is written until riding starts.
    func recorder(for workout: WorkoutFile, plannedSeconds: Int, ftp: Int) -> RideRecorder {
        let ride = Ride(workoutGUID: workout.workoutGUID, name: workout.name, workoutMRC: workout.fileContents,
                        workoutPrompt: WorkoutStore.coachPrompt(for: workout, details: nil),
                        workoutDescription: workout.description.map(WorkoutPrompt.plainText(fromHTML:)),
                        ftp: ftp, plannedSeconds: plannedSeconds)
        return RideRecorder(ride: ride, repo: repo) { [weak self] in self?.reload() }
    }
}

/// Saves one ride while it's ridden: every `savepointSeconds` of riding, on
/// pause, and at the end. A ride shorter than `minimumSeconds` is discarded.
@MainActor
final class RideRecorder {
    static let savepointSeconds = 30
    static let minimumSeconds = 60

    private(set) var ride: Ride
    private let repo: RideRepository
    private let onChange: () -> Void
    private var pending: [RideSample] = []
    private var started = false
    private var sinceSave = 0

    init(ride: Ride, repo: RideRepository, onChange: @escaping () -> Void) {
        self.ride = ride
        self.repo = repo
        self.onChange = onChange
    }

    /// Each ridden second.
    func record(_ sample: RideSample, elapsed: Int, intensity: Double, trainer: String?, heartRate: String?) {
        if !started {
            started = true
            ride.startedAt = .now
        }
        pending.append(sample)
        ride.elapsedSeconds = elapsed
        ride.intensity = intensity
        ride.trainerName = trainer ?? ride.trainerName
        ride.heartRateName = heartRate ?? ride.heartRateName
        sinceSave += 1
        if sinceSave >= Self.savepointSeconds { save() }
    }

    /// Writes what's unsaved (also called on pause).
    func save() {
        guard started, !pending.isEmpty || sinceSave > 0 else { return }
        do {
            try repo.savepoint(ride, newSamples: pending)
            pending = []
            sinceSave = 0
        } catch {
            print("[Ride] savepoint failed: \(error)")
        }
    }

    /// End of ride: completed with its summary, or discarded if too short.
    func finish(allSamples: [RideSample]) {
        guard started else { return }
        if ride.elapsedSeconds < Self.minimumSeconds {
            try? repo.delete(rideID: ride.id)
        } else {
            ride.status = .completed
            ride.endedAt = .now
            ride.summary = RideSummary(samples: allSamples, ftp: ride.ftp)
            do {
                try repo.savepoint(ride, newSamples: pending)
                pending = []
            } catch {
                print("[Ride] final save failed: \(error)")
            }
        }
        started = false
        onChange()
    }
}
