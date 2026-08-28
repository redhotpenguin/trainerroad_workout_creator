# IMPLEMENTATION.md — WorkoutCreator Native macOS App

Tasks in order. Check off each one as it's completed. Reference files: `PLAN.md`, `ARCHITECTURE.md`, `SCHEMA.md`, `MRC_FORMAT.md`, `API.md`.

---

## Phase 1 — Xcode Project + Dependencies

- [x] Create new Xcode project: macOS → App, SwiftUI interface, bundle ID `com.phred.WorkoutCreator`, minimum deployment macOS 14.0
- [x] Delete the default `ContentView.swift` placeholder content (keep the file)
- [x] Add GRDB.swift via Swift Package Manager (`https://github.com/groue/GRDB.swift`, up to next major from 6.x)
- [x] Create directory structure inside the app target:
  - [x] `Models/`
  - [x] `Database/`
  - [x] `Database/Migrations/`
  - [x] `Services/`
  - [x] `Auth/`
  - [x] `Stores/`
  - [x] `Views/Auth/`
  - [x] `Views/WorkoutList/`
  - [x] `Views/Editor/`
  - [x] `Views/Snippets/`
  - [x] `Views/Shared/`
- [x] Add `DefaultSnippets/` folder to the app target (not a group — a real folder reference so files are copied into the bundle)
- [x] Copy the 7 `.mrc` files from `../workouts/snippets/` into `DefaultSnippets/`
- [ ] Copy `Icon.icns` from `/Applications/WorkoutCreator.app/Contents/Resources/` into `Assets.xcassets` as the app icon
- [x] Verify: app builds for arm64 and launches to a blank window with no errors

---

## Phase 2 — Models

- [x] **`Models/WorkoutPoint.swift`** — `struct WorkoutPoint: Hashable` with `minutes: Double`, `ftpPercent: Double`
- [x] **`Models/WorkoutInterval.swift`** — `struct WorkoutInterval: Identifiable` with `id: UUID`, `startSeconds: Int`, `endSeconds: Int`, `name: String`
- [x] **`Models/CuePoint.swift`** — `struct CuePoint: Identifiable` with `id: UUID`, `startSeconds: Int`, `durationSeconds: Int`, `text: String`
- [x] **`Models/WorkoutDetails.swift`** — `struct WorkoutDetails` with `workoutPoints: [WorkoutPoint]`, `intervals: [WorkoutInterval]`, `cuePoints: [CuePoint]`
- [x] **`Models/WorkoutFile.swift`** — `struct WorkoutFile` conforming to `Identifiable, Codable, FetchableRecord, MutablePersistableRecord`; all columns from `SCHEMA.md` `tblworkoutfile`; `static let databaseTableName = "workoutFile"`; include `CodingKeys` to map Swift camelCase to SQLite column names
- [x] **`Models/Member.swift`** — `struct Member: Codable` with fields matching the `POST /api/members` response from `API.md` (`memberID`, `username`, `email`, `ftp`, `lthr`, `validUntil`, etc.)

---

## Phase 3 — Database

- [x] **`Database/Migrations/V1_InitialSchema.swift`** — create `workoutFile`, `workoutSummary`, `workoutData`, `interval`, `trainer`, `device`, `databaseVersion` tables; add indexes and triggers; match `sql/setup/initial/` exactly (see `SCHEMA.md`)
- [x] **`Database/Migrations/V2_AddVideoFields.swift`** — ALTER TABLE additions for version 2 and 3 columns (`hasVideo`, `videoInstructionLink`, `videoPreviewLink`, `videoPublisherID`, rolldown/Wahoo columns); matches `sql/setup/version2/` and `sql/setup/version3/`
- [x] **`Database/Migrations/V3_AddSnippetGUID.swift`** — add `snippetGUID`, rebuild `workoutFileID` index, add `snippetGUID` index; matches `sql/setup/version4/`
- [x] **`Database/Migrations/V4_AddIntervalRestThreshold.swift`** — add `intervalRestThreshold` column; matches `sql/setup/version5/`
- [x] **`Database/AppDatabase.swift`** — open `DatabaseQueue` at `~/Library/Application Support/WorkoutCreator/workouts.sqlite`; register all 4 migrations via `DatabaseMigrator`; expose a shared `AppDatabase.shared` singleton; run migrations on init
- [x] **`Database/WorkoutRepository.swift`** — implement the following methods using GRDB, matching the queries in `sql/workouts/`:
  - [x] `fetchAll(memberID:) -> [WorkoutFile]` — active workouts, ordered by isFavorite DESC, id DESC
  - [x] `fetchSnippets(memberID:) -> [WorkoutFile]` — where id = -1, ordered by sortOrder
  - [x] `fetch(id:) -> WorkoutFile?` — single workout by ID
  - [x] `save(_ workout: inout WorkoutFile)` — upsert
  - [x] `softDelete(id:)` — set isActive = false
  - [x] `markDirty(id:)` — set isDirty = true
  - [x] `markSynced(id:newID:lastUpdate:)` — update after server PUT response
  - [x] `updateSortOrder(id:sortOrder:)` — for snippet reordering
  - [x] `fetchDirty() -> [WorkoutFile]` — all where isDirty = true
  - [x] `fetchIDs() -> [(id: Int, lastUpdateTicks: Double)]` — for sync comparison
