import Foundation

/// Virtual rider model — Swift port of the Python `rider.py` prototype.
///
/// Instantaneous power chases the commanded ERG target through a first-order lag
/// (flywheel + rider inertia) with a little Gaussian noise; cadence holds near a
/// setpoint with jitter; speed is derived from power. Heart rate is added in Phase 2.
final class Rider {
    struct Telemetry {
        let powerW: Int
        let cadenceRpm: Double
        let speedKmh: Double
    }

    let ftp: Int
    private let cadenceSetpoint: Double
    private let baseline: Double   // watts the rider "free rides" at before any ERG target
    private let powerTau: Double   // seconds, lag time constant
    private let noiseW: Double     // watts, 1-sigma reported-power noise

    /// ERG target once TR commands one; until then the rider rides at `baseline`.
    private var commandedTarget: Double?
    private var power: Double
    private var cadence: Double
    // A real trainer reports power whenever the rider pedals — independent of FTMS
    // Start/Stop — so we default to running. Stop/Pause can still coast it to 0.
    private var running = true

    init(ftp: Int = 200, cadence: Double = 90, baseline: Int = 100,
         powerTau: Double = 1.5, noiseW: Double = 4.0) {
        self.ftp = ftp
        self.cadenceSetpoint = cadence
        self.baseline = Double(baseline)
        self.power = Double(baseline)
        self.cadence = cadence
        self.powerTau = powerTau
        self.noiseW = noiseW
    }

    var isRunning: Bool { running }

    func setTargetPower(_ watts: Double) { commandedTarget = max(0, watts) }
    func start() { running = true }
    func stop() { running = false }

    /// Advance the model by `dt` seconds and return current telemetry.
    func update(dt: Double) -> Telemetry {
        if !running {
            // Coasting: power bleeds off, cadence falls to zero.
            power += (0 - power) * min(1, dt / powerTau)
            cadence += (0 - cadence) * min(1, dt / 0.8)
        } else {
            let target = commandedTarget ?? baseline
            let alpha = min(1, dt / powerTau)
            power += (target - power) * alpha
            power = max(0, power + gaussianNoise(sigma: noiseW))
            cadence = cadenceSetpoint + gaussianNoise(sigma: 1.5)
        }
        return telemetry()
    }

    private func telemetry() -> Telemetry {
        let powerW = Int(power.rounded())
        let cadenceRpm = running ? max(0, cadence) : 0
        let speedKmh = powerW <= 0 ? 0 : 12.0 + 0.06 * Double(powerW)
        return Telemetry(powerW: powerW, cadenceRpm: cadenceRpm, speedKmh: speedKmh)
    }

    /// Box–Muller Gaussian sample.
    private func gaussianNoise(sigma: Double) -> Double {
        let u1 = Double.random(in: Double.leastNonzeroMagnitude...1)
        let u2 = Double.random(in: 0...1)
        let z = (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
        return z * sigma
    }
}
