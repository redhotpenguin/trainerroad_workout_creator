# TrainerSim (macOS / CoreBluetooth)

A software smart trainer that presents a **Fitness Machine Service (FTMS)** over BLE so
TrainerRoad can connect to it as a controllable trainer and run WorkoutCreator workouts
end-to-end. This is the **active route** (functional end-to-end testing) — see
[`../TRAINER_SIM_PLAN.md`](../TRAINER_SIM_PLAN.md). The Python/BlueZ `../trainer_sim/` is the
on-ice Pi alternative.

**Status: Phase 1 — FTMS MVP.** Advertises as a KICKR Bike, accepts an ERG connection, obeys
Request Control / Start / **Set Target Power** / Stop, and streams Indoor Bike Data
(speed/cadence/power) from a lag-based rider model. Heart Rate + Cycling Power services and the
optional Wahoo proprietary char come in later phases.

## Requirements

- macOS with built-in Bluetooth, Swift 5.9+ toolchain (Xcode or Command Line Tools).
- **TrainerRoad on a *separate* device** (iPhone / iPad / 2nd Mac). A Mac can't connect to a
  BLE peripheral it is itself advertising, so TR cannot run on this same Mac. (See the plan.)

## Build & run

```bash
cd TrainerSim
swift build
.build/debug/TrainerSim
# options:
#   --name "KICKR BIKE 0001"   advertised name
#   --ftp 200                  rider FTP (watts)
#   --cadence 90               cadence setpoint (rpm)
#   --hz 2                     telemetry notification rate
```

Or open `Package.swift` in Xcode and run the `TrainerSim` scheme.

### Bluetooth permission (first run)

The first time it runs, macOS shows **"<Terminal> wants to use Bluetooth."** — approve it
(System Settings → Privacy & Security → Bluetooth). Until then CoreBluetooth stays
unauthorized and you'll see no "Bluetooth powered on" line. The permission is attributed to
the terminal app (Terminal/iTerm) or to Xcode if you run it there.

Expected healthy startup:

```
TrainerSim starting (name=KICKR BIKE 0001, ftp=200)
Bluetooth powered on — registering FTMS service
Advertising as 'KICKR BIKE 0001'. Connect from TrainerRoad. Ctrl-C to stop.
```

While running, every control-point command from TR is logged live:

```
Central subscribed to 2AD2 (1 total)
[ctrl] start/resume
[ctrl] set target power = 154 W
[ctrl] set target power = 268 W
```

## Pair from TrainerRoad

1. Create a workout in WorkoutCreator and sync it to your TrainerRoad account.
2. Run `TrainerSim` on this Mac (approve the Bluetooth prompt).
3. On the **phone/tablet**, TrainerRoad → Devices → scan and add **KICKR BIKE 0001**. It
   should appear as both a **Power** source and a **Controllable Trainer**.
4. Open the synced workout and start it. TR sends ERG target-power commands; the simulator
   follows them and the graph advances through the intervals to completion.

## Layout

| File | Role |
|---|---|
| `Sources/TrainerSim/FTMS.swift` | FTMS UUIDs, opcodes, payload builders (layouts match the Python scaffold) |
| `Sources/TrainerSim/Rider.swift` | Rider model — power follows ERG target via first-order lag + noise |
| `Sources/TrainerSim/FTMSPeripheral.swift` | `CBPeripheralManager` delegate — GATT, control point, telemetry loop |
| `Sources/TrainerSim/TrainerConfig.swift` | CLI argument parsing |
| `Sources/TrainerSim/main.swift` | Entry point — keep-awake activity + run loop |

## Notes / known constraints (macOS CoreBluetooth)

- Advertising carries only the local name + the FTMS 16-bit UUID (macOS honors nothing else);
  no Wahoo manufacturer data. Fine for functional testing — TR keys off name + FTMS.
- Keep the process foreground and the Mac awake; it holds an `idleSystemSleepDisabled` activity
  while running, but don't background it.
- Folding this into the WorkoutCreator Xcode project as a `TrainerSim` target (to reuse
  `MRCParser`) is a later option; standalone SwiftPM keeps it CLI-buildable for now.
