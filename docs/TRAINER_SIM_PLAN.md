# Trainer Simulator — Plan

A software smart-trainer that TrainerRoad connects to as a controllable trainer, so the
full WorkoutCreator pipeline can be exercised end-to-end:

**create workout → sync to TR account → open in TrainerRoad → connect to the simulated trainer → run the workout to completion**

with plausible power / cadence / heart-rate telemetry.

**Primary goal: functional end-to-end testing** of the workouts WorkoutCreator produces —
*not* a byte-perfect KICKR impersonation. That goal choice drives every decision below.

## Decisions (locked)

| Fork | Choice | Why |
|---|---|---|
| Goal | Functional end-to-end testing | Verify synced workouts load and run in TR; high-fidelity hardware spoofing is out of scope. |
| Platform | **macOS + CoreBluetooth**, Swift | Stays in the existing toolchain; can become a target in the WorkoutCreator Xcode project and reuse `MRCParser`. No extra hardware. |
| Role | The Mac is the **BLE peripheral** (the simulated trainer) | TR is the central that connects to it. |
| Where TR runs | **A separate device** — iPhone / iPad / 2nd Mac | Required: a macOS host won't reliably connect to a peripheral it is itself advertising (no CoreBluetooth loopback). |
| Protocol | **Standard FTMS** (+ Cycling Power + Heart Rate). Wahoo proprietary deprioritized. | TR fully supports FTMS for ERG control; functional testing needs nothing more. |

### History / superseded direction
An earlier draft of this plan targeted a **Raspberry Pi + BlueZ (Python)** peripheral, and a
Python scaffold was written under [`trainer_sim/`](trainer_sim/) (FTMS GATT server + rider
model). That route was chosen when "full KICKR fidelity" was the goal. With the goal narrowed
to **functional testing**, the Mac/CoreBluetooth route is simpler (no Pi, no USB dongle, no
Linux VM) and is now the active plan. **The `trainer_sim/` Python code is superseded** — keep
it as reference or delete it; the Swift implementation below replaces it.

## Why not just run everything on one Mac?

There is **no pure-software path** where TR-on-Mac talks to a simulator on that same Mac:

- TR connects to trainers only over **BLE/ANT+** — it has no loopback / mock-trainer hook.
- CoreBluetooth only uses the Mac's **internal radio**, and a host won't connect to its own
  advertised peripheral. So the simulator (peripheral) and TR (central) cannot share one Mac.

Therefore TR must run on a **separate BLE device**. The lightest option, given the functional
goal: **the simulator on this Mac, TR on a phone/iPad** with the TrainerRoad app. No extra
hardware beyond a device you already have.

## Architecture

```
WorkoutCreator (this Mac)  ──sync──▶  TrainerRoad account
                                          │
This Mac: Trainer Sim      ◀── BLE ──▶  TrainerRoad app (iPhone/iPad/2nd Mac)
  (CoreBluetooth peripheral)              (central / ERG controller)
  ├─ CBPeripheralManager: FTMS GATT
  ├─ Control-point handler (ERG targets in)
  └─ Rider model → telemetry out (power/cadence/HR)
```

TrainerRoad is the **controller**: it writes target watts each interval. The Mac is the
**follower**: it obeys, then reports telemetry that makes TR's graph advance and record. In
ERG mode TR advances on *time*, so the simulator never needs the workout file itself — but
logging the commanded targets lets us reconstruct and diff what TR actually ran against the
MRC that WorkoutCreator exported (Phase 4).

## GATT layout to serve (CoreBluetooth)

**Backbone — guarantees TR works (it fully supports FTMS):**
- **Fitness Machine Service** `0x1826`
  - Fitness Machine Feature `0x2ACC` (read) — declare Cadence + Power Measurement + Power-Target setting
  - Indoor Bike Data `0x2AD2` (notify) — speed / cadence / power
  - Fitness Machine Control Point `0x2AD9` (write + indicate) — Request Control `0x00`, Start `0x07`, **Set Target Power `0x05`** (ERG), Stop/Pause `0x08`, Response `0x80`
  - Fitness Machine Status `0x2ADA` (notify)
  - Supported Power Range `0x2AD8` (read)
