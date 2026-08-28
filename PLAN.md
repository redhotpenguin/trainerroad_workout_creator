# PLAN.md — Build WorkoutCreator (Native macOS / Apple Silicon)

## Context

Re-implementing WorkoutCreator.app as a native Swift/SwiftUI macOS app. Research is complete — see `ARCHITECTURE.md`, `SCHEMA.md`, `MRC_FORMAT.md`, and `API.md` for all findings from the original AIR app.

**Target:** macOS 14+ (Sonoma), Apple Silicon native (arm64), SwiftUI + Swift Charts + GRDB.swift

---

## File Layout

```
workout_creator/
├── PLAN.md                         ← this file
├── RESEARCH.md                     ← reverse-engineering notes
├── ARCHITECTURE.md                 ← AS3 → Swift type map, formulas
├── SCHEMA.md                       ← SQLite schema reference
├── MRC_FORMAT.md                   ← .mrc file format reference
├── API.md                          ← TrainerRoad REST API reference
├── sql/                            ← original SQL templates (reference)
├── workouts/                       ← original .mrc snippets (will be bundled)
├── ffdec_export/                   ← decompiled AS3 source (reference)
│
└── WorkoutCreator/                 ← Xcode project root
    ├── WorkoutCreator.xcodeproj/
    ├── WorkoutCreatorTests/        ← unit tests
    │   └── WorkoutCreatorTests.swift
    └── WorkoutCreator/             ← app source
        ├── WorkoutCreatorApp.swift     # @main, scene setup
        ├── ContentView.swift           # root NavigationSplitView
        │
        ├── Models/                     # pure value types, no I/O
        │   ├── WorkoutFile.swift       # central model, maps to tblworkoutfile
        │   ├── WorkoutDetails.swift    # transient parsed course + intervals
        │   ├── WorkoutPoint.swift      # one point: (minutes: Double, ftpPercent: Double)
        │   ├── WorkoutInterval.swift   # named segment: (start, end seconds, name)
        │   ├── CuePoint.swift          # timed text overlay: (start, duration, text)
        │   └── Member.swift            # user profile from TrainerRoad API
        │
        ├── Database/                   # GRDB persistence
        │   ├── AppDatabase.swift       # DatabaseQueue init + all migrations
        │   ├── WorkoutRepository.swift # CRUD for workouts + snippets
        │   └── Migrations/            # one file per migration version
        │       ├── V1_InitialSchema.swift
        │       ├── V2_AddVideoFields.swift
        │       ├── V3_AddSnippetGUID.swift
        │       └── V4_AddIntervalRestThreshold.swift
        │
        ├── Services/                   # business logic, no SwiftUI imports
        │   ├── MRCParser.swift         # .mrc text → WorkoutDetails
        │   ├── MRCWriter.swift         # WorkoutDetails → .mrc text
        │   ├── PowerMetrics.swift      # NP, IF, TSS — pure functions, testable
        │   ├── TrainerRoadClient.swift # URLSession REST client (5 endpoints)
        │   └── WorkoutSyncService.swift # full sync flow: getids → batch download → PUT dirty
        │
        ├── Auth/
        │   ├── AuthStore.swift         # @Observable: currentMember, login/logout
        │   └── KeychainHelper.swift    # store/retrieve username+password
        │
        ├── Stores/
        │   ├── WorkoutStore.swift      # @Observable: workoutList, currentWorkout, snippetList
        │   └── SyncState.swift         # @Observable: sync progress, last sync time
        │
        ├── Views/
        │   ├── Auth/
        │   │   └── LoginView.swift
        │   │
        │   ├── WorkoutList/
        │   │   ├── WorkoutListView.swift    # sidebar: list + search + favorites toggle
        │   │   └── WorkoutRow.swift         # cell: name, duration, TSS badge
        │   │
        │   ├── Editor/
        │   │   ├── WorkoutEditorView.swift  # detail pane: chart + metadata + intervals
        │   │   ├── WorkoutChartView.swift   # Swift Charts power curve, drag to edit
        │   │   ├── IntervalEditorView.swift # add/remove/rename interval segments
        │   │   └── CueEditorView.swift      # timed text cue list editor
        │   │
        │   ├── Snippets/
        │   │   └── SnippetPaletteView.swift # draggable snippet tiles
        │   │
        │   └── Shared/
        │       ├── WorkoutStatsBadge.swift  # TSS / IF / duration pill
        │       └── PowerZoneLegend.swift    # color key for zone bands on chart
        │
        └── Resources/
            ├── Assets.xcassets/
            └── DefaultSnippets/        # bundled .mrc files (copied from workouts/)
                ├── 1-minute-interval.mrc
                ├── 5-minute-interval.mrc
                ├── 10-minute-interval.mrc
                ├── 20-minute-interval.mrc
                ├── over-unders.mrc
                ├── stepped-warm-up.mrc
                └── sweet-spot-warm-up.mrc
```

