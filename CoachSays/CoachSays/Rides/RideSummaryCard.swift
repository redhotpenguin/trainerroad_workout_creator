import SwiftUI
import Charts
import ImageIO
import UniformTypeIdentifiers
import WorkoutCore

/// A finished ride as one picture, for posting to Strava: the workout, what
/// the coach said, the numbers and the power trace. Laid out at 540 × 675
/// points and rendered at 2× (1080 × 1350 px, 4:5).
struct RideSummaryCard: View {
    let ride: Ride
    let samples: [RideSample]

    static let size = CGSize(width: 540, height: 675)

    /// Claude's write-up of the ride (only with an Anthropic API key).
    /// DEBUG `-demoCoachNote "<text>"` shows a sample instead.
    private var coachNote: String? {
        #if DEBUG
        if let demo = UserDefaults.standard.string(forKey: "demoCoachNote"), !demo.isEmpty { return demo }
        #endif
        return ride.aiSummary.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var highlights: RideHighlights { Self.highlights(ride: ride, samples: samples) }

    /// The card's extra numbers, with the rider's W′ and threshold heart rate.
    static func highlights(ride: Ride, samples: [RideSample]) -> RideHighlights {
        let wPrime = UserDefaults.standard.object(forKey: AppSettings.Key.wPrime) as? Int ?? AppSettings.defaultWPrime
        let lthr = UserDefaults.standard.integer(forKey: AppSettings.Key.thresholdHeartRate)
        return RideHighlights(samples: samples, ftp: ride.ftp, wPrimeJoules: wPrime,
                              thresholdHeartRate: lthr > 0 ? lthr : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                CoachSaysIcon(size: 40)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                Spacer()
                Text(ride.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(ride.name)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.6)
                if let prompt = ride.workoutPrompt, !prompt.isEmpty {
                    Text("“\(WorkoutPrompt.coachSays(prompt))”")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.brandYellow)
                        .lineLimit(3).minimumScaleFactor(0.7)
                }
                if let text = ride.workoutDescription, !text.isEmpty {
                    Text(text)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                }
            }

            if let note = coachNote {
                HStack(alignment: .top, spacing: 10) {
                    Rectangle().fill(Color.brandYellow).frame(width: 3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("AI SUMMARY").font(.system(size: 10, weight: .bold)).tracking(1)
                            .foregroundStyle(Color.brandYellow)
                        Text(note).font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(3).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            SummaryTrace(samples: samples)
                .frame(minHeight: 120, maxHeight: .infinity)

            let h = highlights
            VStack(alignment: .leading, spacing: 3) {
                heroRow
                Text(detailLine)
                    .font(.system(size: 13, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.65))
            }
            detailRows(h)

            HStack {
                Text(footer)
                Spacer()
                if ride.elapsedSeconds < ride.plannedSeconds - 5 {
                    Text("\(RideFormat.clock(ride.elapsedSeconds)) of \(RideFormat.clock(ride.plannedSeconds))")
                } else {
                    Label("Workout complete", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(Color.brandYellow)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
        }
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.brandBlack)
        .environment(\.colorScheme, .dark)
    }

    private var footer: String {
        var parts = ["FTP \(ride.ftp) W"]
        if ride.intensity != 1 { parts.append("Intensity \(Int((ride.intensity * 100).rounded()))%") }
        if let t = ride.trainerName { parts.append(t) }
        return parts.joined(separator: " · ")
    }

    private var heroRow: some View {
        let s = ride.summary
        return HStack(spacing: 18) {
            stat("TIME", RideFormat.clock(ride.elapsedSeconds))
            stat("NP", "\(s.normalizedPower)", "W")
            stat("TSS", "\(s.tss)")
            stat("WORK", "\(s.kilojoules)", "kJ")
        }
    }

    private var detailLine: String {
        let s = ride.summary
        var parts = ["IF \(String(format: "%.2f", s.intensityFactor))", "avg \(s.averagePower) W"]
        if let hr = s.averageHeartRate { parts.append("avg \(hr) bpm") }
        if let c = s.averageCadence { parts.append("\(c) rpm") }
        return parts.joined(separator: "  ·  ")
    }

    private struct Segment: Identifiable {
        let label: String, seconds: Int, color: Color
        var id: String { label }
    }

    /// One labelled row per breakdown, every other row shaded.
    private func detailRows(_ h: RideHighlights) -> some View {
        var rows: [(String, AnyView)] = []
        rows.append(("POWER", AnyView(zoneBar(zip(Self.powerZoneColors.indices, h.powerZoneSeconds).map {
            Segment(label: "Z\($0 + 1)", seconds: $1, color: Self.powerZoneColors[$0])
        }))))
        if let hz = h.heartRateZoneSeconds {
            rows.append(("HEART RATE", AnyView(zoneBar(zip(Self.heartZoneColors.indices, hz).map {
                Segment(label: "Z\($0 + 1)", seconds: $1, color: Self.heartZoneColors[$0])
            }))))
        }
        if !h.alpha1Seconds.isEmpty {
            rows.append(("DFA α1", AnyView(zoneBar(DFAAlpha1.Zone.all.map {
                Segment(label: $0.shortName, seconds: h.alpha1Seconds[$0] ?? 0, color: $0.color)
            }))))
        }
        rows.append(("PEAK", AnyView(factLine(RideHighlights.peakWindows.compactMap { w in
            h.peakPower[w].map { (Self.windowName(w), "\($0) W", false) }
        }))))
        var effort = [("W′ low", "\(h.lowestWPrime)%", false), ("matches", "\(h.matches)", true)]
        if let p = h.onTargetPercent { effort.append(("efforts on target", "\(p)%", false)) }
        rows.append(("EFFORT", AnyView(factLine(effort))))
        if let r = h.heartRateRecovery, let g = h.recoveryGrade {
            rows.append(("RECOVERY", AnyView(recoveryLine(drop: r, grade: g, reps: h.hardReps))))
        }

        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.0)
                        .font(.system(size: 10, weight: .bold)).tracking(1)
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 80, alignment: .leading)
                    row.1
                }
                .padding(.horizontal, 10).padding(.vertical, 4.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(i.isMultiple(of: 2) ? Color.white.opacity(0.07) : Color.clear))
            }
        }
    }

    /// Time in each zone: a proportional bar with the zones used under it.
    private func zoneBar(_ segments: [Segment]) -> some View {
        let used = segments.filter { $0.seconds > 0 }
        let total = max(used.reduce(0) { $0 + $1.seconds }, 1)
        func legend(_ list: [Segment]) -> some View {
            HStack(spacing: 9) {
                ForEach(list) { seg in
                    HStack(spacing: 3) {
                        Circle().fill(seg.color).frame(width: 6, height: 6)
                        Text("\(seg.label) \(RideFormat.clock(seg.seconds))")
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
            .fixedSize()
        }
        return VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                legend(used)
                legend(Array(used.sorted { $0.seconds > $1.seconds }.prefix(4))
                    .sorted { a, b in used.firstIndex { $0.id == a.id }! < used.firstIndex { $0.id == b.id }! })
            }
            GeometryReader { g in
                HStack(spacing: 1.5) {
                    ForEach(used) { seg in
                        Rectangle().fill(seg.color)
                            .frame(width: max(g.size.width * Double(seg.seconds) / Double(total) - 1.5, 1.5))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
        }
    }

    /// "↓47 bpm in 1 min [A] excellent · avg of 5 reps"
    private func recoveryLine(drop: Int, grade: RideHighlights.RecoveryGrade, reps: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("↓\(drop)").font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white)
            Text("bpm in 1 min").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
            Text(grade.rawValue)
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(Color.brandBlack)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Self.gradeColor(grade)))
                .padding(.leading, 4)
            Text(grade.word).font(.system(size: 12, weight: .semibold)).foregroundStyle(Self.gradeColor(grade))
            Text("· avg of \(reps) rep\(reps == 1 ? "" : "s")")
                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1)
    }

    private static func gradeColor(_ g: RideHighlights.RecoveryGrade) -> Color {
        switch g { case .a: .green; case .b: .brandYellow; case .c: .orange; case .d: .red }
    }

    /// Label, value, and whether to show a match icon after the value.
    private func factLine(_ facts: [(String, String, Bool)]) -> some View {
        HStack(spacing: 12) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(f.0).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                    Text(f.1).font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white)
                    if f.2 { MatchIcon(size: 15).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 } }
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    /// Same palette as the workout editor's zone legend.
    private static let powerZoneColors: [Color] = [.gray, .blue, .green, .teal, .orange, .red, .purple]
    private static let heartZoneColors: [Color] = [.gray, .blue, .green, .orange, .red]

    private static func windowName(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min"
    }

    private func stat(_ label: String, _ value: String, _ unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(.white.opacity(0.5))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white)
                if let unit { Text(unit).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55)) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Image

    /// The card as a PNG (1080 × 1350).
    @MainActor
    static func pngData(ride: Ride, samples: [RideSample]) -> Data? {
        guard let image = cgImage(ride: ride, samples: samples) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    @MainActor
    static func cgImage(ride: Ride, samples: [RideSample]) -> CGImage? {
        let renderer = ImageRenderer(content: RideSummaryCard(ride: ride, samples: samples))
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(size)
        return renderer.cgImage
    }

    /// "Coach Says - 4x4 VO2 - 2026-12-29.png"
    static func filename(_ ride: Ride) -> String {
        let day = ride.startedAt.formatted(.iso8601.year().month().day())
        let name = ride.name.replacingOccurrences(of: "[/:\\\\]", with: "-", options: .regularExpression)
        return "Coach Says - \(name) - \(day).png"
    }
}

