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

    /// The ride's AI summary: the saved one, or a new one from Claude
    /// (saved with the ride and synced). Nil without an API key.
    func aiSummary(for ride: Ride, samples: [RideSample], coachAI: CoachAIStore) async -> String? {
        if let text = ride.aiSummary ?? (try? repo.ride(id: ride.id))?.aiSummary { return text }
        guard coachAI.hasKey, !samples.isEmpty else { return nil }
        guard let text = await coachAI.summarizeRide(ride, highlights: RideSummaryCard.highlights(ride: ride, samples: samples))
        else { return nil }
        do { try repo.setAISummary(text, rideID: ride.id) } catch { lastError = error.localizedDescription }
        reload()
        return text
    }

    func delete(_ ride: Ride) {
        do { try repo.delete(rideID: ride.id) } catch { lastError = error.localizedDescription }
        reload()
    }

    /// A ride session that continues an unfinished ride, from the workout
    /// as it was when the ride started (its MRC snapshot) and at that FTP.
    func resumeSession(_ ride: Ride, devices: DeviceManager) -> RideSession? {
        guard ride.status == .inProgress, let mrc = ride.workoutMRC,
              let details = try? MRCParser.parse(mrc).details else { return nil }
        let recorder = RideRecorder(ride: ride, repo: repo, resuming: true) { [weak self] in self?.reload() }
        let session = RideSession(name: ride.name, details: details, ftp: ride.ftp, devices: devices,
                                  recorder: recorder, prompt: ride.workoutPrompt,
                                  workoutDescription: ride.workoutDescription)
        session.resume(from: samples(for: ride), intensity: ride.intensity)
        return session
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

    /// `resuming`: an unfinished ride already in the database; it keeps
    /// its start time and new seconds are added to it.
    init(ride: Ride, repo: RideRepository, resuming: Bool = false, onChange: @escaping () -> Void) {
        self.ride = ride
        self.repo = repo
        self.onChange = onChange
        started = resuming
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
