# RESEARCH.md — Reverse Engineering WorkoutCreator.app

> Research complete. See `API.md`, `SCHEMA.md`, `MRC_FORMAT.md`, and `ARCHITECTURE.md` for findings.
> Implementation plan is in `PLAN.md`.

## Context

WorkoutCreator.app (`com.trainerroad.tools.WorkoutCreator`, v1.8.1, built Nov 12 2020) is a legacy Adobe AIR desktop application built with ActionScript 3 / Adobe Flex. It runs on macOS via Rosetta 2 (x86_64 only; no arm64 slice). The goal was to fully understand the application so it can be cloned as a native Swift/SwiftUI app that runs natively on Apple Silicon.

The app is structured as:
- **Thin native launcher** (`MacOS/WorkoutCreator`) — bootstraps the AIR runtime
- **Business logic** (`Resources/WorkoutCreator.swf`, 2.07 MB) — compiled ActionScript 3 bytecode; this is the primary target
- **Bundled AIR runtime** (`Frameworks/Adobe AIR.framework`) — provides SQLite, HTTP, file I/O
- **SQL templates** (`Resources/assets/sql/`, 78 files) — SQLite schema and all CRUD operations (already human-readable)
- **Workout snippets** (`Resources/assets/workouts/`, .mrc format) — 7 sample intervals in text-based format

---

## Phase 1 — Toolchain Setup

Install all tools before beginning analysis.

```bash
# Java (required for JPEXS/FFDec)
brew install openjdk

# JPEXS Free Flash Decompiler (FFDec) — primary SWF decompiler
# Download latest release from:
# https://github.com/jindrapetrik/jpexs-decompiler/releases
# Get ffdec_X.X.X_fat.jar (cross-platform JAR) or the macOS .pkg

# Ghidra — for native binary / AIR runtime internals (optional depth)
brew install --cask ghidra

# Frida — runtime instrumentation under Rosetta 2
pip3 install frida-tools

# Proxyman — HTTP/HTTPS traffic capture
brew install --cask proxyman
```

**Verify SWF tool works:**
```bash
java -jar ffdec.jar -export script ~/dev/workout_creator/decompiled/ \
  /Applications/WorkoutCreator.app/Contents/Resources/WorkoutCreator.swf
```
This exports all ActionScript 3 classes as `.as` source files into `decompiled/`.

---

## Phase 2 — Static Analysis of WorkoutCreator.swf

### 2a. Export Everything

```bash
# Export AS3 source, resources, and assets in one pass
java -jar ffdec.jar -export all ~/dev/workout_creator/ffdec_export/ \
  /Applications/WorkoutCreator.app/Contents/Resources/WorkoutCreator.swf
```

Produces:
- `scripts/` — all ActionScript 3 class source files
- `images/` — embedded bitmap assets
- `shapes/`, `frames/` — UI vector graphics
- `texts/` — string literals

### 2b. Analysis Priorities (in order)

1. **Data models** — find classes that map to the SQL schema:
   - Tables: `tblWorkoutFile`, `tblWorkoutSummary`, `tblWorkoutData`, `tblInterval`, `tblDevice`, `tblTrainer`
   - Look for value objects (VO) or DTO classes with fields matching column names
   - Map AS3 types → Swift structs/classes

2. **Database layer** — how SQL template files are loaded and parameterized:
   - Look for SQLite connection setup and statement execution patterns
   - Identify the query builder / DAO pattern used

3. **.mrc file format** — find the parser for workout snippet files:
   - Already known: text format with `[COURSE HEADER]`, `[COURSE DATA]`, `[INTERVAL DATA]` sections
   - Find the AS3 parser class and understand all fields it reads

4. **UI/view structure** — identify the main views and navigation:
   - Workout list, workout editor, interval editor, preview/chart
   - Map to SwiftUI views and navigation hierarchy

5. **Business logic** — FTP/LTHR calculations, TSS, intensity factor formulas:
   - Locate calculation methods and document the math

6. **Network calls** — any `URLRequest` / `URLLoader` usage pointing to TrainerRoad APIs:
   - Capture endpoint URLs, request/response shapes

### 2c. Key grep patterns in decompiled source

```bash
cd ~/dev/workout_creator/ffdec_export/scripts/

# Find DB access classes
grep -rl "SQLConnection\|SQLStatement\|execute\|sqlString" .

# Find network calls
grep -rl "URLRequest\|URLLoader\|navigateToURL" .

# Find MRC file parsing
grep -rl "\.mrc\|COURSE HEADER\|COURSE DATA" .

# Find FTP/power calculation
grep -rl "FTP\|ftp\|intensityFactor\|TSS\|powerTarget" .

# Find workout model
grep -rl "WorkoutFile\|WorkoutData\|Interval" .
```

