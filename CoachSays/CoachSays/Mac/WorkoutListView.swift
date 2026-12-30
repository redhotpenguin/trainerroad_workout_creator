#if os(macOS)
import SwiftUI
import WorkoutCore
import Persistence
import TrainerRoadSync

struct WorkoutListView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(WorkoutSyncService.self) private var syncService
    @Environment(AuthStore.self) private var authStore
    @State private var searchText = ""
    @State private var showFavoritesOnly = false
    @State private var showCoachSays = false

    private var filteredWorkouts: [WorkoutFile] {
        var list = store.workoutList
        if showFavoritesOnly { list = list.filter { $0.isFavorite } }
        if !searchText.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        return list
    }

    var body: some View {
        @Bindable var store = store
        List(filteredWorkouts, selection: $store.selectedWorkoutID) { workout in
            WorkoutRow(workout: workout)
                // Tag must be the selection's non-optional `Int`; an `Int?`
                // tag never matches, so clicks wouldn't select the row.
                // Listed workouts are always saved, so `id` is non-nil.
                .tag(workout.id ?? Int.min)
                .swipeActions(edge: .trailing) {
                    Button {
                        store.duplicate(workout)
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    .tint(.accentColor)
                    Button(role: .destructive) {
                        store.delete(workout)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button {
                        store.duplicate(workout)
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    Button(role: .destructive) {
                        store.delete(workout)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
        }
        .searchable(text: $searchText, prompt: "Search workouts")
        .toolbar {
            ToolbarItem {
                Button {
                    store.newWorkout(memberID: authStore.localMemberID)
                } label: {
                    Image(systemName: "plus")
                }
                .help("New Workout")
            }
            ToolbarItem {
                Button {
                    showCoachSays = true
                } label: {
                    CoachSaysIcon(size: 22)
                }
                .help("Coach Says: build a workout from a sentence")
            }
            ToolbarItem {
                Toggle(isOn: $showFavoritesOnly) {
                    Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                }
                .help("Favorites only")
            }
            ToolbarItem {
                if authStore.isSyncAvailable {
                    Button {
                        Task {
                            // Not connected yet: connecting (keychain read happens
                            // here) triggers the sync from ContentView.onChange.
                            guard let client = authStore.makeClient() else {
                                await authStore.connectWithSavedLogin()
                                return
                            }
                            await syncService.sync(client: client, userMemberID: authStore.localMemberID)
                            store.load(memberID: authStore.localMemberID)
                        }
                    } label: {
                        Image(systemName: syncService.isSyncing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    }
                    .disabled(syncService.isSyncing || authStore.isLoggingIn)
                    .help("Sync with TrainerRoad")
                } else {
                    Button {
                        authStore.showSignIn = true
                    } label: {
                        Image(systemName: "person.crop.circle.badge.plus")
                    }
                    .help("Sign in to TrainerRoad to sync (optional)")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Sync status only matters while connected to TrainerRoad.
            if authStore.isSignedIn {
                syncStatusBar
            }
        }
        .sheet(isPresented: $showCoachSays) {
            CoachSaysSheet(memberID: authStore.localMemberID)
        }
        .onChange(of: store.selectedWorkoutID) { _, id in
            guard let id,
                  let workout = store.workoutList.first(where: { $0.id == id })
            else { return }
            store.select(workout)
        }
    }

    private var syncStatusBar: some View {
        HStack {
            if syncService.isSyncing {
                ProgressView(value: syncService.progress)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: .infinity)
                Text("Syncing…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if let date = syncService.lastSyncDate {
                Text("Last sync: \(date.formatted(.relative(presentation: .named)))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}
#endif
