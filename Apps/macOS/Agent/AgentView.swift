import SwiftUI
import ServiceManagement
import ShakeCore
import ShakeUI

struct AgentView: View {
    @ObservedObject var store: ShakeStore
    @ObservedObject var server: MCPServer
    @State private var logs: [AccessLog] = []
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
                        Button(server.status == .running ? "停止服务" : "启动服务") {
                            if server.status == .running { server.stop() } else { server.start() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(server.status == .starting)
                        Button("复制端点") { copy(MCPServer.endpoint) }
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
                    Button("安装或更新 shake-life-log Skill") { perform { try installSkill() } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(17)
                .relief(.rect(cornerRadius: 22), depth: 4)

                VStack(alignment: .leading, spacing: 11) {
                    Text("访问日志").font(.headline)
                    if logs.isEmpty { Text("暂无工具调用").foregroundStyle(Alloy.muted) }
                    ForEach(logs) { log in
                        Divider()
                        LabeledContent(log.toolName) {
                            Text("\(log.resultCount) 条 · \(log.createdAt.formatted(ShakeTheme.dateTime()))")
                                .foregroundStyle(Alloy.muted)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(17)
                .relief(.rect(cornerRadius: 22), depth: 4)
            }
            .frame(maxWidth: 660)
            .padding(25)
            .frame(maxWidth: .infinity)
        }
        .background(Alloy.canvas)
        .onAppear(perform: refresh)
        .onChange(of: server.logRevision) { _, _ in refresh() }
        .alert("Agent", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func refresh() {
        do {
            logs = try store.repository.accessLogs(limit: 30)
        } catch { self.error = error.localizedDescription }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action(); refresh() }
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
