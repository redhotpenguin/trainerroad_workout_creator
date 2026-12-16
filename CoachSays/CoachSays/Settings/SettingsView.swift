import SwiftUI

/// Settings window (Coach Says ▸ Settings…, ⌘,).
struct SettingsView: View {
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    @AppStorage(AppSettings.Key.units) private var units = UnitSystem.imperial

    var body: some View {
        Form {
            Section("Rider") {
                LabeledContent("FTP") {
                    HStack(spacing: 6) {
                        TextField("FTP", value: $ftp, format: .number)
                            .labelsHidden()
                            .frame(width: 70)
                            .multilineTextAlignment(.trailing)
                        Text("W").foregroundStyle(.secondary)
                    }
                }
                Text("Workouts are written in % of FTP; this sets the watts the trainer targets.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Units") {
                Picker("Units", selection: $units) {
                    ForEach(UnitSystem.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize()
    }
}
