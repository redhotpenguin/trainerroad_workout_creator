import SwiftUI
import Charts
import WorkoutCore

/// Saved rides, newest first, with a detail pane. Mac: Window ▸ Rides;
/// iPad/iPhone: the Rides tab.
struct RidesView: View {
    @Environment(RideStore.self) private var store
    @State private var selection: Ride.ID?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        NavigationSplitView {
            List(store.rides, selection: $selection) { ride in
                RideRow(ride: ride).tag(ride.id)
            }
            .overlay {
                if store.rides.isEmpty {
                    ContentUnavailableView("No rides yet", systemImage: "bicycle",
                                           description: Text("Rides are saved as you ride a workout."))
                }
            }
            .navigationTitle("Rides")
            .navigationSplitViewColumnWidth(min: 260, ideal: 300)
        } detail: {
            if let ride = store.rides.first(where: { $0.id == selection }) {
                RideDetailView(ride: ride)
                    .id(ride.id)
            } else {
                ContentUnavailableView("Choose a ride", systemImage: "list.bullet")
            }
        }
        .onAppear {
            store.reload()
            // Side by side (Mac, iPad): show the newest ride rather than an empty pane.
            if selection == nil, showsDetailBesideList { selection = store.rides.first?.id }
        }
    }

    private var showsDetailBesideList: Bool {
        #if os(iOS)
        sizeClass == .regular
        #else
        true
        #endif
    }
}

private struct RideRow: View {
    let ride: Ride

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(ride.name).font(.headline).lineLimit(1)
                if ride.status == .inProgress {
                    Text("UNFINISHED").font(.caption2.bold())
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().strokeBorder(.secondary))
                        .foregroundStyle(.secondary)
                }
            }
            Text(ride.startedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.subheadline).foregroundStyle(.secondary)
            Text(RideFormat.line(ride))
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 2)
    }
}

enum RideFormat {
    static func clock(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                  : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// "1:02:13 · NP 212 W · TSS 64 · 142 bpm"
    static func line(_ r: Ride) -> String {
        var parts = [clock(r.elapsedSeconds)]
        if r.summary.normalizedPower > 0 { parts.append("NP \(r.summary.normalizedPower) W") }
        if r.summary.tss > 0 { parts.append("TSS \(r.summary.tss)") }
        if let hr = r.summary.averageHeartRate { parts.append("\(hr) bpm") }
        return parts.joined(separator: " · ")
    }
}

/// One ride: summary numbers and power/target/heart-rate over time.
struct RideDetailView: View {
    @Environment(RideStore.self) private var store
    @Environment(DeviceManager.self) private var devices
    #if os(macOS)
    @Environment(RideLauncher.self) private var launcher
    @Environment(\.openWindow) private var openWindow
    #else
    @State private var resumed: RideSession?
    #endif
    let ride: Ride
    @State private var samples: [RideSample] = []
    @State private var confirmDelete = false
    @State private var showSummary = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ride.name).font(.title.bold())
                    Text(subtitle).foregroundStyle(.secondary)
                    if let prompt = ride.workoutPrompt, !prompt.isEmpty {
                        Text(WorkoutPrompt.coachSays(prompt)).font(.callout.weight(.medium))
                    }
                }
                if canResume {
                    Button(action: resume) {
                        Label("Resume Ride (\(RideFormat.clock(ride.elapsedSeconds)) of \(RideFormat.clock(ride.plannedSeconds)))",
                              systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                stats
                RideHistoryChart(samples: samples, ftp: ride.ftp)
                    .frame(height: 300)
            }
            .padding()
        }
        .navigationTitle(ride.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem {
                Button { showSummary = true } label: {
                    Label("Share Summary", systemImage: "square.and.arrow.up")
                }
                .help("A picture of this ride for Strava: save it or share it")
                .disabled(samples.isEmpty)
            }
            ToolbarItem {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete Ride", systemImage: "trash")
                }
            }
        }
        .confirmationDialog("Delete this ride?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Ride", role: .destructive) { store.delete(ride) }
        } message: {
            Text("Its recorded power and heart rate are deleted too.")
        }
        .task { samples = store.samples(for: ride) }
        #if os(iOS)
        .fullScreenCover(item: $resumed) { session in
            RideView(session: session) { resumed = nil; store.reload() }
        }
        #endif
        .sheet(isPresented: $showSummary) {
            NavigationStack {
                RideSummaryView(ride: ride, samples: samples)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showSummary = false } }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 640, minHeight: 760)
            #endif
        }
    }

    private var canResume: Bool {
        ride.status == .inProgress && ride.workoutMRC != nil && ride.elapsedSeconds < ride.plannedSeconds
    }

    /// Continues this ride where the workout stopped.
    private func resume() {
        guard let session = store.resumeSession(ride, devices: devices) else { return }
        #if os(macOS)
        guard !launcher.isRiding else { return }
        launcher.session = session
        openWindow(id: "ride")
        #else
        resumed = session
        #endif
    }

    private var subtitle: String {
        var s = ride.startedAt.formatted(date: .complete, time: .shortened)
        if ride.status == .inProgress { s += " · unfinished" }
        else if ride.elapsedSeconds < ride.plannedSeconds - 5 {
            s += " · ended early (\(RideFormat.clock(ride.elapsedSeconds)) of \(RideFormat.clock(ride.plannedSeconds)))"
        }
        return s
    }

    private var stats: some View {
        let s = ride.summary
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 14) {
            stat("Time", RideFormat.clock(ride.elapsedSeconds))
            stat("Avg power", "\(s.averagePower) W")
            stat("NP", "\(s.normalizedPower) W")
            stat("IF", String(format: "%.2f", s.intensityFactor))
            stat("TSS", "\(s.tss)")
            stat("Work", "\(s.kilojoules) kJ")
            stat("Avg HR", s.averageHeartRate.map { "\($0) bpm" } ?? "–")
            stat("Max HR", s.maxHeartRate.map { "\($0) bpm" } ?? "–")
            stat("Cadence", s.averageCadence.map { "\($0) rpm" } ?? "–")
            stat("FTP", "\(ride.ftp) W")
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
}

