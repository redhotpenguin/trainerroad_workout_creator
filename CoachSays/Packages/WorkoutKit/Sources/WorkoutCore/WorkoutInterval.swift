import Foundation

public struct WorkoutInterval: Identifiable {
    public var id: UUID = UUID()
    public var startSeconds: Int
    public var endSeconds: Int
    public var name: String
    public var power: Double = 50   // % FTP target for this interval
    public var cues: [CuePoint] = []

    public init(id: UUID = UUID(), startSeconds: Int, endSeconds: Int, name: String,
                power: Double = 50, cues: [CuePoint] = []) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.name = name
        self.power = power
        self.cues = cues
    }
}
