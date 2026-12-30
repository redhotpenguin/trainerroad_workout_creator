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

    private var highlights: RideHighlights {
        let wPrime = UserDefaults.standard.object(forKey: AppSettings.Key.wPrime) as? Int ?? AppSettings.defaultWPrime
        return RideHighlights(samples: samples, ftp: ride.ftp, wPrimeJoules: wPrime)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                CoachSaysIcon(size: 44)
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
                        .lineLimit(3)
                }
            }

            SummaryTrace(samples: samples)
                .frame(maxHeight: .infinity)

            let h = highlights
            stats(h)
            if !h.alpha1Seconds.isEmpty { alpha1Bar(h.alpha1Seconds) }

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

    /// Four rows of four, every other row shaded so they're easy to read across.
    private func stats(_ h: RideHighlights) -> some View {
        let s = ride.summary
        return VStack(spacing: 0) {
            statRow(0) {
                stat("TIME", RideFormat.clock(ride.elapsedSeconds))
                stat("NP", "\(s.normalizedPower)", "W")
                stat("AVG POWER", "\(s.averagePower)", "W")
                stat("TSS", "\(s.tss)")
            }
            statRow(1) {
                stat("IF", String(format: "%.2f", s.intensityFactor))
                stat("WORK", "\(s.kilojoules)", "kJ")
                stat("AVG HR", s.averageHeartRate.map { "\($0)" } ?? "–", s.averageHeartRate == nil ? nil : "bpm")
                stat("CADENCE", s.averageCadence.map { "\($0)" } ?? "–", s.averageCadence == nil ? nil : "rpm")
            }
            statRow(2) {
                ForEach(RideHighlights.peakWindows, id: \.self) { w in
                    stat("PEAK " + Self.windowName(w), h.peakPower[w].map { "\($0)" } ?? "–",
                         h.peakPower[w] == nil ? nil : "W")
                }
            }
            statRow(3) {
                stat("LOWEST W′", "\(h.lowestWPrime)", "%")
                stat("MATCHES", "\(h.matches)")
                stat("ON TARGET", h.onTargetPercent.map { "\($0)" } ?? "–", h.onTargetPercent == nil ? nil : "%")
                stat("HR RECOVERY", h.heartRateRecovery.map { "↓\($0)" } ?? "–",
                     h.heartRateRecovery == nil ? nil : "bpm")
            }
        }
    }

    private func statRow<Content: View>(_ index: Int, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 18) { content() }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(index.isMultiple(of: 2) ? Color.white.opacity(0.07) : Color.clear))
    }

    private static func windowName(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds) S" : "\(seconds / 60) MIN"
    }

    /// Time in each DFA α1 zone as one bar.
    private func alpha1Bar(_ seconds: [DFAAlpha1.Zone: Int]) -> some View {
        let total = max(seconds.values.reduce(0, +), 1)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Text("DFA α1").font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(.white.opacity(0.5))
                ForEach(DFAAlpha1.Zone.all, id: \.self) { z in
                    if let s = seconds[z], s > 0 {
                        HStack(spacing: 4) {
                            Circle().fill(z.color).frame(width: 7, height: 7)
                            Text("\(z.shortName) \(RideFormat.clock(s))")
                                .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(DFAAlpha1.Zone.all, id: \.self) { z in
                        if let s = seconds[z], s > 0 {
                            Rectangle().fill(z.color).frame(width: max(g.size.width * Double(s) / Double(total) - 2, 2))
                        }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
        }
    }

    private func stat(_ label: String, _ value: String, _ unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(.white.opacity(0.5))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).monospacedDigit()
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
