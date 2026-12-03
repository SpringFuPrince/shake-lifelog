import CoreGraphics
import Foundation
import ImageIO

public struct LifeMemory: Sendable {
    public let record: LifeRecord
    fileprivate let photo: CGImage
    fileprivate let composition: MemoryCoverComposition
    fileprivate let selection: MemorySelection

    public func coverImage(for aspectRatio: CGFloat) -> CGImage {
        guard aspectRatio.isFinite, aspectRatio > 0 else { return photo }
        return composition.croppedImage(photo, aspectRatio: aspectRatio) ?? photo
    }

    public func isForDay(_ time: Date = .now, timeZone: TimeZone = .current) -> Bool {
        selection.day == MemoryDay(time, in: timeZone).number
    }
}

fileprivate struct MemorySelection: Equatable, Codable, Sendable {
    let day: Int
    let recordID: String
    let updatedAt: Date
    let media: MediaRefs
}

/// Each local or iCloud-backed record library has its own daily selection and cache.
public actor LifeMemoryService {
    private struct Exposure: Codable {
        let day: Int
        let recordID: String
        let digest: String?
        let category: Category
    }

    private struct PhotoFile: Hashable, Codable {
        let path: String
        let modified: Date?
        let size: Int?
    }

    private struct Photo {
        let file: PhotoFile
        let image: CGImage
    }

    private struct CachedScore: Codable {
        let points: Double?
        var lastUsed: Int
        let coverFraming: MemoryCoverComposition?
    }

    private struct Cache: Codable {
        var selection: MemorySelection?
        var history: [Exposure] = []
        var scores: [PhotoFile: CachedScore] = [:]
    }

    private let mediaRoot: URL
    private let cacheURL: URL
    private lazy var cache = (try? JSONDecoder().decode(Cache.self, from: Data(contentsOf: cacheURL))) ?? Cache()
    private var cover: Photo?

    public init(mediaRoot: URL) {
        self.mediaRoot = mediaRoot
        cacheURL = mediaRoot.deletingLastPathComponent().appendingPathComponent("life-memory-v1.json")
    }

    public func clear() throws {
        cache = Cache()
        cover = nil
        do { try FileManager.default.removeItem(at: cacheURL) }
        catch CocoaError.fileNoSuchFile { }
    }

    public func prepare(records: [LifeRecord], now: Date = .now, timeZone: TimeZone = .current) -> LifeMemory? {
        guard !Task.isCancelled else { return nil }
        let today = MemoryDay(now, in: timeZone)
        guard let media = try? MediaStore(root: mediaRoot) else { return nil }

        var awaitingSelectedPhoto = false
        if let selection = cache.selection, selection.day == today.number,
           let record = records.first(where: { $0.id == selection.recordID }),
           let refs = record.media, historicalDay(for: record, today: today, now: now) != nil {
            if let photo = loadPhoto(refs, in: media) {
                return select(record, refs: refs, photo: photo, day: today.number)
            }
            awaitingSelectedPhoto = true
        }

        let cooldown = (today.number - 7)...(today.number + 7)
        let history = cache.history.filter { cooldown.contains($0.day) }
        let recentIDs = Set(history.map(\.recordID))
        let recentDigests = Set(history.compactMap(\.digest))
        let recentCategories = history.suffix(3).map(\.category)
        let anniversaries = today.anniversaryScores
        // Cloud metadata can arrive before its files. Skip whole missing media directories up front.
        let localEntries = (try? FileManager.default.contentsOfDirectory(atPath: mediaRoot.path)).map { Set($0) }

        var candidates: [(record: LifeRecord, refs: MediaRefs, points: Double)] = []
        for record in records {
            guard !Task.isCancelled else { return nil }
            guard let refs = record.media, !recentIDs.contains(record.id),
                  refs.originalSHA256.map({ !recentDigests.contains($0) }) ?? true,
                  localEntries.map({ refs.hasPath(in: $0) }) ?? true,
                  let captured = historicalDay(for: record, today: today, now: now) else { continue }
            let age = today.number - captured.number
            let categoryPenalty = 8 * recentCategories.filter { $0 == record.category }.count
            let points = Self.timeScore(age: age, anniversary: anniversaries[captured.monthDay])
                + Self.recordValue(record.payload) - Double(categoryPenalty)
            candidates.append((record, refs, points))
        }
        candidates.sort {
            if $0.points != $1.points { return $0.points > $1.points }
            if $0.record.capturedAt != $1.record.capturedAt { return $0.record.capturedAt < $1.record.capturedAt }
            return $0.record.id < $1.record.id
        }

        var best: (record: LifeRecord, refs: MediaRefs, photo: Photo, points: Double)?
        var evaluated = 0
        for candidate in candidates {
            guard !Task.isCancelled else { return nil }
            let maximumCoverPoints = MemoryImageAnalysis.maximumAestheticPoints + MemoryCoverComposition.maximumQualityPoints
            if let best, best.points >= candidate.points + maximumCoverPoints { break }
            guard let photo = loadPhoto(candidate.refs, in: media) else { continue }
            let cover = analyzeCover(of: photo, day: today.number)
            let points = candidate.points + cover.composition.qualityPoints + (cover.aesthetics ?? 0)
            if best.map({ points > $0.points }) ?? true {
                best = (candidate.record, candidate.refs, photo, points)
            }
            evaluated += 1
            if evaluated == 12 { break }
        }
        guard !Task.isCancelled else { return nil }

        cache.history = history
        if let best {
            return select(best.record, refs: best.refs, photo: best.photo, day: today.number)
        }
        cover = nil
        if cache.selection != nil, !awaitingSelectedPhoto {
            cache.selection = nil
            saveCache()
        }
        return nil
    }

    private func historicalDay(for record: LifeRecord, today: MemoryDay, now: Date) -> MemoryDay? {
        guard record.deletedAt == nil, record.capturedAt < now else { return nil }
        let day = MemoryDay(record.capturedAt, in: record.captureTimeZone)
        return day.number < today.number ? day : nil
    }

    private func select(_ record: LifeRecord, refs: MediaRefs, photo: Photo, day: Int) -> LifeMemory {
        let selection = MemorySelection(day: day, recordID: record.id, updatedAt: record.updatedAt, media: refs)
        let selectionChanged = cache.selection != selection
        let needsComposition = cache.scores[photo.file]?.coverFraming == nil
        let analysis = analyzeCover(of: photo, day: day)
        if selectionChanged {
            cache.selection = selection
            let digest = refs.originalSHA256
            if !cache.history.contains(where: { $0.day == day && $0.recordID == record.id && $0.digest == digest }) {
                cache.history.append(Exposure(day: day, recordID: record.id, digest: digest, category: record.category))
            }
        }
        if selectionChanged || needsComposition { saveCache() }
        cover = photo
        return LifeMemory(record: record, photo: photo.image, composition: analysis.composition, selection: selection)
    }

    private func loadPhoto(_ refs: MediaRefs, in media: MediaStore) -> Photo? {
        for path in refs.memoryPaths where !path.isEmpty {
            let url = media.url(for: path)
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            let file = PhotoFile(path: path, modified: values.contentModificationDate, size: values.fileSize)
            if let cover, cover.file == file { return cover }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1_200
                  ] as CFDictionary) else { continue }
            return Photo(file: file, image: image)
        }
        return nil
    }

    private func analyzeCover(of photo: Photo, day: Int) -> (composition: MemoryCoverComposition, aesthetics: Double?) {
        if let score = cache.scores[photo.file], let composition = score.coverFraming {
            cache.scores[photo.file]?.lastUsed = day
            return (composition, score.points)
        }
        let composition = MemoryImageAnalysis.coverComposition(of: photo.image)
        let visibleImage = composition.croppedImage(photo.image) ?? photo.image
        let aesthetics = MemoryImageAnalysis.aesthetics(of: visibleImage)
        cache.scores[photo.file] = CachedScore(points: aesthetics, lastUsed: day, coverFraming: composition)
        return (composition, aesthetics)
    }

    private func saveCache() {
        if cache.scores.count > 256 {
            let oldest = cache.scores.sorted { $0.value.lastUsed < $1.value.lastUsed }.prefix(cache.scores.count - 256)
            for (file, _) in oldest { cache.scores.removeValue(forKey: file) }
        }
        if cache.history.count > 64 { cache.history = Array(cache.history.suffix(64)) }
        guard let data = try? JSONEncoder().encode(cache),
              (try? data.write(to: cacheURL, options: .atomic)) != nil else { return }
        var url = cacheURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private static func timeScore(age: Int, anniversary: Double?) -> Double {
        let depth = min(Double(age) / 30, 10)
        if age >= 350, let anniversary { return depth + anniversary }
        switch age {
        case 7: return depth + 10
        case 30, 90, 180: return depth + 16
        default: return depth
        }
    }

    private static func recordValue(_ payload: RecordPayload) -> Double {
        let texts = [payload.title, payload.activity, payload.note, payload.content]
        let textCount = texts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.count
        return Double(min(12, textCount * 6))
            + (payload.tags?.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) == true ? 3 : 0)
            + (payload.durationMinutes != nil || payload.moodConfirmed == true || payload.eatenPercentConfirmed == true ? 3 : 0)
    }
}

