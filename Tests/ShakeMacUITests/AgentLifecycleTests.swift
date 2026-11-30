import Foundation
import Network
import XCTest

final class AgentLifecycleTests: XCTestCase {
    private let port: UInt16 = 17964

    func testReliefWorkspaceUsesStoredRecordsAndOpensSync() {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-AppleShowScrollBars", "Always"]
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_MCP_PORT"] = String(port)
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launch()
        app.activate()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.buttons["relief.memory"].waitForExistence(timeout: 10))
        XCTAssertFalse(window.staticTexts["记录概览"].exists)
        XCTAssertFalse(window.staticTexts["记录足迹"].exists)
        XCTAssertFalse(window.staticTexts["资料概览"].exists)
        XCTAssertFalse(window.buttons["拍摄"].exists)
        XCTAssertFalse(window.buttons["workspace.page.sync"].exists)
        XCTAssertFalse(window.staticTexts["设置"].exists)
        let search = window.buttons["relief.desktopSearch"]
        XCTAssertTrue(search.exists)
        XCTAssertGreaterThan(search.frame.width, 180)
        XCTAssertLessThan(search.frame.width, 300)
        XCTAssertEqual(window.buttons["relief.memory"].frame.minY, search.frame.minY, accuracy: 2)
        let movement = window.buttons["relief.desktopMovementArchive"]
        XCTAssertTrue(movement.exists)
        XCTAssertTrue(window.staticTexts["65"].exists)
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "ReliefMacWorkspace"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        XCTAssertFalse(window.staticTexts["按月回看"].exists)
        let recent = window.buttons["relief.desktopFootprintRecord.timeline-fixture-photo-0"]
        let yesterdayRecord = window.buttons["relief.desktopFootprintRecord.timeline-fixture-photo-6"]
        XCTAssertTrue(recent.exists)
        XCTAssertFalse(yesterdayRecord.exists)

