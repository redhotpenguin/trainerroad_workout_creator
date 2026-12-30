import Foundation
import GRDB

/// A local change iCloud sync still has to send. Written in the same
/// transaction as the change itself, so a crash can't lose it.
public struct SyncOutboxItem: Equatable, Sendable {
    public enum Kind: String, Sendable { case workout, ride, settings }
    public enum Operation: String, Sendable { case save, delete }

    public var recordName: String
    public var kind: Kind
    public var operation: Operation
    /// Goes up with every change to the same record, so a send that started
    /// before a newer change doesn't clear it.
    public var seq: Int

    public init(recordName: String, kind: Kind, operation: Operation, seq: Int = 0) {
        self.recordName = recordName
        self.kind = kind
        self.operation = operation
        self.seq = seq
    }

    /// The settings record's name (there is one).
    public static let settingsRecordName = "settings"

    /// Adds (or replaces: the latest operation wins) an outbox entry.
    public static func enqueue(_ item: SyncOutboxItem, _ db: Database) throws {
        try db.execute(sql: """
            INSERT INTO syncOutbox (recordName, kind, operation) VALUES (?, ?, ?)
            ON CONFLICT(recordName, kind) DO UPDATE SET operation = excluded.operation, seq = seq + 1
            """, arguments: [item.recordName, item.kind.rawValue, item.operation.rawValue])
    }
}
