import SwiftUI
import AppKit

enum JobState: String { case waiting = "排队中", running = "进行中", stopping = "正在取消", done = "已完成", failed = "失败", cancelled = "已取消" }
struct JobSpec: Identifiable {
    let id = UUID()
    let action: BrewAction
    let title: String
    var itemID: String? { action.itemID }
}
struct Plan: Identifiable {
    let id = UUID()
    let jobs: [JobSpec]
    var title: String { jobs.count == 1 ? jobs[0].title : "更新 \(jobs.count) 个软件包" }
}
@MainActor final class Job: ObservableObject, Identifiable {
    let spec: JobSpec
    nonisolated let id: UUID
    let date = Date()
    @Published var state = JobState.waiting
    @Published var log = ""
    var active: Bool { [.running,.waiting,.stopping].contains(state) }
    init(_ spec: JobSpec) { self.spec = spec; id = spec.id }
    func append(_ message: String) {
        log.append(message)
        if log.utf8.count > 100_000 { log = "… 仅保留最近的输出 …\n" + String(log.suffix(64_000)) }
    }
}

extension BrewAction {
    var itemID: String? {
        switch self {
        case let .install(n,c),let .reinstall(n,c),let .upgrade(n,c),let .uninstall(n,c),let .pin(n,c),let .unpin(n,c),let .dryRun(n,c):
            return (c ? "c:" : "f:") + n
        default: return nil
        }
    }
    var preview: Bool {
        switch self {
        case .config,.doctor,.dryRun,.cleanupPreview,.autoremovePreview: return true
        default: return false
        }
    }
    var destructive: Bool {
        switch self {
        case .uninstall,.cleanup,.autoremove,.untap,.reinstall: return true
        default: return false
        }
    }
    var explanation: String {
        switch self {
        case .install: return "Homebrew 将下载安装软件及所需依赖。部分应用需要另购许可。安装过程可能执行发布者提供的脚本，请确认来源可信。"
        case .reinstall: return "Homebrew 将替换现有安装。请先保存工作并退出应用，必要时备份配置。"
        case .uninstall: return "将卸载 Homebrew 管理的这个软件包。请先退出应用并保存工作。不会使用 --zap 额外清除个人配置。"
        case .upgrade: return "Homebrew 将逐个更新所选软件及所需依赖。请先保存工作，退出正在使用的相关应用。"
        case .pin: return "Homebrew 更新时会跳过已锁定的版本。应用自身的更新机制不受影响。"
        case .unpin: return "解除锁定后，可通过 Homebrew 更新该软件。"
        case .update: return "联网同步 Homebrew 本身和软件目录。此操作不会批量升级已安装的软件。"
        case .cleanup: return "将删除 Homebrew 识别出的旧版本、过期下载和缓存。请先核对预览。清理时将重新计算范围，删除后无法直接恢复。"
        case .autoremove: return "将移除 Homebrew 认定不再需要的依赖，执行时会重新计算。请核对预览，确认其他项目没有直接使用这些工具。"
        case .service(_, let op): return op == "stop" ? "将停止此服务并取消登录时启动。使用它的应用可能会中断。" : "此操作可能中断当前连接，并将该服务注册为登录时启动。"
        case .tap: return "将添加第三方软件源。软件包和脚本由该仓库维护，请确认信任其作者。"
        case .untap: return "将从 Homebrew 移除此软件源，之后可能无法继续通过它安装或更新。"
        default: return "仅检查当前环境，不执行安装或删除。"
        }
    }
}

struct MessageBox: Identifiable {
    var id = UUID()
    var text: String
}
struct LoadFailure: LocalizedError {
    var message:String
    var errorDescription:String? { message }
}
private func readBrew(_ action: BrewAction) async throws -> String {
    let out = try await BrewProcess.run(action)
    guard out.success else {
        let reason = out.stderr.isEmpty ? out.stdout : out.stderr
        throw LoadFailure(message: "\(action.command)\n" + String(reason.prefix(900)))
    }
    return out.stdout
}

