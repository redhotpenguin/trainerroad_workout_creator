import Foundation
import WorkoutCore
import GRDB

/// Installs the bundled default snippets (Resources/DefaultSnippets/*.mrc).
///
/// Snippets are stored in `workoutFile` with negative ids (-1, -2, ...).
/// Runs on every launch and adds any bundled snippet whose name is not
/// already present, so new defaults appear and nothing is duplicated.
public enum SnippetSeeder {
    public static func seedIfNeeded(dbQueue: DatabaseQueue, bundle: Bundle = .main) throws {
        // Resources/DefaultSnippets is a synced folder, so its .mrc files are
        // copied flat into the bundle's Resources; they are the only .mrc files.
        let urls = (bundle.urls(forResourcesWithExtension: "mrc", subdirectory: nil) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try seed(dbQueue: dbQueue, mrcTexts: urls.compactMap { try? String(contentsOf: $0, encoding: .utf8) })
    }

    public static func seed(dbQueue: DatabaseQueue, mrcTexts: [String]) throws {
        try dbQueue.write { db in
            let existing = Set(try String.fetchAll(
                db, sql: "SELECT Name FROM workoutFile WHERE WorkoutFileID < 0"))
            var nextID = min(try Int.fetchOne(db, sql: "SELECT MIN(WorkoutFileID) FROM workoutFile") ?? 0, 0) - 1
            var sortOrder = try Int.fetchOne(
                db, sql: "SELECT COUNT(*) FROM workoutFile WHERE WorkoutFileID < 0") ?? 0

            for text in mrcTexts {
                guard let parsed = try? MRCParser.parse(text), !existing.contains(parsed.name) else { continue }
                var snippet = WorkoutFile.blank(memberID: 0)
                snippet.id = nextID
                snippet.name = parsed.name
                snippet.fileContents = text
                snippet.duration = (parsed.details.workoutPoints.last?.minutes ?? 0) * 60
                snippet.tss = parsed.tss
                snippet.intensityFactor = parsed.intensityFactor
                snippet.ftpMultiplier = parsed.intensityFactor
                snippet.lthrMultiplier = 0
                snippet.sortOrder = sortOrder
                snippet.hasText = parsed.details.intervals.contains { !$0.cues.isEmpty }
                snippet.isDirty = false
                snippet.snippetGUID = UUID().uuidString
                snippet.workoutGUID = UUID().uuidString
                try snippet.insert(db)
                nextID -= 1
                sortOrder += 1
            }
        }
    }
}
