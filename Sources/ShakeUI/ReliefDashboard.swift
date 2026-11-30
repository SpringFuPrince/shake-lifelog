import SwiftUI
import ShakeCore

public enum WorkspaceUtility {
    case sync, agent

    var id: String {
        switch self {
        case .sync: "局域网同步"
        case .agent: "Agent 接入"
        }
    }
}

public struct ReliefDashboard: View {
    @ObservedObject var store: ShakeStore
    let open: (LifeRecord) -> Void
    let add: (ShakeCore.Category) -> Void
    let archive: () -> Void
    let day: (String) -> Void
    let search: () -> Void
    let filter: (ShakeCore.Category) -> Void
    let utility: (WorkspaceUtility) -> Void
    let syncStatus: String
    let agentStatus: String

    public init(store: ShakeStore, open: @escaping (LifeRecord) -> Void,
                add: @escaping (ShakeCore.Category) -> Void, archive: @escaping () -> Void,
                day: @escaping (String) -> Void, search: @escaping () -> Void,
                filter: @escaping (ShakeCore.Category) -> Void = { _ in },
                utility: @escaping (WorkspaceUtility) -> Void = { _ in },
                syncStatus: String = "", agentStatus: String = "") {
        self.store = store
        self.open = open
        self.add = add
        self.archive = archive
        self.day = day
        self.search = search
        self.filter = filter
        self.utility = utility
        self.syncStatus = syncStatus
        self.agentStatus = agentStatus
    }

    @State private var footprintDay: Date?

    private var activeFootprintDay: Date? {
        guard let footprintDay, store.records.contains(where: {
            $0.captureDay == reliefDay(footprintDay)
        }) else { return nil }
        return footprintDay
    }

    private var weighIns: [Double] {
        Array(store.records.lazy.filter { $0.category == .weight && $0.payload.weightInherited != true }
            .compactMap(\.payload.weight).filter { $0.isFinite && $0 > 0 }.prefix(8).reversed())
    }

    private var latestWeight: String? {
        weighIns.last.map { $0.formatted(.number.precision(.fractionLength(0...1))) }
    }

