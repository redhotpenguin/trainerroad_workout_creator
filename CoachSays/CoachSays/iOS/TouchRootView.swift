#if os(iOS)
import SwiftUI
import WorkoutCore

/// iPad and iPhone: Library, Ride, Rides and Settings tabs. The workout
/// editor is Mac-only; workouts arrive by file import (and, later, iCloud).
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
                ComingSoonView(title: "Ride",
                               message: "Connecting to your KICKR Bike and riding a workout arrive in the next phases.")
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

private struct ComingSoonView: View {
    let title: String
    let message: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hourglass", description: Text(message))
                .navigationTitle(title)
        }
    }
}
#endif
