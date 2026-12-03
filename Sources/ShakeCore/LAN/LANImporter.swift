import Foundation

public struct LANImporter {
    let repository: RecordRepository
    private let media: MediaStore

    public init(repository: RecordRepository, media: MediaStore) {
        self.repository = repository
        self.media = media
    }

    public func missingRecordIDs(_ ids: [String]) throws -> [String] {
        let existing = try repository.existingRecordIDs(ids)
        return ids.filter { !existing.contains($0) }
    }

    public func changedIDs(_ versions: [String: String]) throws -> [String] {
        try versions.compactMap { id, version in
            guard let local = try repository.get(id, includeDeleted: true),
                  try LANWire.fingerprint(local) == version,
                  local.deletedAt != nil || (local.media.map(media.isAvailable) ?? true) else { return id }
            return nil
        }
    }

    public func importRecord(_ item: LANRecord) throws -> LANReceipt {
        try importRecord(item, insertOnly: false)
    }

    public func importMacCreation(_ item: LANRecord) throws -> LANReceipt {
        guard item.record.isMacCreation else { throw LANSyncError.invalidTransfer }
        return try importRecord(item, insertOnly: true)
    }

    public func macCreationIDs(after cursor: String?) throws -> [String] {
        try repository.macCreationIDs(after: cursor, limit: LANWire.maxInventoryIDs)
    }

    public func macCreation(id: String) throws -> LANCreationResult {
        guard let record = try repository.get(id), record.isMacCreation else { return .noLongerOffered }
        do { return .record(try LANRecord.prepare(record, media: media)) }
        catch let error as LANSyncError where error == .missingPhoto || error == .recordTooLarge { return .unavailable }
    }

    private func importRecord(_ item: LANRecord, insertOnly: Bool) throws -> LANReceipt {
        var record = item.record
        guard UUID(uuidString: record.id) != nil,
              (record.media != nil || item.photo == nil),
              (item.photo?.count ?? 0) <= LANWire.maxPhotoBytes else { throw LANSyncError.invalidTransfer }
        record.syncWriter = .iPhone
        let directory = "lan-" + UUID().uuidString.lowercased()
        var replaced: LifeRecord?
        do {
            let result: LANReceipt = try repository.database.transaction {
                let old = try repository.get(record.id, includeDeleted: true)
                if let old {
                    if insertOnly || old.retainsSyncState(over: record) { return .skipped }
                    if try LANWire.fingerprint(old) == LANWire.fingerprint(record),
                       old.deletedAt != nil || (old.media.map(media.isAvailable) ?? true) { return .skipped }
                }
                if let source = record.media {
                    if let hash = source.originalSHA256, let existing = old?.media,
                       existing.originalSHA256 == hash, media.isAvailable(existing) {
                        record.media = existing
                    } else {
                        let refs = MediaRefs(original: "\(directory)/original.jpg", thumbnail: "\(directory)/thumbnail.jpg",
                                             preview: "\(directory)/preview.jpg", originalSHA256: source.originalSHA256)
                        if let photo = item.photo {
                            try media.installCloudPhoto(photo, refs: refs)
                        } else if record.deletedAt == nil {
                            return .needsPhoto
                        }
                        record.media = refs
                    }
                }
                record.revision = old?.revision ?? 0
                record.dirty = insertOnly
                try repository.save(record)
                if old?.media != record.media { replaced = old }
                return .imported
            }
            if let refs = replaced?.media { try? removeUnreferencedDirectory(refs) }
            return result
        } catch {
            try? FileManager.default.removeItem(at: media.url(for: directory))
            throw error
        }
    }
    // Older backups can share photo directories between records.
    private func removeUnreferencedDirectory(_ refs: MediaRefs) throws {
        let components = refs.original.split(separator: "/")
        guard components.count == 2 else { return }
        let directory = String(components[0])
        let identifier = directory.hasPrefix("lan-") ? String(directory.dropFirst(4)) : directory
        guard UUID(uuidString: identifier) != nil else { return }
        let pattern = SQLiteValue.text(directory + "/*")
        try repository.database.transaction {
            let references = try repository.database.query("""
                SELECT 1 FROM records WHERE media_path GLOB ? OR thumbnail_path GLOB ? OR preview_path GLOB ? LIMIT 1
                """, [pattern, pattern, pattern])
            if references.isEmpty { try FileManager.default.removeItem(at: media.url(for: directory)) }
        }
    }

}
