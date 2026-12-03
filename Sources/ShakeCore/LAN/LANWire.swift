import CryptoKit
import Foundation

public struct LANRecord: Codable, Sendable {
    public let record: LifeRecord
    public let photo: Data?

    public init(record: LifeRecord, photo: Data?) {
        self.record = record
        self.photo = photo
    }

    public static func prepare(_ record: LifeRecord, media: MediaStore) throws -> Self {
        guard let refs = record.media else { return Self(record: record, photo: nil) }
        let url = media.url(for: refs.original)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            throw LANSyncError.missingPhoto
        }
        guard size <= LANWire.maxPhotoBytes else { throw LANSyncError.recordTooLarge }
        guard let photo = try? media.data(refs.original) else { throw LANSyncError.missingPhoto }
        return Self(record: record, photo: photo)
    }
}

public enum LANReceipt: String, Codable, Sendable {
    case imported, skipped, rejected, needsPhoto
}

public enum LANSyncSignal: Codable, Sendable {
    case poll
    case completed(request: UUID?, failedRecords: Int)
}

public enum LANCreationRequest: Codable, Sendable {
    case list(after: String?)
    case record(id: String)

    fileprivate func validate() throws {
        switch self {
        case .list(let cursor):
            if let cursor, UUID(uuidString: cursor) == nil { throw LANSyncError.invalidTransfer }
        case .record(let id):
            guard UUID(uuidString: id) != nil else { throw LANSyncError.invalidTransfer }
        }
    }
}

public enum LANCreationResult: Codable, Sendable {
    case record(LANRecord)
    case noLongerOffered
    case unavailable
}

public enum LANWire {
    public static let maxPhotoBytes = 20 * 1_024 * 1_024
    public static let maxFrameBytes = 28 * 1_024 * 1_024
    public static let maxReceiptBytes = 256
    public static let maxInventoryIDs = 256
    public static let maxInventoryBytes = 12 * 1_024
    private static let requestContext = Data("shake-lan-v3/record".utf8)
    private static let receiptContext = Data("shake-lan-v3/receipt".utf8)
    private static let inventoryContext = Data("shake-lan-v3/inventory".utf8)
    private static let missingContext = Data("shake-lan-v3/missing".utf8)
    private static let syncSignalContext = Data("shake-lan-v3/sync-signal".utf8)
    private static let syncReplyContext = Data("shake-lan-v3/sync-reply".utf8)
    private static let creationRequestContext = Data("shake-lan-v3/creation-request".utf8)
    private static let creationListContext = Data("shake-lan-v3/creation-list".utf8)
    private static let creationRecordContext = Data("shake-lan-v3/creation-record".utf8)

    static func sealCreationRequest(_ request: LANCreationRequest, pairing: LANPairing) throws -> Data {
        try request.validate()
        return try seal(ShakeCoding.encoder.encode(request), pairing: pairing, context: creationRequestContext)
    }

    public static func openCreationRequest(_ bytes: Data, pairing: LANPairing) throws -> LANCreationRequest {
        guard bytes.count <= maxReceiptBytes else { throw LANSyncError.invalidTransfer }
        let data = try open(bytes, pairing: pairing, context: creationRequestContext)
        let request = try ShakeCoding.decoder.decode(LANCreationRequest.self, from: data)
        try request.validate()
        return request
    }

    public static func sealCreationIDs(_ ids: [String], request: Data, pairing: LANPairing) throws -> Data {
        try validateIDs(ids, allowEmpty: true)
        return try seal(ShakeCoding.encoder.encode(ids), pairing: pairing,
                        context: creationListContext + Data(SHA256.hash(data: request)))
    }

    static func openCreationIDs(_ bytes: Data, request: Data, after cursor: String?, pairing: LANPairing) throws -> [String] {
        let data = try open(bytes, pairing: pairing, context: creationListContext + Data(SHA256.hash(data: request)))
        let ids = try ShakeCoding.decoder.decode([String].self, from: data)
        try validateIDs(ids, allowEmpty: true)
        guard ids == ids.sorted(), ids.first.map({ $0 > (cursor ?? "") }) ?? true else { throw LANSyncError.invalidTransfer }
        return ids
    }