---

## Phase 3 — Schema & Data Format Documentation

### 3a. Document the SQLite Schema

Copy and analyze the 78 SQL files:

```bash
cp -r /Applications/WorkoutCreator.app/Contents/Resources/assets/sql/ \
  ~/dev/workout_creator/sql/
```

Produce `SCHEMA.md`:
- Table definitions with column types and meanings
- Foreign key relationships
- Index strategy
- Migration path (v0 → v5 tracked in schema versioning files)

### 3b. Document the .mrc Workout Format

Copy sample files:
```bash
cp -r /Applications/WorkoutCreator.app/Contents/Resources/assets/workouts/ \
  ~/dev/workout_creator/workouts/
```

Produce `MRC_FORMAT.md`:
- Full section grammar (`[COURSE HEADER]`, `[COURSE DATA]`, `[INTERVAL DATA]`)
- All fields and their units (minutes, % FTP, watts, etc.)
- Edge cases from 7 bundled examples

---

## Phase 4 — Runtime Analysis (Validation)

### 4a. Proxyman — Capture Network Traffic

1. Launch Proxyman → install system certificate
2. Launch WorkoutCreator.app (runs via Rosetta 2 automatically)
3. Perform key actions: open workout, save, sync if available
4. Document all outbound HTTP/HTTPS requests

Record in `API.md`:
- Endpoint URLs, HTTP methods, headers
- Request/response JSON shapes
- Auth mechanism (token? session cookie?)

### 4b. Frida — Runtime Trace (if network analysis yields gaps)

```bash
# List running processes to find AIR PID
frida-ps -a | grep -i workout

# Trace SQLite calls live
frida -n WorkoutCreator --runtime=v8 -e "
  Interceptor.attach(Module.findExportByName('libsqlite3.dylib', 'sqlite3_exec'), {
    onEnter: function(args) { console.log('SQL:', args[1].readCString()); }
  });
"
```

---

## Phase 5 — Architecture Documentation for Re-implementation

Produce `ARCHITECTURE.md` consolidating all findings:

| AS3 Component | Swift/SwiftUI Equivalent |
|---|---|
| AIR SQLite API | GRDB.swift or Core Data |
| URLLoader (HTTP) | URLSession / async-await |
| Flex DataGrid | SwiftUI List / Table |
| Flex Chart | Swift Charts |
| AIR File I/O | FileManager |
| MRC parser class | Custom Swift parser |
| Event-driven Flex UI | @Observable / Combine |

The document should include:
- Class hierarchy from decompiled AS3 → Swift type map
- Data flow: UI → DAO → SQLite → File
- Network API contract (from Phase 4)
- Workout/interval data model in Swift

---

## Critical Files

| Path | Purpose |
|---|---|
| `/Applications/WorkoutCreator.app/Contents/Resources/WorkoutCreator.swf` | Primary target — all business logic |
| `/Applications/WorkoutCreator.app/Contents/Resources/assets/sql/` | 78 SQL templates (schema + CRUD) |
| `/Applications/WorkoutCreator.app/Contents/Resources/assets/workouts/` | 7 .mrc sample workout files |
| `/Applications/WorkoutCreator.app/Contents/Resources/application.xml` | AIR app descriptor (window, permissions) |
| `/Applications/WorkoutCreator.app/Contents/Info.plist` | Bundle metadata |
| `~/dev/workout_creator/ffdec_export/scripts/` | Decompiled AS3 output (generated in Phase 2) |

---

## Deliverables

```
~/dev/workout_creator/
├── ffdec_export/          # All decompiled SWF content
│   └── scripts/           # ActionScript 3 source files
├── sql/                   # Copied SQL schema files
├── workouts/              # Copied .mrc sample files
├── SCHEMA.md              # Documented SQLite schema
├── MRC_FORMAT.md          # Documented workout file format
├── API.md                 # Documented network API (if any)
└── ARCHITECTURE.md        # AS3 → Swift mapping & re-implementation plan
```

---

## Verification Checklist

- [x] `ffdec_export/scripts/` contains `.as` files with recognizable class names
- [x] `SCHEMA.md` accounts for all 78 SQL files grouped by table
- [x] `MRC_FORMAT.md` correctly describes all 7 bundled `.mrc` workout files
- [x] `API.md` documents real endpoints (5 endpoints found, all reverse-engineered from AS3 source)
- [x] `ARCHITECTURE.md` has a 1:1 mapping for every major AS3 class to a Swift equivalent