private struct Snapshot {
    var index: Library
    var version = ""
    var services = [BrewService]()
    var taps = [String]()
    var warnings = [String]()
    var loadedInstalled = false
    var loadedUpdates = false
    var validServices = false
    var validTaps = false
    nonisolated static func load(previous: Library) async -> Snapshot {
        var snapshot = Snapshot(index: previous)
        async let gettingVersion = readBrew(.version)
        async let gettingInstalled = readBrew(.installed)
        async let gettingTaps = readBrew(.taps)
        async let gettingServices = readBrew(.services)
        async let gettingUpdates = readBrew(.outdated)
        var cache = [BrewItem](), installed = previous.managed.compactMap { previous.byID[$0] }
        var outdated: [String:String]?
        do { cache = try Catalog.loadCached() } catch { snapshot.warnings.append(error.localizedDescription) }
        do { snapshot.version = try await gettingVersion.split(separator:"\n").first.map(String.init) ?? "" }
        catch { snapshot.warnings.append(error.localizedDescription) }
        do { installed = try await Catalog.parseInfo(gettingInstalled); snapshot.loadedInstalled = true }
        catch { snapshot.warnings.append("已安装软件读取失败。\(error.localizedDescription)") }
        do { outdated = try await Catalog.parseOutdated(gettingUpdates); snapshot.loadedUpdates = true }
        catch { snapshot.warnings.append("更新检查失败。\(error.localizedDescription)") }
        do { snapshot.services = try await Catalog.parseServices(gettingServices); snapshot.validServices = true }
        catch { snapshot.warnings.append("服务列表读取失败。\(error.localizedDescription)") }
        do { snapshot.taps = try await gettingTaps.split(whereSeparator:\.isNewline).map(String.init); snapshot.validTaps = true }
        catch { snapshot.warnings.append("软件源读取失败。\(error.localizedDescription)") }
        if cache.isEmpty, let retry = try? Catalog.loadCached(), !retry.isEmpty {
            cache = retry; snapshot.warnings.removeFirst()
        }
        if cache.isEmpty { cache = previous.byID.values.filter { !$0.managed } }
        snapshot.index = Library(cache:cache, installed:installed, outdated:outdated, chart:Chart.current())
        return snapshot
    }
}

