import SwiftUI
import Charts
import WorkoutCore
import CoachAI

/// "Coach says …": the rider types a workout in a sentence, Claude builds
/// it, and the rider looks it over before adding it to the library.
struct CoachSaysSheet: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(CoachAIStore.self) private var coachAI
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP
    var memberID: Int = 0

    @State private var prompt = ""
    @State private var draft: WorkoutDraft?
    @State private var details: WorkoutDetails?
    @State private var task: Task<Void, Never>?
    @State private var error: String?

    private var isWorking: Bool { task != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .center, spacing: 8) {
                        CoachSaysIcon(size: 36)
                        TextField("warmup, then 4x4 @120% FTP", text: $prompt, axis: .vertical)
                            .lineLimit(1...4)
                            .onSubmit(build)
                            .disabled(isWorking)
                    }
                    if !suggestions.isEmpty, draft == nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(suggestions, id: \.self) { s in
                                    Button(s) { prompt = s }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                } footer: {
                    Text(coachAI.hasKey
                         ? "Percentages are of your FTP (\(ftp) W). Claude writes the workout; nothing is saved until you add it."
                         : "Add your Anthropic API key in Settings ▸ Coach AI to build workouts from a sentence.")
                }
                if isWorking {
                    Section {
                        HStack { ProgressView(); Text("Coach is writing your workout…").foregroundStyle(.secondary) }
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if let draft, let details {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(draft.name).font(.title3.bold())
                            if !draft.description.isEmpty {
                                Text(draft.description).foregroundStyle(.secondary)
                            }
                            DraftChart(details: details).frame(height: 160)
                            Text(stats(details)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    } header: {
                        Text("Preview")
                    }
                    Section("Intervals") {
                        ForEach(details.intervals) { i in
                            HStack {
                                Text(i.name.isEmpty ? PowerZones.name(forPercent: i.power) : i.name)
                                Spacer()
                                Text("\(RideFormat.clock(i.endSeconds - i.startSeconds)) · \(Int(i.power))%")
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Coach Says")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { task?.cancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if draft != nil {
                        Button("Add Workout", action: add)
                    } else {
                        Button("Build", action: build)
                            .disabled(!coachAI.hasKey || isWorking
                                      || prompt.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if draft != nil {
                    ToolbarItem(placement: .secondaryAction) {
                        Button("Try Again", action: build).disabled(isWorking)
                    }
                }
            }
            .onChange(of: prompt) { _, _ in if draft != nil, !isWorking { draft = nil; details = nil } }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 520)
        #endif
    }

    /// A few of the library's own workouts, in "Coach says" words.
    private var suggestions: [String] {
        var seen = Set<String>()
        return store.workoutList.prefix(30).compactMap { WorkoutStore.coachPrompt(for: $0, details: nil) }
            .filter { $0.count <= 90 && seen.insert($0).inserted }
            .prefix(6).map { $0 }
    }

    private func stats(_ d: WorkoutDetails) -> String {
        let m = PowerMetrics.calculate(d.workoutPoints)
        let secs = d.intervals.last?.endSeconds ?? 0
        return "\(RideFormat.clock(secs)) · TSS \(Int(m.tss.rounded())) · IF \(String(format: "%.2f", m.intensityFactor))"
    }

    private func build() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, coachAI.hasKey, task == nil else { return }
        error = nil
        task = Task {
            defer { task = nil }
            do {
                let d = try await coachAI.buildWorkout(prompt: text, ftp: ftp)
                details = try d.details()
                draft = d
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func add() {
        guard let draft, let details else { return }
        store.addCoachWorkout(name: draft.name, description: draft.description, details: details,
                              prompt: prompt, memberID: memberID)
        dismiss()
    }
}

/// The draft's target power over time.
private struct DraftChart: View {
    let details: WorkoutDetails

    var body: some View {
        let timeline = WorkoutTimeline(details: details)
        Chart {
            ForEach(Array(timeline.points.enumerated()), id: \.offset) { _, p in
                AreaMark(x: .value("Minutes", p.seconds / 60), y: .value("% FTP", p.percent))
                    .foregroundStyle(Color.accentColor.opacity(0.5))
            }
        }
        .chartXAxis { AxisMarks { v in AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))m") } } } }
        .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let p = v.as(Double.self) { Text("\(Int(p))%") } } } }
    }
}