    public var body: some View {
        let selectedDay = activeFootprintDay
        return Group {
            #if os(macOS)
            GeometryReader { geometry in
                ScrollView {
                    desktopBoard(width: min(1260, max(1, geometry.size.width - 44)),
                                 height: geometry.size.height, selectedDay: selectedDay)
                        .padding(.top, 16)
                        .padding(.bottom, 28)
                        .frame(maxWidth: .infinity)
                }
            }
            #else
            ScrollView {
                VStack(spacing: 19) {
                    if let entry = store.records.first(where: { $0.media != nil }) {
                        memoryCover(entry)
                    } else {
                        emptyHomeHeading
                    }
                    categoryBank
                    activity(selectedDay: selectedDay)
                    weightStrip
                    recentRecords(for: selectedDay)
                }
                .padding(.top, 23)
                .padding(.bottom, 20)
                .pageWidth(540)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            #endif
        }
        .accessibilityIdentifier("relief.console")
    }

    private func memoryCover(_ entry: LifeRecord, height: CGFloat = 168) -> some View {
        let cover = RoundedRectangle(cornerRadius: 21)
        return Button { open(entry) } label: {
            VStack(alignment: .leading, spacing: 4) {
                #if os(macOS)
                Text(entry.category.title + " · " + printed(entry.capturedAt, "M月d日"))
                    .font(.subheadline.weight(.medium))
                #else
                Text("回忆 · " + printed(entry.capturedAt, "M月d日"))
                    .font(.subheadline.weight(.medium))
                #endif
                Text(entry.displayTitle)
                    .font((height > 200 ? Font.title : .title2).weight(.semibold))
                    .lineLimit(2)
            }
            .foregroundStyle(.white)
            .padding(height > 200 ? 23 : 16)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
            .background {
                RecordImage(store: store, record: entry, prefersPreview: true)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.25),
                                .init(color: .black.opacity(0.86), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
            }
            #if os(macOS)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(.black.opacity(0.32), in: Circle())
                    .padding(14)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            #endif
            .overlay {
                cover.strokeBorder(
                    LinearGradient(colors: [.black.opacity(0.8), .clear, Alloy.rim.opacity(0.36)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 6
                )
                .blur(radius: 3)
                .allowsHitTesting(false)
            }
            .clipShape(cover)
            .padding(4)
            .relief(.rect(cornerRadius: 25), inset: true, depth: 6)
            .contentShape(.rect(cornerRadius: 25))
        }
        .buttonStyle(KeyPress())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("relief.memory")
    }

    #if os(iOS)
    private var emptyHomeHeading: some View {
        HStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text("记录")
                    .font(.largeTitle.weight(.medium))
                    .tracking(-0.8)
                    .accessibilityAddTraits(.isHeader)
                Text("\(store.records.count) 条")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Alloy.muted)
                    .accessibilityLabel("\(store.records.count) 条记录")
                    .accessibilityIdentifier("relief.entryCount")
            }
            Spacer(minLength: 0)
            Button(action: search) {
                Label("搜索", systemImage: "magnifyingglass")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 13)
                    .frame(minHeight: 44)
                    .relief(Capsule(), inset: true, depth: 2.7)
                    .contentShape(Capsule())
            }
            .buttonStyle(KeyPress())
            .accessibilityLabel("搜索记录")
            .accessibilityIdentifier("relief.homeSearch")
        }
        .padding(.horizontal, 2)
    }

    private var categoryBank: some View {
        CategoryBank(select: add)
    }

    private func recentRecords(for date: Date?) -> some View {
        let ordered = store.records
        let records = if let date {
            ordered.filter { $0.captureDay == reliefDay(date) }
        } else {
            Array(ordered.prefix(3))
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer(minLength: 5)
                Button {
                    if let date { day(reliefDay(date)) }
                    else { archive() }
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Alloy.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier("dashboard.openArchive")
                .accessibilityLabel(date.map { "打开" + printed($0, "M月d日") + "的时间线" } ?? "查看全部记录")
            }

            if records.isEmpty {
                RecessMessage(title: "还没有记录", detail: "可从写记录或分类速记开始。")
            } else {
                GroovedRule()
                recordsList(records)
            }
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 5)
        .relief(.rect(cornerRadius: 25), depth: 5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(date.map { printed($0, "M月d日") + "的记录" } ?? "最近记录")
    }

    private func recordsList(_ records: [LifeRecord]) -> some View {
        VStack(spacing: 0) {
            ForEach(records) { entry in
                if entry.id != records.first?.id { GroovedRule().padding(.horizontal, 1) }
                Button { open(entry) } label: {
                    ReliefRecordRow(store: store, record: entry, showsTimestamp: true)
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier(entry.id == records.first?.id ? "dashboard.latest" : "dashboard.recent")
            }
        }
    }

    #endif

    #if os(macOS)
    private func desktopBoard(width: CGFloat, height: CGFloat, selectedDay: Date?) -> some View {
        let now = Date.now
        let gutter: CGFloat = 24
        let sideWidth = min(344, max(244, width * 0.33))
        let mainWidth = max(1, width - sideWidth - gutter)
        let coverHeight = min(310, max(174, min(mainWidth * 0.43, height * 0.34)))

        return VStack(spacing: 16) {
            HStack {
                Text(printed(now, "M月d日 EEEE"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Alloy.muted)
                Spacer(minLength: 12)
                desktopSearch(width: min(288, width * 0.31))
            }
            HStack(alignment: .top, spacing: gutter) {
                VStack(spacing: 18) {
                    if let entry = store.records.first(where: { $0.media != nil }) {
                        memoryCover(entry, height: coverHeight)
                    } else {
                        Label("暂无照片回忆", systemImage: "photo")
                            .font(.subheadline)
                            .foregroundStyle(Alloy.muted)
                            .frame(maxWidth: .infinity)
                            .frame(height: 152)
                            .relief(.rect(cornerRadius: 25), inset: true, depth: 4)
                    }
                    footprintPanel(selectedDay: selectedDay)
                    breakdownPanel
                }
                .frame(width: mainWidth)

                VStack(spacing: 14) {
                    weekPanel(now: now)
                    movementPanel(now: now)
                    trendPanel
                    connectionsPanel
                        .padding(.top, 3)
                }
                .frame(width: sideWidth)
            }
            monthArchive(now: now)
        }
        .frame(width: width)
    }

    private func monthArchive(now: Date) -> some View {
        let calendar = reliefCalendar
        let currentMonth = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let months = (0..<6).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: currentMonth) }
        let monthsByKey = months.map { (date: $0, key: String(reliefDay($0).prefix(7))) }
        let daysByMonth = Dictionary(grouping: store.records.lazy.map(\.captureDay)) { String($0.prefix(7)) }
        let maximum = monthsByKey.map { daysByMonth[$0.key]?.count ?? 0 }.max() ?? 0

        return HStack(spacing: 18) {
            Label("按月回看", systemImage: "calendar")
                .font(.system(size: 15, weight: .semibold))
                .fixedSize()
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
                ForEach(monthsByKey, id: \.key) { month in
                    let days = daysByMonth[month.key, default: []]
                    monthKey(month.date, id: month.key, count: days.count, maximum: maximum, latestDay: days.max())
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .relief(.rect(cornerRadius: 22), depth: 4.5)
    }

    private func monthKey(_ month: Date, id: String, count: Int, maximum: Int, latestDay: String?) -> some View {
        let title = printed(month, "yyyy年M月")
        return Button {
            if let latestDay { day(latestDay) }
        } label: {
            VStack(spacing: 9) {
                HStack(spacing: 4) {
                    Text(printed(month, "M月"))
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    Text(count.formatted())
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Alloy.muted)
                }
                Capsule()
                    .fill(Alloy.line)
                    .overlay(alignment: .leading) {
                        if count > 0 {
                            GeometryReader { geometry in
                                Capsule()
                                    .fill(Alloy.accent)
                                    .frame(width: max(4, geometry.size.width * CGFloat(count) / CGFloat(max(1, maximum))))
                            }
                        }
                    }
                    .frame(height: 4)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .disabled(latestDay == nil)
        .help(latestDay == nil ? title + "没有记录" : "查看" + title + "的档案")
        .accessibilityLabel(title + "，\(count) 条记录")
        .accessibilityIdentifier("relief.desktopMonth." + id)
    }

    private func desktopSearch(width: CGFloat) -> some View {
        Button(action: search) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .padding(.leading, 16)
                .frame(width: width, height: 38, alignment: .leading)
                .relief(Capsule(), inset: true, depth: 4)
                .contentShape(Capsule())
        }
        .buttonStyle(KeyPress())
        .help("搜索记录")
        .accessibilityLabel("搜索记录")
        .keyboardShortcut("f", modifiers: .command)
        .accessibilityIdentifier("relief.desktopSearch")
    }

    private func weekPanel(now: Date) -> some View {
        let calendar = reliefCalendar
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        let start = week?.start ?? calendar.startOfDay(for: now)
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let entries = store.records.filter { week?.contains($0.capturedAt) == true && $0.capturedAt <= now }
        let counts = Dictionary(grouping: entries, by: \.captureDay).mapValues(\.count)
        let maximum = max(1, counts.values.max() ?? 0)

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                panelTitle("本周")
                Spacer()
                RoundKey(symbol: "arrow.up.right", title: "查看本周时间线", diameter: 30) {
                    if let entry = entries.first { day(entry.captureDay) }
                    else { archive() }
                }
            }

            HStack(spacing: 15) {
                ZStack {
                    Circle().strokeBorder(Alloy.line, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: CGFloat(counts.count) / 7)
                        .stroke(Alloy.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(counts.count)/7").font(.system(size: 16, weight: .semibold).monospacedDigit())
                }
                .padding(2)
                .frame(width: 59, height: 59)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("本周 \(counts.count) 天有记录")

                VStack(alignment: .leading, spacing: 8) {
                    Text("\(entries.count) 条记录").font(.subheadline.weight(.medium).monospacedDigit())
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(dates, id: \.self) { date in
                            let count = counts[reliefDay(date), default: 0]
                            VStack(spacing: 4) {
                                Capsule().fill(count == 0 ? Alloy.line : Alloy.accent.opacity(0.68))
                                    .frame(height: count == 0 ? 2 : 4 + 10 * CGFloat(count) / CGFloat(maximum))
                                    .frame(height: 14, alignment: .bottom)
                                Text(printed(date, "EEEEE")).font(.caption2).foregroundStyle(Alloy.muted)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(printed(date, "M月d日") + "，\(count) 条记录")
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .relief(.rect(cornerRadius: 23), depth: 5)
    }

    private func movementPanel(now: Date) -> some View {
        let calendar = reliefCalendar
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) ?? now
        let entries = store.records.filter { $0.category == .sport && (start...now).contains($0.capturedAt) }
        let minutes = entries.compactMap(\.payload.durationMinutes).reduce(Decimal.zero) { total, duration in
            total + Decimal(max(0, duration))
        }

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("近 7 天运动", systemImage: ShakeCore.Category.sport.systemImage)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                RoundKey(symbol: "arrow.up.right", title: "查看运动档案", diameter: 27) { filter(.sport) }
                    .accessibilityIdentifier("relief.desktopMovementArchive")
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if minutes > 0 {
                    Text(minutes.formatted(.number))
                        .font(.system(size: 26, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("分钟").font(.subheadline).foregroundStyle(Alloy.muted)
                } else {
                    Text(entries.isEmpty ? "暂无记录" : "未填时长")
                        .font(.subheadline)
                        .foregroundStyle(Alloy.muted)
                }
                Spacer(minLength: 8)
                if !entries.isEmpty {
                    Text("\(entries.count) 次记录")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Alloy.muted)
                }
            }
            .frame(minHeight: 31, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .relief(.rect(cornerRadius: 20), inset: true, depth: 3)
    }

    private func footprintPanel(selectedDay: Date?) -> some View {
        let title = selectedDay == nil ? "查看档案" : "打开所选日期的时间线"
        return activity(selectedDay: selectedDay, trailingInset: 27).overlay(alignment: .trailing) {
            Button {
                if let selectedDay { day(reliefDay(selectedDay)) }
                else { archive() }
            } label: {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 32, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KeyPress())
            .help(title)
            .accessibilityLabel(title)
            .accessibilityIdentifier("relief.desktopFootprintArchive")
            .padding(.trailing, 5)
        }
    }

    private var breakdownPanel: some View {
        let counts = Dictionary(grouping: store.records, by: \.category).mapValues(\.count)

        return HStack(spacing: 0) {
            ForEach(ShakeCore.Category.allCases + (counts[.daily, default: 0] > 0 ? [.daily] : [])) { topic in
                let count = counts[topic, default: 0]
                Button { filter(topic) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: topic.systemImage)
                            .font(.system(size: 17, weight: .medium))
                        Text(count.formatted())
                            .font(.system(size: 16, weight: .medium).monospacedDigit())
                            .foregroundStyle(Alloy.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 43)
                    .contentShape(Rectangle())
                }
                .buttonStyle(KeyPress())
                .help(topic.title)
                .accessibilityLabel(topic.title + "，\(count) 条记录")
                .accessibilityIdentifier("relief.desktopBreakdown." + topic.title)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("分类记录数")
    }

    private var trendPanel: some View {
        let values = weighIns
        return HStack(spacing: 10) {
            Label(latestWeight.map { $0 + " kg" } ?? "暂无体重记录", systemImage: ShakeCore.Category.weight.systemImage)
                .font(.system(size: 18, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if values.count > 1 {
                WeightTrace(values: values)
                    .frame(minWidth: 38, maxWidth: 113)
                    .frame(height: 25)
            }
            RoundKey(symbol: "arrow.up.right", title: "查看体重档案", diameter: 29) { filter(.weight) }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 64)
        .relief(.rect(cornerRadius: 20), depth: 4.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("体重趋势")
    }

    private var connectionsPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            connectionRow(.sync, title: "iPhone 同步", status: syncStatus,
                          symbol: "iphone")
            GroovedRule()
            connectionRow(.agent, title: "本机 MCP", status: agentStatus,
                          symbol: "terminal")
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("同步与接入")
    }

    private func connectionRow(_ destination: WorkspaceUtility, title: String, status: String, symbol: String) -> some View {
        Button { utility(destination) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 20).accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.medium))
                Spacer(minLength: 2)
                Text(status).font(.caption).foregroundStyle(Alloy.muted)
                Image(systemName: "chevron.right").font(.caption2).accessibilityHidden(true)
            }
            .frame(minHeight: 25)
            .contentShape(Rectangle())
        }
        .buttonStyle(KeyPress())
        .accessibilityIdentifier("relief.desktopConnection." + destination.id)
    }

    private func panelTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }
    #endif

    private func activity(selectedDay: Date?, trailingInset: CGFloat = 0) -> some View {
        let calendar = reliefCalendar
        let today = calendar.startOfDay(for: Date.now)
        let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let start = calendar.date(byAdding: .weekOfYear, value: -11, to: week) ?? week
        let counts = Dictionary(grouping: store.records, by: \.captureDay).mapValues(\.count)
        return Grid(horizontalSpacing: 4, verticalSpacing: 2) {
            ForEach(0..<7) { weekday in
                GridRow {
                    ForEach(0..<12) { column in
                        if let date = calendar.date(byAdding: .day, value: column * 7 + weekday, to: start) {
                            if date <= today {
                                footprintDot(date, count: counts[reliefDay(date), default: 0], today: date == today,
                                             selectedDay: selectedDay)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, minHeight: footprintRowHeight).accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.trailing, trailingInset)
        .padding(.vertical, 13)
        .relief(.rect(cornerRadius: 25), inset: true, depth: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("近十二周记录足迹")
        .accessibilityIdentifier("relief.footprints")
    }

    private var footprintRowHeight: CGFloat {
        #if os(macOS)
        16
        #else
        14
        #endif
    }

    private func footprintDot(_ date: Date, count: Int, today: Bool, selectedDay: Date?) -> some View {
        let selected = date == selectedDay
        return Button { footprintDay = count > 0 ? date : nil } label: {
            ZStack {
                if selected || today {
                    Circle()
                        .strokeBorder(selected ? Alloy.ink : Alloy.accent, lineWidth: selected ? 1.6 : 0.9)
                        .frame(width: 13, height: 13)
                }
                Circle()
                    .fill(count == 0 ? Alloy.muted.opacity(0.22) : Alloy.ink.opacity(count == 1 ? 0.49 : 0.82))
                    .frame(width: count == 0 ? 4 : 7, height: count == 0 ? 4 : 7)
            }
            .frame(maxWidth: .infinity, minHeight: footprintRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(count == 0 && selectedDay == nil)
        .accessibilityLabel(printed(date, "M月d日") + "，\(count) 条记录")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(today ? "dashboard.footprint.today" : "dashboard.footprint.day")
        #if os(macOS)
        .help(printed(date, "M月d日") + "，\(count) 条记录")
        .accessibilityHint(count == 0 && selectedDay != nil ? "清除日期选择" : "")
        #else
        .accessibilityHint(count == 0 && selectedDay != nil ? "恢复最近记录" : "")
        #endif
    }

    #if os(iOS)
    @ViewBuilder private var weightStrip: some View {
        if let weight = latestWeight {
            Button { add(.weight) } label: {
                HStack(spacing: 12) {
                    Label(weight + " kg", systemImage: ShakeCore.Category.weight.systemImage)
                        .font(.subheadline.monospacedDigit())
                    Spacer(minLength: 4)
                    if weighIns.count > 1 { WeightTrace(values: weighIns).frame(maxWidth: 120).frame(height: 23) }
                    Image(systemName: "plus").font(.caption).accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .relief(.rect(cornerRadius: 17), depth: 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(KeyPress())
            .accessibilityLabel("最近体重 \(weight) kg")
            .accessibilityIdentifier("relief.mobileWeight")
            .accessibilityHint("记录体重")
        }
    }
    #endif
}

private struct WeightTrace: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard let low = values.min(), let high = values.max(), values.count > 1 else { return }
            let span = max(high - low, 0.15)
            let points = values.enumerated().map { index, value in
                CGPoint(x: 2 + CGFloat(index) * max(size.width - 4, 1) / CGFloat(values.count - 1),
                        y: size.height - 3 - (value - low) / span * (size.height - 6))
            }
            var trace = Path()
            trace.addLines(points)
            context.stroke(trace, with: .color(Alloy.ink), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            if let last = points.last {
                context.fill(Path(ellipseIn: CGRect(x: last.x - 2, y: last.y - 2, width: 4, height: 4)), with: .color(Alloy.ink))
            }
        }
        .accessibilityHidden(true)
    }
}
