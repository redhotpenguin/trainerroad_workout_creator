# SQLite Schema — WorkoutCreator.app

Source: `/Applications/WorkoutCreator.app/Contents/Resources/assets/sql/` (78 files)

The app uses a local SQLite database managed by the Adobe AIR runtime. Schema is applied at startup by executing the SQL files in order, with version-gated ALTER TABLE migrations.

---

## Database Versioning

**`tblDatabaseVersion`**

| Column | Type | Notes |
|--------|------|-------|
| Version | INTEGER | Default -1. Tracks schema migration level (0 = initial, 1–5 = successive ALTERs). |

The app checks `SELECT version FROM tblDatabaseVersion` on launch and runs any version-specific ALTER TABLE files not yet applied.

---

## Core Tables

### `tblworkoutfile` — Workout Definitions

The central table. Stores both authored workouts and snippet templates.

**Distinguishing workouts from snippets:** Snippets have `WorkoutFileID = -1`. Regular workouts have a positive integer ID.

| Column | Type | Notes |
|--------|------|-------|
| WorkoutFileID | INTEGER | PK. -1 = snippet template; positive = workout. |
| Name | TEXT | Display name. |
| FileURL | TEXT | URL to remote .mrc or .zwo file (if cloud-synced). |
| FileByteArray | BLOB | Raw binary of the workout file. |
| FileContents | TEXT | Text content of the workout file (usually .mrc format). |
| Description | TEXT | User-facing description. |
| Goals | TEXT | Training goals/notes. |
| ThumbnailURL | TEXT | URL to preview image. |
| ThumbnailByteArray | BLOB | Cached thumbnail image bytes. |
| Duration | REAL | Total workout duration in seconds. |
| TSS | REAL | Training Stress Score. |
| IntensityFactor | REAL | IF = NP / FTP. |
| Zones | BLOB | Power zone distribution (serialized format TBD). |
| CreatedDate | TEXT | ISO 8601 creation timestamp. |
| LastUpdate | TEXT | ISO 8601 last-modified timestamp. |
| LastUpdateTicks | REAL | Windows FILETIME ticks for sync comparison. |
| IsFavorite | INTEGER | 0/1 boolean. |
| SortOrder | INTEGER | Display order within list. |
| MemberID | INTEGER | Always 1 for local single-user use. |
| IsActive | INTEGER | Soft-delete flag; 0 = deleted, 1 = visible. |
| HasText | INTEGER | 0/1 — workout contains text overlays. |
| HasVideo | INTEGER | 0/1 — workout has associated video. |
| VideoLocation | TEXT | Local path to video file. |
| VideoInstructionLink | TEXT | URL to video instructions. |
| VideoPreviewLink | TEXT | URL to video preview thumbnail. |
| VideoPublisherID | INTEGER | TrainerRoad publisher ID for video. |
| FTPMultiplier | REAL | Workout intensity expressed as fraction of FTP (e.g. 0.85). |
| FTPLowThreshold | REAL | Lower FTP bound (% of FTP, e.g. 0.76). |
| FTPHighThreshold | REAL | Upper FTP bound (% of FTP, e.g. 1.05). |
| LTHRMultiplier | REAL | Workout intensity as fraction of LTHR. |
| LTHRLowThreshold | REAL | Lower heart-rate bound (fraction of LTHR). |
| LTHRHighThreshold | REAL | Upper heart-rate bound (fraction of LTHR). |
| IsDirty | INTEGER | 0/1 — local changes not yet synced to cloud. |
| WorkoutFileGUID | TEXT | UUID for cross-device identity. |
| SnippetGUID | TEXT | UUID for snippet identity (snippets only). |
| IntervalRestThreshold | INTEGER | Power % below which a gap is considered "rest". (v5 migration) |

**Indexes:** `WorkoutFileID`, `SnippetGUID`

**Key queries:**
- All active workouts: `WHERE isactive = 1 AND MemberID = 1 AND WorkoutFileID != -1 ORDER BY IsFavorite DESC, WorkoutFileID DESC`
- All snippets: `WHERE MemberID = :MemberID AND WorkoutFileID = -1 ORDER BY SortOrder`

---

### `tblWorkoutSummary` — Completed Ride Records

One row per completed workout session.