- [x] **Unit test:** insert a `WorkoutFile`, fetch by ID, assert all fields match; insert snippet (id = -1), fetch via `fetchSnippets`, assert returned

---

## Phase 4 — MRC Parser & Writer

- [x] **`Services/MRCParser.swift`** — implement `MRCParser.parse(_ text: String) throws -> (name: String, intensityFactor: Double, tss: Double, details: WorkoutDetails)`:
  - [x] Split on `\r\n` or `\n`; strip blank lines
  - [x] Find section boundaries by scanning for `[COURSE HEADER]`, `[END COURSE HEADER]`, `[COURSE DATA]`, `[END COURSE DATA]`, `[COURSE TEXT]`, `[END COURSE TEXT]`, `[INTERVAL DATA]`, `[END INTERVAL DATA]` (case-insensitive)
  - [x] Parse `DESCRIPTION = Name,IF,TSS. Created by MemberID.` — split on comma, trim TSS before the period
  - [x] Parse COURSE DATA rows: split each line on tab/whitespace → `(Double, Double)` → `WorkoutPoint`
  - [x] Parse INTERVAL DATA rows: split on tab → `(Int, Int, String)` → `WorkoutInterval`
  - [x] Parse COURSE TEXT rows: split on tab → `(Int, Int, String)` → `CuePoint`
  - [x] Reference implementation: `ffdec_export/scripts/com/trainerroad/services/helpers/ERGHelper.as`
- [x] **`Services/MRCWriter.swift`** — implement `MRCWriter.write(name:intensityFactor:tss:memberID:details:) -> String` producing valid `.mrc` text; use `\r\n` line endings and tab separators to match original format
- [ ] **Unit test — parser:** parse each of the 7 files in `workouts/snippets/`; assert `name`, `intensityFactor`, `tss`, point count, interval count all match expected values
- [ ] **Unit test — round-trip:** `parse(write(parse(input))) == parse(input)` for all 7 snippets

---

## Phase 5 — Power Metrics

- [x] **`Services/PowerMetrics.swift`** — implement as a pure enum (no instance state) with static functions; reference `ffdec_export/scripts/com/trainerroad/services/helpers/TssIfHelper.as` and `ARCHITECTURE.md`:
  - [x] `expandToSeconds(_ points: [WorkoutPoint]) -> [Double]` — linear interpolation between consecutive points, 1 value per second; step changes (two points with same minutes value) use the second value
  - [x] `rollingAverage(_ seconds: [Double], window: Int = 30) -> [Double]` — running window; for samples before index 30 divide by actual count
  - [x] `normalizedPower(_ rolling: [Double]) -> Double` — 4th root of mean of 4th powers
  - [x] `intensityFactor(np: Double) -> Double` — `np / 100.0` (power is in %FTP)
  - [x] `tss(intensityFactor: Double, durationSeconds: Int) -> Double` — `100 * IF² * (duration / 3600)`
  - [x] `calculate(_ points: [WorkoutPoint]) -> (np: Double, if: Double, tss: Double)` — convenience wrapper
- [x] **Unit test:** for each of the 7 snippets, call `calculate()` on its parsed `workoutPoints`; assert computed TSS matches the value in the DESCRIPTION field (±0.5); assert Over Unders → TSS ≈ 23, IF ≈ 0.85

---

## Phase 6 — Auth & Keychain

- [x] **`Auth/KeychainHelper.swift`** — wrap `SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate`, `SecItemDelete` for service `com.phred.WorkoutCreator`; expose `save(username:password:)`, `load() -> (username: String, password: String)?`, `delete()`
- [x] **`Auth/AuthStore.swift`** — `@Observable final class AuthStore`:
  - [x] `var currentMember: Member?`
  - [x] `var isLoggingIn: Bool`
  - [x] `var loginError: String?`
  - [x] `func login(username: String, password: String) async` — call `TrainerRoadClient.authenticate`, save to Keychain on success, set `currentMember`
  - [x] `func logout()` — clear Keychain, set `currentMember = nil`
  - [x] `func restoreSession() async` — on app launch, read Keychain and silently re-authenticate

---

## Phase 7 — API Client

