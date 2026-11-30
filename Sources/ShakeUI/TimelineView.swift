import SwiftUI
import ShakeCore
import CoreLocation
import MapKit

public struct TimelineView: View {
    @ObservedObject var store: ShakeStore
    let retryMedia: (() -> Void)?
    let initialDay: String?
    let focusSearch: Bool
    let detailVisibility: (Bool) -> Void
    @FocusState private var searching: Bool
    @State private var choosingDay = false
    @State private var jumpMonth = Date.now
    @State private var jumpDate = Date.now
    @State private var targetDay: String?
    @State private var jumpRequest = UUID()
    @State private var initialized = false
    @State private var showManual = false
    @State private var showDeleted = false
    #if os(iOS)
    @State private var showCalendar = false
    @State private var calendarMonth = Date.now
    #endif
    @State private var keyword = ""
    @State private var dateRange: ClosedRange<Date>?
    @State private var choosingDates = false
    @State private var records: [LifeRecord] = []
    @State private var photos: [LifeRecord] = []
    @State private var positions: [BrowseMode: String] = [:]
    @State private var restoreID: String?
    @State private var lastGalleryZoom = galleryThreshold
    private enum BrowseMode: Hashable {
        case list, photos
        #if os(iOS)
        case calendar
        #endif
    }

