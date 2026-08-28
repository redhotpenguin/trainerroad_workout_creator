import Foundation

// Unbuffered stdout so control-point/telemetry logs appear live (and survive a non-TTY pipe).
setvbuf(stdout, nil, _IONBF, 0)

let config = TrainerConfig.parse(CommandLine.arguments)
print("TrainerSim starting (name=\(config.name), ftp=\(config.ftp))")
let sim = FTMSPeripheral(config: config)
sim.start()

// Keep the Mac awake and out of App Nap while advertising as a trainer.
let activity = ProcessInfo.processInfo.beginActivity(
    options: [.userInitiated, .idleSystemSleepDisabled],
    reason: "Trainer simulator advertising over BLE")

// CoreBluetooth callbacks land on the main run loop; keep it alive.
RunLoop.main.run()

ProcessInfo.processInfo.endActivity(activity)