        let calendar = Calendar(identifier: .gregorian)
        let dayStyle = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)
        let today = calendar.startOfDay(for: .now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let emptyDate = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let yesterdayDot = window.buttons["relief.desktopFootprint." + yesterday.formatted(dayStyle)]
        let emptyDot = window.buttons["relief.desktopFootprint." + emptyDate.formatted(dayStyle)]
        XCTAssertTrue(yesterdayDot.exists && yesterdayDot.isEnabled)
        XCTAssertTrue(emptyDot.exists && !emptyDot.isEnabled)

        let records = window.scrollViews["relief.desktopFootprintRecords"]
        guard records.exists else {
            XCTFail("Expected a scroll view inside the record card")
            return
        }
        let viewportFrame = records.frame
        let searchFrame = search.frame
        let footprints = window.descendants(matching: .any)["relief.footprints"].firstMatch
        XCTAssertTrue(footprints.exists)
        let footprintsFrame = footprints.frame
        let todayDot = window.buttons["relief.desktopFootprint." + today.formatted(dayStyle)]
        let lastTodayRecord = window.buttons["relief.desktopFootprintRecord.timeline-fixture-photo-5"]
        todayDot.click()
        XCTAssertEqual(records.frame, viewportFrame)
        XCTAssertEqual(footprints.frame, footprintsFrame)
        records.scroll(byDeltaX: 0, deltaY: -viewportFrame.height * 2)
        XCTAssertTrue(lastTodayRecord.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(lastTodayRecord.frame.midY, viewportFrame.minY)
        XCTAssertLessThan(lastTodayRecord.frame.midY, viewportFrame.maxY)
        XCTAssertEqual(search.frame, searchFrame)
        XCTAssertEqual(footprints.frame, footprintsFrame)
        XCTAssertEqual(window.scrollViews.count, 1)
        XCTAssertEqual(window.scrollBars.count, 0)

        yesterdayDot.click()
        XCTAssertTrue(yesterdayRecord.waitForExistence(timeout: 5))
        XCTAssertFalse(recent.exists)
        XCTAssertEqual(records.frame, viewportFrame)
        XCTAssertEqual(footprints.frame, footprintsFrame)
        XCTAssertTrue(emptyDot.isEnabled)
        emptyDot.click()
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        XCTAssertFalse(yesterdayRecord.exists)

        yesterdayDot.click()
        window.buttons["relief.desktopFootprintArchive"].click()
        XCTAssertTrue(window.descendants(matching: .any)["timeline.record.timeline-fixture-photo-6"].firstMatch
            .waitForExistence(timeout: 5))
        window.buttons["workspace.page.overview"].click()

        search.click()
        XCTAssertTrue(window.textFields["archiveSearch"].waitForExistence(timeout: 5))
        window.buttons["workspace.page.overview"].click()

        if movement.exists { movement.click() }
        XCTAssertTrue(window.descendants(matching: .any)["timeline.record.timeline-fixture-photo-0"].firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertFalse(window.descendants(matching: .any)["timeline.record.timeline-fixture-text"].firstMatch.exists)
        window.buttons["workspace.page.overview"].click()
        window.buttons["relief.desktopConnection.iCloud 同步"].click()
        XCTAssertTrue(window.buttons["启用 iCloud 同步"].waitForExistence(timeout: 5))
        window.buttons["workspace.page.overview"].click()
        window.buttons["relief.desktopConnection.局域网同步"].click()
        XCTAssertTrue(window.buttons["开启接收"].waitForExistence(timeout: 5))
    }

    func testCommandWheelTimelineZoomOnLaunch() {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_MCP_PORT"] = String(port)
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launch()
        app.activate()
        let window = app.windows.firstMatch
        window.buttons["workspace.page.timeline"].click()

        let list = window.descendants(matching: .any)["timeline.recordList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15))
        XCTAssertFalse(window.descendants(matching: .any)["timeline.density"].firstMatch.exists)
        XCTAssertFalse(window.radioButtons["列表"].exists)
        XCTAssertFalse(window.radioButtons["日历"].exists)
        XCTAssertFalse(window.buttons["日期"].exists)
        XCTAssertFalse(window.buttons["record.filter.daily"].exists)
        XCTAssertTrue(window.buttons["archive.calendarButton"].exists)
        // Bring the test window forward before synthesizing a pointer-based wheel event.
        window.buttons["record.filter.all"].click()
        XCUIElement.perform(withKeyModifiers: .command) { list.scroll(byDeltaX: 0, deltaY: -8) }
        let grid = window.descendants(matching: .any)["timeline.photoGrid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        XCTAssertFalse(window.staticTexts["测试文字记录"].exists)
        let first = window.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-0"].firstMatch
        let second = window.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-1"].firstMatch
        XCTAssertTrue(first.exists && second.exists)
        XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 1)
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "拾刻 Mac 照片时间线"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIElement.perform(withKeyModifiers: .command) { grid.scroll(byDeltaX: 0, deltaY: -500) }
        XCTAssertTrue(grid.exists)
        XCTAssertFalse(list.exists)
        XCUIElement.perform(withKeyModifiers: .command) { grid.scroll(byDeltaX: 0, deltaY: -30) }
        XCTAssertTrue(list.waitForExistence(timeout: 5))

        window.buttons["archive.addButton"].click()
        XCTAssertTrue(window.staticTexts["记录卡片"].waitForExistence(timeout: 5))
        let reliefMacRecordEditor = XCTAttachment(screenshot: window.sheets.firstMatch.screenshot())
        reliefMacRecordEditor.name = "ReliefMacRecordEditor"
        reliefMacRecordEditor.lifetime = .keepAlways
        add(reliefMacRecordEditor)
        let save = window.buttons["保存"]
        XCTAssertTrue(save.exists && !save.isEnabled)
        window.buttons["取消"].click()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))

        let settings = app.descendants(matching: .any)["workspace.page.settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.click()
        let cloudSync = window.descendants(matching: .any)["settings.sync.icloud"].firstMatch
        let lanSync = window.descendants(matching: .any)["settings.sync.lan"].firstMatch
        XCTAssertTrue(cloudSync.waitForExistence(timeout: 5))
        XCTAssertTrue(lanSync.exists)
        XCTAssertEqual(cloudSync.frame.minX, lanSync.frame.minX, accuracy: 1)
        XCTAssertEqual(cloudSync.frame.height, lanSync.frame.height, accuracy: 1)
        let syncScreenshot = XCTAttachment(screenshot: window.screenshot())
        syncScreenshot.name = "MacSyncSettings"
        syncScreenshot.lifetime = .keepAlways
        add(syncScreenshot)
        window.buttons["最近删除"].click()
        XCTAssertTrue(window.staticTexts["最近删除为空"].waitForExistence(timeout: 5))
        let reliefMacRecentlyDeleted = XCTAttachment(screenshot: window.sheets.firstMatch.screenshot())
        reliefMacRecentlyDeleted.name = "ReliefMacRecentlyDeleted"
        reliefMacRecentlyDeleted.lifetime = .keepAlways
        add(reliefMacRecentlyDeleted)
        window.buttons["完成"].click()
        XCTAssertTrue(window.staticTexts["最近删除为空"].waitForNonExistence(timeout: 5))
        lanSync.click()
        XCTAssertTrue(window.buttons["开启接收"].waitForExistence(timeout: 5))
    }

    func testFilteredGalleryDetailArrowNavigation() {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_MCP_PORT"] = String(port)
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launch()
        app.activate()
        let window = app.windows.firstMatch
        window.buttons["workspace.page.timeline"].click()
        let search = window.textFields["archiveSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.click()
        search.typeText("测试照片")
        let textRecord = window.descendants(matching: .any)["timeline.record.timeline-fixture-text"].firstMatch
        XCTAssertFalse(textRecord.exists)

        search.typeKey(.return, modifierFlags: [])
        let list = window.descendants(matching: .any)["timeline.recordList"].firstMatch
        XCUIElement.perform(withKeyModifiers: .command) { list.scroll(byDeltaX: 0, deltaY: -8) }
        let photo = window.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-0"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.click()
        XCTAssertTrue(window.buttons["下一条"].waitForExistence(timeout: 5))
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(window.staticTexts["测试照片 1"].waitForExistence(timeout: 5))
        app.typeKey(.upArrow, modifierFlags: [])
        XCTAssertTrue(window.staticTexts["测试照片 0"].waitForExistence(timeout: 5))
    }

    func testClosingMainWindowKeepsAgentAvailableUntilQuit() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_MCP_PORT"] = String(port)
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertThrowsError(try statusCode())
        let agent = window.buttons["workspace.page.agent"]
        XCTAssertTrue(agent.waitForExistence(timeout: 5))
        agent.click()
        let start = window.buttons["启动服务"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.click()
        XCTAssertTrue(window.staticTexts["运行中"].waitForExistence(timeout: 5))
        let status = try statusCode()
        XCTAssertEqual(status, 200)

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: 5))
        let afterClose = try statusCode()
        XCTAssertEqual(afterClose, 200)

        app.terminate()
        XCTAssertThrowsError(try statusCode())
    }

    private func statusCode() throws -> Int {
        let expectation = expectation(description: "loopback response")
        let client = NWConnection(host: "127.0.0.1", port: try XCTUnwrap(NWEndpoint.Port(rawValue: port)), using: .tcp)
        let queue = DispatchQueue(label: "shake.lifecycle.test")
        let result = Response()
        client.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let body = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#
                let request = Data("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:\(self.port)\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8)
                client.send(content: request, completion: .contentProcessed { _ in })
                client.receive(minimumIncompleteLength: 16, maximumLength: 1024) { data, _, _, _ in
                    result.status = data.flatMap { String(decoding: $0, as: UTF8.self).split(separator: " ").dropFirst().first.flatMap { Int($0) } }
                    expectation.fulfill()
                }
            case .failed:
                expectation.fulfill()
            default:
                break
            }
        }
        client.start(queue: queue)
        defer { client.cancel() }
        guard XCTWaiter.wait(for: [expectation], timeout: 3) == .completed, let status = result.status else {
            throw URLError(.cannotConnectToHost)
        }
        return status
    }

    private final class Response: @unchecked Sendable {
        var status: Int?
    }
}
