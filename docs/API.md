# TrainerRoad API — WorkoutCreator.app

Source: decompiled from `WorkoutCreator.swf`, primarily `ServiceBase.as`, `GetMemberService.as`, `GetWorkoutsService.as`, `PutWorkoutService.as`, `GetWorkoutIdsService.as`.

> **Note:** This API is internal to TrainerRoad (circa 2020). It is not publicly documented and may have changed. Use Proxyman at runtime to verify current behavior.

---

## Base URL

```
https://api.trainerroad.com/api/
```

## Authentication

**HTTP Basic Auth** — every request includes:

```
Authorization: Basic <base64(username:password)>
Accept: application/json
```

The `Member` object (username + password) is persisted in AIR's `EncryptedLocalStore` between sessions. On login, the app calls `POST /members` to validate credentials and retrieve the member profile.

---

## Endpoints

### 1. Authenticate Member

```
POST /api/members
```

**Purpose:** Validate credentials and retrieve full member profile (FTP, LTHR, settings).

**Request:** Empty body; credentials in HTTP Basic Auth header.

**Response:** JSON member object
```json
{
  "MemberId": 3238,
  "Username": "user@example.com",
  "Email": "user@example.com",
  "FirstName": "...",
  "LastName": "...",
  "Roles": [...],
  "UserActive": true,
  "ValidUntil": "2020-11-12T...",
  "LoginText": "...",
  "FTP": 250,
  "LTHR": 162,
  "HideWorkoutText": false,
  "FTPUpdated": "2020-...",
  "LTHRUpdated": "2020-...",
  "PostWorkoutsToFacebook": false,
  "DOB": "...",
  "Circumference": 2105,
  "Units": 0,
  "IsMale": true,
  "LastUpdate": "...",
  "LastLoginApp": "...",
  "LastLoginWebsite": "...",
  "WeightUpdated": "..."
}
```

All date fields are W3C DTF strings (ISO 8601).

---

### 2. Get Workout ID List

```
GET /api/workoutfiles/getids
```

**Purpose:** Returns lightweight list of all workout IDs with their last-update timestamps. Used to detect which workouts need downloading or updating.

**Response:** JSON array
```json
[
  { "Id": 12345, "Updated": "2020-11-01T..." },
  { "Id": 12346, "Updated": "2020-10-15T..." }
]
```

---

### 3. Get Workouts Batch

```
GET /api/workoutfiles/getbatch?workoutIds=<id1,id2,...>
```

**Purpose:** Fetch full workout details for up to 25 IDs at once. App pages through all IDs in 25-item batches.

**Query param:** `workoutIds` — comma-separated list of integers (max 25).

**Response:** JSON array of workout objects
```json
[
  {
    "WorkoutFileID": 12345,
    "Name": "Over Unders",
    "Description": "...",
    "Goals": "...",
    "FileContents": "[COURSE HEADER]\n...",
    "FileURL": "...",
    "Duration": 1140,
    "TSS": 23,
    "IntensityFactor": 0.85,
    "FTPMultiplier": 0.85,
    "FTPLowThreshold": 0.76,
    "FTPHighThreshold": 0.95,
    "LTHRMultiplier": ...,
    "LTHRLowThreshold": ...,
    "LTHRHighThreshold": ...,
    "HasText": false,
    "HasVideo": false,
    "GroupId": null,
    "CreatedDate": "2020-...",
    "LastUpdate": "2020-...",
    "IsFavorite": false,
    "SortOrder": 0,
    "IsActive": 1,
    "IsDirty": false,
    "VideoLocation": null,
    "VideoInstructionLink": null,
    "VideoPreviewLink": null,
    "VideoPublisherID": 0
  }
]
```

`FileContents` is the full `.mrc` text of the workout.

---

### 4. Publish / Update Workout

```
PUT /api/workoutfiles
Content-Type: application/deflate
```

**Purpose:** Create or update a workout on the server. The body is a gzip-compressed + Base64-encoded JSON string of the `WorkoutFileVO`.

**Important:** `IntensityFactor` is divided by 100 before sending (server stores as 0.0–1.0, app works in 0–100 scale internally).

**Request body:** Gzipped JSON of workout — same shape as the GET response, with all fields.

**Response:** JSON
```json
{
  "WorkoutFileID": 12345,
  "PreviousWorkoutFileID": null,
  "IsSuccessful": true,
  "LastUpdate": "2020-11-12T..."
}
```

`PreviousWorkoutFileID` is non-null when the server creates a new version (the old ID is retired).

---

### 5. Delete Workout

```
DELETE /api/workoutfiles
```

**Purpose:** Soft-delete a workout on the server. Exact request body/params to be confirmed at runtime.

---

### 6. Error Logging

```
POST /api/applicationlogs
```

**Purpose:** Client-side error telemetry. Sends error details on service failures. Skipped for loopback errors to avoid infinite loops.

**Request body:** JSON `LogModel`
```json
{
  "Type": "Error",
  "Name": "username",
  "MemberId": 3238,
  "Message": "https://api.trainerroad.com/api/workoutfiles - HttpService_Fault",
  "StackTrace": "401 - ..."
}
```

---

## Sync Flow

1. `GET /getids` → compare server IDs + timestamps against local `LastUpdateTicks`
2. For IDs newer than local: batch `GET /getbatch?workoutIds=...` (25 at a time)
3. Save results to local SQLite (`tblworkoutfile`)
4. For locally-modified workouts (`IsDirty = 1`): `PUT /workoutfiles`
5. After PUT: update `WorkoutFileID` with server response (handles ID reassignment)
6. `DELETE` any local workouts not in server ID list (soft-delete via `IsActive = 0`)

**Config constants:**
- `WorkoutDownloadPageSize = 25`
- `WorkoutReDownloadThreshold = 30000` (ms before retry)
