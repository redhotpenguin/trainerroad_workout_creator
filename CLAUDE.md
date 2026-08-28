# CLAUDE.md — WorkoutCreator

Swift/SwiftUI re-implementation of the legacy Adobe AIR "WorkoutCreator" app
(a TrainerRoad-style cycling workout editor). The Xcode app lives in
`WorkoutCreator/`; `TrainerSim/` is a separate Swift package.

## Where to look first

Detailed design docs already exist at the repo root — read these before
re-exploring:

- `ARCHITECTURE.md` — full layer map and AS3→Swift type mapping.
- `SCHEMA.md` — SQLite schema.
- `MRC_FORMAT.md` — the MRC workout text format.
- `API.md` — TrainerRoad API endpoints and JSON shapes.
- `IMPLEMENTATION.md` / `PLAN.md` / `RESEARCH.md` — build notes and history.

## Architecture (quick map)

`Views/` → **`WorkoutStore`** → **`WorkoutRepository`** → **`WorkoutFile`** model.

- **`WorkoutStore`** (`WorkoutCreator/WorkoutCreator/Stores/WorkoutStore.swift`) —
  `@Observable`, injected via `@Environment(WorkoutStore.self)`. The single
  mediator between UI and data: `load`, `select`, `save`, `newWorkout`,
  `duplicate`, `delete`. Sibling stores: `AuthStore`. `WorkoutSyncService` handles
  server sync.
- **`WorkoutRepository`** (`.../Database/WorkoutRepository.swift`) — GRDB/SQLite via
  `AppDatabase.shared` (`DatabaseQueue`). `save(_:)` is an upsert (INSERT when
  `id == nil`, UPDATE otherwise). Migrations in `.../Database/Migrations/`; current
  schema from `V5_FixWorkoutFilePrimaryKey.swift`.
- **`WorkoutFile`** (`.../Models/WorkoutFile.swift`) — GRDB `FetchableRecord` +
  `MutablePersistableRecord`. `CodingKeys` map to TrainerRoad PascalCase JSON.

## Conventions / gotchas

- Workout structure (intervals, cues) is **not** columns — it lives in the
  `fileContents` MRC text blob, parsed by `MRCParser` and written by `MRCWriter`.
  The in-memory decoded form is `WorkoutDetails`.
- `id == nil` ⇒ insert (rowid assigned in `didInsert`). `id == -1` ⇒ snippet
  (`isSnippet`); `fetchAll` excludes snippets.
- `isDirty` + `lastUpdateTicks` drive sync; `WorkoutSyncService.markSynced` swaps the
  local id for the server-issued id after publish.
- No unique constraint on `name` (duplicate names are allowed).
- Cloning a workout = copy the row, reset identity/sync fields (`id = nil`,
  `snippetGUID = nil`, `isDirty = true`, fresh dates, `lastUpdateTicks = 0`), copy
  `fileContents` verbatim. See `WorkoutStore.duplicate(_:)`.

## Build / test

- Open `WorkoutCreator/WorkoutCreator.xcodeproj` in Xcode; scheme: `WorkoutCreator`.
- CLI build:
  `xcodebuild -project WorkoutCreator/WorkoutCreator.xcodeproj -scheme WorkoutCreator build`
- Tests live in `WorkoutCreator/WorkoutCreatorTests`; run with the same `xcodebuild`
  invocation using `test` instead of `build` (add `-destination` for the simulator).

> Decision history, fixed bugs, and roadmap live in cross-session auto-memory
> (`project_workout_creator.md`), not here. Keep this file to stable, code-derived
> facts.
