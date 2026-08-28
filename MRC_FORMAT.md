# .mrc Workout File Format

Source: 7 bundled snippets in `/Applications/WorkoutCreator.app/Contents/Resources/assets/workouts/snippets/`

MRC (Mephisto Racing Course) is a plain-text format for structured cycling workouts. WorkoutCreator uses it as its native file format, stored either as a file or as the `FileContents` TEXT column in `tblworkoutfile`.

---

## File Structure

A `.mrc` file is divided into named sections, each wrapped in `[SECTION NAME]` / `[END SECTION NAME]` tags. Lines outside a section are ignored. All fields are case-insensitive.

```
[COURSE HEADER]
...key = value pairs...
[END COURSE HEADER]

[COURSE DATA]
...time<TAB>power rows...
[END COURSE DATA]

[COURSE TEXT]
...optional timed text overlays...
[END COURSE TEXT]

[INTERVAL DATA]
...interval marker rows...
[END INTERVAL DATA]

[MODE DATA]
[END MODE DATA]
```

---

## `[COURSE HEADER]` Section

Metadata about the workout.

| Field | Example | Notes |
|-------|---------|-------|
| `VERSION` | `0` | Always `0` in bundled files. |
| `UNITS` | `ENGLISH` | Unit system. Always `ENGLISH` in these files (power is % FTP regardless). |
| `DESCRIPTION` | `Over Unders,0.85,23. Created by 3238.` | Comma-delimited: `Name,IntensityFactor,TSS. Created by MemberID.` |
| `FILE NAME` | `none` | Original filename; `none` for embedded workouts. |
| `MINUTES  FTP` | *(column headers line)* | Declares that `[COURSE DATA]` columns are `minutes` and `% FTP`. |

### DESCRIPTION field parsing

The `DESCRIPTION` value encodes three pieces of data:

```
<WorkoutName>,<IntensityFactor>,<TSS>. Created by <MemberID>.
```

Examples:
- `Over Unders,0.85,23. Created by 3238.` → Name="Over Unders", IF=0.85, TSS=23
- `1 Minute Interval,1,2. Created by 3238.` → Name="1 Minute Interval", IF=1.0, TSS=2
- `Stepped Warm Up,0.53,7. Created by 3238.` → Name="Stepped Warm Up", IF=0.53, TSS=7

---

## `[COURSE DATA]` Section

Defines the power profile as a piecewise-linear curve.

Each row: `<minutes><TAB><pct_ftp>`

- **`minutes`** — Elapsed time in decimal minutes (REAL). The value is the *start* of a segment at this power level.
- **`pct_ftp`** — Target power as integer percentage of the rider's FTP (0–150+).

The curve is **linear interpolation** between consecutive points. If two consecutive rows share the same time value, it's an **instant step change** (no ramp).

### Examples

**Constant interval** (1 Minute Interval):
```
0    100
1    100
```
→ Hold 100% FTP from 0:00 to 1:00.

**Step changes** (Over Unders):
```
0     40    ← Rest at 40%
5     40    ← Still 40% (2 rows at same power = hold)
5     95    ← Instant step UP to 95% at the 5-minute mark
6     95
6    105    ← Instant step to 105%
8    105
8     95    ← Step back down
...
14    40    ← Recovery
19    40
```

**Ramp** (Stepped Warm Up):
```
0    50    ← Start at 50%
3    50    ← Hold until 3:00
3    55    ← Step to 55%
5    55    ← Hold until 5:00
5    60    ← Step to 60%
...
```

---

## `[COURSE TEXT]` Section

Optional timed text overlays (coaching cues shown on screen during the workout). Unused in all 7 bundled snippets — section present but empty.

Format (when used): `<start_seconds><TAB><duration_seconds><TAB><text>`

---

## `[INTERVAL DATA]` Section

Labels named time segments within the workout. Used by the app to display interval names and compute per-interval stats.

Each row: `<start_seconds><TAB><end_seconds><TAB><interval_name>`

- **`start_seconds`** — Interval start as integer seconds from workout beginning.
- **`end_seconds`** — Interval end as integer seconds.
- **`interval_name`** — Display name; convention: `Workout` for the overall session, then zone labels like `Threshold 1`, `Sweet Spot 2`.

Every file must have at least one `Workout` interval spanning the full duration.

### Examples

**Simple workout** (1 Minute Interval, 60 seconds total):
```
0    60    Workout
0    60    Threshold 1
```

**Multi-interval workout** (Over Unders, 19 minutes = 1140 seconds):
```
0      1140    Workout
300     360    Sweet Spot 1     ← 5:00–6:00
360     480    Threshold 1      ← 6:00–8:00
480     540    Sweet Spot 2     ← 8:00–9:00
540     660    Threshold 2      ← 9:00–11:00
660     720    Sweet Spot 3     ← 11:00–12:00
720     840    Threshold 3      ← 12:00–14:00
```

---

## `[MODE DATA]` Section

Always present but always empty in these files. Purpose unknown — likely a legacy section for trainer resistance mode switching (e.g. ERG vs. slope mode).

---

## Known Interval Zone Names

From the 7 bundled snippets:

| Name | Zone |
|------|------|
| `Workout` | Full session marker (always present) |
| `Threshold 1`, `Threshold 2`, `Threshold 3` | ~95–105% FTP |
| `Sweet Spot 1`, `Sweet Spot 2`, `Sweet Spot 3` | ~88–94% FTP |

Additional zone names (inferred from `tblInterval.IntervalTypeID`): likely Recovery, Endurance, VO2Max, Anaerobic — to be confirmed from AS3 source.

---

## Full Example: `over-unders.mrc`

```
[COURSE HEADER]
VERSION = 0
UNITS = ENGLISH
DESCRIPTION = Over Unders,0.85,23. Created by 3238.
FILE NAME = none
MINUTES	FTP
[END COURSE HEADER]

[COURSE DATA]
0	40
5	40
5	95
6	95
6	105
8	105
8	95
9	95
9	105
11	105
11	95
12	95
12	105
14	105
14	40
19	40
[END COURSE DATA]

[COURSE TEXT]
[END COURSE TEXT]

[INTERVAL DATA]
0	1140	Workout
300	360	Sweet Spot 1
360	480	Threshold 1
480	540	Sweet Spot 2
540	660	Threshold 2
660	720	Sweet Spot 3
720	840	Threshold 3
[END INTERVAL DATA]

[MODE DATA]
[END MODE DATA]
```

---

## Swift Parser Design

```swift
struct MRCWorkout {
    var name: String
    var intensityFactor: Double
    var tss: Int
    var courseData: [CoursePoint]     // sorted by minutes
    var intervals: [MRCInterval]
}

struct CoursePoint {
    var minutes: Double
    var percentFTP: Int
}

struct MRCInterval {
    var startSeconds: Int
    var endSeconds: Int
    var name: String
}
```

**Parsing algorithm:**
1. Split file into sections by `[SECTION]` / `[END SECTION]` delimiters.
2. Parse `DESCRIPTION` by splitting on `,` — index 0 = name, 1 = IF, 2 = TSS (TSS stops at `.`).
3. Parse `COURSE DATA` rows: split each non-empty line on tab/whitespace → `(Double, Int)`.
4. Parse `INTERVAL DATA` rows: split on tab → `(Int, Int, String)`.
5. Derive power curve for rendering: walk `courseData` pairs, interpolate between consecutive points.

**Step-change detection:** Two consecutive `CoursePoint` rows with the same `minutes` value = instantaneous power change (no interpolation needed; just use the second value at that time).