    private var mode: BrowseMode {
        #if os(iOS)
        if showCalendar { return .calendar }
        #endif
        return inGallery ? .photos : .list
    }
    private var search: RecordSearch {
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)
        return RecordSearch(keyword: keyword, category: store.filter,
                            from: dateRange?.lowerBound.formatted(day), through: dateRange?.upperBound.formatted(day))
    }
    @AppStorage("timeline.zoom") private var savedZoom = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoom = 0.0
    @State private var days: [DayGroup] = []
    @State private var galleryRows: [GalleryRow] = []
    @State private var frameCache = FrameCache()
    #if os(iOS)
    @State private var zoomEnabled = false
    #endif
    @State private var pinch: TimelinePinch?
    @State private var zoomSession: ZoomSession?
    @State private var finishTask: Task<Void, Never>?

    private static let galleryThreshold = 0.28
    private static let maximumZoom = galleryThreshold + 4
    private var inGallery: Bool { zoom >= Self.galleryThreshold }
    private var galleryColumns: Double { 2 + max(0, zoom - Self.galleryThreshold) }

    private struct DayGroup: Identifiable {
        let id: String
        let records: [LifeRecord]
    }

    private enum GalleryRow: Identifiable {
        case header(String)
        case photos(day: String, offset: Int, records: [LifeRecord])

        var id: String {
            switch self {
            case .header(let day): "header-\(day)"
            case .photos(let day, let offset, _): "photos-\(day)-\(offset)"
            }
        }
    }

    private final class FrameCache {
        var frames: [String: CGRect] = [:]
    }

    private final class ZoomSession {
        let id = UUID()
        let recordID: String?
        let targetY: CGFloat
        let fraction: CGFloat
        let scrollBy: (CGFloat) -> Bool
        private var correction: DispatchWorkItem?
        private var pendingDelta: CGFloat = 0

        init(recordID: String?, targetY: CGFloat, fraction: CGFloat, scrollBy: @escaping (CGFloat) -> Bool) {
            self.recordID = recordID
            self.targetY = targetY
            self.fraction = fraction
            self.scrollBy = scrollBy
        }

        func follow(_ frame: CGRect) {
            pendingDelta = frame.minY + frame.height * fraction - targetY
            guard correction == nil, pendingDelta.isFinite, abs(pendingDelta) > 0.75 else { return }
            // SwiftUI reports frames during layout. Move the native scroll view only
            // after that pass, and coalesce reports from the same screen frame.
            let operation = DispatchWorkItem { [weak self] in
                guard let self else { return }
                correction = nil
                if pendingDelta.isFinite, abs(pendingDelta) > 0.75 { _ = scrollBy(pendingDelta) }
            }
            correction = operation
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16), execute: operation)
        }

        func cancel() { correction?.cancel(); correction = nil }
    }

    private struct PhotoFrames: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue(), uniquingKeysWith: { $1 })
        }
    }

    public init(store: ShakeStore, retryMedia: (() -> Void)? = nil,
                initialDay: String? = nil, focusSearch: Bool = false,
                detailVisibility: @escaping (Bool) -> Void = { _ in }) {
        self.store = store
        self.retryMedia = retryMedia
        self.initialDay = initialDay
        self.focusSearch = focusSearch
        self.detailVisibility = detailVisibility
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                archiveControls
                #if os(macOS)
                filterBar
                timeline
                #else
                if showCalendar { CalendarView(store: store, retryMedia: retryMedia, records: records, month: $calendarMonth) }
                else { timeline }
                #endif
            }
            .background(Alloy.canvas.ignoresSafeArea())
            .onChange(of: store.records, initial: true) { _, _ in loadDays() }
            .onChange(of: search) { _, _ in loadDays() }
            .task {
                guard !initialized else { return }
                initialized = true
                if let initialDay { jump(to: initialDay) }
                if focusSearch {
                    await Task.yield()
                    if !Task.isCancelled { searching = true }
                }
            }
            .dismissEditingOnOutsideTap(active: searching) { searching = false }
            #if os(macOS)
            .navigationTitle("时间线")
            .scrollIndicators(.never)
            #else
            .navigationTitle(showCalendar ? "日历" : "时间线")
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .sheet(isPresented: $showManual) {
                RecordEditorView(draft: RecordDraft(capturedAt: selectedDraftDate, lastWeight: store.recentWeight(), needsCategory: true),
                                 lastWeight: store.recentWeight(), allowsPhotoSelection: true) { draft, photo in
                    try await store.save(draft, photo: photo)
                }.recordSheetSize()
            }
            #if os(iOS)
            .sheet(isPresented: $choosingDates) {
                TimelineDatePicker(current: dateRange) { range in
                    dateRange = range
                    if let range { calendarMonth = range.lowerBound }
                    choosingDates = false
                }
            }
            #endif
            .sheet(isPresented: $showDeleted) { RecentlyDeletedView(store: store) }
            .overlay(alignment: .bottom) { toast }
            .alert("提示", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
                Button("好") { store.errorMessage = nil }
            } message: { Text(store.errorMessage ?? "") }
        }
    }

    private var archiveControls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("", text: $keyword)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .submitLabel(.search)
                    .onSubmit { searching = false }
                    .accessibilityLabel("搜索记录")
                    .accessibilityIdentifier("archiveSearch")
                if !keyword.isEmpty {
                    RoundKey(symbol: "xmark", title: "清除搜索", diameter: 30) { keyword = "" }
                }
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .relief(Capsule(), inset: true, depth: 4)

            RoundKey(symbol: "calendar", title: "选择日期") {
                searching = false
                choosingDay = true
            }
            .accessibilityIdentifier("archive.calendarButton")
            .popover(isPresented: $choosingDay, arrowEdge: .bottom) {
                jumpCalendar
                    .frame(idealWidth: 390)
                    .presentationCompactAdaptation(.sheet)
            }
            RoundKey(symbol: "plus", title: targetDay == nil ? "手动记录" : "当天补记") {
                searching = false
                showManual = true
            }
            .accessibilityIdentifier("archive.addButton")
            .contextMenu { Button("最近删除") { showDeleted = true } }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var jumpCalendar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("选择日期").font(.headline)
                Spacer()
                RoundKey(symbol: "xmark", title: "关闭日历", diameter: 32) { choosingDay = false }
            }
            CalendarTray(month: $jumpMonth, day: $jumpDate,
                         counts: Dictionary(grouping: store.records, by: \.captureDay).mapValues(\.count)) { date in
                choosingDay = false
                jump(to: reliefDay(date))
            }
            #if os(iOS)
            Menu {
                Button("列表") { chooseMode(.list) }
                Button("照片") { chooseMode(.photos) }
                Button("月历") { chooseMode(.calendar) }
                Button("筛选日期范围") { choosingDay = false; choosingDates = true }
                Button("全部类别") { store.filter = nil; choosingDay = false }
                ForEach(ShakeCore.Category.allCases) { category in
                    Button(category.title) { store.filter = category; choosingDay = false }
                }
            } label: {
                Label("浏览选项", systemImage: "slider.horizontal.3").font(.subheadline)
            }
            .accessibilityIdentifier("archive.browseOptions")
            #endif
        }
        .padding(16)
        .background(Alloy.canvas.ignoresSafeArea())
        #if os(iOS)
        .presentationDetents([.height(480), .large])
        #endif
    }

    #if os(iOS)
    private func chooseMode(_ mode: BrowseMode) {
        selectMode(mode)
        choosingDay = false
    }
    #endif

    private var selectedDraftDate: Date {
        guard let targetDay, let date = parseDay(targetDay) else { return .now }
        let calendar = reliefCalendar
        let clock = calendar.dateComponents([.hour, .minute], from: .now)
        return calendar.date(bySettingHour: clock.hour ?? 12, minute: clock.minute ?? 0, second: 0, of: date) ?? date
    }

    private func parseDay(_ value: String) -> Date? {
        try? Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash).parse(value)
    }

    private func jump(to day: String) {
        targetDay = day
        if let date = parseDay(day) { jumpDate = date; jumpMonth = date }
        keyword = ""
        dateRange = nil
        store.filter = nil
        selectMode(.list)
        restoreID = nil
        loadDays()
        jumpRequest = UUID()
    }

    private func selectMode(_ next: BrowseMode) {
        guard next != mode else { return }
        let visible = frameCache.frames.filter { $0.value.maxY > 0 }.min {
            if $0.value.minY == $1.value.minY { return $0.value.minX < $1.value.minX }
            return $0.value.minY < $1.value.minY
        }?.key
        if let visible { positions[mode] = visible }
        if mode == .photos { lastGalleryZoom = zoom }
        finishTask?.cancel()
        zoomSession?.cancel()
        zoomSession = nil
        #if os(iOS)
        showCalendar = next == .calendar
        guard !showCalendar else { return }
        #endif
        let candidates = next == .photos ? photos : records
        restoreID = [positions[next], visible].compactMap { $0 }.first { id in candidates.contains { $0.id == id } }
        zoom = next == .photos ? max(Self.galleryThreshold, lastGalleryZoom) : 0
        savedZoom = zoom
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                filterButton(nil, title: "全部", icon: "square.grid.2x2")
                ForEach(ShakeCore.Category.allCases) { filterButton($0, title: $0.title, icon: $0.systemImage) }
            }.padding(.horizontal, 18).padding(.vertical, 10)
        }
    }
    private func filterButton(_ category: ShakeCore.Category?, title: String, icon: String) -> some View {
        let selected = store.filter == category
        return Button { store.filter = category } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 13).frame(minHeight: 44)
                .foregroundStyle(selected ? Alloy.ink : Alloy.muted)
                .relief(Capsule(), inset: selected, depth: selected ? 3.5 : 2.5)
                .contentShape(Capsule())
        }
        .buttonStyle(KeyPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("record.filter." + (category?.rawValue ?? "all"))
    }
    private var timeline: some View {
        ScrollViewReader { proxy in
            ZStack {
                if days.isEmpty {
                    emptyState
                } else if inGallery {
                    if galleryRows.isEmpty {
                        ContentUnavailableView("没有照片记录", systemImage: "photo.on.rectangle",
                                               description: Text("继续缩小可返回列表。"))
                    } else {
                        photoGrid
                    }
                } else {
                    #if os(iOS)
                    recordList.scaleEffect(1 - zoom * 0.18, anchor: .top)
                    #else
                    recordList
                    #endif
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .coordinateSpace(name: "shakeTimelineScroll")
            .background {
                #if os(macOS)
                TimelineMagnifier { handleZoom($0, proxy: proxy) }
                #else
                TimelineMagnifier(isActive: zoomEnabled) { handleZoom($0, proxy: proxy) }
                #endif
            }
            .onAppear {
                zoom = targetDay == nil && initialDay == nil ? min(Self.maximumZoom, max(0, savedZoom)) : 0
                #if os(iOS)
                zoomEnabled = true
                #endif
            }
            .task(id: mode) {
                guard let id = restoreID else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(id, anchor: .top)
                restoreID = nil
            }
            .task(id: jumpRequest) {
                guard let targetDay else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                let destination = days.first(where: { $0.id == targetDay })?.records.first?.id ?? "day-" + targetDay
                proxy.scrollTo(destination, anchor: .top)
            }
            .onDisappear {
                #if os(iOS)
                zoomEnabled = false
                #endif
                pinch = nil
                finishTask?.cancel()
                zoomSession?.cancel()
                zoomSession = nil
            }
            .onPreferenceChange(PhotoFrames.self) { frames in
                frameCache.frames = frames
                if let session = zoomSession,
                   let id = session.recordID, let frame = frames[id] {
                    session.follow(frame)
                }
            }
            .accessibilityAction(named: Text("放大照片")) { scaleBy(-1, proxy: proxy); settleZoom() }
            .accessibilityAction(named: Text("缩小照片")) { scaleBy(1, proxy: proxy); settleZoom() }
        }
    }

    private func loadDays() {
        let query = search
        var groups = Dictionary(grouping: store.records.filter(query.matches), by: \.captureDay)
            .sorted { $0.key > $1.key }
            .map { DayGroup(id: $0.key, records: $0.value) }
        if let targetDay, query.keyword.isEmpty, query.category == nil, dateRange == nil,
           !groups.contains(where: { $0.id == targetDay }) {
            groups.append(DayGroup(id: targetDay, records: []))
            groups.sort { $0.id > $1.id }
        }
        days = groups
        records = groups.flatMap(\.records)
        photos = records.filter { $0.media != nil }
        galleryRows = groups.flatMap { group -> [GalleryRow] in
            let photos = group.records.filter { $0.media != nil }
            guard !photos.isEmpty else { return [] }
            // A multiple of 2, 3, 4, 5 and 6 keeps row boundaries aligned between lazy chunks.
            let chunks = stride(from: 0, to: photos.count, by: 60).map { offset in
                GalleryRow.photos(day: group.id, offset: offset,
                                  records: Array(photos[offset..<min(photos.count, offset + 60)]))
            }
            return [.header(group.id)] + chunks
        }
    }

    private func handleZoom(_ event: TimelineZoomEvent, proxy: ScrollViewProxy) {
        switch event {
        case let .began(point, scrollBy):
            finishTask?.cancel()
            zoomSession?.cancel()
            pinch = TimelinePinch(startingZoom: zoom, gallery: Self.galleryThreshold...Self.maximumZoom)
            let photoIDs = Set(photos.map(\.id))
            let closest = frameCache.frames.filter { photoIDs.contains($0.key) }.min { first, second in
                distance(first.value, from: point) < distance(second.value, from: point)
            }
            let fraction = closest.map { max(0, min(1, (point.y - $0.value.minY) / max(1, $0.value.height))) } ?? 0.5
            zoomSession = ZoomSession(recordID: closest?.key, targetY: point.y, fraction: fraction, scrollBy: scrollBy)
        case .delta(let delta):
            scaleBy(delta, proxy: proxy)
        case .ended:
            pinch = nil
            settleZoom()
        }
    }

    private func distance(_ frame: CGRect, from point: CGPoint) -> CGFloat {
        let dx = max(0, max(frame.minX - point.x, point.x - frame.maxX))
        let dy = max(0, max(frame.minY - point.y, point.y - frame.maxY))
        return dx * dx + dy * dy
    }

    private func scaleBy(_ delta: Double, proxy: ScrollViewProxy) {
        guard var pinch else { return }
        let next = pinch.target(from: zoom, delta: delta)
        self.pinch = pinch
        guard next != zoom else { return }
        let switchesView = inGallery != (next >= Self.galleryThreshold)
        withAnimation(switchesView && !reduceMotion ? .easeOut(duration: 0.18) : nil) { zoom = next }
        if switchesView, let id = zoomSession?.recordID {
            // Keep the nearby record mounted while the list and gallery exchange places.
            DispatchQueue.main.async {
                if zoomSession?.recordID == id { proxy.scrollTo(id, anchor: .center) }
            }
        }
        if zoomSession == nil { savedZoom = next }
    }

    private func settleZoom() {
        let restingZoom = inGallery ? galleryColumns.rounded() - 2 + Self.galleryThreshold : 0
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { zoom = restingZoom }
        savedZoom = restingZoom
        let sessionID = zoomSession?.id
        finishTask?.cancel()
        finishTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            if !Task.isCancelled && zoomSession?.id == sessionID {
                zoomSession?.cancel()
                zoomSession = nil
            }
        }
    }

    private func markPhoto(_ id: String) -> some View {
        GeometryReader { geometry in
            Color.clear.preference(key: PhotoFrames.self,
                value: [id: geometry.frame(in: .named("shakeTimelineScroll"))])
        }
    }

    private func dayHeader(_ day: String) -> some View {
        HStack(spacing: 9) {
            Circle()
                .strokeBorder(day == targetDay ? Alloy.ink : Alloy.shade, lineWidth: day == targetDay ? 2.5 : 1.5)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(dayTitle(day))
                .font(.headline)
                .foregroundStyle(Alloy.ink)
                .accessibilityAddTraits(day == targetDay ? [.isHeader, .isSelected] : .isHeader)
                .accessibilityIdentifier("timeline.day." + day)
        }
    }

    private func detail(_ record: LifeRecord, in collection: [LifeRecord]) -> some View {
        RecordDetailView(store: store, record: record, retryMedia: retryMedia, navigationRecords: collection)
            .onAppear { detailVisibility(true) }
            .onDisappear { detailVisibility(false) }
    }

    private var recordList: some View {
        List {
            ForEach(days) { day in
                Section(header: dayHeader(day.id)) {
                    if day.records.isEmpty {
                        Text("当天没有记录").foregroundStyle(Alloy.muted).id("day-" + day.id)
                            .listRowBackground(Alloy.canvas)
                    }
                    ForEach(day.records) { record in
                        NavigationLink { detail(record, in: records) } label: {
                            ReliefRecordRow(store: store, record: record)
                        }
                        .background { markPhoto(record.id) }
                        .id(record.id)
                        .accessibilityIdentifier("timeline.record.\(record.id)")
                        .listRowBackground(Alloy.well)
                        .swipeActions { Button("删除", role: .destructive) { store.report { try store.delete(record) } } }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("timeline.recordList")
    }

    private var photoGrid: some View {
        GeometryReader { viewport in
            let gridWidth = max(1, viewport.size.width - 32)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(galleryRows) { row in
                        switch row {
                        case .header(let day):
                            dayHeader(day)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        case .photos(_, _, let records):
                            TimelinePhotoLayout(columns: galleryColumns) {
                                ForEach(records) { record in
                                    NavigationLink {
                                        detail(record, in: photos)
                                    } label: {
                                        TimelineThumbnail(url: record.media.map { store.media.url(for: $0.thumbnail) })
                                    }
                                    .buttonStyle(.plain)
                                    .background { markPhoto(record.id) }
                                    .id(record.id)
                                    .zIndex(zoomSession?.recordID == record.id ? 1 : 0)
                                    .accessibilityLabel(photoLabel(for: record))
                                    .accessibilityIdentifier("timeline.photo.\(record.id)")
                                }
                            }
                            .frame(width: gridWidth)
                            .padding(.bottom, TimelinePhotoLayout.gap)
                        }
                    }
                }
                .frame(width: gridWidth)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .frame(width: viewport.size.width, height: viewport.size.height)
            .accessibilityIdentifier("timeline.photoGrid")
        }
    }

    private func photoLabel(for record: LifeRecord) -> String {
        #if os(iOS)
        let title = record.category == .food ? record.phoneListTitle : record.summary
        #else
        let title = record.summary
        #endif
        return "\(record.category.title)，\(title)，\(record.capturedAt.formatted(ShakeTheme.clock(in: record.captureTimeZone)))"
    }

    private func dayTitle(_ day: String) -> String {
        let dateOnly = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash)
        guard let date = try? dateOnly.parse(day) else { return day }
        let title = Date.FormatStyle(locale: ShakeTheme.locale, timeZone: .gmt).year().month(.wide).day().weekday(.wide)
        return date.formatted(title)
    }
    @ViewBuilder private var emptyState: some View {
        if !search.keyword.isEmpty || search.category != nil || dateRange != nil {
            ContentUnavailableView {
                Label("没有符合条件的记录", systemImage: "magnifyingglass")
            } actions: {
                Button("清除筛选") { keyword = ""; dateRange = nil; store.filter = nil }
            }
        } else {
            firstRecordPrompt
        }
    }
    private var firstRecordPrompt: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "rectangle.stack").font(.system(size: 36, weight: .light)).foregroundStyle(Alloy.muted)
            Text("还没有记录").font(.title2.weight(.semibold))
            Button("手动记录") { showManual = true }.buttonStyle(.borderedProminent).tint(ShakeTheme.accent)
            Spacer()
        }.padding()
    }
    @ViewBuilder private var toast: some View {
        if let toast = store.toast {
            Text(toast).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 11)
                .background(ShakeTheme.accent).foregroundStyle(ShakeTheme.onAccent).clipShape(Capsule()).shadow(radius: 10).padding(.bottom, 20)
                
        }
    }
}

