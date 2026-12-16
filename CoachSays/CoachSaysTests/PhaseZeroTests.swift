import XCTest
import GRDB
@testable import CoachSays

final class SnippetSeederTests: XCTestCase {
    private func bundledTexts() throws -> [String] {
        try allSnippetURLs().map { try String(contentsOf: $0, encoding: .utf8) }
    }

    func testSeedsEveryBundledSnippetWithItsOwnNegativeID() throws {
        let db = try AppDatabase.inMemory()
        let texts = try bundledTexts()
        try SnippetSeeder.seed(dbQueue: db.dbQueue, mrcTexts: texts)
        let snippets = try WorkoutRepository(dbQueue: db.dbQueue).fetchSnippets()
        XCTAssertEqual(snippets.count, texts.count)
        XCTAssertEqual(Set(snippets.compactMap(\.id)).count, texts.count)
        XCTAssertTrue(snippets.allSatisfy { $0.isSnippet && ($0.id ?? 0) < 0 })
        XCTAssertTrue(snippets.allSatisfy { $0.workoutGUID != nil })
    }

    func testSeedingTwiceAddsNothingAndKeepsAnExistingMinusOne() throws {
        let db = try AppDatabase.inMemory()
        let texts = try bundledTexts()
        try SnippetSeeder.seed(dbQueue: db.dbQueue, mrcTexts: Array(texts.prefix(1)))
        try SnippetSeeder.seed(dbQueue: db.dbQueue, mrcTexts: texts)
        try SnippetSeeder.seed(dbQueue: db.dbQueue, mrcTexts: texts)
        let snippets = try WorkoutRepository(dbQueue: db.dbQueue).fetchSnippets()
        XCTAssertEqual(snippets.count, texts.count)
        XCTAssertTrue(snippets.contains { $0.id == -1 })
    }

    func testSnippetsNeverAppearInTheWorkoutList() throws {
        let db = try AppDatabase.inMemory()
        try SnippetSeeder.seed(dbQueue: db.dbQueue, mrcTexts: try bundledTexts())
        let repo = WorkoutRepository(dbQueue: db.dbQueue)
        var w = WorkoutFile.blank(memberID: 0)
        try repo.save(&w)
        XCTAssertEqual(try repo.fetchAll(memberID: 0).map(\.id), [w.id])
        XCTAssertEqual(try repo.fetchDirty().map(\.id), [w.id])
    }
}

final class WorkoutGUIDTests: XCTestCase {
    func testInsertAssignsGUIDAndUpdateFromServerKeepsIt() throws {
        let repo = WorkoutRepository(dbQueue: try AppDatabase.inMemory().dbQueue)
        var w = WorkoutFile.blank(memberID: 0)
        try repo.save(&w)
        let guid = try XCTUnwrap(w.workoutGUID)

        // A record decoded from TrainerRoad has no GUID.
        var fromServer = w
        fromServer.workoutGUID = nil
        fromServer.name = "Renamed on server"
        try repo.save(&fromServer)
        XCTAssertEqual(try repo.fetch(id: w.id!)?.workoutGUID, guid)
        XCTAssertEqual(try repo.fetch(id: w.id!)?.name, "Renamed on server")
    }

    func testV7BackfillsMissingGUIDs() throws {
        let dbQueue = try DatabaseQueue()
        var migrator = AppDatabase.migrator
        try migrator.migrate(dbQueue, upTo: V6_ClearDirtyOnInactive.identifier)
        try dbQueue.write { db in
            for id in [5, 6, -1] {
                try db.execute(sql: "INSERT INTO workoutFile (WorkoutFileID, Name, MemberID) VALUES (?, 'W', 3)",
                               arguments: [id])
            }
        }
        migrator = AppDatabase.migrator
        try migrator.migrate(dbQueue)
        let rows = try dbQueue.read { db in
            try Row.fetchAll(db, sql: "SELECT WorkoutFileID, WorkoutFileGUID, MemberID FROM workoutFile")
        }
        let guids = rows.compactMap { $0["WorkoutFileGUID"] as String? }
        XCTAssertEqual(Set(guids).count, 3)
        let snippetMember = rows.first { ($0["WorkoutFileID"] as Int) == -1 }?["MemberID"] as Int?
        XCTAssertEqual(snippetMember, 0)
    }
}

final class LegacyAppMigrationTests: XCTestCase {
    func testCopiesDataFolderAndSelectedDefaultsOnce() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let old = tmp.appendingPathComponent(LegacyAppMigration.legacyFolderName)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("db".utf8).write(to: old.appendingPathComponent("workouts.sqlite"))
        defer { try? FileManager.default.removeItem(at: tmp) }

        let suite = "coachsays.tests.\(UUID().uuidString)"
        let legacySuite = suite + ".legacy"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let legacy = try XCTUnwrap(UserDefaults(suiteName: legacySuite))
        defer { defaults.removePersistentDomain(forName: suite); legacy.removePersistentDomain(forName: legacySuite) }
        legacy.set(233, forKey: "userFTP")
        legacy.set(true, forKey: "trainerRoadLoginSaved")

        LegacyAppMigration.runIfNeeded(defaults: defaults, legacyDefaults: legacy, appSupport: tmp)

        let copied = tmp.appendingPathComponent(LegacyAppMigration.folderName).appendingPathComponent("workouts.sqlite")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copied.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path), "old folder kept as backup")
        XCTAssertEqual(defaults.integer(forKey: "userFTP"), 233)
        XCTAssertNil(defaults.object(forKey: "trainerRoadLoginSaved"))

        legacy.set(300, forKey: "userFTP")
        defaults.removeObject(forKey: "userFTP")
        LegacyAppMigration.runIfNeeded(defaults: defaults, legacyDefaults: legacy, appSupport: tmp)
        XCTAssertNil(defaults.object(forKey: "userFTP"), "runs only once")
    }
}

final class UnitSystemTests: XCTestCase {
    func testImperialAndMetricConversions() {
        XCTAssertEqual(UnitSystem.imperial.speed(metersPerSecond: 10).value, 22.369, accuracy: 0.001)
        XCTAssertEqual(UnitSystem.metric.speed(metersPerSecond: 10).value, 36, accuracy: 0.001)
        XCTAssertEqual(UnitSystem.imperial.distance(meters: 1609.344).value, 1, accuracy: 1e-9)
        XCTAssertEqual(UnitSystem.imperial.weight(kilograms: 1).value, 2.20462, accuracy: 1e-5)
        XCTAssertEqual(UnitSystem.imperial.temperature(celsius: 100).value, 212, accuracy: 1e-9)
        XCTAssertEqual(UnitSystem.imperial.elevation(meters: 0.3048).value, 1, accuracy: 1e-9)
    }
}