| Column | Type | Notes |
|--------|------|-------|
| WorkoutSummaryID | INTEGER PK AUTOINCREMENT | |
| MemberID | INTEGER | Always 1. |
| WorkoutFileID | INTEGER | FK → `tblworkoutfile`. |
| WorkoutNotes | TEXT | User notes for the ride. |
| WorkoutDate | DATE | Date of the ride. |
| LastUpdate | DATE | |
| LastUpdateTicks | REAL | Windows FILETIME for sync. |
| IsFavorite | INTEGER | 0/1 |
| WorkoutProcessed | INTEGER | 0/1 — ride data fully processed. |
| FTP | INTEGER | FTP (watts) at time of ride. |
| LTHR | INTEGER | Lactate Threshold Heart Rate at time of ride. |
| WorkoutType | INTEGER | Enum; meaning TBD from AS3 source. |
| ThumbnailByteArray | BLOB | |
| PictureByteArray | BLOB | Post-ride photo. |
| WorkoutGUID | TEXT | UUID. |
| PictureURL | TEXT | |
| ThumbnailURL | TEXT | |
| WorkoutURL | TEXT | URL to TrainerRoad cloud record. |
| PowerSourceString | TEXT | e.g. "PowerMeter", "VirtualPower". |
| WorkoutSynced | INTEGER | 0/1 — synced to TrainerRoad cloud. |
| ANTUSBPID | TEXT | ANT+ USB dongle Product ID. (v1) |
| ANTUSBVID | TEXT | ANT+ USB dongle Vendor ID. (v1) |
| ANTNumChannels | INTEGER | Number of ANT+ channels used. |
| AppVersion | TEXT | App version string at time of ride. |
| OS | TEXT | OS string. (v1) |
| p5Sec … p180Min | INTEGER | Peak power (watts) over standard durations: 5s, 10s, 20s, 30s, 1min, 2min, 5min, 10min, 15min, 20min, 30min, 60min, 180min. |
| ANTConsoleXVersion | TEXT | Firmware version of ANT console. |
| RolldownTime | REAL | Rolldown calibration time (seconds). (v2) |
| WahooConsoleXVersion | TEXT | Wahoo firmware version. (v2) |

**Triggers:**
- `DeleteWorkoutData` — `BEFORE DELETE ON tblworkoutsummary` → deletes all rows in `tblworkoutdata` with matching `WorkoutSummaryID`
- `DeleteDeviceData` — `BEFORE DELETE ON tblworkoutsummary` → deletes all rows in `tbldevice` with matching `WorkoutSummaryID`

---

### `tblworkoutdata` — Per-Second Ride Telemetry

One row per data sample (approximately 1-second intervals).

| Column | Type | Notes |
|--------|------|-------|
| WorkoutDataID | INTEGER PK AUTOINCREMENT | |
| WorkoutSummaryID | INTEGER | FK → `tblWorkoutSummary` |
| Minutes | REAL | Elapsed time in minutes. |
| Torq | REAL | Torque (Nm). |
| Kmh | REAL | Speed (km/h). |
| Watts | INTEGER | Instantaneous power (watts). |
| Km | REAL | Distance (km). |
| Cadence | INTEGER | Pedaling cadence (RPM). |
| HRate | INTEGER | Heart rate (BPM). |
| RollingWatts | REAL | 30-second rolling average power. Computed by trigger on INSERT. |
| RollingWattsFourth | REAL | Fourth-power rolling average (for NP calculation). |
| Distance | REAL | Cumulative distance. |
| Ticks | INTEGER | Sample timestamp in ticks. |
| TargetData | REAL | Target power/HR at this moment in the workout. |
| PowerMeterWatts | INTEGER | Power meter reading (if separate from trainer). (v2) |
| RolldownTime | REAL | (v2) |

**Trigger:** `UpdateRolling` — `AFTER INSERT` computes `RollingWatts` as the 30-second rolling average of `Watts` (window: `Minutes - 0.5` to `Minutes`).

**Indexes:** `(WorkoutDataID)`, `(WorkoutSummaryID)`, `(WorkoutDataID, WorkoutSummaryID)`, `(WorkoutSummaryID, Ticks)`

---

### `tblInterval` — Interval Segments Within a Ride

One row per labelled interval in a completed workout.

