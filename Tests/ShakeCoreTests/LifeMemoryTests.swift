import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ShakeCore

final class LifeMemoryTests: XCTestCase {
    func testAnniversaryUsesTheRecordsLocalDayAndIgnoresUnavailablePhotos() async throws {
        let (media, root) = try makeMedia()
        defer { try? FileManager.default.removeItem(at: root) }
        let anniversary = try record("anniversary", "2025-11-29T20:00:00Z", media, zone: "Asia/Shanghai")
        let recent = try record("recent", "2026-11-29T12:00:00Z", media)
        let missing = try record("missing", "2024-11-30T12:00:00Z", media, note: "周末散步")
        try media.remove(record: missing)
        var deleted = try record("deleted", "2023-11-30T12:00:00Z", media, note: "沿江散步")
        deleted.deletedAt = date("2026-11-29T12:00:00Z")
        let today = try record("today", "2026-11-30T10:00:00Z", media)
        let service = LifeMemoryService(mediaRoot: media.root)
        let result = await service.prepare(records: [today, missing, deleted, recent, anniversary],
                                           now: date("2026-11-30T12:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(result?.record.id, "anniversary")
        XCTAssertEqual(result?.record.captureDay, "2025-11-30")
        XCTAssertEqual(result?.isForDay(date("2026-11-30T23:59:00Z"), timeZone: .gmt), true)
        XCTAssertEqual(result?.isForDay(date("2026-12-01T00:00:00Z"), timeZone: .gmt), false)
    }

    func testDailyChoicePersistsAndDuplicatePhotoIsExcludedDuringCooldown() async throws {
        let (media, root) = try makeMedia()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try record("original", "2025-11-30T12:00:00Z", media, legacy: false)
        var duplicate = original
        duplicate.id = "duplicate"
        let other = try record("other", "2025-12-01T12:00:00Z", media)
        let service = LifeMemoryService(mediaRoot: media.root)
        let first = await service.prepare(records: [original], now: date("2026-11-30T08:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(first?.record.id, "original")

        let reopened = LifeMemoryService(mediaRoot: media.root)
        let sameDay = await reopened.prepare(records: [duplicate, other, original], now: date("2026-11-30T21:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(sameDay?.record.id, "original")
        let nextDay = await reopened.prepare(records: [duplicate, other, original], now: date("2026-12-01T08:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(nextDay?.record.id, "other")
        let exhausted = await reopened.prepare(records: [duplicate, other, original], now: date("2026-12-02T08:00:00Z"), timeZone: .gmt)
        XCTAssertNil(exhausted)
        let pastCooldown = await reopened.prepare(records: [original], now: date("2026-12-08T08:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(pastCooldown?.record.id, "original")
    }

    func testComparableRecordsFavorAnUnderrepresentedCategory() async throws {
        let (media, root) = try makeMedia()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try record("first", "2025-11-30T12:00:00Z", media)
        let sameCategory = try record("a-sport", "2025-12-01T12:00:00Z", media, note: "周末散步")
        var otherCategory = try record("b-daily", "2025-12-01T12:00:00Z", media, note: "周末散步")
        otherCategory.category = .daily
        let service = LifeMemoryService(mediaRoot: media.root)
        _ = await service.prepare(records: [first], now: date("2026-11-30T12:00:00Z"), timeZone: .gmt)
        let result = await service.prepare(records: [first, sameCategory, otherCategory],
                                           now: date("2026-12-01T12:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(result?.record.id, "b-daily")
    }

    func testEditsRefreshTheRecordAndRemovalPromotesAnotherRecordThatDay() async throws {
        let (media, root) = try makeMedia()
        defer { try? FileManager.default.removeItem(at: root) }
        var first = try record("first", "2025-11-30T12:00:00Z", media, note: "  周末散步\n河边起风了  ")
        let second = try record("second", "2025-12-17T12:00:00Z", media)
        let now = date("2026-11-30T12:00:00Z")
        let service = LifeMemoryService(mediaRoot: media.root)
        let initial = await service.prepare(records: [first, second], now: now, timeZone: .gmt)
        XCTAssertEqual(initial?.record.id, "first")

        first.payload.note = "和朋友去河边骑车"
        first.updatedAt = now
        let edited = await service.prepare(records: [first, second], now: now, timeZone: .gmt)
        XCTAssertEqual(edited?.record.id, "first")
        XCTAssertEqual(edited?.record.payload.note, "和朋友去河边骑车")

        try media.remove(record: first)
        let replacement = await service.prepare(records: [first, second], now: now, timeZone: .gmt)
        XCTAssertEqual(replacement?.record.id, "second")
    }

    func testSelectedPhotoReturnsWhenItsPreviewBecomesAvailableAgain() async throws {
        let (media, root) = try makeMedia()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try record("first", "2025-11-30T12:00:00Z", media)
        let preview = try XCTUnwrap(first.media?.preview)
        let data = try media.data(preview)
        let now = date("2026-11-30T12:00:00Z")
        let service = LifeMemoryService(mediaRoot: media.root)
        let initial = await service.prepare(records: [first], now: now, timeZone: .gmt)
        XCTAssertEqual(initial?.record.id, "first")

        try media.remove(record: first)
        let missing = await service.prepare(records: [first], now: now, timeZone: .gmt)
        XCTAssertNil(missing)
        try media.save(data, at: preview)
        let repaired = await service.prepare(records: [first], now: now, timeZone: .gmt)
        XCTAssertEqual(repaired?.record.id, "first")
    }

    func testGeneratedTitleCanCombineTheImageAndNoteWithoutInventingADetail() {
        let record = LifeRecord(category: .daily, payload: RecordPayload(note: "下楼去散步"))
        XCTAssertEqual(MemoryTitle.grounded("散步时光里的猫", for: record, subject: .cat), "散步时光里的猫")
        XCTAssertNil(MemoryTitle.grounded("在巴黎散步遇到的猫", for: record, subject: .cat))
        XCTAssertNil(MemoryTitle.grounded("散步\n镜头里的猫", for: record, subject: .cat))
        XCTAssertNil(MemoryTitle.grounded("下楼去散步。", for: record, subject: .cat))
    }

    func testBackupTitleComposesTheNoteAndPhotoIntoANewTitle() {
        let record = LifeRecord(category: .daily, capturedAt: date("2026-11-30T07:00:00Z"), timezone: "Asia/Shanghai",
                                payload: RecordPayload(note: "下楼去散步，路上看到一只猫。"))
        XCTAssertEqual(MemoryTitle.fallback(for: record, subject: .cat), "午后的散步与猫")
    }

    func testBackupTitleUsesThePhotosLocalTimeWithoutANote() {
        let moment = date("2026-11-30T13:00:00Z")
        let record = LifeRecord(category: .daily, capturedAt: moment, timezone: "Asia/Shanghai", payload: RecordPayload())
        XCTAssertEqual(MemoryTitle.fallback(for: record, subject: .cat), "夜里入镜的猫")
        XCTAssertEqual(MemoryTitle.fallback(for: record, subject: nil), "夜里的一帧日常")
    }

    func testBackupTitleDoesNotTurnAnUnfinishedPlanIntoARecordedActivity() {
        let record = LifeRecord(category: .daily, capturedAt: date("2026-11-30T15:00:00Z"), timezone: "GMT",
                                payload: RecordPayload(note: "今天没去散步，明天想去骑车。"))
        XCTAssertEqual(MemoryTitle.fallback(for: record, subject: .cat), "午后入镜的猫")
    }

    func testBackupTitleUsesPhotoAndMealWhenTheRecordHasNoText() {
        let breakfast = LifeRecord(category: .food, capturedAt: date("2026-11-30T07:00:00Z"), timezone: "GMT",
                                   payload: RecordPayload(meal: .breakfast))
        XCTAssertEqual(MemoryTitle.fallback(for: breakfast, subject: .bread), "早餐里的面包")
        XCTAssertEqual(MemoryTitle.fallback(for: breakfast, subject: nil), "清晨的早餐")
    }

    func testBackupTitlePrefersTheRecordWhenItsTextAndImageCouldConflict() {
        let breakfast = LifeRecord(category: .food, capturedAt: date("2026-11-30T07:00:00Z"), timezone: "GMT",
                                   payload: RecordPayload(meal: .breakfast, note: "只喝了一杯豆浆"))
        XCTAssertEqual(MemoryTitle.fallback(for: breakfast, subject: .bread), "清晨的豆浆")
    }

    func testClearingTheLibraryResetsPersistedMemoryHistory() async throws {
        let (media, root) = try makeMedia()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try record("first", "2025-11-30T12:00:00Z", media)
        let service = LifeMemoryService(mediaRoot: media.root)
        _ = await service.prepare(records: [first], now: date("2026-11-30T12:00:00Z"), timeZone: .gmt)
        try await service.clear()
        try await service.clear()

        let reopened = LifeMemoryService(mediaRoot: media.root)
        let restored = await reopened.prepare(records: [first], now: date("2026-12-01T12:00:00Z"), timeZone: .gmt)
        XCTAssertEqual(restored?.record.id, "first")
    }

    private func makeMedia() throws -> (MediaStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (try MediaStore(root: root.appendingPathComponent("Media")), root)
    }

    private func record(_ id: String, _ timestamp: String, _ media: MediaStore, zone: String = "GMT",
                        note: String? = nil, legacy: Bool = true) throws -> LifeRecord {
        let context = try XCTUnwrap(CGContext(data: nil, width: 48, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 48, height: 32))
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        var refs = try media.process(data as Data, recordID: id)
        if legacy { refs.originalSHA256 = nil }
        return LifeRecord(id: id, category: .sport, capturedAt: date(timestamp), timezone: zone,
                          payload: RecordPayload(note: note), media: refs, updatedAt: date(timestamp))
    }

    private func date(_ value: String) -> Date { try! Date.ISO8601FormatStyle().parse(value) }
}
