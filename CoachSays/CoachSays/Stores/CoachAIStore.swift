import Foundation
import Observation
import Security
import CoachAI
import WorkoutCore

/// The Anthropic API key (Settings ▸ Coach AI) and the AI features that use
/// it. The key lives in the Keychain as a synchronizable item, so iCloud
/// Keychain carries it to the iPad and iPhone; it's never in the database,
/// in UserDefaults or in logs.
@Observable @MainActor
final class CoachAIStore {
    /// True when a key is saved (the key itself isn't kept in memory here).
    private(set) var hasKey: Bool
    /// "Key works" / the last test's error, for Settings.
    private(set) var keyStatus: String?
    private(set) var isTesting = false

    init() {
        hasKey = Self.readKey() != nil
    }

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        keyStatus = Self.writeKey(trimmed) ? nil : "Couldn't save the key in the Keychain."
        hasKey = Self.readKey() != nil
    }

    func removeKey() {
        Self.deleteKey()
        hasKey = false
        keyStatus = nil
    }

    /// `GET /v1/models` (free) with the saved key.
    func testKey() async {
        guard let client = client() else { return }
        isTesting = true
        defer { isTesting = false }
        do {
            try await client.testKey()
            keyStatus = "The key works."
        } catch {
            keyStatus = error.localizedDescription
        }
    }

    /// "Coach says …" → a draft workout. Throws `CoachAIError` for the UI.
    func buildWorkout(prompt: String, ftp: Int) async throws -> WorkoutDraft {
        guard let client = client() else { throw CoachAIError.noKey }
        return try await WorkoutBuilder(client: client).build(prompt: prompt, ftp: ftp)
    }

    /// A short write-up of a finished ride; nil without a key or if Claude fails.
    func summarizeRide(_ ride: Ride, highlights: RideHighlights) async -> String? {
        guard let client = client() else { return nil }
        return try? await RideSummaryWriter(client: client).write(ride: ride, highlights: highlights)
    }

    private func client() -> AnthropicClient? {
        Self.readKey().map { AnthropicClient(apiKey: $0) }
    }

    // MARK: Keychain

    private static let service = "com.phred.coachsays.anthropic"
    private static let account = "api-key"

    private static func baseQuery(synchronizable: Any) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: synchronizable,
        ]
        #if os(macOS)
        q[kSecUseDataProtectionKeychain as String] = true   // iOS-style keychain: no access prompts
        #endif
        return q
    }

    private static func readKey() -> String? {
        var q = baseQuery(synchronizable: kSecAttrSynchronizableAny)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    /// Synchronizable when the build allows it, else this device only.
    private static func writeKey(_ key: String) -> Bool {
        deleteKey()
        let data = Data(key.utf8)
        for sync in [true, false] {
            var q = baseQuery(synchronizable: sync)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            q[kSecAttrLabel as String] = "Coach Says: Anthropic API key"
            let status = SecItemAdd(q as CFDictionary, nil)
            if status == errSecSuccess { return true }
            NSLog("Coach Says: keychain add (sync=\(sync)) failed: \(status)")
        }
        return false
    }

    private static func deleteKey() {
        SecItemDelete(baseQuery(synchronizable: kSecAttrSynchronizableAny) as CFDictionary)
    }
}