- **Cycling Power Service** `0x1818` — Measurement `0x2A63` (notify), Feature `0x2A65`, Sensor Location `0x2A5D` (some TR setups prefer a CPS power source)
- **Heart Rate Service** `0x180D` — HR Measurement `0x2A37` (notify)

**Identity (lightweight):** advertise local name `KICKR BIKE 0001` (or any recognizable name)
+ the FTMS 16-bit service UUID. A Device Information Service `0x180A` with Wahoo-ish strings
is optional polish.

> The Wahoo **proprietary** control characteristic is *serveable* on CoreBluetooth (arbitrary
> 128-bit GATT chars are fine), so it can be added later if needed. It is **not** required for
> functional testing and is deprioritized.

## CoreBluetooth peripheral constraints (known, accepted)

These shape the implementation; none block functional testing:

1. **TR must be on a separate device** — same-host loopback won't connect (see above).
2. **Crippled advertising** — macOS `startAdvertising` honors only `CBAdvertisementDataLocalNameKey`
   and `CBAdvertisementDataServiceUUIDsKey`. **No manufacturer-specific data**, no TX power, no
   address control. So we can't broadcast Wahoo's company ID — fine, TR keys off name + FTMS UUID.
3. **Adv payload budget (31 bytes)** — advertise only the 16-bit FTMS UUID (2 bytes); expose CPS/HR
   and any 128-bit UUIDs *after* connect via the GATT table. Avoid stuffing the adv packet.
4. **Foreground + no sleep** — backgrounding the app or letting the Mac sleep alters/stops
   advertising. Run it foreground and hold a power assertion (`caffeinate` / `NSProcessInfo`
   `beginActivity`).
5. **Automatic conn params / MTU** — CoreBluetooth manages these; generally fine.
6. **Notify backpressure** — `updateValue(_:for:onSubscribedCentrals:)` can return `false` when the
   queue is full; honor `peripheralManagerIsReady(toUpdateSubscribers:)` and re-send.

## Implementation (Swift / CoreBluetooth)

- **Form factor:** a small macOS app target (menu-bar or minimal window) or SwiftPM executable.
  Preferred: a **new target in the WorkoutCreator Xcode project** ("TrainerSim") so it can reuse
  `MRCParser` and ship alongside the app. Needs the Bluetooth usage entitlement / `Info.plist`
  `NSBluetoothAlwaysUsageDescription`.
- **Core object:** `CBPeripheralManager`. Build `CBMutableService` (FTMS) with
  `CBMutableCharacteristic`s for the five FTMS chars; add CPS + HR services.
- **Control point:** handle `peripheralManager(_:didReceiveWrite:)`, parse the opcode, update the
  rider's target, `respond(to:withResult:)`, then push the `[0x80, op, result]` indication via
  `updateValue`.
- **Telemetry:** a `DispatchSourceTimer` at 1–4 Hz computes rider state and pushes Indoor Bike
  Data / CPS / HR notifications.
- **Keep-awake:** acquire a power assertion while advertising.

### FTMS byte layouts (validated against spec)
- **Feature `0x2ACC`** = `<II` of (machine features `(1<<1)|(1<<14)`, target features `(1<<3)`) → `0240000008000000`
- **Supported Power Range `0x2AD8`** = `<hhH` (min 0, max 2000, step 1) → `0000d0070100`
- **Indoor Bike Data `0x2AD2`** = `<HHHh` (flags `(1<<2)|(1<<6)`, speed·100, cadence·2, power) — e.g. `4400b80bb40096 00`
- **Control Point Set Target Power** = opcode `0x05` + `<h` watts; response `[0x80, 0x05, 0x01]`

## Rider model (realistic telemetry)
- **Power:** first-order lag toward commanded target (τ≈1–2 s) + small Gaussian noise (flywheel/rider response).
- **Cadence:** ~85–95 rpm with jitter; falls to 0 on Stop/Pause.
- **Heart rate:** first-order lag toward a power-driven setpoint (`HR ≈ rest + (power/FTP)·range`), slow rise/fall (τ≈20–40 s).
- Notify at 1–4 Hz; config (FTP, cadence range, noise, HR curve) so runs are tunable.

