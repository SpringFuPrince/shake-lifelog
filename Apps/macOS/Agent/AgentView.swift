import SwiftUI
import ServiceManagement
import ShakeCore
import ShakeUI

struct AgentView: View {
    @ObservedObject var store: ShakeStore
    @ObservedObject var server: MCPServer
    @State private var error: String?
    @State private var login = SMAppService.mainApp.status == .enabled

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Agent").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Label("本机 MCP", systemImage: "terminal").font(.headline)
                        Spacer()
                        Text(server.status.label).font(.subheadline).foregroundStyle(Alloy.muted)
                    }
                    if case .failed(let reason) = server.status {
                        Text(reason).font(.subheadline).foregroundStyle(Alloy.muted)
                    }
                    Text(MCPServer.endpoint)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .relief(.rect(cornerRadius: 11), inset: true, depth: 2.5)
                    HStack {
                        ReliefActionButton(server.status == .running ? "停止服务" : "启动服务",
                                           symbol: server.status == .running ? "stop" : "play",
                                           busy: server.status == .starting) {
                            if server.status == .running { server.stop() } else { server.start() }
                        }
                        ReliefActionButton("复制端点", symbol: "document.on.document") { copy(MCPServer.endpoint) }
                    }
                    Divider()
                    Toggle("登录时启动拾刻", isOn: $login).onChange(of: login) { _, enabled in
                        perform {
                            if enabled, SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
                            if !enabled, SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
                        }
                    }
                }
                .padding(17)
                .relief(.rect(cornerRadius: 22), depth: 4)

                VStack(alignment: .leading, spacing: 11) {
                    Text("Codex 接入").font(.headline)
                    Text("服务开启后，同一台 Mac 上的 Agent 可只读查询记录和照片。")
                        .font(.subheadline).foregroundStyle(Alloy.muted)
                    Text("codex mcp add shake --url " + MCPServer.endpoint)
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    ReliefActionButton("安装或更新 shake-life-log Skill") { perform { try installSkill() } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(17)
                .relief(.rect(cornerRadius: 22), depth: 4)

                NavigationLink {
                    AgentAccessLogView(repository: store.repository, server: server)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(Alloy.muted).accessibilityHidden(true)
                        Text("访问日志").font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .foregroundStyle(Alloy.muted).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 17)
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                    .relief(.rect(cornerRadius: 18), depth: 3)
                }
                .buttonStyle(KeyPress())
                .accessibilityIdentifier("agent.accessLogs")
            }
            .frame(maxWidth: 660)
            .padding(25)
            .frame(maxWidth: .infinity)
        }
        .background(Alloy.canvas)
        .alert("Agent", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() }
        catch { self.error = error.localizedDescription }
    }

    private func installSkill() throws {
        guard let source = Bundle.main.url(forResource: "shake-life-log", withExtension: nil) else {
            throw ShakeError.server("应用中没有找到 Skill 文件")
        }
        let skills = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agents/skills", isDirectory: true)
        let destination = skills.appendingPathComponent("shake-life-log", isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: skills, withIntermediateDirectories: true)
        if files.fileExists(atPath: destination.path) {
            let staging = skills.appendingPathComponent(".shake-update-" + UUID().uuidString, isDirectory: true)
            defer { try? files.removeItem(at: staging) }
            try files.copyItem(at: source, to: staging)
            _ = try files.replaceItemAt(destination, withItemAt: staging)
        } else {
            try files.copyItem(at: source, to: destination)
        }
    }
}

private struct AgentAccessLogView: View {
    let repository: RecordRepository
    @ObservedObject var server: MCPServer
    @State private var logs: Result<[AccessLog], Error>?

    var body: some View {
        ReliefSettingsPage("访问日志") {
            if let logs {
                switch logs {
                case .success(let entries):
                    if entries.isEmpty {
                        ReliefSettingsGroup {
                            Text("暂无工具调用").foregroundStyle(Alloy.muted)
                        }
                    } else {
                        logGroups(entries)
                    }
                case .failure(let error):
                    ReliefSettingsGroup {
                        Text("无法读取访问日志").font(.headline)
                        Text(error.localizedDescription).foregroundStyle(Alloy.muted)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: server.logRevision) {
            logs = Result { try repository.accessLogs(limit: 30) }
        }
    }

    private func logGroups(_ entries: [AccessLog]) -> some View {
        let calendar = Calendar.autoupdatingCurrent
        let newestFirst = entries.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
        let groups = Dictionary(grouping: newestFirst) { calendar.startOfDay(for: $0.createdAt) }

        return ForEach(groups.keys.sorted(by: >), id: \.self) { day in
            let dailyLogs = groups[day, default: []]
            VStack(alignment: .leading, spacing: 7) {
                Text(dayTitle(day, calendar: calendar))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Alloy.muted)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, 2)
                VStack(spacing: 0) {
                    ForEach(dailyLogs) { log in
                        if log.id != dailyLogs.first?.id { Divider() }
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(log.createdAt.formatted(ShakeTheme.clock(in: calendar.timeZone)))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Alloy.muted)
                            Text(log.toolName).font(.system(.subheadline, design: .monospaced))
                            Spacer(minLength: 10)
                            Text("\(log.resultCount) 条").font(.caption.monospacedDigit()).foregroundStyle(Alloy.muted)
                        }
                        .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
                .relief(.rect(cornerRadius: 16), depth: 2.5)
            }
        }
    }

    private func dayTitle(_ day: Date, calendar: Calendar) -> String {
        if calendar.isDateInToday(day) { return "今天" }
        if calendar.isDateInYesterday(day) { return "昨天" }
        return day.formatted(Date.FormatStyle(locale: ShakeTheme.locale, timeZone: calendar.timeZone).year().month(.wide).day())
    }
}