#if os(iOS)
private struct TimelineDatePicker: View {
    @State private var start: Date
    @State private var end: Date
    let apply: (ClosedRange<Date>?) -> Void

    init(current: ClosedRange<Date>?, apply: @escaping (ClosedRange<Date>?) -> Void) {
        let today = Calendar.current.startOfDay(for: .now)
        _start = State(initialValue: current?.lowerBound ?? today)
        _end = State(initialValue: current?.upperBound ?? today)
        self.apply = apply
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DatePicker("从", selection: $start, displayedComponents: .date)
                .onChange(of: start) { _, value in if end < value { end = value } }
            DatePicker("至", selection: $end, in: start..., displayedComponents: .date)
            HStack {
                Button("所有日期") { apply(nil) }
                Spacer()
                Button("应用") { apply(start...max(start, end)) }.buttonStyle(.borderedProminent)
            }
        }.padding().frame(minWidth: 240)
    }
}
#endif

private struct TimelineThumbnail: View {
    let url: URL?
    @State private var data: Data?
    var body: some View {
        ShakeTheme.card.aspectRatio(1, contentMode: .fit)
            .overlay {
                if let data {
                    RecordPhoto(data: data)
                } else {
                    Image(systemName: "photo").foregroundStyle(ShakeTheme.mutedInk)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityHidden(true)
            .task(id: url) {
                guard let url else { data = nil; return }
                let imageData = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
                if !Task.isCancelled { data = imageData }
            }
    }
}

struct RecordRow: View {
    let store: ShakeStore
    let record: LifeRecord
    var body: some View { ReliefRecordRow(store: store, record: record, showsTimestamp: true) }
}

public struct RecordDetailView: View {
    @ObservedObject var store: ShakeStore
    let initialRecord: LifeRecord
    let retryMedia: (() -> Void)?
    let navigationRecords: [LifeRecord]
    @State private var selectedID: String?
    private var record: LifeRecord {
        let id = selectedID ?? initialRecord.id
        return store.records.first { $0.id == id } ?? initialRecord
    }
    private func neighbor(_ step: Int) -> LifeRecord? {
        let id = selectedID ?? initialRecord.id
        guard let index = navigationRecords.firstIndex(where: { $0.id == id }),
              navigationRecords.indices.contains(index + step) else { return nil }
        return navigationRecords[index + step]
    }
    public init(store: ShakeStore, record: LifeRecord, retryMedia: (() -> Void)?, navigationRecords: [LifeRecord] = []) {
        self.navigationRecords = navigationRecords
        self.retryMedia = retryMedia
        self.store = store
        initialRecord = record
    }
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false
    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundKey(symbol: "chevron.left", title: "返回") { dismiss() }
                    .accessibilityIdentifier("relief.back")
                Spacer()
                #if os(macOS)
                if !navigationRecords.isEmpty {
                    RoundKey(symbol: "chevron.up", title: "上一条") { selectedID = neighbor(-1)?.id }
                        .keyboardShortcut(.upArrow, modifiers: []).disabled(neighbor(-1) == nil)
                    RoundKey(symbol: "chevron.down", title: "下一条") { selectedID = neighbor(1)?.id }
                        .keyboardShortcut(.downArrow, modifiers: []).disabled(neighbor(1) == nil)
                }
                #endif
                RoundKey(symbol: "pencil", title: "编辑") { editing = true }
                RoundKey(symbol: "trash", title: "删除") { confirmDelete = true }
            }
            .padding(.vertical, 10)
            .pageWidth(670)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Label(record.category.title, systemImage: record.category.systemImage)
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .relief(Capsule(), inset: true, depth: 2)
                        Spacer(minLength: 6)
                        Text(record.capturedAt.formatted(ShakeTheme.dateTime(in: record.captureTimeZone)))
                            .font(.caption.monospacedDigit()).foregroundStyle(Alloy.muted)
                    }
                    Text(record.displayTitle).font(.largeTitle.weight(.medium))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("storyTitle")
                    if let media = record.media {
                        if let data = (try? store.media.data(media.original)) ?? (try? store.media.data(media.preview)) ?? (try? store.media.data(media.thumbnail)) {
                            RecordPhoto(data: data, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .clipShape(.rect(cornerRadius: 17))
                                .padding(6)
                                .relief(.rect(cornerRadius: 23), inset: true, depth: 5)
                                .accessibilityLabel("记录照片")
                                .accessibilityIdentifier("record.detail.photo")
                        } else {
                            VStack(spacing: 10) {
                                Label("照片尚未下载", systemImage: "photo")
                                if let retryMedia { Button("重试同步", action: retryMedia) }
                            }
                            .foregroundStyle(Alloy.muted)
                            .frame(maxWidth: .infinity, minHeight: 155)
                            .modifier(ShakeCard())
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        RecordDetailFields(record: record)
                        if let location = record.payload.captureLocation {
                            RecordPlaceLabel(location: location)
                        }
                    }
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(15)
                    .relief(.rect(cornerRadius: 19), inset: true, depth: 3)
                }
                .padding(.vertical, 15)
                .pageWidth(670)
            }
            .id(record.id)
        }
        .background(Alloy.canvas.ignoresSafeArea())
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .confirmationDialog("删除后会移入最近删除，保留 30 天", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除记录", role: .destructive) { store.report { try store.delete(record) }; dismiss() }
        }
        .sheet(isPresented: $editing) {
            let current = (try? store.repository.get(record.id)) ?? record
            RecordEditorView(draft: RecordDraft(record: current),
                             photo: current.media.flatMap { try? store.media.data($0.original) },
                             lastWeight: store.recentWeight(), preservesLegacyCategory: true) { draft, _ in
                try store.update(current.id, draft: draft)
            }.recordSheetSize()
        }
    }
}

