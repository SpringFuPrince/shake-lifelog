import XCTest
import ShakeCore

final class RecordSearchTests: XCTestCase {
    func testMultipleCategoriesMatchEitherCategoryAlongsideTextAndDate() throws {
        let date = try Date.ISO8601FormatStyle().parse("2026-11-25T17:00:00Z")
        func record(_ category: ShakeCore.Category, note: String = "沿河", when: Date? = nil) -> LifeRecord {
            LifeRecord(category: category, capturedAt: when ?? date, timezone: "Asia/Shanghai",
                       payload: RecordPayload(note: note))
        }
        let filter = RecordSearch(keyword: "沿河", categories: [.food, .sport], from: "2026-11-26", through: "2026-11-26")
        XCTAssertTrue(filter.matches(record(.food)))
        XCTAssertTrue(filter.matches(record(.sport)))
        XCTAssertFalse(filter.matches(record(.daily)))
        XCTAssertFalse(filter.matches(record(.sport, note: "室内")))
        XCTAssertFalse(filter.matches(record(.food, when: date.addingTimeInterval(-86_400))))
        XCTAssertTrue(RecordSearch(categories: []).matches(record(.daily)))
    }

    func testSavedTextFieldsAndCaptureDayInCombination() throws {
        let date = try Date.ISO8601FormatStyle().parse("2026-11-25T17:00:00Z")
        let record = LifeRecord(category: .knowledge, capturedAt: date, timezone: "Asia/Shanghai",
                                payload: RecordPayload(title: "学习 SwiftUI", content: "离线正文", note: "读书摘录",
                                                       tags: ["读书会"], activity: "沿河散步"))
        for term in [" swiftui ", "正文", "摘录", "读书会", "散步"] {
            XCTAssertTrue(RecordSearch(keyword: term, category: .knowledge,
                                       from: "2026-11-26", through: "2026-11-26").matches(record))
        }
        XCTAssertFalse(RecordSearch(keyword: "其他").matches(record))
        XCTAssertFalse(RecordSearch(category: .sport).matches(record))
        XCTAssertFalse(RecordSearch(through: "2026-11-25").matches(record))
        XCTAssertFalse(RecordSearch(from: "2026-11-27").matches(record))
        let photoOnly = LifeRecord(category: .sport, capturedAt: date, timezone: "Asia/Shanghai",
                                   payload: .init(), media: .init(original: "a", thumbnail: "b", preview: "c"))
        XCTAssertTrue(RecordSearch(keyword: " ", category: .sport, from: "2026-11-26").matches(photoOnly))
    }
}
