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

            stats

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

    private var stats: some View {
        let s = ride.summary
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
            GridRow {
                stat("TIME", RideFormat.clock(ride.elapsedSeconds))
                stat("NP", "\(s.normalizedPower)", "W")
                stat("AVG POWER", "\(s.averagePower)", "W")
                stat("TSS", "\(s.tss)")
            }
            GridRow {
                stat("IF", String(format: "%.2f", s.intensityFactor))
                stat("WORK", "\(s.kilojoules)", "kJ")
                stat("AVG HR", s.averageHeartRate.map { "\($0)" } ?? "–", s.averageHeartRate == nil ? nil : "bpm")
                stat("CADENCE", s.averageCadence.map { "\($0)" } ?? "–", s.averageCadence == nil ? nil : "rpm")
            }
        }
    }

    private func stat(_ label: String, _ value: String, _ unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(.white.opacity(0.5))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white)
                if let unit { Text(unit).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55)) }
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
    }

    var body: some View {
        let step = max(10, samples.count / 240)
        let pts: [Point] = stride(from: 0, to: samples.count, by: step).map { i in
            let w = samples[i..<min(i + step, samples.count)]
            let hrs = w.map(\.heartRate).filter { $0 > 0 }
            return Point(id: i, minutes: Double(samples[i].t) / 60, target: Double(samples[i].target),
                         power: Double(w.map(\.power).reduce(0, +)) / Double(w.count),
                         hr: hrs.isEmpty ? nil : Double(hrs.reduce(0, +)) / Double(hrs.count))
        }
        let top = max(pts.map { max($0.target, $0.power) }.max() ?? 100, 100) * 1.1
        let hrMax = max(pts.compactMap(\.hr).max() ?? 1, 1)
        let k = top * 0.85 / hrMax   // heart rate peaks at 85% of the plot height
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
                if let hr = p.hr {
                    LineMark(x: .value("min", p.minutes), y: .value("W", hr * k), series: .value("s", "hr"))
                        .foregroundStyle(.red)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
            }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine().foregroundStyle(.white.opacity(0.12))
                AxisValueLabel { if let w = v.as(Double.self) { Text("\(Int(w)) W") } }
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m))m") } }
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
    }
}
