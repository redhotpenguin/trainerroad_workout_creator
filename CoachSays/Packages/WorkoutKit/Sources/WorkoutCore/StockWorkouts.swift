import Foundation

/// Workouts every library starts with. Fixed GUIDs, so the copies made on
/// each device are the same workout to iCloud sync.
public enum StockWorkouts {
    public struct Stock: Sendable {
        public let guid: String
        public let name: String
        public let description: String
        public let prompt: String
        /// (seconds, % FTP) steady steps.
        public let steps: [(Int, Double)]
    }

    /// Recovery rides: Active Recovery is under 56% FTP, so 55%, with five
    /// minutes at 45% to start and finish.
    public static let all: [Stock] = [30, 45, 60].map { minutes in
        Stock(guid: String(format: "C0AC4545-0000-4000-8000-0000000000%02d", minutes),
              name: "Easy \(minutes)",
              description: "Recovery ride: \(minutes) minutes of easy spinning at 55% FTP (Active Recovery), 85–95 rpm. "
                + "Conversational effort; you should finish fresher than you started.",
              prompt: "\(minutes) min easy recovery ride @55% FTP",
              steps: [(300, 45), ((minutes - 10) * 60, 55), (300, 45)])
    }

    /// An unsaved workout for `stock`, owned by `memberID`.
    public static func workout(_ stock: Stock, memberID: Int) -> WorkoutFile {
        var t = 0
        var points: [WorkoutPoint] = []
        var intervals: [WorkoutInterval] = []
        for (secs, pct) in stock.steps {
            points += [WorkoutPoint(minutes: Double(t) / 60, ftpPercent: pct),
                       WorkoutPoint(minutes: Double(t + secs) / 60, ftpPercent: pct)]
            intervals.append(WorkoutInterval(startSeconds: t, endSeconds: t + secs, name: "", power: pct))
            t += secs
        }
        let details = WorkoutDetails(workoutPoints: points, intervals: PowerZones.autoName(intervals))
        var w = WorkoutFile.make(name: stock.name, description: stock.description, details: details, memberID: memberID)
        w.workoutGUID = stock.guid
        w.coachPrompt = stock.prompt
        return w
    }
}
