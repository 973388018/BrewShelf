import SwiftUI
import AppKit

struct DetailView: View {
    @EnvironmentObject var market: Market
    let id: String
    @State private var detail: BrewItem?
    @State private var error: String?
    @State private var loading = false
    @State private var attempt = 0
    var body: some View {
        if let item = market.item(id) {
            ScrollView {
                VStack(alignment:.leading,spacing:22) {
                    header(item)
                    properties(item)
                    controls(item)
                    description(item)
                    related(item)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,30).padding(.bottom,34)
            }.task(id:market.index.key.uuidString + String(attempt)) {
                detail = nil; error = nil; loading = true
                do {
                    let result = try await market.details(item)
                    if !Task.isCancelled { detail = result }
                } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
                if !Task.isCancelled { loading = false }
            }
        } else { ContentUnavailableView("目录中已没有此软件",systemImage:"shippingbox") }
    }
    func header(_ item:BrewItem) -> some View {
        HStack(spacing:18) {
            AppIcon(item:item,size:116)
            VStack(alignment:.leading,spacing:8) {
                Text(item.title).font(.system(size:26,weight:.bold)).lineLimit(2).textSelection(.enabled)
                Text(item.summary).font(.system(size:14)).foregroundStyle(Color.faded).lineLimit(3).textSelection(.enabled)
                HStack(spacing:6) {
                    MainAction(item:item,large:true)
                    HeartButton(id:id)
                    Menu { ItemOperations(item:item) } label: {
                        Image(systemName:"ellipsis.circle").font(.system(size:17)).frame(width:28,height:28)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
                    if loading { ProgressView().controlSize(.small) }
                }
            }
            Spacer()
            if let link = item.web {
                Link(destination:link) { Label("官网",systemImage:"arrow.up.right.square").font(.system(size:13,weight:.medium)) }
            }
        }
    }
    func properties(_ item: BrewItem) -> some View {
        HStack(spacing:10) {
            property("分类", item.category.name)
            Divider()
            property("目录版本",(detail ?? item).shortVersion)
            Divider()
            property("当前状态",status(item))
            Divider()
            property("软件源",item.sourceName)
        }.frame(height:51).padding(.vertical,15).padding(.horizontal,12).background(Color.faint,in:RoundedRectangle(cornerRadius:14))
    }
    func property(_ title:String,_ value:String) -> some View {
        VStack(spacing:6) {
            Text(title).font(.callout).foregroundStyle(Color.faded)
            Text(value.isEmpty ? "未提供" : value).font(.system(size:14,weight:.medium)).lineLimit(1).truncationMode(.middle)
                .help(value).textSelection(.enabled)
        }.frame(maxWidth:.infinity)
    }
    func status(_ item:BrewItem) -> String {
        if let installed = item.installed { return (item.pinned ? "已锁定 " : "已安装 ") + installed }
        if market.index.localPath[id] != nil { return "本机已有" }
        if market.index.conflicts(item) { return "同名应用已存在" }
        if item.disabled { return "已停用" }
        return market.validInstalled ? "未安装" : "待核实"
    }
    @ViewBuilder func controls(_ item:BrewItem) -> some View {
        if item.managed {
            HStack(spacing:13) {
                if let url = market.index.localPath[id] {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Button(item.pinned ? "解除版本锁定" : "锁定版本") {
                    market.request(item.pinned ? .unpin(item.token,item.isCask) : .pin(item.token,item.isCask),
                                   title:(item.pinned ? "解除版本锁定 " : "锁定当前版本 ") + item.title)
                }
                Button("重新安装") { market.request(.reinstall(item.token,item.isCask),title:"重新安装 \(item.title)") }.disabled(item.disabled)
                Spacer()
                Button("卸载",role:.destructive) { market.request(.uninstall(item.token,item.isCask),title:"卸载 \(item.title)") }
            }.disabled(market.pending(item) != nil || !market.validInstalled)
        } else if let path = market.index.localPath[id] {
            HStack {
                Text("在应用程序文件夹发现同名应用，未由 Homebrew 管理。").foregroundStyle(Color.faded)
                Spacer()
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([path]) }
            }
        } else if market.index.conflicts(item) {
            Label("同名应用已存在。请在访达中核实版本，商店不会覆盖它。",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
        } else if !item.disabled {
            HStack(spacing:12) {
                let command = BrewAction.install(item.token,item.isCask).command
                Text(command).font(.system(size:13,design:.monospaced)).textSelection(.enabled)
                Button { copyString(command); market.toast("已复制安装命令") } label: { Image(systemName:"doc.on.doc") }
                    .buttonStyle(.plain).help("复制安装命令")
                Spacer()
                Button("预览安装计划") { market.request(.dryRun(item.token,item.isCask),title:"安装预演 · \(item.title)") }
                    .disabled(market.pending(item) != nil)
            }
        }
    }
    func description(_ item:BrewItem) -> some View {
        let resolved = detail ?? item
        return VStack(alignment:.leading,spacing:12) {
            Divider()
            Text("软件信息").font(.system(size:18,weight:.bold))
            if !resolved.desc.isEmpty && item.summary != resolved.desc {
                Text(resolved.desc).font(.system(size:14)).textSelection(.enabled)
            }
            field("软件标识", item.token)
            if !resolved.license.isEmpty { field("许可协议",resolved.license) }
            if !resolved.apps.isEmpty { field("应用文件",resolved.apps.joined(separator:"、")) }
            if !resolved.dependencies.isEmpty { field("依赖项目",resolved.dependencies.joined(separator:"、")) }
            if !resolved.caveats.isEmpty { field("使用提示",resolved.caveats) }
            if let error {
                HStack {
                    Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("未能补充详细信息，当前展示本地目录数据。").foregroundStyle(Color.faded)
                    Button("查看原因") { market.show(error) }
                    Button("重新获取") { attempt += 1 }
                }
            }
        }
    }
    func field(_ label:String,_ text:String) -> some View {
        HStack(alignment:.top,spacing:16) {
            Text(label).foregroundStyle(Color.faded).frame(width:62,alignment:.leading)
            Text(text).textSelection(.enabled).lineSpacing(2).frame(maxWidth:.infinity,alignment:.leading)
        }.font(.system(size:13))
    }
    @ViewBuilder func related(_ item:BrewItem) -> some View {
        let genre = item.category
        let ids = (market.index.groups[genre.id] ?? []).filter { $0 != id }.prefix(4)
        if !ids.isEmpty {
            VStack(spacing:0) {
                SectionLead(title:"同类软件") { market.push(.genre(genre)) }
                GridList(ids:Array(ids),columns:2)
            }
        }
    }
}
