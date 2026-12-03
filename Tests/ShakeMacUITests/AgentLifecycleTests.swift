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
        app.launchEnvironment["SHAKE_UI_TEST_WEIGHT_TREND"] = "1"
        app.launch()
        app.activate()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.buttons["relief.memory"].waitForExistence(timeout: 10))
        XCTAssertFalse(window.staticTexts["记录概览"].exists)
        XCTAssertFalse(window.staticTexts["记录足迹"].exists)
        XCTAssertFalse(window.staticTexts["资料概览"].exists)
        XCTAssertFalse(window.staticTexts["最近记录"].exists)
        XCTAssertFalse(window.buttons["拍摄"].exists)
        XCTAssertTrue(window.buttons["workspace.page.sync"].exists)
        XCTAssertFalse(window.staticTexts["设置"].exists)
        let search = window.buttons["relief.desktopSearch"]
        XCTAssertTrue(search.exists)
        XCTAssertGreaterThan(search.frame.width, 180)
        XCTAssertLessThan(search.frame.width, 300)
        XCTAssertEqual(window.buttons["relief.memory"].frame.minY, search.frame.minY, accuracy: 2)
        let movement = window.buttons["relief.desktopMovementArchive"]
        XCTAssertTrue(movement.exists)
        XCTAssertTrue(window.staticTexts["65"].exists)
        let weightTrend = window.buttons["查看体重档案"]
        XCTAssertEqual(weightTrend.value as? String, "最近体重 79.9 公斤")
        let cloudShortcut = window.buttons["relief.desktopConnection.iCloud 同步"]
        XCTAssertTrue(cloudShortcut.exists)
        XCTAssertEqual(weightTrend.frame.width, cloudShortcut.frame.width + 24, accuracy: 1)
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
        let fourthRecent = window.buttons["relief.desktopFootprintRecord.timeline-fixture-photo-2"]
        XCTAssertTrue(fourthRecent.isHittable)
        XCTAssertLessThanOrEqual(fourthRecent.frame.maxY, viewportFrame.maxY + 1)
        XCTAssertFalse(window.buttons["relief.desktopFootprintRecord.timeline-fixture-photo-3"].exists)
        XCTAssertEqual(viewportFrame.maxY + 4, weightTrend.frame.maxY, accuracy: 1)
        let archiveButton = window.buttons["relief.desktopFootprintArchive"]
        XCTAssertTrue(archiveButton.exists)
        XCTAssertLessThan(archiveButton.frame.maxY, viewportFrame.minY)
        XCTAssertGreaterThan(archiveButton.frame.midX, viewportFrame.midX)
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
        let dayTitle = Date.FormatStyle(locale: Locale(identifier: "zh-Hans-CN"), timeZone: .current)
            .month(.wide).day()
        XCTAssertFalse(window.staticTexts[yesterday.formatted(dayTitle) + "的记录"].exists)
        XCTAssertEqual(records.frame, viewportFrame)
        XCTAssertEqual(footprints.frame, footprintsFrame)
        XCTAssertTrue(emptyDot.isEnabled)
        emptyDot.click()
        XCTAssertTrue(recent.waitForExistence(timeout: 5))
        XCTAssertFalse(yesterdayRecord.exists)

        yesterdayDot.click()
        archiveButton.click()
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
        cloudShortcut.click()
        XCTAssertTrue(window.buttons["sync.icloud.enable"].waitForExistence(timeout: 5))
        window.buttons["workspace.page.overview"].click()
        window.buttons["relief.desktopConnection.局域网同步"].click()
        XCTAssertTrue(window.buttons["sync.lan.pair"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(window.buttons["导出备份"].waitForExistence(timeout: 5))
        XCTAssertFalse(window.buttons["sync.icloud.enable"].exists)
        XCTAssertFalse(window.buttons["sync.lan.pair"].exists)
        XCTAssertFalse(window.buttons["最近删除"].exists)
        XCTAssertFalse(window.buttons["从备份恢复"].exists)
    }

    func testSyncSidebarOpensBothServicesAndPairingIsOneLevelDeeper() {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_MCP_PORT"] = String(port)
        app.launch()
        let window = app.windows.firstMatch
        let sync = window.buttons["workspace.page.sync"]
        guard sync.waitForExistence(timeout: 5) else { return XCTFail("Missing sync sidebar button") }
        sync.click()

        let pair = window.buttons["sync.lan.pair"]
        XCTAssertTrue(pair.waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["sync.icloud.enable"].exists)
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "MacSync"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        pair.click()
        XCTAssertTrue(window.staticTexts["配对 iPhone"].waitForExistence(timeout: 5))
        XCTAssertFalse(window.buttons["sync.icloud.enable"].exists)
        XCTAssertTrue(window.images["拾刻局域网配对二维码"].waitForExistence(timeout: 5))
        window.buttons["返回"].click()
        XCTAssertTrue(window.buttons["sync.icloud.enable"].waitForExistence(timeout: 5))
        let syncNow = window.buttons["sync.lan.now"]
        XCTAssertTrue(syncNow.waitForExistence(timeout: 5))
        syncNow.click()
        XCTAssertTrue(window.staticTexts["等待 iPhone"].exists)

        window.buttons["workspace.page.settings"].click()
        XCTAssertTrue(window.buttons["存储管理"].waitForExistence(timeout: 5))
        XCTAssertFalse(window.staticTexts["设置"].exists)
        let rows = ["导出备份", "存储管理"].map { window.buttons[$0] }
        XCTAssertTrue(rows.allSatisfy(\.exists))
        for (previous, next) in zip(rows, rows.dropFirst()) {
            XCTAssertEqual(previous.frame.minX, next.frame.minX, accuracy: 1)
            XCTAssertGreaterThan(next.frame.minY, previous.frame.minY)
        }
        let settingsScreenshot = XCTAttachment(screenshot: window.screenshot())
        settingsScreenshot.name = "MacSettings"
        settingsScreenshot.lifetime = .keepAlways
        add(settingsScreenshot)
        window.buttons["存储管理"].click()
        XCTAssertTrue(window.staticTexts["存储管理"].waitForExistence(timeout: 5))
        XCTAssertFalse(window.buttons["仅清除此设备"].exists)
        XCTAssertFalse(window.buttons["删除此 iCloud 账户下的拾刻数据"].exists)
        window.buttons["返回"].click()
        XCTAssertTrue(window.buttons["存储管理"].waitForExistence(timeout: 5))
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
        // Focus the app before pressing Command for the pointer-based wheel event.
        window.buttons["record.filter.all"].click()
        let list = window.descendants(matching: .any)["timeline.recordList"].firstMatch
        XCUIElement.perform(withKeyModifiers: .command) { list.scroll(byDeltaX: 0, deltaY: -8) }
        let photo = window.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-0"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.click()
        XCTAssertTrue(window.buttons["下一条"].waitForExistence(timeout: 5))
        XCTAssertFalse(window.buttons["编辑"].exists)
        XCTAssertFalse(window.buttons["删除"].exists)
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

    func testAgentAccessLogsOpenSeparatelyAndGroupByLocalDay() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_MCP_PORT"] = String(port)
        app.launchEnvironment["SHAKE_UI_TEST_AGENT_LOGS"] = "1"
        app.launch()
        app.activate()
        let window = app.windows.firstMatch
        let agent = window.buttons["workspace.page.agent"]
        XCTAssertTrue(agent.waitForExistence(timeout: 10))
        agent.click()

        let entry = window.buttons["agent.accessLogs"]
        guard entry.waitForExistence(timeout: 5) else { return XCTFail("Missing access log navigation") }
        XCTAssertFalse(window.staticTexts["get_records"].exists)
        window.buttons["启动服务"].click()
        XCTAssertTrue(window.staticTexts["运行中"].waitForExistence(timeout: 5))
        let agentScreenshot = XCTAttachment(screenshot: window.screenshot())
        agentScreenshot.name = "AgentHome"
        agentScreenshot.lifetime = .keepAlways
        add(agentScreenshot)

        entry.click()
        let yesterdayLabel = window.staticTexts["昨天"]
        XCTAssertTrue(yesterdayLabel.waitForExistence(timeout: 5))
        XCTAssertFalse(window.buttons["停止服务"].exists)
        XCTAssertFalse(window.staticTexts["list_categories"].exists)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let older = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: today))
        let call = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_categories"}}"#
        XCTAssertEqual(try statusCode(body: call), 200)

        let todayLabel = window.staticTexts["今天"]
        let olderTitle = older.formatted(Date.FormatStyle(locale: Locale(identifier: "zh-Hans-CN"), timeZone: calendar.timeZone)
            .year().month(.wide).day())
        let olderLabel = window.staticTexts[olderTitle]
        XCTAssertTrue(todayLabel.waitForExistence(timeout: 5))
        XCTAssertTrue(yesterdayLabel.exists && olderLabel.exists)
        XCTAssertLessThan(todayLabel.frame.minY, yesterdayLabel.frame.minY)
        XCTAssertLessThan(yesterdayLabel.frame.minY, olderLabel.frame.minY)
        let latest = window.staticTexts["list_categories"]
        let previous = window.staticTexts["get_records"]
        let earliest = window.staticTexts["search_records"]
        XCTAssertTrue(latest.exists && previous.exists && earliest.exists)
        XCTAssertLessThan(latest.frame.midY, yesterdayLabel.frame.midY)
        XCTAssertLessThan(previous.frame.midY, olderLabel.frame.midY)
        XCTAssertGreaterThan(earliest.frame.midY, olderLabel.frame.midY)
        let logScreenshot = XCTAttachment(screenshot: window.screenshot())
        logScreenshot.name = "AgentAccessLogs"
        logScreenshot.lifetime = .keepAlways
        add(logScreenshot)

        window.buttons["返回"].click()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertFalse(latest.exists)
    }

    private func statusCode(body: String = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#) throws -> Int {
        let expectation = expectation(description: "loopback response")
        let client = NWConnection(host: "127.0.0.1", port: try XCTUnwrap(NWEndpoint.Port(rawValue: port)), using: .tcp)
        let queue = DispatchQueue(label: "shake.lifecycle.test")
        let result = Response()
        client.stateUpdateHandler = { state in
            switch state {
            case .ready:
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
