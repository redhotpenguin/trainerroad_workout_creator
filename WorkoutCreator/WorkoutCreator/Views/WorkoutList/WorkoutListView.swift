import SwiftUI

struct WorkoutListView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(WorkoutSyncService.self) private var syncService
    @Environment(AuthStore.self) private var authStore
    @State private var searchText = ""
    @State private var showFavoritesOnly = false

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
                    .tint(.blue)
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
                    if let member = authStore.currentMember {
                        store.newWorkout(memberID: member.memberID)
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .help("New Workout")
            }
            ToolbarItem {
                Toggle(isOn: $showFavoritesOnly) {
                    Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                }
                .help("Favorites only")
            }
            ToolbarItem {
                Button {
                    Task {
                        // Offline: try the saved credentials again first.
                        await authStore.reconnect()
                        guard let member = authStore.currentMember,
                              let client = authStore.makeClient() else { return }
                        await syncService.sync(client: client, userMemberID: member.memberID)
                        store.load(memberID: member.memberID)
                    }
                } label: {
                    Image(systemName: syncService.isSyncing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                }
                .disabled(syncService.isSyncing)
                .help(authStore.isOffline ? "Offline — try reconnecting to TrainerRoad" : "Sync now")
            }
        }
        .safeAreaInset(edge: .bottom) {
            syncStatusBar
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
            if authStore.isOffline {
                Label("Offline — local workouts only", systemImage: "icloud.slash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else if syncService.isSyncing {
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