    public static func sealCreationRecord(_ result: LANCreationResult, request: Data, pairing: LANPairing) throws -> Data {
        let encoder = recordEncoder()
        var payload = try encoder.encode(result)
        if payload.count + 28 > maxFrameBytes {
            payload = try encoder.encode(LANCreationResult.unavailable)
        }
        return try seal(payload, pairing: pairing, context: creationRecordContext + Data(SHA256.hash(data: request)))
    }

    static func openCreationRecord(_ bytes: Data, request: Data, pairing: LANPairing) throws -> LANCreationResult {
        let data = try open(bytes, pairing: pairing, context: creationRecordContext + Data(SHA256.hash(data: request)))
        return try recordDecoder().decode(LANCreationResult.self, from: data)
    }

    static func sealSyncSignal(_ signal: LANSyncSignal, pairing: LANPairing) throws -> Data {
        try seal(ShakeCoding.encoder.encode(signal), pairing: pairing, context: syncSignalContext)
    }

    public static func openSyncSignal(_ bytes: Data, pairing: LANPairing) throws -> LANSyncSignal {
        guard bytes.count <= maxReceiptBytes else { throw LANSyncError.invalidTransfer }
        let data = try open(bytes, pairing: pairing, context: syncSignalContext)
        return try ShakeCoding.decoder.decode(LANSyncSignal.self, from: data)
    }

    public static func sealSyncReply(_ pending: UUID?, request: Data, pairing: LANPairing) throws -> Data {
        try seal(ShakeCoding.encoder.encode(pending), pairing: pairing,
                 context: syncReplyContext + Data(SHA256.hash(data: request)))
    }

    static func openSyncReply(_ bytes: Data, request: Data, pairing: LANPairing) throws -> UUID? {
        let data = try open(bytes, pairing: pairing, context: syncReplyContext + Data(SHA256.hash(data: request)))
        return try ShakeCoding.decoder.decode(UUID?.self, from: data)
    }

    // A fresh challenge binds each mutation to the live TCP connection.
    public static func challenge() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public static func bind(_ request: Data, challenge: Data, pairing: LANPairing) throws -> Data {
        guard challenge.count == 32 else { throw LANSyncError.invalidTransfer }
        let tag = HMAC<SHA256>.authenticationCode(for: challenge + request, using: SymmetricKey(data: pairing.secret))
        return Data(tag) + request
    }

    public static func unbind(_ message: Data, challenge: Data, pairing: LANPairing) throws -> Data {
        let request = Data(message.dropFirst(32))
        guard message.count > 32,
              HMAC<SHA256>.isValidAuthenticationCode(message.prefix(32), authenticating: challenge + request,
                                                      using: SymmetricKey(data: pairing.secret)) else {
            throw LANSyncError.invalidTransfer
        }
        return request
    }

    public static func fingerprint(_ record: LifeRecord) throws -> String {
        var value = record
        value.revision = 0
        value.dirty = false
        value.syncWriter = nil
        if let refs = value.media {
            value.media = MediaRefs(original: "", thumbnail: "", preview: "", originalSHA256: refs.originalSHA256)
        }
        return Data(SHA256.hash(data: try recordEncoder().encode(value))).base64EncodedString()
    }

