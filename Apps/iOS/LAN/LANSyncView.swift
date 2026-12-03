import ShakeCore
import ShakeUI
import SwiftUI

@MainActor
final class LANAutoSync: ObservableObject {
    @Published private(set) var pairing: LANPairing?
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var issue: String?
    @Published private(set) var generation = 0
    private let key = "lan.sender.v3"
    private var activeRun: UUID?

    func select(_ code: String?, store: ShakeStore) throws {
        let value = try code.map(LANPairing.init(code:))
        try store.repository.setSyncValue(value?.code, for: key)
        pairing = value
        lastSync = nil
        issue = nil
        changed()
    }

    func changed() { generation &+= 1 }

    func run(store: ShakeStore) async {
        let run = UUID()
        activeRun = run
        isSyncing = false
        defer { if activeRun == run { isSyncing = false } }

        do { pairing = try store.repository.syncValue(key).map(LANPairing.init(code:)) }
        catch { issue = error.localizedDescription }
        guard let pairing else { return }
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }

        let clock = ContinuousClock()
        var nextSync = clock.now
        var nextPoll = nextSync.advanced(by: .seconds(3))
        while !Task.isCancelled {
            var request: UUID?
            if clock.now >= nextPoll {
                do {
                    request = try await LANConnection.signalSync(.poll, pairing: pairing, discover: true)
                    nextPoll = clock.now.advanced(by: .seconds(3))
                } catch {
                    // Earlier receivers and offline devices can still use the usual periodic sync.
                    nextPoll = clock.now.advanced(by: .seconds(30))
                }
            }
            guard !Task.isCancelled else { return }
            if request != nil || clock.now >= nextSync {
                if let failed = await synchronize(store: store, pairing: pairing), !Task.isCancelled {
                    do {
                        _ = try await LANConnection.signalSync(.completed(request: request, failedRecords: failed),
                                                               pairing: pairing, discover: true)
                    } catch {
                        nextPoll = clock.now.advanced(by: .seconds(30))
                    }
                }
                store.report { try store.refresh() }
                nextSync = clock.now.advanced(by: .seconds(30))
            }
            do { try await clock.sleep(until: min(nextPoll, nextSync)) } catch { return }
        }
    }

    private func synchronize(store: ShakeStore, pairing: LANPairing) async -> Int? {
        isSyncing = true
        issue = nil
        do {
            let progress = try await LANConnection.synchronizePhone(repository: store.repository, media: store.media,
                                                                    pairing: pairing, discover: true)
            try Task.checkCancellation()
            isSyncing = false
            if progress.failed == 0 { lastSync = .now }
            else { issue = "有 \(progress.failed) 条记录暂未同步，将自动重试。" }
            return progress.failed
        } catch {
            guard !Task.isCancelled else { return nil }
            isSyncing = false
            issue = (error as? LANSyncError)?.errorDescription ?? "请确认 Mac 已打开拾刻并连接同一 Wi-Fi。"
            return nil
        }
    }
}

struct MobileLANSyncCard: View {
    @ObservedObject var sync: LANAutoSync

    var body: some View {
        WorkspaceSyncCard("局域网同步", symbol: "wifi", status: status,
                          detail: sync.pairing.map { "与 \($0.name) 同步记录和照片" } ?? "在同一 Wi-Fi 下，与 Mac 同步记录和照片。",
                          lastSync: sync.lastSync, issue: sync.issue) {
            if sync.pairing == nil {
                NavigationLink(value: SettingsDestination.lanPairing) {
                    ReliefActionLabel("配对 Mac", symbol: "qrcode.viewfinder", prominent: true)
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier("sync.lan.pair")
            } else {
                ReliefActionButton("立即同步", symbol: "arrow.clockwise", busy: sync.isSyncing) { sync.changed() }
                    .accessibilityLabel("立即进行局域网同步")
                    .accessibilityIdentifier("sync.lan.now")
                NavigationLink(value: SettingsDestination.lanPairing) {
                    ReliefActionLabel("配对管理", symbol: "qrcode")
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier("sync.lan.manage")
            }
        }
    }

    private var status: String {
        if sync.isSyncing { return "正在同步" }
        if sync.pairing == nil { return "未配对" }
        if sync.issue != nil { return "等待重试" }
        return sync.lastSync == nil ? "已配对" : "已同步"
    }
}

struct LANSyncView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ShakeStore
    @ObservedObject var sync: LANAutoSync
    @State private var error: String?

    var body: some View {
        ReliefSettingsPage(sync.pairing == nil ? "配对 Mac" : "配对管理") {
            if let pairing = sync.pairing {
                ReliefSettingsGroup {
                    Label(pairing.name, systemImage: "desktopcomputer")
                    ReliefActionButton("解除配对", role: .destructive) { select(nil) }
                    if let error { Text(error).foregroundStyle(Alloy.muted) }
                }
            } else {
                Text("扫描 Mac 上显示的配对二维码")
                    .font(.headline)
                Text("在 Mac 的「同步」中选择「配对 iPhone」，并让两台设备连接同一 Wi-Fi。")
                    .font(.subheadline)
                    .foregroundStyle(Alloy.muted)
                if let error {
                    ReliefSettingsGroup("无法扫描") {
                        Text(error).foregroundStyle(Alloy.muted)
                        ReliefActionButton("重新扫描", symbol: "qrcode.viewfinder") { self.error = nil }
                    }
                } else {
                    LANScanner(onCode: { select($0) }, onError: { error = $0 })
                        .frame(height: 280)
                        .clipShape(.rect(cornerRadius: 19))
                        .padding(5)
                        .relief(.rect(cornerRadius: 24), inset: true, depth: 4)
                }
            }
        }
    }

    private func select(_ code: String?) {
        do {
            try sync.select(code, store: store)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