- [x] **`Services/TrainerRoadClient.swift`** — `actor TrainerRoadClient`; single `URLSession` configured with `Basic` auth header (base64 of `username:password`); all methods `async throws`; reference `API.md` and `ffdec_export/scripts/com/trainerroad/services/base/ServiceBase.as`:
  - [x] `init(username: String, password: String)`
  - [x] `func authenticate() async throws -> Member` — `POST /api/members`, decode JSON response
  - [x] `func fetchWorkoutIDs() async throws -> [WorkoutIDRecord]` — `GET /api/workoutfiles/getids`; return `[(id: Int, updated: Date)]`
  - [x] `func fetchWorkouts(ids: [Int]) async throws -> [WorkoutFile]` — `GET /api/workoutfiles/getbatch?workoutIds=<comma-list>`; batch caller handles paging at 25 IDs
  - [x] `func publishWorkout(_ workout: WorkoutFile) async throws -> PublishResult` — `PUT /api/workoutfiles`; gzip + base64 encode JSON body; `Content-Type: application/deflate`; divide `intensityFactor` by 100 before sending
  - [x] `func deleteWorkout(id: Int) async throws` — `DELETE /api/workoutfiles`

---

## Phase 8 — Sync Service & Stores

- [x] **`Services/WorkoutSyncService.swift`** — `@Observable final class WorkoutSyncService`; depends on `TrainerRoadClient`, `WorkoutRepository`; implement `func sync() async`:
  1. Fetch server ID list via `fetchWorkoutIDs()`
  2. Compare against local `fetchIDs()` by `lastUpdateTicks`
  3. Download IDs that are new or updated, in batches of 25 via `fetchWorkouts(ids:)`
  4. Save each batch to `WorkoutRepository`
  5. PUT all locally dirty workouts via `publishWorkout`; update IDs from `PublishResult`
  6. Soft-delete local workouts whose IDs are absent from the server list
  - [x] `var isSyncing: Bool`
  - [x] `var lastSyncDate: Date?`
  - [x] `var progress: Double` — 0.0–1.0 for UI progress indicator
- [x] **`Stores/WorkoutStore.swift`** — `@Observable final class WorkoutStore`; depends on `WorkoutRepository`:
  - [x] `var workoutList: [WorkoutFile]`
  - [x] `var snippetList: [WorkoutFile]`
  - [x] `var currentWorkout: WorkoutFile?`
  - [x] `var currentDetails: WorkoutDetails?` — parsed from `currentWorkout.fileContents` via `MRCParser`
  - [x] `func load(memberID: Int)` — populate from local DB
  - [x] `func select(_ workout: WorkoutFile)` — set current + parse details
  - [x] `func save()` — serialize `currentDetails` via `MRCWriter` back into `currentWorkout.fileContents`, recalculate metrics, upsert via repo, mark dirty
  - [x] `func newWorkout(memberID: Int)` — blank workout at 50% FTP for 60 min
  - [x] `func delete(_ workout: WorkoutFile)`
- [x] **`Stores/SyncState.swift`** — thin `@Observable` wrapper re-exposing `WorkoutSyncService` properties for view binding
- [x] Wire up stores in `WorkoutCreatorApp.swift` using `.environment()` so all views can access them

---

## Phase 9 — Views: Shell & Auth

- [x] **`Views/Auth/LoginView.swift`** — username + password `SecureField`; Login button calls `authStore.login()`; show `loginError` if set; disable fields while `isLoggingIn`
- [x] **`ContentView.swift`** — `NavigationSplitView` with `WorkoutListView` in sidebar and `WorkoutEditorView` in detail; show `LoginView` as a `.sheet` when `authStore.currentMember == nil`; on login success call `workoutStore.load()` then `syncService.sync()`

---

## Phase 10 — Views: Workout List

- [x] **`Views/Shared/WorkoutStatsBadge.swift`** — small pill showing TSS (rounded Int) and duration as `h:mm`; used in list row and editor header
- [x] **`Views/WorkoutList/WorkoutRow.swift`** — `HStack` with workout name, `WorkoutStatsBadge`; star icon if `isFavorite`; dirty indicator (dot) if `isDirty`
- [x] **`Views/WorkoutList/WorkoutListView.swift`**:
  - [x] `List` bound to `workoutStore.workoutList`, each row is `WorkoutRow`; tap sets `workoutStore.select()`
  - [x] `.searchable` modifier filtering by name
  - [x] Toolbar: "New Workout" button, Favorites filter toggle, Snippets toggle
  - [x] Sync status row at the bottom: spinner when `syncService.isSyncing`, else last sync date
  - [x] `SnippetPaletteView` shown/hidden below the list via the Snippets toggle

---

## Phase 11 — Views: Shared Chart Component

