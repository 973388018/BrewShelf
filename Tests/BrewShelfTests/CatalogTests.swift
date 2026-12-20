import Foundation
import XCTest
@testable import BrewShelf

final class CatalogTests: XCTestCase {
    private func cache(_ files: [String: String]) throws -> [BrewItem] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("internal"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for (name, contents) in files {
            try contents.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return try Catalog.loadCached(from: directory)
    }

    func testCombinedPayloadAndAliases() throws {
        let items = try cache(["internal/packages.arm64_sonoma.jws.json.payload": #"""
        {"source_size":1234,"signature":"sample"}
        {
            "formulae": {
                "tool": {
                    "desc":"Command line tool", "stable_version":"2.0", "revision":3,
                    "disable_args":{":date":"2999-01-01"}, "aliases":["cli"],
                    "license":{":all_of":["BSD-3-Clause",{":any_of":["MIT","ISC"]}]},
                    "stable_dependencies":["liba",{"cmake":":build"},{"libb":":no_linkage"},{":arch":[":arm64"]}]
                }
            },
            "formula_aliases":{"cli":"tool","old-tool":"tool"},
            "cask_renames":{"tool-app":"tool"},
            "casks": {
                "tool": {
                    "names":["Tool","Tool Pro"], "version":"latest",
                    "depends_on_args":{":macos":":sonoma",":formula":["libc"],":cask":["helper"]},
                    "raw_artifacts":[[":app",["release/Source.app"],{":target":"Tool.app"}],[":zap"]],
                    "disable_args":{":date":"2000-01-01"}
                },
                "font-test": {"names":["Test Font"],"version":"1.1","raw_artifacts":[[":font",["Test.ttf"]]]}
            }
        }
        """#])
        XCTAssertEqual(Set(items.map(\.id)), ["c:tool", "c:font-test", "f:tool"])
        let formula = try XCTUnwrap(items.first { $0.id == "f:tool" })
        XCTAssertEqual(formula.version, "2.0_3")
        XCTAssertEqual(formula.name, "tool")
        XCTAssertEqual(formula.tap, "homebrew/core")
        XCTAssertEqual(formula.license, "BSD-3-Clause AND (MIT OR ISC)")
        XCTAssertEqual(formula.dependencies, ["liba", "libb"])
        XCTAssertEqual(formula.aliases, ["cli", "old-tool"])
        XCTAssertFalse(formula.disabled)

        let cask = try XCTUnwrap(items.first { $0.id == "c:tool" })
        XCTAssertEqual(cask.name, "Tool")
        XCTAssertEqual(cask.aliases, ["Tool Pro", "tool-app"])
        XCTAssertEqual(cask.version, "latest")
        XCTAssertEqual(cask.apps, ["Tool.app"])
        XCTAssertEqual(cask.dependencies, ["libc", "helper"])
        XCTAssertTrue(cask.disabled)
        XCTAssertEqual(items.first { $0.id == "c:font-test" }?.apps, [])
    }

    func testLegacyPlainAndJWSCaches() throws {
        let items = try cache([
            "internal/packages.old.jws.json.payload": "not JSON",
            "formula.jws.json": #"{"payload":"[{\"name\":\"ruby\",\"versions\":{\"stable\":\"3.3\"}}]","signatures":[]}"#,
            "cask.json": #"[{"name":["Sample"],"token":"sample","artifacts":[{"app":["Source.app",{"target":"Target.app"}]}]}]"#,
            "formula_names.txt": "stale"
        ])
        XCTAssertEqual(items.map(\.id), ["f:ruby", "c:sample"])
        XCTAssertEqual(items.first?.version, "3.3")
        XCTAssertEqual(items.last?.apps, ["Target.app"])
    }

    func testSharedCachePrefersNativeArchitecture() throws {
        let items = try cache([
            "internal/packages.arm64_sonoma.jws.json.payload": #"{"formulae":{"arm-tool":{}},"casks":{"arm-app":{}}}"#,
            "internal/packages.sonoma.jws.json.payload": #"{"formulae":{"intel-tool":{}},"casks":{"intel-app":{}}}"#
        ])
        #if arch(arm64)
        XCTAssertEqual(items.map(\.id), ["c:arm-app", "f:arm-tool"])
        #else
        XCTAssertEqual(items.map(\.id), ["c:intel-app", "f:intel-tool"])
        #endif
    }

    func testNamesFallbackIsPerKindAndIgnoresDuplicates() throws {
        let items = try cache([
            "internal/packages.old.jws.json": #"{"payload":"{\"casks\":{\"foo\":{\"names\":[\"Foo\"]}}}"}"#,
            "formula.json": "{bogus",
            "formula_names.txt": "foo\nfoo\r\nnode\n--invalid\n../path\n\n",
            "formula_aliases.txt": "npm|node\nnot-a-mapping\n",
            "cask_names.txt": "obsolete\n"
        ])
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(Set(items.map(\.id)), ["c:foo", "f:foo", "f:node"])
        XCTAssertEqual(items.first { $0.id == "f:node" }?.aliases, ["npm"])
        XCTAssertEqual(items.first { $0.id == "c:foo" }?.name, "Foo")
        XCTAssertThrowsError(try cache(["formula.json": "broken", "cask_names.txt": ""]))
    }

    func testInfoInstalledVersionsAndQualifiedTokens() throws {
        let items = try Catalog.parseInfo(#"""
        {
            "formulae":[
                {"name":"foo","full_name":"owner/tap/foo","tap":"owner/tap",
                 "installed":[{"version":"1.0"},{"version":"2.0"}],"linked_keg":"1.0",
                 "pinned":true,"outdated":true,"versions":{"stable":"2.0"},"revision":1,
                 "license":"MIT","caveats":"Restart service","dependencies":["lib"]},
                {"name":"lib","installed":[{"version":"1.0"},{"version":"1.1"}],"linked_keg":null},
                {"name":"not-installed","installed":[],"desc":null}
            ],
            "casks":[
                {"name":["Foo"],"token":"foo","tap":"owner/tap","installed":"1.2,300",
                 "version":"1.5,400","artifacts":[
                    {"app":["Old.app"],"target":"/Applications/Foo.app"},
                    {"app":["Nested/Second.app"]},{"binary":["run"]}],
                 "depends_on":{"macos":{">=":["14"]},"formula":"foo"}},
                {"name":[],"token":"other","installed":null,"artifacts":null}
            ]
        }
        """#)
        XCTAssertEqual(items.map(\.id), ["f:owner/tap/foo", "f:lib", "f:not-installed", "c:owner/tap/foo", "c:other"])
        XCTAssertEqual(items.map(\.installed), ["1.0", "1.1", nil, "1.2,300", nil])
        XCTAssertEqual(items[0].version, "2.0_1")
        XCTAssertTrue(items[0].pinned && items[0].outdated)
        XCTAssertEqual(items[0].dependencies, ["lib"])
        XCTAssertEqual(items[0].caveats, "Restart service")
        XCTAssertEqual(items[3].apps, ["Foo.app", "Second.app"])
        XCTAssertEqual(items[3].dependencies, ["foo"])
        XCTAssertEqual(items[4].name, "other")
        XCTAssertEqual(try JSONDecoder().decode([BrewItem].self, from: JSONEncoder().encode(items)), items)
    }

    func testOutdatedGroupsByKindAndTap() throws {
        let outdated = try Catalog.parseOutdated(#"""
        {
            "formulae":[{"name":"foo","current_version":"1.0_1"},{"name":"owner/tap/foo","current_version":"2.0"}],
            "casks":[{"name":"foo","current_version":"3.0,123","installed_versions":["1.2,4"]}]
        }
        """#)
        XCTAssertEqual(outdated, ["f:foo": "1.0_1", "f:owner/tap/foo": "2.0", "c:foo": "3.0,123"])
        XCTAssertEqual(try Catalog.parseOutdated(#"{"formulae":[],"casks":[]}"#), [:])
    }

    func testServicesEmptyAndNullValues() throws {
        let services = try Catalog.parseServices(#"""
        [
            {"name":"redis","status":"started","user":"guest","file":"/tmp/redis.plist","exit_code":0},
            {"name":"postgresql@17","status":"none","user":null,"file":null}
        ]
        """#)
        XCTAssertEqual(services, [
            BrewService(name: "redis", status: "started", user: "guest", file: "/tmp/redis.plist"),
            BrewService(name: "postgresql@17", status: "none", user: "", file: "")
        ])
        XCTAssertEqual(try Catalog.parseServices("[]"), [])
    }

    func testRejectsMalformedResponses() {
        XCTAssertThrowsError(try Catalog.parseInfo("this isn't JSON"))
        XCTAssertThrowsError(try Catalog.parseInfo(#"{"error":"unknown"}"#))
        XCTAssertThrowsError(try Catalog.parseOutdated(#"{"formulae":{}}"#))
        XCTAssertThrowsError(try Catalog.parseServices("{}"))
    }
}
