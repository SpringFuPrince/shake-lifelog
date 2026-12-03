import ShakeCore
import XCTest
@testable import ShakeUI

final class ReliefPresentationTests: XCTestCase {
    @MainActor
    func testWeekSummaryUsesEachRecordsCaptureDay() throws {
        let dates = Date.ISO8601FormatStyle()
        let now = try dates.parse("2026-11-30T10:00:00Z")
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = .gmt
        let records = [
            LifeRecord(id: "future", category: .daily, capturedAt: try dates.parse("2026-11-30T11:00:00Z"),
                       timezone: "UTC", payload: RecordPayload()),
            LifeRecord(id: "sunday-in-los-angeles", category: .daily, capturedAt: try dates.parse("2026-11-30T03:00:00Z"),
                       timezone: "America/Los_Angeles", payload: RecordPayload()),
            LifeRecord(id: "monday-in-shanghai", category: .daily, capturedAt: try dates.parse("2026-11-29T20:00:00Z"),
                       timezone: "Asia/Shanghai", payload: RecordPayload())
        ]

        let week = ReliefDashboard.weekSummary(records, through: now, calendar: calendar)
        XCTAssertEqual(week.records.map(\.id), ["monday-in-shanghai"])
    }

    func testPhoneMealListTitleOmitsPercentageAndSourceButKeepsDetail() {
        var record = LifeRecord(category: .food, payload: RecordPayload(meal: .lunch, eatenPercent: 50))
        XCTAssertEqual(record.phoneListTitle, "午餐")
        XCTAssertTrue(record.summary.contains("来源未知"))
        XCTAssertTrue(record.summary.contains("50%"))

        record.payload.meal = nil
        XCTAssertEqual(record.phoneListTitle, "饮食记录")
        record.payload.title = "  番茄鸡蛋面  "
        XCTAssertEqual(record.phoneListTitle, "番茄鸡蛋面")
    }
}
