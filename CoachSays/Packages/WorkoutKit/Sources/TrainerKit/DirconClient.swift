import Foundation
import Network

/// A DIRCON (Wi-Fi) connection to a trainer. Callbacks arrive on the main
/// queue. Requests are answered in order, matched by sequence number.
public final class DirconClient: @unchecked Sendable {
    public let endpoint: NWEndpoint
    public var onState: ((ConnectionState) -> Void)?
    public var onNotification: ((UUID, Data) -> Void)?

    private let connection: NWConnection
    private var decoder = Dircon.Decoder()
    private var sequence: UInt8 = 0
    private var waiting: [UInt8: CheckedContinuation<Dircon.Message, Error>] = [:]

    public struct Failure: Error, LocalizedError {
        public let errorDescription: String?
    }

    public init(endpoint: NWEndpoint) {
        self.endpoint = endpoint
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        connection = NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp))
    }

    public func start() {
        onState?(.connecting)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onState?(.connected)
                self.receive()
            case .failed(let e):
                self.failAll(e.localizedDescription)
                self.onState?(.failed(e.localizedDescription))
            case .waiting(let e):
                self.onState?(.failed(e.localizedDescription))
            case .cancelled:
                self.failAll("cancelled")
                self.onState?(.disconnected)
            default:
                break
            }
        }
        connection.start(queue: .main)
    }

    public func cancel() { connection.cancel() }

    // MARK: GATT operations

    public func discoverServices() async throws -> [UUID] {
        Dircon.parseServices(try await request(.discoverServices).body)
    }

    public func discoverCharacteristics(of service: UUID) async throws -> [Dircon.Characteristic] {
        Dircon.parseCharacteristics(try await request(.discoverCharacteristics, Dircon.uuidBytes(service)).body)
    }

    public func read(_ characteristic: UUID) async throws -> Data {
        Dircon.splitValue(try await request(.read, Dircon.uuidBytes(characteristic)).body)?.1 ?? Data()
    }

    public func write(_ characteristic: UUID, _ value: Data) async throws {
        _ = try await request(.write, Dircon.uuidBytes(characteristic) + value)
    }

    public func setNotifications(_ characteristic: UUID, enabled: Bool) async throws {
        _ = try await request(.enableNotifications, Dircon.uuidBytes(characteristic) + Data([enabled ? 1 : 0]))
    }

    // MARK: Plumbing

    @MainActor
    private func request(_ id: Dircon.MessageID, _ body: Data = Data()) async throws -> Dircon.Message {
        sequence &+= 1
        let seq = sequence
        let message = Dircon.Message(id: id, sequence: seq, body: body)
        let reply: Dircon.Message = try await withCheckedThrowingContinuation { cont in
            waiting[seq] = cont
            connection.send(content: message.encoded, completion: .contentProcessed { [weak self] error in
                if let error, let c = self?.waiting.removeValue(forKey: seq) {
                    c.resume(throwing: Failure(errorDescription: error.localizedDescription))
                }
            })
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.waiting.removeValue(forKey: seq)?
                    .resume(throwing: Failure(errorDescription: "No reply from the trainer"))
            }
        }
        guard reply.responseCode == 0 else {
            throw Failure(errorDescription: "Trainer refused the request (code \(reply.responseCode))")
        }
        return reply
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data {
                for m in self.decoder.feed(data) {
                    if m.messageID == .notification, let (uuid, value) = Dircon.splitValue(m.body) {
                        self.onNotification?(uuid, value)
                    } else if let c = self.waiting.removeValue(forKey: m.sequence) {
                        c.resume(returning: m)
                    }
                }
            }
            if done || error != nil {
                self.connection.cancel()
            } else {
                self.receive()
            }
        }
    }

    private func failAll(_ reason: String) {
        let pending = waiting
        waiting = [:]
        pending.values.forEach { $0.resume(throwing: Failure(errorDescription: reason)) }
    }
}

/// Finds DIRCON trainers on the local network via Bonjour.
public final class DirconBrowser: @unchecked Sendable {
    public struct Found: Hashable, Sendable {
        public let name: String
        public let endpoint: NWEndpoint
    }

    public var onChange: (([Found]) -> Void)?
    private var browser: NWBrowser?

    public init() {}

    public func start() {
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Dircon.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let found: [Found] = results.compactMap { r in
                guard case let .service(name, _, _, _) = r.endpoint else { return nil }
                return Found(name: name, endpoint: r.endpoint)
            }
            self?.onChange?(found.sorted { $0.name < $1.name })
        }
        b.start(queue: .main)
        browser = b
    }

    public func stop() { browser?.cancel(); browser = nil }
}
