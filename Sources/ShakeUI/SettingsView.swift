import SwiftUI
import UniformTypeIdentifiers
import ShakeCore

public struct SettingsView: View {
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var store: ShakeStore
    private let localSyncDestination: AnyView?
    private enum Destination: Hashable { case cloudSync }
    @State private var path: [Destination]
    @State private var pendingAccount: CloudIdentity?
    @State private var showsEnable = false
    @State private var showsDeleted = false
    @State private var showsImport = false
    @State private var pendingRestore: PendingRestore?
    @State private var restoreMessage: String?
    private struct PendingRestore: Identifiable {
        let id = UUID()
        let file: URL
        let preview: BackupPreview
    }
    @State private var showsExport = false
    @State private var export: BackupDocument?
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

    public init(cloud: CloudSettings, store: ShakeStore, localSyncDestination: AnyView? = nil,
                showsCloudSyncInitially: Bool = false) {
        self.cloud = cloud
        self.store = store
        self.localSyncDestination = localSyncDestination
        _path = State(initialValue: showsCloudSyncInitially ? [.cloudSync] : [])
    }

    public var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(settingsTitle)
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 0) {
                        counter("记录", symbol: "rectangle.stack", value: store.records.count)
                        Rectangle().fill(Alloy.line).frame(width: 1, height: 36).accessibilityHidden(true)
                        counter("照片", symbol: "photo", value: store.records.filter { $0.media != nil }.count)
                    }
                    .padding(.vertical, 15)
                    .relief(.rect(cornerRadius: 23), inset: true, depth: 4)

                    VStack(spacing: 0) {
                        NavigationLink(value: Destination.cloudSync) {
                            settingsRow("iCloud 同步", symbol: "icloud", status: cloud.status)
                        }
                        .buttonStyle(KeyPress())
                        .accessibilityIdentifier("settings.sync.icloud")
                        if let localSyncDestination {
                            GroovedRule()
                            NavigationLink { localSyncDestination } label: {
                                settingsRow("局域网同步", symbol: "wifi")
                            }
                            .buttonStyle(KeyPress())
                            .accessibilityIdentifier("settings.sync.lan")
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 3)
                    .relief(.rect(cornerRadius: 22), depth: 4)

                    VStack(spacing: 0) {
                        settingsButton("导出备份", symbol: "externaldrive", action: prepareExport)
                        GroovedRule()
                        settingsButton("从备份恢复", symbol: "clock.arrow.circlepath") { showsImport = true }
                        GroovedRule()
                        settingsButton("最近删除", symbol: "trash") { showsDeleted = true }
                        if let restoreMessage { Text(restoreMessage).font(.footnote).padding(.bottom, 8) }
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 3)
                    .relief(.rect(cornerRadius: 22), depth: 4)

                    NavigationLink {
                        storageSettings
                    } label: {
                        settingsRow("存储管理", symbol: "internaldrive")
                            .padding(.horizontal, 15)
                            .relief(.rect(cornerRadius: 19), depth: 3.5)
                    }
                    .buttonStyle(KeyPress())
                }
                .padding(.vertical, 24)
                .pageWidth(620)
            }
            .background(Alloy.canvas.ignoresSafeArea())
            .navigationDestination(for: Destination.self) { _ in cloudSyncSettings }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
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
            NavigationStack {
                Form {
                    LabeledContent("备份记录", value: String(pending.preview.records))
                    LabeledContent("重复记录", value: String(pending.preview.duplicates))
                    LabeledContent("照片文件不完整的记录", value: String(pending.preview.incompletePhotos))
                    Text("合并时保留本机已有记录，仅添加新记录。照片缺失时仍恢复文字与已有图片。").font(.footnote)
                    Button("合并恢复") {
                        do {
                            try BackupManager(repository: store.repository, media: store.media).restore(from: pending.file, mode: .merge)
                            try store.refresh()
                            restoreMessage = "已完成合并恢复"
                        } catch { cloud.error = error.localizedDescription }
                        pendingRestore = nil
                    }
                }
                .navigationTitle("恢复预览")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { pendingRestore = nil } } }
            }.recordSheetSize()
            .onDisappear { try? FileManager.default.removeItem(at: pending.file) }
        }
        .fileExporter(isPresented: $showsExport, document: export, contentType: .zip,
                      defaultFilename: "Shake-Backup.zip") { result in
            if case .failure(let error) = result { cloud.error = error.localizedDescription }
            export = nil
        }
        .confirmationDialog("启用 iCloud 同步", isPresented: $showsEnable, titleVisibility: .visible) {
            Button("确认并启用") {
                if let pendingAccount { perform { try await cloud.enable(pendingAccount) } }
            }
        } message: {
            Text("将本机记录和媒体同步到\(pendingAccount?.displayName ?? "当前 Apple 账户")。")
        }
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
        .alert("拾刻", isPresented: Binding(get: { cloud.error != nil }, set: { if !$0 { cloud.error = nil } })) {
            Button("好") { cloud.error = nil }
        } message: { Text(cloud.error ?? "") }
    }

    private func counter(_ title: String, symbol: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol).font(.subheadline).foregroundStyle(Alloy.muted)
            Text(value.formatted()).font(.largeTitle.weight(.medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }

    private func settingsRow(_ title: String, symbol: String, status: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 23).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.medium))
            Spacer(minLength: 6)
            if let status { Text(status).font(.caption).foregroundStyle(Alloy.muted) }
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
        }
        .frame(minHeight: 51)
        .contentShape(Rectangle())
    }

    private func settingsButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { settingsRow(title, symbol: symbol) }.buttonStyle(KeyPress())
    }

    private var storageSettings: some View {
        Form {
            Section("本机与备份") {
                Text("照片文件会去除位置元数据。单独保存的拍摄地点会随备份和同步转移。")
                Button(ClearTarget.device.title, role: .destructive) { confirmation = .device }
                if cloud.enabled {
                    Button(ClearTarget.cloud.title, role: .destructive) { confirmation = .cloud }
                }
            }
            #if os(macOS)
            Section("本机 MCP") {
                Text("启动服务后，同一台 Mac 上的 Agent 可以只读查询已有记录和照片。")
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        .background(Alloy.canvas)
        .navigationTitle("存储管理")
        #if os(iOS)
        .toolbar(.visible, for: .navigationBar)
        #endif
    }

    private var settingsTitle: String {
        #if os(macOS)
        "设置"
        #else
        "我的"
        #endif
    }

    private var cloudSyncSettings: some View {
        Form {
            Section("iCloud 同步") {
                LabeledContent("状态", value: cloud.status)
                if let account = cloud.account { LabeledContent("账户", value: account.displayName) }
                if let date = cloud.dataAsOf { LabeledContent("最近成功拉取", value: date.formatted(ShakeTheme.dateTime())) }
                if let error = cloud.failure {
                    Text(error).font(.subheadline).foregroundStyle(.secondary)
                }
                if cloud.enabled {
                    Button("立即同步") { cloud.retry() }.disabled(cloud.syncing)
                    Button("关闭同步") { Task { await cloud.disable() } }
                } else {
                    Button("启用 iCloud 同步") {
                        perform {
                            pendingAccount = try await cloud.prepareEnable()
                            showsEnable = true
                        }
                    }.disabled(cloud.checkingAccount)
                }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .scrollContentBackground(.hidden)
        .background(ShakeTheme.paper.ignoresSafeArea())
        .navigationTitle("iCloud 同步")
        #if os(iOS)
        .toolbar(.visible, for: .navigationBar)
        #endif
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
