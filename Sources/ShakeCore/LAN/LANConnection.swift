import Foundation
import Network

public struct LANSyncProgress: Sendable {
    public var imported = 0
    public var skipped = 0
    public var failed = 0
    public var completed: Int { imported + skipped + failed }
    public init() {}
}

public enum LANConnection {
    @MainActor
    public static func synchronizePhone(repository: RecordRepository, media: MediaStore, pairing: LANPairing,
                                        discover: Bool = false) async throws -> LANSyncProgress {
        let records = try repository.list(includeDeleted: true)
        var progress = LANSyncProgress()
        try await synchronize(records, media: media, pairing: pairing, discover: discover) { progress = $0 }
        let creations = try await pullMacCreations(repository: repository, media: media, pairing: pairing,
                                                   discover: discover, allowLegacyReceiver: true)
        progress.imported += creations.imported
        progress.skipped += creations.skipped
        progress.failed += creations.failed
        return progress
    }

    public static func pullMacCreations(repository: RecordRepository, media: MediaStore, pairing: LANPairing,
                                        discover: Bool = false, allowLegacyReceiver: Bool = false) async throws -> LANSyncProgress {
        let importer = LANImporter(repository: repository, media: media)
        var progress = LANSyncProgress()
        var cursor: String?
        repeat {
            let list = try LANWire.sealCreationRequest(.list(after: cursor), pairing: pairing)
            let reply: Data
            do {
                reply = try await exchange(list, pairing: pairing, responseLimit: LANWire.maxInventoryBytes, discover: discover)
            } catch LANSyncError.disconnected where allowLegacyReceiver && cursor == nil {
                // An older Mac closes an unrecognized request after accepting the phone's updates.
                return progress
            }
            let ids = try LANWire.openCreationIDs(reply, request: list, after: cursor, pairing: pairing)
            let existing = try repository.existingRecordIDs(ids)
            progress.skipped += existing.count
            for id in ids where !existing.contains(id) {
                let request = try LANWire.sealCreationRequest(.record(id: id), pairing: pairing)
                let bytes = try await exchange(request, pairing: pairing, responseLimit: LANWire.maxFrameBytes, discover: discover)
                try Task.checkCancellation()
                switch try LANWire.openCreationRecord(bytes, request: request, pairing: pairing) {
                case .record(let item):
                    guard item.record.id == id else { throw LANSyncError.invalidTransfer }
                    switch try importer.importMacCreation(item) {
                    case .imported: progress.imported += 1
                    case .skipped: progress.skipped += 1
                    case .needsPhoto, .rejected: progress.failed += 1
                    }
                case .noLongerOffered: progress.skipped += 1
                case .unavailable: progress.failed += 1
                }
            }
            cursor = ids.count == LANWire.maxInventoryIDs ? ids.last : nil
        } while cursor != nil
        return progress
    }

    public static func send(_ frame: Data, over connection: NWConnection) async throws {
        var length = UInt32(frame.count).bigEndian
        let prefix = withUnsafeBytes(of: &length) { Data($0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: prefix + frame, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }

    public static func receive(over connection: NWConnection, limit: Int) async throws -> Data {
        let prefix = try await read(over: connection, count: 4)
        let count = prefix.reduce(0) { ($0 << 8) | Int($1) }
        guard count > 0, count <= limit else { throw LANSyncError.invalidTransfer }
        return try await read(over: connection, count: count)
    }

    private static func read(over connection: NWConnection, count: Int) async throws -> Data {
        var result = Data()
        while result.count < count {
            try Task.checkCancellation()
            let remaining = count - result.count
            let data: Data = try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: min(remaining, 65_536)) { data, _, _, error in
                    if let error { continuation.resume(throwing: error) }
                    else if let data, !data.isEmpty { continuation.resume(returning: data) }
                    else { continuation.resume(throwing: LANSyncError.disconnected) }
                }
            }
            result.append(data)
        }
        return result
    }

