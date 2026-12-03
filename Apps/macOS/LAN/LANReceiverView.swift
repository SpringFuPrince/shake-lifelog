import CoreImage.CIFilterBuiltins
import ShakeCore
import ShakeUI
import SwiftUI

struct MacSyncView: View {
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var store: ShakeStore
    @ObservedObject var receiver: LANReceiver

    var body: some View {
        NavigationStack {
            ScrollView {
                HStack(alignment: .top, spacing: 16) {
                    CloudSyncCard(cloud: cloud)
                    lanCard
                }
                .foregroundStyle(Alloy.ink)
                .frame(maxWidth: 760)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Alloy.canvas.ignoresSafeArea())
            .navigationDestination(for: LANPairingPage.self) { _ in
                LANReceiverView(store: store, receiver: receiver, startReceiver: startReceiver)
            }
        }
    }

    private var lanCard: some View {
        WorkspaceSyncCard("局域网同步", symbol: "wifi", status: status,
                          detail: receiver.pendingSync == nil ? "接收 iPhone 的变更，将 Mac 新建的记录与照片传到 iPhone。"
                              : "等待 iPhone 返回结果。请让 iPhone 保持拾刻在前台。",
                          lastSync: receiver.lastSync, issue: receiver.message ?? receiver.syncMessage) {
            if receiver.isEnabled {
                if receiver.pairing != nil {
                    ReliefActionButton("立即同步", symbol: "arrow.clockwise", busy: receiver.pendingSync != nil) {
                        receiver.requestSync()
                    }
                    .accessibilityLabel("立即进行局域网同步")
                    .accessibilityIdentifier("sync.lan.now")
                } else {
                    ReliefActionButton("重试接收", symbol: "arrow.clockwise", busy: receiver.isStarting, action: startReceiver)
                }
                NavigationLink(value: LANPairingPage()) {
                    ReliefActionLabel("配对管理", symbol: "qrcode")
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier("sync.lan.manage")
            } else {
                NavigationLink(value: LANPairingPage()) {
                    ReliefActionLabel("配对 iPhone", symbol: "qrcode", prominent: true)
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier("sync.lan.pair")
            }
        }
    }

    private var status: String {
        if receiver.isStarting { return "正在开启" }
        if receiver.pendingSync != nil { return "等待 iPhone" }
        if receiver.isEnabled, receiver.message != nil || receiver.syncMessage != nil { return "等待重试" }
        if !receiver.isEnabled { return "未开启" }
        return receiver.lastSync == nil ? "接收已开启" : "已同步"
    }

    private func startReceiver() {
        receiver.maintain(repository: store.repository, media: store.media, enable: true) {
            store.report { try store.refresh() }
        }
    }
}

private struct LANPairingPage: Hashable {}

private struct LANReceiverView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ShakeStore
    @ObservedObject var receiver: LANReceiver
    let startReceiver: () -> Void

    var body: some View {
        ReliefSettingsPage("配对 iPhone") {
            ReliefSettingsGroup {
                HStack(alignment: .top, spacing: 24) {
                    if let pairing = receiver.pairing, let image = Self.qrImage(for: pairing.code) {
                        Image(nsImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 208, height: 208)
                            .padding(14)
                            .background(.white, in: .rect(cornerRadius: 13))
                            .accessibilityLabel("拾刻局域网配对二维码")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if let pairing = receiver.pairing {
                            Label(pairing.name, systemImage: "desktopcomputer").font(.headline)
                        } else if receiver.isStarting {
                            ProgressView("正在开启接收…").controlSize(.small)
                        }
                        Text("让两台设备连接同一 Wi-Fi，在 iPhone 的「我的」中选择「配对 Mac」，扫描此二维码。")
                            .foregroundStyle(Alloy.muted)
                        if let message = receiver.message {
                            Text(message).foregroundStyle(Alloy.muted)
                            ReliefActionButton("重试接收", symbol: "arrow.clockwise", action: startReceiver)
                        }
                        if receiver.isEnabled {
                            ReliefActionButton("关闭接收并解除配对", role: .destructive) {
                                receiver.disable(repository: store.repository)
                                if !receiver.isEnabled { dismiss() }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .onAppear {
            if !receiver.isEnabled { startReceiver() }
        }
    }

    private static func qrImage(for code: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
