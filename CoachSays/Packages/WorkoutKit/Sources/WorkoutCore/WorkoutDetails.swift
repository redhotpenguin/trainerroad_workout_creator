import Foundation

public struct WorkoutDetails {
    public var workoutPoints: [WorkoutPoint]
    public var intervals: [WorkoutInterval]

    public init(workoutPoints: [WorkoutPoint], intervals: [WorkoutInterval]) {
        self.workoutPoints = workoutPoints
        self.intervals = intervals
    }
}