private struct RecordPlaceLabel: View {
    let location: CaptureLocation
    @State private var address: String?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(address ?? coordinates)
                if let accuracy = location.horizontalAccuracy, accuracy >= 100 {
                    Text("定位精度约 \(accuracy.formatted(.number.precision(.fractionLength(0)))) 米")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: "location")
        }
        .accessibilityIdentifier("record.detail.location")
        .task(id: location) {
            address = nil
            let coordinate = CLLocation(latitude: location.latitude, longitude: location.longitude)
            let result = await Self.address(for: coordinate)
            if !Task.isCancelled { address = result }
        }
    }

    private var coordinates: String {
        let format = FloatingPointFormatStyle<Double>.number.locale(ShakeTheme.locale).precision(.fractionLength(4))
        return "\(location.latitude.formatted(format)), \(location.longitude.formatted(format))"
    }

    private static func address(for location: CLLocation) async -> String? {
        if #available(iOS 26, macOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
            request.preferredLocale = ShakeTheme.locale
            return try? await request.mapItems.first?.address?.fullAddress
        } else {
            guard let place = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: ShakeTheme.locale).first else { return nil }
            var parts: [String] = []
            for part in [place.administrativeArea, place.locality, place.subLocality, place.thoroughfare, place.subThoroughfare].compactMap({ $0 })
                where !part.isEmpty && !parts.contains(part) {
                parts.append(part)
            }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }
    }
}

