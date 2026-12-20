import Foundation

enum Asset {
    static let root: URL = {
        if let bundle = Bundle.main.resourceURL, FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Hero.png").path) {
            return bundle
        }
        #if DEBUG
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        #else
        return Bundle.main.resourceURL ?? Bundle.main.bundleURL
        #endif
    }()
    static func file(_ name: String) -> URL { root.appendingPathComponent(name) }
    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: file(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

struct Genre: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let symbol: String
    let color: UInt32
    let keywords: String
    init(_ id: String, _ name: String, _ symbol: String, _ color: UInt32, _ keywords: String = "") {
        self.id = id; self.name = name; self.symbol = symbol; self.color = color; self.keywords = keywords
    }
    static let all: [Genre] = [
        Genre("productivity","效率提升","bolt.fill",0xED8C24,"生产力 工作 笔记 待办"),
        Genre("designGraphics","设计与图像","paintpalette.fill",0xAF68D9,"图片 绘画 修图 摄影"),
        Genre("developerTools","开发工具","chevron.left.forwardslash.chevron.right",0x327DEE,"代码 编程 软件开发"),
        Genre("videoMedia","视频与播放","play.rectangle.fill",0xF05D69,"视频播放器 影音 影视 剪辑"),
        Genre("audioMusic","音乐与音频","music.note",0xDE5487,"音乐播放器 声音"),
        Genre("communication","社交通讯","bubble.left.and.bubble.right.fill",0x21AE85,"聊天 通信 会议 消息"),
        Genre("browsers","浏览器","safari.fill",0x418BD8,"网页 上网 网络 browser"),
        Genre("officeTools","办公与文档","doc.text.fill",0x3488AA,"办公 文档 写作 表格"),
        Genre("utilities","实用工具","wrench.and.screwdriver.fill",0x687590,"系统工具 管理"),
        Genre("menuBar","菜单栏","menubar.rectangle",0x478C81,"状态栏"),
        Genre("cloudStorage","云端存储","cloud.fill",0x46A1DE,"网盘 云盘 同步 备份"),
        Genre("securityPrivacy","安全与隐私","lock.shield.fill",0x585AC7,"密码 安全 加密"),
        Genre("scienceEducation","科学与教育","graduationcap.fill",0xCD7C45,"学习 阅读 科研"),
        Genre("games","游戏","gamecontroller.fill",0x845CD4,"游戏 娱乐"),
        Genre("screensaverWallpaper","桌面美化","photo.fill",0x169B83,"壁纸 屏保"),
        Genre("financeCrypto","财务与金融","chart.line.uptrend.xyaxis",0x317CB7,"财务 金融"),
        Genre("font","字体","textformat",0xA4634F,"字体 字库"),
        Genre("other","其他应用","square.grid.2x2.fill",0x717D91),
        Genre("formula","命令行工具","terminal.fill",0x465571,"终端 开发 命令行 cli")
    ]
    static let lookup = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static let mapping = Asset.read([String:String].self, "Categories.json") ?? [:]
    static func forItem(_ item: BrewItem) -> Genre {
        if !item.isCask { return all.last! }
        if item.token.hasPrefix("font-") { return lookup["font"]! }
        if let id = mapping[item.token], let genre = lookup[id] { return genre }
        let text = item.desc.lowercased()
        for (id, terms) in fallbacks where terms.contains(where: { text.contains($0) }) { return lookup[id]! }
        return lookup["other"]!
    }
    private static let fallbacks: [(String, [String])] = [
        ("browsers",["web browser"]), ("menuBar",["menu bar","menubar"]),
        ("audioMusic",["audio","music","sound ","synthesizer"]), ("videoMedia",["media player","video","streaming"]),
        ("designGraphics",["design","photo","drawing","image ","illustration"]),
        ("developerTools",["developer","programming","debugger","software development","code editor","database","terminal","client for git","sdk "]),
        ("communication",["chat","messaging","conferencing","e-mail","email "]),
        ("securityPrivacy",["privacy","password","security","authenticator"]),
        ("games",[" gaming"," game"]), ("officeTools",["office","document","spreadsheet","pdf "]),
        ("productivity",["productivity","notes","note-taking","writing","tasks","calendar","clipboard","time tracking","launcher"]),
        ("utilities",["tool","utility","monitor","manager","file ","macos","control"])
    ]
}

