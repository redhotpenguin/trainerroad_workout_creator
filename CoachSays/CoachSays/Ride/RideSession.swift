import Foundation
import Observation
import WorkoutCore

/// One ride of a workout. For now the readings come from a simulated
/// trainer (Phase 2 swaps in the KICKR Bike); timing, controls and
/// auto-pause are the real ones.
///
/// Sensors are read every second for the whole session, paused or not, so
/// the screen stays live and auto-pause can see the rider start pedaling
/// again. The workout clock only runs while riding.
@MainActor
@Observable
final class RideSession {
    struct Sample { let t: Int; let power: Double; let target: Double; let hr: Double; let cadence: Double
                    var alpha1: Double? = nil }
    struct Reading { let power: Double; let hr: Double; let cadence: Double }

    enum State: Equatable { case ready, riding, paused(auto: Bool), finished }

    /// Below this cadence counts as stopped; auto-pause needs it for
    /// `stopSeconds`, auto-resume needs pedaling for `resumeSeconds`.
    static let stoppedCadence = 20.0
    static let stopSeconds = 3
    static let resumeSeconds = 2

    let name: String
    /// "warmup, then 4x4 @120% FTP" (after "Coach says") and the workout's
    /// description, for the summary card.
    let prompt: String?
    let workoutDescription: String?
    let timeline: WorkoutTimeline
    let ftp: Int
    /// Live devices; nil (or no trainer connected) means a simulated ride.
    let devices: DeviceManager?
    /// True when this ride has never had a real trainer: readings come from
    /// the simulator.
    var isSimulated: Bool { !hadLiveTrainer && !(devices?.hasLiveTrainer ?? false) }
    /// True while a trainer that was sending data has gone quiet (dropout,
    /// app in the background over Wi-Fi). The ride records zeros, so
    /// auto-pause stops the clock, instead of simulated numbers.
    var trainerDropped: Bool { hadLiveTrainer && !(devices?.hasLiveTrainer ?? false) }
    /// Set once a real trainer has sent data during this ride.
    private var hadLiveTrainer = false

    private(set) var state: State = .ready
    private(set) var elapsed = 0
    /// Multiplies every target (the ± buttons), 0.5…1.5.
    private(set) var intensity = 1.0
    private(set) var samples: [Sample] = []
    private(set) var readings: [Reading] = []
    var autoPause: Bool {
        didSet { UserDefaults.standard.set(autoPause, forKey: "rideAutoPause") }
    }
    /// "Don't quit!" nudges when cadence sags in a hard interval.
    var encouragementEnabled: Bool {
        didSet { UserDefaults.standard.set(encouragementEnabled, forKey: Self.encouragementKey) }
    }
    static let encouragementKey = "rideEncouragement"
    /// ERG: the app sets the trainer's resistance to hold the target.
    var ergEnabled: Bool {
        didSet {
            UserDefaults.standard.set(ergEnabled, forKey: Self.ergKey)
            driveTrainer()
        }
    }
    static let ergKey = "rideErg"
    /// Fan: nil = set by hand; otherwise follows power or heart rate.
    var fanFollows: FanAuto.Source? {
        didSet {
            UserDefaults.standard.set(fanFollows?.rawValue ?? "manual", forKey: Self.fanKey)
            fanAuto = fanFollows.map { FanAuto(source: $0, ftp: ftp, settings: AppSettings.fan) }
        }
    }
    static let fanKey = "rideFanFollows"
    private var fanAuto: FanAuto?
    private(set) var encouragement: String?
    private var encouragementUntil = 0
    private var fade = FadeDetector()
    private(set) var metrics: RideMetrics
    private var reps = RepTracker()

