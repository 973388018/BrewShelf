import SwiftUI
import AppKit
import ImageIO

struct Pill: ButtonStyle {
    var filled = false
    var large = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:large ? 14 : 13,weight:.semibold))
            .lineLimit(1).padding(.horizontal,large ? 19 : 13)
            .frame(minWidth:large ? 82 : 55,minHeight:large ? 34 : 27)
            .foregroundStyle(filled ? Color.white : Color.brand)
            .background(filled ? Color(hex:0x007568) : Color.brand.opacity(0.105),in:Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(Capsule())
    }
}

@MainActor private enum Artwork {
    static let memory: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 260
        return cache
    }()
    static var missing = Set<String>()
    static func get(_ item:BrewItem, installed: URL?, online:Bool) async -> NSImage? {
        let key = (installed?.path ?? item.id) as NSString
        if let image = memory.object(forKey:key) { return image }
        if let installed {
            let image = NSWorkspace.shared.icon(forFile:installed.path)
            memory.setObject(image,forKey:key)
            return image
        }
        guard item.isCask, !item.token.contains("/"), !item.token.contains("..") else { return nil }
        let filename = item.token + ".png"
        let local = Asset.file("Icons").appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath:local.path), let image = NSImage(contentsOf:local) {
            memory.setObject(image,forKey:key); return image
        }
        guard online, !item.token.hasPrefix("font-"), !missing.contains(item.id), !Task.isCancelled else { return nil }
        do {
            try await Task.sleep(for:.milliseconds(160))
            let url = URL(string:"https://raw.githubusercontent.com/alielsokary/CaskFlow/icons/")!.appendingPathComponent(filename)
            let (data,res) = try await URLSession.shared.data(for: URLRequest(url:url,cachePolicy:.returnCacheDataElseLoad,timeoutInterval:12))
            if (res as? HTTPURLResponse)?.statusCode == 404 { missing.insert(item.id) }
            guard !Task.isCancelled,(res as? HTTPURLResponse)?.statusCode == 200, data.count < 800000,
                  data.starts(with: [137,80,78,71,13,10,26,10]),
                  let src = CGImageSourceCreateWithData(data as CFData,nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [String:Any],
                  (props[kCGImagePropertyPixelWidth as String] as? Int) == 256,
                  (props[kCGImagePropertyPixelHeight as String] as? Int) == 256,
                  let image = NSImage(data:data) else { return nil }
            memory.setObject(image,forKey:key)
            return image
        } catch { return nil }
    }
}
struct AppIcon: View {
    @EnvironmentObject var market: Market
    @AppStorage("onlineIcons") private var online = false
    @State private var artwork: NSImage?
    let item: BrewItem
    var size: CGFloat = 60
    private var fallback: some View {
        let genre = item.category
        let base = Color(hex:genre.color)
        return RoundedRectangle(cornerRadius:size * 0.2,style:.continuous)
            .fill(LinearGradient(colors:[base.opacity(0.7),base],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay {
                if item.isCask && genre.id != "font" {
                    Text(String(item.title.prefix(1)).uppercased()).font(.system(size:size*0.39,weight:.bold,design:.rounded)).foregroundStyle(.white)
                } else {
                    Image(systemName:genre.symbol).font(.system(size:size*0.34,weight:.medium)).foregroundStyle(.white)
                }
            }.padding(size*0.08)
    }
    var body: some View {
        let url = market.index.localPath[item.id]
        Group {
            if let artwork {
                Image(nsImage:artwork).resizable().interpolation(.high).scaledToFit()
            } else { fallback }
        }.frame(width:size,height:size)
            .accessibilityHidden(true)
            .task(id:item.id + (url?.path ?? "") + String(online)) {
                let loaded = await Artwork.get(item,installed:url,online:online)
                if !Task.isCancelled { artwork = loaded }
            }
    }
}

struct HeartButton: View {
    @EnvironmentObject var market: Market
    let id: String
    var body: some View {
        let selected = market.favorites.contains(id)
        Button { market.favorite(id) } label: {
            Image(systemName:selected ? "heart.fill" : "heart").font(.system(size:16,weight:.medium))
                .frame(width:28,height:28).foregroundStyle(selected ? Color.pink : Color.faded)
        }.buttonStyle(.plain).help(selected ? "取消收藏" : "添加到收藏")
            .accessibilityLabel(selected ? "取消收藏" : "添加到收藏")
    }
}
struct MainAction: View {
    @EnvironmentObject var market: Market
    let item: BrewItem
    var large = false
    var body: some View {
        let url = market.index.localPath[item.id]
        Group {
            if market.pending(item) != nil {
                Button("任务中") { market.goto(.tasks) }
            } else if item.canUpgrade {
                Button("更新") { market.request(.upgrade(item.token,item.isCask),title:"更新 \(item.title)") }
            } else if let url {
                Button("打开") { market.open(url) }.help(url.path)
            } else if item.managed {
                if large { Text(item.pinned ? "版本已锁定" : "已安装").font(.callout).foregroundStyle(Color.faded) }
                else { Button(item.pinned ? "已锁定" : "管理") { market.push(.detail(item.id)) } }
            } else if market.index.conflicts(item) {
                Text("同名冲突").font(.callout).foregroundStyle(.orange).help("本机已存在同名应用，未自动判断其版本。")
            } else if item.disabled {
                Text("已停用").font(.callout).foregroundStyle(.secondary)
            } else {
                Button(large ? "安装" : "获取") {
                    market.request(.install(item.token,item.isCask),title:"安装 \(item.title)")
                }.help("通过 Homebrew 安装 \(item.title)")
                    .disabled(!market.validInstalled)
            }
        }.buttonStyle(Pill(filled:large,large:large)).fixedSize()
    }
}
struct ItemOperations: View {
    @EnvironmentObject var market: Market
    let item: BrewItem
    var body: some View {
        if let url = market.index.localPath[item.id] {
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        if let link = item.web { Button("访问官网") { market.open(link) } }
        Button("复制软件标识") { copyString(item.token); market.toast("已复制软件标识") }
        let install = BrewAction.install(item.token,item.isCask)
        Button("复制安装命令") { copyString(install.command); market.toast("已复制安装命令") }.disabled((try? install.arguments()) == nil)
        if item.managed {
            Divider()
            Button(item.pinned ? "解除版本锁定" : "锁定当前版本") {
                let action: BrewAction = item.pinned ? .unpin(item.token,item.isCask) : .pin(item.token,item.isCask)
                market.request(action,title:(item.pinned ? "解除锁定 " : "锁定版本 ") + item.title)
            }
            Button("重新安装") { market.request(.reinstall(item.token,item.isCask),title:"重新安装 \(item.title)") }.disabled(item.disabled)
            Button("卸载",role:.destructive) { market.request(.uninstall(item.token,item.isCask),title:"卸载 \(item.title)") }
        } else if !market.index.conflicts(item) && !item.disabled {
            Divider()
            Button("预览安装计划") { market.request(.dryRun(item.token,item.isCask),title:"安装预演 · \(item.title)") }
        }
    }
}
struct AppLine: View {
    @EnvironmentObject var market: Market
    let item: BrewItem
    var wide = false
    var rank: Int?
    var chart = false
    @State private var hover = false
    var body: some View {
        let local = market.index.localPath[item.id] != nil && !item.managed
        HStack(spacing:wide ? 14 : 8) {
            Button { market.push(.detail(item.id)) } label: {
                HStack(spacing:wide ? 13 : 9) {
                    if let rank {
                        Text(String(rank)).font(.system(size:wide ? 19 : 16,weight:.semibold,design:.rounded))
                            .foregroundStyle(rank <= 3 ? Color(hex:0xDB7920) : Color.faded)
                            .frame(width:wide ? 38 : 22)
                    }
                    AppIcon(item:item,size:wide ? 61 : 57)
                    VStack(alignment:.leading,spacing:5) {
                        HStack(spacing:6) {
                            Text(item.title).font(.system(size:wide ? 15 : 14,weight:.semibold))
                            if item.pinned { Image(systemName:"pin.fill").foregroundStyle(Color.faded).font(.caption) }
                        }.lineLimit(1)
                        Text(chart && !wide ? chartLabel : item.summary).font(.system(size:wide ? 13 : 12)).lineLimit(1).foregroundStyle(Color.faded)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    if wide {
                        VStack(alignment:.trailing,spacing:4) {
                            Text(chart ? chartLabel : (local ? "本机已有" : item.managed ? "Homebrew" : item.category.name))
                                .font(.system(size:12,weight:.medium)).foregroundStyle(Color.faded)
                            if !local {
                                Text(versionLabel).font(.system(size:11)).foregroundStyle(Color.faded)
                            }
                        }.frame(maxWidth:145,alignment:.trailing).lineLimit(1)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("\(item.title) · \(item.token)\n\(item.summary)")
            if wide { HeartButton(id:item.id) }
            MainAction(item:item)
            if wide {
                Menu { ItemOperations(item:item) } label: { Image(systemName:"ellipsis").frame(width:22,height:25) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
            }
        }.padding(.horizontal,wide ? 8 : 2).frame(height:wide ? 80 : 73)
            .background(hover ? Color.faint : Color.clear,in:RoundedRectangle(cornerRadius:12))
            .overlay(alignment:.bottom) { Color.line.frame(height:0.6).padding(.leading,rank == nil ? 68 : 94) }
            .onHover { hover = $0 }
            .contextMenu {
                Button("查看详情") { market.push(.detail(item.id)) }
                Button(market.favorites.contains(item.id) ? "取消收藏" : "添加到收藏") { market.favorite(item.id) }
                Divider()
                ItemOperations(item:item)
            }
    }
    var versionLabel: String {
        guard let installed = item.installed else { return item.shortVersion }
        return item.outdated ? installed + " → " + item.shortVersion : installed
    }
    var chartLabel: String {
        "\(market.index.counts[item.id,default:0].formatted()) 次安装"
    }
}

struct SectionLead: View {
    var title: String
    var action: (() -> Void)?
    var body: some View {
        HStack {
            Text(title).font(.system(size:20,weight:.bold))
            Spacer()
            if let action {
                Button(action:action) {
                    HStack(spacing:5) { Text("查看全部"); Image(systemName:"chevron.right").font(.caption.weight(.bold)) }
                        .font(.system(size:13,weight:.medium)).foregroundStyle(Color.brand)
                }.buttonStyle(.plain)
            }
        }.padding(.bottom,6)
    }
}

struct GridList: View {
    @EnvironmentObject var market: Market
    let ids: [String]
    var columns = 3
    var chart = false
    var body: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:24),count:columns),spacing:0) {
            ForEach(ids.indices,id:\.self) { i in
                if let item = market.item(ids[i]) {
                    AppLine(item:item,wide:columns == 1,rank:chart ? i+1 : nil,chart:chart).id(item.id)
                }
            }
        }
    }
}
