import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import ShakeCore

final class RecordDraftTests: XCTestCase {
    func testDefaultsDoNotCountAsManualContent() {
        var draft = RecordDraft(category: .weight, lastWeight: 62.5)
        XCTAssertFalse(draft.canSave)
        draft.payload.weightInherited = false
        XCTAssertTrue(draft.canSave)

        draft = RecordDraft(category: .food)
        XCTAssertFalse(draft.canSave)
        draft.confirmOptions()
        XCTAssertTrue(draft.canSave)
        draft.select(.mood)
        XCTAssertFalse(draft.canSave)
    }

    func testUncategorizedSentenceAndUnrecognizedPhotoSaveAsDaily() {
        var draft = RecordDraft(needsCategory: true)
        XCTAssertFalse(draft.canSave)
        draft.payload.note = "走到桥边"
        XCTAssertTrue(draft.canSave)
        XCTAssertEqual(draft.category, .daily)
        let photo = ClassificationPolicy.draft(from: [], at: .now, lastWeight: nil).draft
        XCTAssertTrue(photo.canSave)
        XCTAssertEqual(photo.category, .daily)
    }

    func testOptionalFieldsRequireExplicitSelectionAndCanBeCleared() {
        var draft = RecordDraft(category: .food, hasPhoto: true)
        XCTAssertNil(draft.payloadForSave.eatenPercent)
        draft.setEatenPercent(80)
        XCTAssertEqual(draft.payloadForSave.eatenPercent, 80)
        XCTAssertEqual(draft.payloadForSave.eatenPercentConfirmed, true)
        draft.setEatenPercent(nil)
        XCTAssertNil(draft.payloadForSave.eatenPercentConfirmed)
        draft.select(.mood)
        XCTAssertNil(draft.payloadForSave.mood)
        draft.setMood(.calm)
        XCTAssertEqual(draft.payloadForSave.moodConfirmed, true)
        draft.setMood(nil)
        XCTAssertNil(draft.payloadForSave.mood)
        draft.hasPhoto = false
        XCTAssertFalse(draft.canSave)
    }

    func testLegacyValuesKeepUnknownOriginWhenEditingOtherFields() throws {
        let old = try JSONDecoder().decode(RecordPayload.self, from: Data(#"{"eatenPercent":80,"mood":"calm"}"#.utf8))
        var draft = RecordDraft(record: LifeRecord(category: .food, payload: old))
        draft.payload.note = "补写"
        XCTAssertEqual(draft.payloadForSave.eatenPercent, 80)
        XCTAssertNil(draft.payloadForSave.eatenPercentConfirmed)
        XCTAssertEqual(draft.payloadForSave.mood, .calm)
        XCTAssertNil(draft.payloadForSave.moodConfirmed)
    }

    func testAdoptingPhotoTimeUsesItsLocalDayAndRefreshesOnlySuggestedMeal() throws {
        let destinationData = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(destinationData, UTType.jpeg.identifier as CFString, 1, nil))
        let context = try XCTUnwrap(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try XCTUnwrap(context.makeImage())
        let metadata = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:11:24 19:30:00",
                                                         kCGImagePropertyExifOffsetTimeOriginal: "-08:00"]]
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let stamp = try XCTUnwrap(MediaStore.captureTime(from: destinationData as Data))
        XCTAssertEqual(stamp.date, try Date.ISO8601FormatStyle().parse("2026-11-25T03:30:00Z"))
        var draft = RecordDraft(category: .food)
        draft.setEventTime(stamp.date, timeZone: stamp.timeZone)
        XCTAssertEqual(draft.payload.meal, .dinner)
        let record = LifeRecord(category: .food, capturedAt: draft.capturedAt, timezone: draft.timeZone.identifier, payload: draft.payloadForSave)
        XCTAssertEqual(record.captureDay, "2026-11-24")
        draft.setMeal(.snack)
        draft.setEventTime(stamp.date.addingTimeInterval(60))
        XCTAssertEqual(draft.payload.meal, .snack)
        XCTAssertNil(MediaStore.captureTime(from: Data()))
    }

    func testExerciseAllowsMissingDurationAndPreservesText() {
        XCTAssertEqual(Category.allCases.map(\.rawValue), ["food", "weight", "mood", "knowledge", "sport"])
        var draft = RecordDraft(category: .sport)
        XCTAssertFalse(draft.canSave)
        draft.payload.activity = "散步"
        XCTAssertNil(draft.payload.durationMinutes)
        XCTAssertTrue(draft.canSave)
        draft.payload.durationMinutes = 0
        XCTAssertFalse(draft.canSave)
        draft.select(.mood)
        XCTAssertEqual(draft.payload.activity, "散步")
        XCTAssertNil(draft.payload.durationMinutes)
    }

    func testPhotoOnlyWeightDoesNotInheritUnconfirmedValue() {
        let draft = RecordDraft(category: .weight, lastWeight: 62.5, hasPhoto: true)
        XCTAssertTrue(draft.canSave)
        XCTAssertNil(draft.payloadForSave.weight)
    }
}
