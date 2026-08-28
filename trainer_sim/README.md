# Trainer Simulator (KICKR Bike emulator)

A Raspberry Pi BLE peripheral that impersonates a Wahoo KICKR Bike so TrainerRoad can
connect to it as a controllable trainer and run WorkoutCreator workouts end-to-end.

See [`../TRAINER_SIM_PLAN.md`](../TRAINER_SIM_PLAN.md) for the full design and phase plan.

**Status: PRIMARY route (FTMS MVP).** Advertises as a KICKR Bike, accepts an ERG connection,
obeys Set Target Power, and streams Indoor Bike Data (speed/cadence/power). Heart rate and the
Wahoo proprietary control layer come in later phases.

> **Why the Pi and not the Mac:** a macOS/CoreBluetooth prototype was built first
> (`../TrainerSim/`) and worked at the code level, but macOS as a BLE *peripheral* dropped ~50%
> of notifications to the iPhone (power flickered `---`, tripping auto-pause) and exposed no
> levers to fix it. The Pi has a dedicated, reliable radio. See `../TRAINER_SIM_PLAN.md`.

### Lessons baked in from the Mac prototype

- **Always-pedal baseline.** The rider rides at `--baseline` watts (default 100) before any ERG
  target arrives — a real trainer reports power whenever pedalled. If power is 0, TR shows `---`
  and auto-pauses.
- **FTMS-only.** No Cycling Power Service. Exposing CPS made TR pair the device as a *power
  meter* instead of a *controllable trainer*, breaking ERG control. TR reads power fine from FTMS
  Indoor Bike Data.
- **4 Hz telemetry**, and the BlueZ adapter **Alias** is set to the device name (BlueZ controls
  the GAP name; macOS couldn't — it leaked the hostname).

## Hardware / OS

- Raspberry Pi with built-in BLE (Pi 4, Pi 5, or Zero 2 W) running Raspberry Pi OS
- BlueZ 5.50+ (`bluetoothd --version`)

## Setup

```bash
sudo apt update
sudo apt install -y python3-dbus python3-gi bluez

# Confirm the adapter is up
bluetoothctl show
```

`python3-dbus` and `python3-gi` (PyGObject/GLib) are the only dependencies and are best
installed as system packages — they bind to system libraries and don't play well with pip.

## Run

```bash
cd trainer_sim
sudo python3 trainer.py
# options:
#   --name "KICKR BIKE 0001"   advertised name (also set as the BlueZ adapter Alias)
#   --ftp 200                  rider FTP (watts)
#   --cadence 90               cadence setpoint (rpm)
#   --baseline 100             watts ridden before any ERG target (keeps power flowing)
```

Healthy startup looks like:

```
Using adapter: /org/bluez/hci0
GATT application registered
advertisement registered
Advertising as 'KICKR BIKE 0001'. Connect from TrainerRoad. Ctrl-C to stop.
[telem] power=101W cad=90 running=True
```

`sudo` (or a BlueZ D-Bus policy) is required to register a GATT application and an
advertisement on the system bus.

## Pair from TrainerRoad

1. Create a workout in WorkoutCreator and sync it to your TrainerRoad account.
2. Start `trainer.py` on the Pi.
3. In TrainerRoad → **Devices**, scan and add **KICKR BIKE 0001**. It should appear as
   both a **Power** source and a **Controllable Trainer**.
4. Open the synced workout and start it. TrainerRoad sends ERG target-power commands;
   the simulator follows them and the graph advances through the intervals.

The console logs each control-point command (`set target power`, `start/resume`, etc.),
which is the seam that grows into target-vs-MRC diffing in Phase 4.

## Troubleshooting

- **`org.bluez.Error.NotPermitted` / registration fails** — run with `sudo`, or add a
  D-Bus policy for your user.
- **TR doesn't see it** — confirm the adapter is powered (`bluetoothctl show`) and not
  already connected/bonded elsewhere; only one central can hold the link at a time.
- **Same Mac as TR** — fine here: the trainer is on the Pi's radio, so there's no
  CoreBluetooth loopback. Keep the Pi within a few meters.
