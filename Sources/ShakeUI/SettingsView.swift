import SwiftUI
import UniformTypeIdentifiers
import ShakeCore

public enum SettingsDestination: Hashable { case lanPairing }

public struct SettingsView<LocalSync: View, Pairing: View>: View {
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var store: ShakeStore
    private let localSync: LocalSync
    private let pairing: Pairing
    @State private var showsExport = false
    @State private var export: BackupDocument?
    #if os(iOS)
    @State private var showsDeleted = false
    @State private var showsImport = false
    @State private var pendingRestore: PendingRestore?
    @State private var restoreMessage: String?
    private struct PendingRestore: Identifiable {
        let id = UUID()
        let file: URL
        let preview: BackupPreview
    }
    @State private var confirmation: ClearTarget?

    private enum ClearTarget: String, Identifiable {
        case device, cloud
        var id: Self { self }
        var title: String { self == .device ? "仅清除此设备" : "删除此 iCloud 账户下的拾刻数据" }
        var message: String {
            self == .device ? "本机未同步的记录会丢失。再次启用同步后，可以下载 iCloud 上仍存在的记录。"
            : "已同步记录及照片将从当前 Apple 账户的拾刻数据中删除。离线设备将在之后同步时应用变更。"
        }
    }
    #endif

    public init(cloud: CloudSettings, store: ShakeStore,
                @ViewBuilder localSync: () -> LocalSync, @ViewBuilder pairing: () -> Pairing) {
        self.cloud = cloud
        self.store = store
        self.localSync = localSync()
        self.pairing = pairing()
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    #if os(iOS)
                    libraryHeader
                    VStack(alignment: .leading, spacing: 12) {
                        CloudSyncCard(cloud: cloud)
                        localSync
                    }
                    VStack(spacing: 12) {
                        settingsGroup { backupRows }
                        settingsGroup { storageRows }
                    }
                    #else
                    settingsGroup {
                        backupRows
                        GroovedRule()
                        storageRows
                    }
                    #endif
                }
                .foregroundStyle(Alloy.ink)
                .padding(.vertical, 24)
                .pageWidth(760)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Alloy.canvas.ignoresSafeArea())
            #if os(iOS)
            .navigationDestination(for: SettingsDestination.self) { _ in pairing }
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
        #if os(iOS)
        .sheet(isPresented: $showsDeleted) { RecentlyDeletedView(store: store) }
        .fileImporter(isPresented: $showsImport, allowedContentTypes: [.zip]) { result in
            do {
                let source = try result.get()
                let access = source.startAccessingSecurityScopedResource()
                defer { if access { source.stopAccessingSecurityScopedResource() } }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
                try FileManager.default.copyItem(at: source, to: file)
                do {
                    let preview = try BackupManager(repository: store.repository, media: store.media).preview(from: file)
                    pendingRestore = PendingRestore(file: file, preview: preview)
                } catch {
                    try? FileManager.default.removeItem(at: file)
                    throw error
                }
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError {
            } catch { cloud.error = error.localizedDescription }
        }
        .sheet(item: $pendingRestore) { pending in
            ReliefSettingsPage("恢复预览", backTitle: "取消") {
                ReliefSettingsGroup { restorePreview(pending) }
            }
            .recordSheetSize()
            .onDisappear { try? FileManager.default.removeItem(at: pending.file) }
        }
        #endif
        .fileExporter(isPresented: $showsExport, document: export, contentType: .zip,
                      defaultFilename: "Shake-Backup.zip") { result in
            if case .failure(let error) = result { cloud.error = error.localizedDescription }
            export = nil
        }
        #if os(iOS)
        .alert(confirmation?.title ?? "清除数据", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { target in
            Button("确认清除", role: .destructive) {
                perform {
                    switch target {
                    case .device: try await cloud.clearDevice()
                    case .cloud: try await cloud.clearCloud()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { target in Text(target.message) }
        #endif
        .alert("拾刻", isPresented: Binding(get: { cloud.error != nil }, set: { if !$0 { cloud.error = nil } })) {
            Button("好") { cloud.error = nil }
        } message: { Text(cloud.error ?? "") }
    }

    #if os(iOS)
    private var libraryHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                libraryTitle.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                librarySummary.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 8) {
                libraryTitle
                librarySummary
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 2)
    }

    private var libraryTitle: some View {
        Text("我的")
            .font(.title2.weight(.medium))
            .tracking(1)
            .accessibilityAddTraits(.isHeader)
    }

    private var librarySummary: some View {
        let records = store.records.count
        let photos = store.records.filter { $0.media != nil }.count
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                counter("条记录", value: records)
                Rectangle().fill(Alloy.shade).frame(width: 1, height: 12).accessibilityHidden(true)
                counter("张照片", value: photos)
            }
            VStack(alignment: .leading, spacing: 4) {
                counter("条记录", value: records)
                counter("张照片", value: photos)
            }
        }
    }

    private func counter(_ unit: String, value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value.formatted()).font(.caption.weight(.semibold).monospacedDigit())
            Text(unit).font(.caption).foregroundStyle(Alloy.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value.formatted() + unit)
    }
    #endif

    @ViewBuilder private var backupRows: some View {
        settingsButton("导出备份", symbol: "arrow.up.document", action: prepareExport)
        #if os(iOS)
        GroovedRule()
        settingsButton("从备份恢复", symbol: "clock.arrow.circlepath") { showsImport = true }
        if let restoreMessage {
            Text(restoreMessage).font(.footnote).foregroundStyle(Alloy.muted).padding(.vertical, 8)
        }
        #endif
    }

    @ViewBuilder private var storageRows: some View {
        #if os(iOS)
        settingsButton("最近删除", symbol: "trash") { showsDeleted = true }
        GroovedRule()
        #endif
        NavigationLink {
            storageSettings
        } label: {
            settingsRow("存储管理", symbol: "internaldrive")
        }
        .buttonStyle(KeyPress())
    }

    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .relief(.rect(cornerRadius: 18), depth: 2.5)
    }

    private func settingsRow(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(Alloy.muted).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium))
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold)).foregroundStyle(Alloy.muted).accessibilityHidden(true)
        }
        #if os(macOS)
        .frame(minHeight: 56)
        #else
        .frame(minHeight: 48)
        #endif
        .contentShape(Rectangle())
    }

    private func settingsButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { settingsRow(title, symbol: symbol) }.buttonStyle(KeyPress())
    }

    #if os(iOS)
    @ViewBuilder private func restorePreview(_ pending: PendingRestore) -> some View {
        LabeledContent("备份记录", value: String(pending.preview.records))
        LabeledContent("重复记录", value: String(pending.preview.duplicates))
        LabeledContent("照片文件不完整的记录", value: String(pending.preview.incompletePhotos))
        Text("合并时保留本机已有记录，仅添加新记录。照片缺失时仍恢复文字与已有图片。").font(.footnote)
        ReliefActionButton("合并恢复", symbol: "arrow.down.document") {
            do {
                try BackupManager(repository: store.repository, media: store.media).restore(from: pending.file, mode: .merge)
                try store.refresh()
                restoreMessage = "已完成合并恢复"
            } catch { cloud.error = error.localizedDescription }
            pendingRestore = nil
        }
    }
    #endif

    @ViewBuilder private var storageActions: some View {
        Text("照片文件会去除位置元数据。单独保存的拍摄地点会随备份和同步转移。")
        #if os(iOS)
        ReliefActionButton(ClearTarget.device.title, role: .destructive) { confirmation = .device }
        if cloud.enabled {
            ReliefActionButton(ClearTarget.cloud.title, role: .destructive) { confirmation = .cloud }
        }
        #endif
    }

    private var storageSettings: some View {
        ReliefSettingsPage("存储管理") {
            ReliefSettingsGroup { storageActions }
            #if os(macOS)
            ReliefSettingsGroup("本机 MCP") {
                Text("启动服务后，同一台 Mac 上的 Agent 可以只读查询已有记录和照片。")
            }
            #endif
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() }
            catch { cloud.error = error.localizedDescription }
        }
    }

    private func prepareExport() {
        perform {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
            defer { try? FileManager.default.removeItem(at: file) }
            try BackupManager(repository: store.repository, media: store.media).export(to: file)
            export = try BackupDocument(data: Data(contentsOf: file))
            showsExport = true
        }
    }
}

