import SwiftUI
import ShakeCore

public struct WorkspaceSyncCard<Actions: View>: View {
    let title: String
    let symbol: String
    let status: String
    let detail: String
    let lastSync: Date?
    let issue: String?
    let actions: Actions

    public init(_ title: String, symbol: String, status: String, detail: String, lastSync: Date? = nil,
                issue: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.symbol = symbol
        self.status = status
        self.detail = detail
        self.lastSync = lastSync
        self.issue = issue
        self.actions = actions()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    heading.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    statusLabel.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 6) {
                    heading
                    statusLabel
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(detail).font(.subheadline)
                if let lastSync {
                    Text("上次成功同步 · \(lastSync.formatted(ShakeTheme.dateTime()))").font(.footnote)
                }
                if let issue { Text(issue).font(.footnote) }
            }
            .foregroundStyle(Alloy.muted)
            .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 4) { actions }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Alloy.ink)
        .relief(.rect(cornerRadius: 22), depth: 3)
        .accessibilityElement(children: .contain)
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 36, height: 36)
                .relief(.rect(cornerRadius: 11), inset: true, depth: 2)
                .accessibilityHidden(true)
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
        }
    }

    private var statusLabel: some View {
        Text(status)
            .font(.caption.weight(.medium))
            .foregroundStyle(Alloy.muted)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Alloy.ink.opacity(0.055), in: Capsule())
    }
}

public struct CloudSyncCard: View {
    @ObservedObject var cloud: CloudSettings
    @State private var pendingAccount: CloudIdentity?
    @State private var working = false
    @State private var showsEnable = false
    @State private var actionError: String?

    public init(cloud: CloudSettings) { self.cloud = cloud }

    public var body: some View {
        WorkspaceSyncCard("iCloud 同步", symbol: "icloud", status: cloud.status,
                          detail: cloud.enabled ? "已连接\(cloud.account?.displayName ?? "当前 Apple 账户")。"
                              : "使用同一 Apple 账户同步记录与照片。",
                          lastSync: cloud.enabled ? cloud.dataAsOf : nil, issue: actionError ?? cloud.failure) {
            if cloud.enabled {
                ReliefActionButton("立即同步", symbol: "arrow.clockwise", busy: cloud.syncing || working) { cloud.retry() }
                    .accessibilityLabel("立即进行 iCloud 同步")
                    .accessibilityIdentifier("sync.icloud.now")
                ReliefActionButton("关闭同步", symbol: "icloud.slash") {
                    perform { await cloud.disable() }
                }
                .disabled(working)
            } else {
                ReliefActionButton("启用 iCloud 同步", symbol: "icloud.and.arrow.up", prominent: true, busy: working) {
                    perform {
                        pendingAccount = try await cloud.prepareEnable()
                        showsEnable = true
                    }
                }
                .disabled(cloud.checkingAccount)
                .accessibilityIdentifier("sync.icloud.enable")
            }
        }
        .alert("启用 iCloud 同步", isPresented: $showsEnable, presenting: pendingAccount) { account in
            Button("确认并启用") { perform { try await cloud.enable(account) } }
            Button("取消", role: .cancel) {}
        } message: { account in
            Text("将本机记录和照片同步到\(account.displayName)。")
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        actionError = nil
        Task {
            defer { working = false }
            do { try await action() }
            catch { actionError = error.localizedDescription }
        }
    }
}
