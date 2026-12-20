import SwiftUI

struct Hero: View {
    @EnvironmentObject var market: Market
    let width: CGFloat
    var height: CGFloat { max(206,min(278,width * 0.255)) }
    var body: some View {
        Button { market.push(.featured) } label: {
            ZStack(alignment:.leading) {
                LinearGradient(colors:[Color(hex:0xC4F7EA),Color(hex:0xBDF9EF)],startPoint:.topLeading,endPoint:.bottomTrailing)
                Image(nsImage:Picture.hero).resizable().interpolation(.high).scaledToFit().frame(height:height)
                    .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.32)],startPoint:.leading,endPoint:.trailing))
                    .frame(maxWidth:.infinity,alignment:.trailing)
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:6) {
                        Image(systemName:"sparkles").font(.system(size:14,weight:.semibold))
                        Text("本期专题").font(.system(size:13,weight:.semibold)).tracking(1.3)
                    }.foregroundStyle(Color(hex:0x006F64))
                    Text("让 Mac 更顺手").font(.system(size:width > 790 ? 35 : 30,weight:.bold)).foregroundStyle(Color(hex:0x0D3B36))
                        .padding(.top,10)
                    Text("窗口、剪贴板、文件传输，一次配齐常用工具。")
                        .font(.system(size:width > 790 ? 14 : 13,weight:.regular)).foregroundStyle(Color(hex:0x32665F)).padding(.top,6)
                    HStack(spacing:8) {
                        Text("浏览专题")
                        Image(systemName:"arrow.right").font(.system(size:12,weight:.bold))
                    }.font(.system(size:13,weight:.semibold)).foregroundStyle(.white).padding(.horizontal,18).frame(height:34)
                        .background(Color(hex:0x006F61),in:Capsule()).padding(.top,height*0.105)
                }.padding(.leading,width > 790 ? 36 : 27)
            }.frame(width:width,height:height).clipShape(RoundedRectangle(cornerRadius:21,style:.continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("本期专题，让 Mac 更顺手，浏览专题")
    }
}
struct Discover: View {
    @EnvironmentObject var market: Market
    var body: some View {
        GeometryReader { geo in
            let width = max(0,geo.size.width - 60)
            let columns = width >= 825 ? 3 : 2
            ScrollView {
                VStack(alignment:.leading,spacing:26) {
                    Hero(width:width)
                    if !market.index.select(Editorial.editors).isEmpty {
                        VStack(spacing:0) {
                            SectionLead(title:"编辑精选") { market.push(.editors) }
                            GridList(ids:Array(market.index.select(Editorial.editors).prefix(columns*2)),columns:columns)
                        }
                    }
                    VStack(spacing:8) {
                        SectionLead(title:"热门分类") { market.goto(.categories) }
                        HStack(spacing:14) {
                            ForEach(Genre.all.prefix(3)) { genre in GenreCard(genre:genre,compact:true) }
                        }
                    }
                    if !market.index.ranks.isEmpty {
                        VStack(spacing:0) {
                            SectionLead(title:"应用安装榜") { market.goto(.charts) }
                            GridList(ids:Array(market.index.ranks.prefix(columns * 2)),columns:columns,chart:true)
                        }
                    }
                }.frame(width:width).padding(.bottom,35).frame(maxWidth:.infinity)
            }
        }
    }
}
struct GenreCard: View {
    @EnvironmentObject var market: Market
    @Environment(\.colorScheme) private var scheme
    var genre: Genre
    var compact = false
    @State private var hover = false
    var body: some View {
        let color = Color(hex:genre.color)
        let count = market.index.groups[genre.id]?.count ?? 0
        Button { market.push(.genre(genre)) } label: {
            HStack {
                VStack(alignment:.leading,spacing:6) {
                    Text(genre.name).font(.system(size:16,weight:.semibold))
                    Text("\(count.formatted()) 款").font(.system(size:12,weight:.medium)).foregroundStyle(Color.ink.opacity(0.65))
                }.lineLimit(1)
                Spacer()
                Image(systemName:genre.symbol).font(.system(size:compact ? 29 : 26,weight:.bold))
                    .symbolRenderingMode(.hierarchical).foregroundStyle(.white)
                    .frame(width:51,height:51).background(color.gradient,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                    .shadow(color:color.opacity(0.30),radius:7,y:5)
                    .rotationEffect(.degrees(hover ? -3 : -10)).scaleEffect(hover ? 1.08 : 1)
            }.padding(.horizontal,20).frame(height:compact ? 94 : 100)
                .background(LinearGradient(colors:[color.opacity(scheme == .light ? 0.10 : 0.18),color.opacity(hover ? 0.28 : 0.19)],startPoint:.leading,endPoint:.trailing),
                            in:RoundedRectangle(cornerRadius:15,style:.continuous))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { value in withAnimation(.easeOut(duration:0.15)) { hover = value } }
    }
}
struct Genres: View {
    @EnvironmentObject var market: Market
    var body: some View {
        ScrollView {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:220),spacing:16)],spacing:16) {
                ForEach(Genre.all.dropLast().filter { market.index.groups[$0.id] != nil }) { genre in GenreCard(genre:genre) }
            }.padding(.horizontal,30).padding(.bottom,30)
        }
    }
}

