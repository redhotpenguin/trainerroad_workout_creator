# CLAUDE.md — Coach Says

Swift/SwiftUI cycling app ("Coach Says"): create workouts, and (planned) ride
them on a smart trainer on Mac, iPad and iPhone. Started as a re-implementation
of TrainerRoad's AIR "WorkoutCreator"; TrainerRoad sync is now optional. The
Xcode project lives in `CoachSays/`; `TrainerSim/` and `trainer_sim/` are
separate and left alone.

## Where to look first

Docs are in `docs/`:

- `docs/EXECUTE_WORKOUT_PLAN.md` — the roadmap (phases, decisions).
- `docs/ARCHITECTURE.md` — layer map, identity rules, metric formulas.
- `docs/SCHEMA.md` — SQLite schema (legacy table definitions).
- `docs/MRC_FORMAT.md` — the MRC workout text format.
- `docs/API.md` — TrainerRoad API endpoints and JSON shapes.

## Architecture (quick map)

`Views/` → **`WorkoutStore`** → **`WorkoutRepository`** → **`WorkoutFile`** model.

One multiplatform app target (macOS 26, iOS/iPadOS 26). Non-UI code lives in
the local package `CoachSays/Packages/WorkoutKit`:

- **`WorkoutCore`** (no deps): models, `MRCParser`/`MRCWriter`, `ZWOImporter`,
  `PowerMetrics`, `PowerZones`, `WorkoutExporter`, `WorkoutTimeline` (target at
  time t, cues), `RideMetrics` (W′ balance, NP, kJ), `RepTracker`, `FadeDetector`,
  `DFAAlpha1` (+ `Alpha1ZoneTracker`: easy / AeT–AnT / AnT+), `WPrimeZones` (fresh / digging /
  limit, matches, time to empty/recover), `RideHighlights` (summary-card extras), `FanAuto` (fan speed from power/heart rate), `ChartLabels`,
  `Ride`/`RideSample`/`RideSummary`, `WorkoutPrompt` (a workout as a
  "Coach says …" sentence, read from its power curve).
- **`Persistence`** (GRDB): `AppDatabase`, migrations, `WorkoutRepository`, `RideRepository`,
  `SnippetSeeder`, `WorkoutFile+Database`. `LegacyImporter` is Mac-only.
- **`TrainerRoadSync`** (Mac only): client, sync service, keychain.
- **`CoachAI`**: `AnthropicClient` (URLSession; no Swift SDK) and
  `WorkoutBuilder` ("Coach says …" → `WorkoutDraft` via structured outputs,
  model `claude-haiku-5-5`), `RideSummaryWriter` (the ride card's "AI summary",
  plain text). Tests use a fake transport, never the network.
- **`TrainerKit`**: GATT parsers (FTMS, Cycling Power, Heart Rate), FTMS
  commands, Headwind fan commands, DIRCON framing + `DirconClient`/`DirconBrowser` (Network.framework),
  `BluetoothCentral` (CoreBluetooth), `TrainerDecoder`.

App folders under `CoachSays/CoachSays/`: `Mac/` (editor, list, TR auth,
commands; every file wrapped in `#if os(macOS)`), `iOS/` (`TouchRootView`
tabs, `LibraryView`), `Ride/` (`RideSession`, `RideView`; shared by all
platforms), `Devices/` (`DeviceManager`: discovery, remembered devices,
latest readings; `DevicesView`), `Views/Shared/`, `Stores/`, `Settings/`.
Devices: Mac Window ▸ Devices (⌥⌘D); iPad/iPhone Settings ▸ Devices.

- **`CoachSaysApp`** creates `AppDatabase.onDisk()` and injects one
  `WorkoutRepository` into `WorkoutStore`, `AuthStore` and `WorkoutSyncService`.
  There is no database singleton; tests use `AppDatabase.inMemory()`.
- **`WorkoutStore`** (`CoachSays/CoachSays/Stores/WorkoutStore.swift`):
  `@Observable`, injected via `@Environment(WorkoutStore.self)`. Mediator
  between UI and data. Errors go to `lastError` (shown as an alert).
- **`WorkoutRepository`** — GRDB queries. `save(_:)` is an upsert and keeps an
  existing `workoutGUID` when the incoming record has none.
- **Migrations**: `AppDatabase.migrator` lists them; latest is
  `V11_RideAISummary` (`ride.aiSummary`); V10 added CloudKit system fields, `syncOutbox`, `syncState`.
