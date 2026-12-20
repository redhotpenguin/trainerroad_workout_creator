import WorkoutCore
import SwiftUI
import Charts

private struct PowerZoneSpec {
    let name: String
    let minPct: Double
    let maxPct: Double
    let color: Color
}

// Coggan / TrainingPeaks 7-level power training zones.
// See https://www.trainingpeaks.com/blog/power-training-levels/
private let kPowerZones: [PowerZoneSpec] = [
    PowerZoneSpec(name: "Z1", minPct: 0,   maxPct: 56,  color: .gray),
    PowerZoneSpec(name: "Z2", minPct: 56,  maxPct: 76,  color: .blue),
    PowerZoneSpec(name: "Z3", minPct: 76,  maxPct: 91,  color: .green),
    PowerZoneSpec(name: "Z4", minPct: 91,  maxPct: 106, color: .teal),
    PowerZoneSpec(name: "Z5", minPct: 106, maxPct: 121, color: .orange),
    PowerZoneSpec(name: "Z6", minPct: 121, maxPct: 151, color: .red),
    PowerZoneSpec(name: "Z7", minPct: 151, maxPct: 250, color: .purple),
]

struct WorkoutChartView: View {
    /// Point indices (even = interval starts) whose dot gets a label.
    private var labeledStarts: Set<Int> {
        let startIndices = Array(stride(from: 0, to: points.count, by: 2))
        let starts = startIndices.map { ChartLabels.Start(minutes: points[$0].minutes, percent: points[$0].ftpPercent) }
        return Set(ChartLabels.visible(starts, totalMinutes: maxMinutes).map { startIndices[$0] })
    }

    /// At least 150 %; higher when an interval (plus room for its label) needs it.
    private var yTop: Double {
        let peak = points.map(\.ftpPercent).max() ?? 0
        return max(150, ((peak + 30) / 25).rounded(.up) * 25)
    }

    /// Draws a dot with "%/W" at each interval start. The editor needs them;
    /// read-only previews (with an interval list below) turn them off.
    var showsPointLabels = true
    @Environment(WorkoutStore.self) private var store
    @AppStorage(AppSettings.Key.ftp) private var ftp = AppSettings.defaultFTP

    private var intervals: [WorkoutInterval] {
        store.currentDetails?.intervals ?? []
    }

    // Derive points from intervals so the chart updates immediately on power /
    // length edits (workoutPoints only refreshes when save() runs). Falls back
    // to the stored workoutPoints when:
    //   - there are no intervals (ramps, course-only workouts), or
    //   - intervals don't cover the timeline contiguously (Tabata-style
    //     workouts with rest gaps between sprints — the MRC's COURSE DATA
    //     encodes the gap power, fabricating from intervals would smear the
    //     last sprint's power across the rest).
    private var points: [WorkoutPoint] {
        let ivs = intervals
        guard !ivs.isEmpty else {
            return store.currentDetails?.workoutPoints ?? []
        }
        let sorted = ivs.sorted { $0.startSeconds < $1.startSeconds }
        let isContiguous = zip(sorted, sorted.dropFirst())
            .allSatisfy { $0.endSeconds == $1.startSeconds }
        guard isContiguous else {
            return store.currentDetails?.workoutPoints ?? []
        }
        var result: [WorkoutPoint] = []
        for interval in sorted {
            let startMin = Double(interval.startSeconds) / 60
            let endMin   = Double(interval.endSeconds)   / 60
            result.append(WorkoutPoint(minutes: startMin, ftpPercent: interval.power))
            result.append(WorkoutPoint(minutes: endMin, ftpPercent: interval.power))
        }
        return result
    }

    private var maxMinutes: Double {
        max(points.last?.minutes ?? 60, 1)
    }

