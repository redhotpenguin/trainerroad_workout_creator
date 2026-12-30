#if os(macOS)
import SwiftUI
import Charts
import WorkoutCore
import Persistence
import TrainerRoadSync

struct WorkoutEditorView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(AuthStore.self) private var authStore
    @State private var editingName = false
    @State private var showingZones = false
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    @Environment(DeviceManager.self) private var devices
    @Environment(RideLauncher.self) private var rides
    @Environment(RideStore.self) private var rideStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let workout = store.currentWorkout {
                editorContent(workout: workout)
            } else {
                ContentUnavailableView(
                    "No Workout Selected",
                    systemImage: "figure.outdoor.cycle",
                    description: Text("Select a workout from the list or create a new one.")
                )
            }
        }
    }

    @ViewBuilder
    private func editorContent(workout: WorkoutFile) -> some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(spacing: 12) {
                    TextField("Workout Name", text: Binding(
                        get: { store.currentWorkout?.name ?? "" },
                        set: { store.currentWorkout?.name = $0 }
                    ))
                    .font(.title2.bold())
                    .textFieldStyle(.plain)
                    .frame(maxWidth: 280, alignment: .leading)

                    Button { showingZones.toggle() } label: {
                        Text("Power Zone Definitions")
                            .font(.callout)
                            .foregroundStyle(Color.accentColor)
                            .underline(true, pattern: .dot)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showingZones, arrowEdge: .bottom) {
                        PowerZonesPopover(ftp: ftp)
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Text("FTP")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("", value: $ftp, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 56)
                            .multilineTextAlignment(.trailing)
                        Text("W")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // "Coach says …": the prompt it was built from, or the
                // rider's own words. Empty shows a description of the intervals.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Coach says")
                        .font(.callout.weight(.semibold))
                    TextField(store.currentDetails.map(WorkoutPrompt.describe).flatMap { $0.isEmpty ? nil : $0 }
                                ?? "warmup, then 4x4 @120% FTP",
                              text: Binding(
                                get: { store.currentWorkout?.coachPrompt ?? "" },
                                set: { store.currentWorkout?.coachPrompt = $0 }))
                        .textFieldStyle(.plain)
                        .font(.callout)
                        .onSubmit { store.save() }
                }
                .help("What you'd tell the coach to get this workout. Shown on the ride summary. Leave empty to describe the intervals.")

                // Chart
                WorkoutChartView()
                    .frame(height: 220)

                // Intervals (cue messages are edited inline per interval)
                IntervalEditorView()
            }
            .padding()
        }
        .toolbar {
            ToolbarItem {
                Button {
                    // One ride at a time: bring an unfinished ride forward.
                    if !rides.isRiding {
                        guard let details = store.currentDetails else { return }
                        store.save()
                        let recorder = rideStore.recorder(for: workout, plannedSeconds: WorkoutTimeline(details: details).duration, ftp: ftp)
                        rides.session = RideSession(name: workout.name, details: details, ftp: ftp,
                                                    devices: devices, recorder: recorder,
                                                    prompt: recorder.ride.workoutPrompt,
                                                    workoutDescription: recorder.ride.workoutDescription)
                    }
                    openWindow(id: "ride")
                } label: {
                    Label("Ride", systemImage: "play.fill")
                }
                .help("Ride this workout")
            }
            ToolbarItem {
                Button("Save") { store.save() }
                    .keyboardShortcut("s", modifiers: .command)
            }
            ToolbarItem {
                Button {
                    store.currentWorkout?.isFavorite.toggle()
                    store.save()
                } label: {
                    Image(systemName: workout.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(workout.isFavorite ? .yellow : .secondary)
                }
                .help("Toggle Favorite")
            }
            ToolbarItem {
                Button(role: .destructive) {
                    store.delete(workout)
                } label: {
                    Image(systemName: "trash")
                }
                .help("Delete Workout")
            }
        }
    }
}

// Power zone bands aligned with WorkoutChartView's kPowerZones and
// WorkoutStore.powerZoneName boundaries. Listed as inclusive % ranges.
// Coggan / TrainingPeaks 7-level power training zones.
private let powerZoneRows: [(zone: String, name: String, low: Int, high: Int)] = [
    ("Z1", "Active Recovery",    0,   55),
    ("Z2", "Endurance",          56,  75),
    ("Z3", "Tempo",              76,  90),
    ("Z4", "Lactate Threshold",  91,  105),
    ("Z5", "VO2 Max",            106, 120),
    ("Z6", "Anaerobic Capacity", 121, 150),
    ("Z7", "Neuromuscular",      151, 250),
]

struct PowerZonesPopover: View {
    let ftp: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Power Zones (FTP \(ftp) W)")
                .font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text("Zone").bold()
                    Text("Name").bold()
                    Text("% FTP").bold()
                    Text("Watts").bold()
                }
                .foregroundStyle(.secondary)
                ForEach(powerZoneRows, id: \.zone) { row in
                    GridRow {
                        Text(row.zone)
                        Text(row.name)
                        Text("\(row.low)–\(row.high)%")
                            .monospacedDigit()
                        Text("\(row.low * ftp / 100)–\(row.high * ftp / 100) W")
                            .monospacedDigit()
                    }
                }
            }
            .font(.callout)
        }
        .padding(12)
    }
}

private func powerZonesTooltip(ftp: Int) -> String {
    powerZoneRows.map { row in
        let lowW  = row.low  * ftp / 100
        let highW = row.high * ftp / 100
        return String(format: "%@ %-18@ %3d–%3d%%   %4d–%4d W",
                      row.zone, row.name as NSString,
                      row.low, row.high, lowW, highW)
    }.joined(separator: "\n")
}
#endif
