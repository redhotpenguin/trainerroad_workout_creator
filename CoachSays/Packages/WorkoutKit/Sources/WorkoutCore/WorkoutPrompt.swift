import Foundation

/// "Coach says 10 min warmup, then 4x4 min @120% FTP w/ 4 min easy, then
/// 10 min cooldown": a workout in the words a rider would use to ask for it.
///
/// `describe(_:)` reads the power curve (not the interval names), finds
/// repeated sets, and names the warmup and cooldown. The text is also a
/// valid prompt for the AI workout builder, so describing a workout and
/// asking for it again gives back much the same workout.
public enum WorkoutPrompt {
    public static let lead = "Coach says"

    /// "Coach says <text>" (adds the lead unless the text already has it).
    public static func coachSays(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.lowercased().hasPrefix(lead.lowercased()) ? t : "\(lead) \(t)"
    }

    /// The part after "Coach says": a typed prompt without the lead.
    public static func stripLead(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix(lead.lowercased()) {
            t = String(t.dropFirst(lead.count))
            t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,:.…").union(.whitespaces))
        }
        return t
    }

    /// The workout as a prompt, without the "Coach says" lead. Empty when
    /// the workout has no intervals.
    public static func describe(_ details: WorkoutDetails) -> String {
        let segs = segments(WorkoutTimeline(details: details))
        guard !segs.isEmpty else { return "" }
        let blocks = toBlocks(compress(segs.map(Node.seg)))
        return render(blocks)
    }