- **Rides**: `RideStore` (`Stores/`) lists saved rides and makes a
  `RideRecorder` per ride; the recorder saves every 30 s of riding, on pause
  and at the end (`RideRepository.savepoint`, one transaction). Rides under
  60 s are discarded; a ride the app didn't finish stays `inProgress`.
  Screens: `Rides/RidesView` (Mac Window ▸ Rides ⌥⌘R; iPad/iPhone Rides tab).
  A ride of 60 s or more ends on `RideSummaryView`: `RideSummaryCard`
  rendered to a 1080×1350 PNG (iPad/iPhone: Save to Photos, Save to Files…;
  Mac: Save Image…; Share everywhere); also Rides ▸ Share Summary.
  With an Anthropic key, `RideSummaryView` asks `RideStore.aiSummary` once
  (Claude writes it, it's saved on the ride and synced); no key ⇒ no AI summary.
- **Coach says**: `WorkoutFile.coachPrompt` (text after "Coach says"; nil or
  "" ⇒ `WorkoutPrompt.describe`; local only, cleared in the TrainerRoad
  payload, kept by `save` when a synced copy has none). `CoachSaysSheet`
  (Mac list ✨, iPad/iPhone Library ✨) builds a workout with Claude;
  `CoachAIStore` keeps the Anthropic key in the Keychain (synchronizable),
  Settings ▸ Coach AI.
- **iCloud sync** (`CloudSync` target, `CKSyncEngine`, container
  `iCloud.com.phred.coachsays`, private zone "CoachSays"): workouts (record
  name = `workoutGUID`), finished rides (samples as a zlib asset) and settings.
  Repositories queue changes in `syncOutbox` (snippets never sync);
  `SyncRepository` applies incoming records, last writer wins by
  `CKModifiedAt`. App side: `Stores/CloudSyncController` (+ `SettingsSync`),
  Settings ▸ iCloud ▸ Sync Now. Stock "Easy 30/45/60" rides (fixed GUIDs,
  `StockWorkouts`) are added once per device.
- **Settings**: `AppSettings` (FTP `userFTP`, units `unitSystem`, W′
  `wPrimeJoules`, threshold heart rate `thresholdHeartRate` (0 ⇒ no HR zones),
  fan `fan*` keys → `AppSettings.fan`) plus ride toggles
  `rideAutoPause`, `rideEncouragement`, `rideZone2Guard`, `rideErg`,
  `rideFanFollows`, in UserDefaults.
- **Ride** (`RideSession`): reads sensors every second (simulated trainer
  when none is live); the workout clock runs only while riding. With ERG on
  it sends the target 2 s ahead; pausing or ending releases the trainer to a
  flat road (a KICKR ignores FTMS Reset). On the Mac the ride has its own
  `Window` ("ride", `RideLauncher`).
  iPhone runs landscape only: `RideView` switches to a side-by-side layout
  (tiles left, chart right) under 500 pt tall, and a two-column one under
  600 pt wide (`rideCompact` environment value for smaller pieces).
  Auto-pause below 20 rpm. Banner priority: workout cue, then rep/recovery
  note, then fade encouragement.

## Conventions / gotchas

- Workout structure (intervals, cues) is **not** columns — it lives in the
  `fileContents` MRC text blob, parsed by `MRCParser`, written by `MRCWriter`.
- `id == nil` ⇒ insert. **Snippets have negative ids** (-1, -2, …;
  `isSnippet`), workouts have ids ≥ 0. Workout queries filter
  `WorkoutFileID >= 0`. `SnippetSeeder` adds missing bundled snippets by name.
- `workoutGUID` (`WorkoutFileGUID`) is the permanent identity; never sent to
  TrainerRoad (cleared in the publish payload).
- `isDirty` + `lastUpdateTicks` drive TrainerRoad sync.
- Cloning: copy the row, reset `id`, `snippetGUID`, `workoutGUID`, set
  `isDirty`, fresh dates. See `WorkoutStore.duplicate(_:)`.
- Theme: yellow/black. Use `Color.accentColor` / `Color.brandYellow`
  (`Views/Shared/Brand.swift`); don't put yellow text on light backgrounds.
  Zone colors are data colors; red only for errors/destructive actions.

## Build / test

- Project is generated by XcodeGen from `CoachSays/project.yml`; sources are
  synced folders, so new files need no project edit. Run `xcodegen` in
  `CoachSays/` only after changing `project.yml`.
- Build: `xcodebuild -project CoachSays/CoachSays.xcodeproj -scheme CoachSays build`
- Test: same with `test` (the scheme runs the package's `WorkoutCoreTests`, `CoachAITests` and
  `PersistenceTests`), or faster: `swift test` in `CoachSays/Packages/WorkoutKit`.
  Tests live in `Packages/WorkoutKit/Tests/`, one file per area; each target
  has a `TestSupport.swift`. There is no app-level test target.
- iOS simulator: `-destination 'platform=iOS Simulator,id=<udid>'`. Debug
  launch arguments: `-selectFirstWorkout YES` opens the first workout,
  `-rideDemoAt <seconds>` opens the ride screen that far in (paused),
  `-rideDemoRiding YES` keeps it running, `-rideDemoSave YES` saves it as a
  ride instead (demos don't save otherwise), `-rideDemoSummary YES` ends it
  on the summary screen, `-rideDemoDetail wPrime|heartRate` opens that detail sheet,
  `-selectWorkoutNamed <name>` picks a workout by name, `-simulateBeats YES` sends simulated RR intervals,
  `-thresholdHeartRate 165` sets it, `-demoCoachNote "<text>"` shows a sample AI summary, `-showRides YES` opens the Rides
  tab (launch it separately: the demo runs from the Library tab). Mac: run the built binary with
  `NSUnbufferedIO=YES … -devicesAutoPick YES` to pick the first trainer and
  heart-rate sensor and print readings each second (no window needed).
- Ride readings come from `DeviceManager` when a trainer is live, else the
  simulator (`RideSession.isSimulated`). Info.plist arrays (Bonjour) are in
  `Config/Info.plist`, merged with the generated plist.
- Signing: automatic, team set in `project.yml`.

> Decision history and roadmap state live in cross-session auto-memory and in
> `docs/EXECUTE_WORKOUT_PLAN.md`. Keep this file to stable, code-derived facts.
