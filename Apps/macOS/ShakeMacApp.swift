import AppKit
import CloudKit
import SwiftUI
import ShakeCore
import ShakeUI

@main
struct ShakeMacApp: App {
    private let setup: Result<CloudSettings, Error>
    private let viewSettings: UserDefaults
    @StateObject private var receiver: LANReceiver
    @StateObject private var server: MCPServer
    @NSApplicationDelegateAdaptor(MacDelegate.self) private var delegate

    init() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let raw = environment["SHAKE_UI_TEST_STORE"], let id = UUID(uuidString: raw),
           let port = environment["SHAKE_UI_TEST_MCP_PORT"].flatMap(UInt16.init),
           let settings = UserDefaults(suiteName: "test." + id.uuidString) {
            viewSettings = settings
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
            setup = Result {
                let cloud = try CloudSettings(settings: settings, root: root)
                if environment["SHAKE_UI_TEST_PHOTO_GRID"] == "1" {
                    try cloud.store.seedTimelinePhotoFixture()
                }
                if environment["SHAKE_UI_TEST_WEIGHT_TREND"] == "1" {
                    for (index, weight) in [81.1, 80.0, 80.3, 79.4, 79.9].enumerated() {
                        let date = Date.now.addingTimeInterval(Double(index - 21) * 86_400)
                        try cloud.store.repository.save(LifeRecord(category: .weight, capturedAt: date,
                                                                   payload: RecordPayload(weight: weight)))
                    }
                    try cloud.store.refresh()
                }
                if environment["SHAKE_UI_TEST_AGENT_LOGS"] == "1" {
                    let calendar = Calendar.current
                    let today = calendar.startOfDay(for: .now)
                    let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
                    for (offset, tool, count) in [(-2, "search_records", 4), (-1, "get_records", 1)] {
                        let day = calendar.date(byAdding: .day, value: offset, to: today) ?? today
                        try cloud.store.repository.database.execute(
                            "INSERT INTO agent_logs(tool_name, client_id, created_at, result_count) VALUES (?, ?, ?, ?)",
                            [.text(tool), .text("local"), .text(day.formatted(format)), .integer(Int64(count))]
                        )
                    }
                }
                return cloud
            }
            _receiver = StateObject(wrappedValue: LANReceiver(port: 0))
            _server = StateObject(wrappedValue: MCPServer(port: port, settings: settings))
            return
        }
        #endif
        viewSettings = .standard
        setup = Result { try CloudSettings() }
        _receiver = StateObject(wrappedValue: LANReceiver())
        _server = StateObject(wrappedValue: MCPServer(settings: .standard))
    }

    var body: some Scene {
        Window("拾刻", id: "main") {
            switch setup {
            case .success(let cloud):
                MacRoot(cloud: cloud, server: server, receiver: receiver)
                    .defaultAppStorage(viewSettings)
                    .frame(minWidth: 890, minHeight: 640)
                    .preferredColorScheme(.light)
            case .failure(let error):
                ContentUnavailableView("无法打开本机记录", systemImage: "exclamationmark.circle",
                                       description: Text(error.localizedDescription))
            }
        }
        .defaultSize(width: 1200, height: 720)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra("拾刻", systemImage: "circle.grid.2x2") {
            if case .success(let cloud) = setup { MenuCommands(cloud: cloud, server: server) }
            else { Button("退出拾刻") { NSApp.terminate(nil) } }
        }
    }
}

final class MacDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.object(forInfoDictionaryKey: "ShakeCloudEnabled") as? String == "YES" {
            NSApp.registerForRemoteNotifications()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        NotificationCenter.default.post(name: .shakeCloudPush, object: nil)
    }
}

private enum MacPage { case overview, timeline, sync, agent, settings }

private struct MacRoot: View {
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var server: MCPServer
    @State private var page = MacPage.overview

    let receiver: LANReceiver

    var body: some View {
        Group {
            if cloud.checkingAccount { ProgressView("正在检查 iCloud 账户") }
            else {
                MacWorkspace(cloud: cloud, store: cloud.store, server: server, receiver: receiver, page: $page)
                    .id(ObjectIdentifier(cloud.store))
            }
        }
        .tint(Alloy.ink)
        .scrollIndicators(.hidden)
        .environment(\.locale, ShakeTheme.locale)
        .background(ShakeTheme.paper.ignoresSafeArea())
        .task { cloud.start(); server.launchIfNeeded(cloud: cloud) }
        .onChange(of: cloud.checkingAccount) { _, checking in
            if checking { server.disconnect(); receiver.stop() }
        }
    }
}

