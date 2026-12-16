#if os(iOS)
import SwiftUI
import WorkoutCore

/// iPad and iPhone: Library, Ride, Rides and Settings tabs. The workout
/// editor is Mac-only; workouts arrive by file import (and, later, iCloud).
struct TouchRootView: View {
    var body: some View {
        TabView {
            Tab("Library", systemImage: "list.bullet.rectangle") {
                LibraryView()
            }
            Tab("Ride", systemImage: "bicycle") {
                ComingSoonView(title: "Ride",
                               message: "Connecting to your KICKR Bike and riding a workout arrive in the next phases.")
            }
            Tab("Rides", systemImage: "clock.arrow.circlepath") {
                ComingSoonView(title: "Rides",
                               message: "Your completed rides will show up here.")
            }
            Tab("Settings", systemImage: "gearshape") {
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
