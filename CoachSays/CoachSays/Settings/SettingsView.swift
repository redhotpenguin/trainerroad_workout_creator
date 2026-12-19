import WorkoutCore
import SwiftUI

/// Settings window (Coach Says ▸ Settings…, ⌘,).
struct SettingsView: View {
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    @AppStorage(AppSettings.Key.units) private var units = UnitSystem.imperial
    @AppStorage("rideAutoPause") private var autoPause = true
    @AppStorage("rideEncouragement") private var encouragement = true
    @AppStorage("rideZone2Guard") private var zone2Guard = true
    @AppStorage(AppSettings.Key.wPrime) private var wPrime = AppSettings.defaultWPrime
    @AppStorage(AppSettings.Key.fanMinimum) private var fanMinimum = FanAuto.Settings.standard.minimum
    @AppStorage(AppSettings.Key.fanFullPower) private var fanFullPower = FanAuto.Settings.standard.fullPowerPercent
    @AppStorage(AppSettings.Key.fanHeartRateLow) private var fanHRLow = FanAuto.Settings.standard.heartRateLow
    @AppStorage(AppSettings.Key.fanHeartRateHigh) private var fanHRHigh = FanAuto.Settings.standard.heartRateHigh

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
                Toggle("Zone 2 guard (chest strap)", isOn: $zone2Guard)
                Text("With a chest strap such as a Polar H10, Coach Says tracks DFA α1 and tells you when an easy interval drifts above your aerobic threshold.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper("W′: \(wPrime / 1000) kJ", value: $wPrime, in: 5_000...50_000, step: 1_000)
                Text("W′ is the work you can do above FTP before you're spent. 20 kJ suits most trained riders.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Fan") {
                Stepper("Lowest speed: \(fanMinimum)%", value: $fanMinimum, in: 0...60, step: 5)
                Stepper("Full speed at \(fanFullPower)% of FTP (\(ftp * fanFullPower / 100) W)",
                        value: $fanFullPower, in: 60...150, step: 5)
                Stepper("Heart rate: rises from \(fanHRLow) bpm", value: $fanHRLow, in: 60...(fanHRHigh - 5), step: 5)
                Stepper("Heart rate: full speed at \(fanHRHigh) bpm", value: $fanHRHigh, in: (fanHRLow + 5)...210, step: 5)
                Text("For the fan's Power, Heart Rate and Effort modes during a ride. Power rises from half your FTP; Effort uses whichever of power and heart rate asks for more air.")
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