    /// Workout descriptions synced from TrainerRoad are HTML ("<p><span>…").
    public static func plainText(fromHTML html: String) -> String {
        var s = html.replacingOccurrences(of: "<br\\s*/?>|</p>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, char) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
                               "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&rsquo;": "’", "&ndash;": "–"] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        return s.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Segments

    /// One stretch of the power curve: steady (`from == to`) or a ramp.
    struct Seg: Equatable {
        var seconds: Int
        var from: Int
        var to: Int
        var isRamp: Bool { from != to }
        var peak: Int { max(from, to) }
        /// Recovery: never above 60% FTP.
        var isEasy: Bool { peak <= 60 }

        func matches(_ o: Seg) -> Bool {
            if isEasy && o.isEasy { return abs(seconds - o.seconds) <= max(5, seconds / 10) }
            return abs(seconds - o.seconds) <= max(3, seconds / 20) && abs(from - o.from) <= 2 && abs(to - o.to) <= 2
        }
    }

    static func segments(_ timeline: WorkoutTimeline) -> [Seg] {
        var out: [Seg] = []
        let pts = timeline.points
        guard pts.count >= 2 else { return [] }
        for (a, b) in zip(pts, pts.dropFirst()) {
            // Whole seconds from absolute times, so rounding doesn't drift.
            let secs = Int(b.seconds.rounded()) - Int(a.seconds.rounded())
            guard secs >= 1 else { continue }
            var seg = Seg(seconds: secs, from: Int(a.percent.rounded()), to: Int(b.percent.rounded()))
            if seg.isEasy { seg.from = min(seg.from, seg.to); seg.to = seg.from }   // recovery: one number
            if let last = out.last, last.isEasy && seg.isEasy || !last.isRamp && !seg.isRamp && last.from == seg.from {
                // Same steady power continues, or more recovery (45% then
                // 50% is just "easy").
                if seg.isEasy, seg.seconds > last.seconds { out[out.count - 1].from = seg.from; out[out.count - 1].to = seg.from }
                out[out.count - 1].seconds += secs
            } else if let last = out.last, last.isRamp, seg.isRamp, last.to == seg.from,
                      (last.to - last.from).signum() == (seg.to - seg.from).signum(),
                      abs(Double(last.to - last.from) / Double(last.seconds)
                          - Double(seg.to - seg.from) / Double(seg.seconds)) < 0.01 {
                out[out.count - 1].seconds += secs   // one ramp drawn as several points
                out[out.count - 1].to = seg.to
            } else {
                out.append(seg)
            }
        }
        // A few seconds of ramp between two steps is a transition, not a
        // part of the workout: give its time to the step after it.
        var cleaned: [Seg] = []
        var carry = 0
        for (n, s) in out.enumerated() {
            if s.isRamp, s.seconds <= 5, n + 1 < out.count { carry += s.seconds; continue }
            var s = s
            s.seconds += carry
            carry = 0
            if let last = cleaned.last, last.isEasy && s.isEasy || !last.isRamp && !s.isRamp && last.from == s.from {
                cleaned[cleaned.count - 1].seconds += s.seconds
            } else {
                cleaned.append(s)
            }
        }
        return cleaned
    }

    // MARK: Repeats

    indirect enum Node: Equatable {
        case seg(Seg)
        case rep(Int, [Node])

        var seconds: Int {
            switch self {
            case .seg(let s): s.seconds
            case .rep(let n, let unit): n * unit.reduce(0) { $0 + $1.seconds }
            }
        }

        func matches(_ o: Node) -> Bool {
            switch (self, o) {
            case (.seg(let a), .seg(let b)): a.matches(b)
            case (.rep(let n, let u), .rep(let m, let v)):
                n == m && u.count == v.count && zip(u, v).allSatisfy { $0.matches($1) }
            default: false
            }
        }

        var easySeg: Seg? { if case .seg(let s) = self, s.isEasy { s } else { nil } }
    }

    /// Run-length compression: the longest stretch made of one repeated
    /// unit becomes `.rep(count, unit)`; units are compressed again, so
    /// 4 × (10 × 30/30, 4 min easy) nests.
    static func compress(_ items: [Node]) -> [Node] {
        var out: [Node] = []
        var i = 0
        while i < items.count {
            var best = (unit: 0, count: 1)
            let maxUnit = (items.count - i) / 2
            if maxUnit >= 1 {
                for unit in 1...maxUnit {
                    var count = 1
                    while i + (count + 1) * unit <= items.count,
                          (0..<unit).allSatisfy({ items[i + count * unit + $0].matches(items[i + $0]) }) {
                        count += 1
                    }
                    if count >= 2, unit * count > best.unit * best.count { best = (unit, count) }
                }
            }
            if best.count >= 2 {
                out.append(.rep(best.count, compress(Array(items[i..<(i + best.unit)]))))
                i += best.unit * best.count
            } else {
                out.append(items[i])
                i += 1
            }
        }
        return out
    }

    // MARK: Blocks

    /// `count` × `work`, with `rest` between (and after the last one if
    /// `restAfterLast`).
    struct WorkSet {
        var count: Int
        var work: [Node]
        var rest: Seg?
        var restAfterLast: Bool
        var seconds: Int {
            count * work.reduce(0) { $0 + $1.seconds }
                + (rest?.seconds ?? 0) * (restAfterLast ? count : count - 1)
        }
    }

    enum Block {
        case single(Seg)
        case set(WorkSet)

        var peak: Int {
            switch self {
            case .single(let s): s.peak
            case .set(let w): w.work.map(Self.peak).max() ?? 0
            }
        }

        private static func peak(_ n: Node) -> Int {
            switch n {
            case .seg(let s): s.peak
            case .rep(_, let u): u.map(peak).max() ?? 0
            }
        }
    }

    static func toBlocks(_ nodes: [Node]) -> [Block] {
        var blocks: [Block] = []
        var i = 0
        while i < nodes.count {
            let node = nodes[i]
            i += 1
            guard case .rep(let k, let unit) = node else {
                if case .seg(let s) = node { blocks.append(.single(s)) }
                else { blocks.append(.set(WorkSet(count: 1, work: [node], rest: nil, restAfterLast: false))) }
                continue
            }
            var set: WorkSet
            if unit.count >= 2, let rest = unit.last?.easySeg {
                set = WorkSet(count: k, work: Array(unit.dropLast()), rest: rest, restAfterLast: true)
            } else if unit.count >= 2, let rest = unit.first?.easySeg {
                // easy, work, easy, work… : the first easy belongs before the set.
                blocks.append(.single(rest))
                set = WorkSet(count: k, work: Array(unit.dropFirst()), rest: rest, restAfterLast: false)
            } else {
                set = WorkSet(count: k, work: unit, rest: nil, restAfterLast: false)
            }
            // The last rep often has no recovery of its own (the cooldown follows).
            if set.restAfterLast, i + set.work.count <= nodes.count,
               zip(set.work, nodes[i..<(i + set.work.count)]).allSatisfy({ $0.matches($1) }) {
                set.count += 1
                set.restAfterLast = false
                i += set.work.count
            }
            if set.restAfterLast, let rest = set.rest {
                set.restAfterLast = false
                blocks.append(.set(set))
                blocks.append(.single(rest))
            } else {
                blocks.append(.set(set))
            }
        }
        return blocks
    }

    // MARK: Words

    static func render(_ blocks: [Block]) -> String {
        let isEffort: (Block) -> Bool = { b in
            switch b {
            case .set: true
            case .single(let s): (s.peak >= 85 && s.seconds >= 180) || (s.peak >= 76 && s.seconds >= 600)
            }
        }
        // Warmup: everything before the first real effort (a set, or 3+ min
        // at tempo or harder). Short hard bits in it are openers.
        var start = blocks.firstIndex(where: isEffort) ?? blocks.count
        // Cooldown: only easy riding after the last effort.
        var end = (blocks.lastIndex(where: { isEffort($0) || $0.peak >= 76 }) ?? -1) + 1
        if start >= end {   // no efforts: a steady ride; keep it whole
            start = 0
            end = blocks.count
        }
        let warm = blocks[..<start], main = blocks[start..<end], cool = blocks[end...]
        var parts: [String] = []
        if !warm.isEmpty {
            let secs = warm.reduce(0) { $0 + seconds($1) }
            let openers = warm.contains { $0.peak >= 100 }
            parts.append("\(minutes(secs)) warmup" + (openers ? " with openers" : ""))
        }
        parts += main.map(phrase)
        if !cool.isEmpty {
            parts.append("\(minutes(cool.reduce(0) { $0 + seconds($1) })) cooldown")
        }
        return parts.joined(separator: ", then ")
    }

    private static func seconds(_ b: Block) -> Int {
        switch b {
        case .single(let s): s.seconds
        case .set(let w): w.seconds
        }
    }

    static func phrase(_ b: Block) -> String {
        switch b {
        case .single(let s):
            return s.isEasy ? "\(duration(s.seconds)) easy" : steady(s, ftp: true)
        case .set(let w):
            var text: String
            if w.work.count == 1, case .seg(let s) = w.work[0] {
                text = w.count == 1 ? steady(s, ftp: true)
                    : "\(w.count)x\(duration(s.seconds)) " + (s.isRamp ? "ramps \(s.from)–\(s.to)% FTP" : "@\(s.from)% FTP")
            } else if w.work.count == 1, case .rep = w.work[0] {
                let inner = w.work[0]
                text = (w.count == 1 ? "" : "\(w.count)x") + "\(duration(inner.seconds)) of \(alternation(inner))"
            } else if w.rest == nil, w.work.allSatisfy({ if case .seg = $0 { true } else { false } }) {
                // 10 × (30 s @120%, 30 s @75%) with no recovery: one block of alternations.
                text = "\(duration(w.seconds)) of \(alternation(.rep(w.count, w.work)))"
            } else {
                text = "\(w.count)x (" + w.work.map(nodePhrase).joined(separator: ", ") + ")"
            }
            if let r = w.rest, w.count > 1 { text += " w/ \(duration(r.seconds)) easy" }
            return text
        }
    }

    /// "30s @120% / 30s @75%"
    private static func alternation(_ n: Node) -> String {
        guard case .rep(_, let unit) = n else { return nodePhrase(n) }
        return unit.map(nodePhrase).joined(separator: " / ")
    }

    private static func nodePhrase(_ n: Node) -> String {
        switch n {
        case .seg(let s): s.isEasy ? "\(duration(s.seconds)) easy" : steady(s, ftp: false)
        case .rep(let k, let unit): "\(k)x (" + unit.map(nodePhrase).joined(separator: ", ") + ")"
        }
    }

    private static func steady(_ s: Seg, ftp: Bool) -> String {
        let unit = ftp ? "% FTP" : "%"
        return s.isRamp ? "\(duration(s.seconds)) ramp \(s.from)–\(s.to)\(unit)"
                        : "\(duration(s.seconds)) @\(s.from)\(unit)"
    }

    /// Warmups and cooldowns, to the minute.
    private static func minutes(_ s: Int) -> String {
        s < 90 ? duration(s) : "\(Int((Double(s) / 60).rounded())) min"
    }

    /// "30s", "4 min", "1:30", "90 min".
    static func duration(_ s: Int) -> String {
        if s < 60 { return s < 8 ? "\(s)s" : "\((s + 2) / 5 * 5)s" }   // 21 s → 20s
        let rounded = (s + 2) / 5 * 5   // 1:59 or 2:01 → 2 min
        if rounded % 60 == 0 { return "\(rounded / 60) min" }
        if s >= 600 { return "\(Int((Double(s) / 60).rounded())) min" }
        return String(format: "%d:%02d", rounded / 60, rounded % 60)
    }
}
