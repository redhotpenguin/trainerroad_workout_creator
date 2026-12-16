#if os(macOS)
import AppKit
import WorkoutCore
import Persistence
import TrainerRoadSync

/// File ▸ Export actions (Mac only): pick a location, write files, report.
enum WorkoutExportActions {
    /// Writes every workout as .zwo / .mrc (/ .erg) plus workouts.json into a
    /// new "Coach Says Export <date>" folder inside the chosen directory.
    static func exportAll(_ store: WorkoutStore) {

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose where to save the exported workouts"
        guard panel.runModal() == .OK, let parent = panel.url else { return }

        let stamp = Date().formatted(.iso8601.year().month().day())
        let folder = parent.appendingPathComponent("Coach Says Export \(stamp)", isDirectory: true)
        let ftp = AppSettings.ftp

        let alert = NSAlert()
        do {
            let summary = try WorkoutExporter.exportAll(store.workoutList, to: folder,
                                                        ftp: ftp > 0 ? ftp : nil)
            alert.messageText = "Exported \(summary.written) workouts"
            var info = "Zwift (.zwo), MRC (.mrc)\(ftp > 0 ? ", ERG at \(ftp) W" : "") and workouts.json saved to \(folder.path)."
            if !summary.failed.isEmpty {
                alert.alertStyle = .warning
                info += "\n\nCould not export: " + summary.failed.joined(separator: ", ")
            }
            alert.informativeText = info
            alert.addButton(withTitle: "Show in Finder")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([folder])
            }
        } catch {
            alert.alertStyle = .critical
            alert.messageText = "Export failed"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    static func exportCurrentMRC(_ store: WorkoutStore) {
        guard let workout = store.currentWorkout,
              let details = store.currentDetails
        else { return }

        let mrc = MRCWriter.write(
            name: workout.name,
            intensityFactor: workout.intensityFactor / 100,
            tss: workout.tss,
            memberID: workout.memberID,
            details: details,
            restThreshold: workout.intervalRestThreshold ?? 50
        )

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "mrc")!]
        panel.nameFieldStringValue = "\(workout.name).mrc"
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? mrc.write(to: url, atomically: true, encoding: .utf8)
    }

    #if DEBUG
    static func dumpAll(_ store: WorkoutStore) {
        print("\n========== WORKOUT DUMP (\(store.workoutList.count)) ==========")
        for workout in store.workoutList {
            dump(workout: workout)
        }
        print("============================================\n")
    }

    private static func dump(workout: WorkoutFile) {
        print("\n--- \(workout.name) (id=\(workout.id ?? -1)) ---")
        print("  Duration: \(workout.duration)s (\(Int(workout.duration)/60)m \(Int(workout.duration)%60)s)")
        print("  TSS: \(workout.tss)  IF: \(workout.intensityFactor)")
        print("  IsActive=\(workout.isActive)  IsDirty=\(workout.isDirty)")

        guard let contents = workout.fileContents else {
            print("  <no fileContents>")
            return
        }

        print("  fileContents byte length: \(contents.utf8.count)")

        do {
            let result = try MRCParser.parse(contents)
            let details = result.details

            print("  Intervals: \(details.intervals.count)")
            for (i, iv) in details.intervals.enumerated() {
                print("    [\(i)] \(iv.startSeconds)…\(iv.endSeconds)  power=\(iv.power)  name=\"\(iv.name)\"")
            }

            print("  WorkoutPoints (last 6 of \(details.workoutPoints.count)):")
            for p in details.workoutPoints.suffix(6) {
                print("    minutes=\(p.minutes)  ftp%=\(p.ftpPercent)")
            }
        } catch {
            print("  <PARSE FAILED: \(error)>")
        }

        print("  MRC head (first 400 chars):")
        let head = String(contents.prefix(400))
        print("    " + head.replacingOccurrences(of: "\n", with: "\n    "))

        print("  MRC tail (last 400 chars):")
        let tail = String(contents.suffix(400))
        print("    " + tail.replacingOccurrences(of: "\n", with: "\n    "))
    }
    #endif
}
#endif