    private var metrics: PowerMetrics.Result {
        PowerMetrics.calculate(points)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            statsBar
            PowerZoneLegend()
            chart
        }
    }

    private var statsBar: some View {
        HStack(spacing: 16) {
            statLabel("NP", value: String(format: "%.0f%%", metrics.normalizedPower))
            statLabel("IF", value: String(format: "%.2f", metrics.intensityFactor))
            statLabel("TSS", value: String(format: "%.0f", metrics.tss))
            Spacer()
            statLabel("Duration", value: durationText)
        }
        .font(.caption)
    }

    private var durationText: String {
        let totalSecs = Int(maxMinutes * 60)
        let h = totalSecs / 3600
        let m = (totalSecs % 3600) / 60
        return h > 0 ? "\(h)h\(m)m" : "\(m)m"
    }

    private func statLabel(_ title: String, value: String) -> some View {
        HStack(spacing: 2) {
            Text(title).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium)
        }
    }

    private var chart: some View {
        Chart {
            // Power zone bands
            ForEach(kPowerZones, id: \.name) { zone in
                RectangleMark(
                    xStart: .value("Start", 0),
                    xEnd: .value("End", maxMinutes),
                    yStart: .value("Min", zone.minPct),
                    yEnd: .value("Max", min(zone.maxPct, yTop))   // stay inside the plot
                )
                .foregroundStyle(zone.color.opacity(0.12))
            }

            // Power curve
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                AreaMark(
                    x: .value("Minutes", point.minutes),
                    y: .value("FTP%", point.ftpPercent)
                )
                .foregroundStyle(Color.brandYellow.opacity(0.35))
                .interpolationMethod(.stepStart)

                LineMark(
                    x: .value("Minutes", point.minutes),
                    y: .value("FTP%", point.ftpPercent)
                )
                .foregroundStyle(Color.accentColor)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.stepStart)
            }

            // Interval regions + boundary lines
            ForEach(Array(intervals.enumerated()), id: \.element.id) { i, interval in
                let startMin = Double(interval.startSeconds) / 60
                let endMin = Double(interval.endSeconds) / 60
                let colors: [Color] = [.orange, .teal, .green, .purple, .red]
                let color = colors[i % colors.count]

                RectangleMark(
                    xStart: .value("Start", startMin),
                    xEnd: .value("End", endMin),
                    yStart: .value("Min", 0),
                    yEnd: .value("Max", 150)
                )
                .foregroundStyle(color.opacity(0.07))

                if startMin > 0 {
                    RuleMark(x: .value("Start", startMin))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                if endMin < maxMinutes {
                    RuleMark(x: .value("End", endMin))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }

            // Control point dots — only at interval STARTS (even indices in the
            // start/end pair sequence) so each boundary gets one label showing
            // the new interval's percentage, not the outgoing one.
            // Every start gets a dot; only some get a label (ChartLabels:
            // first of a repeated set, and none crowding the previous one).
            let labeled = labeledStarts
            ForEach(Array(points.enumerated()), id: \.offset) { i, point in
                if showsPointLabels && i % 2 == 0 {
                    PointMark(
                        x: .value("Minutes", point.minutes),
                        y: .value("FTP%", point.ftpPercent)
                    )
                    .foregroundStyle(Color.accentColor)
                    .symbolSize(40)
                    .annotation(position: .top) {
                        if labeled.contains(i) {
                            VStack(spacing: 0) {
                                Text("\(Int(point.ftpPercent))%")
                                Text("\(Int(Double(ftp) * point.ftpPercent / 100))W")
                            }
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let min = value.as(Double.self) { Text("\(Int(min))m") }
                }
            }
        }
        .chartYAxis {
            // Trailing: FTP percent (with gridlines)
            AxisMarks(position: .trailing, values: .stride(by: 50)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let pct = value.as(Double.self) { Text("\(Int(pct))%") }
                }
            }
            // Leading: power in watts at the same percentage levels (FTP × pct ÷ 100)
            AxisMarks(position: .leading, values: .stride(by: 50)) { value in
                AxisValueLabel {
                    if let pct = value.as(Double.self) {
                        Text("\(Int(Double(ftp) * pct / 100)) W")
                    }
                }
            }
        }
        .chartYScale(domain: 0...yTop)
        .chartXScale(domain: 0...maxMinutes)
        .frame(height: 200)
    }
}
