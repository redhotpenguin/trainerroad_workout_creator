import Foundation

/// Minimal command-line configuration (no external dependencies).
struct TrainerConfig {
    var name = "KICKR BIKE 0001"
    var ftp = 200
    var cadence = 90.0
    var baseline = 100
    var telemetryHz = 4.0  // real FTMS trainers notify ~4 Hz; smoother for TR's display
    var enableCPS = false  // expose a separate Cycling Power Service (can confuse TR's trainer/power-meter role)

    static func parse(_ args: [String]) -> TrainerConfig {
        var cfg = TrainerConfig()
        var i = 1
        while i < args.count {
            let arg = args[i]
            func next() -> String? { i + 1 < args.count ? args[i + 1] : nil }
            switch arg {
            case "--name":
                if let v = next() { cfg.name = v; i += 1 }
            case "--ftp":
                if let v = next(), let n = Int(v) { cfg.ftp = n; i += 1 }
            case "--cadence":
                if let v = next(), let n = Double(v) { cfg.cadence = n; i += 1 }
            case "--baseline":
                if let v = next(), let n = Int(v) { cfg.baseline = n; i += 1 }
            case "--cps":
                cfg.enableCPS = true
            case "--hz":
                if let v = next(), let n = Double(v) { cfg.telemetryHz = n; i += 1 }
            case "-h", "--help":
                print("""
                TrainerSim — KICKR Bike FTMS simulator (Phase 1)
                Usage: TrainerSim [--name NAME] [--ftp WATTS] [--cadence RPM] [--hz RATE]
                """)
                exit(0)
            default:
                FileHandle.standardError.write(Data("Ignoring unknown arg: \(arg)\n".utf8))
            }
            i += 1
        }
        return cfg
    }
}
