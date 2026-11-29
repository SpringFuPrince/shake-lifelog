import ShakeCore
import XCTest
@testable import ShakeUI

final class ReliefPresentationTests: XCTestCase {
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
