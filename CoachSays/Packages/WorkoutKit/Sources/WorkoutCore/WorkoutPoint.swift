import Foundation

public struct WorkoutPoint: Hashable {
    public var minutes: Double
    public var ftpPercent: Double

    public init(minutes: Double, ftpPercent: Double) {
        self.minutes = minutes
        self.ftpPercent = ftpPercent
    }
}