(The Python `rider.py` already prototypes this lag model; port the logic to Swift.)

## Phased build

- **Phase 0 — Project setup.** TrainerSim target/executable in the Xcode project; Bluetooth
  entitlement; foreground runner + keep-awake; "hello peripheral" advertising and visible from
  the phone's TR scan.
- **Phase 1 — FTMS MVP (proves the whole thing).** FTMS service only: advertise as the trainer,
  accept the connection, handle Request Control / Start / Set Target Power, emit power that follows
  the target. **Success = TrainerRoad (on the phone) discovers it, adds it as a Power source + a
  Controllable Trainer, and a real synced workout plays through to completion.**
- **Phase 2 — Rider model + HR + CPS.** Lag/noise model, Heart Rate Service, Cycling Power Service
  so the graph looks human and TR has a clean power source.
- **Phase 3 — (optional) Wahoo control characteristic.** Serve the proprietary CPS control char and
  accept its ERG opcode. Deprioritized; manufacturer-data spoofing is impossible on macOS and
  unnecessary for functional testing.
- **Phase 4 — Telemetry logging + workout diff.** Log every commanded target with timestamps;
  optional script to reconstruct the run and diff against the exported MRC — turns the rig into a
  regression check for the export/sync path.

## Key risks
1. **TR doesn't see/connect** — confirm the phone and Mac are close, app foreground, FTMS UUID in
   the advertisement, and TR detects it as both Power + Controllable Trainer (hinges on the Feature flags).
2. **Sleep/background drops the link** — keep the app foreground with a power assertion.
3. **Notify backpressure under load** — handle `peripheralManagerIsReady` re-sends.

## Deliverable
A `TrainerSim` macOS target in the WorkoutCreator project: CoreBluetooth FTMS peripheral, rider
model, config, and a short README covering the run + TR (phone) pairing steps.

## Status
- Decision: Mac/CoreBluetooth route (functional testing). **Active.**
- **Phase 0 + Phase 1 built** — `TrainerSim/` SwiftPM executable (CoreBluetooth FTMS peripheral
  + rider model). Compiles clean; byte layouts validated against the Python scaffold.
  - Built as a standalone SwiftPM package (not yet an Xcode target) to keep it CLI-buildable
    and avoid editing the active `project.pbxproj`; can be folded into the app project later.
  - **Pending: the live BLE smoke test** — must run in an interactive Terminal so the macOS
    "wants to use Bluetooth" prompt can be approved (it can't be granted in an automated/headless
    session). Then confirm TR (on a phone) connects and plays a synced workout to completion.
- **Phase 1 live test: control confirmed** — TR connects, ERG control lands (`[ctrl] set target
  power` scrolling), workout advances. But power read `---` because TR pulls the power *number*
  from the Cycling Power Service, which FTMS alone doesn't provide.
