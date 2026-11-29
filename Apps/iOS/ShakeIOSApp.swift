import SwiftUI
import CloudKit
import ShakeCore
import ShakeUI

@main
struct ShakeIOSApp: App {
    private let setup: Result<CloudSettings, Error>
    private let viewSettings: UserDefaults
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var push
    init() {
        #if DEBUG
        let testID = ProcessInfo.processInfo.environment["SHAKE_UI_TEST_STORE"].flatMap(UUID.init(uuidString:))
        let testSettings = testID.flatMap { UserDefaults(suiteName: "test." + $0.uuidString) }
        viewSettings = testSettings ?? .standard
        #else
        viewSettings = .standard
        #endif
        setup = Result {
            #if DEBUG
            if let id = testID, let defaults = testSettings {
                let root = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
                let cloud = try CloudSettings(settings: defaults, root: root)
                if ProcessInfo.processInfo.environment["SHAKE_UI_TEST_PHOTO_GRID"] == "1" {
                    try cloud.store.seedTimelinePhotoFixture()
                }
                if ProcessInfo.processInfo.environment["SHAKE_UI_TEST_TIMELINE_FIXTURE"] == "1" {
                    let now = Date.now
                    let repository = cloud.store.repository
                    try repository.database.transaction {
                        for index in 1...10_000 {
                            let date = now.addingTimeInterval(Double(index - 10_000) * 7_200)
                            let record = LifeRecord(id: "timeline-fixture-\(index)", category: .sport,
                                                    capturedAt: date, payload: RecordPayload(activity: "Timeline fixture \(index)"))
                            try repository.save(record)
                        }
                    }
                    try cloud.store.refresh()
                }
                return cloud
            }
            #endif
            return try CloudSettings()
        }
    }

    var body: some Scene {
        WindowGroup {
            switch setup {
            case .success(let cloud):
                MobileRoot(cloud: cloud)
                    .defaultAppStorage(viewSettings)
                    .onAppear { push.cloud = cloud }
            case .failure(let error):
                ContentUnavailableView("无法打开本机记录", systemImage: "exclamationmark.circle",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}

final class PushDelegate: NSObject, UIApplicationDelegate {
    weak var cloud: CloudSettings?

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        Task { @MainActor in
            guard let cloud, cloud.enabled else { completionHandler(.noData); return }
            let applied = await cloud.handleBackgroundPush()
            completionHandler(applied ? .newData : .failed)
        }
    }
}

private struct MobileRoot: View {
    @ObservedObject var cloud: CloudSettings
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if cloud.checkingAccount {
                ProgressView("正在检查 iCloud 账户")
            } else {
                MobileTabs(cloud: cloud, store: cloud.store)
                    .id(ObjectIdentifier(cloud.store))
            }
        }
        .tint(Alloy.ink)
        .preferredColorScheme(.light)
        .environment(\.locale, ShakeTheme.locale)
        .task {
            cloud.start()
            if Bundle.main.object(forInfoDictionaryKey: "ShakeCloudEnabled") as? String == "YES" {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
        .onChange(of: phase) { _, phase in
            guard phase == .active else { return }
            if !cloud.checkingAccount, !cloud.enabled { cloud.store.purgeExpired() }
            cloud.retry()
        }
    }
}

private struct MobileTabs: View {
    private enum Page { case home, timeline, camera, settings }
    @ObservedObject var cloud: CloudSettings
    @ObservedObject var store: ShakeStore
    @StateObject private var lan = LANAutoSync()
    @Environment(\.scenePhase) private var phase
    @State private var page = Page.home
    @State private var manualDraft: RecordDraft?
    @State private var openRecord: LifeRecord?
    @State private var archiveID = UUID()
    @State private var archiveDay: String?
    @State private var focusSearch = false
    @State private var detailVisible = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case .home:
                    ReliefDashboard(store: store, open: { openRecord = $0 }, add: { manual($0) },
                                    archive: { showArchive() }, day: { showArchive(day: $0) },
                                    search: { showArchive(search: true) })
                case .timeline:
                    TimelineView(store: store, retryMedia: retryMedia, initialDay: archiveDay,
                                 focusSearch: focusSearch, detailVisibility: { detailVisible = $0 })
                        .id(archiveID)
                case .camera:
                    CameraView(store: store) { page = .home; manual(nil) }
                case .settings:
                    SettingsView(cloud: cloud, store: store, localSync: AnyView(
                        NavigationLink {
                            LANSyncView(store: store, sync: lan)
                                .toolbar(.visible, for: .navigationBar)
                        } label: {
                            Label("局域网同步", systemImage: "wifi")
                        }
                    ))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !detailVisible { dock }
        }
        .background {
            if page == .camera { CameraBody().ignoresSafeArea() }
            else { Alloy.canvas.ignoresSafeArea() }
        }
        .sheet(item: $openRecord) { record in
            NavigationStack {
                RecordDetailView(store: store, record: record, retryMedia: retryMedia)
            }
        }
        .sheet(isPresented: Binding(get: { manualDraft != nil }, set: { if !$0 { manualDraft = nil } })) {
            if let manualDraft {
                RecordEditorView(draft: manualDraft, lastWeight: store.recentWeight(),
                                 allowsPhotoSelection: true) { draft, photo in
                    try await store.save(draft, photo: photo)
                }
            }
        }
        .onChange(of: store.records) { _, _ in cloud.scheduleLocalChange(); lan.changed() }
        .onChange(of: store.deletedRecords) { _, _ in cloud.scheduleLocalChange(); lan.changed() }
        .task(id: phase == .active ? lan.generation : nil) {
            if phase == .active { await lan.run(store: store) }
        }
        .onAppear { store.purgeExpired() }
    }

    private var retryMedia: (() -> Void)? { cloud.enabled ? { cloud.retry() } : nil }

    private var dock: some View {
        HStack(spacing: 0) {
            dockItem(.home, title: "首页", symbol: "house")
            dockItem(.timeline, title: "时间线", symbol: "rectangle.stack")
            dockItem(.camera, title: "拍摄", symbol: "camera")
            dockItem(.settings, title: "我的", symbol: "person")
        }
        .padding(.horizontal, 12)
        .background {
            if page == .camera { CameraDockWell() }
            else { Color.clear.relief(Capsule(), inset: true, depth: 5.5) }
        }
        .frame(maxWidth: 492)
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("导航")
    }

    private func dockItem(_ item: Page, title: String, symbol: String) -> some View {
        let selected = page == item
        return Button {
            if item == .timeline, page != .timeline { showArchive() }
            else { page = item }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: selected ? .semibold : .regular))
                    .frame(height: 27)
                Capsule().fill(selected ? Alloy.ink : .clear).frame(width: 9, height: 2.5)
            }
            .foregroundStyle(selected ? Alloy.ink : Alloy.muted)
            .frame(maxWidth: .infinity, minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("station." + title)
    }

    private func showArchive(day: String? = nil, search: Bool = false) {
        archiveDay = day
        focusSearch = search
        store.filter = nil
        archiveID = UUID()
        page = .timeline
    }

    private func manual(_ category: ShakeCore.Category?) {
        manualDraft = RecordDraft(category: category ?? .food, lastWeight: store.recentWeight(), needsCategory: category == nil)
    }
}