struct Chart: Codable, Sendable {
    struct Entry: Codable, Sendable { let token: String; let count: Int }
    let start: String
    let end: String
    let items: [Entry]
    static let bundled = Asset.read(Chart.self, "Top.json") ?? Chart(start: "", end: "", items: [])
    static let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "io.github.973388018.BrewShelf").appendingPathComponent("Top.json")
    static func current() -> Chart {
        if let data = try? Data(contentsOf: file), let fresh = try? JSONDecoder().decode(Chart.self, from: data),
           fresh.end > bundled.end, !fresh.items.isEmpty { return fresh }
        return bundled
    }
    static func fetch() async throws -> Chart {
        let url = URL(string:"https://formulae.brew.sh/api/analytics/cask-install/30d.json")!
        let (data,response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 30))
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 20_000_000,
              let raw = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let items = raw["items"] as? [[String:Any]],
              let start = raw["start_date"] as? String, let end = raw["end_date"] as? String else { throw URLError(.cannotParseResponse) }
        let rows = items.prefix(300).compactMap { row -> Entry? in
            guard let token = row["cask"] as? String, let n = row["count"],
                  let count = Int(String(describing:n).replacingOccurrences(of:",",with:"")) else { return nil }
            return Entry(token:token,count:count)
        }
        guard !rows.isEmpty else { throw URLError(.cannotParseResponse) }
        let result = Chart(start:start,end:end,items:rows)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories:true)
        try JSONEncoder().encode(result).write(to:file, options:.atomic)
        return result
    }
}

