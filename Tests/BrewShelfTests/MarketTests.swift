import Foundation
import XCTest
@testable import BrewShelf

final class MarketTests: XCTestCase {
    private func fixture() -> Library {
        let app = BrewItem(token:"wechat",isCask:true,name:"WeChat",apps:["WeChat.app"])
        let cli = BrewItem(token:"wechat",isCask:false,name:"wechat")
        let code = BrewItem(token:"visual-studio-code",isCask:true,name:"Microsoft Visual Studio Code", aliases:["VS Code"])
        let old = BrewItem(token:"obsolete",isCask:true,disabled:true)
        let installed = [
            BrewItem(token:"tiny",isCask:false,installed:"1"),
            BrewItem(token:"pinned",isCask:false,installed:"1",pinned:true),
            BrewItem(token:"test/org/tapapp",isCask:true,installed:"1")
        ]
        return Library(cache:[app,cli,code,old],installed:installed,outdated:["f:tiny":"2","f:pinned":"2","c:tapapp":"2"],
            chart:Chart(start:"",end:"",items:[.init(token:"wechat",count:123)]),directories:[])
    }
    func testSearchAndSorting() {
        let data = fixture()
        XCTAssertEqual(data.query("微信").first,"c:wechat")
        XCTAssertEqual(data.query("VS code").first,"c:visual-studio-code")
        XCTAssertTrue(data.query("obsolete").isEmpty)
        XCTAssertEqual(data.filter(data.query("wechat"),scope:.cli,sort:.name),["f:wechat"])
        XCTAssertEqual(data.ranks,["c:wechat"])
        XCTAssertEqual(data.counts["c:wechat"],123)
        XCTAssertEqual(data.filter(data.apps,scope:.all,sort:.name),data.filter(data.apps,scope:.all,sort:.reverse).reversed())
    }
    func testMergedVersionsAndPins() {
        let data = fixture()
        XCTAssertEqual(Set(data.updates),["f:tiny","c:test/org/tapapp"])
        XCTAssertEqual(data.byID["f:tiny"]?.version,"2")
        XCTAssertEqual(data.byID["c:test/org/tapapp"]?.installed,"1")
        XCTAssertEqual(data.byID["f:pinned"]?.canUpgrade,false)
        XCTAssertEqual(data.managed.count,3)
    }
    @MainActor func testLocalAppConflictsBlockEveryFlavor() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root.appendingPathComponent("Demo.app"),withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let apps = ["demo","demo@beta"].map { BrewItem(token:$0,isCask:true,apps:["Demo.app"]) }
        let data = Library(cache:apps,installed:[],outdated:[:],chart:Chart.bundled,directories:[root])
        XCTAssertEqual(data.local,["c:demo"])
        XCTAssertEqual(data.occupied,["c:demo","c:demo@beta"])
        let market = Market(); market.index = data; market.validInstalled = true
        let external = BrewItem(token:"team/tools/extra",isCask:true,apps:["demo.app"])
        market.extra[external.id] = external
        XCTAssertNotNil(market.refusal(for:.install(external.token,true)))
        for app in apps {
            XCTAssertNotNil(market.refusal(for:.install(app.token,true)))
            XCTAssertNotNil(market.refusal(for:.uninstall(app.token,true)))
        }
    }
    @MainActor func testStaleState() async {
        let market = Market()
        market.index = fixture()
        for action in [BrewAction.uninstall("tiny",false),.reinstall("tiny",false),.pin("tiny",false),.upgrade("tiny",false)] {
            XCTAssertNotNil(market.refusal(for:action))
        }
        XCTAssertNotNil(market.refusal(for:.cleanup))
        XCTAssertNotNil(market.refusal(for:.autoremove))
        XCTAssertNil(market.refusal(for:.cleanupPreview))
        XCTAssertNil(market.refusal(for:.update))
        market.validInstalled = true
        XCTAssertNil(market.refusal(for:.uninstall("tiny",false)))
        XCTAssertNotNil(market.refusal(for:.upgrade("tiny",false)))
        market.validUpdates = true
        XCTAssertNil(market.refusal(for:.upgrade("tiny",false)))
        XCTAssertNotNil(market.refusal(for:.upgrade("pinned",false)))
        market.index = Library()
        XCTAssertNotNil(market.refusal(for:.upgrade("tiny",false)))
    }
    @MainActor func testCancellingSearchKeepsDestination() async throws {
        let market = Market(); market.index = fixture()
        market.goto(.categories); market.push(.genre(Genre.all[0]))
        market.changed("wechat"); market.changed("vscode")
        try await Task.sleep(for:.milliseconds(350))
        XCTAssertEqual(market.matches.first,"c:visual-studio-code")
        market.push(.detail("c:visual-studio-code"))
        market.changed("vscode"); XCTAssertEqual(market.screen,.detail("c:visual-studio-code"))
        market.back(); XCTAssertEqual(market.screen,.find)
        market.back(); XCTAssertEqual(market.screen,.genre(Genre.all[0]))
        market.changed("微信"); market.goto(.apps)
        try await Task.sleep(for:.milliseconds(230))
        XCTAssertEqual(market.screen,.shelf(.apps)); XCTAssertTrue(market.matches.isEmpty)
    }
    func testRealCatalogWhenAvailable() throws {
        guard ProcessInfo.processInfo.environment["SHELF_LOCAL_TEST"] == "1" else { throw XCTSkip("仅在本地目录验收时启用") }
        let data = Library(cache:try Catalog.loadCached(), installed:[],outdated:[:],chart:Chart.bundled)
        XCTAssertGreaterThan(data.apps.count,4000); XCTAssertGreaterThan(data.cli.count,6000)
        XCTAssertEqual(data.select(Editorial.editors).prefix(6).count,6)
        XCTAssertEqual(data.query("微信").first,"c:wechat")
        XCTAssertEqual(data.query("视频播放器").contains("c:iina"),true)
        XCTAssertGreaterThan(data.ranks.count,100)
        let mac = data.filter(data.apps,scope:.mac,sort:.pick).count
        let fonts = data.filter(data.apps,scope:.fonts,sort:.pick).count
        let other = data.filter(data.apps,scope:.other,sort:.pick).count
        XCTAssertEqual(mac+fonts+other,data.apps.count)
        print("CATALOG mac=\(mac) fonts=\(fonts) other=\(other) apps=\(data.apps.count) cli=\(data.cli.count) chart=\(data.ranks.count) local=\(data.local.count) groups=\(data.groups.count)")
    }
}
