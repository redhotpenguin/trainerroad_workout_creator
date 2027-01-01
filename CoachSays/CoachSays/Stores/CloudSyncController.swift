import Foundation
import Observation
import SwiftUI
import CloudSync
import Persistence
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// iCloud sync for the app: starts the engine, shows its status in
/// Settings ▸ iCloud, and reloads the lists when another device's changes
/// arrive. Workouts, finished rides and settings sync; the API key travels
/// separately in iCloud Keychain.
@Observable @MainActor
final class CloudSyncController {
    static let containerIdentifier = "iCloud.com.phred.coachsays"

    private(set) var status: CloudSyncEngine.Status = .starting
    private(set) var isSyncing = false
    /// Called after records from another device are applied.
    var onRemoteChange: (() -> Void)?

    private let repo: SyncRepository
    private let settings: SettingsSync
    private var engine: CloudSyncEngine?

    init(repo: SyncRepository) {
        self.repo = repo
        settings = SettingsSync(repo: repo)
    }

    /// `memberID`: owner for workouts from other devices (the Mac's
    /// TrainerRoad member; 0 on iPad and iPhone).
    func start(memberID: Int) {
        guard engine == nil else { return }
        settings.startWatching()
        let engine = CloudSyncEngine(
            containerIdentifier: Self.containerIdentifier, repo: repo, settings: settings,
            onRemoteChange: { [weak self] in Task { @MainActor in self?.onRemoteChange?() } },
            onStatus: { [weak self] s in Task { @MainActor in self?.status = s } })
        engine.memberID = memberID
        self.engine = engine
        engine.start()
        #if os(iOS)
        UIApplication.shared.registerForRemoteNotifications()
        #else
        NSApplication.shared.registerForRemoteNotifications()
        #endif
    }

    func setMemberID(_ id: Int) { engine?.memberID = id }

    func syncNow() async {
        guard let engine, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        await engine.syncNow()
    }

    var statusText: String {
        switch status {
        case .starting: "Connecting to iCloud…"
        case .synced(let date): "Up to date · \(date.formatted(date: .omitted, time: .shortened))"
        case .noAccount: "Sign in to iCloud in System Settings to sync workouts between your devices."
        case .failed(let message): "Couldn't sync: \(message)"
        }
    }
}

/// The synced settings: the rider's preferences in UserDefaults (FTP,
/// units, W′, fan, ride toggles), not this device's sensors. A change made
/// here stamps the time and queues the settings record.
final class SettingsSync: SettingsSyncSource, @unchecked Sendable {
    static let keys = [
        AppSettings.Key.ftp, AppSettings.Key.units, AppSettings.Key.wPrime, AppSettings.Key.thresholdHeartRate,
        AppSettings.Key.fanMinimum, AppSettings.Key.fanFullPower,
        AppSettings.Key.fanHeartRateLow, AppSettings.Key.fanHeartRateHigh,
        "rideAutoPause", "rideEncouragement", "rideZone2Guard", "rideErg", "rideFanFollows",
    ]
    private static let modifiedKey = "settingsModifiedAt"

    private let repo: SyncRepository
    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private var last: Data?
    private var observer: NSObjectProtocol?

    init(repo: SyncRepository) {
        self.repo = repo
    }

    func startWatching() {
        last = snapshot()
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: nil) { [weak self] _ in
            self?.defaultsChanged()
        }
    }

    private func snapshot() -> Data {
        var values: [String: Any] = [:]
        for key in Self.keys { if let v = defaults.object(forKey: key) { values[key] = v } }
        return (try? JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])) ?? Data()
    }

    private func defaultsChanged() {
        let now = snapshot()
        let changed: Bool = lock.withLock {
            guard now != last else { return false }
            last = now
            return true
        }
        guard changed else { return }
        defaults.set(Date.now.timeIntervalSince1970, forKey: Self.modifiedKey)
        try? repo.enqueue(SyncOutboxItem(recordName: SyncOutboxItem.settingsRecordName, kind: .settings, operation: .save))
    }

    func currentSettings() -> SyncedSettings {
        SyncedSettings(values: snapshot(),
                       modifiedAt: Date(timeIntervalSince1970: defaults.double(forKey: Self.modifiedKey)))
    }

    func apply(_ settings: SyncedSettings) {
        guard let values = try? JSONSerialization.jsonObject(with: settings.values) as? [String: Any] else { return }
        lock.withLock {
            // Remember the result first, so writing it isn't taken for a local change.
            var merged: [String: Any] = [:]
            for key in Self.keys { if let v = values[key] ?? defaults.object(forKey: key) { merged[key] = v } }
            last = (try? JSONSerialization.data(withJSONObject: merged, options: [.sortedKeys])) ?? last
        }
        for (key, value) in values where Self.keys.contains(key) { defaults.set(value, forKey: key) }
        defaults.set(settings.modifiedAt.timeIntervalSince1970, forKey: Self.modifiedKey)
    }
}
