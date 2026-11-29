import CoreImage.CIFilterBuiltins
import ShakeCore
import ShakeUI
import SwiftUI

struct LANReceiverView: View {
    @ObservedObject var store: ShakeStore
    @ObservedObject var receiver: LANReceiver
    @State private var refreshError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("局域网同步").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text("让 iPhone 和 Mac 连接同一 Wi-Fi。在 iPhone 的「我的 → 局域网同步」扫描二维码。")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 16) {
                    if let pairing = receiver.pairing {
                        if let image = Self.qrImage(for: pairing.code) {
                            Image(nsImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 224, height: 224)
                                .padding(12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                                .padding(5)
                                .relief(.rect(cornerRadius: 17), inset: true, depth: 3)
                                .accessibilityLabel("拾刻局域网配对二维码")
                        }
                        Text(pairing.name).font(.headline)
                        Text("配对后，Mac 打开拾刻时会自动接收。iPhone 上的修改、删除、恢复和照片会同步到 Mac。")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("关闭接收并解除配对") { receiver.disable(repository: store.repository) }
                    } else {
                        Label("等待开启接收", systemImage: "wifi").font(.headline)
                        Button(receiver.isStarting ? "正在开启…" : "开启接收") {
                            refreshError = nil
                            receiver.maintain(repository: store.repository, media: store.media, enable: true) {
                                do { try store.refresh() }
                                catch { refreshError = error.localizedDescription }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(receiver.isStarting)
                    }
                    if receiver.importedCount + receiver.skippedCount + receiver.rejectedCount > 0 {
                        Text("已导入 \(receiver.importedCount) 条，已存在 \(receiver.skippedCount) 条，失败 \(receiver.rejectedCount) 条")
                            .font(.subheadline)
                    }
                    if let message = receiver.message ?? refreshError {
                        Text(message).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .modifier(ShakeCard())
            }
            .frame(maxWidth: 500, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .background(ShakeTheme.paper.ignoresSafeArea())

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