@MainActor final class Market: ObservableObject {
    @Published var index = Library()
    @Published var version = ""
    @Published var services = [BrewService]()
    @Published var taps = [String]()
    @Published var refreshing = false
    @Published var warnings = [String]()
    @Published var updated: Date?
    @Published var validInstalled = false
    @Published var validUpdates = false
    @Published var validServices = false
    @Published var validTaps = false
    @Published var stack: [Screen] = [.shelf(.discover)]
    @Published var root = Shelf.discover
    @Published var search = ""
    @Published var matches = [String]()
    @Published var searching = false
    @Published var favorites = UserDefaults.standard.stringArray(forKey: "favorites") ?? []
    @Published var plan: Plan?
    @Published var message: MessageBox?
    @Published var jobs = [Job]()
    @Published var running: Job?
    @Published var extra = [String:BrewItem]()
    @Published var fetching = false
    @Published var chartsLoading = false
    @Published var notice: String?
    @Published var focusSearch = 0
    private var readTask: Task<Void,Never>?
    private var searchTask: Task<Void,Never>?
    private var runner: Task<Void,Never>?
    private var noticeTask: Task<Void,Never>?
    private var queuedRefresh = false
    private var activeSearch = ""
    private var origin: [Screen]?
    private var started = false
    var screen: Screen { stack.last ?? .shelf(.discover) }
    var count: Int { jobs.filter(\.active).count }
    var canBack: Bool { stack.count > 1 }
    var summaryText: String { version.isEmpty ? (refreshing ? "正在连接…" : "未连接") : version }
    func item(_ id: String) -> BrewItem? { index.byID[id] ?? extra[id] }
    func pending(_ item: BrewItem) -> Job? { jobs.first { $0.active && $0.spec.itemID == item.id } }
    func launch() { if !started { started = true; refresh() } }
    func refresh() {
        if refreshing || running != nil { queuedRefresh = true; return }
        refreshing = true
        readTask = Task {
            let result = await Snapshot.load(previous: index)
            index = result.index; version = result.version
            services = result.services; taps = result.taps
            validServices = result.validServices; validTaps = result.validTaps
            validInstalled = result.loadedInstalled; validUpdates = result.loadedUpdates
            warnings = result.warnings; updated = Date()
            if !activeSearch.isEmpty { runSearch(activeSearch) }
            refreshing = false
            if queuedRefresh { queuedRefresh = false; refresh() } else { startNext() }
        }
    }
    func syncChart() {
        guard !chartsLoading else { return }
        chartsLoading = true
        Task {
            defer { chartsLoading = false }
            do {
                _ = try await Chart.fetch()
                refresh(); toast("已获取最新排行")
            } catch { show("无法获取排行，已保留本地数据。\n\(error.localizedDescription)") }
        }
    }
    func goto(_ destination: Shelf) {
        cancelLookup()
        resetSearch()
        root = destination; stack = [.shelf(destination)]
    }
    func push(_ next: Screen) {
        if screen == next { return }
        stack.append(next)
    }
    func back() {
        guard canBack else { return }
        if screen == .find { clearSearch() } else { stack.removeLast() }
    }
    private func resetSearch() {
        activeSearch = ""; search = ""; origin = nil; matches = []
        searchTask?.cancel(); searching = false
    }
    func clearSearch() {
        if let origin { stack = origin }
        resetSearch()
    }
    func changed(_ text: String) {
        // NSTextField commits its current value again on focus loss.
        guard text != search else { return }
        search = text
        let value = String(text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(180))
        if value.isEmpty { clearSearch(); return }
        if origin == nil { origin = stack }
        stack = (origin ?? [.shelf(root)]) + [.find]
        runSearch(value)
    }
    private func runSearch(_ value: String) {
        searchTask?.cancel(); activeSearch = value; searching = true
        let data = index
        searchTask = Task {
            do { try await Task.sleep(for:.milliseconds(150)) } catch { return }
            let operation = Task.detached(priority:.userInitiated) { data.query(value) }
            let result = await withTaskCancellationHandler { await operation.value } onCancel: { operation.cancel() }
            guard !Task.isCancelled, activeSearch == value else { return }
            matches = result; searching = false
        }
    }
    func favorite(_ id: String) {
        if favorites.contains(id) { favorites.removeAll { $0 == id } }
        else { favorites.insert(id,at:0) }
        UserDefaults.standard.set(favorites,forKey:"favorites")
    }
    private var lookupTask: Task<Void,Never>?
    func cancelLookup() {
        lookupTask?.cancel()
        lookupTask = nil
        fetching = false
    }
    func lookup(token: String, isCask: Bool) {
        let target = token.trimmingCharacters(in:.whitespacesAndNewlines)
        let key = (isCask ? "c:" : "f:") + target
        if index.byID[key] != nil { push(.detail(key)); return }
        let components = target.split(separator:"/")
        if components.count == 3 {
            let tap = components.prefix(2).joined(separator:"/")
            guard taps.contains(tap) || ["homebrew/core","homebrew/cask"].contains(tap) else {
                show("请先确认来源可信，并在软件源中添加 " + tap + "。")
                return
            }
        }
        guard !fetching else { return }
        fetching = true
        let from = stack
        lookupTask = Task {
            defer { if !Task.isCancelled { fetching = false } }
            do {
                let raw = try await readBrew(.info(target,isCask))
                guard let found = try Catalog.parseInfo(raw).first(where: { $0.isCask == isCask }) else { throw LoadFailure(message:"未找到这个软件包。") }
                guard !Task.isCancelled else { return }
                extra[found.id] = found
                if stack == from { push(.detail(found.id)) }
            } catch { if !Task.isCancelled { show(error.localizedDescription) } }
        }
    }
    func details(_ item: BrewItem) async throws -> BrewItem {
        let raw = try await readBrew(.info(item.token,item.isCask))
        guard let match = try Catalog.parseInfo(raw).first(where: { $0.id == item.id }) else { throw LoadFailure(message:"Homebrew 未返回该软件的详细资料。") }
        return match
    }
    func open(_ url: URL) {
        if !NSWorkspace.shared.open(url) { show("无法打开 \(url.lastPathComponent)，请刷新后重试。") }
    }
    func show(_ text: String) { message = MessageBox(text:text) }
    func toast(_ text: String) {
        noticeTask?.cancel()
        notice = text
        noticeTask = Task {
            do { try await Task.sleep(for:.seconds(3)) } catch { return }
            notice = nil
        }
    }
    func refusal(for action: BrewAction) -> String? {
        if !validInstalled && action != .update && (!action.preview || action.itemID != nil) {
            return "无法核实本机安装状态，请先刷新。"
        }
        if let id = action.itemID {
            guard let target = item(id) else { return "软件目录已发生变化，请重新选择软件。" }
            switch action {
            case .install, .dryRun:
                if target.disabled || target.managed { return "该软件已安装或已停用，请刷新目录。" }
                if index.conflicts(target,recheckDisk:true) { return "应用程序文件夹已有同名软件，已停止操作。" }
            case .upgrade:
                if !validUpdates || !index.updates.contains(id) { return "此软件当前无法更新，请刷新目录。" }
            case .uninstall, .reinstall, .pin, .unpin:
                if index.byID[id]?.managed != true { return "当前软件不在 Homebrew 已安装列表中。" }
                if case .pin = action, target.pinned { return "当前版本已经锁定。" }
                if case .unpin = action, !target.pinned { return "当前版本未锁定。" }
                if case .reinstall = action, target.disabled { return "当前版本已停用。" }
            default: break
            }
        }
        if case let .service(s,_) = action, !validServices || !services.contains(where:{ $0.name == s }) {
            return "无法核实服务状态，请刷新后重试。"
        }
        if case let .untap(t) = action, !validTaps || !taps.contains(t) { return "未找到已添加的软件源。" }
        if case let .tap(t) = action, !validTaps || taps.contains(t) { return "此软件源已添加或暂时无法确认状态。" }
        return nil
    }
    func request(_ action: BrewAction, title: String) {
        if let error = refusal(for:action) { show(error); return }
        do { _ = try action.arguments() } catch { show(error.localizedDescription); return }
        let spec = JobSpec(action:action,title:title)
        if action.preview { enqueue([spec]) }
        else { plan = Plan(jobs:[spec]) }
    }
    func upgradeAll() {
        guard !refreshing, validInstalled, validUpdates else { toast("请等待本机状态刷新完成"); return }
        let specs = index.updates.compactMap { index.byID[$0] }.filter { pending($0) == nil }.map {
            JobSpec(action:.upgrade($0.token,$0.isCask),title:"更新 \($0.title)")
        }
        if !specs.isEmpty { plan = Plan(jobs:specs) }
    }
    func enqueue(_ specs: [JobSpec]) {
        plan = nil
        for spec in specs {
            if let error = refusal(for:spec.action) { show(error); return }
        }
        var added = false
        for spec in specs {
            guard !jobs.contains(where: { $0.active && ($0.spec.action == spec.action || (spec.itemID != nil && $0.spec.itemID == spec.itemID)) }) else { continue }
            jobs.append(Job(spec)); added = true
        }
        if !added { toast("该任务已在队列中"); return }
        goto(.tasks)
        startNext()
    }
    private func startNext() {
        guard running == nil, !refreshing, let job = jobs.first(where: { $0.state == .waiting }) else { return }
        if let reason = refusal(for:job.spec.action) {
            job.append(reason)
            job.state = .failed
            objectWillChange.send()
            Task { startNext() }
            return
        }
        job.state = .running; running = job
        runner = Task {
            do {
                let result = try await BrewProcess.run(job.spec.action) { text in
                    Task { @MainActor in if job.active { job.append(text) } }
                }
                try Task.checkCancellation()
                if job.log.isEmpty { job.append(result.stdout + result.stderr) }
                if result.success {
                    job.state = .done
                    if job.log.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                        job.append(job.spec.action.preview ? "检查完成，没有其他输出。" : "操作已完成。")
                    }
                } else {
                    job.state = .failed
                    job.append("\n命令退出码 \(result.code)")
                }
            } catch is CancellationError {
                job.state = .cancelled
                job.append("\n已取消任务。已完成的步骤不会回滚，请核对软件状态。")
            } catch {
                job.state = .failed; job.append("\n" + error.localizedDescription)
            }
            running = nil; runner = nil
            if !job.spec.action.preview || queuedRefresh { queuedRefresh = false; refresh() }
            else { startNext() }
            if screen != .shelf(.tasks) { toast("\(job.spec.title) · \(job.state.rawValue)") }
        }
    }
    func cancel(_ job: Job) {
        if job.id == running?.id { job.state = .stopping; runner?.cancel() }
        else if job.state == .waiting { job.state = .cancelled; objectWillChange.send() }
    }
    func clearFinished() { jobs.removeAll { !$0.active } }
}

@MainActor
func copyString(_ value: String) {
    let paste = NSPasteboard.general
    paste.clearContents()
    paste.setString(value,forType:.string)
}
