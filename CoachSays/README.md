# Coach Says

A no-frills cycling coach for Mac (iPad and iPhone coming): describe a
workout ("15 minute warm up, then 4x4 at 120% FTP"), edit it, and ride it on
a smart trainer.

Coach Says started as a native Swift / SwiftUI port of TrainerRoad's
WorkoutCreator desktop app (Adobe AIR, x86_64-only). It reads and writes the
same `.mrc` workout format and can still sync custom workouts with a
TrainerRoad account, but TrainerRoad is optional: the app works entirely
locally. It is not affiliated with TrainerRoad.

Roadmap: [`docs/EXECUTE_WORKOUT_PLAN.md`](../docs/EXECUTE_WORKOUT_PLAN.md).

## What it does today

- Create, edit, clone and delete workouts: intervals in % FTP, ramps, cue
  text, auto-named intervals by power zone, reusable snippets.
- Power-curve chart with zone bands, in watts (from your FTP) or % FTP.
- Export one workout as `.mrc`, or everything as Zwift `.zwo`, `.mrc`, `.erg`
  and a `workouts.json` catalog (File ▸ Export All Workouts…).
- Optional TrainerRoad sign-in to sync custom workouts both ways.
- Settings (⌘,): FTP and units (imperial by default, metric available).

## Architecture

`Views/` → `WorkoutStore` → `WorkoutRepository` → `WorkoutFile`

| Area | Files / Notes |
|---|---|
| App entry | `CoachSays/CoachSaysApp.swift` (builds the database and stores), `ContentView.swift` |
| Persistence | GRDB 6 over SQLite in `~/Library/Application Support/CoachSays/`. `Database/AppDatabase.swift` (injected; `inMemory()` for tests), `WorkoutRepository.swift`, `Database/Migrations/` |
| Snippets | Same table as workouts with negative ids (-1, -2, …); seeded from `Resources/DefaultSnippets/` |
| Settings | `Settings/AppSettings.swift` (FTP, units), `SettingsView.swift` |
| MRC format | `Services/MRCParser.swift`, `MRCWriter.swift`; export in `Services/WorkoutExporter.swift` |
| TrainerRoad (optional) | `Auth/`, `Services/TrainerRoadClient.swift`, `WorkoutSyncService.swift` |
| Theme | Yellow-jersey palette in `Assets.xcassets` (`AccentColor`, `BrandYellow`, …) and `Views/Shared/Brand.swift`; icon from `tools/make_app_icon.py` |

## Build & run

Requirements: macOS 26+, Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cd CoachSays
xcodegen            # only after editing project.yml; source folders are synced
open CoachSays.xcodeproj
```

Scheme `CoachSays`. CLI: `xcodebuild -project CoachSays.xcodeproj -scheme CoachSays test`.
Signing uses the team in `project.yml` (automatic signing).

On first launch Coach Says copies the data folder and settings of the earlier
"WorkoutCreator" build (the old folder is left as a backup).

## Debugging

`File → Dump All Workouts (Debug, debug builds only)` (`Cmd+Shift+D`) prints every workout's metadata, parsed intervals, last six course-data points, and raw MRC head/tail to the Xcode console. Useful for comparing workouts when something parses or syncs unexpectedly.

The sync service logs every step to the console with a `[Sync]` prefix; the HTTP client logs publish/delete responses with a `[TrainerRoad]` prefix.

## License & attribution

The Swift implementation in this repository is MIT licensed — see [LICENSE](LICENSE). What is *not* covered by that license — the original WorkoutCreator design, the `.mrc` format, the SQL schema, TrainerRoad's API and trademarks — is acknowledged in [NOTICE](NOTICE). TrainerRoad sync requires a valid TrainerRoad account; the rest of the app does not.

"TrainerRoad" is a trademark of TrainerRoad, LLC. This project is not affiliated with, endorsed by, or sponsored by TrainerRoad, LLC.
