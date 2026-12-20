import SwiftUI

struct Confirmation: View {
    @EnvironmentObject var market: Market
    let plan: Plan
    @State private var details = false
    var body: some View {
        let action = plan.jobs[0].action
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:13) {
                if let id = plan.jobs.first?.itemID, let item = market.item(id), plan.jobs.count == 1 {
                    AppIcon(item:item,size:55)
                } else {
                    Image(systemName:action.destructive ? "exclamationmark.triangle.fill" : "shippingbox.fill")
                        .foregroundStyle(action.destructive ? Color.orange : Color.brand).font(.system(size:32))
                }
                VStack(alignment:.leading,spacing:6) {
                    Text(plan.title).font(.title2.bold()).lineLimit(2)
                    if let id = action.itemID, let item = market.item(id), plan.jobs.count == 1 {
                        Text(item.sourceName + "   ·   " + (item.version.isEmpty ? item.token : item.version))
                            .font(.callout).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2)
                    } else { Text("Homebrew").font(.callout).foregroundStyle(.secondary) }
                }
            }
            Text(action.explanation).lineSpacing(4).fixedSize(horizontal:false,vertical:true)
            if plan.jobs.count > 1 {
                ScrollView {
                    VStack(alignment:.leading,spacing:7) {
                        ForEach(plan.jobs) { spec in Text(spec.title).frame(maxWidth:.infinity,alignment:.leading) }
                    }
                }.frame(maxHeight:110)
            }
            DisclosureGroup("查看执行命令",isExpanded:$details) {
                ScrollView {
                    Text(plan.jobs.map { $0.action.command }.joined(separator:"\n")).textSelection(.enabled)
                        .font(.system(size:12,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:plan.jobs.count == 1 ? 40 : 88)
            }
            HStack {
                Spacer()
                Button("取消") { market.plan = nil }.keyboardShortcut(.cancelAction)
                if action.destructive {
                    Button("确认执行",role:.destructive) { market.enqueue(plan.jobs) }
                        .buttonStyle(.borderedProminent).tint(.red)
                } else {
                    Button("确认执行") { market.enqueue(plan.jobs) }
                        .buttonStyle(.borderedProminent).tint(Color(hex:0x007568)).keyboardShortcut(.defaultAction)
                }
            }.controlSize(.large)
        }.padding(26).frame(width:480)
    }
}

struct TaskBoard: View {
    @EnvironmentObject var market: Market
    var body: some View {
        if market.jobs.isEmpty {
            ContentUnavailableView("暂无任务",systemImage:"arrow.down.circle",description:Text("安装、更新和检查任务会在这里显示进度和结果。"))
        } else {
            VStack(spacing:13) {
                HStack {
                    Text("本次使用 · \(market.count) 项未完成").foregroundStyle(Color.faded)
                    Spacer()
                    Button("清除已结束的任务") { market.clearFinished() }.disabled(market.jobs.allSatisfy(\.active))
                }
                ScrollView {
                    LazyVStack(spacing:13) {
                        ForEach(market.jobs.sorted { a,b in
                            if a.active != b.active { return a.active }
                            return a.active ? a.date < b.date : a.date > b.date
                        }) { job in JobRow(job:job) }
                    }.padding(.bottom,24)
                }
            }.padding(.horizontal,30)
        }
    }
}
private struct JobRow: View {
    @EnvironmentObject var market: Market
    @ObservedObject var job: Job
    @State private var expanded = true
    var icon: String {
        switch job.state {
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        case .cancelled: return "xmark.circle"
        default: return "clock"
        }
    }
    var color: Color { job.state == .failed ? .orange : (job.state == .done ? Color.brand : Color.faded) }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:12) {
                if job.state == .running || job.state == .stopping { ProgressView().controlSize(.small) }
                else { Image(systemName:icon).font(.title2).foregroundStyle(color) }
                VStack(alignment:.leading,spacing:3) {
                    Text(job.spec.title).font(.headline)
                    HStack {
                        Text(job.state.rawValue).foregroundStyle(color)
                        Text(job.date,style:.time).foregroundStyle(Color.faded)
                    }.font(.callout)
                }
                Spacer()
                actions
                Button { expanded.toggle() } label: { Image(systemName:expanded ? "chevron.up" : "chevron.down").frame(width:26,height:22) }
                    .buttonStyle(.plain).help(expanded ? "收起日志" : "查看日志")
            }
            if expanded {
                HStack(alignment:.top) {
                    Text(job.spec.action.command).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    Spacer()
                    Button { copyString(job.spec.action.command + "\n" + job.log); market.toast("已复制日志") } label: {
                        Image(systemName:"doc.on.doc")
                    }.buttonStyle(.plain).help("复制日志")
                }
                if !job.log.isEmpty {
                    ScrollViewReader { reader in
                        ScrollView {
                            Text(job.log.trimmingCharacters(in:.whitespacesAndNewlines)).font(.system(size:12,design:.monospaced))
                                .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                            Color.clear.frame(height:1).id("end")
                        }.frame(height:logHeight).onChange(of:job.log) { _,_ in if job.active { reader.scrollTo("end") } }
                    }.padding(12).background(Color.faint,in:RoundedRectangle(cornerRadius:9))
                }
                if job.state == .failed {
                    Text("请核对以上输出。需要交互授权的软件包可复制命令，在终端中自行确认。")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }.padding(18).background(RoundedRectangle(cornerRadius:14).stroke(Color.line))
    }
    var logHeight: CGFloat { min(210,max(42,CGFloat(job.log.split(separator:"\n").count + job.log.count/100 + 1)*18)) }
    @ViewBuilder var actions: some View {
        if job.active {
            Button("取消") { market.cancel(job) }.disabled(job.state == .stopping)
        } else if job.state == .failed || job.state == .cancelled {
            Button("重试") { market.request(job.spec.action,title:job.spec.title) }
        } else {
            switch job.spec.action {
            case .cleanupPreview:
                Button("清理旧版本和缓存") { market.request(.cleanup,title:"清理旧版本和缓存") }.disabled(market.count > 0)
            case .autoremovePreview:
                Button("移除未使用的依赖") { market.request(.autoremove,title:"移除未使用的依赖") }.disabled(market.count > 0)
            case .dryRun(let token,let cask):
                if let id = job.spec.itemID, let item = market.item(id), !item.managed {
                    Button("安装") { market.request(.install(token,cask),title:"安装 \(item.title)") }.buttonStyle(Pill())
                }
            default:
                if let id = job.spec.itemID, market.item(id) != nil {
                    Button("查看软件") { market.push(.detail(id)) }
                }
            }
        }
    }
}
