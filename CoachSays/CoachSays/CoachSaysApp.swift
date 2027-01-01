import SwiftUI
import WorkoutCore
import Persistence
#if os(macOS)
import TrainerRoadSync
#endif

@main
struct CoachSaysApp: App {
    @State private var workoutStore: WorkoutStore
    @State private var devices: DeviceManager
    @State private var rideStore: RideStore
    @State private var coachAI = CoachAIStore()
    @State private var cloudSync: CloudSyncController
    @Environment(\.scenePhase) private var scenePhase
    private let isTesting: Bool
    #if os(macOS)
    @State private var rideLauncher = RideLauncher()
    #endif
    #if os(macOS)
    @State private var authStore: AuthStore
    @State private var syncService: WorkoutSyncService
    #endif

    init() {
        // Unit tests are hosted by the app; keep them away from real data.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        self.isTesting = isTesting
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
        let deviceManager = DeviceManager()
        if !isTesting { deviceManager.startIfRemembered() }
        _devices = State(initialValue: deviceManager)
        _rideStore = State(initialValue: RideStore(repo: RideRepository(dbQueue: database.dbQueue)))
        let repo = WorkoutRepository(dbQueue: database.dbQueue)
        _workoutStore = State(initialValue: WorkoutStore(repo: repo))
        _cloudSync = State(initialValue: CloudSyncController(repo: SyncRepository(dbQueue: database.dbQueue)))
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
                .environment(devices)
                .environment(syncService)
                .environment(rideLauncher)
                .environment(rideStore)
                .environment(coachAI)
                .environment(cloudSync)
                .focusedValue(\.workoutStore, workoutStore)
                .task { startCloudSync(memberID: authStore.localMemberID) }
                .onChange(of: authStore.localMemberID) { _, id in cloudSync.setMemberID(id) }

        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await cloudSync.syncNow() } }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            AppCommands(authStore: authStore)
        }

        Settings {
            SettingsView()
                .environment(coachAI)
                .environment(cloudSync)
        }

        Window("Ride", id: "ride") {
            RideWindow()
                .environment(coachAI)
                .environment(rideLauncher)
                .environment(devices)
                .environment(rideStore)
        }
        .defaultSize(width: 1280, height: 860)
        .windowResizability(.contentMinSize)

        Window("Rides", id: "rides") {
            RidesView()
                .environment(rideStore)
                .environment(coachAI)
                .environment(devices)
                .environment(rideLauncher)
                .frame(minWidth: 820, minHeight: 520)
        }

        Window("Devices", id: "devices") {
            DevicesView()
                .environment(devices)
                .frame(minWidth: 460, minHeight: 520)
        }
        #else
        WindowGroup {
            TouchRootView()
                .environment(workoutStore)
                .environment(devices)
                .environment(rideStore)
                .environment(coachAI)
                .environment(cloudSync)
                .task { startCloudSync(memberID: 0) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await cloudSync.syncNow() } }
        }
        #endif
    }

    /// iCloud sync; another device's changes reload the lists.
    private func startCloudSync(memberID: Int) {
        guard !isTesting else { return }
        cloudSync.onRemoteChange = { [workoutStore, rideStore] in
            #if os(macOS)
            workoutStore.load(memberID: authStore.localMemberID)
            #else
            workoutStore.load(memberID: nil)
            #endif
            rideStore.reload()
        }
        cloudSync.start(memberID: memberID)
    }
}