    private static func recordEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Int64((date.timeIntervalSince1970 * 1_000).rounded()))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func sealVersions(_ records: [LifeRecord], pairing: LANPairing) throws -> Data {
        try validateIDs(records.map(\.id), allowEmpty: true)
        var versions: [String: String] = [:]
        for record in records { versions[record.id] = try fingerprint(record) }
        return try seal(ShakeCoding.encoder.encode(versions), pairing: pairing, context: Data("versions".utf8))
    }

    public static func openVersions(_ bytes: Data, pairing: LANPairing) throws -> [String: String] {
        guard bytes.count <= maxInventoryIDs * 120 else { throw LANSyncError.invalidTransfer }
        let payload = try open(bytes, pairing: pairing, context: Data("versions".utf8))
        let versions = try ShakeCoding.decoder.decode([String: String].self, from: payload)
        try validateIDs(Array(versions.keys), allowEmpty: true)
        return versions
    }

    // The authenticated inventory has a small frame limit and carries IDs only.
    public static func sealInventory(_ ids: [String], pairing: LANPairing) throws -> Data {
        try validateIDs(ids, allowEmpty: false)
        return try seal(ShakeCoding.encoder.encode(ids), pairing: pairing, context: inventoryContext)
    }

    public static func openInventory(_ bytes: Data, pairing: LANPairing) throws -> [String] {
        guard bytes.count <= maxInventoryBytes else { throw LANSyncError.invalidTransfer }
        let ids = try ShakeCoding.decoder.decode([String].self, from: open(bytes, pairing: pairing, context: inventoryContext))
        try validateIDs(ids, allowEmpty: false)
        return ids
    }

    public static func sealMissingIDs(_ ids: [String], request: Data, pairing: LANPairing) throws -> Data {
        try validateIDs(ids, allowEmpty: true)
        return try seal(ShakeCoding.encoder.encode(ids), pairing: pairing,
                        context: missingContext + Data(SHA256.hash(data: request)))
    }

    public static func openMissingIDs(_ bytes: Data, request: Data, offered: [String], pairing: LANPairing) throws -> Set<String> {
        guard bytes.count <= maxInventoryBytes else { throw LANSyncError.invalidTransfer }
        let payload = try open(bytes, pairing: pairing, context: missingContext + Data(SHA256.hash(data: request)))
        let ids = try ShakeCoding.decoder.decode([String].self, from: payload)
        try validateIDs(ids, allowEmpty: true)
        let missing = Set(ids)
        guard missing.isSubset(of: Set(offered)) else { throw LANSyncError.invalidTransfer }
        return missing
    }

    private static func validateIDs(_ ids: [String], allowEmpty: Bool) throws {
        guard (allowEmpty || !ids.isEmpty), ids.count <= maxInventoryIDs,
              Set(ids).count == ids.count, ids.allSatisfy({ UUID(uuidString: $0) != nil }) else {
            throw LANSyncError.invalidTransfer
        }
    }

    public static func sealRequest(_ item: LANRecord, pairing: LANPairing) throws -> Data {
        guard (item.photo?.count ?? 0) <= maxPhotoBytes else { throw LANSyncError.recordTooLarge }
        let plaintext = try recordEncoder().encode(item)
        guard plaintext.count + 28 <= maxFrameBytes else { throw LANSyncError.recordTooLarge }
        return try seal(plaintext, pairing: pairing, context: requestContext)
    }

    public static func openRequest(_ bytes: Data, pairing: LANPairing) throws -> LANRecord {
        guard bytes.count <= maxFrameBytes else { throw LANSyncError.recordTooLarge }
        let plaintext = try open(bytes, pairing: pairing, context: requestContext)
        return try recordDecoder().decode(LANRecord.self, from: plaintext)
    }

    private static func recordDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try Date(timeIntervalSince1970: Double($0.singleValueContainer().decode(Int64.self)) / 1_000) }
        return decoder
    }

    public static func sealReceipt(_ receipt: LANReceipt, request: Data, pairing: LANPairing) throws -> Data {
        try seal(Data(receipt.rawValue.utf8), pairing: pairing, context: receiptContext + Data(SHA256.hash(data: request)))
    }

    public static func openReceipt(_ bytes: Data, request: Data, pairing: LANPairing) throws -> LANReceipt {
        let plaintext = try open(bytes, pairing: pairing, context: receiptContext + Data(SHA256.hash(data: request)))
        guard let value = String(data: plaintext, encoding: .utf8), let receipt = LANReceipt(rawValue: value) else {
            throw LANSyncError.invalidTransfer
        }
        return receipt
    }

    private static func seal(_ plaintext: Data, pairing: LANPairing, context: Data) throws -> Data {
        guard let result = try AES.GCM.seal(plaintext, using: SymmetricKey(data: pairing.secret),
                                            authenticating: context).combined else { throw LANSyncError.invalidTransfer }
        return result
    }

    private static func open(_ bytes: Data, pairing: LANPairing, context: Data) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: SymmetricKey(data: pairing.secret),
                                    authenticating: context)
        } catch {
            throw LANSyncError.invalidTransfer
        }
    }
}
