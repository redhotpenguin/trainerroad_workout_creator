# EXECUTE_WORKOUT_PLAN.md — Coach Says: prescribe and ride a workout on Mac, iPad & iPhone

Status: **proposal** (2026-12-15), open questions answered the same day.
Nothing here is built yet.

## Goal

Rename the app **Coach Says** and add a second major part: **execute a workout** on a smart trainer
(Wahoo KICKR Bike first), on **macOS, iPadOS and iOS (iPhone)**. The workout
*editor* stays Mac-only. Minimum OS: **macOS 26 / iPadOS 26 / iOS 26** (current
release minus one; the SDK today is 27.2). Alongside it:

- **CloudKit sync** of workouts, rides and settings between Mac, iPad and iPhone
  (replaces TrainerRoad as the way workouts move between devices).
- **AI features** using an Anthropic API key the user pastes into Settings,
  model **Claude Haiku 5.5** (`claude-haiku-5-5`):
  1. Create a workout from text ("give me a 15 minute warm up, then 4x4 at 120% FTP").
  2. Add motivational cue text to a workout (same cues as the editor's `[COURSE TEXT]`).
  3. Summarize a completed ride.
- **Ride upload** to **Strava**, **Garmin Connect** and **TrainingPeaks** (each optional).
- **Crash-safe rides**: a savepoint **every 30 seconds** so a crash loses at
  most 30 s and the ride can be resumed.
- **Repo cleanup** first, so the new work lands in a clean structure.
- **New look: yellow and black** ("the yellow jersey") in place of the current
  red-and-white, which reads too much like TrainerRoad.

**Initial equipment:** Wahoo **KICKR Bike** (with **Direct Connect / DIRCON**),
Wahoo **TICKR** optical heart-rate monitor, Wahoo **KICKR Headwind** fan.
The bike's DIRCON runs over **Wi-Fi, on the same network** as the Mac/iPad/iPhone.

`TrainerSim/` and `trainer_sim/` are left untouched.

---

## Phase 0 — Prerequisites & repo cleanup (no behavior change)

**Status: done (2026-12-15).** App renamed to Coach Says (`CoachSays/`,
`com.phred.coachsays`, team-signed, macOS 26 minimum), docs in `docs/`, legacy
material deleted, XcodeGen synced folders, tests split, V7 migration, injected
database, errors surfaced, Settings (FTP, units), yellow/black accent and icon.
Left for later phases: iOS icon sizes and dark/tinted variants (Phase 1),
the ride screen styling (Phase 3), FTP from rides / ramp test (Phase 3).

### 0.1 Signing (blocking for everything below)

The app is ad-hoc signed today (`CODE_SIGN_IDENTITY = -`). That blocks
CloudKit (needs an iCloud container entitlement under a team), running on a
physical iPad or iPhone, and it's why the keychain prompt reappears after every
rebuild. Set `DEVELOPMENT_TEAM`, automatic signing, Apple Development
identity under the user's **paid Apple Developer Program** team (confirmed).

### 0.2 Repository layout

| Now (root) | Action |
|---|---|
| `ARCHITECTURE.md`, `SCHEMA.md`, `MRC_FORMAT.md`, `API.md` | Move to `docs/`; strip the AS3 reverse-engineering sections (git history keeps them) |
| `RESEARCH.md`, `PLAN.md`, `IMPLEMENTATION.md` | Historical notes: **delete** |
| `sql/` (78 legacy AIR SQL templates) | Reverse-engineering artifacts: **delete** |
| `workouts/` (16 legacy snippet `.mrc`/`.png`) | Already shipped as `Resources/DefaultSnippets`; delete after confirming identical |
| `claude-global-settings.json` | Personal Claude settings; remove from the repo |
| `EXECUTE_WORKOUT_PLAN.md`, `TRAINER_SIM_PLAN.md` | → `docs/` |
| `TrainerSim/`, `trainer_sim/` | Leave alone |
| `CLAUDE.md`, `README.md`, `LICENSE`, `NOTICE`, `tools/` | Stay |

### 0.3 Xcode project hygiene

- Convert app groups to **Xcode folder-synchronized groups**
  (`PBXFileSystemSynchronizedRootGroup`) so adding a file no longer requires
  hand-editing `project.pbxproj`.
- Split `WorkoutCreatorTests.swift` (one 250-line file) into per-module test files.

### 0.4 Code cleanup worth doing before building on it

- **Snippet primary-key bug**: since V5, `WorkoutFileID` is the primary key and
  every snippet uses `-1`, so only one snippet can exist (the DB holds just
  "Sweet Spot Warm Up" of the 7 bundled ones). Snippets now get their own
  negative ids (-1, -2, …), so `isSnippet` is `id < 0` (migration V7 + seeder).
- **Stable workout identity**: backfill `WorkoutFileGUID` (UUID) for every row
  (V7). CloudKit record names and ride→workout links use it; the integer id
  stays as the local key and TrainerRoad id.
- `WorkoutStore` and the repository swallow errors (`catch {}`); surface them.
- `AppDatabase.shared` singleton → injected, so tests and previews can use an
  in-memory DB.
- `AppCommands`: move export into its own type; keep "Dump All Workouts" debug-only.
- **App-owned FTP setting**. FTP currently comes from the cached TrainerRoad
  profile (233 W). Add Settings ▸ FTP, seeded from that value and synced via
  CloudKit. Every ride records the FTP it used. Three ways to set it (Phase 3
  adds the last two):
  1. **Typed in** Settings.
  2. **95% of best 20-minute power**: after each ride the app computes the best
     20-min mean-max power; if 95% of it beats the current FTP it offers
     "Update FTP to N W?" (never silently). Settings also shows the value
     across rides from the last 90 days.
  3. **Ramp test**: a bundled ramp-test workout (start ≈ 50% FTP, +20 W per
     minute until failure, ERG on). FTP = **75% of the best 1-minute power**;
     the ride ends when cadence stays under ~50 rpm for 5 s or the rider
     presses *Done*. Result offered as the new FTP.
- **Units setting**: **imperial by default** (mph, miles, °F, lb, ft) with a
  metric option in Settings ▸ Units; synced. Watts, W/kg, bpm and rpm are
  unit-free. Stored values are always SI; conversion happens only at display
  and export.

### 0.5 Look & feel: yellow jersey

Today the red-and-white comes from the **app icon** (red "WC" on white). The
app sets no accent color, so it uses the system default blue.

- **Palette**: jersey yellow (≈ `#FFD100`) on black/near-black
  (`#0B0B0B`, with `#1C1C1E` for raised surfaces). Defined once as asset-catalog
  colors (`AccentColor`, `BrandYellow`, `BrandBlack`, `BrandSurface`) with
  light/dark variants. Yellow text on white fails contrast, so in light mode
  yellow is used for fills, with black text on them.
- **Accent**: set `AccentColor` = yellow (selection, buttons, toggles, progress).
- **Ride screen**: black background, yellow for the target/primary numbers.
  This is the screen most worth getting right (read at a glance, mid-effort).
- **App icon**: new icon, **black "WC" on yellow**, in every size for macOS
  and iOS/iPadOS (single-size icon asset plus the dark/tinted variants).
- **Power-zone colors** stay as data colors (each zone needs its own hue), but
  get re-checked against black so none clash with the accent yellow.
- Red stays only for errors and destructive actions.

---

## Phase 1 — Shared code & a multiplatform app

**Status: done (2026-12-15).** `Packages/WorkoutKit` with `WorkoutCore`,
`Persistence` and `TrainerRoadSync` (Mac); tests moved into the package (the
app test target is gone). One multiplatform target builds for Mac, iPad and
iPhone; iOS app icon added. iPad/iPhone: Library tab (list, preview, import
`.mrc`/`.zwo` from Files) and Settings; Ride and Rides tabs are placeholders.
Pulled forward from Phase 3 and running on a **simulated trainer**: the ride
screen (`Ride/RideSession`, `RideView`) with power/target/interval tiles, HR,
cadence, W′ balance, kJ, NP and finish time; chart with target, power, HR and
cadence (HR/cadence on a shared right axis scaled to the intervals); ±1%
intensity, auto-pause below 20 rpm with an End Workout button while paused;
rep/recovery notes and fade encouragement (`RideMetrics`, `RepTracker`,
`FadeDetector`). Not yet: real devices (Phase 2), recording/savepoints and
upload (Phase 3), the Mac sidebar *Rides* section and a phone-specific
compact chart, landscape screenshots reviewed.

### Module structure (local Swift package `Packages/WorkoutKit`)

| Module | Contents | Platforms |
|---|---|---|
| `WorkoutCore` | Models (`WorkoutFile`, `WorkoutDetails`, intervals, cues), `MRCParser`/`MRCWriter`, `PowerMetrics`, `WorkoutExporter`, new `WorkoutTimeline` (target power at time *t*, ramps, cues) | all |
| `Persistence` | GRDB `AppDatabase`, migrations, `WorkoutRepository`, new `RideRepository` | all |
| `CloudSync` | CKSyncEngine integration (Phase 4) | all |
| `TrainerKit` | CoreBluetooth devices: FTMS trainer, heart rate, cycling power (Phase 2) | all |
| `RideEngine` | Workout execution state machine, ERG control, recording, savepoints (Phase 3) | all |
| `CoachAI` | Anthropic Messages API client + the three AI features (Phase 5) | all |
| `RideExport` | FIT encoder + Strava / Garmin Connect uploaders (Phase 3); TrainingPeaks via Garmin | all |
| `TrainerRoadSync` | Existing TR client + sync, isolated so it can be deleted after the cutoff | Mac |

### App target

One **multiplatform app target** (macOS 26+, iOS/iPadOS 26+). The shared
CloudKit container and keychain group are simplest with one target. The
higher minimum also means the new design language comes for free and
CKSyncEngine, Observation and Swift 6 concurrency need no fallbacks.

- **Mac**: sidebar sections *Library*, *Rides*; detail shows the **Editor** or **Ride**.
- **iPad**: *Library* (read-only list + workout preview), *Ride*, *Rides*,
  *Settings*. No editor (`#if os(macOS)` around the editor views and `AppCommands`).
- **iPhone**: same features as iPad in a compact layout: *Library*, *Ride*,
  *Rides*, *Settings* in a tab bar. The ride screen gets a portrait layout
  (power/target large, HR and cadence beneath, chart collapsed to a strip) and
  a landscape layout for a handlebar mount.
- Until CloudKit lands, iPad and iPhone get workouts by opening `.mrc`/`.zwo` files from
  the Files app (cheap stopgap that also stays useful afterwards).

---

## Phase 2 — TrainerKit (Bluetooth)

**Discovery done (2026-12-16):** see `docs/DEVICES.md`. DIRCON on port 36866
works with the framing above; FTMS supports ERG (power target) at 0–2500 W;
the TICKR FIT gives HR without RR; Headwind fan control is on A026EE0C/E038.

**Read-only connection done (2026-12-16):** `TrainerKit` package module and
the app's `DeviceManager` / Devices screen. Verified on the real KICKR Bike
over Wi-Fi and Bluetooth (power and cadence arrive; Wi-Fi preferred and
remembered). Ride screen uses live readings when a trainer is connected,
else the simulator. Still to do: heart rate checked live with the TICKR,
ERG control (FTMS control point; needs the rider on the bike), Headwind.

### Your equipment and how each connects

| Device | Connection | What we get |
|---|---|---|
| **KICKR Bike** | **DIRCON** over Wi-Fi (same network) preferred, Bluetooth as fallback | FTMS (ERG control + bike data), Cycling Power |
| **TICKR** (optical) | Bluetooth Heart Rate service | Heart rate, battery. Optical sensors generally don't report RR intervals, so no HRV from this device |
| **KICKR Headwind** | Bluetooth (Wahoo proprietary service) | Fan speed (see below) |

**DIRCON (Wahoo Direct Connect).** The KICKR Bike advertises itself on the
local network via Bonjour (`_wahoo-fitness-tnp._tcp`). A TCP connection
carries the same Bluetooth-style operations (discover services and
characteristics, read, write, enable notifications) in small framed messages.
So the **FTMS and Cycling Power parsers are shared**, and only the transport
differs:

- `protocol GATTTransport` with `BLETransport` (CoreBluetooth) and
  `DIRCONTransport` (Network.framework: `NWBrowser` + `NWConnection`; works on
  macOS, iPadOS and iOS).
- Prefer DIRCON when the bike is found on the network: Wi-Fi is more
  reliable than Bluetooth for the device that controls resistance, and it
  leaves Bluetooth to the TICKR and Headwind.
- iPad and iPhone need `NSLocalNetworkUsageDescription` and `NSBonjourServices`; the Mac
  sandbox needs the network-client entitlement.
- The DIRCON framing is not officially published by Wahoo. Implement it from
  the open-source implementations and verify against packet captures from
  your bike (part of the discovery task below).

**KICKR Headwind.** The fan has its own modes and can follow heart rate or
speed by pairing directly with the TICKR/KICKR, with no app involved. App
control (set fan % by workout intensity, or turn it on at ride start) goes
through Wahoo's **undocumented** Bluetooth service, which the community has
reverse-engineered. Plan: (1) the discovery dump records its services; (2) if
control works reliably, add fan modes *Off / Manual % / Follow HR / Follow
power zone*, with automatic off when the ride ends; (3) if not, rely on the
fan's built-in HR/speed mode and document it. Stretch goal, not on the
critical path.

### Starting point: `../racemate`

`racemate/RaceMate/BluetoothManager.swift` (218 lines) has working code for:

| Reuse | Notes |
|---|---|
| Scan for HR (`0x180D`) + FTMS (`0x1826`) peripherals, connect by role | Port as is |
| Heart Rate Measurement `0x2A37` parse (8/16-bit) | Extend: RR intervals (flag bit 4), sensor contact, energy |
| FTMS Indoor Bike Data `0x2AD2` parse: speed, cadence, power | Extend to every field (below) |
| macOS sandbox Bluetooth entitlement | Add iPad `NSBluetoothAlwaysUsageDescription` + `bluetooth-central` background mode |

What racemate **doesn't** do and we must add:

1. **ERG control** via the FTMS Control Point `0x2AD9`: enable indications,
   then *Request Control* (`0x00`), *Start/Resume* (`0x07`), *Set Target
   Power* (`0x05`, sint16 W), *Stop/Pause* (`0x08`), and *Set Indoor Bike
   Simulation* (`0x11`) for a free-ride/grade mode. Handle the response
   indications (result codes), and *Fitness Machine Status* `0x2ADA` (e.g. the
   trainer reporting that control was lost).
2. Read **Fitness Machine Feature** `0x2ACC` and **Supported Power Range**
   `0x2AD8` to clamp targets.
3. **Cycling Power Service** `0x1818` / Measurement `0x2A63`: power, pedal
   power balance (L/R), accumulated torque, crank revolutions. Use it when the
   bike offers it, as a second power/cadence source.
4. **Auto-reconnect** to remembered devices (store peripheral identifiers);
   flag gaps in the recording on dropouts.
5. Multi-packet FTMS notifications (the "More Data" flag) merged into one sample.
6. Modern concurrency: `@Observable` + `AsyncStream` of samples instead of
   racemate's `ObservableObject`/Combine and its 60-second rolling arrays.

### Metrics to capture from the KICKR Bike (+ HR strap)

| Metric | Source |
|---|---|
| Power (W) | FTMS Indoor Bike Data; CPS as fallback/cross-check |
| Cadence (rpm) | FTMS; CPS crank revolutions |
| Speed (km/h), distance (m) | FTMS |
| Heart rate (bpm) | TICKR `0x2A37`; FTMS HR field if the bike relays one. RR/HRV only if a chest strap is used later |
| Expended energy (kJ / kcal) | FTMS |
| Resistance level, elapsed time | FTMS |
| L/R pedal balance, torque | CPS, if the bike reports them |
| Target power acknowledged / status | Control Point + Machine Status |
| Battery (TICKR, Headwind) | Battery Service `0x180F` |

**First task of the phase**: a *Devices* diagnostic screen (racemate-style
live numbers) that also dumps every service and characteristic the real KICKR
Bike (over both Bluetooth and DIRCON), TICKR and Headwind expose, plus raw
notification bytes to a log. Those dumps become
parser test fixtures. Wahoo's proprietary characteristics (virtual shifting,
incline) are **out of scope**: they're undocumented.

