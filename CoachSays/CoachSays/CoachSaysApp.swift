import SwiftUI

@main
struct CoachSaysApp: App {
    @State private var authStore: AuthStore
    @State private var workoutStore: WorkoutStore
    @State private var syncService: WorkoutSyncService

    init() {
        // Must run before any store touches the database or UserDefaults.
        // Unit tests are hosted by the app; keep them away from real data.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isTesting {
            LegacyAppMigration.runIfNeeded()
            AppSettings.seedDefaults()
        }
        let database: AppDatabase
        do {
            database = try isTesting ? AppDatabase.inMemory() : AppDatabase.onDisk()
        } catch {
            fatalError("Could not open the workout database: \(error)")
        }
        let repo = WorkoutRepository(dbQueue: database.dbQueue)
        _authStore = State(initialValue: AuthStore(repo: repo))
        _workoutStore = State(initialValue: WorkoutStore(repo: repo))
        _syncService = State(initialValue: WorkoutSyncService(repo: repo))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(authStore)
                .environment(workoutStore)
                .environment(syncService)
                .focusedValue(\.workoutStore, workoutStore)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            AppCommands(authStore: authStore)
        }

        Settings {
            SettingsView()
        }
    }
}
