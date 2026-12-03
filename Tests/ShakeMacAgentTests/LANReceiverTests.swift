import Foundation
import ShakeCore
import ShakeUI
import XCTest
@testable import ShakeMacAgent
@testable import ShakeMacLAN

final class LANReceiverTests: XCTestCase {
    @MainActor
    func testMacCreationAndPhotoTransferOnceAndPhoneOwnsLaterChanges() async throws {
        let address: String
        do { address = try LANReceiver.localAddress() }
        catch { throw XCTSkip("The host needs a private IPv4 address") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mac = try ShakeStore(root: root.appendingPathComponent("Mac"))
        let phone = try ShakeStore(root: root.appendingPathComponent("iPhone"))
        let receiver = LANReceiver(port: 0)
        defer {
            receiver.stop()
            try? FileManager.default.removeItem(at: root)
        }
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ShakeIOSUITests/Fixtures/checkerboard.png")
        var draft = RecordDraft(category: .sport, hasPhoto: true)
        draft.payload.activity = "Mac creation"
        try await mac.save(draft, photo: Data(contentsOf: fixture))
        let created = try XCTUnwrap(mac.records.first)
        XCTAssertEqual(created.syncWriter, .mac)
        let legacy = LifeRecord(category: .daily, payload: RecordPayload(note: "old Mac record"))
        try mac.repository.save(legacy)
        let shared = LifeRecord(category: .daily, payload: RecordPayload(note: "existing"), syncWriter: .mac)
        try mac.repository.save(shared)
        try phone.repository.save(shared)
        try phone.repository.softDelete(shared.id)

        receiver.start(importer: LANImporter(repository: mac.repository, media: mac.media), address: address) {}
        for _ in 0..<80 where receiver.isStarting { try await Task.sleep(for: .milliseconds(25)) }
        let pairing = try XCTUnwrap(receiver.pairing)
        let initial = try await LANConnection.pullMacCreations(repository: phone.repository, media: phone.media, pairing: pairing)
        XCTAssertEqual(initial.imported, 1)
        XCTAssertNil(try phone.repository.get(legacy.id, includeDeleted: true))
        XCTAssertNil(try phone.repository.get(shared.id))
        let refs = try XCTUnwrap(try phone.repository.get(created.id)?.media)
        XCTAssertTrue(phone.media.isAvailable(refs))
        XCTAssertEqual(try phone.media.data(refs.original), try mac.media.data(XCTUnwrap(created.media).original))
        let repeated = try await LANConnection.pullMacCreations(repository: phone.repository, media: phone.media, pairing: pairing)
        XCTAssertEqual(repeated.imported, 0)
        XCTAssertEqual(repeated.skipped, 2)

        var edited = try XCTUnwrap(try phone.repository.get(created.id))
        edited.payload.note = "iPhone edit"
        edited.updatedAt = created.updatedAt.addingTimeInterval(1)
        try phone.repository.save(edited)
        func exchange() async throws {
            let progress = try await LANConnection.synchronizePhone(repository: phone.repository, media: phone.media, pairing: pairing)
            XCTAssertEqual(progress.failed, 0)
        }
        try await exchange()
        XCTAssertEqual(try mac.repository.get(created.id)?.payload.note, "iPhone edit")
        XCTAssertNil(try mac.repository.get(shared.id))
        try phone.repository.softDelete(created.id, now: edited.updatedAt.addingTimeInterval(1))
        try await exchange()
        XCTAssertNil(try mac.repository.get(created.id))
        try phone.repository.restore(created.id, now: edited.updatedAt.addingTimeInterval(2))
        try await exchange()
        XCTAssertEqual(try mac.repository.get(created.id)?.payload.note, "iPhone edit")

        let replay = try await LANConnection.pullMacCreations(repository: phone.repository, media: phone.media, pairing: pairing)
        XCTAssertEqual(replay.imported, 0)
    }

    @MainActor
    func testMacSyncRequestIsDeliveredToPairedPhoneAndCompletesAfterImport() async throws {
        let address: String
        do { address = try LANReceiver.localAddress() }
        catch { throw XCTSkip("The host needs a private IPv4 address") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mac = try ShakeStore(root: root.appendingPathComponent("Mac"))
        let phone = try ShakeStore(root: root.appendingPathComponent("iPhone"))
        let receiver = LANReceiver(port: 0)
        defer {
            receiver.stop()
            try? FileManager.default.removeItem(at: root)
        }
        receiver.start(importer: LANImporter(repository: mac.repository, media: mac.media), address: address) {}
        for _ in 0..<80 where receiver.isStarting { try await Task.sleep(for: .milliseconds(25)) }
        let pairing = try XCTUnwrap(receiver.pairing)
        let before = try await LANConnection.signalSync(.poll, pairing: pairing)
        XCTAssertNil(before)

        receiver.requestSync()
        let unpaired = try LANPairing(host: pairing.host, port: pairing.port, name: pairing.name)
        do {
            _ = try await LANConnection.signalSync(.poll, pairing: unpaired)
            XCTFail("An unpaired device received a response")
        } catch let error as LANSyncError {
            XCTAssertEqual(error, .disconnected)
        }
        let pending = try await LANConnection.signalSync(.poll, pairing: pairing)
        let request = try XCTUnwrap(pending)
        let stillPending = try await LANConnection.signalSync(.completed(request: UUID(), failedRecords: 0), pairing: pairing)
        XCTAssertEqual(stillPending, request)
        XCTAssertNil(receiver.lastSync)

        let record = LifeRecord(category: .daily, payload: RecordPayload(note: "Requested by Mac"))
        try phone.repository.save(record)
        var progress = LANSyncProgress()
        try await LANConnection.synchronize(phone.repository.list(), media: phone.media, pairing: pairing) { progress = $0 }
        let remaining = try await LANConnection.signalSync(.completed(request: request, failedRecords: progress.failed), pairing: pairing)
        XCTAssertNil(remaining)
        XCTAssertEqual(try mac.repository.get(record.id)?.payload.note, "Requested by Mac")
        XCTAssertNotNil(receiver.lastSync)
    }

    @MainActor
    func testIncrementalSyncReadsOnlyMissingPhotosAcrossBatches() async throws {
        let address: String
        do { address = try LANReceiver.localAddress() }
        catch { throw XCTSkip("The host needs a private IPv4 address") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let mac = try ShakeStore(root: root.appendingPathComponent("Mac"))
        let phoneMedia = try MediaStore(root: root.appendingPathComponent("iPhone photos"))
        let receiver = LANReceiver(port: 0)
        defer {
            receiver.stop()
            try? FileManager.default.removeItem(at: root)
        }
        let existing = (0..<LANWire.maxInventoryIDs).map { index in
            LifeRecord(category: .sport, payload: RecordPayload(activity: "已导入 \(index)"))
        }
        try mac.repository.database.transaction {
            for record in existing { try mac.repository.save(record) }
        }
        var phoneRecords = try mac.repository.list()

        var new = LifeRecord(category: .sport, payload: RecordPayload(activity: "新照片"))
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let photo = try Data(contentsOf: fixtures.appendingPathComponent("ShakeIOSUITests/Fixtures/checkerboard.png"))
        new.media = try phoneMedia.process(photo, recordID: new.id)
        phoneRecords.append(new)

        receiver.start(importer: LANImporter(repository: mac.repository, media: mac.media), address: address) {}
        for _ in 0..<80 where receiver.isStarting { try await Task.sleep(for: .milliseconds(25)) }
        let pairing = try XCTUnwrap(receiver.pairing)
        var progress = LANSyncProgress()
        try await LANConnection.synchronize(phoneRecords, media: phoneMedia, pairing: pairing) { progress = $0 }
        XCTAssertEqual(progress.skipped, existing.count)
        XCTAssertEqual(progress.imported, 1)
        XCTAssertEqual(progress.failed, 0)
        XCTAssertNotNil(try mac.repository.get(existing[0].id))
        XCTAssertEqual(try mac.repository.get(new.id)?.payload.activity, "新照片")
        let refs = try XCTUnwrap(try mac.repository.get(new.id)?.media)
        XCTAssertTrue(mac.media.isAvailable(refs))

        try phoneMedia.clear()
        try await LANConnection.synchronize(phoneRecords, media: phoneMedia, pairing: pairing) { progress = $0 }
        XCTAssertEqual(progress.skipped, phoneRecords.count)
        XCTAssertEqual(progress.imported, 0)
        XCTAssertEqual(progress.failed, 0)
        XCTAssertEqual(receiver.importedCount, 1)
    }

    @MainActor
    func testAutomaticReconciliationAfterReceiverRestart() async throws {
        let address: String
        do { address = try LANReceiver.localAddress() }
        catch { throw XCTSkip("The host needs a private IPv4 address") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let phone = try ShakeStore(root: root.appendingPathComponent("phone"))
        let mac = try ShakeStore(root: root.appendingPathComponent("mac"))
        let receiver = LANReceiver(port: 0)
        defer {
            receiver.stop()
            try? FileManager.default.removeItem(at: root)
        }
        let macOnly = LifeRecord(category: .daily, payload: RecordPayload(note: "Mac only"))
        try mac.repository.save(macOnly)
        var record = LifeRecord(category: .sport, payload: RecordPayload(activity: "Before edit"))
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ShakeIOSUITests/Fixtures/checkerboard.png")
        record.media = try phone.media.process(Data(contentsOf: fixture), recordID: record.id)
        try phone.repository.save(record)

        let importer = LANImporter(repository: mac.repository, media: mac.media)
        receiver.start(importer: importer, address: address, onReady: { _ in }) {}
        for _ in 0..<80 where receiver.isStarting { try await Task.sleep(for: .milliseconds(25)) }
        let pairing = try XCTUnwrap(receiver.pairing)
        func synchronize() async throws {
            try await LANConnection.synchronize(phone.repository.list(includeDeleted: true), media: phone.media,
                                                pairing: pairing, discover: true) { _ in }
        }
        try await synchronize()
        let firstPhoto = try XCTUnwrap(mac.repository.get(record.id)?.media)
        XCTAssertTrue(mac.media.isAvailable(firstPhoto))

        receiver.stop()
        receiver.start(importer: importer, address: address, saved: pairing, onReady: { _ in }) {}
        for _ in 0..<80 where receiver.isStarting { try await Task.sleep(for: .milliseconds(25)) }
        record.payload.activity = "After edit"
        let replacement = fixture.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ClientAcceptance/Fixtures/nutrition-label.png")
        record.media = try phone.media.process(Data(contentsOf: replacement), recordID: UUID().uuidString)
        try phone.repository.save(record)
        try await synchronize()
        let updated = try XCTUnwrap(mac.repository.get(record.id))
        XCTAssertEqual(updated.payload.activity, "After edit")
        let updatedPhoto = try XCTUnwrap(updated.media)
        XCTAssertNotEqual(updatedPhoto.originalSHA256, firstPhoto.originalSHA256)
        XCTAssertEqual(updatedPhoto.originalSHA256, record.media?.originalSHA256)
        XCTAssertTrue(mac.media.isAvailable(updatedPhoto))

        try phone.repository.softDelete(record.id)
        try await synchronize()
        XCTAssertNil(try mac.repository.get(record.id))
        XCTAssertNotNil(try mac.repository.get(record.id, includeDeleted: true)?.deletedAt)
        try phone.repository.restore(record.id)
        try await synchronize()
        XCTAssertNotNil(try mac.repository.get(record.id))
        XCTAssertNotNil(try mac.repository.get(macOnly.id))
    }

    @MainActor
    func testLANImportIsVisibleToLoopbackMCP() async throws {
        let address: String
        do { address = try LANReceiver.localAddress() }
        catch { throw XCTSkip("The host needs a private IPv4 address") }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "shake-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let phone = try ShakeStore(root: root.appendingPathComponent("iPhone"))
        let cloud = try CloudSettings(settings: defaults, root: root.appendingPathComponent("Mac"))
        let receiver = LANReceiver(port: 0)
        let mcp = MCPServer(port: 0)
        defer {
            receiver.stop()
            mcp.stop()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }

        let record = LifeRecord(category: .sport, payload: RecordPayload(activity: "LAN QA walk"))
        var withPhoto = record
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let photo = try Data(contentsOf: fixtures.appendingPathComponent("ShakeIOSUITests/Fixtures/checkerboard.png"))
        withPhoto.media = try phone.media.process(photo, recordID: record.id)
        try phone.repository.save(withPhoto)
        let item = try LANRecord.prepare(withPhoto, media: phone.media)
        receiver.start(importer: LANImporter(repository: cloud.store.repository, media: cloud.store.media), address: address) {
            try? cloud.store.refresh()
        }
        for _ in 0..<80 where receiver.isStarting { try await Task.sleep(for: .milliseconds(25)) }
        let pairing = try LANPairing(code: XCTUnwrap(receiver.pairing).code)
        let first = try await LANConnection.request(item, pairing: pairing)
        let second = try await LANConnection.request(item, pairing: pairing)
        XCTAssertEqual(first, .imported)
        XCTAssertEqual(second, .skipped)
        XCTAssertEqual(cloud.store.records.map(\.id), [record.id])
        let refs = try XCTUnwrap(cloud.store.records.first?.media)
        XCTAssertTrue(cloud.store.media.isAvailable(refs))

        var meal = LifeRecord(category: .food, payload: RecordPayload(meal: .lunch, note: "测试午餐"))
        meal.media = try phone.media.process(photo, recordID: meal.id)
        let weight = LifeRecord(category: .weight, payload: RecordPayload(weight: 62.5))
        let referenceWeight = LifeRecord(category: .weight, payload: RecordPayload(weight: 63, weightInherited: true))
        let knowledge = LifeRecord(category: .knowledge, payload: RecordPayload(title: "读书", content: "合成知识记录"))
        let reviewRecords = [meal, weight, referenceWeight, knowledge]
        for reviewRecord in reviewRecords {
            try phone.repository.save(reviewRecord)
            let saved = try XCTUnwrap(phone.repository.get(reviewRecord.id))
            let receipt = try await LANConnection.request(LANRecord.prepare(saved, media: phone.media), pairing: pairing)
            XCTAssertEqual(receipt, .imported)
        }
        XCTAssertEqual(Set(cloud.store.records.map(\.id)), Set(([record] + reviewRecords).map(\.id)))
        var packagedMealID: String?
        if ProcessInfo.processInfo.environment["SHAKE_CODEX_VISION"] == "1" {
            let label = try Data(contentsOf: fixtures.appendingPathComponent("ClientAcceptance/Fixtures/nutrition-label.png"))
            var packagedMeal = LifeRecord(category: .food, payload: RecordPayload(meal: .snack, note: "整包吃完"))
            packagedMeal.media = try phone.media.process(label, recordID: packagedMeal.id)
            try phone.repository.save(packagedMeal)
            let packagedItem = try LANRecord.prepare(packagedMeal, media: phone.media)
            let packagedReceipt = try await LANConnection.request(packagedItem, pairing: pairing)
            XCTAssertEqual(packagedReceipt, .imported)
            packagedMealID = packagedMeal.id
        }

        mcp.launchIfNeeded(cloud: cloud)
        mcp.start()
        for _ in 0..<80 where mcp.status == .starting { try await Task.sleep(for: .milliseconds(25)) }
        let port = try XCTUnwrap(mcp.boundPort)
        receiver.stop()
        XCTAssertNil(receiver.pairing)
        XCTAssertEqual(mcp.status, .running)
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/mcp"))
        var query = URLRequest(url: url)
        query.httpMethod = "POST"
        query.setValue("application/json", forHTTPHeaderField: "Content-Type")
        query.httpBody = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call",
            "params": ["name": "get_records", "arguments": ["ids": [record.id]]]
        ])
        let (body, response) = try await URLSession.shared.data(for: query)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let result = try XCTUnwrap(reply["result"] as? [String: Any])
        let structured = try XCTUnwrap(result["structuredContent"] as? [String: Any])
        let imported = try XCTUnwrap((structured["records"] as? [[String: Any]])?.first)
        XCTAssertEqual(imported["id"] as? String, record.id)
        XCTAssertEqual((imported["fields"] as? [String: Any])?["activity"] as? String, "LAN QA walk")
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        XCTAssertTrue(content.contains { $0["mimeType"] as? String == "image/jpeg" })
        if ProcessInfo.processInfo.environment["SHAKE_CODEX_PROBE"] == "1" {
            try await runClientProbe("codex", root: root, url: url,
                                     arguments: [record.id, meal.id, weight.id, knowledge.id])
        }
        if ProcessInfo.processInfo.environment["SHAKE_CODEX_LIVE"] == "1" {
            try await runClientProbe("live", root: root, url: url,
                                     arguments: ["codex", meal.id, weight.id, knowledge.id], timeout: 120)
        }
        if let packagedMealID {
            try await runClientProbe("live", root: root, url: url,
                                     arguments: ["codex-vision", meal.id, packagedMealID], timeout: 120)
        }
    }
}