/// Target (yellow area), power (white, 10 s average) and heart rate (red,
/// on its own scale so it sits inside the plot).
private struct SummaryTrace: View {
    let samples: [RideSample]

    private struct Point: Identifiable {
        let id: Int
        let minutes: Double
        let target: Double
        let power: Double
        let hr: Double?
        let cadence: Double?
    }

    var body: some View {
        let step = max(10, samples.count / 240)
        let pts: [Point] = stride(from: 0, to: samples.count, by: step).map { i in
            let w = samples[i..<min(i + step, samples.count)]
            let hrs = w.map(\.heartRate).filter { $0 > 0 }
            let cads = w.map(\.cadence).filter { $0 > 0 }
            return Point(id: i, minutes: Double(samples[i].t) / 60, target: Double(samples[i].target),
                         power: Double(w.map(\.power).reduce(0, +)) / Double(w.count),
                         hr: hrs.isEmpty ? nil : Double(hrs.reduce(0, +)) / Double(hrs.count),
                         cadence: cads.isEmpty ? nil : Double(cads.reduce(0, +)) / Double(cads.count))
        }
        let top = max(pts.map { max($0.target, $0.power) }.max() ?? 100, 100) * 1.25   // room for the key
        let hrMax = max(pts.compactMap(\.hr).max() ?? 1, 1)
        let k = top * 0.85 / hrMax   // heart rate peaks at 85% of the plot height
        let kc = top * 0.3 / 120     // cadence: 120 rpm at 30%, under easy-riding power
        let hasHR = pts.contains { $0.hr != nil }
        let hasCadence = pts.contains { $0.cadence != nil }
        // The trace fills the width: the axis ends where the ride did (Charts
        // would round 45 min up to 60).
        let end = max(Double(samples.last?.t ?? 60) / 60, 1)
        let tick: Double = end > 90 ? 30 : end > 40 ? 10 : 5
        return Chart {
            ForEach(pts) { p in
                AreaMark(x: .value("min", p.minutes), y: .value("target", p.target))
                    .foregroundStyle(Color.brandYellow.opacity(0.35))
                    .interpolationMethod(.stepStart)
            }
            ForEach(pts) { p in
                LineMark(x: .value("min", p.minutes), y: .value("W", p.power), series: .value("s", "power"))
                    .foregroundStyle(.white)
                    .lineStyle(StrokeStyle(lineWidth: 1.6))
            }
            ForEach(pts) { p in
                if let c = p.cadence {
                    LineMark(x: .value("min", p.minutes), y: .value("W", c * kc), series: .value("s", "cadence"))
                        .foregroundStyle(Color(red: 0.25, green: 0.6, blue: 1))
                        .lineStyle(StrokeStyle(lineWidth: 1.3))
                }
            }
            ForEach(pts) { p in
                if let hr = p.hr {
                    LineMark(x: .value("min", p.minutes), y: .value("W", hr * k), series: .value("s", "hr"))
                        .foregroundStyle(.red)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                key("Power", .white)
                if hasHR { key("Heart rate", .red) }
                if hasCadence { key("Cadence", Color(red: 0.25, green: 0.6, blue: 1)) }
            }
            .padding(.top, 2)
        }
        .chartYScale(domain: 0...top)
        .chartXScale(domain: 0...end)
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine().foregroundStyle(.white.opacity(0.12))
                AxisValueLabel { if let w = v.as(Double.self) { Text("\(Int(w)) W") } }
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: tick)) { v in
                AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))m") } }
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
    }

    private func key(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 12, height: 3)
            Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }
}
