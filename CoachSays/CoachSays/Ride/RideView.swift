import SwiftUI
import Charts
import WorkoutCore

/// The riding screen: black, big numbers, yellow targets. Readable at a
/// glance mid-effort; controls large enough to hit with a sweaty finger.
struct RideView: View {
    @Bindable var session: RideSession
    var onClose: () -> Void
    @State private var confirmEnd = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            VStack(spacing: 16) {
                header
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        primaryTiles.frame(maxWidth: .infinity)
                        secondaryTiles(stacked: true).frame(width: geo.size.width * 0.32)
                    }
                } else {
                    primaryTiles
                    secondaryTiles(stacked: false)
                }
                intervalBanner
                RideChart(session: session)
                    .frame(maxHeight: .infinity)
                controls
            }
            .padding(20)
        }
        .background(Color.brandBlack.ignoresSafeArea())
        .onAppear {
            session.devices?.start()
            session.connect()
        }
        .confirmationDialog("End this workout?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Workout", role: .destructive) { session.end(); onClose() }
            Button("Keep Riding", role: .cancel) {}
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        #if os(iOS)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #endif
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).font(.title2.bold())
                Text(headerLine)
                    .font(.subheadline).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
            }
            Spacer()
            if session.isSimulated {
                Menu {
                    Toggle("Rider Pedaling", isOn: $session.simulatedRiderPedaling)
                } label: {
                    Text("SIMULATED TRAINER")
                        .font(.caption.bold())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().strokeBorder(Color.brandYellow, lineWidth: 1))
                        .foregroundStyle(Color.brandYellow)
                }
            }
        }
    }

    private var primaryTiles: some View {
        HStack(spacing: 16) {
            Tile(label: "POWER", value: "\(session.power)", unit: "W", size: 96,
                 detail: delta)
            Tile(label: "TARGET", value: "\(session.targetWatts)", unit: "W", size: 96,
                 tint: .brandYellow,
                 detail: session.intensity == 1 ? nil : "Intensity \(Int((session.intensity * 100).rounded()))%")
            Tile(label: "INTERVAL", value: clock(session.intervalRemaining), unit: nil, size: 96,
                 tint: .brandYellow)
        }
    }

    /// Side by side under the big tiles (portrait), stacked beside them (landscape).
    private func secondaryTiles(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Tile(label: "HEART RATE", value: "\(session.heartRate)", unit: "bpm", size: 48,
                 detail: alpha1Text, detailColor: alpha1Color)
            Tile(label: "CADENCE", value: "\(session.cadence)", unit: "rpm", size: 48)
            WPrimeTile(fraction: session.metrics.wPrimeFraction,
                       kilojoules: session.metrics.wPrimeBalance / 1000)
        }
    }

    private var delta: String? {
        guard session.power > 0, session.state == .riding else { return nil }
        let d = session.power - session.targetWatts
        return d == 0 ? "on target" : (d > 0 ? "+\(d) W" : "\(d) W")
    }

    private var intervalBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let cue = session.cue {
                Text(cue)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.brandBlack)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.brandYellow))
                    .transition(.opacity)
            }
            HStack {
                if let i = session.interval {
                    Text(displayName(i)).font(.headline)
                    Text("\(Int(i.power))% FTP").foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                if let n = session.nextInterval {
                    Text("Next: \(displayName(n)) · \(Int(n.power))% · \(Int(n.power) * session.ftp / 100) W")
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .font(.subheadline)
        }
        .animation(.easeInOut, value: session.cue)
    }

    private var controls: some View {
        HStack(spacing: 14) {
            if session.isPaused && session.state != .ready || session.state == .ready {
                Button { confirmEnd = true } label: {
                    Label(session.state == .ready ? "Cancel" : "End Workout", systemImage: "stop.fill")
                        .font(.title3.bold())
                        .frame(minWidth: 200, minHeight: 60)
                        .background(RoundedRectangle(cornerRadius: 16).strokeBorder(.red, lineWidth: 2))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            } else {
                ControlButton(systemImage: "minus", label: "Easier") { session.adjustIntensity(by: -0.01) }
                ControlButton(systemImage: "plus", label: "Harder") { session.adjustIntensity(by: 0.01) }
            }
            Button { session.autoPause.toggle() } label: {
                VStack(spacing: 2) {
                    Image(systemName: "pause.circle").font(.title2.bold())
                    Text("AUTO").font(.caption2.bold())
                }
                .frame(width: 72, height: 60)
                .background(RoundedRectangle(cornerRadius: 16)
                    .fill(session.autoPause ? Color.brandYellow : .white.opacity(0.12)))
                .foregroundStyle(session.autoPause ? Color.brandBlack : .white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Auto-pause when you stop pedaling")
            .accessibilityValue(session.autoPause ? "On" : "Off")
            Button { session.togglePause() } label: {
                Label(pauseTitle, systemImage: session.isPaused ? "play.fill" : "pause.fill")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.brandYellow))
                    .foregroundStyle(Color.brandBlack)
            }
            .buttonStyle(.plain)
        }
    }

    private var pauseTitle: String {
        switch session.state {
        case .ready: "Start"
        case .paused(auto: true): "Auto-paused · pedal or tap to resume"
        case .paused: "Resume"
        default: "Pause"
        }
    }

    /// Shown only when beat-to-beat data arrives (chest strap).
    private var alpha1Text: String? {
        guard session.hasBeatData else { return nil }
        guard let a = session.alpha1 else { return "α1 warming up (2 min)" }
        let zone = switch DFAAlpha1.zone(a) {
        case .belowAerobicThreshold: "below VT1"
        case .betweenThresholds: "VT1–VT2"
        case .aboveAnaerobicThreshold: "above VT2"
        }
        return String(format: "α1 %.2f · %@", a, zone)
    }

    private var alpha1Color: Color {
        guard let a = session.alpha1 else { return .white.opacity(0.6) }
        return switch DFAAlpha1.zone(a) {
        case .belowAerobicThreshold: .white.opacity(0.8)
        case .betweenThresholds: .brandYellow
        case .aboveAnaerobicThreshold: .orange
        }
    }

    private var headerLine: String {
        // Done-at moves later while paused, since the clock stops.
        let doneAt = Date.now.addingTimeInterval(TimeInterval(session.remaining))
            .formatted(date: .omitted, time: .shortened)
        var parts = ["\(clock(session.elapsed)) elapsed", "\(clock(session.remaining)) to go",
                     "done ~\(doneAt)", "\(session.metrics.kilojoules) kJ"]
        if let np = session.metrics.normalizedPower { parts.append("NP \(np) W") }
        return parts.joined(separator: " · ")
    }

    private func displayName(_ i: WorkoutInterval) -> String {
        i.name.isEmpty ? PowerZones.name(forPercent: i.power) : i.name
    }

    private func clock(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                  : String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct Tile: View {
    let label: String
    let value: String
    let unit: String?
    let size: CGFloat
    var tint: Color = .white
    var detail: String? = nil
    var detailColor: Color = .white.opacity(0.6)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.bold()).foregroundStyle(.white.opacity(0.55)).tracking(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .foregroundStyle(tint)
                if let unit { Text(unit).font(.title3).foregroundStyle(.white.opacity(0.55)) }
            }
            Text(detail ?? " ").font(.subheadline.weight(.semibold)).foregroundStyle(detailColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
    }
}

/// W′ balance: what's left above threshold. Yellow while there's plenty,
/// white below half, red when nearly empty.
private struct WPrimeTile: View {
    let fraction: Double
    let kilojoules: Double

    private var color: Color { fraction > 0.5 ? .brandYellow : fraction > 0.2 ? .white : .red }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("W′ BALANCE").font(.caption.bold()).foregroundStyle(.white.opacity(0.55)).tracking(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int((fraction * 100).rounded()))")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                Text("%").font(.title3).foregroundStyle(.white.opacity(0.55))
                Spacer()
                Text(String(format: "%.1f kJ", max(kilojoules, 0)))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.6))
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(color).frame(width: g.size.width * fraction)
                }
            }
            .frame(height: 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("W prime balance \(Int((fraction * 100).rounded())) percent")
    }
}