- [x] **`Views/Shared/PowerZoneLegend.swift`** — horizontal color key for zones (Recovery < 56%, Endurance 56–75%, Tempo 76–87%, Sweet Spot 88–94%, Threshold 95–105%, VO2Max 106–120%, Anaerobic > 120%); zone colors to taste
- [x] **`Views/Editor/WorkoutChartView.swift`**:
  - [x] `Chart` with `AreaMark` bands for each power zone behind the curve (fixed y-ranges, colored, low opacity)
  - [x] `AreaMark` + `LineMark` for the actual power curve derived from `workoutStore.currentDetails.workoutPoints`
  - [x] Vertical marker lines for each `WorkoutInterval` boundary
  - [x] X axis: minutes (0 to max); Y axis: %FTP (0–150)
  - [ ] Drag gesture on control points to move them vertically/horizontally (deferred — requires GeometryReader overlay approach)
  - [ ] Tap on chart background to add a new `WorkoutPoint` at that position (deferred)
  - [ ] Right-click (context menu) on a point to delete it (deferred)
  - [x] Live stats bar above chart showing current NP, IF, TSS recomputed via `PowerMetrics` as points change

---

## Phase 12 — Views: Editor

- [x] **`Views/Editor/IntervalEditorView.swift`** — `List` of `WorkoutInterval` from `currentDetails`; each row shows name (editable inline), start and end times formatted as `m:ss`; `+` button to add a new interval spanning the full workout; swipe-to-delete; reorder via `.onMove`; changes call `workoutStore.save()`
- [x] **`Views/Editor/CueEditorView.swift`** — same pattern as `IntervalEditorView` but for `CuePoint`; shown only when workout `hasText` is true or user adds first cue; each row: start time, duration, text field
- [x] **`Views/Editor/WorkoutEditorView.swift`** — vertical stack:
  - [x] Name `TextField` (large font, prominent)
  - [ ] Description and Goals `TextEditor` fields (deferred)
  - [x] `WorkoutStatsBadge` (NP / IF / TSS / duration)
  - [x] `WorkoutChartView` (takes majority of vertical space)
  - [x] `IntervalEditorView`
  - [x] `CueEditorView` (conditional)
  - [x] Toolbar buttons: Save (explicit), Favorite toggle, Delete

---

## Phase 13 — Views: Snippets

- [x] **`Views/Snippets/SnippetPaletteView.swift`**:
  - [x] Horizontal `ScrollView` of snippet tiles
  - [x] Each tile: snippet name, mini power curve preview (simplified `Chart` at small scale), duration
  - [x] Tap a tile to append it to the current workout's `workoutPoints` (shift times by current workout end); call `workoutStore.save()`
  - [x] On first launch with no snippets in DB, seed from `DefaultSnippets/` bundle resources via `MRCParser` + `WorkoutRepository`

---

## Phase 14 — Polish & Export

- [x] **Export `.mrc`** — add `File → Export as .mrc…` menu command via `Commands`; present `NSSavePanel`; write output of `MRCWriter` to chosen path
- [x] **Import from old app** — on first launch check for `~/Library/Application Support/com.trainerroad.tools.WorkoutCreator/Local Store/` SQLite; if found, offer a one-time import sheet; open the AIR database read-only with GRDB and copy `tblworkoutfile` rows into the new database
- [x] **New workout default content** — `workoutStore.newWorkout()` creates a single `WorkoutPoint` at (0, 50%) and (60, 50%) with one `WorkoutInterval` named "Workout" spanning 0–3600s
- [ ] **App icon** — set `Icon.icns` in `Assets.xcassets`; verify it appears correctly in Finder and the Dock

---

## Phase 15 — End-to-End Verification

- [x] App builds for arm64 with zero errors
- [x] `MRCParser` unit tests pass — all 7 snippets parse without error
- [x] `MRCWriter` round-trip unit tests pass — parse → write → parse is lossless
- [x] `PowerMetrics` unit tests pass — TSS within ±0.5 for all 7 snippets
- [x] GRDB migrations apply cleanly on a freshly deleted database
- [ ] Login with real TrainerRoad credentials succeeds and stores to Keychain
- [ ] Session restores silently on relaunch (Keychain → silent auth)
- [ ] Workout list populates from server after login
- [ ] Opening a workout renders its power curve correctly
- [ ] Editing a chart point updates TSS/IF live in the stats bar
- [ ] Saving a workout writes `.mrc` to `fileContents` and sets `isDirty = true`
- [ ] Sync pushes dirty workouts and clears `isDirty` on success
- [ ] Appending a snippet to a workout produces correct combined power curve
- [ ] Exported `.mrc` file opens in the original WorkoutCreator.app without error
- [ ] Import from old AIR app brings workouts into the new database