struct Listing: View {
    @EnvironmentObject var market: Market
    @AppStorage("compactGrid") private var grid = false
    @State private var scope = Scope.all
    @State private var sort = Ordering.pick
    @State private var items = [String]()
    @State private var filtering = true
    let page: Screen
    private var chart: Bool { page == .shelf(.charts) }
    private var scopes: [Scope] {
        switch page {
        case .find, .shelf(.favorites), .shelf(.updates): return [.all,.apps,.cli]
        case .shelf(.installed): return [.all,.managed,.local]
        case .shelf(.apps): return [.all,.mac,.fonts,.other]
        default: return []
        }
    }
    private var source: [String] {
        let data = market.index
        switch page {
        case .find: return market.matches
        case .shelf(.apps): return data.apps
        case .shelf(.cli): return data.cli
        case .shelf(.charts): return data.ranks
        case .shelf(.installed): return data.managed + data.local
        case .shelf(.updates): return data.updates
        case .shelf(.favorites): return market.favorites
        case .genre(let g): return data.groups[g.id] ?? []
        case .editors: return data.select(Editorial.editors)
        case .featured: return data.select(Editorial.featured)
        default: return []
        }
    }
    private var revision: String {
        var key = market.index.key.uuidString + scope.rawValue + sort.rawValue
        if page == .find { key += market.search + String(market.searching) }
        if page == .shelf(.favorites) { key += String(market.favorites.hashValue) }
        return key
    }
    private var checking: Bool { (page == .find && market.searching) || filtering }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            filters.padding(.horizontal,30).padding(.bottom,12)
            if page == .shelf(.installed) {
                hint("本机已有的应用按文件名匹配，仅支持打开和定位。Homebrew 安装的软件可在详情中管理。")
            } else if chart {
                let period = market.index.chart
                hint("\(period.start) 至 \(period.end)  ·  在 Homebrew 近 30 天安装榜前 300 项中筛选 Mac 应用，含升级和重装次数。")
            } else if page == .shelf(.updates) {
                hint("仅列出可更新且未锁定的软件包。同步目录会更新 Homebrew 和版本信息。")
            } else if page == .shelf(.apps) {
                hint("全部 Homebrew Cask，包含 Mac 应用、字体和独立安装包。")
            }
            if checking {
                ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if items.isEmpty {
                empty.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                GeometryReader { geo in
                    ScrollView {
                        GridList(ids:items,columns:grid ? (geo.size.width >= 890 ? 3 : 2) : 1,chart:chart)
                            .padding(.horizontal,30).padding(.bottom,35)
                    }.id(revision)
                }
            }
        }.task(id:revision) {
            guard !market.searching || page != .find else { return }
            filtering = true
            let data = market.index, ids = source, filter = scope, order = sort
            let new = await Task.detached(priority:.userInitiated) { data.filter(ids,scope:filter,sort:order) }.value
            if !Task.isCancelled { items = new; filtering = false }
        }
    }
    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size:12)).foregroundStyle(Color.faded).padding(.horizontal,30).padding(.bottom,12)
    }
    var filters: some View {
        HStack(spacing:14) {
            if !scopes.isEmpty {
                Picker("范围",selection:$scope) {
                    ForEach(scopes) { scope in Text(scope.rawValue).tag(scope) }
                }.pickerStyle(.segmented).labelsHidden().frame(width:page == .shelf(.apps) ? 293 : page == .shelf(.installed) ? 241 : 200)
            }
            if !checking { Text("\(items.count.formatted()) 项").font(.system(size:13,weight:.medium)).foregroundStyle(Color.faded) }
            Spacer()
            if page == .shelf(.updates) {
                Button("同步目录") { market.request(.update,title:"同步 Homebrew 目录") }
                if !market.index.updates.isEmpty {
                    Button("全部更新") { market.upgradeAll() }.buttonStyle(Pill()).disabled(!market.validInstalled || !market.validUpdates)
                }
            } else if chart {
                if market.chartsLoading { ProgressView().controlSize(.small) }
                Button("刷新排行") { market.syncChart() }.disabled(market.chartsLoading)
            } else {
                Picker("排序",selection:$sort) {
                    ForEach(Ordering.allCases) { value in Text(value.rawValue).tag(value) }
                }.labelsHidden().fixedSize()
            }
            Picker("显示方式",selection:$grid) {
                Image(systemName:"list.bullet").tag(false).accessibilityLabel("列表")
                Image(systemName:"square.grid.2x2").tag(true).accessibilityLabel("网格")
            }.labelsHidden().pickerStyle(.segmented).frame(width:79)
        }.frame(height:32)
    }
    @ViewBuilder var empty: some View {
        if !market.validInstalled && (page == .shelf(.installed) || page == .shelf(.updates)) || !market.validUpdates && page == .shelf(.updates) {
            ContentUnavailableView("暂时无法确认软件状态", systemImage:"exclamationmark.triangle",description:Text("请刷新或前往管理工具检查 Homebrew 环境。"))
        } else if scope != .all {
            ContentUnavailableView("当前筛选没有结果",systemImage:"line.3.horizontal.decrease.circle",description:Text("切换到「全部」查看其他软件。"))
        } else if page == .shelf(.favorites) {
            ContentUnavailableView("还没有收藏",systemImage:"heart",description:Text("点按软件旁的爱心，即可在这里找到它。"))
        } else if page == .shelf(.updates) {
            ContentUnavailableView("暂无可用更新",systemImage:"checkmark.circle",description:Text("本地目录中没有需要升级的未锁定软件。"))
        } else if page == .find {
            ContentUnavailableView("没有找到匹配的软件",systemImage:"magnifyingglass",description:Text("试试英文名称、软件标识或更短的关键词。"))
        } else {
            ContentUnavailableView("这里还没有软件",systemImage:"shippingbox",description:Text("前往「探索」浏览应用。"))
        }
    }
}