public extension SettingsView where LocalSync == EmptyView, Pairing == EmptyView {
    init(cloud: CloudSettings, store: ShakeStore) {
        self.init(cloud: cloud, store: store, localSync: { EmptyView() }, pairing: { EmptyView() })
    }
}

public struct ReliefSettingsPage<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let backTitle: String
    @ViewBuilder let content: () -> Content

    public init(_ title: String, backTitle: String = "返回", @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.backTitle = backTitle
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                RoundKey(symbol: backTitle == "返回" ? "chevron.left" : "xmark", title: backTitle) { dismiss() }
                Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(.vertical, 12)
            .pageWidth(620)
            ScrollView {
                VStack(alignment: .leading, spacing: 16, content: content)
                    .padding(.vertical, 10)
                    .pageWidth(620)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Alloy.canvas.ignoresSafeArea())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #else
        .toolbar(.hidden, for: .windowToolbar)
        #endif
    }
}

public struct ReliefSettingsGroup<Content: View>: View {
    let title: String?
    @ViewBuilder let content: () -> Content

    public init(_ title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                GroovedRule()
            }
            content()
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .relief(.rect(cornerRadius: 22), depth: 4)
    }
}

private struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.zip]
    let data: Data
    init(data: Data) throws { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw ShakeError.invalidBackup }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
