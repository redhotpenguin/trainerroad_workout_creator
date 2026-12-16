# Architecture — Coach Says

Swift / SwiftUI app for macOS, iPadOS and iOS (26+), one multiplatform
target; see `EXECUTE_WORKOUT_PLAN.md` for the roadmap. Originally a port of TrainerRoad's AIR
WorkoutCreator; the AS3 reverse-engineering notes are in git history.

## Layers

```
Views (SwiftUI)
  → WorkoutStore (@Observable, injected via @Environment)
    → WorkoutRepository (GRDB queries)
      → AppDatabase (DatabaseQueue + migrations, injected)
        → SQLite: ~/Library/Application Support/CoachSays/workouts.sqlite
```

## Modules

| Where | What | Platforms |
|---|---|---|
| `Packages/WorkoutKit` → `WorkoutCore` | Models, MRC parse/write, ZWO import, export, `PowerMetrics`, `PowerZones`, `WorkoutTimeline`, ride math (`RideMetrics`, `RepTracker`, `FadeDetector`) | all |
| `Packages/WorkoutKit` → `Persistence` | GRDB database, migrations, repository, snippet seeding | all (legacy import Mac only) |
| `Packages/WorkoutKit` → `TrainerRoadSync` | TrainerRoad client, sync, keychain | Mac |
| `CoachSays/Mac/` | Editor, workout list, TR sign-in, menu commands | Mac |
| `CoachSays/iOS/` | Tab root, library + preview, file import | iPad, iPhone |
| `CoachSays/Ride/` | `RideSession` (state, auto-pause, notes), `RideView` | all |

- **CoachSaysApp** builds `AppDatabase.onDisk()`, one `WorkoutRepository`,
  and the stores (`WorkoutStore`, `AuthStore`, `WorkoutSyncService`). Tests use
  `AppDatabase.inMemory()`; when the app is hosting unit tests it uses an
  in-memory database and skips the legacy migration.
- **WorkoutFile** is the row type (TrainerRoad PascalCase column names).
  Workout structure lives in the `FileContents` MRC text, parsed by `MRCParser`
  into `WorkoutDetails` and written back by `MRCWriter`.
- **Identity**: `WorkoutFileID` is the local key (and TrainerRoad id after
  sync); `WorkoutFileGUID` is a permanent UUID assigned on insert (CloudKit
  record name, ride links), never sent to TrainerRoad. Snippets use negative
  ids (-1, -2, …) and are shared by all members.
- **Settings**: `AppSettings` (FTP, units) in UserDefaults.
- **TrainerRoad** is optional: `AuthStore` + `TrainerRoadClient` +
  `WorkoutSyncService`, touched only when the user signs in or syncs.
- **Export**: `WorkoutExporter` (.zwo/.mrc/.erg/workouts.json);
  `WorkoutExportActions` drives the Mac save panels. iPad/iPhone import
  `.mrc`/`.zwo` from Files.

## Ride metrics (live)

- **W′ balance**: Skiba differential model, CP = FTP, W′ from Settings
  (default 20 kJ). Above CP it drains P − CP J/s; below, it refills by
  (W′ − bal)·(CP − P)/W′ per second.
- **Normalized power / kJ**: 30 s rolling average, 4th-power mean, 4th root;
  work is the sum of watts.
- **Rep notes**: reps are intervals ≥ 95% FTP and ≥ 2 min, counted per target
  %. End-of-rep HR vs. rep 1; HR drop 60 s into the following rest vs. the
  previous rest.
- **Fade**: in intervals ≥ 90% FTP, cadence over the last 20 s ≥ 8% below the
  rider's own 15–45 s baseline and still falling; repeats at most every 45 s.
  A heuristic, not a validated measure.

## Project

`CoachSays/project.yml` (XcodeGen) generates `CoachSays.xcodeproj`. App
sources are a synced folder: adding a file needs no project change. Tests are
in the package (`swift test`), and the scheme's test action runs them too.

## Key Business Logic

### MRC Parser (`ERGHelper.TextToWorkoutFile`)

Splits file on `\r\n` or `\n`, finds section boundaries by tag search, parses:
- Header: key=value pairs (VERSION, UNITS, DESCRIPTION)
- Course data: `minutes\t%FTP` rows → `WorkoutPoint` array
- Interval data: `startSec\tendSec\tname` rows → `IntervalVO` array

**Swift implementation:** See `MRC_FORMAT.md` for full format spec and starter Swift struct definitions.

### Power Curve Expansion (`TssIfHelper.LoadPoints`)

Expands the piecewise-linear course data into a 1-second-per-tick array via linear interpolation between consecutive `WorkoutPoint` pairs.

```swift
// For each consecutive pair (p1, p2):
for tick in p1.ticks..<p2.ticks {
    let slope = (p2.ftpPercent - p1.ftpPercent) / Double(p2.ticks - p1.ticks)
    let intercept = p1.ftpPercent - slope * Double(p1.ticks)
    let power = slope * Double(tick) + intercept
    expanded.append(WorkoutPoint(tick: tick, ftpPercent: power))
}
```

### 30-Second Rolling Average

Window of 30 samples (30 seconds at 1 Hz):
```swift
func rollingAvg(points: [WorkoutPoint]) -> [Double] {
    var sum = 0.0
    return points.enumerated().map { i, p in
        sum += p.ftpPercent
        if i > 29 { sum -= points[i - 30].ftpPercent }
        return sum / Double(min(i + 1, 30))
    }
}
```

### Normalized Power

4th-root of the mean of the 4th powers of the 30s rolling average:
```swift
func normalizedPower(rolling: [Double]) -> Double {
    let fourthPowers = rolling.map { pow($0, 4) }
    return pow(fourthPowers.reduce(0, +) / Double(rolling.count), 0.25)
}
```

### Intensity Factor & TSS

```swift
// FTP is 100 (power is already in % FTP)
let intensityFactor = normalizedPower / 100.0
let durationSeconds = Double(workoutPoints.count)
let tss = 100.0 * pow(intensityFactor, 2) * (durationSeconds / 3600.0)
```

### Interval Zone Constants

From `Constants.as` and `IntervalType.as`:

```swift
enum IntervalType: Int {
    case summary = 0
    case workoutDefined = 1
    case userDefined = 2
    case coachDefined = 3
}

// App-level constraints:
let maxFTP = 300           // watts cap for chart Y-axis
let maxWorkoutLength = 3   // hours
let defaultRestThreshold = 50  // % FTP below which a gap is "rest"
let defaultTextDuration = 8    // seconds a cue is shown
let defaultTextSpacing = 2     // seconds between cue entries
```
