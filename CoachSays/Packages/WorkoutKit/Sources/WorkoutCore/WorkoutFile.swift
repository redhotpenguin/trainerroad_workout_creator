import Foundation

public struct WorkoutFile: Identifiable, Codable {
    public var id: Int?
    public var name: String
    public var fileURL: String?
    public var fileByteArray: Data? = nil    // not decoded from API (binary blob)
    public var fileContents: String?
    public var description: String?
    public var goals: String?
    public var thumbnailURL: String?
    public var thumbnailByteArray: Data? = nil  // not decoded from API (binary blob)
    public var duration: Double
    public var tss: Double
    public var intensityFactor: Double
    public var zones: Data? = nil               // API returns as JSON array; unused in UI
    public var createdDate: String?
    public var lastUpdate: String?
    public var lastUpdateTicks: Double
    public var isFavorite: Bool
    public var sortOrder: Int
    public var memberID: Int
    public var isActive: Bool
    public var hasText: Bool
    public var hasVideo: Bool
    public var videoLocation: String?
    public var videoInstructionLink: String?
    public var videoPreviewLink: String?
    public var videoPublisherID: Int?
    public var ftpMultiplier: Double
    public var ftpLowThreshold: Double
    public var ftpHighThreshold: Double
    public var lthrMultiplier: Double
    public var lthrLowThreshold: Double
    public var lthrHighThreshold: Double
    public var isDirty: Bool
    public var snippetGUID: String?
    public var intervalRestThreshold: Int?
    /// Permanent identity across devices (CloudKit record name, ride→workout
    /// links). Assigned on first insert; never sent to TrainerRoad.
    public var workoutGUID: String? = nil
    /// What the rider asked the coach for, after "Coach says" ("warmup,
    /// then 4x4 min @120% FTP"). Set when the AI builds the workout or the
    /// rider types one; empty or nil shows `WorkoutPrompt.describe`. Local
    /// only; never sent to TrainerRoad.
    public var coachPrompt: String? = nil

    public enum CodingKeys: String, CodingKey {
        case id = "WorkoutFileId"
        case name = "Name"
        case fileURL = "FileURL"
        // fileByteArray excluded — binary blob, not in API JSON
        case fileContents = "FileContents"
        case description = "Description"
        case goals = "Goals"
        case thumbnailURL = "ThumbnailURL"
        // thumbnailByteArray excluded — binary blob, not in API JSON
        case duration = "Duration"
        case tss = "TSS"
        case intensityFactor = "IntensityFactor"
        // zones excluded — API returns JSON array, stored as blob; unused in UI
        case createdDate = "CreatedDate"
        case lastUpdate = "LastUpdate"
        case lastUpdateTicks = "LastUpdateTicks"
        case isFavorite = "IsFavorite"
        case sortOrder = "SortOrder"
        case memberID = "MemberId"
        case isActive = "IsActive"
        case hasText = "HasText"
        case hasVideo = "HasVideo"
        case videoLocation = "VideoLocation"
        case videoInstructionLink = "VideoInstructionLink"
        case videoPreviewLink = "VideoPreviewLink"
        case videoPublisherID = "VideoPublisherId"
        case ftpMultiplier = "FTPMultiplier"
        case ftpLowThreshold = "FTPLowThreshold"
        case ftpHighThreshold = "FTPHighThreshold"
        case lthrMultiplier = "LTHRMultiplier"
        case lthrLowThreshold = "LTHRLowThreshold"
        case lthrHighThreshold = "LTHRHighThreshold"
        case isDirty = "IsDirty"
        case snippetGUID = "SnippetGUID"
        case intervalRestThreshold = "IntervalRestThreshold"
        case workoutGUID = "WorkoutFileGUID"
        case coachPrompt = "CoachPrompt"
    }

    /// Snippets (reusable interval blocks for the editor palette) live in the
    /// same table with negative ids (-1, -2, ...). Workouts have positive ids.
    public var isSnippet: Bool { (id ?? 0) < 0 }

