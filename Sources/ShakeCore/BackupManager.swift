import Foundation
import ZIPFoundation
public enum RestoreMode { case merge, replace }
private struct BackupManifest: Codable { var formatVersion: Int; var exportedAt: Date; var records: [LifeRecord] }

public struct BackupPreview {
    public let records: Int
    public let duplicates: Int
    public let incompletePhotos: Int
}

public final class BackupManager {
    private let repository: RecordRepository
    private let media: MediaStore
    public init(repository: RecordRepository, media: MediaStore) { self.repository = repository; self.media = media }

    public func export(to destination: URL) throws {
        let files = FileManager.default
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(".shake-export-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }

        let archiveURL = staging.appendingPathComponent("backup.zip")
        try writeArchive(to: archiveURL, staging: staging)

        if files.fileExists(atPath: destination.path) {
            let info = try destination.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw ShakeError.invalidBackup }
            _ = try files.replaceItemAt(destination, withItemAt: archiveURL)
        } else {
            try files.moveItem(at: archiveURL, to: destination)
        }
    }

    private func writeArchive(to destination: URL, staging: URL) throws {
        let records = try repository.list(includeDeleted: false)
        let manifest = BackupManifest(formatVersion: 1, exportedAt: .now, records: records)
        let manifestURL = staging.appendingPathComponent("manifest.json")
        try ShakeCoding.encoder.encode(manifest).write(to: manifestURL)

        let archive = try Archive(url: destination, accessMode: .create, pathEncoding: nil)
        try archive.addEntry(with: "manifest.json", fileURL: manifestURL)
        var archivedPaths = Set<String>()
        for record in records {
            guard let refs = record.media else { continue }
            for path in [refs.original, refs.thumbnail, refs.preview] where archivedPaths.insert(path).inserted {
                let source = media.url(for: path)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                let info = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true else { throw ShakeError.missingMedia }
                try archive.addEntry(with: "media/\(path)", fileURL: source)
            }
        }
    }

    private func readManifest(_ archive: Archive) throws -> BackupManifest {
        guard let entry = archive["manifest.json"], entry.type == .file else { throw ShakeError.invalidBackup }
        var data = Data()
        let checksum = try archive.extract(entry) { data.append($0) }
        guard checksum == entry.checksum else { throw ShakeError.invalidBackup }
        let manifest = try ShakeCoding.decoder.decode(BackupManifest.self, from: data)
        guard manifest.formatVersion == 1,
              Set(manifest.records.map(\.id)).count == manifest.records.count else { throw ShakeError.invalidBackup }
        return manifest
    }

    public func preview(from source: URL) throws -> BackupPreview {
        let archive = try Archive(url: source, accessMode: .read)
        let manifest = try readManifest(archive)
        let existing = Set(try repository.list(includeDeleted: true).map(\.id))
        let files = Set(archive.filter { $0.type == .file }.map(\.path))
        let incomplete = manifest.records.compactMap(\.media).filter { refs in
            [refs.original, refs.preview, refs.thumbnail].contains { !files.contains("media/" + $0) }
        }
        return BackupPreview(records: manifest.records.count,
                             duplicates: manifest.records.filter { existing.contains($0.id) }.count,
                             incompletePhotos: incomplete.count)
    }

    public func restore(from source: URL, mode: RestoreMode) throws {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let archive = try Archive(url: source, accessMode: .read)
        let manifest = try readManifest(archive)
        var entries: [String: Entry] = [:]
        for entry in archive where entry.type == .file {
            guard entries.updateValue(entry, forKey: entry.path) == nil else { throw ShakeError.invalidBackup }
        }
        let existing = Set(try repository.list(includeDeleted: true).map(\.id))
        var imported = manifest.records.filter { mode == .replace || !existing.contains($0.id) }
        var created: [URL] = []
        do {
            for index in imported.indices {
                imported[index].dirty = true
                guard let refs = imported[index].media else { continue }
                let directory = UUID().uuidString
                created.append(media.url(for: directory))
                let fresh = MediaRefs(original: directory + "/original.jpg", thumbnail: directory + "/thumbnail.jpg",
                                      preview: directory + "/preview.jpg", originalSHA256: refs.originalSHA256)
                try FileManager.default.createDirectory(at: media.url(for: directory), withIntermediateDirectories: false)
                for (path, target) in [(refs.original, fresh.original), (refs.thumbnail, fresh.thumbnail), (refs.preview, fresh.preview)] {
                    if let entry = entries["media/" + path] {
                        let checksum = try archive.extract(entry, to: media.url(for: target))
                        guard checksum == entry.checksum else { throw ShakeError.invalidBackup }
                    }
                }
                imported[index].media = fresh
            }
            switch mode {
            case .replace: try repository.replaceAll(with: imported)
            case .merge:
                try repository.database.transaction {
                    for record in imported where try repository.get(record.id, includeDeleted: true) == nil {
                        try repository.save(record)
                    }
                }
            }
        } catch {
            for url in created { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
}
