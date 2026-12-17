import WorkoutCore
import SwiftUI

/// Settings window (Coach Says ▸ Settings…, ⌘,).
struct SettingsView: View {
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    @AppStorage(AppSettings.Key.units) private var units = UnitSystem.imperial
    @AppStorage("rideAutoPause") private var autoPause = true
    @AppStorage("rideEncouragement") private var encouragement = true
    @AppStorage(AppSettings.Key.wPrime) private var wPrime = AppSettings.defaultWPrime

    var body: some View {
        Form {
            #if os(iOS)
            Section {
                NavigationLink {
                    DevicesView()
                } label: {
                    Label("Devices", systemImage: "antenna.radiowaves.left.and.right")
                }
            }
            #endif
            Section("Rider") {
                LabeledContent("FTP") {
                    HStack(spacing: 6) {
                        TextField("FTP", value: $ftp, format: .number)
                            .labelsHidden()
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .frame(width: 70)
                            .multilineTextAlignment(.trailing)
                        Text("W").foregroundStyle(.secondary)
                    }
                }
                Text("Workouts are written in % of FTP; this sets the watts the trainer targets.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Riding") {
                Toggle("Auto-pause when I stop pedaling", isOn: $autoPause)
                Toggle("Encourage me when I start to fade", isOn: $encouragement)
                Text("Fading is a guess from cadence sagging during hard intervals while the trainer holds your power.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper("W′: \(wPrime / 1000) kJ", value: $wPrime, in: 5_000...50_000, step: 1_000)
                Text("W′ is the work you can do above FTP before you're spent. 20 kJ suits most trained riders.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Units") {
                Picker("Units", selection: $units) {
                    ForEach(UnitSystem.allCases) { Text($0.label).tag($0) }
                }
                #if os(macOS)
                .pickerStyle(.radioGroup)
                #else
                .pickerStyle(.inline)
                #endif
                .labelsHidden()
            }
        }
        .formStyle(.grouped)
        #if os(macOS)
        .frame(width: 420)
        .fixedSize()
        #else
        .navigationTitle("Settings")
        #endif
    }
}