    public static func blank(memberID: Int) -> WorkoutFile {
        let now = ISO8601DateFormatter().string(from: Date())
        return WorkoutFile(
            id: nil,
            name: "New Workout",
            fileURL: nil,
            fileByteArray: nil,
            fileContents: nil,
            description: nil,
            goals: nil,
            thumbnailURL: nil,
            thumbnailByteArray: nil,
            duration: 3600,
            tss: 0,
            intensityFactor: 0,
            zones: nil,
            createdDate: now,
            lastUpdate: now,
            lastUpdateTicks: 0,
            isFavorite: false,
            sortOrder: 0,
            memberID: memberID,
            isActive: true,
            hasText: false,
            hasVideo: false,
            videoLocation: nil,
            videoInstructionLink: nil,
            videoPreviewLink: nil,
            videoPublisherID: nil,
            ftpMultiplier: 0.5,
            ftpLowThreshold: 0,
            ftpHighThreshold: 1,
            lthrMultiplier: 0.5,
            lthrLowThreshold: 0,
            lthrHighThreshold: 1,
            isDirty: true,
            snippetGUID: nil,
            intervalRestThreshold: nil
        )
    }
}

// Custom Decodable in extension preserves the synthesized memberwise init.
// Every field uses try? so missing or mismatched API JSON keys get a safe default.
// Works identically for GRDB's SQLite row decoder (which provides all present columns).
extension WorkoutFile {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id                    = try? c.decode(Int.self,    forKey: .id)
        name                  = (try? c.decode(String.self, forKey: .name)) ?? ""
        fileURL               = try? c.decode(String.self, forKey: .fileURL)
        fileContents          = try? c.decode(String.self, forKey: .fileContents)
        description           = try? c.decode(String.self, forKey: .description)
        goals                 = try? c.decode(String.self, forKey: .goals)
        thumbnailURL          = try? c.decode(String.self, forKey: .thumbnailURL)
        duration              = (try? c.decode(Double.self, forKey: .duration)) ?? 0
        tss                   = (try? c.decode(Double.self, forKey: .tss)) ?? 0
        intensityFactor       = (try? c.decode(Double.self, forKey: .intensityFactor)) ?? 0
        createdDate           = try? c.decode(String.self, forKey: .createdDate)
        lastUpdate            = try? c.decode(String.self, forKey: .lastUpdate)
        lastUpdateTicks       = (try? c.decode(Double.self, forKey: .lastUpdateTicks)) ?? 0
        isFavorite            = (try? c.decode(Bool.self,   forKey: .isFavorite)) ?? false
        sortOrder             = (try? c.decode(Int.self,    forKey: .sortOrder)) ?? 0
        memberID              = (try? c.decode(Int.self,    forKey: .memberID)) ?? 1
        isActive              = (try? c.decode(Bool.self,   forKey: .isActive)) ?? true
        hasText               = (try? c.decode(Bool.self,   forKey: .hasText)) ?? false
        hasVideo              = (try? c.decode(Bool.self,   forKey: .hasVideo)) ?? false
        videoLocation         = try? c.decode(String.self, forKey: .videoLocation)
        videoInstructionLink  = try? c.decode(String.self, forKey: .videoInstructionLink)
        videoPreviewLink      = try? c.decode(String.self, forKey: .videoPreviewLink)
        videoPublisherID      = try? c.decode(Int.self,    forKey: .videoPublisherID)
        ftpMultiplier         = (try? c.decode(Double.self, forKey: .ftpMultiplier)) ?? 0
        ftpLowThreshold       = (try? c.decode(Double.self, forKey: .ftpLowThreshold)) ?? 0
        ftpHighThreshold      = (try? c.decode(Double.self, forKey: .ftpHighThreshold)) ?? 1
        lthrMultiplier        = (try? c.decode(Double.self, forKey: .lthrMultiplier)) ?? 0
        lthrLowThreshold      = (try? c.decode(Double.self, forKey: .lthrLowThreshold)) ?? 0
        lthrHighThreshold     = (try? c.decode(Double.self, forKey: .lthrHighThreshold)) ?? 1
        isDirty               = (try? c.decode(Bool.self,   forKey: .isDirty)) ?? false
        snippetGUID           = try? c.decode(String.self, forKey: .snippetGUID)
        intervalRestThreshold = try? c.decode(Int.self,    forKey: .intervalRestThreshold)
        workoutGUID           = try? c.decode(String.self, forKey: .workoutGUID)
        coachPrompt           = try? c.decode(String.self, forKey: .coachPrompt)
    }
}

extension WorkoutFile: Hashable {
    // Compare display-relevant fields so SwiftUI re-renders rows when name/badges change.
    // Hash stays on id to keep Set/Dictionary identity stable.
    public static func == (lhs: WorkoutFile, rhs: WorkoutFile) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.isFavorite == rhs.isFavorite
            && lhs.isDirty == rhs.isDirty
            && lhs.tss == rhs.tss
            && lhs.duration == rhs.duration
            && lhs.coachPrompt == rhs.coachPrompt
    }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
