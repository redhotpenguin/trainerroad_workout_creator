import SwiftUI
import Charts
import WorkoutCore

/// What a tap on a ride tile opens.
enum RideMetricKind: String, Identifiable {
    case wPrime, heartRate
    var id: String { rawValue }
}

/// A sheet over the ride (which keeps going underneath): what the number
/// means, how it has gone this ride, and how it went on recent rides.
struct RideMetricDetail: View {
    let kind: RideMetricKind
    let session: RideSession
    @Environment(RideStore.self) private var rideStore
    @Environment(\.dismiss) private var dismiss
    @State private var history: [PastRide] = []

    struct PastRide: Identifiable {
        let id: UUID
        let name: String
        let date: Date
        let lowestWPrime: Int?      // %
        let averageHR: Int?
        let maxHR: Int?
    }

    var body: some View {
        NavigationStack {
            List {
                Section { Text(explanation).font(.callout) }
                if kind == .heartRate { alpha1Section }
                if kind == .wPrime { wPrimeSection }
                Section {
                    numbers
                    thisRideChart
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                } header: { Text("This ride") }
                Section {
                    if history.isEmpty {
                        Text("No earlier rides yet.").foregroundStyle(.secondary)
                    } else {
                        historyChart
                            .frame(height: 180)
                            .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                        ForEach(history) { ride in historyRow(ride) }
                    }
                } header: { Text("Recent rides") }
                if kind == .heartRate { glossary }
                if kind == .wPrime { wPrimeGlossary }
            }
            .navigationTitle(kind == .wPrime ? "W′ Balance" : "Heart Rate")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task { history = loadHistory() }
        }
        .preferredColorScheme(.dark)
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 640)
        #endif
    }

    // MARK: Text

    private var explanation: String {
        switch kind {
        case .wPrime:
            return """
            W′ ("W prime") is your anaerobic reserve: the work you can do above your FTP before you have to \
            back off. Riding above \(session.ftp) W drains it one joule for every watt over, every second; riding \
            below refills it, faster the easier you go and the emptier it is. At 0% you can't hold anything over \
            FTP until it recovers. Your W′ is \(String(format: "%.1f", session.metrics.wPrime / 1000)) kJ \
            (Settings ▸ W′). The tile shows which of three states you're in (fresh, digging in, on the limit), \
            how long until it's empty at your current power or how long until it's back, and a message when \
            you cross 50% or 20%.
            """
        case .heartRate:
            var text = """
            Heart rate shows how hard your body is working, and lags power by 30 seconds or more: it keeps \
            climbing through a hard interval and takes a while to come down after. Over a long steady effort a \
            slow rise at the same power (drift) is a sign of fatigue, heat or dehydration.
            """
            text += """
             \n\nWith a chest strap that sends beat-to-beat (RR) data, such as a Polar H10, the app also \
            computes DFA α1, which tells you which of three states you're in, whatever your heart rate: \
            easy (below your aerobic threshold, AeT), between AeT and your anaerobic threshold (AnT), or at \
            AnT and above. A change shows on the Heart Rate tile, along the bottom of the ride chart and as a \
            message when you cross a threshold.
            """
            return text
        }
    }

    // MARK: W′ states

    private var wPrimeSection: some View {
        Section {
            let zone = session.wPrimeZone
            HStack(spacing: 12) {
                Text(zone.shortName)
                    .font(.headline)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(zone.color))
                    .foregroundStyle(zone == .limit ? .white : Color.brandBlack)
                VStack(alignment: .leading) {
                    Text(zone.title).font(.headline)
                    Text([zone.range, session.wPrimeOutlook.map { "\($0) at \(session.power) W" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            ForEach(WPrimeZone.allCases, id: \.self) { z in
                HStack {
                    Circle().fill(z.color).frame(width: 10, height: 10)
                    VStack(alignment: .leading) {
                        Text(z.title)
                        Text(z.range).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(RideFormat.clock(session.wPrimeZoneSeconds[z] ?? 0))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("W′ states this ride")
        } footer: {
            Text("A state changes after 3 seconds past its line. A match is one effort that uses at least a quarter of your W′.")
        }
    }

    private var wPrimeGlossary: some View {
        Section("Terms") {
            term("W′", "W prime: the fixed amount of work (in kJ) you can do above critical power. Typical values are 10–25 kJ; set yours in Settings.")
            term("W′ balance (W′bal)", "How much of W′ is left right now, as kJ and as a percentage, from the Skiba model.")
            term("CP", "Critical power: the highest power you can hold for a long time without using W′. The app uses your FTP (\(session.ftp) W).")
            term("FTP", "Functional threshold power: roughly the best power you can hold for an hour.")
            term("Skiba model", "Skiba, Fulford, Clarke & Skiba (2015): above CP, W′ drains by the watts over CP each second; below CP it refills in proportion to how far under CP you are and how empty it is.")
            term("Match", "One hard effort that uses at least a quarter of your W′. Like matches in a matchbook: you only have so many to burn in a ride.")
        }
    }

    // MARK: DFA α1

    private var alpha1Points: [(t: Int, a: Double)] {
        session.samples.compactMap { s in s.alpha1.map { (s.t, $0) } }
    }

    @ViewBuilder private var alpha1Section: some View {
        Section {
            if let zone = session.alpha1Zone, let a = session.alpha1 {
                HStack(spacing: 12) {
                    Text(zone.shortName)
                        .font(.headline)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Capsule().fill(zone.color))
                        .foregroundStyle(zone == .belowAerobicThreshold ? .white : Color.brandBlack)
                    VStack(alignment: .leading) {
                        Text(zone.title).font(.headline)
                        Text(String(format: "α1 %.2f now · %@", a, zone.range))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        if let next = session.alpha1ZoneHeadingTo {
                            Text("Heading to: \(next.title). Changes after 15 seconds there.")
                                .font(.caption).foregroundStyle(next.color)
                        }
                    }
                }
            } else if session.hasBeatData {
                Text("α1 needs 2 minutes of clean beats; it starts soon.").foregroundStyle(.secondary)
            } else {
                Text("No beat-to-beat data from your heart-rate strap, so α1 isn't available this ride.")
                    .foregroundStyle(.secondary)
            }
            ForEach(DFAAlpha1.Zone.all, id: \.self) { zone in
                HStack {
                    Circle().fill(zone.color).frame(width: 10, height: 10)
                    VStack(alignment: .leading) {
                        Text(zone.title)
                        Text(zone.range).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(RideFormat.clock(session.alpha1ZoneSeconds[zone] ?? 0))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if alpha1Points.count > 1 {
                alpha1Chart
                    .frame(height: 200)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }
        } header: {
            Text("DFA α1 this ride")
        } footer: {
            Text("Time in each state counts once α1 is available. The lines on the chart are AeT (0.75) and AnT (0.50).")
        }
    }

    private var alpha1Chart: some View {
        let end = Double(max(session.elapsed, 60)) / 60
        return Chart {
            RectangleMark(xStart: .value("m", 0.0), xEnd: .value("m", end), yStart: .value("α1", 0.75), yEnd: .value("α1", 1.5))
                .foregroundStyle(DFAAlpha1.Zone.belowAerobicThreshold.color.opacity(0.15))
            RectangleMark(xStart: .value("m", 0.0), xEnd: .value("m", end), yStart: .value("α1", 0.5), yEnd: .value("α1", 0.75))
                .foregroundStyle(DFAAlpha1.Zone.betweenThresholds.color.opacity(0.15))
            RectangleMark(xStart: .value("m", 0.0), xEnd: .value("m", end), yStart: .value("α1", 0.0), yEnd: .value("α1", 0.5))
                .foregroundStyle(DFAAlpha1.Zone.aboveAnaerobicThreshold.color.opacity(0.15))
            RuleMark(y: .value("AeT", 0.75))
                .foregroundStyle(.white.opacity(0.5))
                .annotation(position: .top, alignment: .leading) { Text("AeT").font(.caption2).foregroundStyle(.secondary) }
            RuleMark(y: .value("AnT", 0.5))
                .foregroundStyle(.white.opacity(0.5))
                .annotation(position: .top, alignment: .leading) { Text("AnT").font(.caption2).foregroundStyle(.secondary) }
            ForEach(alpha1Points, id: \.t) { p in
                LineMark(x: .value("m", Double(p.t) / 60), y: .value("α1", min(p.a, 1.5)))
                    .foregroundStyle(.white)
            }
        }
        .chartYScale(domain: 0...1.5)
        .chartXScale(domain: 0...end)
        .chartYAxisLabel("α1")
        .chartXAxisLabel("minutes")
    }

    private var glossary: some View {
        Section("Terms") {
            term("DFA α1", "Detrended Fluctuation Analysis, alpha 1: the short-term scaling exponent of your heart rate variability, measured over windows of 4–16 beats. About 1.0 when easy, falling as you work harder.")
            term("HRV", "Heart rate variability: how much the time between heartbeats changes from beat to beat.")
            term("RR interval", "The time between two heartbeats (from one R peak of the ECG to the next), in milliseconds. A chest strap such as a Polar H10 sends these.")
            term("AeT", "Aerobic threshold, the top of Zone 2 (also called VT1, the first ventilatory threshold, or LT1). α1 about 0.75. Below it you can ride for hours.")
            term("AnT", "Anaerobic threshold, close to your FTP (also called VT2, the second ventilatory threshold, or LT2). α1 about 0.50. Above it fatigue builds quickly.")
        }
    }

    private func term(_ name: String, _ meaning: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.headline)
            Text(meaning).font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: This ride

    private var wPrimeSeries: [(t: Int, percent: Double)] {
        var m = RideMetrics(cp: session.ftp, wPrime: Int(session.metrics.wPrime))
        return session.samples.map { s in
            m.add(power: s.power)
            return (s.t, m.wPrimeFraction * 100)
        }
    }

    @ViewBuilder private var numbers: some View {
        switch kind {
        case .wPrime:
            let series = wPrimeSeries
            LabeledContent("Now", value: String(format: "%d%% · %.1f kJ", Int((session.metrics.wPrimeFraction * 100).rounded()),
                                                max(session.metrics.wPrimeBalance, 0) / 1000))
            LabeledContent("Lowest", value: series.map(\.percent).min().map { "\(Int($0.rounded()))%" } ?? "–")
            LabeledContent("Matches burned", value: "\(session.matchesBurned)")
        case .heartRate:
            let hrs = session.samples.map(\.hr).filter { $0 > 0 }
            LabeledContent("Now", value: session.heartRate > 0 ? "\(session.heartRate) bpm" : "–")
            LabeledContent("Average", value: hrs.isEmpty ? "–" : "\(Int((hrs.reduce(0, +) / Double(hrs.count)).rounded())) bpm")
            LabeledContent("Max", value: hrs.max().map { "\(Int($0)) bpm" } ?? "–")
            if let a = session.alpha1 { LabeledContent("DFA α1", value: String(format: "%.2f", a)) }
        }
    }

    @ViewBuilder private var thisRideChart: some View {
        if session.samples.count < 2 {
            Text("The chart fills in as you ride.").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch kind {
            case .wPrime:
                Chart {
                    ForEach(wPrimeSeries, id: \.t) { p in
                        AreaMark(x: .value("Minute", Double(p.t) / 60), y: .value("W′", p.percent))
                            .foregroundStyle(Color.brandYellow.opacity(0.35))
                        LineMark(x: .value("Minute", Double(p.t) / 60), y: .value("W′", p.percent))
                            .foregroundStyle(Color.brandYellow)
                    }
                    RuleMark(y: .value("Reserve", 50))
                        .foregroundStyle(.white.opacity(0.5))
                        .annotation(position: .top, alignment: .leading) { Text("50%").font(.caption2).foregroundStyle(.secondary) }
                    RuleMark(y: .value("Limit", 20))
                        .foregroundStyle(.red.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .leading) { Text("20%").font(.caption2).foregroundStyle(.secondary) }
                }
                .chartYScale(domain: 0...100)
                .chartYAxisLabel("%")
                .chartXAxisLabel("minutes")
            case .heartRate:
                let points = session.samples.filter { $0.hr > 0 }
                Chart(points, id: \.t) { s in
                    LineMark(x: .value("Minute", Double(s.t) / 60), y: .value("bpm", s.hr))
                        .foregroundStyle(.pink)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel("bpm")
                .chartXAxisLabel("minutes")
            }
        }
    }

    // MARK: Recent rides

    private var historyChart: some View {
        Chart(history.reversed()) { ride in
            switch kind {
            case .wPrime:
                if let w = ride.lowestWPrime {
                    BarMark(x: .value("Ride", ride.date, unit: .day), y: .value("Lowest W′", w))
                        .foregroundStyle(Color.brandYellow)
                }
            case .heartRate:
                if let avg = ride.averageHR {
                    BarMark(x: .value("Ride", ride.date, unit: .day), y: .value("Average", avg))
                        .foregroundStyle(.pink.opacity(0.6))
                }
                if let max = ride.maxHR {
                    PointMark(x: .value("Ride", ride.date, unit: .day), y: .value("Max", max))
                        .foregroundStyle(.pink)
                }
            }
        }
        .chartYAxisLabel(kind == .wPrime ? "lowest %" : "bpm (bar avg, dot max)")
    }

    private func historyRow(_ ride: PastRide) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(ride.name).lineLimit(1)
                Text(ride.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Group {
                switch kind {
                case .wPrime: Text(ride.lowestWPrime.map { "lowest \($0)%" } ?? "–")
                case .heartRate:
                    Text([ride.averageHR.map { "avg \($0)" }, ride.maxHR.map { "max \($0)" }]
                        .compactMap { $0 }.joined(separator: " · ").nilIfEmpty ?? "no heart rate")
                }
            }
            .monospacedDigit().foregroundStyle(.secondary)
        }
    }

    /// The last 10 saved rides (not this one).
    private func loadHistory() -> [PastRide] {
        let currentID = session.recorder?.ride.id
        return rideStore.rides.filter { $0.id != currentID }.prefix(10).map { ride in
            var lowest: Int?
            if kind == .wPrime {
                var m = RideMetrics(cp: ride.ftp, wPrime: Int(session.metrics.wPrime))
                var low = 1.0
                for s in rideStore.samples(for: ride) {
                    m.add(power: Double(s.power))
                    low = min(low, m.wPrimeFraction)
                }
                lowest = Int((low * 100).rounded())
            }
            return PastRide(id: ride.id, name: ride.name, date: ride.startedAt, lowestWPrime: lowest,
                            averageHR: ride.summary.averageHeartRate, maxHR: ride.summary.maxHeartRate)
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
