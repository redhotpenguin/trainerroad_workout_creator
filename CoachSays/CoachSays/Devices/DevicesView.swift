import SwiftUI
import TrainerKit

/// Pick the trainer and heart-rate sensor, see live numbers, and (for
/// debugging) the raw notifications.
struct DevicesView: View {
    @Environment(DeviceManager.self) private var devices
    @State private var showLog = false

    var body: some View {
        Form {
            Section {
                LiveNumbers()
            } footer: {
                if devices.hasBeatToBeat {
                    Text("Beat-to-beat (RR) data: yes. DFA α1 is available during rides.")
                } else if devices.heartRateState.isConnected {
                    Text("Beat-to-beat (RR) data: no. DFA α1 needs a chest strap such as a Polar H10.")
                }
            }
            Section("Trainer") {
                chosenRow(name: devices.trainerName, state: devices.trainerState,
                          link: devices.trainer.map { if case .wifi = $0 { "Wi-Fi" } else { "Bluetooth" } }) {
                    devices.forgetTrainer()
                }
                ForEach(devices.availableTrainers.filter { $0.id != devices.trainer?.storageValue }) { a in
                    Button { devices.chooseTrainer(a) } label: { availableRow(a) }
                }
                if devices.availableTrainers.isEmpty {
                    Text("Looking for trainers… Wake the bike by turning the pedals.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Heart rate") {
                chosenRow(name: devices.heartRateName, state: devices.heartRateState, link: "Bluetooth") {
                    devices.forgetHeartRate()
                }
                ForEach(devices.availableHeartRate.filter { $0.id != devices.heartRateID?.uuidString }) { a in
                    Button { devices.chooseHeartRate(a) } label: { availableRow(a) }
                }
                if devices.availableHeartRate.isEmpty {
                    Text("Looking for heart-rate sensors… Put the strap on so it starts sending.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Show raw data", isOn: $showLog)
                if showLog {
                    ScrollView {
                        Text(devices.log.suffix(60).joined(separator: "\n"))
                            .font(.caption.monospaced())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(height: 220)
                }
            } footer: {
                Text("The trainer is read-only for now: Coach Says reads power and cadence but doesn't set resistance yet.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Devices")
        .task { devices.start() }
    }

    @ViewBuilder
    private func chosenRow(name: String?, state: ConnectionState, link: String?, forget: @escaping () -> Void) -> some View {
        if let name {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.headline)
                    Text([link, stateText(state)].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(stateColor(state))
                }
                Spacer()
                Button("Forget", role: .destructive, action: forget)
                    .buttonStyle(.borderless)
            }
        }
    }

    private func availableRow(_ a: DeviceManager.Available) -> some View {
        HStack {
            Image(systemName: "plus.circle")
            Text(a.name)
            Spacer()
            Text(a.detail).foregroundStyle(.secondary)
        }
    }

    private func stateText(_ s: ConnectionState) -> String {
        switch s {
        case .connected: "Connected"
        case .connecting: "Connecting…"
        case .disconnected: "Not connected"
        case .failed(let why): "Problem: \(why)"
        }
    }

    private func stateColor(_ s: ConnectionState) -> Color {
        switch s {
        case .connected: .green
        case .failed: .red
        default: .secondary
        }
    }
}

/// Power, cadence and heart rate as they arrive, refreshed every second.
private struct LiveNumbers: View {
    @Environment(DeviceManager.self) private var devices

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack {
                number("POWER", devices.freshReading?.power.map(String.init), "W")
                number("CADENCE", devices.freshReading?.cadence.map { String(Int($0.rounded())) }, "rpm")
                number("HEART RATE", devices.freshHeartRate.map(String.init), "bpm")
            }
        }
    }

    private func number(_ label: String, _ value: String?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.bold()).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value ?? "–").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(unit).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
