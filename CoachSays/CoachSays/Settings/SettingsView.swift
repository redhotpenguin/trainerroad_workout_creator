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
    @AppStorage(AppSettings.Key.thresholdHeartRate) private var thresholdHR = 0
    @AppStorage(AppSettings.Key.fanMinimum) private var fanMinimum = FanAuto.Settings.standard.minimum
    @AppStorage(AppSettings.Key.fanFullPower) private var fanFullPower = FanAuto.Settings.standard.fullPowerPercent
    @AppStorage(AppSettings.Key.fanHeartRateLow) private var fanHRLow = FanAuto.Settings.standard.heartRateLow
    @AppStorage(AppSettings.Key.fanHeartRateHigh) private var fanHRHigh = FanAuto.Settings.standard.heartRateHigh
    @Environment(CoachAIStore.self) private var coachAI
    @Environment(CloudSyncController.self) private var cloudSync
    @State private var newKey = ""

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
                LabeledContent("Threshold heart rate") {
                    HStack(spacing: 4) {
                        TextField("Not set", value: Binding<Int?>(
                            get: { thresholdHR > 0 ? thresholdHR : nil },
                            set: { thresholdHR = min(max($0 ?? 0, 0), 230) }), format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                        Text("bpm").foregroundStyle(.secondary)
                    }
                }
                Text("Your lactate-threshold heart rate: roughly your average heart rate over a hard, steady 20–30 minute effort. It sets the heart-rate zones on the ride summary; leave it empty to hide them.")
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
            Section("iCloud") {
                LabeledContent("Sync") {
                    HStack {
                        if cloudSync.isSyncing { ProgressView().controlSize(.small) }
                        Button("Sync Now") { Task { await cloudSync.syncNow() } }
                            .disabled(cloudSync.isSyncing)
                    }
                }
                Text(cloudSync.statusText).font(.caption).foregroundStyle(.secondary)
                Text("Workouts, finished rides and these settings sync through your iCloud account to Coach Says on your other Macs, iPads and iPhones.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            coachAISection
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

    /// Anthropic API key for "Coach says …" workouts.
    private var coachAISection: some View {
        Section("Coach AI") {
            if coachAI.hasKey {
                LabeledContent("Anthropic API key", value: "Saved")
                HStack {
                    Button("Test Key") { Task { await coachAI.testKey() } }
                        .disabled(coachAI.isTesting)
                    if coachAI.isTesting { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Remove Key", role: .destructive) { coachAI.removeKey() }
                }
                #if os(iOS)
                .buttonStyle(.borderless)
                #endif
            } else {
                SecureField("Anthropic API key", text: $newKey, prompt: Text("sk-ant-…"))
                    .textContentType(.password)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
                    .onSubmit(saveKey)
                Button("Save Key", action: saveKey)
                    .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let status = coachAI.keyStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Text("With a key, \"Coach says …\" turns a sentence such as \"warmup, then 4x4 @120% FTP\" into a workout, using Claude. Your request and FTP go to Anthropic only when you ask for a workout. The key is kept in your Keychain (and iCloud Keychain). Get one at console.anthropic.com.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func saveKey() {
        coachAI.saveKey(newKey)
        newKey = ""
        if coachAI.hasKey { Task { await coachAI.testKey() } }
    }
}
