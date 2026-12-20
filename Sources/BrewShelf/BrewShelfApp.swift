import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32) { self.init(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255) }
    static func theme(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            let value = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat((value>>16)&255)/255,green:CGFloat((value>>8)&255)/255,blue:CGFloat(value&255)/255,alpha:1)
        })
    }
    static let brand = Color.theme(0x007568,0x58DEC5)
    static let ink = Color.theme(0x19222E,0xEFF3F5)
    static let faded = Color.theme(0x67717E,0xA1ACB7)
    static let canvas = Color.theme(0xFFFFFF,0x1C1E22)
    static let rail = Color.theme(0xF5F7F9,0x15171B)
    static let faint = Color.theme(0xF4F6F7,0x292D32)
    static let selected = Color.theme(0xD8F1EB,0x193F39)
    static let line = Color.theme(0xE6E9EE,0x33373C)
}

enum Picture {
    static let hero = NSImage(contentsOf:Asset.file("Hero.png")) ?? NSImage()
    static let bag = NSImage(contentsOf:Asset.file("Bag.png")) ?? NSImage()
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    weak var model: Market?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.count > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "任务仍在进行"
        alert.informativeText = "请在任务中心等候操作完成，或取消任务后再退出。"
        alert.addButton(withTitle:"查看任务")
        alert.runModal()
        model.goto(.tasks)
        for window in sender.windows where window.canBecomeMain { window.makeKeyAndOrderFront(nil) }
        return .terminateCancel
    }
}
@main struct BrewShelfApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject private var market = Market()
    @AppStorage("appearance") private var appearance = "auto"
    private var scheme: ColorScheme? { appearance == "auto" ? nil : (appearance == "light" ? .light : .dark) }
    var body: some Scene {
        Window("麦芽商店",id:"main") {
            Shell()
                .environmentObject(market)
                .tint(Color.brand)
                .preferredColorScheme(scheme)
                .onAppear { delegate.model = market; market.launch() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width:1180,height:790)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("搜索软件") { market.focusSearch += 1 }.keyboardShortcut("f")
                Button("刷新本地目录") { market.refresh() }.keyboardShortcut("r").disabled(market.refreshing)
            }
            CommandMenu("前往") {
                Button("返回") { market.back() }.keyboardShortcut("[").disabled(!market.canBack)
                Divider()
                ForEach(Array(Shelf.allCases.enumerated()),id:\.element) { i, section in
                    Button(section.rawValue) { market.goto(section) }
                        .keyboardShortcut(KeyEquivalent(Character(String((i+1)%10))))
                }
            }
        }
        Settings {
            Preferences().environmentObject(market).tint(Color.brand).preferredColorScheme(scheme)
        }
    }
}
struct Preferences: View {
    @EnvironmentObject var market: Market
    @AppStorage("appearance") private var appearance = "auto"
    @AppStorage("onlineIcons") private var online = false
    var body: some View {
        Form {
            Section {
                LabeledContent("版本",value:"麦芽商店 1.0.0")
                LabeledContent("Homebrew",value:market.summaryText)
                LabeledContent("可执行文件",value:BrewProcess.executable ?? "未找到")
                Picker("外观",selection:$appearance) {
                    Text("跟随系统").tag("auto"); Text("浅色").tag("light"); Text("深色").tag("dark")
                }.pickerStyle(.segmented)
            }
            Section {
                Toggle("联网补充应用图标", isOn:$online)
                Text("优先使用本机和内置图标。开启后，缺少图标时会按软件标识向 GitHub 上的 CaskFlow 请求图标。").font(.callout).foregroundStyle(.secondary)
                Text("目录来自本机 Homebrew。收藏保存在这台 Mac 上，任务输出只保留到退出。").font(.callout).foregroundStyle(.secondary)
                HStack {
                    Link("Homebrew",destination:URL(string:"https://brew.sh/zh-cn/")!)
                    Spacer()
                    Link("分类与图标 · CaskFlow",destination:URL(string:"https://github.com/alielsokary/CaskFlow")!)
                    Spacer()
                    Button("许可说明") { market.open(Asset.file("CaskFlow-LICENSE.txt")) }
                }
            }
        }.formStyle(.grouped).frame(width:465,height:397)
    }
}

