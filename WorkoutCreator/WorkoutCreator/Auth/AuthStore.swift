import Foundation
import Observation

@MainActor
@Observable
final class AuthStore {
    var currentMember: Member?
    var isLoggingIn = false
    var loginError: String?
    /// True when running from the local database without a TrainerRoad
    /// session (server unreachable, credentials rejected, or access ended).
    /// Editing and export work; sync is unavailable.
    var isOffline = false

    private var client: TrainerRoadClient?
    private var restoreAttempted = false

    func login(username: String, password: String) async {
        isLoggingIn = true
        loginError = nil
        do {
            let client = TrainerRoadClient(username: username, password: password)
            let member = try await client.authenticate()
            KeychainHelper.save(username: username, password: password)
            self.client = client
            self.currentMember = member
            self.isOffline = false
            Self.cacheMember(member)
        } catch {
            loginError = error.localizedDescription
        }
        isLoggingIn = false
    }

    private func authenticate(username: String, password: String) async {
        isLoggingIn = true
        do {
            let client = TrainerRoadClient(username: username, password: password)
            let member = try await client.authenticate()
            self.client = client
            self.currentMember = member
            self.isOffline = false
            Self.cacheMember(member)
        } catch {
            // Server unreachable or credentials no longer accepted (e.g. the
            // TrainerRoad account has ended): keep working from the local DB.
            continueOffline()
        }
        isLoggingIn = false
    }

    func logout() {
        KeychainHelper.delete()
        currentMember = nil
        client = nil
        isOffline = false
    }

    /// Whether there's a local identity to fall back on without logging in.
    var canContinueOffline: Bool {
        Self.cachedMember() != nil || WorkoutRepository().mostCommonMemberID() != nil
    }

    /// Use the app against the local database only. Identity comes from the
    /// last successful login, or failing that, the member who owns most of the
    /// locally stored workouts.
    func continueOffline() {
        let member = Self.cachedMember()
            ?? WorkoutRepository().mostCommonMemberID().map { Member(memberID: $0, username: "") }
        guard let member else { return }
        client = nil
        loginError = nil
        isOffline = true
        currentMember = member
    }

    nonisolated private static let cachedMemberKey = "lastAuthenticatedMember"

    nonisolated private static func cacheMember(_ member: Member) {
        if let data = try? JSONEncoder().encode(member) {
            UserDefaults.standard.set(data, forKey: cachedMemberKey)
        }
    }

    /// Profile from the last successful login (FTP etc.), usable offline.
    nonisolated static func cachedMember() -> Member? {
        guard let data = UserDefaults.standard.data(forKey: cachedMemberKey) else { return nil }
        return try? JSONDecoder().decode(Member.self, from: data)
    }

    func restoreSession() async {
        // ContentView's .task can fire a second time when the inner view
        // switches from LoginView to NavigationSplitView after a successful
        // restore — without this guard that triggers a second keychain read.
        guard !restoreAttempted else { return }
        restoreAttempted = true
        guard let (username, password) = KeychainHelper.load() else { return }
        await authenticate(username: username, password: password)
    }

    /// Retry the stored credentials after starting offline. Stays offline on failure.
    func reconnect() async {
        guard isOffline, let (username, password) = KeychainHelper.load() else { return }
        await authenticate(username: username, password: password)
    }

    func makeClient() -> TrainerRoadClient? {
        client
    }
}
