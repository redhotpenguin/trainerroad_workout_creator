import Foundation

public struct CuePoint: Identifiable {
    public var id: UUID = UUID()
    // Seconds from the owning interval's start. Converted to absolute workout
    // seconds only at the MRC boundary (parse/write).
    public var offsetSeconds: Int
    public var durationSeconds: Int
    public var text: String
    // TR's MRC cue rows have trailing font/color fields (e.g. "8\t0\t0\t72\t16777215\t0").
    // We don't model them individually; preserve verbatim for round-trip fidelity
    // and default-fill for new cues so TR keeps rendering them.
    public var formatSuffix: String = "8\t0\t0\t72\t16777215\t0"

    public init(id: UUID = UUID(), offsetSeconds: Int, durationSeconds: Int = 10, text: String,
                formatSuffix: String = "8\t0\t0\t72\t16777215\t0") {
        self.id = id
        self.offsetSeconds = offsetSeconds
        self.durationSeconds = durationSeconds
        self.text = text
        self.formatSuffix = formatSuffix
    }
}
