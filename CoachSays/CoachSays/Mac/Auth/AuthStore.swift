#if os(macOS)
import Foundation
import Observation
import WorkoutCore
import Persistence
import TrainerRoadSync

/// Optional TrainerRoad connection. The app is local-first: workouts live in
/// the SQLite database and are fully usable without ever signing in. Signing
/// in only enables syncing with TrainerRoad.
@MainActor
@Observable
final class AuthStore {
    /// The signed-in TrainerRoad member; nil when not connected.
    var currentMember: Member?
    var isLoggingIn = false
    var loginError: String?
    /// Drives the sign-in sheet.
    var showSignIn = false

    /// Owner ID stamped on local workouts (`WorkoutFile.memberID`), used to
    /// scope the workout list. Independent of being signed in: it's the last
    /// TrainerRoad member ID seen, else whoever owns the stored workouts, else
    /// `unaffiliatedMemberID` on a fresh install.
    private(set) var localMemberID: Int

    /// Owner ID for workouts created before any TrainerRoad account was used.
    nonisolated static let unaffiliatedMemberID = 0

    var isSignedIn: Bool { client != nil }

    /// A TrainerRoad login is saved in the keychain. Tracked in UserDefaults
    /// so the keychain is only read when the user actually asks to sync —
    /// never at launch (each read can trigger a macOS keychain prompt).
    private(set) var hasSavedLogin: Bool {
        didSet { UserDefaults.standard.set(hasSavedLogin, forKey: Self.savedLoginKey) }
    }

    /// Show sync controls (vs. a sign-in button).
    var isSyncAvailable: Bool { isSignedIn || hasSavedLogin }

    private var client: TrainerRoadClient?
    private let repo: WorkoutRepository

    init(repo: WorkoutRepository) {
        self.repo = repo
        // Builds before this flag existed saved a login alongside the cached
        // profile, so use that as the initial value.
        hasSavedLogin = UserDefaults.standard.object(forKey: Self.savedLoginKey) as? Bool
            ?? (Self.cachedMember() != nil)
        localMemberID = Self.cachedMember()?.memberID
            ?? repo.mostCommonMemberID()
            ?? Self.unaffiliatedMemberID
    }

    /// User-initiated sign-in from the sheet. Saves credentials on success.
    func login(username: String, password: String) async {
        isLoggingIn = true
        loginError = nil
        do {
            let client = TrainerRoadClient(username: username, password: password)
            let member = try await client.authenticate()
            KeychainHelper.save(username: username, password: password)
            hasSavedLogin = true
            connect(client: client, member: member)
            showSignIn = false
        } catch {
            loginError = error.localizedDescription
        }
        isLoggingIn = false
    }

    /// Connect using the saved login, reading the keychain only now. If
    /// there's no saved login, or TrainerRoad rejects it (password changed,
    /// account ended), open the sign-in sheet instead.
    func connectWithSavedLogin() async {
        guard !isSignedIn, !isLoggingIn else { return }
        guard let (username, password) = KeychainHelper.load() else {
            hasSavedLogin = false
            showSignIn = true
            return
        }
        isLoggingIn = true
        defer { isLoggingIn = false }
        do {
            let client = TrainerRoadClient(username: username, password: password)
            connect(client: client, member: try await client.authenticate())
        } catch {
            loginError = "Couldn't connect with your saved TrainerRoad login: \(error.localizedDescription)"
            showSignIn = true
        }
    }

    /// Disconnect from TrainerRoad. Local workouts are untouched.
    func logout() {
        KeychainHelper.delete()
        hasSavedLogin = false
        currentMember = nil
        client = nil
    }

    func makeClient() -> TrainerRoadClient? {
        client
    }

    private func connect(client: TrainerRoadClient, member: Member) {
        self.client = client
        Self.cacheMember(member)
        if member.memberID != localMemberID {
            // Workouts made before any account was used become this member's,
            // so they stay visible and get published on the next sync.
            if localMemberID == Self.unaffiliatedMemberID {
                try? repo.reassignWorkouts(fromMemberID: localMemberID, to: member.memberID)
            }
            localMemberID = member.memberID
        }
        currentMember = member
    }

    // MARK: - Cached profile

    nonisolated private static let savedLoginKey = "trainerRoadLoginSaved"
    nonisolated private static let cachedMemberKey = "lastAuthenticatedMember"

    nonisolated private static func cacheMember(_ member: Member) {
        if let data = try? JSONEncoder().encode(member) {
            UserDefaults.standard.set(data, forKey: cachedMemberKey)
        }
    }

    /// Profile from the last successful sign-in (FTP etc.); kept after
    /// signing out so exports can still produce watt-based files.
    nonisolated static func cachedMember() -> Member? {
        guard let data = UserDefaults.standard.data(forKey: cachedMemberKey) else { return nil }
        return try? JSONDecoder().decode(Member.self, from: data)
    }
}
#endif
