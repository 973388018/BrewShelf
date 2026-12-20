import Foundation

enum Shelf: String, CaseIterable, Identifiable, Hashable {
    case discover = "探索", charts = "排行榜", categories = "应用分类", apps = "全部应用", cli = "命令行工具"
    case favorites = "我的收藏", installed = "已安装", updates = "更新", tasks = "任务中心", tools = "管理工具"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .discover: return "safari"
        case .charts: return "chart.bar.xaxis"
        case .categories: return "square.grid.2x2"
        case .apps: return "square.stack.3d.up"
        case .cli: return "terminal"
        case .favorites: return "heart"
        case .installed: return "shippingbox"
        case .updates: return "arrow.triangle.2.circlepath"
        case .tasks: return "arrow.down.circle"
        case .tools: return "wrench.and.screwdriver"
        }
    }
}

enum Screen: Hashable {
    case shelf(Shelf), genre(Genre), featured, editors, detail(String), find
    var title: String {
        switch self {
        case let .shelf(s): return s.rawValue
        case let .genre(g): return g.name
        case .featured: return "让 Mac 更顺手"
        case .editors: return "编辑精选"
        case .find: return "搜索结果"
        case .detail: return "软件详情"
        }
    }
}

enum Scope: String, CaseIterable, Identifiable {
    case all = "全部", apps = "应用", cli = "命令行", managed = "Homebrew", local = "本机已有", mac = "Mac 应用", fonts = "字体", other = "其他安装包"
    var id: String { rawValue }
}
enum Ordering: String, CaseIterable, Identifiable {
    case pick = "默认排序", name = "名称 A–Z", reverse = "名称 Z–A"
    var id: String { rawValue }
}

struct SearchRecord: Sendable {
    let id: String, token: String, name: String, tags: String, body: String, group: String
    init(_ item: BrewItem) {
        id = item.id; token = item.token; name = item.title.lowercased()
        tags = ([item.name, Editorial.keywords[item.token] ?? ""] + item.aliases).joined(separator:" ").lowercased()
        body = (item.summary + " " + item.desc).lowercased()
        let genre = item.category
        group = (genre.name + " " + genre.keywords).lowercased()
    }
    func score(_ q: String) -> Int? {
        if token == q || name == q { return 0 }
        if name.hasPrefix(q) || token.hasPrefix(q) { return 1 }
        if name.contains(q) || token.contains(q) || tags.contains(q) { return 2 }
        if body.contains(q) { return 3 }
        if group.contains(q) { return 4 }
        return nil
    }
}