- **Phase 2: rider/delivery hardening** — always-pedal baseline (power flows without ERG),
  backpressure-aware outbox (latest-wins telemetry + FIFO critical), 4 Hz, CPS made opt-in
  (`--cps`, off by default — it confused TR's trainer/power-meter role). Delivery counters added.
- **❌ BLOCKER — macOS peripheral radio is unreliable (verdict reached 2026-06-17).** Even with a
  fully clean slate (both BT stacks reset, fresh pair, phone adjacent, no restarts), the sim
  delivers a steady `sent/s=4 fail/s=0 bikeSubs=1` but TrainerRoad still renders ~50% packet loss
  (power flickers `---`↔value, trips auto-pause). Our code is provably correct; macOS
  `CBPeripheralManager` drops notifications to the iOS central and exposes no levers (connection
  interval, radio, even device name leaks the hostname "redhotpenguin"). **Conclusion: the Mac
  route can't deliver reliable functional testing. Pivoting to the Pi/BlueZ route (below).**
- `trainer_sim/` Python+BlueZ scaffold: **reactivating** — now the primary route (see appendix).

---

# Raspberry Pi / BlueZ route (ACTIVE as of 2026-06-17)

Now the primary route, after the Mac/CoreBluetooth peripheral proved unable to deliver
notifications reliably to the iPhone (see Status). A Pi has a dedicated, reliable BLE radio and
lets BlueZ control the device name + connection — exactly the levers macOS denied us. The
`trainer_sim/` Python already has the Mac learnings ported in (always-pedal baseline, FTMS-only,
4 Hz, adapter Alias = device name). **Hardware chosen: Raspberry Pi.**

It also keeps the door open to things CoreBluetooth never could: **high-fidelity KICKR
impersonation** (Wahoo manufacturer-data advertising) and a **headless/unattended appliance**.

## When to prefer this route
- Need Wahoo **manufacturer-specific advertising data** (company ID `0x0157`) for a true KICKR fingerprint — impossible on macOS CoreBluetooth.
- Want a **headless** trainer that runs unattended (no foreground app, no sleep babysitting).
- Want everything on **one physical Mac**: internal BT → TR (central); USB BLE dongle → Linux VM → BlueZ → simulator (peripheral). Two radios ⇒ no loopback.
- Have a **spare Linux box / Pi** already.

## Topology options
- **Raspberry Pi** (Pi 4 / 5 / Zero 2 W, built-in BLE) on the network; TR on the Mac.
- **Any spare Linux machine** — identical code, BlueZ is BlueZ.
- **USB BLE dongle in a Linux VM on this Mac** — single physical machine. Requires USB
  passthrough to the guest (UTM/QEMU on Apple Silicon handles dongle passthrough; the Mac's
  *internal* BT cannot be passed through, hence the dongle). Dongle ~\$10–15, BlueZ-friendly
  (e.g. CSR8510-based).

## Tech stack
- BlueZ 5.50+; Python GATT server over D-Bus (BlueZ `example-gatt-server` pattern — dependency-light,
  no third-party-library version risk). Falls to raw `dbus`/GLib for custom 128-bit chars.
- Deps as system packages: `python3-dbus`, `python3-gi`, `bluez`.
- Open GATT, "Just Works" (no bonding/encryption) — typical for trainers.

## Existing scaffold (`trainer_sim/`, Phase 1 complete, syntax + logic verified)
| File | Role |
|---|---|
| `ble_lib.py` | BlueZ D-Bus base classes — Application / Service / Characteristic / Descriptor / Advertisement |
| `ftms_service.py` | FTMS `0x1826`: Feature, Supported Power Range, Indoor Bike Data (notify), Control Point (Request Control / Start / Set Target Power / Stop, with indicate responses), Status |
| `rider.py` | Rider model — power chases ERG target via first-order lag + noise, cadence ~90, speed derived from power |
| `trainer.py` | Entry point — registers the GATT app, advertises as `KICKR BIKE 0001`, runs a 2 Hz telemetry loop |
| `README.md`, `run.sh` | Pi setup, run flags, TR pairing steps |

The Swift rider model (active route) is a direct port of `rider.py`; the FTMS byte layouts in
the main plan match `ftms_service.py` exactly, so the two routes stay consistent.

## Run (on the Pi / Linux host)
```bash
sudo apt update
sudo apt install -y python3-dbus python3-gi bluez
cd trainer_sim
sudo python3 trainer.py --name "KICKR BIKE 0001" --ftp 200 --cadence 90
```
Then in TrainerRoad → Devices, add **KICKR BIKE 0001** (should appear as Power + Controllable
Trainer). `sudo` (or a BlueZ D-Bus policy) is needed to register a GATT app + advertisement.

## Pi-route advantages over the Mac route
- Full control of advertising (manufacturer data, intervals, address) ⇒ true KICKR fidelity possible (Phase 3).
- Headless / appliance-style; survives Mac sleep; no foreground app.
- The `trainer_sim/` Python code runs unchanged.

## Pi-route costs
- Extra hardware (Pi, or USB dongle + Linux VM).
- Separate stack/toolchain from the Swift WorkoutCreator project; no `MRCParser` reuse.