    public static func synchronize(_ records: [LifeRecord], media: MediaStore, pairing: LANPairing,
                                   discover: Bool = false, onProgress: @MainActor (LANSyncProgress) -> Void) async throws {
        var progress = LANSyncProgress()
        for offset in stride(from: 0, to: max(1, records.count), by: LANWire.maxInventoryIDs) {
            try Task.checkCancellation()
            let batch = records[offset..<min(offset + LANWire.maxInventoryIDs, records.count)]
            let validRecords = batch.filter { UUID(uuidString: $0.id) != nil }
            progress.failed += batch.count - validRecords.count
            let ids = validRecords.map(\.id)
            let inventory = try LANWire.sealVersions(validRecords, pairing: pairing)
            let reply = try await exchange(inventory, pairing: pairing, responseLimit: LANWire.maxInventoryBytes, discover: discover)
            let missing = try LANWire.openMissingIDs(reply, request: inventory, offered: ids, pairing: pairing)
            progress.skipped += ids.count - missing.count
            await onProgress(progress)

            for record in validRecords where missing.contains(record.id) {
                try Task.checkCancellation()
                do {
                    let metadata = LANRecord(record: record, photo: nil)
                    var receipt = try await request(metadata, pairing: pairing, discover: discover)
                    if receipt == .needsPhoto {
                        let item = try await Task.detached(priority: .utility) {
                            try LANRecord.prepare(record, media: media)
                        }.value
                        receipt = try await request(item, pairing: pairing, discover: discover)
                    }
                    switch receipt {
                    case .imported: progress.imported += 1
                    case .skipped: progress.skipped += 1
                    case .rejected, .needsPhoto: progress.failed += 1
                    }
                } catch let error as LANSyncError where error == .missingPhoto || error == .recordTooLarge {
                    progress.failed += 1
                }
                await onProgress(progress)
            }
        }
    }

    public static func missingRecordIDs(_ ids: [String], pairing: LANPairing) async throws -> Set<String> {
        guard !ids.isEmpty else { return [] }
        let request = try LANWire.sealInventory(ids, pairing: pairing)
        let response = try await exchange(request, pairing: pairing, responseLimit: LANWire.maxInventoryBytes)
        return try LANWire.openMissingIDs(response, request: request, offered: ids, pairing: pairing)
    }

    public static func request(_ item: LANRecord, pairing: LANPairing, discover: Bool = false) async throws -> LANReceipt {
        let request = try LANWire.sealRequest(item, pairing: pairing)
        let response = try await exchange(request, pairing: pairing, responseLimit: LANWire.maxReceiptBytes, discover: discover)
        return try LANWire.openReceipt(response, request: request, pairing: pairing)
    }

    public static func signalSync(_ signal: LANSyncSignal, pairing: LANPairing, discover: Bool = false) async throws -> UUID? {
        let request = try LANWire.sealSyncSignal(signal, pairing: pairing)
        let reply = try await exchange(request, pairing: pairing, responseLimit: LANWire.maxReceiptBytes,
                                       discover: discover, timeout: .seconds(4))
        return try LANWire.openSyncReply(reply, request: request, pairing: pairing)
    }

    private static func exchange(_ request: Data, pairing: LANPairing, responseLimit: Int,
                                 discover: Bool = false, timeout: Duration = .seconds(20)) async throws -> Data {
        try Task.checkCancellation()
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = false
        let endpoint: NWEndpoint = discover
            ? .service(name: pairing.serviceName, type: LANPairing.serviceType, domain: "local.", interface: nil)
            : .hostPort(host: NWEndpoint.Host(pairing.host), port: NWEndpoint.Port(rawValue: pairing.port)!)
        let connection = NWConnection(to: endpoint, using: parameters)
        connection.start(queue: DispatchQueue.global(qos: .userInitiated))
        defer { connection.cancel() }
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask {
                    let challenge = try await receive(over: connection, limit: 32)
                    try await send(LANWire.bind(request, challenge: challenge, pairing: pairing), over: connection)
                    return try await receive(over: connection, limit: responseLimit)
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw LANSyncError.timedOut
                }
                defer { group.cancelAll(); connection.cancel() }
                guard let response = try await group.next() else { throw LANSyncError.disconnected }
                return response
            }
        } onCancel: {
            connection.cancel()
        }
    }
}