---

## Tech Stack

| Concern | Choice | Reason |
|---------|--------|--------|
| Language | Swift 5.10 | Native, @Observable available |
| UI | SwiftUI + NavigationSplitView | macOS 14 native |
| Charts | Swift Charts | Built-in, no dependency |
| Database | [GRDB.swift](https://github.com/groue/GRDB.swift) via SPM | Type-safe SQLite, easy migrations |
| Keychain | `Security` framework (built-in) | No extra dependency needed |
| Networking | `URLSession` async/await | 5 endpoints, no library needed |
| Min OS | macOS 14.0 (Sonoma) | Required for @Observable |
| Architecture | @Observable stores + services | Replaces RobotLegs MVCS from original |

---

## Build Phases

### Phase 1 — Xcode Project + Dependencies

1. Create new Xcode project: **macOS → App**, SwiftUI, bundle ID `com.phred.WorkoutCreator`
2. Minimum deployment target: **macOS 14.0**
3. Add GRDB.swift via Swift Package Manager: `https://github.com/groue/GRDB.swift`
4. Create the full directory structure above (empty files)
5. Add `DefaultSnippets/` folder to the app target, copy the 7 `.mrc` files from `../workouts/snippets/`

**Verification:** app builds and launches to a blank window.

---

### Phase 2 — Data Layer

**Models** (`Models/`)

`WorkoutFile` maps directly to `tblworkoutfile` (see `SCHEMA.md`). Key fields:

```swift
struct WorkoutFile: Identifiable, Codable, FetchableRecord, MutablePersistableRecord {
    var id: Int?                    // WorkoutFileID; -1 = snippet
    var name: String
    var fileContents: String?       // raw .mrc text
    var duration: Double            // seconds
    var tss: Double
    var intensityFactor: Double     // 0.0–1.0 (stored as fraction, not %)
    var ftpMultiplier: Double
    var ftpLowThreshold: Double
    var ftpHighThreshold: Double
    var isActive: Bool
    var isFavorite: Bool
    var isDirty: Bool               // needs sync to server
    var sortOrder: Int
    var memberID: Int
    var snippetGUID: String?        // non-nil = snippet
    var intervalRestThreshold: Int  // % FTP below which a gap is "rest"
    // ... full list in SCHEMA.md
}
```

`WorkoutDetails` is transient (not persisted directly — derived from `fileContents`):
```swift
struct WorkoutDetails {
    var workoutPoints: [WorkoutPoint]   // parsed power curve
    var intervals: [WorkoutInterval]    // named segments
    var cuePoints: [CuePoint]           // text overlays
}
```

**Database** (`Database/`)

`AppDatabase.swift` opens `~/Library/Application Support/WorkoutCreator/workouts.sqlite` and runs all migrations via `DatabaseMigrator`. Migrations replicate the v0–v5 path from `SCHEMA.md` — initial schema first, then one migration per version. The app ships with schema version 5 (all columns present).

`WorkoutRepository.swift` — typed GRDB queries matching the original SQL files:
- `fetchAll()` → `WHERE isactive = 1 AND memberID = 1 AND id != -1 ORDER BY isFavorite DESC, id DESC`
- `fetchSnippets()` → `WHERE memberID = :memberID AND id = -1 ORDER BY sortOrder`
- `fetchByID(_ id: Int)` → `WHERE isactive = 1 AND id = :id`
- `save(_ workout: inout WorkoutFile)` → insert or update
- `softDelete(_ id: Int)` → set `isActive = false`

**Verification:** write a unit test that inserts a `WorkoutFile`, fetches it back, and verifies round-trip fidelity.

---

### Phase 3 — MRC Parser, Writer, Power Metrics

**`MRCParser.swift`** — converts `.mrc` text to `WorkoutDetails` (see `MRC_FORMAT.md`):

1. Split on `\r\n` or `\n`, remove blank lines
2. Find section boundaries by tag search (`[COURSE HEADER]`, `[COURSE DATA]`, etc.)
3. Parse header key=value pairs; extract name/IF/TSS from DESCRIPTION field
4. Parse COURSE DATA: each line is `minutes\tftpPercent` → `WorkoutPoint`
5. Parse INTERVAL DATA: each line is `startSec\tendSec\tname` → `WorkoutInterval`
6. Parse COURSE TEXT: each line is `startSec\tdurationSec\ttext` → `CuePoint`

**`MRCWriter.swift`** — inverse: `WorkoutFile + WorkoutDetails` → `.mrc` text. Must produce output that round-trips through `MRCParser` without data loss.

**`PowerMetrics.swift`** — pure functions, all testable against known values:

```swift
// Expand piecewise-linear WorkoutPoints to 1-second resolution
func expandToSeconds(_ points: [WorkoutPoint]) -> [Double]  // returns [ftpPercent] per second

// 30-second rolling average (window = 30 samples at 1 Hz)
func rollingAverage(_ seconds: [Double], window: Int = 30) -> [Double]

// Normalized Power: 4th-root of mean of 4th powers of rolling avg
func normalizedPower(_ rolling: [Double]) -> Double

// IF = NP / 100 (power is in %FTP, FTP = 100)
func intensityFactor(_ np: Double) -> Double

// TSS = 100 * IF² * durationHours
func tss(if intensityFactor: Double, durationSeconds: Int) -> Double
```

**Verification:** parse each of the 7 bundled `.mrc` snippets; assert that computed TSS matches the value embedded in the DESCRIPTION field (e.g. Over Unders → 23 TSS, ±0.5).

---

### Phase 4 — Auth + API Client

**`KeychainHelper.swift`** — thin wrapper around `Security.SecItem*` to store and retrieve `username:password` for service `com.phred.WorkoutCreator`.

**`AuthStore.swift`** — `@Observable` class:
- `currentMember: Member?`
- `login(username:password:) async throws`
- `logout()`
- On init: attempt to load saved credentials from Keychain and authenticate silently.

**`TrainerRoadClient.swift`** — `actor` with a single `URLSession`:

```swift
actor TrainerRoadClient {
    // POST /api/members            → Member
    func authenticate(username: String, password: String) async throws -> Member

    // GET /api/workoutfiles/getids  → [(id: Int, updated: Date)]
    func fetchWorkoutIDs() async throws -> [WorkoutIDRecord]

    // GET /api/workoutfiles/getbatch?workoutIds=... (25 at a time)
    func fetchWorkouts(ids: [Int]) async throws -> [WorkoutFile]

    // PUT /api/workoutfiles         → PublishResult (gzipped JSON body)
    func publishWorkout(_ workout: WorkoutFile) async throws -> PublishResult

    // DELETE /api/workoutfiles
    func deleteWorkout(id: Int) async throws
}
```

Auth header: `Basic base64(username:password)` on every request.

**`WorkoutSyncService.swift`** — orchestrates the full sync (see `API.md` sync flow section):
1. `fetchWorkoutIDs()` → compare server `updated` vs local `lastUpdateTicks`
2. Batch-download IDs that are newer or missing (25 at a time)
3. Save/update local records via `WorkoutRepository`
4. PUT any records where `isDirty == true`
5. Soft-delete local records not present in server ID list

**Verification:** with valid TrainerRoad credentials, `fetchWorkoutIDs()` returns > 0 results and `fetchWorkouts(ids:)` returns matching `WorkoutFile` objects with populated `fileContents`.

---

### Phase 5 — SwiftUI Views

**`ContentView.swift`** — root:
```swift
NavigationSplitView {
    WorkoutListView()       // sidebar
} detail: {
    WorkoutEditorView()     // detail
}
```
Show `LoginView` as a sheet when `authStore.currentMember == nil`.

**`WorkoutListView.swift`** — sidebar:
- `List` of `WorkoutFile` from `WorkoutStore.workoutList`
- Search bar filtering by name
- Favorites toggle (shows only `isFavorite == true`)
- "New Workout" toolbar button
- Sync status indicator (spinner + last sync time)
- Snippet palette toggle button

**`WorkoutRow.swift`** — cell showing name, duration (formatted as h:mm), and a `WorkoutStatsBadge` with TSS.

**`WorkoutEditorView.swift`** — detail pane with three sections:
1. Metadata (name, description, goals text fields)
2. `WorkoutChartView` (primary editing surface)
3. `IntervalEditorView` (interval segment list)
4. `CueEditorView` (text overlays, shown when `hasText == true`)

**`WorkoutChartView.swift`** — Swift Charts:
- `AreaMark` for power zone bands (color-coded by zone)
- `LineMark` + `AreaMark` for the power curve itself
- Drag gesture to move control points (edit the `WorkoutPoint` array)
- Tap to add a new point; right-click to delete
- X axis: time in minutes; Y axis: % FTP (0–150)
- Recomputes TSS/IF live as points change via `PowerMetrics`

**`SnippetPaletteView.swift`** — horizontal scroll of snippet tiles; drag a tile onto the chart timeline to append or insert it. Each tile shows the snippet's name and a mini power curve preview.

**`LoginView.swift`** — username/password form + login button; on success dismisses itself and triggers a sync.

**Verification:** launch the app, log in, see workout list populate, open a workout, see the power curve render correctly. Edit a point, verify TSS updates live.

---

### Phase 6 — Polish + Export

- **File export:** `File → Export as .mrc…` menu item using `NSSavePanel` + `MRCWriter`
- **Import from old app:** offer to import from the AIR app's SQLite at `~/Library/Application Support/com.trainerroad.tools.WorkoutCreator/Local Store/` if it exists
- **New workout from scratch:** "New Workout" creates a `WorkoutFile` with a blank `WorkoutDetails` (single flat interval at 50% FTP for 60 minutes)
- **Drag-and-drop snippet insertion:** drop a snippet tile onto the chart; its `WorkoutPoint` array is appended to the current workout's course data
- **App icon:** use the original `Icon.icns` from the AIR bundle as a starting point

---

## Key Reference Files

| File | Use during build |
|------|-----------------|
| `SCHEMA.md` | Column names, types, migration order |
| `MRC_FORMAT.md` | Parser grammar, edge cases |
| `API.md` | Endpoint URLs, request/response shapes, sync flow |
| `ARCHITECTURE.md` | NP/IF/TSS formulas, AS3→Swift type map |
| `ffdec_export/scripts/com/trainerroad/services/helpers/ERGHelper.as` | MRC parser reference implementation |
| `ffdec_export/scripts/com/trainerroad/services/helpers/TssIfHelper.as` | NP/IF/TSS reference implementation |
| `ffdec_export/scripts/com/trainerroad/services/base/ServiceBase.as` | API client reference |
| `workouts/snippets/*.mrc` | Test inputs for MRCParser |

---

## Verification Checklist (end-to-end)

- [ ] App builds for arm64 with no warnings
- [ ] `MRCParser` round-trips all 7 bundled snippets without data loss
- [ ] `PowerMetrics.tss()` matches embedded TSS in each snippet DESCRIPTION (±0.5)
- [ ] GRDB migrations apply cleanly on a fresh database
- [ ] Login with real TrainerRoad credentials succeeds
- [ ] Workout list populates from server after login
- [ ] Opening a workout renders its power curve correctly in `WorkoutChartView`
- [ ] Editing the chart recomputes TSS/IF live
- [ ] Saving a workout sets `isDirty = true` locally; sync pushes it to the server
- [ ] Dragging a snippet tile appends it to the workout correctly
- [ ] Export `.mrc` produces a file readable by the original WorkoutCreator.app
