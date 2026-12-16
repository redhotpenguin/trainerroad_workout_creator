import Foundation

/// Bundled default snippet (`Resources/DefaultSnippets/<name>.mrc`), read
/// from the source tree so tests don't depend on the app bundle.
func snippetURL(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()        // <TestTarget>
        .deletingLastPathComponent()        // Tests
        .deletingLastPathComponent()        // WorkoutKit
        .deletingLastPathComponent()        // Packages
        .deletingLastPathComponent()        // CoachSays (project)
        .appendingPathComponent("CoachSays/Resources/DefaultSnippets/\(name).mrc")
}

func allSnippetURLs() throws -> [URL] {
    let dir = snippetURL("x").deletingLastPathComponent()
    return try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "mrc" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
}