    // DFA α1 (needs beat-to-beat data from a chest strap such as a Polar H10)
    private var dfa = DFAAlpha1()
    private var beatsConsumed = 0
    /// Nil until 2 minutes of clean beats; then updated every second.
    private(set) var alpha1: Double?
    /// Easy / between AeT and AnT / AnT and above, steadied (see
    /// `Alpha1ZoneTracker`); nil until α1 is available.
    var alpha1Zone: DFAAlpha1.Zone? { alpha1Zones.zone }
    /// The zone α1 is in right now when that isn't (yet) `alpha1Zone`: a
    /// change waiting out its 15 seconds.
    var alpha1ZoneHeadingTo: DFAAlpha1.Zone? {
        guard let a = alpha1, let z = alpha1Zone, DFAAlpha1.zone(a) != z else { return nil }
        return DFAAlpha1.zone(a)
    }
    /// Fresh / digging / on the limit, steadied; time in each; matches burned.
    var wPrimeZone: WPrimeZone { wPrimeZones.zone }
    var wPrimeZoneSeconds: [WPrimeZone: Int] { wPrimeZones.secondsIn }
    var matchesBurned: Int { wPrimeZones.matches }
    private var wPrimeZones = WPrimeZoneTracker()
    /// "empty in 1:10" above CP, "90% in 2:30" / "full in 4:00" below it.
    var wPrimeOutlook: String? {
        let p = Double(power)
        if let s = metrics.secondsToEmpty(at: p) { return s == 0 ? "empty" : "empty in \(Self.mmss(s))" }
        if metrics.wPrimeFraction < 0.9, let s = metrics.secondsToRecover(to: 0.9, at: p) {
            return "90% in \(Self.mmss(s))"
        }
        if let s = metrics.secondsToRecover(to: 0.99, at: p) { return "full in \(Self.mmss(s))" }
        return nil
    }
    private static func mmss(_ s: Int) -> String {
        s >= 3600 ? "\(s / 3600)h\(s / 60 % 60)m" : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// Seconds ridden in each α1 zone this session.
    var alpha1ZoneSeconds: [DFAAlpha1.Zone: Int] { alpha1Zones.secondsIn }
    private var alpha1Zones = Alpha1ZoneTracker()
    /// True while RR intervals are arriving (α1 may still be warming up).
    private(set) var hasBeatData = false
    private var aboveAerobicFor = 0
    private var lastZone2Guard = -10_000
    static let zone2GuardKey = "rideZone2Guard"
    /// Debug: `-simulateBeats YES` makes the simulator send RR intervals.
    private let simulateBeats = UserDefaults.standard.bool(forKey: "simulateBeats")
    private var beatRNG = SeededRandom(seed: 7)
    private var beatNoise = 0.0
    private var beatCarry = 0.0
    private var note: String?
    private var noteUntil = 0
    /// Simulation only: whether the pretend rider is pedaling.
    var simulatedRiderPedaling = true

    private var stoppedFor = 0
    private var pedalingFor = 0
    private var hr = 92.0
    private var task: Task<Void, Never>?

    /// Saves the ride; nil for previews and screenshots.
    let recorder: RideRecorder?
    /// Set when the ride ends after at least a minute of riding: the ride
    /// and its samples, for the summary screen.
    private(set) var finished: (ride: Ride, samples: [RideSample])?

    init(name: String, details: WorkoutDetails, ftp: Int, devices: DeviceManager? = nil,
         recorder: RideRecorder? = nil, prompt: String? = nil, workoutDescription: String? = nil) {
        self.name = name
        self.prompt = prompt
        self.workoutDescription = workoutDescription
        self.devices = devices
        self.recorder = recorder
        self.timeline = WorkoutTimeline(details: details)
        self.ftp = ftp
        let wPrime = UserDefaults.standard.object(forKey: AppSettings.Key.wPrime) as? Int ?? AppSettings.defaultWPrime
        metrics = RideMetrics(cp: ftp, wPrime: wPrime)
        autoPause = UserDefaults.standard.object(forKey: "rideAutoPause") as? Bool ?? true
        encouragementEnabled = UserDefaults.standard.object(forKey: Self.encouragementKey) as? Bool ?? true
        ergEnabled = UserDefaults.standard.object(forKey: Self.ergKey) as? Bool ?? true
        fanFollows = UserDefaults.standard.string(forKey: Self.fanKey).flatMap(FanAuto.Source.init(rawValue:))
        fanAuto = fanFollows.map { FanAuto(source: $0, ftp: ftp, settings: AppSettings.fan) }
    }

    /// Sets the fan by hand (stops it following power or heart rate).
    func setFanSpeed(_ percent: Int) {
        fanFollows = nil
        devices?.setFanSpeed(percent)
    }

    // MARK: Derived values for the screen

    var isPaused: Bool { if case .paused = state { true } else { state == .ready } }
    var isAutoPaused: Bool { state == .paused(auto: true) }
    var targetWatts: Int { watts(at: elapsed) }
    /// 3-second average, like a head unit.
    var power: Int { avg(\.power, 3) }
    var heartRate: Int { avg(\.hr, 1) }
    var cadence: Int { avg(\.cadence, 3) }
    var remaining: Int { max(timeline.duration - elapsed, 0) }
    var intervalIndex: Int? { timeline.intervalIndex(at: elapsed) }
    var interval: WorkoutInterval? { intervalIndex.map { timeline.intervals[$0] } }
    var nextInterval: WorkoutInterval? {
        guard let i = intervalIndex, i + 1 < timeline.intervals.count else { return nil }
        return timeline.intervals[i + 1]
    }
    var intervalRemaining: Int { max((interval?.endSeconds ?? timeline.duration) - elapsed, 0) }
    /// The workout's own cue wins, then a rep/recovery note, then a fade nudge.
    var cue: String? { timeline.cue(at: elapsed)?.text ?? note ?? encouragement }

    func watts(at t: Int) -> Int {
        Int((timeline.targetPercent(at: Double(t)) * Double(ftp) * intensity / 100).rounded())
    }

    // MARK: Controls

    /// Starts reading sensors (call when the screen appears).
    func connect() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.state != .finished else { return }
                self.tick()
            }
        }
    }

    func start() { if state == .ready || isPaused { state = .riding; stoppedFor = 0; driveTrainer() } }
    func pause() { if state == .riding { state = .paused(auto: false); driveTrainer(); recorder?.save() } }
    func togglePause() { state == .riding ? pause() : start() }

    func adjustIntensity(by step: Double) {
        intensity = min(max(((intensity + step) * 100).rounded() / 100, 0.5), 1.5)
        driveTrainer()
    }

    func end() {
        guard state != .finished else { return }
        state = .finished
        let saved = samples.map(\.saved)
        recorder?.finish(allSamples: saved)
        finished = finishedRide(saved)
        devices?.releaseControl()
        task?.cancel()
        task = nil
    }

    /// Jump ahead while riding, simulating every second in between (also
    /// used to show a ride in progress for screenshots). Leaves it paused.
    func advance(to t: Int) {
        state = .riding
        while elapsed < min(t, timeline.duration) { tick() }
        if state == .riding { state = .paused(auto: false) }
    }

    /// Picks up an unfinished ride: its saved seconds come back (chart,
    /// kJ, NP, W′) and the workout clock continues from the last one. Stays
    /// ready until Start.
    func resume(from saved: [RideSample], intensity: Double) {
        guard state == .ready, elapsed == 0 else { return }
        self.intensity = min(max(intensity, 0.5), 1.5)
        samples = saved.sorted { $0.t < $1.t }.map {
            Sample(t: $0.t, power: Double($0.power), target: Double($0.target), hr: Double($0.heartRate),
                   cadence: Double($0.cadence), alpha1: $0.alpha1)
        }
        for s in samples {
            metrics.add(power: s.power)
            _ = wPrimeZones.update(fraction: metrics.wPrimeFraction)
            _ = alpha1Zones.update(alpha1: s.alpha1)
        }
        elapsed = min(samples.last?.t ?? 0, max(timeline.duration - 1, 0))
    }

    /// The saved ride, or (no recorder: demos) the same built here.
    private func finishedRide(_ saved: [RideSample]) -> (ride: Ride, samples: [RideSample])? {
        guard elapsed >= RideRecorder.minimumSeconds else { return nil }
        if let ride = recorder?.ride, ride.status == .completed { return (ride, saved) }
        var ride = Ride(workoutGUID: nil, name: name, workoutMRC: nil, workoutPrompt: prompt,
                        workoutDescription: workoutDescription, ftp: ftp,
                        startedAt: .now.addingTimeInterval(-Double(elapsed)), endedAt: .now, status: .completed,
                        elapsedSeconds: elapsed, plannedSeconds: timeline.duration, intensity: intensity,
                        trainerName: isSimulated ? nil : devices?.trainerName)
        ride.summary = RideSummary(samples: saved, ftp: ftp)
        return (ride, saved)
    }

    // MARK: Each second

    private func tick() {
        let r = read()
        updateBeats(hr: r.hr)
        readings.append(r)
        if readings.count > 30 { readings.removeFirst(readings.count - 30) }
        updateAutoPause(cadence: r.cadence)
        driveTrainer()
        driveFan(r)
        guard state == .riding else { return }
        elapsed += 1
        let sample = Sample(t: elapsed, power: r.power, target: Double(watts(at: elapsed)),
                            hr: r.hr, cadence: r.cadence, alpha1: alpha1)
        samples.append(sample)
        recorder?.record(sample.saved, elapsed: elapsed, intensity: intensity,
                         trainer: isSimulated ? nil : devices?.trainerName,
                         heartRate: devices?.freshHeartRate == nil ? nil : devices?.heartRateName)
        metrics.add(power: r.power)
        checkWPrimeZone()
        checkForFade(cadence: r.cadence)
        checkReps(hr: r.hr)
        checkAlpha1Zone()
        checkZone2()
        if elapsed >= timeline.duration { end() }
    }

    private func updateBeats(hr: Double) {
        if let devices, devices.hasBeatToBeat {
            dfa.add(rrMilliseconds: devices.beats(since: beatsConsumed))
            beatsConsumed = devices.rrTotal
            hasBeatData = true
        } else if simulateBeats && isSimulated {
            dfa.add(rrMilliseconds: simulatedBeats(hr: hr))
            hasBeatData = true
        } else {
            hasBeatData = false
        }
        alpha1 = hasBeatData ? dfa.alpha1 : nil
    }

    /// Says so when W′ crosses 50% or 20%.
    private func checkWPrimeZone() {
        guard let change = wPrimeZones.update(fraction: metrics.wPrimeFraction) else { return }
        let left = String(format: "%.1f kJ left", max(metrics.wPrimeBalance, 0) / 1000)
        note = switch (change.from, change.to) {
        case (.fresh, .digging): "W′ under 50%: you're into your reserve (\(left))."
        case (_, .limit): "W′ under 20%: near your limit (\(left)). Ease off soon or you'll crack."
        case (.limit, .digging): "W′ back above 20%: the worst is over."
        case (_, .fresh): "W′ back above 50%: ready for the next effort."
        default: "W′: \(change.to.title)."
        }
        noteUntil = elapsed + 10
    }

    /// Says so when α1 moves between easy, AeT–AnT and AnT and above.
    private func checkAlpha1Zone() {
        guard let change = alpha1Zones.update(alpha1: alpha1), let from = change.from, let a = alpha1 else { return }
        let value = String(format: "α1 %.2f", a)
        let text: String = switch (from, change.to) {
        case (.belowAerobicThreshold, .betweenThresholds):
            "\(value): over your aerobic threshold (AeT). Now between AeT and AnT."
        case (_, .aboveAnaerobicThreshold):
            "\(value): at your anaerobic threshold (AnT) or above. Hard: this won't last long."
        case (.aboveAnaerobicThreshold, .betweenThresholds):
            "\(value): back under your anaerobic threshold (AnT)."
        case (_, .belowAerobicThreshold):
            "\(value): back to easy, below your aerobic threshold (AeT)."
        default:
            "\(value): \(change.to.title)."
        }
        note = text
        noteUntil = elapsed + 12
    }

    /// Easy intervals only: if α1 stays under 0.75 (above the aerobic
    /// threshold) for a minute, suggest easing off. At most every 3 minutes.
    /// Waits until the easy interval is 3 minutes old: α1 covers the last
    /// 2 minutes, so it stays low for a while after a hard rep.
    private func checkZone2() {
        guard UserDefaults.standard.object(forKey: Self.zone2GuardKey) as? Bool ?? true,
              let a = alpha1, let i = interval, i.power * intensity < 76,
              elapsed - i.startSeconds >= 180 else { aboveAerobicFor = 0; return }
        aboveAerobicFor = a < 0.75 ? aboveAerobicFor + 1 : 0
        if aboveAerobicFor >= 60, elapsed - lastZone2Guard >= 180 {
            note = String(format: "α1 %.2f: above your aerobic threshold. Ease off to stay in Zone 2.", a)
            noteUntil = elapsed + 15
            lastZone2Guard = elapsed
        }
    }

    /// Simulator: one second of RR intervals around the current heart rate.
    /// Noise is more correlated when easy, so α1 falls as intensity rises
    /// (≈0.95 easy, ≈0.75 near 80% FTP, <0.5 in VO2 reps).
    private func simulatedBeats(hr: Double) -> [Double] {
        guard hr > 30 else { return [] }
        let pct = Double(watts(at: elapsed)) / Double(ftp)
        let phi = min(max(0.55 - (pct - 0.6) * 1.4, -0.25), 0.6)
        let base = 60_000 / hr
        var out: [Double] = []
        beatCarry += 1000
        while beatCarry >= base {
            beatNoise = phi * beatNoise + beatRNG.gaussian()
            let rr = base + 8 * beatNoise
            out.append(rr)
            beatCarry -= rr
        }
        return out
    }

    private func checkReps(hr: Double) {
        if elapsed >= noteUntil { note = nil }
        guard let i = interval else { return }
        if let n = reps.update(second: elapsed, intervalStart: i.startSeconds, intervalEnd: i.endSeconds,
                               percent: i.power * intensity, heartRate: hr) {
            note = n
            noteUntil = elapsed + 12
        }
    }

    private func checkForFade(cadence: Double) {
        if elapsed >= encouragementUntil { encouragement = nil }
        guard let i = interval else { return }
        let fading = fade.update(second: elapsed, intervalStart: i.startSeconds, intervalEnd: i.endSeconds,
                                 percent: i.power * intensity, cadence: cadence)
        if fading, encouragementEnabled {
            encouragement = FadeDetector.encouragements.randomElement()
            encouragementUntil = elapsed + 15
        }
    }

    private func updateAutoPause(cadence: Double) {
        let stopped = cadence < Self.stoppedCadence
        stoppedFor = stopped ? stoppedFor + 1 : 0
        pedalingFor = stopped ? 0 : pedalingFor + 1
        if autoPause, state == .riding, stoppedFor >= Self.stopSeconds {
            state = .paused(auto: true)
            recorder?.save()
        } else if state == .paused(auto: true), pedalingFor >= Self.resumeSeconds {
            state = .riding
        }
    }

    // MARK: Trainer control

    /// How far ahead ERG targets are sent: a trainer takes ~2 s to settle.
    static let ergLeadSeconds = 2

    /// While riding with ERG on, holds the trainer at the target; otherwise
    /// (paused, ended, ERG off) lets it ride like a flat road, so starting
    /// again isn't a fight against high resistance.
    private func driveTrainer() {
        guard let d = devices, d.hasLiveTrainer else { return }
        if ergEnabled, state == .riding {
            let w = watts(at: min(elapsed + Self.ergLeadSeconds, max(timeline.duration - 1, 0)))
            if d.ergTarget != w { d.setErgTarget(w) }
        } else if d.ergTarget != nil {
            d.releaseControl()
        }
    }

    /// Every second, while the fan follows power or heart rate.
    private func driveFan(_ r: Reading) {
        guard let d = devices, d.fanState.isConnected, fanAuto != nil else { return }
        if let s = fanAuto?.update(power: r.power, heartRate: r.hr) { d.setFanSpeed(s) }
    }

    // MARK: Sensors: live devices, else a simulated trainer + rider

    private func read() -> Reading {
        if let live = devices?.freshReading {
            hadLiveTrainer = true
            let hrNow = devices?.freshHeartRate.map(Double.init) ?? 0
            return Reading(power: Double(max(live.power ?? 0, 0)), hr: hrNow, cadence: live.cadence ?? 0)
        }
        if hadLiveTrainer {
            // A real trainer went quiet: never fill the ride with made-up numbers.
            return Reading(power: 0, hr: devices?.freshHeartRate.map(Double.init) ?? 0, cadence: 0)
        }
        var r = simulatedRead()
        if let realHR = devices?.freshHeartRate { r = Reading(power: r.power, hr: Double(realHR), cadence: r.cadence) }
        return r
    }

    private func simulatedRead() -> Reading {
        let previous = readings.last
        let riding = state == .riding
        let target = riding ? Double(watts(at: elapsed + 1)) : 60   // paused: light resistance
        let pedaling = simulatedRiderPedaling
        var power = 0.0, cadence = 0.0
        if pedaling {
            // ERG holds power near target with pedal-stroke noise and a
            // couple of seconds of lag after a step.
            let p = previous?.power ?? target
            power = max(0, p + (target - p) * 0.45 + Double.random(in: -6...6))
            let pct = target / Double(ftp)
            cadence = (pct > 1.05 ? 96 : pct > 0.8 ? 90 : 85) + Double.random(in: -3...3)
            // Two minutes into a hard interval the simulated rider starts to fade.
            if riding, let i = interval, i.power > 105 {
                cadence -= max(0, Double(elapsed - i.startSeconds - 120)) * 0.25
            }
        } else {
            cadence = max(0, (previous?.cadence ?? 0) * 0.3)
        }
        let hrTarget = 70 + 0.42 * power
        hr += (hrTarget - hr) * 0.025 + Double.random(in: -0.4...0.4)
        return Reading(power: power, hr: hr, cadence: cadence)
    }

    private func avg(_ key: KeyPath<Reading, Double>, _ n: Int) -> Int {
        let tail = readings.suffix(n)
        guard !tail.isEmpty else { return 0 }
        return Int((tail.map { $0[keyPath: key] }.reduce(0, +) / Double(tail.count)).rounded())
    }
}

extension RideSession.Sample {
    /// As stored in the database (whole watts, bpm, rpm).
    var saved: RideSample {
        RideSample(t: t, target: Int(target.rounded()), power: Int(power.rounded()),
                   cadence: Int(cadence.rounded()), heartRate: Int(hr.rounded()), alpha1: alpha1)
    }
}

extension RideSession: Identifiable {
    nonisolated var id: ObjectIdentifier { ObjectIdentifier(self) }
}
