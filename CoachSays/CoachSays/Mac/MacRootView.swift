#if os(macOS)
import SwiftUI
import WorkoutCore
import Persistence
import TrainerRoadSync

struct MacRootView: View {
    @Environment(AuthStore.self) private var authStore
    @Environment(WorkoutStore.self) private var workoutStore
    @Environment(WorkoutSyncService.self) private var syncService

    @State private var showImport = false

    var body: some View {
        @Bindable var authStore = authStore
        NavigationSplitView {
            WorkoutListView()
        } detail: {
            WorkoutEditorView()
        }
        .frame(minWidth: 900, minHeight: 600)
        .sheet(isPresented: $showImport) {
            ImportView(isPresented: $showImport)
                .environment(workoutStore)
                .environment(authStore)
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { workoutStore.lastError != nil },
                set: { if !$0 { workoutStore.lastError = nil } }
            ),
            presenting: workoutStore.lastError
        ) { _ in
            Button("OK") { workoutStore.lastError = nil }
        } message: { Text($0) }
        .sheet(isPresented: $authStore.showSignIn) {
            LoginView()
                .environment(authStore)
        }
        .task {
            // Local only at launch. TrainerRoad (and the keychain) is touched
            // only when the user syncs or signs in; connecting triggers a
            // sync via onChange below.
            workoutStore.load(memberID: authStore.localMemberID)
            if LegacyImporter.hasLegacyDatabase && workoutStore.workoutList.isEmpty {
                showImport = true
            }
        }
        .onChange(of: authStore.currentMember) { _, member in
            guard member != nil else { return }
            Task { await syncAndLoad() }
        }
    }

    private func syncAndLoad() async {
        // Signing in may have changed the local owner ID; show its workouts now.
        workoutStore.load(memberID: authStore.localMemberID)
        guard let client = authStore.makeClient() else { return }
        await syncService.sync(client: client, userMemberID: authStore.localMemberID)
        workoutStore.load(memberID: authStore.localMemberID)
    }
}
#endif