/// Target (area), power (5 s average) and heart rate over the ride. Long
/// rides are thinned to one point per 5 seconds.
private struct RideHistoryChart: View {
    let samples: [RideSample]
    let ftp: Int

    private struct Point: Identifiable {
        let id: Int
        let minutes: Double
        let target: Double
        let power: Double
        let hr: Double?
    }

    private var points: [Point] {
        guard !samples.isEmpty else { return [] }
        let step = 5
        return stride(from: 0, to: samples.count, by: step).map { i in
            let window = samples[i..<min(i + step, samples.count)]
            let hrs = window.map(\.heartRate).filter { $0 > 0 }
            return Point(id: i, minutes: Double(samples[i].t) / 60,
                         target: Double(samples[i].target),
                         power: Double(window.map(\.power).reduce(0, +)) / Double(window.count),
                         hr: hrs.isEmpty ? nil : Double(hrs.reduce(0, +)) / Double(hrs.count))
        }
    }

    private var endMinutes: Double { max(Double(samples.last?.t ?? 60) / 60, 1) }

    var body: some View {
        let pts = points
        Chart {
            ForEach(pts) { p in
                AreaMark(x: .value("Minutes", p.minutes), y: .value("Target", p.target))
                    .foregroundStyle(Color.brandYellow.opacity(0.3))
                    .interpolationMethod(.stepStart)
            }
            ForEach(pts) { p in
                LineMark(x: .value("Minutes", p.minutes), y: .value("Watts", p.power),
                         series: .value("Series", "Power"))
                    .foregroundStyle(by: .value("Series", "Power W"))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            ForEach(pts) { p in
                if let hr = p.hr {
                    LineMark(x: .value("Minutes", p.minutes), y: .value("Heart rate", hr),
                             series: .value("Series", "HR"))
                        .foregroundStyle(by: .value("Series", "Heart rate bpm"))
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
        }
        .chartForegroundStyleScale(["Power W": Color.primary, "Heart rate bpm": Color.red])
        // Axis ends where the ride did, so the trace fills the width.
        .chartXScale(domain: 0...endMinutes)
        .chartXAxis {
            AxisMarks(values: .stride(by: endMinutes > 90 ? 30 : endMinutes > 40 ? 10 : 5)) { v in
                AxisGridLine()
                AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))m") } }
            }
        }
        .overlay {
            if samples.isEmpty { Text("No samples").foregroundStyle(.secondary) }
        }
    }
}
