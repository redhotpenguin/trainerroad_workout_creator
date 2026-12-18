#if os(macOS)
import SwiftUI

/// The ride in progress on the Mac. The editor starts one and opens the
/// Ride window, which shows it; one ride at a time.
@Observable @MainActor
final class RideLauncher {
    var session: RideSession?

    var isRiding: Bool { session.map { $0.state != .finished } ?? false }
}

/// The Ride window: resizable, can go full screen. Closing it ends the
/// ride and hands the trainer back.
struct RideWindow: View {
    @Environment(RideLauncher.self) private var launcher
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let session = launcher.session {
                RideView(session: session) {
                    launcher.session = nil
                    dismissWindow(id: "ride")
                }
            } else {
                ContentUnavailableView("No ride", systemImage: "bicycle",
                                       description: Text("Open a workout and click Ride."))
            }
        }
        .frame(minWidth: 820, minHeight: 600)
        .onDisappear {
            launcher.session?.end()
            launcher.session = nil
        }
    }
}
#endif
