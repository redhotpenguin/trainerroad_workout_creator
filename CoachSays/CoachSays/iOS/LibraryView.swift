#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import WorkoutCore

/// Read-only workout list with a preview. On iPhone the split view collapses
/// to a stack.
struct LibraryView: View {
    @Environment(WorkoutStore.self) private var store
    @State private var selection: Int?
    @State private var importing = false
    @State private var ride: RideSession?
    @State private var showCoachSays = false
    @Environment(DeviceManager.self) private var devices
    @Environment(RideStore.self) private var rideStore
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP

    private static let importTypes: [UTType] = ["mrc", "zwo"].compactMap {
        UTType(filenameExtension: $0)
    }

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            List(store.workoutList, selection: $selection) { workout in
                WorkoutRow(workout: workout)
                    .tag(workout.id ?? Int.min)
            }
            .overlay {
                if store.workoutList.isEmpty {
                    ContentUnavailableView {
                        Label("No Workouts", systemImage: "list.bullet.rectangle")
                    } description: {
                        Text("Import .mrc or .zwo files from Files.")
                    } actions: {
                        Button("Import…") { importing = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showCoachSays = true } label: {
                        CoachSaysIcon(size: 30)
                    }
                    .buttonStyle(.plain)
                    .help("Coach Says: build a workout from a sentence")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { importing = true } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                }
            }
            .sheet(isPresented: $showCoachSays, onDismiss: { selection = store.currentWorkout?.id }) {
                CoachSaysSheet()
            }
        } detail: {
            if store.currentWorkout != nil, selection != nil {
                WorkoutPreviewView(onRide: { startRide() })
            } else {
                ContentUnavailableView("Choose a Workout", systemImage: "bicycle")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.importTypes,
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls { store.importFile(at: url, memberID: 0) }
            selection = store.currentWorkout?.id
        }
        .onChange(of: selection) { _, id in
            if let id, let w = store.workoutList.first(where: { $0.id == id }) { store.select(w) }
        }
        .fullScreenCover(item: $ride) { session in
            RideView(session: session) { ride = nil }
        }
        .task {
            store.load(memberID: nil)
            #if DEBUG
            // Screenshots/UI review: `-selectFirstWorkout YES` opens the first
            // workout; `-rideDemoAt <seconds>` then opens the ride screen that
            // far into it (simulated).
            let defaults = UserDefaults.standard
            // `-selectWorkoutNamed <name>` picks that workout instead of the first.
            let named = defaults.string(forKey: "selectWorkoutNamed")
            if defaults.bool(forKey: "selectFirstWorkout") || named != nil,
               let first = store.workoutList.first(where: { named == nil || $0.name == named }) {
                selection = first.id
                store.select(first)
                let t = defaults.integer(forKey: "rideDemoAt")
                if t > 0 {
                    // `-rideDemoSave YES`: save the simulated ride and close it.
                    let save = defaults.bool(forKey: "rideDemoSave")
                    startRide(recording: save)
                    ride?.advance(to: t)
                    if save { ride?.end(); ride = nil }
                    else if defaults.bool(forKey: "rideDemoSummary") { ride?.end() }   // summary screen
                    else if defaults.bool(forKey: "rideDemoRiding") { ride?.start() }
                }
            }
            #endif
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { store.lastError != nil },
                                    set: { if !$0 { store.lastError = nil } }),
               presenting: store.lastError) { _ in
            Button("OK") { store.lastError = nil }
        } message: { Text($0) }
    }
}

extension LibraryView {
    /// Screenshot demos pass `recording: false` so they don't save rides.
    private func startRide(recording: Bool = true) {
        ride = RideSession.forCurrentWorkout(store: store, rideStore: rideStore, devices: devices,
                                             ftp: ftp, recording: recording)
    }
}

extension RideSession {
    /// A ride of the store's current workout, recorded unless `recording` is false.
    static func forCurrentWorkout(store: WorkoutStore, rideStore: RideStore, devices: DeviceManager,
                                  ftp: Int, recording: Bool = true) -> RideSession? {
        guard let workout = store.currentWorkout, let details = store.currentDetails else { return nil }
        let recorder = recording
            ? rideStore.recorder(for: workout, plannedSeconds: WorkoutTimeline(details: details).duration, ftp: ftp)
            : nil
        return RideSession(name: workout.name, details: details, ftp: ftp, devices: devices, recorder: recorder,
                           prompt: WorkoutStore.coachPrompt(for: workout, details: details),
                           workoutDescription: workout.description.map(WorkoutPrompt.plainText(fromHTML:)))
    }
}

/// Chart, stats and the interval list with cues for the selected workout.
struct WorkoutPreviewView: View {
    @Environment(WorkoutStore.self) private var store
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    var onRide: () -> Void

    var body: some View {
        if let workout = store.currentWorkout {
            List {
                Section {
                    WorkoutChartView(showsPointLabels: false)
                        .frame(height: 300)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    if let prompt = WorkoutStore.coachPrompt(for: workout, details: store.currentDetails) {
                        Text(WorkoutPrompt.coachSays(prompt)).font(.callout.weight(.medium))
                    }
                    if let text = workout.description.map(WorkoutPrompt.plainText(fromHTML:)), !text.isEmpty {
                        Text(text).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Section("Intervals") {
                    ForEach(store.currentDetails?.intervals ?? []) { interval in
                        IntervalPreviewRow(interval: interval, ftp: ftp)
                    }
                }
            }
            .navigationTitle(workout.name)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button(action: onRide) {
                    Label("Ride This Workout", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Color.brandBlack)
                }
                .buttonStyle(.borderedProminent)
                .tint(.brandYellow)
                .controlSize(.large)
                .disabled(store.currentDetails?.intervals.isEmpty ?? true)
                .padding()
                .background(.bar)
            }
        }
    }
}


private struct IntervalPreviewRow: View {
    let interval: WorkoutInterval
    let ftp: Int

    private func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(interval.name.isEmpty ? PowerZones.name(forPercent: interval.power) : interval.name)
                    .font(.body.weight(.medium))
                Spacer()
                Text("\(Int(interval.power))% · \(Int(interval.power) * ftp / 100) W")
                    .monospacedDigit()
            }
            Text("\(clock(interval.startSeconds)) – \(clock(interval.endSeconds))")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            ForEach(interval.cues) { cue in
                Label(cue.text, systemImage: "text.bubble")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
#endif
