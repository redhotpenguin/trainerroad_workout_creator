import Foundation

/// Coggan 7-level power zones (by % FTP) and the editor's automatic
/// interval names ("<Zone> <N>").
public enum PowerZones {
    // Coggan / TrainingPeaks 7-level power training zones.
    public static let names = [
        "Active Recovery", "Endurance", "Tempo",
        "Lactate Threshold", "VO2 Max", "Anaerobic Capacity", "Neuromuscular"
    ]

    public static func name(forPercent power: Double) -> String {
        switch power {
        case ..<56:     return "Active Recovery"
        case 56..<76:   return "Endurance"
        case 76..<91:   return "Tempo"
        case 91..<106:  return "Lactate Threshold"
        case 106..<121: return "VO2 Max"
        case 121..<151: return "Anaerobic Capacity"
        default:        return "Neuromuscular"
        }
    }

    public static func isAutoIntervalName(_ name: String) -> Bool {
        if name.isEmpty { return true }
        for zone in names {
            if name == zone { return true }
            let prefix = "\(zone) "
            if name.hasPrefix(prefix),
               Int(name.dropFirst(prefix.count)) != nil {
                return true
            }
        }
        return false
    }

    /// Names unnamed intervals "<Zone> <N>" in time order, leaving custom
    /// names alone (they still count toward the sequence).
    public static func autoName(_ intervals: [WorkoutInterval]) -> [WorkoutInterval] {
        var byStart = intervals.sorted { $0.startSeconds < $1.startSeconds }
        var counts: [String: Int] = [:]
        for i in byStart.indices {
            let zone = name(forPercent: byStart[i].power)
            counts[zone, default: 0] += 1
            if isAutoIntervalName(byStart[i].name) { byStart[i].name = "\(zone) \(counts[zone]!)" }
        }
        return byStart
    }
}