private struct DragStrip: NSViewRepresentable {
    final class Strip: NSView {
        override func mouseDown(with event:NSEvent) { window?.performDrag(with:event) }
    }
    func makeNSView(context:Context) -> NSView { Strip() }
    func updateNSView(_ nsView:NSView,context:Context) {}
}
struct SideItem: View {
    @EnvironmentObject var market: Market
    var shelf: Shelf
    @State var hover = false
    var count: Int {
        switch shelf {
        case .updates: return market.index.updates.count
        case .tasks: return market.count
        case .favorites: return market.favorites.count
        default: return 0
        }
    }
    var body: some View {
        let selected = market.root == shelf && !market.stack.contains(.find)
        Button { market.goto(shelf) } label: {
            HStack(spacing:11) {
                Image(systemName:shelf.symbol).font(.system(size:16,weight:.medium)).frame(width:20)
                Text(shelf.rawValue).font(.system(size:14,weight:selected ? .semibold : .regular))
                Spacer()
                if count > 0 {
                    Text("\(count)").font(.system(size:11,weight:.semibold)).padding(.horizontal,6).padding(.vertical,2)
                        .background(Color.brand.opacity(0.12),in:Capsule()).foregroundStyle(Color.brand)
                }
            }.padding(.horizontal,13).frame(height:36)
                .foregroundStyle(selected ? Color.brand : Color.ink.opacity(0.89))
                .background(selected ? Color.selected : hover ? Color.faded.opacity(0.09) : .clear, in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
struct Sidebar: View {
    @EnvironmentObject var market: Market
    func header(_ text:String) -> some View {
        Text(text).font(.system(size:11,weight:.medium)).foregroundStyle(Color.faded).padding(.leading,15).padding(.bottom,4)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:7) {
                Image(nsImage:Picture.bag).resizable().scaledToFit().frame(width:41,height:41)
                Text("麦芽商店").font(.system(size:19,weight:.bold))
            }.padding(.leading,6).padding(.top,30).padding(.bottom,21).frame(maxWidth:.infinity,alignment:.leading)
                .background(DragStrip())
            ScrollView(showsIndicators:false) {
                VStack(alignment:.leading,spacing:3) {
                    header("商店")
                    ForEach(Array(Shelf.allCases.prefix(5))) { SideItem(shelf:$0) }
                    header("资料库").padding(.top,19)
                    ForEach(Array(Shelf.allCases.dropFirst(5).prefix(4))) { SideItem(shelf:$0) }
                    Divider().padding(.horizontal,11).padding(.vertical,11)
                    SideItem(shelf:.tools)
                }
            }
            HStack(spacing:8) {
                Circle().fill(market.version.isEmpty ? Color.orange : Color.brand).frame(width:7,height:7)
                Text(market.summaryText).font(.system(size:11,weight:.medium)).foregroundStyle(Color.faded).lineLimit(1).minimumScaleFactor(0.82).layoutPriority(1).help(market.summaryText)
                Spacer()
                SettingsLink { Image(systemName:"gearshape").font(.system(size:15)) }.buttonStyle(.plain).help("设置 ⌘,")
            }.padding(.horizontal,8).frame(height:54)
        }.frame(width:174).padding(.horizontal,12).background(Color.rail)
    }
}
struct ToolButton: View {
    let icon:String
    let title:String
    let action:()->Void
    @State private var hover = false
    var body: some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:16,weight:.medium)).frame(width:34,height:34)
                .background(hover ? Color.faded.opacity(0.14) : Color.faint,in:Circle()).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(title).help(title).onHover { hover = $0 }
    }
}
struct Shell: View {
    @EnvironmentObject var market: Market
    @FocusState private var focus: Bool
    var body: some View {
        HStack(spacing:0) {
            Sidebar()
            Color.line.frame(width:1)
            VStack(spacing:0) {
                top
                if !market.warnings.isEmpty {
                    HStack {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("部分数据未能刷新").font(.callout)
                        Button("查看原因") { market.show(market.warnings.joined(separator:"\n\n")) }
                        Spacer()
                        Button("重试") { market.refresh() }.disabled(market.refreshing)
                        Button { market.warnings = [] } label: { Image(systemName:"xmark") }.buttonStyle(.plain)
                    }.padding(10).background(Color.orange.opacity(0.09),in:RoundedRectangle(cornerRadius:10)).padding(.horizontal,30).padding(.bottom,8)
                }
                Group {
                    if market.index.byID.isEmpty && market.refreshing {
                        ProgressView("正在读取本机软件目录…")
                    } else if market.index.byID.isEmpty && ![.shelf(.tools),.shelf(.tasks)].contains(market.screen) {
                        ContentUnavailableView {
                            Label("未能载入目录",systemImage:"shippingbox")
                        } description: { Text("请检查 Homebrew 是否可用，或在管理工具中同步目录。") }
                        actions: {
                            Button("前往管理工具") { market.goto(.tools) }
                            Link("Homebrew 官网",destination:URL(string:"https://brew.sh/zh-cn/")!)
                        }
                    } else { content }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.foregroundStyle(Color.ink).background(Color.canvas)
            .frame(minWidth:960,minHeight:660)
            .ignoresSafeArea(.container,edges:.top)
            .onChange(of:market.focusSearch) { _,_ in focus = true }
            .onChange(of:market.screen) { _,page in if page != .find { focus = false } }
            .overlay(alignment:.bottom) {
                if let notice = market.notice {
                    Text(notice).font(.callout.weight(.medium)).padding(.horizontal,18).padding(.vertical,11)
                        .background(.regularMaterial,in:Capsule()).shadow(color:.black.opacity(0.13),radius:9,y:3).padding(24)
                        .allowsHitTesting(false)
                }
            }
            .sheet(item:$market.plan) { plan in Confirmation(plan:plan) }
            .alert(item:$market.message) { message in Alert(title: Text("麦芽商店"),message:Text(message.text),dismissButton:.default(Text("好"))) }
    }
    var top: some View {
        HStack(spacing:12) {
            if market.canBack { ToolButton(icon:"chevron.left",title:"返回 ⌘[") { market.back() } }
            Text(market.screen.title).font(.system(size:26,weight:.bold)).lineLimit(1)
            Spacer(minLength:8)
            HStack(spacing:8) {
                Image(systemName:"magnifyingglass").font(.system(size:15,weight:.medium)).foregroundStyle(Color.faded)
                TextField("搜索应用与命令行工具",text:Binding(get:{ market.search },set:market.changed))
                    .font(.system(size:14)).textFieldStyle(.plain).focused($focus)
                    .onExitCommand { if !market.search.isEmpty { market.clearSearch() }; focus = false }
                if market.search.isEmpty {
                    Text("⌘F").font(.system(size:11,weight:.medium)).foregroundStyle(Color.faded).padding(.horizontal,4)
                        .padding(.vertical,1).overlay(RoundedRectangle(cornerRadius:4).stroke(Color.line))
                } else {
                    Button { market.clearSearch() } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(Color.faded) }
                        .buttonStyle(.plain).help("清空搜索")
                }
            }.padding(.horizontal,12).frame(width:290,height:36)
                .background(Color.faint,in:RoundedRectangle(cornerRadius:11))
                .overlay(RoundedRectangle(cornerRadius:11).stroke(focus ? Color.brand : Color.line,lineWidth:1))
            if market.refreshing || market.fetching { ProgressView().controlSize(.small).frame(width:34,height:34) }
            else { ToolButton(icon:"arrow.clockwise", title:"刷新本机目录与软件状态 ⌘R",action:market.refresh) }
            ToolButton(icon:"arrow.down.to.line",title:"任务中心") { market.goto(.tasks) }
                .overlay(alignment:.topTrailing) {
                    if market.count > 0 { Circle().fill(.orange).frame(width:9,height:9) }
                }
        }.padding(.horizontal,30).padding(.top,6).frame(height:78).background(DragStrip())
    }
    // Keep the originating list mounted during drill-down, including its scroll and filters.
    private var originPage: Screen {
        market.stack.last(where: { screen in
            if case .detail = screen { return false }
            return true
        }) ?? .shelf(.discover)
    }
    var content: some View {
        let covered = market.screen != originPage
        return ZStack {
            basePage(originPage)
                .id(originPage)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .opacity(covered ? 0 : 1)
                .allowsHitTesting(!covered)
                .disabled(covered)
                .accessibilityHidden(covered)
            if case let .detail(id) = market.screen {
                DetailView(id:id).id(id)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Color.canvas)
            }
        }
    }
    @ViewBuilder private func basePage(_ page:Screen) -> some View {
        switch page {
        case .shelf(.discover): Discover()
        case .shelf(.categories): Genres()
        case .shelf(.tools): ToolsView()
        case .shelf(.tasks): TaskBoard()
        default: Listing(page:page)
        }
    }
}
