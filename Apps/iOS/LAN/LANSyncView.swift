import ShakeCore
import ShakeUI
import SwiftUI

@MainActor
final class LANAutoSync: ObservableObject {
    @Published private(set) var pairing: LANPairing?
    @Published private(set) var status = ""
    @Published private(set) var generation = 0
    private let key = "lan.sender.v3"

    func load(_ store: ShakeStore) {
        do { pairing = try store.repository.syncValue(key).map(LANPairing.init(code:)) }
        catch { status = error.localizedDescription }
    }

    func select(_ code: String?, store: ShakeStore) throws {
        let value = try code.map(LANPairing.init(code:))
        try store.repository.setSyncValue(value?.code, for: key)
        pairing = value
        status = ""
        changed()
    }

    func changed() { generation &+= 1 }

    func run(store: ShakeStore) async {
        load(store)
        guard let pairing else { return }
        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        while !Task.isCancelled {
            do {
                let records = try store.repository.list(includeDeleted: true)
                var progress = LANSyncProgress()
                status = "正在检查 Mac 上的记录…"
                try await LANConnection.synchronize(records, media: store.media, pairing: pairing, discover: true) { update in
                    progress = update
                }
                try Task.checkCancellation()
                status = progress.failed == 0
                    ? "已同步 · " + Date.now.formatted(date: .omitted, time: .shortened)
                    : "有 \(progress.failed) 条记录暂未同步，将自动重试。"
            } catch {
                guard !Task.isCancelled else { return }
                status = "等待重连 · " + ((error as? LANSyncError)?.errorDescription ?? "请确认 Mac 已打开拾刻并连接同一 Wi-Fi。")
            }
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }
}

struct LANSyncView: View {
    @ObservedObject var store: ShakeStore
    @ObservedObject var sync: LANAutoSync
    @State private var showScanner = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                if let pairing = sync.pairing {
                    Label(pairing.name, systemImage: "desktopcomputer")
                    if !sync.status.isEmpty { Text(sync.status).foregroundStyle(.secondary) }
                    Button("立即同步") { sync.changed() }
                    Button("解除配对", role: .destructive) { select(nil) }
                } else {
                    Button { showScanner = true } label: { Label("扫描 Mac 二维码", systemImage: "qrcode.viewfinder") }
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            } header: {
                Text("配对")
            } footer: {
                Text("首次在 Mac 的「设置 → 局域网同步」开启接收并扫码。此后两台设备在同一 Wi-Fi、Mac 打开拾刻且 iPhone 拾刻位于前台时，会自动同步记录和照片。")
            }
        }
        .navigationTitle("局域网同步")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showScanner) {
            NavigationStack {
                LANScanner(onCode: { code in showScanner = false; select(code) }, onError: { message in
                    showScanner = false
                    error = message
                })
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("扫描配对二维码")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { showScanner = false } } }
            }
        }
    }

    private func select(_ code: String?) {
        do { try sync.select(code, store: store); error = nil }
        catch { self.error = error.localizedDescription }
    }
}
