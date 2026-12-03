import AppKit
import Combine
import Network
import ShakeCore

@MainActor
final class LANReceiver: ObservableObject {
    nonisolated static let preferredPort: UInt16 = 17877
    @Published private(set) var pairing: LANPairing?
    @Published private(set) var isEnabled = false
    @Published private(set) var isStarting = false
    @Published private(set) var importedCount = 0
    @Published private(set) var skippedCount = 0
    @Published private(set) var rejectedCount = 0
    @Published private(set) var message: String?
    @Published private(set) var lastSync: Date?
    @Published private(set) var syncMessage: String?
    @Published private(set) var pendingSync: UUID?

    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var maintenance: Task<Void, Never>?
    private var syncTimeout: Task<Void, Never>?
    private let port: UInt16

    init(port: UInt16 = LANReceiver.preferredPort) { self.port = port }

    func start(importer: LANImporter, address: String? = nil, saved: LANPairing? = nil, onReady: ((LANPairing) throws -> Void)? = nil, onImport: @escaping () -> Void) {
        closeListener()
        message = nil
        importedCount = 0
        skippedCount = 0
        rejectedCount = 0
        do {
            let address = try address ?? Self.localAddress()
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address),
                                                         port: NWEndpoint.Port(rawValue: port) ?? .any)
            let listener = try NWListener(using: parameters)
            let name = String((Host.current().localizedName ?? "Mac").prefix(40))
            let identity = try saved ?? LANPairing(host: address, port: max(1, port), name: name.isEmpty ? "Mac" : name)
            if onReady != nil {
                listener.service = NWListener.Service(name: identity.serviceName, type: LANPairing.serviceType)
            }
            self.listener = listener
            isStarting = true
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                Task { @MainActor in
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        do {
                            guard let port = listener.port?.rawValue else { throw LANSyncError.receiverUnavailable }
                            let pairing = try identity.relocated(host: address, port: port)
                            try onReady?(pairing)
                            self.pairing = pairing
                            self.isStarting = false
                        } catch {
                            self.closeListener()
                            self.message = error.localizedDescription
                        }
                    case .failed(let error):
                        self.closeListener()
                        self.message = "无法开启局域网接收。\(error.localizedDescription)"
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self, weak listener] connection in
                Task { @MainActor in
                    guard let self, let listener, self.listener === listener else { connection.cancel(); return }
                    self.accept(connection, importer: importer, onImport: onImport)
                }
            }
            listener.start(queue: .main)
        } catch {
            closeListener()
            message = error.localizedDescription
        }
    }

    func maintain(repository: RecordRepository, media: MediaStore, enable: Bool = false, onImport: @escaping () -> Void) {
        stop()
        let key = "lan.receiver.v3"
        var allowNew = enable
        func reconnect() -> Bool {
            do {
                let saved = try repository.syncValue(key).map(LANPairing.init(code:))
                if saved != nil { allowNew = false }
                isEnabled = saved != nil || allowNew
                guard isEnabled else { closeListener(); return false }
                let address = try Self.localAddress()
                if isStarting || pairing?.host == address { return true }
                start(importer: LANImporter(repository: repository, media: media), address: address, saved: saved,
                      onReady: { try repository.setSyncValue($0.code, for: key); allowNew = false }, onImport: onImport)
            } catch {
                closeListener()
                message = error.localizedDescription
            }
            return true
        }
        guard reconnect() else { return }
        maintenance = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                if !reconnect() { return }
            }
        }
    }

    func disable(repository: RecordRepository) {
        do { try repository.setSyncValue(nil, for: "lan.receiver.v3"); stop() }
        catch { message = error.localizedDescription }
    }

    func stop() {
        maintenance?.cancel()
        maintenance = nil
        closeListener()
        isEnabled = false
        lastSync = nil
        syncMessage = nil
        message = nil
    }

    func requestSync() {
        guard pairing != nil, pendingSync == nil else { return }
        let request = UUID()
        pendingSync = request
        syncMessage = nil
        syncTimeout = Task {
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            guard pendingSync == request else { return }
            pendingSync = nil
            syncMessage = "暂未收到结果。请确认 iPhone 已打开拾刻，并连接同一 Wi-Fi。"
        }
    }

    private func finishSync(request: UUID?, failedRecords: Int) {
        guard failedRecords >= 0 else { return }
        if let pendingSync {
            guard request == pendingSync else { return }
            self.pendingSync = nil
            syncTimeout?.cancel()
            syncTimeout = nil
        }
        if failedRecords == 0 { lastSync = .now }
        syncMessage = failedRecords == 0 ? nil : "有 \(failedRecords) 条记录暂未同步，iPhone 会自动重试。"
    }

    private func closeListener() {
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
        pairing = nil
        isStarting = false
        pendingSync = nil
        syncTimeout?.cancel()
        syncTimeout = nil
    }

    private func accept(_ connection: NWConnection, importer: LANImporter, onImport: @escaping () -> Void) {
        guard let pairing, connections.count < 4 else {
            connection.cancel()
            return
        }
        let id = UUID()
        connections[id] = connection
        connection.start(queue: .main)
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(25)) } catch { return }
            connection.cancel()
        }
        Task {
            defer {
                timeout.cancel()
                connections.removeValue(forKey: id)?.cancel()
            }
            do {
                let challenge = LANWire.challenge()
                try await LANConnection.send(challenge, over: connection)
                let message = try await LANConnection.receive(over: connection, limit: LANWire.maxFrameBytes + 32)
                let request = try LANWire.unbind(message, challenge: challenge, pairing: pairing)
                guard self.pairing == pairing else { return }
                if let creation = try? LANWire.openCreationRequest(request, pairing: pairing) {
                    let reply: Data
                    switch creation {
                    case .list(let cursor):
                        let ids = try importer.macCreationIDs(after: cursor)
                        reply = try LANWire.sealCreationIDs(ids, request: request, pairing: pairing)
                    case .record(let id):
                        let item = try importer.macCreation(id: id)
                        reply = try LANWire.sealCreationRecord(item, request: request, pairing: pairing)
                    }
                    try await LANConnection.send(reply, over: connection)
                    return
                }
                if let signal = try? LANWire.openSyncSignal(request, pairing: pairing) {
                    if case let .completed(id, failedRecords) = signal {
                        finishSync(request: id, failedRecords: failedRecords)
                    }
                    let reply = try LANWire.sealSyncReply(pendingSync, request: request, pairing: pairing)
                    try await LANConnection.send(reply, over: connection)
                    return
                }
                if let versions = try? LANWire.openVersions(request, pairing: pairing) {
                    let changed = try importer.changedIDs(versions)
                    let response = try LANWire.sealMissingIDs(changed, request: request, pairing: pairing)
                    try await LANConnection.send(response, over: connection)
                    if self.pairing == pairing { skippedCount += versions.count - changed.count }
                    return
                }
                if let ids = try? LANWire.openInventory(request, pairing: pairing) {
                    let missing = try importer.missingRecordIDs(ids)
                    let response = try LANWire.sealMissingIDs(missing, request: request, pairing: pairing)
                    try await LANConnection.send(response, over: connection)
                    if self.pairing == pairing { skippedCount += ids.count - missing.count }
                    return
                }
                let item = try LANWire.openRequest(request, pairing: pairing)
                let receipt: LANReceipt
                do {
                    receipt = try importer.importRecord(item)
                    if receipt == .imported { importedCount += 1; onImport() }
                    if receipt == .skipped { skippedCount += 1 }
                } catch {
                    rejectedCount += 1
                    receipt = .rejected
                }
                let response = try LANWire.sealReceipt(receipt, request: request, pairing: pairing)
                try await LANConnection.send(response, over: connection)
            } catch {
                // Unauthenticated traffic receives no response and does not change UI counters.
            }
        }
    }

    static func localAddress() throws -> String {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { throw LANSyncError.receiverUnavailable }
        defer { freeifaddrs(head) }
        var candidates: [(String, String)] = []
        var cursor = head
        while let current = cursor {
            let interface = current.pointee
            cursor = interface.ifa_next
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en"), interface.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                  let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(cString: buffer)
            if LANPairing.isLocalIPv4(host) { candidates.append((name, host)) }
        }
        let sorted = candidates.sorted {
            if $0.1.hasPrefix("169.254.") != $1.1.hasPrefix("169.254.") {
                return !$0.1.hasPrefix("169.254.")
            }
            return $0.0.localizedStandardCompare($1.0) == .orderedAscending
        }
        guard let host = sorted.first?.1 else {
            throw ShakeError.server("找不到可用的局域网地址。请将 Mac 连到与 iPhone 相同的 Wi-Fi。")
        }
        return host
    }
}