struct Library: Sendable {
    let key = UUID()
    private(set) var byID = [String:BrewItem]()
    private(set) var apps = [String](), cli = [String](), managed = [String](), local = [String](), updates = [String]()
    private(set) var groups = [String:[String]](), localPath = [String:URL]()
    static let applicationDirectories = [URL(fileURLWithPath:"/Applications"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    private var appNames = Set<String>()
    private(set) var occupied = Set<String>()
    func conflicts(_ item: BrewItem, recheckDisk: Bool = false) -> Bool {
        guard item.isCask else { return false }
        if occupied.contains(item.id) || item.apps.contains(where: { appNames.contains($0.lowercased()) }) { return true }
        guard recheckDisk else { return false }
        return item.apps.contains { name in
            guard name.lowercased().hasSuffix(".app"), !name.contains("/") else { return false }
            return Self.applicationDirectories.contains { FileManager.default.fileExists(atPath:$0.appendingPathComponent(name).path) }
        }
    }
    private(set) var ranks = [String](), counts = [String:Int]()
    private(set) var chart = Chart.bundled
    private var records = [SearchRecord]()
    private var alpha = [String:Int]()
    init() {}
    init(cache: [BrewItem], installed: [BrewItem], outdated: [String:String]?, chart: Chart,
         directories: [URL] = Library.applicationDirectories) {
        self.chart = chart
        for entry in chart.items where counts["c:" + entry.token] == nil { counts["c:" + entry.token] = entry.count }
        for item in cache { byID[item.id] = item }
        for var item in installed {
            if let base = byID[item.id] {
                if item.apps.isEmpty { item.apps = base.apps }
                item.aliases += base.aliases
                if item.version.isEmpty { item.version = base.version }
            }
            if let outdated {
                let shortID = (item.isCask ? "c:" : "f:") + (item.token.split(separator:"/").last.map(String.init) ?? item.token)
                let newest = outdated[item.id] ?? outdated[shortID]
                item.outdated = newest != nil
                if let newest, !newest.isEmpty { item.version = newest }
            }
            byID[item.id] = item
        }
        var sorted: [(String, String)] = byID.values.map { ($0.id, $0.title.lowercased()) }
        sorted.sort { a,b in
            if a.1 == b.1 { return a.0 < b.0 }
            return a.1 < b.1
        }
        var paths = [String:URL]()
        for directory in directories {
            for app in (try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? [] where app.pathExtension == "app" {
                let key = app.lastPathComponent.lowercased()
                if paths[key] == nil { paths[key] = app }
            }
        }
        appNames = Set(paths.keys)
        var localCandidates = [URL:String]()
        for (index,pair) in sorted.enumerated() {
            let id = pair.0
            guard let item = byID[id] else { continue }
            alpha[id] = index
            if item.managed { managed.append(id) }
            if item.canUpgrade { updates.append(id) }
            if item.isCask, let path = item.apps.compactMap({ paths[$0.lowercased()] }).first {
                // A stable and a beta cask can share a filename. Only the preferred match is shown.
                occupied.insert(id)
                let old = localCandidates[path].flatMap { byID[$0] }
                if old == nil || (item.managed && old?.managed == false) ||
                    (item.managed == old?.managed && !item.token.contains("@") && (old?.token.contains("@") == true || (counts[id] ?? 0) > (counts[old?.id ?? ""] ?? 0))) {
                    localCandidates[path] = id
                }
            }
        }
        for (path,id) in localCandidates { localPath[id] = path }
        var seen = Set<String>()
        let cliPriority = Editorial.cli.map { "f:" + $0 }
        let preferred = chart.items.map { "c:" + $0.token } + (Editorial.editors + Editorial.featured).map { "c:" + $0 } + cliPriority
        for id in preferred + sorted.map({ $0.0 }) where seen.insert(id).inserted {
            guard let item = byID[id] else { continue }
            if localPath[id] != nil && !item.managed { local.append(id) }
            guard !item.disabled || item.managed else { continue }
            if item.isCask {
                apps.append(id)
                if counts[id] != nil && !item.disabled && !item.apps.isEmpty { ranks.append(id) }
            } else { cli.append(id) }
            groups[item.category.id,default:[]].append(id)
            records.append(SearchRecord(item))
        }
        // Place bundles first. CLI-only casks, plugins and fonts remain available via filters.
        let bundles = Set(apps.filter { byID[$0]?.apps.isEmpty == false })
        apps = apps.filter { bundles.contains($0) } + apps.filter { !bundles.contains($0) }
        for key in Array(groups.keys) where key != "formula" && key != "font" {
            let rows = groups[key,default:[]]
            groups[key] = rows.filter { bundles.contains($0) } + rows.filter { !bundles.contains($0) }
        }
    }
    func select(_ list: [String]) -> [String] {
        list.map { "c:" + $0 }.filter { byID[$0]?.disabled == false }
    }
    func query(_ query: String) -> [String] {
        let words = query.lowercased().split(whereSeparator:\.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        var buckets = [[String]](repeating: [], count:5)
        for (i,record) in records.enumerated() {
            if i % 128 == 0 && Task.isCancelled { return [] }
            var rank = 0
            for word in words {
                guard let score = record.score(word) else { rank = 5; break }
                rank = max(rank,score)
            }
            if rank < 5 { buckets[rank].append(record.id) }
        }
        return buckets.flatMap { $0 }
    }
    func filter(_ list: [String], scope: Scope, sort: Ordering) -> [String] {
        let filtered = list.filter { id in
            switch scope {
            case .all: return byID[id] != nil
            case .apps: return byID[id]?.isCask == true
            case .cli: return byID[id]?.isCask == false
            case .mac: return byID[id]?.apps.isEmpty == false
            case .fonts: return id.hasPrefix("c:font-")
            case .other: return byID[id]?.apps.isEmpty == true && !id.hasPrefix("c:font-")
            case .managed: return byID[id]?.managed == true
            case .local: return localPath[id] != nil && byID[id]?.managed == false
            }
        }
        if sort == .pick { return filtered }
        return filtered.sorted {
            let left = alpha[$0] ?? 0, right = alpha[$1] ?? 0
            return sort == .reverse ? left > right : left < right
        }
    }
}