private struct MacWorkspace: View {
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var store: ShakeStore
    @ObservedObject var server: MCPServer
    @ObservedObject var receiver: LANReceiver
    @Binding var page: MacPage
    @State private var archiveID = UUID()
    @State private var archiveDay: String?
    @State private var focusSearch = false
    @State private var openRecord: LifeRecord?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            categoryRail
        }
        .padding(.horizontal, 17)
        .padding(.top, 16)
        .padding(.bottom, 22)
        .sheet(item: $openRecord) { record in
            NavigationStack {
                RecordDetailView(store: store, record: record, retryMedia: retryMedia, navigationRecords: store.records)
            }
            .frame(minWidth: 530, minHeight: 570)
        }
        .onChange(of: store.records) { previous, current in
            cloud.scheduleLocalChange()
            let existing = Set(previous.lazy.filter(\.isMacCreation).map(\.id))
            if current.contains(where: { $0.isMacCreation && !existing.contains($0.id) }) { receiver.requestSync() }
        }
        .onAppear {
            receiver.maintain(repository: store.repository, media: store.media) { store.report { try store.refresh() } }
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .overview:
            ReliefDashboard(store: store, open: { openRecord = $0 }, add: { archive(category: $0) },
                            archive: { archive() }, day: { archive(day: $0) }, search: { archive(search: true) },
                            filter: { archive(category: $0) }, utility: openUtility,
                            cloudSyncStatus: cloud.status, syncStatus: syncStatus, agentStatus: server.status.label)
        case .timeline:
            TimelineView(store: store, retryMedia: retryMedia, initialDay: archiveDay, focusSearch: focusSearch)
                .id(archiveID)
        case .sync:
            MacSyncView(cloud: cloud, store: store, receiver: receiver)
        case .agent:
            NavigationStack { AgentView(store: store, server: server) }
        case .settings:
            SettingsView(cloud: cloud, store: store)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            Color.clear
                .frame(width: 28, height: 27)
                .relief(ShakeSidebarMark(), inset: true, depth: 2.5)
                .frame(width: 48, height: 48)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            sidebarItem(.overview, title: "首页", id: "overview") { WorkspaceSidebarGlyph.home.icon }
            sidebarItem(.timeline, title: "档案", id: "timeline") {
                sidebarSymbol("rectangle.stack")
            }
            sidebarItem(.sync, title: "同步", id: "sync") { WorkspaceSidebarGlyph.sync.icon }
            sidebarItem(.agent, title: "Agent", id: "agent") { sidebarSymbol("link") }
            Spacer(minLength: 12)
            sidebarItem(.settings, title: "设置", id: "settings") {
                sidebarSymbol("gearshape")
            }
        }
        .padding(8)
        .padding(.vertical, 6)
        .frame(width: 72)
        .relief(.rect(cornerRadius: 25), depth: 5.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("导航")
    }

    private func sidebarSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .fontWeight(.medium)
            .padding(0.75)
    }

    private func sidebarItem<Icon: View>(_ item: MacPage, title: String, id: String,
                                         @ViewBuilder icon: () -> Icon) -> some View {
        let selected = page == item
        return Button {
            if item == .timeline { archive() } else { page = item }
        } label: {
            icon()
                .foregroundStyle(selected ? Alloy.ink : Alloy.muted)
                .frame(width: 18, height: 18)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background {
                    if selected { Color.clear.relief(.rect(cornerRadius: 14), inset: true, depth: 3.8) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("workspace.page." + id)
    }

    private var categoryRail: some View {
        VStack(spacing: 13) {
            ForEach(ShakeCore.Category.allCases) { category in
                let selected = page == .timeline && store.filter == category
                Button { archive(category: category) } label: {
                    Image(systemName: category.systemImage)
                        .font(.system(size: 22, weight: selected ? .semibold : .medium))
                        .frame(width: 42, height: 42)
                        .background {
                            if selected { Color.clear.relief(Circle(), inset: true, depth: 3) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(KeyPress(sinksOnPress: !selected))
                .help(category.title + "档案")
                .accessibilityLabel(category.title + "档案")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("workspace.category." + category.rawValue)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 17)
        .frame(width: 61)
        .relief(.rect(cornerRadius: 23), depth: 5)
    }

    private var retryMedia: (() -> Void)? { cloud.enabled ? { cloud.retry() } : nil }

    private func openUtility(_ utility: WorkspaceUtility) {
        switch utility {
        case .cloudSync, .sync: page = .sync
        case .agent: page = .agent
        }
    }

    private var syncStatus: String {
        if receiver.isStarting { return "正在开启" }
        if receiver.pendingSync != nil { return "等待 iPhone" }
        if receiver.pairing != nil { return "接收已开启" }
        return receiver.message == nil ? "未开启" : "接收异常"
    }

    private func archive(day: String? = nil, search: Bool = false, category: ShakeCore.Category? = nil) {
        archiveDay = day
        focusSearch = search
        store.filter = category
        archiveID = UUID()
        page = .timeline
    }
}

private enum WorkspaceSidebarGlyph: Shape {
    case home, sync

    var icon: some View {
        stroke(style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
    }

    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

        let halfTurn = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 24, ty: 24)
        let drawing = Path { path in
            switch self {
            case .home:
                path.move(to: point(4, 10.4))
                path.addLine(to: point(10.7, 4.4))
                path.addQuadCurve(to: point(13.3, 4.4), control: point(12, 3.1))
                path.addLine(to: point(20, 10.4))
                path.addLine(to: point(20, 18))
                path.addQuadCurve(to: point(18, 20), control: point(20, 20))
                path.addLine(to: point(6, 20))
                path.addQuadCurve(to: point(4, 18), control: point(4, 20))
                path.closeSubpath()

                path.move(to: point(9.5, 20))
                path.addLine(to: point(9.5, 15.7))
                path.addQuadCurve(to: point(14.5, 15.7), control: point(12, 12))
                path.addLine(to: point(14.5, 20))
            case .sync:
                let arrow = Path { path in
                    path.move(to: point(4.3, 11.1))
                    path.addQuadCurve(to: point(9.5, 5.9), control: point(4.3, 5.9))
                    path.addLine(to: point(19.4, 5.9))
                    path.move(to: point(16.2, 2.7))
                    path.addLine(to: point(19.4, 5.9))
                    path.addLine(to: point(16.2, 9.1))
                }
                path.addPath(arrow)
                path.addPath(arrow, transform: halfTurn)
            }
        }
        let bounds = drawing.boundingRect
        let inset = rect.insetBy(dx: 0.75, dy: 0.75)
        let scale = min(inset.width / bounds.width, inset.height / bounds.height)
        return drawing.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                                  tx: rect.midX - bounds.midX * scale,
                                                  ty: rect.midY - bounds.midY * scale))
    }
}

// The two opposing shapes follow the mark in the app icon.
private struct ShakeSidebarMark: InsettableShape {
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
        var path = Path()
        for rotated in [false, true] {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: bounds.minX + (rotated ? 1 - x : x) * bounds.width,
                        y: bounds.minY + (rotated ? 1 - y : y) * bounds.height)
            }

            path.move(to: point(0, 0.72))
            path.addLine(to: point(0, 0.30))
            path.addQuadCurve(to: point(0.30, 0), control: point(0, 0))
            path.addLine(to: point(0.94, 0))
            path.addLine(to: point(0.69, 0.26))
            path.addLine(to: point(0.39, 0.26))
            path.addQuadCurve(to: point(0.26, 0.41), control: point(0.26, 0.26))
            path.addLine(to: point(0.26, 0.72))
            path.closeSubpath()
        }
        return path
    }

    func inset(by amount: CGFloat) -> Self {
        Self(insetAmount: insetAmount + amount)
    }
}

private struct MenuCommands: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var server: MCPServer

    var body: some View {
        Button("打开拾刻") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Text("MCP · " + server.status.label)
        if case .failed(let reason) = server.status { Text(reason) }
        Button(server.status == .running ? "停止 MCP" : "启动 MCP") {
            if server.status == .running { server.stop() } else { server.start() }
        }.disabled(server.status == .starting)
        Button("立即同步") { cloud.retry() }.disabled(!cloud.enabled || cloud.syncing)
        Divider()
        Button("退出拾刻") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
