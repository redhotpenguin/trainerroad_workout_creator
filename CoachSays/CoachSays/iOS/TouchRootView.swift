#if os(iOS)
import SwiftUI
import WorkoutCore

/// iPad and iPhone: Library, Ride, Rides and Settings tabs. The workout
/// editor is Mac-only; workouts arrive by iCloud, Coach Says or file import.
struct TouchRootView: View {
    enum Section: Hashable { case library, ride, rides, settings }
    /// Debug: `-showRides YES` opens on the Rides tab.
    @State private var section: Section = UserDefaults.standard.bool(forKey: "showRides") ? .rides : .library

    var body: some View {
        TabView(selection: $section) {
            Tab("Library", systemImage: "list.bullet.rectangle", value: .library) {
                LibraryView()
            }
            Tab("Ride", systemImage: "bicycle", value: .ride) {
                RideTabView()
            }
            Tab("Rides", systemImage: "clock.arrow.circlepath", value: .rides) {
                RidesView()
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                NavigationStack { SettingsView() }
            }
        }
    }
}

/// Pick a workout and ride it: one tap opens the ride screen. Shows which
/// trainer and heart-rate sensor are live (else the ride is simulated).
private struct RideTabView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(RideStore.self) private var rideStore
    @Environment(DeviceManager.self) private var devices
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    @State private var ride: RideSession?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("FTP", value: "\(ftp) W")
                    NavigationLink("Devices") { DevicesView() }
                } footer: {
                    Text("With no trainer connected the ride runs on a simulated trainer.")
                }
                Section("Workouts") {
                    ForEach(store.workoutList) { workout in
                        Button { ride(workout) } label: {
                            HStack {
                                WorkoutRow(workout: workout)
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .overlay {
                if store.workoutList.isEmpty {
                    ContentUnavailableView("No Workouts", systemImage: "bicycle",
                                           description: Text("Add one in Library first."))
                }
            }
            .navigationTitle("Ride")
        }
        .fullScreenCover(item: $ride) { session in
            RideView(session: session) { ride = nil }
        }
    }

    private func ride(_ workout: WorkoutFile) {
        store.select(workout)
        ride = RideSession.forCurrentWorkout(store: store, rideStore: rideStore, devices: devices, ftp: ftp)
    }
}
#endif
