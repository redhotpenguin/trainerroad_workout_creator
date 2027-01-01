import Foundation

/// One ride of a workout (or, later, a free ride). Saved while riding (every
/// 30 s and on pause) and finished at the end. The workout's name and MRC
/// are snapshots, so editing the workout later doesn't change past rides.
public struct Ride: Identifiable, Equatable, Sendable {
    public enum Status: String, Sendable {
        /// Still being ridden, or the app stopped before the ride ended.
        case inProgress
        case completed
    }

    public var id: UUID
    public var workoutGUID: String?
    public var name: String
    public var workoutMRC: String?
    /// "warmup, then 4x4 min @120% FTP" (after "Coach says"), as ridden.
    public var workoutPrompt: String?
    /// The workout's description (plain text), as ridden.
    public var workoutDescription: String?
    public var ftp: Int
    public var startedAt: Date
    public var endedAt: Date?
    public var status: Status
    /// Workout seconds ridden (the clock stops while paused).
    public var elapsedSeconds: Int
    /// The workout's planned length.
    public var plannedSeconds: Int
    public var intensity: Double
    public var trainerName: String?
    public var heartRateName: String?
    public var summary: RideSummary
    /// A short write-up of the ride by Claude; only with an API key.
    public var aiSummary: String?

    public init(id: UUID = UUID(), workoutGUID: String?, name: String, workoutMRC: String?,
                workoutPrompt: String? = nil, workoutDescription: String? = nil, ftp: Int,
                startedAt: Date = .now, endedAt: Date? = nil, status: Status = .inProgress,
                elapsedSeconds: Int = 0, plannedSeconds: Int, intensity: Double = 1,
                trainerName: String? = nil, heartRateName: String? = nil, summary: RideSummary = .empty) {
        self.id = id
        self.workoutGUID = workoutGUID
        self.name = name
        self.workoutMRC = workoutMRC
        self.workoutPrompt = workoutPrompt
        self.workoutDescription = workoutDescription
        self.ftp = ftp
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.status = status
        self.elapsedSeconds = elapsedSeconds
        self.plannedSeconds = plannedSeconds
        self.intensity = intensity
        self.trainerName = trainerName
        self.heartRateName = heartRateName
        self.summary = summary
        self.aiSummary = nil
    }
}

/// One second of a ride. `t` is the workout second (0-based).
public struct RideSample: Equatable, Sendable {
    public var t: Int
    public var target: Int
    public var power: Int
    public var cadence: Int
    /// 0 when no heart-rate sensor.
    public var heartRate: Int
    public var alpha1: Double?

    public init(t: Int, target: Int, power: Int, cadence: Int, heartRate: Int, alpha1: Double? = nil) {
        self.t = t
        self.target = target
        self.power = power
        self.cadence = cadence
        self.heartRate = heartRate
        self.alpha1 = alpha1
    }
}

/// Totals for the rides list and the ride's header.
public struct RideSummary: Equatable, Sendable {
    public var averagePower: Int
    public var normalizedPower: Int
    public var intensityFactor: Double
    public var tss: Int
    public var kilojoules: Int
    /// nil when no heart-rate data.
    public var averageHeartRate: Int?
    public var maxHeartRate: Int?
    /// Over pedaling seconds only (cadence > 0).
    public var averageCadence: Int?

    public static let empty = RideSummary(averagePower: 0, normalizedPower: 0, intensityFactor: 0, tss: 0,
                                          kilojoules: 0, averageHeartRate: nil, maxHeartRate: nil,
                                          averageCadence: nil)

    public init(averagePower: Int, normalizedPower: Int, intensityFactor: Double, tss: Int, kilojoules: Int,
                averageHeartRate: Int?, maxHeartRate: Int?, averageCadence: Int?) {
        self.averagePower = averagePower
        self.normalizedPower = normalizedPower
        self.intensityFactor = intensityFactor
        self.tss = tss
        self.kilojoules = kilojoules
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.averageCadence = averageCadence
    }

    /// From one sample per second. NP uses 30 s rolling averages; IF and TSS
    /// are against `ftp`.
    public init(samples: [RideSample], ftp: Int) {
        guard !samples.isEmpty else { self = .empty; return }
        let watts = samples.map { Double($0.power) }
        let avg = watts.reduce(0, +) / Double(watts.count)
        let np = watts.count >= 30 ? PowerMetrics.normalizedPower(PowerMetrics.rollingAverage(watts)) : avg
        let ifactor = ftp > 0 ? np / Double(ftp) : 0
        let hrs = samples.map(\.heartRate).filter { $0 > 0 }
        let cads = samples.map(\.cadence).filter { $0 > 0 }
        self.init(averagePower: Int(avg.rounded()),
                  normalizedPower: Int(np.rounded()),
                  intensityFactor: (ifactor * 100).rounded() / 100,
                  tss: Int(PowerMetrics.tss(intensityFactor: ifactor, durationSeconds: samples.count).rounded()),
                  kilojoules: Int((watts.reduce(0, +) / 1000).rounded()),
                  averageHeartRate: hrs.isEmpty ? nil : Int((Double(hrs.reduce(0, +)) / Double(hrs.count)).rounded()),
                  maxHeartRate: hrs.max(),
                  averageCadence: cads.isEmpty ? nil : Int((Double(cads.reduce(0, +)) / Double(cads.count)).rounded()))
    }
}
