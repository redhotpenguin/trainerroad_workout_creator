import SwiftUI
import Charts
import WorkoutCore
import TrainerKit

/// The riding screen: black, big numbers, yellow targets. Readable at a
/// glance mid-effort; controls large enough to hit with a sweaty finger.
struct RideView: View {
    @Bindable var session: RideSession
    var onClose: () -> Void
    @State private var confirmEnd = false
    /// W′ or heart-rate detail sheet; the ride keeps going under it.
    @State private var metricDetail: RideMetricKind?
    #if os(macOS)
    @State private var napGuard: NSObjectProtocol?
    #endif

    var body: some View {
        // A ride of a minute or more ends on its summary card.
        if let finished = session.finished {
            RideSummaryView(ride: finished.ride, samples: finished.samples, onDone: onClose)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.brandBlack.ignoresSafeArea())
                .preferredColorScheme(.dark)
        } else {
            riding
        }
    }

    private var riding: some View {
        GeometryReader { geo in
            // Big numbers grow with the window; the small row is half size.
            let big = min(max(min(geo.size.width / 11, geo.size.height / 8), 56), 150)
            VStack(spacing: 16) {
                header
                primaryTiles(size: big)
                secondaryTiles(size: max(big * 0.5, 34))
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
        .onDisappear { session.devices?.releaseControl() }
        #if DEBUG
        // Screenshots: `-rideDemoDetail wPrime|heartRate` opens that sheet.
        .onAppear {
            metricDetail = UserDefaults.standard.string(forKey: "rideDemoDetail").flatMap(RideMetricKind.init)
        }
        #endif
        .sheet(item: $metricDetail) { kind in
            RideMetricDetail(kind: kind, session: session)
        }
        .confirmationDialog("End this workout?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Workout", role: .destructive) {
                session.end()
                if session.finished == nil { onClose() }   // too short to save: nothing to show
            }
            Button("Keep Riding", role: .cancel) {}
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        #if os(iOS)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #else
        // Keeps the ride clock and ERG on time when another window is in
        // front (App Nap would throttle them) and the display awake.
        .onAppear {
            napGuard = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Riding a workout")
        }
        .onDisappear {
            if let napGuard { ProcessInfo.processInfo.endActivity(napGuard) }
            napGuard = nil
        }
        #endif
    }

    // MARK: Pieces

    /// Logo, workout name with time to go, then the device indicators.
    private var header: some View {
        HStack(spacing: 14) {
            CoachSaysIcon(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).font(.title2.bold()).lineLimit(1)
                Text(headerLine)
                    .font(.subheadline).foregroundStyle(.white.opacity(0.6)).monospacedDigit()
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            if let devices = session.devices { DeviceStatusBar(devices: devices) }
            if session.trainerDropped {
                Text("TRAINER NOT RESPONDING")
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().strokeBorder(Color.red, lineWidth: 1))
                    .foregroundStyle(.red)
                    .help("The trainer stopped sending data; the ride pauses until it's back.")
            } else if session.isSimulated {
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

    private func primaryTiles(size: CGFloat) -> some View {
        HStack(spacing: 16) {
            PowerTargetTile(power: session.power, target: session.targetWatts, size: size,
                            detail: [delta, session.intensity == 1 ? nil
                                     : "Intensity \(Int((session.intensity * 100).rounded()))%"]
                                .compactMap { $0 }.joined(separator: " · "))
            Tile(label: "CADENCE", value: "\(session.cadence)", unit: "rpm", size: size)
            Tile(label: "INTERVAL", value: clock(session.intervalRemaining), unit: nil, size: size,
                 tint: .brandYellow)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A shorter row under the big tiles, all the same height.
    private func secondaryTiles(size: CGFloat) -> some View {
        HStack(spacing: 16) {
            Button { metricDetail = .heartRate } label: {
                Tile(label: "HEART RATE", value: "\(session.heartRate)", unit: "bpm", size: size,
                     detail: alpha1Text, detailColor: alpha1Color)
            }
            .buttonStyle(.plain)
            .help("Heart rate: what it means, this ride and recent rides")
            Button { metricDetail = .wPrime } label: {
                WPrimeTile(fraction: session.metrics.wPrimeFraction,
                           kilojoules: session.metrics.wPrimeBalance / 1000, size: size,
                           zone: session.wPrimeZone, outlook: session.wPrimeOutlook)
            }
            .buttonStyle(.plain)
            .help("W′ balance: what it means, this ride and recent rides")
            Tile(label: "ELAPSED", value: clock(session.elapsed), unit: nil, size: size,
                 detail: "of \(clock(session.timeline.duration)) · done ~\(doneAt)")
        }
        .fixedSize(horizontal: false, vertical: true)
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
                ControlButton(systemImage: "minus", label: "Easier") { session.adjustIntensity(by: -$0 / 100) }
                ControlButton(systemImage: "plus", label: "Harder") { session.adjustIntensity(by: $0 / 100) }
            }
            if !session.isSimulated {
                ToggleTile(isOn: $session.ergEnabled, systemImage: "bolt.circle", label: "ERG",
                           help: "Trainer holds the target power")
            }
            ToggleTile(isOn: $session.autoPause, systemImage: "pause.circle", label: "AUTO",
                       help: "Auto-pause when you stop pedaling")
            if let devices = session.devices, devices.fanState.isConnected {
                FanTile(session: session, devices: devices)
            }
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
        var zone = (session.alpha1Zone ?? DFAAlpha1.zone(a)).shortName
        if let next = session.alpha1ZoneHeadingTo { zone += " → " + next.shortName }
        return String(format: "α1 %.2f · %@", a, zone)
    }

    private var alpha1Color: Color {
        guard let a = session.alpha1 else { return .white.opacity(0.6) }
        return (session.alpha1Zone ?? DFAAlpha1.zone(a)).color
    }

    /// Clock time the workout will finish; moves later while paused.
    private var doneAt: String {
        Date.now.addingTimeInterval(TimeInterval(session.remaining))
            .formatted(date: .omitted, time: .shortened)
    }

    private var headerLine: String {
        var parts = ["\(clock(session.remaining)) to go", "\(session.metrics.kilojoules) kJ"]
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

/// Diagnostics across the top of the ride: each chosen device, how it's
/// linked, its connection state and its latest value. Updates every second
/// with the ride.
private struct DeviceStatusBar: View {
    let devices: DeviceManager

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips(compact: false)
            chips(compact: true)
        }
        .font(.caption.monospacedDigit())
    }

    private func chips(compact: Bool) -> some View {
        HStack(spacing: 8) {
            chip("Trainer", systemImage: "bicycle", name: devices.trainerName, state: devices.trainerState,
                 link: trainerLink, value: trainerValue, live: devices.hasLiveTrainer, compact: compact)
            chip("Heart rate", systemImage: "heart.fill", name: devices.heartRateName, state: devices.heartRateState,
                 link: devices.heartRateID == nil ? nil : "BT",
                 value: devices.freshHeartRate.map { "\($0) bpm" + (devices.hasBeatToBeat ? " · RR" : "") },
                 live: devices.freshHeartRate != nil, compact: compact)
            chip("Fan", systemImage: "fan.fill", name: devices.fanName, state: devices.fanState,
                 link: devices.fanID == nil ? nil : "BT",
                 value: devices.fanStatus.map { "\($0.speed)%" }, live: devices.fanStatus != nil,
                 compact: compact)
        }
        .fixedSize()
    }

    private var trainerLink: String? {
        switch devices.trainer {
        case .wifi: "Wi-Fi"
        case .bluetooth: "BT"
        case nil: nil
        }
    }

    private var trainerValue: String? {
        guard let r = devices.freshReading else { return nil }
        var parts: [String] = []
        if let p = r.power { parts.append("\(p) W") }
        if let c = r.cadence { parts.append("\(Int(c)) rpm") }
        if let erg = devices.ergTarget { parts.append("ERG \(erg)") }
        return parts.joined(separator: " · ")
    }

    private func chip(_ kind: String, systemImage: String, name: String?, state: ConnectionState,
                      link: String?, value: String?, live: Bool, compact: Bool) -> some View {
        let (color, status): (Color, String) = switch state {
        case _ where name == nil: (.gray, "not set up")
        case .connected where live: (.green, value ?? "connected")
        case .connected: (.yellow, "connected, no data")
        case .connecting: (.yellow, "connecting…")
        case .disconnected: (.gray, "disconnected")
        case .failed(let why): (.red, why)
        }
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Image(systemName: systemImage).foregroundStyle(.white.opacity(0.7))
            if !compact {
                Text(name ?? kind).fontWeight(.semibold).lineLimit(1)
                if let link { Text(link).foregroundStyle(.white.opacity(0.5)) }
            }
            // Compact: just the value (or a short state).
            Text(compact && !(state.isConnected && live) ? shortStatus(state, set: name != nil) : status)
                .foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Color.white.opacity(0.08)))
        .help("\(kind): \(name ?? "not set up")\(link.map { " (\($0))" } ?? "") · \(status)")
        .accessibilityElement(children: .combine)
    }

    private func shortStatus(_ state: ConnectionState, set: Bool) -> String {
        guard set else { return "–" }
        return switch state {
        case .connected: "no data"
        case .connecting: "…"
        case .disconnected: "off"
        case .failed: "failed"
        }
    }
}

/// Power and target in one tile: what you're doing, big and white, and
/// what the workout asks for beside it in yellow.
private struct PowerTargetTile: View {
    let power: Int
    let target: Int
    let size: CGFloat
    var detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("POWER").font(.caption.bold()).foregroundStyle(.white.opacity(0.55)).tracking(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(power)")
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                Text("W").font(.title3).foregroundStyle(.white.opacity(0.55))
            }
            // Target on its own line so power keeps its full size.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("TARGET").font(.caption.bold()).tracking(1).foregroundStyle(Color.brandYellow.opacity(0.8))
                Text("\(target) W")
                    .font(.system(size: max(size * 0.32, 20), weight: .bold, design: .rounded))
                    .foregroundStyle(Color.brandYellow)
                if !detail.isEmpty {
                    Text(detail).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power \(power) watts, target \(target) watts")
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
    }
}

/// W′ balance: what's left above threshold. Yellow while there's plenty,
/// white below half, red when nearly empty.
private struct WPrimeTile: View {
    let fraction: Double
    let kilojoules: Double
    var size: CGFloat = 48
    var zone: WPrimeZone = .fresh
    /// "empty in 1:10", "90% in 2:30"…
    var outlook: String?

    private var color: Color { zone.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("W′ BALANCE").font(.caption.bold()).foregroundStyle(.white.opacity(0.55)).tracking(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int((fraction * 100).rounded()))")
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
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
            Text([zone.shortName, outlook].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline.weight(.semibold)).foregroundStyle(color)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("W prime balance \(Int((fraction * 100).rounded())) percent")
    }
}

/// Easier/Harder. A tap steps 1%; holding repeats, 5% at a time and then
/// 10% after three steps. `step` gets percentage points.
private struct ControlButton: View {
    let systemImage: String
    let label: String
    let step: (Double) -> Void
    @State private var holdTask: Task<Void, Never>?
    @State private var repeated = false

    static let holdDelay = Duration.milliseconds(450)
    static let repeatEvery = Duration.milliseconds(450)

    var body: some View {
        Image(systemName: systemImage)
            .font(.title2.bold())
            .frame(width: 72, height: 60)
            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(holdTask == nil ? 0.12 : 0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .onLongPressGesture(minimumDuration: 3600, maximumDistance: 60, perform: {}) { pressing in
                pressing ? begin() : finish()
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { step(1) }
            .help("\(label): tap for 1%, hold for 5% then 10% steps")
    }

    private func begin() {
        repeated = false
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: Self.holdDelay)
            var n = 0
            while !Task.isCancelled {
                repeated = true
                step(n < 3 ? 5 : 10)
                n += 1
                try? await Task.sleep(for: Self.repeatEvery)
            }
        }
    }

    private func finish() {
        holdTask?.cancel()
        holdTask = nil
        if !repeated { step(1) }   // a tap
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
                // Strips along the bottom: α1 zone (easy / AeT–AnT / AnT+)
                // at the very bottom when there's beat data, W′ state above it.
                let a1 = hasAlpha1
                // Dark band so the strips don't melt into the yellow workout.
                RectangleMark(xStart: .value("t", 0), xEnd: .value("t", duration),
                              yStart: .value("W", 0), yEnd: .value("W", leftMax * (a1 ? 0.09 : 0.045)))
                    .foregroundStyle(Color.brandBlack)
                ForEach(actual.filter { $0.alpha1 != nil }, id: \.t) { s in
                    RectangleMark(xStart: .value("t", s.t), xEnd: .value("t", s.t + step),
                                  yStart: .value("W", 0), yEnd: .value("W", leftMax * 0.035))
                        .foregroundStyle(DFAAlpha1.zone(s.alpha1!).color)
                }
                ForEach(wPrimeStrip(step: step), id: \.t) { p in
                    RectangleMark(xStart: .value("t", p.t), xEnd: .value("t", p.t + step),
                                  yStart: .value("W", leftMax * (a1 ? 0.045 : 0)),
                                  yEnd: .value("W", leftMax * (a1 ? 0.08 : 0.035)))
                        .foregroundStyle(p.zone.color.opacity(p.zone == .digging ? 0.8 : 1))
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
            // Key for the two strips along the bottom: W′ above, α1 below it.
            HStack(spacing: 14) {
                Text("W′").font(.caption.bold()).foregroundStyle(.white.opacity(0.6))
                ForEach(WPrimeZone.allCases, id: \.self) { z in legend(z.shortName, z.color) }
                if hasAlpha1 {
                    Text("α1").font(.caption.bold()).foregroundStyle(.white.opacity(0.6)).padding(.leading, 10)
                    ForEach(DFAAlpha1.Zone.all, id: \.self) { z in legend(z.shortName, z.color) }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.05)))
    }

    private var hasAlpha1: Bool { session.samples.contains { $0.alpha1 != nil } }

    /// W′ state every `step` seconds, replaying the ride's power.
    private func wPrimeStrip(step: Int) -> [(t: Int, zone: WPrimeZone)] {
        var m = RideMetrics(cp: session.ftp, wPrime: Int(session.metrics.wPrime))
        var out: [(t: Int, zone: WPrimeZone)] = []
        for (i, s) in session.samples.enumerated() {
            m.add(power: s.power)
            if i % step == 0 { out.append((s.t, WPrimeZone.zone(m.wPrimeFraction))) }
        }
        return out
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 14, height: 3)
            Text(text).font(.caption).foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// A small on/off button in the control row (ERG, AUTO).
private struct ToggleTile: View {
    @Binding var isOn: Bool
    let systemImage: String
    let label: String
    let help: String

    var body: some View {
        Button { isOn.toggle() } label: {
            VStack(spacing: 2) {
                Image(systemName: systemImage).font(.title2.bold())
                Text(label).font(.caption2.bold())
            }
            .frame(width: 72, height: 60)
            .background(RoundedRectangle(cornerRadius: 16)
                .fill(isOn ? Color.brandYellow : .white.opacity(0.12)))
            .foregroundStyle(isOn ? Color.brandBlack : .white)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// The Headwind. Each click steps Off → 25 → 50 → 75 → 100 % → Power →
/// Heart Rate → Effort → Off. Right-click (long-press on iPad) lists them
/// all to jump straight to one.
private struct FanTile: View {
    @Bindable var session: RideSession
    let devices: DeviceManager

    enum Mode: Hashable {
        case speed(Int)
        case follow(FanAuto.Source)
    }
    static let cycle: [Mode] = [.speed(0), .speed(25), .speed(50), .speed(75), .speed(100),
                                .follow(.power), .follow(.heartRate), .follow(.effort)]

    var body: some View {
        let speed = devices.fanStatus?.speed ?? 0
        Button { apply(next(after: current(speed: speed))) } label: {
            VStack(spacing: 2) {
                Image(systemName: "fan").font(.title2.bold())
                Text(caption(speed: speed)).font(.caption2.bold()).monospacedDigit()
            }
            .frame(width: 84, height: 60)
            .background(RoundedRectangle(cornerRadius: 16)
                .fill(speed > 0 ? Color.brandYellow : .white.opacity(0.12)))
            .foregroundStyle(speed > 0 ? Color.brandBlack : .white)
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .contextMenu {
            ForEach(Self.cycle, id: \.self) { m in
                Button { apply(m) } label: {
                    if m == current(speed: speed) { Label(title(m), systemImage: "checkmark") } else { Text(title(m)) }
                }
            }
        }
        .help("Fan: click for the next setting, right-click for all")
        .accessibilityLabel("Fan")
        .accessibilityValue(caption(speed: speed))
        .accessibilityHint("Steps to the next fan setting")
    }

    private func current(speed: Int) -> Mode {
        session.fanFollows.map(Mode.follow) ?? .speed(speed)
    }

    /// The next setting; a speed not in the list (set from Devices) steps
    /// to the next one above it.
    private func next(after m: Mode) -> Mode {
        if let i = Self.cycle.firstIndex(of: m) { return Self.cycle[(i + 1) % Self.cycle.count] }
        if case .speed(let s) = m, let up = Self.cycle.first(where: { if case .speed(let c) = $0 { c > s } else { false } }) {
            return up
        }
        return .speed(0)
    }

    private func apply(_ m: Mode) {
        switch m {
        case .speed(let s): session.setFanSpeed(s)
        case .follow(let source): session.fanFollows = source
        }
    }

    private func title(_ m: Mode) -> String {
        switch m {
        case .speed(0): "Off"
        case .speed(let s): "\(s)%"
        case .follow(.power): "Follow Power"
        case .follow(.heartRate): "Follow Heart Rate"
        case .follow(.effort): "Follow Effort"
        }
    }

    private func caption(speed: Int) -> String {
        switch session.fanFollows {
        case .power: "PWR \(speed)%"
        case .heartRate: "HR \(speed)%"
        case .effort: "EFF \(speed)%"
        case nil: speed == 0 ? "FAN OFF" : "FAN \(speed)%"
        }
    }
}