enum Editorial {
    static let featured = ["raycast","rectangle","localsend","maccy","stats","shottr","alt-tab","hiddenbar","monitorcontrol","keepingyouawake","keka","pearcleaner","appcleaner","betterdisplay","scroll-reverser","snipaste","alfred","rustdesk"]
    static let editors = ["iina","obsidian","visual-studio-code","localsend","figma","rectangle","raycast","stats","notion","iterm2","obs","firefox","maccy","blender","orbstack","steam","telegram","calibre","typora","vlc","handbrake-app","postman","imageoptim","bitwarden"]
    static let cli = ["git","ffmpeg","wget","node","python","gh","uv","go","jq","ripgrep","tree","cmake","rust","neovim","tmux","docker","redis","python@3.14","pipx","htop","fzf","bat"]
    static let names = ["wechatwork":"企业微信","wechatwebdevtools":"微信开发者工具","wetype":"微信输入法","wechat":"微信","qq":"QQ","neteasemusic":"网易云音乐","qqmusic":"QQ 音乐","baidunetdisk":"百度网盘","feishu":"飞书","tencent-meeting":"腾讯会议","dingtalk":"钉钉","wecom":"企业微信","visual-studio-code":"Visual Studio Code","google-chrome":"Google Chrome","obs":"OBS Studio","brave-browser":"Brave","zoom":"Zoom","github":"GitHub Desktop","chatgpt":"ChatGPT","docker-desktop":"Docker Desktop","alt-tab":"AltTab","microsoft-edge":"Microsoft Edge","the-unarchiver":"The Unarchiver","tencent-lemon":"腾讯柠檬","wailbrew":"WailBrew","bilibili":"哔哩哔哩"]
    static let copy: [String:String] = [
        "iina":"为 Mac 设计的影音播放器","obsidian":"用双向链接整理笔记","visual-studio-code":"轻量、可扩展的代码编辑器","localsend":"在局域网内跨设备传文件","figma":"界面设计与团队协作","rectangle":"用快捷键排列窗口",
        "raycast":"快捷启动与自动化操作","stats":"在菜单栏查看系统状态","notion":"笔记、文档与项目管理","iterm2":"可定制的终端模拟器","obs":"录屏与直播推流","firefox":"注重隐私的火狐浏览器","maccy":"随手找回剪贴板记录","blender":"三维建模、动画与渲染","orbstack":"运行容器和 Linux 虚拟机","steam":"游戏商店与玩家社区","telegram":"跨平台即时通讯","calibre":"管理与转换电子书","typora":"所见即所得的 Markdown 编辑器","vlc":"多格式视频播放器","handbrake-app":"开源视频转码工具","postman":"开发与调试 API","imageoptim":"压缩图片并移除冗余信息","bitwarden":"跨设备管理密码",
        "shottr":"截图、标注与测量","alt-tab":"通过窗口预览切换应用","hiddenbar":"收起不常用的菜单栏图标","monitorcontrol":"调节外接显示器亮度","keepingyouawake":"让 Mac 暂时保持唤醒","keka":"压缩与解压文件","pearcleaner":"清理应用与残留文件","appcleaner":"卸载应用及关联文件","betterdisplay":"管理外接显示器与分辨率","scroll-reverser":"分别设定鼠标和触控板滚动方向","snipaste":"截图、标注和贴图","alfred":"快速搜索与工作流自动化","rustdesk":"远程桌面与设备协助",
        "google-chrome":"Google 的跨平台网页浏览器","wechatwork":"企业聊天与协同办公","wechatwebdevtools":"公众号与小程序开发调试","wetype":"微信键盘输入法","wechat":"聊天、语音与视频通话","qq":"腾讯即时通讯工具","neteasemusic":"发现音乐与个性歌单","qqmusic":"在线听歌与音乐收藏","zoom":"视频会议与屏幕共享","docker-desktop":"本地容器开发环境","github":"图形化管理 Git 仓库","wailbrew":"管理 Homebrew 软件包","brave-browser":"内置内容拦截的浏览器","spotify":"音乐与播客","discord":"社群聊天与语音频道","chatgpt":"与 AI 对话、写作和编程","claude":"AI 对话与文档助手","cursor":"内置 AI 助手的代码编辑器","zed":"支持多人协作的代码编辑器","wezterm":"跨平台终端模拟器","warp":"智能终端与开发工具","sublime-text":"快速编辑代码与文本","coteditor":"轻量纯文本编辑器","the-unarchiver":"解压常用归档格式","android-studio":"Android 应用开发环境","libreoffice":"开源办公套件","keepassxc":"离线密码管理器","signal":"私密即时通讯","qbittorrent":"开源 BT 下载工具","transmission":"轻量 BT 下载工具","slack":"团队沟通与协作","microsoft-edge":"微软网页浏览器","thunderbird":"邮件、日历与通讯录","1password":"管理登录信息与密码","tailscale":"连接各处设备的虚拟网络","ghostty":"高性能终端模拟器","font-jetbrains-mono-nerd-font":"带图标的等宽编程字体","feishu":"飞书团队办公与协作","baidunetdisk":"百度云存储与文件同步","tencent-meeting":"在线视频会议","dingtalk":"企业沟通与协作","wecom":"企业微信办公与通讯","bilibili":"视频与弹幕社区"
    ]
    static let cliCopy = ["git":"分布式版本控制","ffmpeg":"音视频转码与处理","wget":"从网络下载文件","node":"运行 JavaScript 程序","python":"Python 解释器","gh":"GitHub 命令行客户端","uv":"Python 包与环境管理","go":"Go 编程语言","jq":"处理与查询 JSON","ripgrep":"快速全文搜索","tree":"显示目录树","cmake":"跨平台构建工具","rust":"Rust 编程语言","neovim":"可扩展的终端编辑器","tmux":"终端会话管理","docker":"容器命令行客户端","redis":"内存数据库","pipx":"隔离安装 Python 工具","htop":"交互式进程查看器","fzf":"模糊搜索工具","bat":"带语法高亮的文件查看器"]
    static let keywords = ["wechat":"微信 weixin wechat","iina":"视频 播放 电影 音乐 本地","visual-studio-code":"vscode vscode编辑器 微软","google-chrome":"chrome 谷歌 谷歌浏览器","neteasemusic":"网易云音乐 wangyiyun","bilibili":"b站 哔哩哔哩","localsend":"投送 隔空传送 传输 文件共享","rectangle":"分屏 窗口管理","obsidian":"黑曜石 知识库 markdown","chatgpt":"人工智能 openai","claude":"人工智能 anthropic","raycast":"搜索 启动器 效率","maccy":"复制 粘贴 剪切板","stats":"内存 cpu 监控 网速","obs":"屏幕录制","blender":"建模 三维 3d 搅拌机","steam":"游戏平台","ffmpeg":"视频 压缩 转码","notion":"知识库 文档","github":"仓库 版本控制","telegram":"电报","feishu":"飞书","dingtalk":"钉钉","alacritty":"终端"]
}

extension BrewItem {
    var title: String {
        if !isCask { return name.isEmpty ? token : name }
        return Editorial.names[token] ?? (name.isEmpty ? token : name)
    }
    var summary: String {
        (isCask ? Editorial.copy[token] : Editorial.cliCopy[token]) ?? (desc.isEmpty ? token : desc)
    }
    var shortVersion: String { version.split(separator:",").first.map(String.init) ?? version }
    var managed: Bool { installed != nil }
    var category: Genre { Genre.forItem(self) }
    var canUpgrade: Bool { managed && outdated && !pinned && !disabled }
    var sourceName: String { tap.isEmpty ? (isCask ? "homebrew/cask" : "homebrew/core") : tap }
    var web: URL? {
        guard let url = URL(string:homepage), let scheme = url.scheme, ["https","http"].contains(scheme.lowercased()), url.host != nil else { return nil }
        return url
    }
}