### Device abstraction

`protocol TrainerDevice` (power target in, sample stream out) with
implementations `FTMSTrainer` and **`SimulatedTrainer`**: an in-app fake
(simple rider model) to build and test the ride UI without hardware. This is
separate from `TrainerSim/`, which stays untouched.

---

## Phase 3 — Ride engine & ride UI

### Engine (`RideEngine`)

- States: `idle → ready → countdown → running ⇄ paused → finished | abandoned`.
- Monotonic clock (`ContinuousClock`); 1 Hz tick:
  - Compute target from `WorkoutTimeline` × FTP × intensity scale; send
    *Set Target Power* when it changes (every second during ramps).
  - Record one sample (all metrics + target + elapsed).
- Controls: pause/resume, skip interval, extend interval, intensity ±1–5%,
  ERG on/off, end early.
- **Ride modes** (same engine, recording, savepoints and export):
  - **Workout**: ERG follows the workout (above).
  - **Free ride**: no workout. The rider sets target watts with +/- buttons
    (ERG), or switches ERG off and uses the bike's shifting (resistance mode).
  - **Simulation**: the rider sets grade (−10 % to +20 %), and optionally
    wind and rider/bike weight; the app sends FTMS *Set Indoor Bike Simulation
    Parameters* (0x11) and the KICKR Bike handles the feel with its virtual
    gears. Later: follow a GPX route's grade profile.
  Free-ride and sim rides can be saved afterwards as a workout ("save what I
  just rode").
- Display values: 3 s smoothed power; interval time remaining; next interval preview.
- Cues: MRC `[COURSE TEXT]` cues (including AI-generated ones) shown at their times.
- Keep the screen awake while riding (`isIdleTimerDisabled` on iPad/iPhone; a
  `ProcessInfo` activity on Mac).
- Optional interval-change beeps and countdown.

### Ride UI (shared SwiftUI)

Big tiles: **target vs actual power**, HR, cadence, interval remaining,
elapsed. Below them, the workout chart (existing `WorkoutChartView`) with a
progress cursor and actual power drawn over the target. A pre-ride sheet
handles device pairing (remembered devices auto-connect) and shows FTP and
the workout preview.

### Crash-safe savepoints (every 30 s)

New tables (migration V8):

- `ride`: `id` UUID, `workoutGUID`, snapshots of the workout name and MRC (so
  edits to the workout don't change past rides), `ftp`, `startedAt`,
  `endedAt`, `status` (`inProgress`/`completed`/`abandoned`),
  `elapsedSeconds`, `intensityScale`, `currentIntervalIndex`,
  `lastSavepointAt`, device names, summary stats JSON, `aiSummary`.
- `rideSample`: `rideId`, `t`, target W, power, cadence, HR, speed, distance,
  energy, balance, flags (dropout, paused).
- `rideEvent`: pause/resume/skip/intensity change/disconnect, with timestamps.

Mechanics:

- Samples buffer in memory. **Every 30 s** one GRDB transaction appends the
  buffer and updates the `ride` progress row (SQLite WAL mode). The interval
  is a single constant, to shorten later or keep as the stable default.
- Also save immediately on pause, interval change, `scenePhase` → background,
  and end of ride.
- **On launch**, if a ride is `inProgress`: prompt *Resume at 23:41* (reconnect
  devices, continue the timeline from the saved elapsed time), *Finish and
  save*, or *Discard*.
- Add **MetricKit** crash and hang diagnostics (both platforms) so crashes
  during this unstable period are visible and fixable.
- Tests: kill-and-recover (write a ride, simulate a crash between
  savepoints, check recovery to the last savepoint); timeline math; FTMS
  encode/decode fixtures.

### Rides history

List of completed rides with stats: duration, avg/normalized power, TSS, IF,
avg/max HR, avg cadence, kJ, and per-interval target vs actual (compliance).
Ride detail chart.

### Ride export & upload

**FIT is the format** (all three services take it, and it carries power, HR,
cadence, speed and laps per interval). Written with Garmin's FIT SDK for
Swift, or a small hand-written encoder if that package is a poor fit. A
"Share FIT file" action is always available (Files, AirDrop, email).

Each destination is optional, turned on in Settings ▸ *Accounts*, and has an
"upload automatically after a ride" toggle. Uploads go through a persistent
queue so they retry after being offline or a crash.

| Service | How | Notes |
|---|---|---|
| **Strava** | Public API: OAuth 2 via `ASWebAuthenticationSession`, `POST /api/v3/uploads` with the FIT file, poll the upload status | Needs a Strava API application (free, self-service). A new app is limited to its owner's account until Strava reviews it, which is fine here. Tokens in the keychain (synchronizable). |
| **Garmin Connect** | Garmin Connect Developer Program (Activity/Training API) | **Access requires Garmin's approval** and is aimed at businesses. Apply early; until approved, use "Share FIT file" and import it on connect.garmin.com. Approval would also allow pushing *workouts* to Garmin devices. |
| **TrainingPeaks** | **Bridge through Garmin Connect** (decided 2026-12-15): turn on TrainingPeaks' Garmin Connect AutoSync once; every ride that reaches Garmin Connect lands in TrainingPeaks | No TrainingPeaks API needed. Until the Garmin API is approved: import the FIT on connect.garmin.com (one manual step covers both). Fallback: drag the FIT onto the TrainingPeaks calendar. |

Unofficial or scraped login flows are out: they break and put the accounts at risk.

---

## Phase 4 — CloudKit sync

- **CKSyncEngine** on the **private database**, one
  custom zone. CKSyncEngine handles scheduling, push notifications, batching
  and account changes. The current GRDB/SQLite storage is kept; we map rows ↔
  records, with no move to Core Data or SwiftData.
- Record types:
  - `Workout`: GUID (record name), name, description, MRC text, favorite,
    deleted flag, modified date.
  - `Ride`: summary fields + **samples as a compressed CKAsset** (keeps
    records under the 1 MB limit). Sync only after the ride ends; in-progress
    savepoints stay local.
  - `Settings`: FTP, preferences.
  - User-created snippets (bundled defaults stay local).
- Conflicts: workouts are last-writer-wins by modification date. Completed
  rides never change except for AI summary and notes.
- Each table stores CloudKit system fields, so change tags round-trip.
- Entitlements: iCloud (CloudKit) container `iCloud.com.phred.coachsays`,
  push notifications, and background modes (remote notifications on iOS/iPadOS).
  Deploy the schema to production before any TestFlight build.
- TrainerRoad sync keeps working on the Mac until the cutoff. The
  `TrainerRoadSync` module is then deleted.

---

## Phase 5 — AI features (Anthropic API, Claude Haiku 5.5)

**Status (2026-12-29):** key in Settings ▸ Coach AI and 5.1 built ("Coach
says …" sheet, `CoachAI` module). Differences from the plan below: the
schema is `{ name, description, blocks: [ { repeat, steps: [ { name,
durationSeconds, powerPercentStart, powerPercentEnd, cue } ] } ] }` (repeats
keep replies short); it opens as a preview in a sheet (Mac and iPad/iPhone)
and is saved only on Add Workout; the button shows without a key and the
sheet says where to add one. Each workout also gets a "Coach says" line
(`WorkoutPrompt.describe`, editable). After a ride, a summary card image
(prompt, description, stats, trace) can be saved or shared, e.g. to Strava.
5.2 and 5.3 are not built.

### Key & client

- Settings ▸ *Anthropic API key*: pasted by the user and stored in the
  **Keychain** as a **synchronizable** item, so iCloud Keychain carries it to
  the iPad and iPhone (enter once). Removing it on one device removes it everywhere. Never stored in the DB, never in CloudKit records, never logged.
  "Test key" calls `GET /v1/models` (free).
- No official Swift SDK exists, so a small `URLSession` client calls
  `POST https://api.anthropic.com/v1/messages` with headers `x-api-key`,
  `anthropic-version: 2026-10-21`, `content-type: application/json`.
- Model id in one constant: `claude-haiku-5-5`. `output_config.effort: "low"`
  (these are simple tasks). Non-streaming, `max_tokens` ≈ 4–8k.
- **Structured outputs** (`output_config.format` with `type: "json_schema"`,
  `additionalProperties: false`) so responses decode straight into Swift
  `Codable` types. Check `stop_reason` before decoding: `refusal` and
  `max_tokens` become user-facing errors (Haiku has no server-side fallback).
- Errors: 401 → "invalid key"; 429/529 → retry with backoff honoring
  `retry-after`; offline → clear message. AI features are hidden when no key is set.
- Cost: Haiku 5.5 is $0.10 / $0.50 per million input/output tokens. Each call
  here is a fraction of a cent.
- Privacy: data goes to Anthropic only when the user presses an AI button;
  say so in Settings.

### 5.1 Create a workout from text (Mac editor)

Schema returned: `{ name, description, segments: [ { name, kind: steady|ramp,
durationSeconds, powerPctStart, powerPctEnd, cues: [ { offsetSeconds, text } ] } ] }`.
The system prompt carries power-zone definitions (matching
`WorkoutStore.powerZoneName`) and conventions: recoveries between repeats if
unspecified, a cooldown if unspecified, % of FTP only. The app **validates**
the result (durations > 0, 0–300% FTP, total ≤ 6 h), converts it to
`WorkoutDetails`, and opens it **in the editor as an unsaved draft** for
review. It never saves silently. Golden-prompt tests use recorded JSON
fixtures, with no network in unit tests.

### 5.2 Motivational cues

Input: the workout's intervals (times, % FTP, names). Output:
`[ { atSeconds, text } ]`, ≤ ~60 characters each, a set number per hard
interval, in a tone the user picks (encouraging / drill sergeant / funny).
Inserted as ordinary interval cues, so they're editable in the editor, saved
in the MRC, exported as `.zwo` text events, synced, and shown during rides
offline. Generated **ahead of the ride**, never live (no network dependence
mid-workout). Available in the Mac editor and the iPad/iPhone pre-ride sheet.

### 5.3 Ride summary

Send a compact digest, not raw samples: per-interval target vs actual
average power, HR avg/max, cadence, compliance %, NP/IF/TSS, HR drift, pauses
and dropouts, and optionally the last few rides of the same workout. The
response is a short narrative plus highlights. Stored on the ride and synced.

---

## Phase 6 — Polish & follow-ups

- Apple Health workout write on iPhone/iPad (optional).
- Garmin Connect API upload, once (if) approved (TrainingPeaks then follows automatically).
- Delete `TrainerRoadSync` after the cutoff; drop `memberID` scoping in favor
  of a single local library.
- Revisit the savepoint interval once rides are stable.

---

## Suggested order & milestones

| # | Milestone | Done when |
|---|---|---|
| 0 | Cleanup + signing + theme | Repo reorganized, V7 migration (GUIDs, snippet fix), tests green, team signing, yellow/black theme and new icon |
| 1 | Shared package + multiplatform target | App builds and launches on iPad and iPhone; Mac unchanged; both open `.mrc`/`.zwo` files |
| 2 | TrainerKit | Devices screen shows live KICKR Bike (DIRCON and Bluetooth) + TICKR metrics on Mac, iPad and iPhone; ERG target changes the bike's resistance; Headwind feasibility known |
| 3 | Ride engine | Full workout ridden on the KICKR in ERG on all three platforms; 30 s savepoints; crash-recovery tested; ride history; FIT export; Strava upload |
| 4 | CloudKit | Workout edited on the Mac appears on the iPad and iPhone; a ride on either appears on the Mac |
| 5 | AI | Text → workout draft; motivational cues; ride summary |
| 6 | Polish | Health, Garmin API upload (if approved), TR removal |

Phases 2 and 3 can start against `SimulatedTrainer` on the Mac while Phase 1
finishes.

---

## Decisions (answered 2026-12-15)

1. Signing: a **paid Apple Developer Program** team is available.
2. Platforms: **Mac, iPad and iPhone** (editor Mac-only).
3. Anthropic API key: **synced via iCloud Keychain**.
4. Ride destinations: **Strava, Garmin Connect, TrainingPeaks** (TrainingPeaks via Garmin Connect AutoSync), each optional.
   FIT is the export format.
5. Legacy reverse-engineering material: **delete** (git history keeps it).
6. Minimum OS: **current release minus one**, so macOS 26 / iOS 26 / iPadOS 26.
7. KICKR Bike DIRCON: **Wi-Fi, same network** as the other devices.
8. Icon: **black on yellow**.
9. FTP: **typed in**, **95% of best 20-min power**, or **ramp test result**.
10. Free ride and simulation modes: **yes**.
11. Units: **imperial by default**, metric in Settings.
12. iPhone: **rides on its own** (full controller, not a second screen).
13. Name: **Coach Says** (see below).

## Name: Coach Says

The app is a coach that prescribes a workout ("4x4 @ 120% FTP"), makes it
easy to create, and lets you ride it. **No frills.** The name says that: you
ask, the coach says, you ride. A quick App Store / web search on 2026-12-15
found no app with that name. Rejected: *Jaune* (the theme, not the purpose),
*Ride Coach* (too close to "BRACED Ride: Cycling Coach" and CoachMyRide),
*Bare Coach* (sounds like "The Barre Coach"), *Coach's Orders* (kept as a
cue-tone name instead). The "coach" space is crowded (IntervalCoach,
CoachCat, Spoked, LeCoach, NoCoach, BeCoach). This is not a trademark
search; do one before any public release.

- Display name **Coach Says**; bundle ID `com.phred.coachsays`; CloudKit
  container `iCloud.com.phred.coachsays` (permanent once created).
- Rename happens in Phase 0 with signing: product name, bundle ID, keychain
  service, Application Support folder (one-time move of the existing DB), and
  the Xcode project/target names (`WorkoutCreator` → `CoachSays`). The
  workout editor keeps the name "Workout Editor" inside the app.
- "No frills" as a design rule: one screen to prescribe, one to ride, one to
  review. Features that don't serve those three stay out or behind Settings.

## Remaining open items

- Apply for Garmin Connect Developer Program API
  access (only you can do this; approval takes weeks and isn't guaranteed).
- Create a Strava API application (self-service) before Phase 3's upload step.
