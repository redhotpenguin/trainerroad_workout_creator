import SwiftUI
import WorkoutCore
import Persistence
#if os(macOS)
import TrainerRoadSync
#endif

@main
struct CoachSaysApp: App {
    @State private var workoutStore: WorkoutStore
    #if os(macOS)
    @State private var authStore: AuthStore
    @State private var syncService: WorkoutSyncService
    #endif

    init() {
        // Unit tests are hosted by the app; keep them away from real data.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        if !isTesting {
            #if os(macOS)
            LegacyAppMigration.runIfNeeded()
            #endif
            AppSettings.seedDefaults()
        }
        let database: AppDatabase
        do {
            database = try isTesting ? AppDatabase.inMemory() : AppDatabase.onDisk()
        } catch {
            fatalError("Could not open the workout database: \(error)")
        }
        let repo = WorkoutRepository(dbQueue: database.dbQueue)
        _workoutStore = State(initialValue: WorkoutStore(repo: repo))
        #if os(macOS)
        _authStore = State(initialValue: AuthStore(repo: repo))
        _syncService = State(initialValue: WorkoutSyncService(repo: repo))
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        WindowGroup {
            MacRootView()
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
        #else
        WindowGroup {
            TouchRootView()
                .environment(workoutStore)
        }
        #endif
    }
}
