import XCTest

final class LocalRecordingTests: XCTestCase {
    func testArchiveCategoriesSelectIndependentlyAndClearToAll() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launch()
        app.buttons["station.时间线"].tap()

        let search = app.textFields["archiveSearch"]
        let knowledge = app.buttons["record.filter.knowledge"]
        let sport = app.buttons["record.filter.sport"]
        let food = app.buttons["record.filter.food"]
        let text = app.staticTexts["测试文字记录"]
        let photo = app.staticTexts["测试照片 1"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(knowledge.frame.minY, search.frame.maxY)
        XCTAssertFalse(knowledge.isSelected)
        XCTAssertFalse(sport.isSelected)
        XCTAssertTrue(text.exists && photo.exists)

        knowledge.tap()
        XCTAssertTrue(knowledge.isSelected)
        XCTAssertTrue(text.exists)
        XCTAssertFalse(photo.exists)

        sport.tap()
        XCTAssertTrue(knowledge.isSelected && sport.isSelected)
        XCTAssertTrue(text.exists && photo.exists)

        knowledge.tap()
        XCTAssertFalse(knowledge.isSelected)
        XCTAssertFalse(text.exists)
        XCTAssertTrue(photo.exists)

        sport.tap()
        XCTAssertFalse(sport.isSelected)
        XCTAssertTrue(text.exists && photo.exists)

        food.tap()
        let clear = app.buttons["清除筛选"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        XCTAssertFalse(food.isSelected)
        XCTAssertTrue(text.exists && photo.exists)
    }

    func testHomeMemoryShowsAnOlderPhotoAndOpensItsRecord() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launchEnvironment["SHAKE_UI_TEST_MEMORY_PORTRAIT"] = "1"
        app.launch()

        let memory = app.buttons["relief.memory"]
        XCTAssertTrue(memory.waitForExistence(timeout: 10))
        XCTAssertFalse(memory.label.contains("生活回忆"))
        XCTAssertGreaterThan(memory.frame.width / memory.frame.height, 2)
        XCTAssertEqual(memory.label, "查看回忆照片")

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "竖图回忆封面"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        memory.tap()
        let photo = app.images["record.detail.photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(photo.frame.height, photo.frame.width)
        XCTAssertFalse(app.staticTexts["storyTitle"].exists)
        let activity = app.descendants(matching: .any)["record.detail.activity"].firstMatch.label
        XCTAssertTrue(activity.contains("测试照片 6") || activity.contains("测试照片 7"))

        app.buttons["relief.back"].tap()
        XCTAssertFalse(app.buttons["relief.homeSearch"].exists)
        app.buttons["station.时间线"].tap()
        XCTAssertTrue(app.textFields["archiveSearch"].waitForExistence(timeout: 5))
    }

    func testHomeWithoutMemoryShowsAnEmptyFrame() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()
        let frame = app.descendants(matching: .any)["relief.memory.placeholder"].firstMatch
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["relief.memory"].exists)
    }

    func testFootprintSelectsDayAndReturnsToRecentRecords() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launch()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        let emptyDay = Calendar.current.date(byAdding: .day, value: -4, to: .now)!
        let recorded = app.buttons.matching(NSPredicate(format: "label == %@", formatter.string(from: yesterday) + "，1 条记录")).firstMatch
        let empty = app.buttons.matching(NSPredicate(format: "label == %@", formatter.string(from: emptyDay) + "，0 条记录")).firstMatch
        XCTAssertTrue(recorded.waitForExistence(timeout: 10))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "ReliefPhoneDashboard"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertFalse(empty.isEnabled)
        recorded.tap()
        XCTAssertTrue(recorded.isSelected)
        XCTAssertTrue(app.buttons["dashboard.latest"].label.contains("测试照片 6"))
        XCTAssertTrue(empty.isEnabled)
        empty.tap()
        XCTAssertFalse(empty.isEnabled)
        XCTAssertFalse(app.buttons["dashboard.latest"].label.contains("测试照片 6"))

        recorded.tap()
        app.buttons["dashboard.openArchive"].tap()
        let add = app.buttons["archive.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertEqual(add.label, "当天补记")
        app.buttons["station.首页"].tap()
        app.buttons["station.时间线"].tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertEqual(add.label, "手动记录")
    }

    func testTimelinePinchShowsOnlyPhotosAndOpensDetail() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_PHOTO_GRID"] = "1"
        app.launch()
        let timeline = app.buttons["station.时间线"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))
        timeline.tap()

        let list = app.descendants(matching: .any)["timeline.recordList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["timeline.density"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["测试文字记录"].exists)
        // Keep both simulated touches inside the timeline, above the floating tab bar.
        let row = app.descendants(matching: .any)["timeline.record.timeline-fixture-photo-1"].firstMatch
        XCTAssertTrue(row.exists)
        let listScreenshot = XCTAttachment(screenshot: app.screenshot())
        listScreenshot.name = "时间线记录行"
        listScreenshot.lifetime = .keepAlways
        add(listScreenshot)
        row.pinch(withScale: 0.55, velocity: -1.0)

        let grid = app.descendants(matching: .any)["timeline.photoGrid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["测试文字记录"].exists)
        let first = app.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-0"].firstMatch
        let second = app.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-1"].firstMatch
        XCTAssertTrue(first.exists && second.exists)
        XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 1)
        let yesterday = app.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-6"].firstMatch
        let older = app.descendants(matching: .any)["timeline.photo.timeline-fixture-photo-7"].firstMatch
        XCTAssertTrue(yesterday.isHittable, "Yesterday's photo is visible after zooming")
        XCTAssertTrue(older.isHittable, "The previous day's photo is visible after zooming")
        let gridScreenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        gridScreenshot.name = "拾刻时间线照片网格"
        gridScreenshot.lifetime = .keepAlways
        add(gridScreenshot)
        older.tap()
        XCTAssertTrue(app.images["record.detail.photo"].waitForExistence(timeout: 5))
        app.buttons["relief.back"].tap()
        grid.pinch(withScale: 2.1, velocity: 1.0)
        XCTAssertTrue(grid.exists, "Enlarging the photos keeps the grid open")
        grid.pinch(withScale: 0.24, velocity: -1.0)
        XCTAssertTrue(grid.exists, "The gesture that reaches minimum size keeps the grid open")
        grid.pinch(withScale: 0.70, velocity: -1.0)
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        list.swipeDown()
        XCTAssertTrue(app.staticTexts["测试文字记录"].exists)
    }

    func testWeightDefaultsToPreviousSavedReading() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()

        let weight = app.buttons["quick.weight"]
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        weight.tap()
        let ruler = app.descendants(matching: .any)["editor.weightRuler"].firstMatch
        XCTAssertTrue(ruler.waitForExistence(timeout: 5))
        XCTAssertEqual(ruler.value as? String, "未填写")
        ruler.swipeLeft()
        let savedReading = ruler.value as? String
        XCTAssertNotEqual(savedReading, "未填写")
        app.buttons["保存"].tap()
        XCTAssertTrue(ruler.waitForNonExistence(timeout: 5))

        weight.tap()
        XCTAssertTrue(ruler.waitForExistence(timeout: 5))
        XCTAssertEqual(ruler.value as? String, savedReading)
        XCTAssertTrue(app.buttons["保存"].isEnabled)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "沿用上次")).firstMatch.exists)
    }

    func testUnavailableCameraOffersManualRecording() throws {
        guard ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] != nil else {
            throw XCTSkip("This test requires a simulator without a camera")
        }
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()

        let camera = app.buttons["station.拍摄"]
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        camera.tap()
        XCTAssertFalse(app.buttons["手动记"].exists)
        XCTAssertFalse(app.staticTexts["拍摄"].exists)
        let fallback = app.buttons["手动记录"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 10))
        let cameraAppearance = XCTAttachment(screenshot: app.screenshot())
        cameraAppearance.name = "相机配色"
        cameraAppearance.lifetime = .keepAlways
        add(cameraAppearance)
        fallback.tap()
        XCTAssertTrue(app.buttons["record.editor.category.sport"].waitForExistence(timeout: 5))
        app.buttons["record.editor.category.sport"].tap()
        let activity = app.textFields["运动类型"]
        XCTAssertTrue(activity.waitForExistence(timeout: 5))
        activity.tap()
        activity.typeText("Camera fallback walk")
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["Camera fallback walk"].waitForExistence(timeout: 5))
    }

    func testTimelineWithTenThousandRecords() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SIMULATOR_DEVICE_NAME"] != nil, environment["SHAKE_TIMELINE_FIXTURE"] == "1" else {
            throw XCTSkip("Enable the synthetic 10,000-record fixture on a simulator")
        }

        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["SHAKE_UI_TEST_TIMELINE_FIXTURE"] = "1"
        app.launch()
        let timeline = app.buttons["station.时间线"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))

        let clock = ContinuousClock()
        let latest = app.staticTexts["Timeline fixture 10000"]
        var samples: [Double] = []
        for _ in 0..<5 {
            app.buttons["station.首页"].tap()
            let start = clock.now
            timeline.tap()
            XCTAssertTrue(latest.waitForExistence(timeout: 5))
            let elapsed = start.duration(to: clock.now).components
            samples.append(Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15)
        }
        print("Timeline first row (10,000 records, five simulator UI switches): \(samples.sorted()) ms")
        latest.tap()
        XCTAssertTrue(app.buttons["编辑"].waitForExistence(timeout: 5))
        app.buttons["relief.back"].tap()
        app.swipeUp()
        XCTAssertFalse(latest.isHittable)
    }

    func testLANPairingOpensScannerFromMyPage() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()

        let settings = app.buttons["station.我的"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let sync = app.buttons["sync.lan.pair"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sync.icloud.enable"].exists)
        XCTAssertFalse(app.buttons["sync.lan.now"].exists)
        XCTAssertTrue(app.staticTexts["我的"].exists)
        XCTAssertFalse(app.staticTexts["同步"].exists)
        XCTAssertFalse(app.staticTexts["资料管理"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "iPhoneMyPage"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        sync.tap()
        XCTAssertTrue(app.staticTexts["配对 Mac"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["扫描 Mac 上显示的配对二维码"].exists)
        app.buttons["返回"].tap()
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
    }

    func testSettingsUseReliefNavigationForStorageCloudAndDeletedRecords() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()
        let settings = app.buttons["station.我的"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()

        XCTAssertTrue(app.buttons["sync.icloud.enable"].waitForExistence(timeout: 5))
        if !app.buttons["存储管理"].isHittable { app.swipeUp() }
        app.buttons["存储管理"].tap()
        XCTAssertTrue(app.buttons["仅清除此设备"].waitForExistence(timeout: 5))
        app.buttons["返回"].tap()
        app.buttons["最近删除"].tap()
        XCTAssertTrue(app.staticTexts["最近删除为空"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["存储管理"].waitForExistence(timeout: 5))
    }

    func testSyntheticPhotoPersistsInRecordDetail() throws {
        guard ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] != nil,
              ProcessInfo.processInfo.environment["SHAKE_PHOTO_FIXTURE"] == "1" else {
            throw XCTSkip("Run on a simulator with the synthetic photo fixture imported")
        }
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()

        let sport = app.buttons["quick.sport"]
        XCTAssertTrue(sport.waitForExistence(timeout: 10))
        sport.tap()
        let addPhoto = app.buttons["添加照片"]
        XCTAssertTrue(addPhoto.waitForExistence(timeout: 5))
        addPhoto.tap()
        let asset = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(asset.waitForExistence(timeout: 10))
        asset.tap()
        XCTAssertTrue(app.buttons["更换照片"].waitForExistence(timeout: 5))
        app.buttons["保存"].tap()

        app.terminate()
        app.launch()
        app.buttons["station.时间线"].tap()
        let record = app.staticTexts["运动记录"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        XCTAssertTrue(app.images["record.detail.photo"].waitForExistence(timeout: 5))

        if ProcessInfo.processInfo.environment["SHAKE_EXPORT_FIXTURE"] == "1" {
            app.buttons["relief.back"].tap()
            app.buttons["station.我的"].tap()
            let export = app.buttons["导出备份"]
            XCTAssertTrue(export.waitForExistence(timeout: 5))
            export.tap()
            let save = app.buttons["DOCPicker.actionButton"]
            XCTAssertTrue(save.waitForExistence(timeout: 10))
            save.tap()
            XCTAssertTrue(save.waitForNonExistence(timeout: 10))
            XCTAssertTrue(export.isHittable)
        }
    }

    func testReliefEditorTogglesPortionAndOpensTimeWheels() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()
        let food = app.buttons["quick.food"]
        XCTAssertTrue(food.waitForExistence(timeout: 10))
        food.tap()
        let portion = app.buttons["50%"]
        XCTAssertTrue(portion.waitForExistence(timeout: 5))
        portion.tap()
        XCTAssertTrue(portion.isSelected)
        portion.tap()
        XCTAssertFalse(portion.isSelected)

        app.buttons["editor.time.open"].tap()
        let wheel = app.descendants(matching: .any)["editor.clock.minute"].firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5))
        let initial = wheel.value as? String
        wheel.swipeUp(velocity: .slow)
        XCTAssertNotEqual(wheel.value as? String, initial)
        app.buttons["editor.time.apply"].tap()
        XCTAssertTrue(app.buttons["editor.time.open"].waitForExistence(timeout: 5))
    }

    func testCalendarAddsMealToAnEmptyPastDay() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()
        let timeline = app.buttons["station.时间线"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))
        timeline.tap()
        app.buttons["archive.calendarButton"].tap()
        app.buttons["上个月"].tap()
        let date = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "archive.calendar.day.")).firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        date.tap()
        app.buttons["archive.addButton"].tap()
        app.buttons["record.editor.category.food"].tap()
        let note = app.textFields["备注（选填）"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("Dinner last month")
        app.buttons["保存"].tap()
        let row = app.staticTexts["Dinner last month"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let heading = app.staticTexts["storyTitle"]
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, "Dinner last month")
        app.buttons["relief.back"].tap()
        XCTAssertEqual(app.buttons["archive.addButton"].label, "当天补记")
        app.buttons["archive.calendarButton"].tap()
        let today = app.buttons.matching(NSPredicate(format: "identifier == %@", todayIdentifier())).firstMatch
        if !today.exists { app.buttons["下个月"].tap() }
        XCTAssertTrue(today.label.contains("0 条记录"))
    }

    func testExerciseRelaunchCalendarEditingAndRecovery() {
        let app = XCUIApplication()
        app.launchEnvironment["SHAKE_UI_TEST_STORE"] = UUID().uuidString
        app.launch()

        let exercise = app.buttons["quick.sport"]
        XCTAssertTrue(exercise.waitForExistence(timeout: 10))
        exercise.tap()
        let type = app.textFields["运动类型"]
        XCTAssertTrue(type.waitForExistence(timeout: 5))
        type.tap()
        type.typeText("Evening walk")
        app.buttons["保存"].tap()

        app.terminate()
        app.launch()
        let latest = app.buttons["dashboard.latest"]
        XCTAssertTrue(latest.waitForExistence(timeout: 5))
        XCTAssertTrue(latest.label.contains("Evening walk"))
        let timeline = app.buttons["station.时间线"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 10))
        timeline.tap()
        let entry = app.staticTexts["Evening walk"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        app.buttons["archive.calendarButton"].tap()
        let today = app.buttons.matching(NSPredicate(format: "identifier == %@", todayIdentifier())).firstMatch
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertTrue(today.label.contains("1 条记录"))
        today.tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))

        entry.tap()
        let activityDetail = app.descendants(matching: .any)["record.detail.activity"].firstMatch
        let durationDetail = app.descendants(matching: .any)["record.detail.duration"].firstMatch
        XCTAssertTrue(activityDetail.waitForExistence(timeout: 5))
        XCTAssertFalse(durationDetail.exists)
        app.buttons["编辑"].tap()
        let increase = app.buttons["editor.duration.next"]
        XCTAssertTrue(increase.waitForExistence(timeout: 5))
        increase.tap()
        increase.tap()
        app.buttons["editor.duration.edit"].tap()
        let duration = app.textFields["editor.duration.value"]
        XCTAssertTrue(duration.waitForExistence(timeout: 5))
        duration.typeText("25")
        app.buttons["保存"].tap()
        let edited = app.staticTexts["Evening walk · 25 分钟"]
        XCTAssertTrue(durationDetail.waitForExistence(timeout: 5))
        app.buttons["删除"].tap()
        app.buttons["删除记录"].tap()

        let add = app.buttons["archive.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.press(forDuration: 0.8)
        let deleted = app.buttons["最近删除"]
        XCTAssertTrue(deleted.waitForExistence(timeout: 5))
        XCTAssertFalse(edited.exists)
        deleted.tap()
        XCTAssertTrue(edited.waitForExistence(timeout: 5))
        app.buttons["恢复"].tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
    }

    private func todayIdentifier() -> String {
        let day = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash))
        return "archive.calendar.day." + day
    }
}