private extension MediaRefs {
    var memoryPaths: [String] { [preview, thumbnail, original] }

    func hasPath(in localEntries: Set<String>) -> Bool {
        memoryPaths.contains { path in
            guard let first = path.split(separator: "/").first(where: { $0 != "." && $0 != ".." }) else { return false }
            return localEntries.contains(String(first))
        }
    }
}

private struct MemoryDay {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private let date: Date
    let number: Int
    let monthDay: Int

    init(_ instant: Date, in zone: TimeZone) {
        var calendar = Self.utc
        calendar.timeZone = zone
        let components = calendar.dateComponents([.year, .month, .day], from: instant)
        date = Self.utc.date(from: components) ?? instant
        number = Int(floor(date.timeIntervalSince1970 / 86_400))
        monthDay = Self.monthDay(components)
    }

    var anniversaryScores: [Int: Double] {
        var scores: [Int: Double] = [:]
        for offset in -3...3 {
            guard let nearby = Self.utc.date(byAdding: .day, value: offset, to: date) else { continue }
            let components = Self.utc.dateComponents([.month, .day], from: nearby)
            let points = Double(48 - 7 * abs(offset))
            scores[Self.monthDay(components)] = points
            if components.month == 2, components.day == 28, Self.utc.range(of: .day, in: .month, for: nearby)?.count == 28 {
                scores[229] = points - 7
            }
        }
        return scores
    }

    private static func monthDay(_ components: DateComponents) -> Int {
        (components.month ?? 0) * 100 + (components.day ?? 0)
    }
}