private struct ControlButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2.bold())
                .frame(width: 72, height: 60)
                .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Whole-workout target profile with power (white), heart rate (red) and
/// cadence (blue) ridden so far, and a cursor. Watts on the left axis;
/// bpm and rpm share the right axis, scaled so its top (200, or more if a
/// reading goes higher) lines up with the hardest interval, keeping the
/// lines inside the workout profile.
private struct RideChart: View {
    let session: RideSession

    var body: some View {
        let duration = max(session.timeline.duration, 1)
        let step = max(duration / 300, 1)
        let targets = stride(from: 0, through: duration, by: step).map {
            (t: $0, w: session.watts(at: $0))
        }
        let actual = session.samples.enumerated().filter { $0.offset % step == 0 }.map(\.element)
        let peak = max(Double(targets.map(\.w).max() ?? 0), actual.map(\.power).max() ?? 0)
        let leftMax = max((peak * 1.1 / 100).rounded(.up) * 100, 100)   // ticks every leftMax/4
        let topTarget = Double(max(targets.map(\.w).max() ?? 0, 1))
        let peakReading = actual.map { max($0.hr, $0.cadence) }.max() ?? 0
        let rightMax = max(200, (peakReading / 20).rounded(.up) * 20)
        let k = topTarget / rightMax               // right-axis units → watts
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                legend("Power W", .white)
                legend("Heart rate bpm", .red)
                legend("Cadence rpm", .blue)
            }
            Chart {
                ForEach(targets, id: \.t) { p in
                    AreaMark(x: .value("t", p.t), y: .value("W", p.w))
                        .foregroundStyle(Color.brandYellow.opacity(p.t <= session.elapsed ? 0.45 : 0.22))
                }
                ForEach(actual, id: \.t) { s in
                    LineMark(x: .value("t", s.t), y: .value("W", s.power), series: .value("s", "power"))
                        .foregroundStyle(.white)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                ForEach(actual, id: \.t) { s in
                    LineMark(x: .value("t", s.t), y: .value("W", s.hr * k), series: .value("s", "hr"))
                        .foregroundStyle(.red)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                ForEach(actual, id: \.t) { s in
                    LineMark(x: .value("t", s.t), y: .value("W", s.cadence * k), series: .value("s", "cadence"))
                        .foregroundStyle(.blue)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                RuleMark(x: .value("now", session.elapsed))
                    .foregroundStyle(Color.brandYellow)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartXScale(domain: 0...duration)
            .chartYScale(domain: 0...leftMax)
            .chartXAxis {
                AxisMarks(values: .stride(by: 600)) { v in
                    AxisGridLine().foregroundStyle(.white.opacity(0.1))
                    AxisValueLabel { if let s = v.as(Int.self) { Text("\(s / 60)m") } }
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .stride(by: leftMax / 4)) { v in
                    AxisGridLine().foregroundStyle(.white.opacity(0.1))
                    AxisValueLabel { if let w = v.as(Double.self) { Text("\(Int(w))") } }
                        .foregroundStyle(.white.opacity(0.5))
                }
                AxisMarks(position: .trailing, values: stride(from: 0, through: rightMax, by: 50).map { $0 * k }) { v in
                    AxisValueLabel { if let w = v.as(Double.self) { Text("\(Int((w / k).rounded()))") } }
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.05)))
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 14, height: 3)
            Text(text).font(.caption).foregroundStyle(.white.opacity(0.6))
        }
    }
}
