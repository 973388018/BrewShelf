import SwiftUI

struct ToolsView: View {
    @EnvironmentObject var market: Market

    private enum SectionName: String, CaseIterable {
        case maintenance = "维护", services = "服务", taps = "软件源"
    }

    @SceneStorage("tools.section") private var section = SectionName.maintenance
    @State private var tap = ""
    @State private var token = ""
    @State private var isCask = false
    @State private var tapError: String?
    @State private var tokenError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("工具类别", selection: $section) {
                    ForEach(SectionName.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 270)
                Spacer()
                Text(summary).font(.callout).foregroundStyle(Color.faded).lineLimit(1)
            }
            .padding(.horizontal, 30)
            .padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch section {
                    case .maintenance: maintenance
                    case .services: services
                    case .taps: sources
                    }
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 20)
            }
            .id(section)
        }
        .onChange(of: section) { previous, _ in
            if previous == .taps { market.cancelLookup() }
        }
        .onDisappear { market.cancelLookup() }
    }

    private var summary: String {
        if market.refreshing { return "正在刷新…" }
        switch section {
        case .maintenance: return market.summaryText
        case .services: return market.validServices ? "共 \(market.services.count) 项服务" : ""
        case .taps: return market.validTaps ? "已添加 \(market.taps.count) 个软件源" : ""
        }
    }

    @ViewBuilder private var maintenance: some View {
        group("Homebrew 环境") {
            tool("环境信息", symbol: "info.circle", detail: "查看安装路径、系统版本和编译工具配置。", button: "查看", action: .config)
            Divider()
            tool("运行诊断", symbol: "stethoscope", detail: "检查常见的配置问题，在任务中心查看诊断建议。", button: "诊断", action: .doctor)
            Divider()
            tool("同步目录", symbol: "arrow.triangle.2.circlepath", detail: "更新 Homebrew 和软件目录，已安装的软件保持当前版本。", button: "同步", action: .update)
        }
        group("释放空间") {
            tool("清理旧版本和缓存", symbol: "trash", detail: "列出过期的下载缓存和可清理的旧版本。", button: "预览", action: .cleanupPreview)
            Divider()
            tool("移除未使用的依赖", symbol: "shippingbox", detail: "列出曾作为依赖安装、目前已无其他软件需要的工具。", button: "预览", action: .autoremovePreview)
        }
        Text("预览不会删除文件。请在任务中心核对清单，再决定是否执行。")
            .font(.callout).foregroundStyle(.secondary)
    }

    private func tool(_ name: String, symbol: String, detail: String, button: String, action: BrewAction) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Color.brand)
                .frame(width: 34, height: 34)
                .background(Color.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                let preview = action == .cleanupPreview || action == .autoremovePreview
                market.request(action, title: preview ? "预览\(name)" : name)
            } label: {
                Text(button).frame(minWidth: 48)
            }
            .accessibilityLabel("\(name)，\(button)")
            .help(action.command)
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private var services: some View {
        group("后台服务") {
            if !market.validServices || market.services.isEmpty {
                empty("暂无 Homebrew 服务", symbol: "server.rack", valid: market.validServices, list: "服务列表")
            } else {
                ForEach(market.services) { service in
                    if service.id != market.services.first?.id { Divider() }
                    serviceRow(service)
                }
            }
        }
        Text("启动或重启会将服务设为登录时自动启动。停止服务会同时取消自动启动。")
            .font(.callout).foregroundStyle(.secondary)
    }

    private func serviceRow(_ service: BrewService) -> some View {
        let status = service.status.lowercased()
        let state: (String, Color) = switch status {
        case "started": ("运行中", .brand)
        case "stopped": ("已停止", .secondary)
        case "none": ("未启动", .secondary)
        case "scheduled": ("已计划", .blue)
        case "error": ("运行出错", .red)
        case "unknown", "": ("状态未知", .secondary)
        default: (service.status, .secondary)
        }
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(service.name).font(.headline).textSelection(.enabled)
                HStack(spacing: 12) {
                    Text(state.0).foregroundStyle(state.1).help(service.status)
                    Text(service.user.isEmpty ? "未指定用户" : "用户 \(service.user)")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
                if !service.file.isEmpty {
                    Text(service.file).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(service.file)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                serviceButton("启动", operation: "start", service: service).disabled(status == "started")
                serviceButton("停止", operation: "stop", service: service).disabled(status == "none")
                serviceButton("重启", operation: "restart", service: service)
            }
            .fixedSize()
            .disabled(market.refreshing)
        }
        .padding(.vertical, 14)
    }

    private func serviceButton(_ label: String, operation: String, service: BrewService) -> some View {
        let action = BrewAction.service(service.name, operation)
        let title = "\(label) \(service.name)"
        return Button(label) { market.request(action, title: title) }
            .accessibilityLabel(title)
            .help(action.command)
    }

    @ViewBuilder private var sources: some View {
        Label("第三方软件源可能运行其维护者提供的代码。添加软件源或查询软件前，请先核实来源。", systemImage: "exclamationmark.shield")
            .font(.callout).foregroundStyle(.secondary)
        group("按全名查看软件") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    TextField("作者/仓库/软件名", text: $token)
                        .onSubmit(lookup)
                        .onChange(of: token) { tokenError = nil }
                    Picker("软件类型", selection: $isCask) {
                        Text("命令行 (Formula)").tag(false)
                        Text("应用 (Cask)").tag(true)
                    }
                    .labelsHidden().fixedSize()
                    Button(market.fetching ? "查询中…" : "查看详情", action: lookup)
                        .disabled(packageName.isEmpty || !canUseTaps)
                }
                .disabled(market.fetching)
                if let tokenError {
                    Text(tokenError).foregroundStyle(.red)
                } else {
                    Text("请先添加第三方软件源，再输入软件全名。打开详情后可选择安装。").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 14)
        }
        group("软件源 (Tap)") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    TextField("作者/仓库", text: $tap)
                        .onSubmit(addTap)
                        .onChange(of: tap) { tapError = nil }
                        .onChange(of: market.taps) { tapError = nil }
                    Button("添加软件源", action: addTap)
                        .disabled(tapName.isEmpty || !canUseTaps)
                }
                if let tapError { Text(tapError).foregroundStyle(.red) }
            }
            .padding(.vertical, 14)
            Divider()
            if !market.validTaps || market.taps.isEmpty {
                empty("暂无已添加的软件源", symbol: "tray", valid: market.validTaps, list: "软件源")
            } else {
                ForEach(market.taps, id: \.self) { source in
                    if source != market.taps.first { Divider() }
                    HStack(spacing: 12) {
                        Image(systemName: "shippingbox").foregroundStyle(Color.brand)
                        Text(source).textSelection(.enabled)
                        Spacer()
                        Button("移除", role: .destructive) {
                            market.request(.untap(source), title: "移除软件源 \(source)")
                        }
                        .accessibilityLabel("移除软件源 \(source)")
                        .disabled(!canUseTaps)
                    }
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private var tapName: String { tap.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var packageName: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canUseTaps: Bool { market.validTaps && !market.refreshing && !market.fetching }

    private func addTap() {
        guard !tapName.isEmpty, canUseTaps else { return }
        let action = BrewAction.tap(tapName)
        do {
            _ = try action.arguments()
            guard !market.taps.contains(where: { $0.caseInsensitiveCompare(tapName) == .orderedSame }) else {
                tapError = "已添加此软件源。"
                return
            }
            market.request(action, title: "添加软件源 \(tapName)")
        } catch { tapError = error.localizedDescription }
    }

    private func lookup() {
        guard !packageName.isEmpty, canUseTaps else { return }
        do {
            _ = try BrewAction.info(packageName, isCask).arguments()
            market.lookup(token: packageName, isCask: isCask)
        } catch { tokenError = error.localizedDescription }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0, content: content)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.018), in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line).allowsHitTesting(false) }
        }
    }

    private func empty(_ title: String, symbol: String, valid: Bool, list: String) -> some View {
        HStack(spacing: 12) {
            if market.refreshing {
                Text("正在读取\(list)…")
            } else if valid {
                Label(title, systemImage: symbol)
            } else {
                Label("\(list)读取失败", systemImage: "exclamationmark.circle")
                Button("重试") { market.refresh() }.disabled(market.running != nil)
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 38)
    }
}