private struct RecordDetailFields: View {
    let record: LifeRecord

    var body: some View {
        let payload = record.payload
        switch record.category {
        case .food:
            if let meal = payload.meal { LabeledContent("餐次", value: meal.title) }
            if let percent = payload.eatenPercent {
                LabeledContent("食用情况", value: "\(percent)%")
                if payload.eatenPercentConfirmed != true {
                    Text("食用比例来源未确认").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .weight:
            if let weight = payload.weight {
                LabeledContent("体重", value: weight.formatted() + " kg")
                if payload.weightInherited == true {
                    Text("沿用的参考值 · 待确认").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("未记录体重").foregroundStyle(.secondary)
            }
        case .mood:
            if let mood = payload.mood {
                LabeledContent("此刻心情", value: mood.title)
                if payload.moodConfirmed != true {
                    Text("心情来源未确认").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .sport:
            if let activity = payload.activity, !activity.isEmpty {
                LabeledContent("运动类型", value: activity)
                    .accessibilityIdentifier("record.detail.activity")
            }
            if let duration = payload.durationMinutes {
                LabeledContent("时长", value: "\(duration) 分钟")
                    .accessibilityIdentifier("record.detail.duration")
            }
        case .knowledge, .daily:
            EmptyView()
        }

        if let content = payload.content, !content.isEmpty, content.trimmed != record.displayTitle { Text(content) }
        if let activity = payload.activity, !activity.isEmpty, record.category != .sport {
            LabeledContent("运动类型", value: activity)
        }
        if let note = payload.note, !note.isEmpty, note.trimmed != record.displayTitle {
            VStack(alignment: .leading, spacing: 4) {
                Text("备注").font(.caption).foregroundStyle(.secondary)
                Text(note)
            }
        }
    }
}

public struct RecentlyDeletedView: View {
    @ObservedObject var store: ShakeStore
    @Environment(\.dismiss) private var dismiss
    public init(store: ShakeStore) { self.store = store }
    public var body: some View {
        sheetContent.onAppear { store.purgeExpired() }
    }

    private var sheetContent: some View {
        #if os(macOS)
        ReliefSheet(title: "最近删除") {
            if store.deletedRecords.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "trash")
                        .font(.system(size: 23, weight: .medium))
                        .frame(width: 56, height: 56)
                        .relief(Circle(), inset: true, depth: 3)
                        .accessibilityHidden(true)
                    Text("最近删除为空").font(.headline)
                    Text("删除的记录会在这里保留 30 天")
                        .font(.subheadline)
                        .foregroundStyle(Alloy.muted)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.deletedRecords) { record in
                            if record.id != store.deletedRecords.first?.id { GroovedRule() }
                            HStack(spacing: 12) {
                                Image(systemName: record.category.systemImage)
                                    .frame(width: 26)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(record.displayTitle).font(.subheadline.weight(.medium)).lineLimit(1)
                                    if let deletedAt = record.deletedAt {
                                        Text("删除于 " + deletedAt.formatted(ShakeTheme.dateTime()))
                                            .font(.caption)
                                            .foregroundStyle(Alloy.muted)
                                    }
                                }
                                Spacer(minLength: 8)
                                ChoiceKey(title: "恢复", selected: false) {
                                    store.report { try store.restore(record) }
                                }
                                .frame(width: 62)
                            }
                            .frame(minHeight: 57)
                        }
                    }
                    .padding(14)
                    .relief(.rect(cornerRadius: 19), inset: true, depth: 3)
                    .padding(16)
                }
                .scrollIndicators(.never)
            }
        } actions: {
            ActionKey(title: "完成", symbol: "checkmark") { dismiss() }
                .frame(width: 96)
                .keyboardShortcut(.cancelAction)
        }
        .frame(width: 430, height: 390)
        #else
        NavigationStack {
            Group {
                if store.deletedRecords.isEmpty { ContentUnavailableView("最近删除为空", systemImage: "trash", description: Text("删除的记录会在这里保留 30 天")) }
                else {
                    List(store.deletedRecords) { record in
                        HStack {
                            Image(systemName: record.category.systemImage).foregroundStyle(record.category.color)
                            VStack(alignment: .leading) {
                                Text(record.summary)
                                if let deletedAt = record.deletedAt {
                                    Text("删除于 \(deletedAt.formatted(ShakeTheme.dateTime()))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("恢复") { store.report { try store.restore(record) } }
                        }.listRowBackground(ShakeTheme.paper)
                    }
                    .scrollContentBackground(.hidden)
                }
            }.background(ShakeTheme.paper.ignoresSafeArea())
                .navigationTitle("最近删除").toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
        }
        .recordSheetSize()
        #endif
    }
}

extension View {
    @ViewBuilder func recordSheetSize() -> some View {
        #if os(macOS)
        frame(minWidth: 420, minHeight: 540)
        #else
        self
        #endif
    }
}