| Column | Type | Notes |
|--------|------|-------|
| IntervalID | INTEGER PK AUTOINCREMENT | |
| WorkoutSummaryID | INTEGER | FK → `tblWorkoutSummary` |
| IntervalTypeID | INTEGER | Enum: interval zone type (Threshold, Sweet Spot, etc.) |
| SortOrder | INTEGER | Display order. |
| SuggestionTrigger | INTEGER | 0/1 — interval was triggered by coach suggestion. |
| MemberID | INTEGER | Always 1. |
| Name | TEXT | e.g. "Threshold 1", "Sweet Spot 2". |
| StartTick / EndTick | INTEGER | Ticks bounding the interval. |
| Duration | INTEGER | Seconds. |
| Description | TEXT | |
| Kj | INTEGER | Kilojoules expended. |
| TSS | REAL | Interval Training Stress Score. |
| IntensityFactor | REAL | |
| NormalizedPower | INTEGER | NP in watts. |
| Distance | REAL | |
| WattsMin/Avg/Max | INTEGER | Power stats. |
| TargetMin/Avg/Max | INTEGER | Target power stats. |
| HRMin/Avg/Max | INTEGER | Heart rate stats. |
| CadenceMin/Avg/Max | INTEGER | |
| SpeedMin/Avg/Max | REAL | km/h |
| TorqueMin/Avg/Max | REAL | Nm |
| ElevationMin/Avg/Max | REAL | Meters |

---

### `tblTrainer` — Smart Trainer Profiles

Power curve definitions for dumb trainers (for Virtual Power calculation).

| Column | Type | Notes |
|--------|------|-------|
| TrainerID | INTEGER PK | |
| Description | TEXT | Trainer model name. |
| Value0–3 | REAL | Polynomial coefficients: `power = V0 + V1*speed + V2*speed² + V3*speed³` |
| Type | TEXT | Trainer type string. |
| LastUpdate | DATE | |
| SortOrder | INTEGER | |
| PurchaseLink | TEXT | URL to buy. |
| Notes | TEXT | |
| Manufacturer | TEXT | |
| RolldownTime | REAL | Expected rolldown time for calibration check. |
| RolldownStartSpeed / RolldownStopSpeed | REAL | Speed bounds for rolldown test. |
| HasHighFormula / HasLowFormula | INTEGER | 0/1 — trainer has dual-range power curves. |
| HighValue0–3 / LowValue0–3 | REAL | Coefficients for high/low resistance modes. |
| HighRolldownTime / LowRolldownTime | REAL | |
| IsParent | INTEGER | 0/1 — parent entry in a trainer family. |
| ParentID | INTEGER | FK → parent TrainerID. |
| ResistanceSetting | TEXT | |

---

### `tbldevice` — ANT+/BLE Devices Used in a Ride

| Column | Type | Notes |
|--------|------|-------|
| tblDeviceID | INTEGER PK AUTOINCREMENT | |
| WorkoutSummaryID | INTEGER | FK → `tblWorkoutSummary` |
| DeviceType | INTEGER | ANT+ device type code. |
| DeviceID | INTEGER | ANT+ device number. |
| ManufacturerID | INTEGER | |
| Serial | REAL | Device serial number. |
| Battery | TEXT | Battery status string. |
| ModelNumber | INTEGER | |
| HardwareVersion / SoftwareVersion | INTEGER | Firmware versions. |
| PageType | INTEGER | ANT+ data page type. |
| DeviceUUID | TEXT | BLE UUID. (v2) |

---

## Schema Migration Summary

| Version | Changes |
|---------|---------|
| initial | Create all 5 tables + indexes + triggers |
| version1 | Add `ANTUSBPID`, `ANTUSBVID`, `OSText` to `tblWorkoutSummary` |
| version2 | Add rolldown, Wahoo, power meter columns; add trainer dual-range columns; add `DeviceUUID` to `tbldevice` |
| version3 | Add `HasVideo`, `VideoInstructionLink`, `VideoPreviewLink`, `VideoPublisherID` to `tblworkoutfile` |
| version4 | Add `SnippetGUID`; rebuild `WorkoutFileID` index; add `SnippetGUID` index |
| version5 | Add `IntervalRestThreshold` to `tblworkoutfile` |

---

## Swift Mapping

| SQLite Table | Swift Type |
|---|---|
| `tblworkoutfile` | `struct WorkoutFile: Identifiable, Codable` |
| `tblWorkoutSummary` | `struct WorkoutSummary: Identifiable` |
| `tblworkoutdata` | `struct WorkoutDataPoint` |
| `tblInterval` | `struct WorkoutInterval` |
| `tblTrainer` | `struct Trainer: Identifiable` |
| `tbldevice` | `struct Device` |

Recommended persistence layer: **GRDB.swift** — maps SQLite rows to Swift structs with `DatabaseRecord` conformance, supports migrations via `DatabaseMigrator`.
