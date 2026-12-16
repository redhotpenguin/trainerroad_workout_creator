#if os(macOS)
import SwiftUI
import WorkoutCore
import Persistence
import TrainerRoadSync

struct ImportView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(AuthStore.self) private var authStore
    @Binding var isPresented: Bool
    @State private var isImporting = false
    @State private var importedCount: Int?
    @State private var error: String?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)

            Text("Import from TrainerRoad WorkoutCreator")
                .font(.title2.bold())

            Text("A database from TrainerRoad's WorkoutCreator app was found. Would you like to import your workouts?")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 300)

            if let count = importedCount {
                Text("Imported \(count) workout\(count == 1 ? "" : "s").")
                    .foregroundStyle(.green)
            }

            if let error {
                Text("Error: \(error)")
                    .foregroundStyle(.red)
                    .font(.caption)
            }

            HStack(spacing: 12) {
                Button("Skip") {
                    isPresented = false
                }
                .buttonStyle(.bordered)

                Button(importedCount == nil ? "Import" : "Done") {
                    if importedCount != nil {
                        isPresented = false
                    } else {
                        performImport()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isImporting)
            }
        }
        .padding(40)
        .frame(width: 420, height: 280)
    }

    private func performImport() {
        isImporting = true
        error = nil
        Task {
            do {
                let memberID = authStore.localMemberID
                importedCount = try store.importLegacyDatabase(memberID: memberID)
                store.load(memberID: memberID)
            } catch let e {
                error = e.localizedDescription
            }
            isImporting = false
        }
    }
}
#endif
