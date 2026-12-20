#if os(macOS)
import SwiftUI
import WorkoutCore
import Persistence
import TrainerRoadSync

struct AppCommands: Commands {
    @FocusedValue(\.workoutStore) var workoutStore: WorkoutStore?
    let authStore: AuthStore
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("Rides") { openWindow(id: "rides") }
                .keyboardShortcut("r", modifiers: [.command, .option])
            Button("Devices") { openWindow(id: "devices") }
                .keyboardShortcut("d", modifiers: [.command, .option])
        }

        CommandGroup(after: .appSettings) {
            if authStore.isSyncAvailable {
                Button("Sign Out of TrainerRoad") { authStore.logout() }
            } else {
                Button("Sign In to TrainerRoad…") { authStore.showSignIn = true }
            }
        }

        CommandGroup(after: .saveItem) {
            Button("Export as .mrc…") {
                if let store = workoutStore { WorkoutExportActions.exportCurrentMRC(store) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(workoutStore?.currentWorkout == nil)

            Button("Export All Workouts…") {
                if let store = workoutStore { WorkoutExportActions.exportAll(store) }
            }
            .keyboardShortcut("e", modifiers: [.command, .option])
            .disabled(workoutStore?.workoutList.isEmpty ?? true)

            #if DEBUG
            Button("Dump All Workouts (Debug)") {
                if let store = workoutStore { WorkoutExportActions.dumpAll(store) }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            #endif
        }
    }

}

private struct WorkoutStoreKey: FocusedValueKey {
    typealias Value = WorkoutStore
}

extension FocusedValues {
    var workoutStore: WorkoutStore? {
        get { self[WorkoutStoreKey.self] }
        set { self[WorkoutStoreKey.self] = newValue }
    }
}
#endif
