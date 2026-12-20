import Foundation

struct BrewItem: Identifiable, Hashable, Sendable, Codable {
    var token: String
    var isCask: Bool
    var name = ""
    var desc = ""
    var version = ""
    var homepage = ""
    var installed: String? = nil
    var pinned = false
    var outdated = false
    var disabled = false
    var license = ""
    var dependencies: [String] = []
    var caveats = ""
    var apps: [String] = []
    var tap = ""
    var aliases: [String] = []

    var id: String { (isCask ? "c:" : "f:") + token }
}

struct BrewService: Identifiable, Sendable, Hashable {
    var name: String
    var status: String
    var user: String
    var file: String

    var id: String { name }
}

enum Catalog {
    private typealias Record = [String: Any]

    private enum Failure: LocalizedError {
        case noCache, invalidResponse
        var errorDescription: String? {
            switch self {
            case .noCache: return "没有可用的 Homebrew 目录缓存，请刷新软件目录。"
            case .invalidResponse: return "无法识别 Homebrew 返回的数据。"
            }
        }
    }

    static func loadCached() throws -> [BrewItem] {
        let path = ProcessInfo.processInfo.environment["HOMEBREW_CACHE"]
        let cache = path.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/Homebrew")
        return try loadCached(from: cache.appendingPathComponent("api"))
    }

    static func loadCached(from directory: URL) throws -> [BrewItem] {
        let internalDir = directory.appendingPathComponent("internal")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: internalDir, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        // Native and Rosetta installations can share ~/Library/Caches/Homebrew.
        func matchesArchitecture(_ url: URL) -> Bool {
            #if arch(arm64)
            return url.lastPathComponent.hasPrefix("packages.arm64_")
            #else
            return !url.lastPathComponent.hasPrefix("packages.arm64_")
            #endif
        }
        let packages = files.filter {
            $0.lastPathComponent.hasPrefix("packages.") &&
            ($0.lastPathComponent.hasSuffix(".jws.json.payload") || $0.lastPathComponent.hasSuffix(".jws.json"))
        }.sorted {
            if matchesArchitecture($0) != matchesArchitecture($1) { return matchesArchitecture($0) }
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a == b ? $0.pathExtension == "payload" && $1.pathExtension != "payload" : a > b
        }

        // Homebrew 7 indexes both kinds by token. Older releases cache one array per kind.
        var formulae: [BrewItem] = []
        var casks: [BrewItem] = []
        let today = currentDay()
        for url in packages {
            guard let root = try? cacheJSON(at: url) as? Record else { continue }
            if formulae.isEmpty {
                formulae = cachedItems(root["formulae"], cask: false, today: today)
                addAliases(root["formula_aliases"], to: &formulae)
                addAliases(root["formula_renames"], to: &formulae)
            }
            if casks.isEmpty {
                casks = cachedItems(root["casks"], cask: true, today: today)
                addAliases(root["cask_renames"], to: &casks)
            }
            if !formulae.isEmpty && !casks.isEmpty { break }
        }

        func legacy(_ kind: String, cask: Bool) -> [BrewItem] {
            for suffix in [".jws.json.payload", ".jws.json", ".json"] {
                let url = directory.appendingPathComponent(kind + suffix)
                guard let json = try? cacheJSON(at: url) else { continue }
                let rows = (json as? Record)?[cask ? "casks" : "formulae"] ?? json
                let items = cachedItems(rows, cask: cask, today: today)
                if !items.isEmpty { return items }
            }
            for suffix in ["_names.txt", "_names.before.txt"] {
                let url = directory.appendingPathComponent(kind + suffix)
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let items = text.split(whereSeparator: \.isNewline).compactMap { line -> BrewItem? in
                    let token = line.trimmingCharacters(in: .whitespaces)
                    guard validToken(token) else { return nil }
                    return BrewItem(token: token, isCask: cask, name: token, tap: cask ? "homebrew/cask" : "homebrew/core")
                }
                if !items.isEmpty { return items }
            }
            return []
        }

        if formulae.isEmpty {
            formulae = legacy("formula", cask: false)
            let aliasesURL = directory.appendingPathComponent("formula_aliases.txt")
            if let text = try? String(contentsOf: aliasesURL, encoding: .utf8) {
                var aliases: [String: String] = [:]
                for line in text.split(whereSeparator: \.isNewline) {
                    let parts = line.split(separator: "|")
                    if parts.count == 2 { aliases[String(parts[0])] = String(parts[1]) }
                }
                addAliases(aliases, to: &formulae)
            }
        }
        if casks.isEmpty { casks = legacy("cask", cask: true) }
        guard !formulae.isEmpty || !casks.isEmpty else { throw Failure.noCache }
        var seen = Set<String>()
        return (casks + formulae).filter { seen.insert($0.id).inserted }.sorted { $0.token < $1.token }
    }

    private static func cacheJSON(at url: URL) throws -> Any {
        var data = try Data(contentsOf: url, options: .mappedIfSafe)
        // The first line of a .payload file contains bookkeeping for the source file.
        if url.pathExtension == "payload", let end = data.prefix(8192).firstIndex(of: 10),
           let header = try? JSONSerialization.jsonObject(with: data[..<end]) as? Record,
           header["signature"] != nil || header["source_size"] != nil || header["protected"] != nil {
            data = data[(end + 1)...]
        }
        let json = try JSONSerialization.jsonObject(with: data)
        if let payload = (json as? Record)?["payload"] as? String {
            return try JSONSerialization.jsonObject(with: Data(payload.utf8))
        }
        return json
    }

    private static func cachedItems(_ object: Any?, cask: Bool, today: String) -> [BrewItem] {
        if let rows = object as? Record {
            return rows.compactMap { key, value in
                guard let row = value as? Record else { return nil }
                return item(row, cask: cask, key: key, today: today)
            }
        }
        return (object as? [Record] ?? []).compactMap { item($0, cask: cask, today: today) }
    }

    private static func addAliases(_ mapping: Any?, to items: inout [BrewItem]) {
        guard let map = mapping as? [String: String], !map.isEmpty else { return }
        var aliases: [String: [String]] = [:]
        for (alias, token) in map { aliases[token, default: []].append(alias) }
        for index in items.indices {
            guard let names = aliases[items[index].token] else { continue }
            for name in names.sorted() where !items[index].aliases.contains(name) {
                items[index].aliases.append(name)
            }
        }
    }

    static func parseInfo(_ json: String) throws -> [BrewItem] {
        let today = currentDay()
        return try records(json).compactMap { item($0.row, cask: $0.cask, today: today) }
    }

    static func parseOutdated(_ json: String) throws -> [String: String] {
        var result: [String: String] = [:]
        for (row, cask) in try records(json) {
            guard let name = row["name"] as? String ?? row["token"] as? String,
                  let token = identifier(row, cask: cask, name: name),
                  let version = row["current_version"] as? String else { continue }
            result[(cask ? "c:" : "f:") + token] = version
        }
        return result
    }

    private static func records(_ json: String) throws -> [(row: Record, cask: Bool)] {
        guard let root = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? Record,
              root["formulae"] != nil || root["casks"] != nil else { throw Failure.invalidResponse }
        var result: [(Record, Bool)] = []
        for (key, cask) in [("formulae", false), ("casks", true)] {
            guard let value = root[key] else { continue }
            guard let rows = value as? [Record] else { throw Failure.invalidResponse }
            result.append(contentsOf: rows.map { ($0, cask) })
        }
        return result
    }

    static func parseServices(_ json: String) throws -> [BrewService] {
        guard let rows = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Record] else {
            throw Failure.invalidResponse
        }
        return rows.compactMap { row in
            guard let name = row["name"] as? String, validToken(name) else { return nil }
            return BrewService(name: name, status: row["status"] as? String ?? "unknown",
                               user: row["user"] as? String ?? "", file: row["file"] as? String ?? "")
        }
    }

    private static func validToken(_ token: String) -> Bool {
        let components = token.split(separator: "/", omittingEmptySubsequences: false)
        return (components.count == 1 || components.count == 3) && components.allSatisfy { part in
            guard let first = part.first, first != "-", first != "." else { return false }
            return part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "@+_.-".contains($0)) }
        }
    }

    private static func identifier(_ row: Record, cask: Bool, name: String) -> String? {
        let official = cask ? "homebrew/cask" : "homebrew/core"
        let tap = row["tap"] as? String ?? row["tap_string"] as? String ?? official
        var token = row[cask ? "full_token" : "full_name"] as? String ?? name
        if token.hasPrefix(official + "/") {
            token = String(token.dropFirst(official.count + 1))
        } else if !tap.isEmpty && tap != official && !token.contains("/") {
            token = tap + "/" + token
        }
        return validToken(token) ? token : nil
    }

    private static func item(_ row: Record, cask: Bool, key: String? = nil, today: String) -> BrewItem? {
        guard let shortName = key ?? row[cask ? "token" : "name"] as? String,
              let token = identifier(row, cask: cask, name: shortName) else { return nil }
        let names = strings(row["names"] ?? row["name"])
        let defaultTap = token.contains("/") ? token.split(separator: "/").prefix(2).joined(separator: "/")
            : (cask ? "homebrew/cask" : "homebrew/core")
        let tap = row["tap"] as? String ?? row["tap_string"] as? String ?? defaultTap
        var result = BrewItem(token: token, isCask: cask, name: names.first ?? shortName,
                              desc: row["desc"] as? String ?? "", homepage: row["homepage"] as? String ?? "", tap: tap)
        result.pinned = row["pinned"] as? Bool ?? false
        result.outdated = row["outdated"] as? Bool ?? false
        let disable = row["disable_args"] as? Record
        let disabledOn = disable?[":date"] as? String ?? disable?["date"] as? String ?? row["disable_date"] as? String
        result.disabled = (row["incompatible"] as? Bool == true) ||
            (row["disabled"] as? Bool ?? (disabledOn.map { $0.count == 10 && $0 <= today } ?? false))
        result.license = license(row["license"])
        result.caveats = row["caveats"] as? String ?? row["raw_caveats"] as? String ?? ""
        result.installed = row["installed"] as? String
        if result.installed == "" { result.installed = nil }

        if cask {
            result.aliases = Array(names.dropFirst()) + strings(row["old_tokens"])
            result.version = row["version"] as? String ?? ""
            result.apps = applications(row)
            if let deps = (row["depends_on"] ?? row["depends_on_args"]) as? Record {
                result.dependencies = ["formula", "cask"].flatMap { strings(deps[$0] ?? deps[":" + $0]) }
            }
            #if arch(arm64)
            if row["caveats_rosetta"] as? Bool == true {
                result.caveats += (result.caveats.isEmpty ? "" : "\n") + "运行此软件需要 Rosetta 2。"
            }
            #endif
        } else {
            result.aliases = strings(row["aliases"]) + strings(row["oldnames"])
            let versions = row["versions"] as? Record
            result.version = row["stable_version"] as? String ?? versions?["stable"] as? String
                ?? versions?["head"] as? String ?? ""
            if let revision = row["revision"] as? Int, revision > 0, !result.version.isEmpty {
                result.version += "_\(revision)"
            }
            if let kegs = row["installed"] as? [Record] {
                result.installed = row["linked_keg"] as? String ?? kegs.last?["version"] as? String
            }
            if let deps = row["stable_dependencies"] as? [Any] {
                // Homebrew's compact format mixes package names, build/test dependencies and OS constraints.
                for dependency in deps {
                    if let name = dependency as? String {
                        result.dependencies.append(name)
                    } else if let entry = dependency as? Record {
                        for (name, kind) in entry where !name.hasPrefix(":") && strings(kind).contains(":no_linkage") {
                            result.dependencies.append(name)
                        }
                    }
                }
            } else {
                result.dependencies = strings(row["dependencies"])
                for name in strings(row["no_linkage_dependencies"]) where !result.dependencies.contains(name) {
                    result.dependencies.append(name)
                }
            }
        }
        return result
    }

    private static func applications(_ row: Record) -> [String] {
        var apps: [String] = []
        for artifact in (row["artifacts"] ?? row["raw_artifacts"]) as? [Any] ?? [] {
            var source: Any?
            var target: String?
            if let spec = artifact as? Record, let app = spec["app"] {
                source = app
                target = spec["target"] as? String
            } else if let parts = artifact as? [Any], parts.first as? String == ":app", parts.count > 1 {
                source = parts[1]
                target = (parts.last as? Record)?[":target"] as? String
            } else { continue }
            let args = source as? [Any]
            let options = args?.last as? Record
            let path = target ?? options?["target"] as? String ?? options?[":target"] as? String
                ?? args?.first as? String ?? source as? String
            if let file = path?.split(separator: "/").last, file.lowercased().hasSuffix(".app") {
                apps.append(String(file))
            }
        }
        return apps
    }

    private static func strings(_ value: Any?) -> [String] {
        if let string = value as? String { return string.isEmpty ? [] : [string] }
        return value as? [String] ?? []
    }

    private static func license(_ value: Any?) -> String {
        if let string = value as? String { return string }
        guard let record = value as? Record, let (key, children) = record.first else { return "" }
        if let values = children as? [Any] {
            let parts = values.map { child -> String in
                let part = license(child)
                return part.contains(" AND ") || part.contains(" OR ") ? "(\(part))" : part
            }
            return parts.joined(separator: key.hasSuffix("any_of") ? " OR " : " AND ")
        }
        if let options = children as? Record, let exception = (options[":with"] ?? options["with"]) as? String {
            return "\(key) WITH \(exception)"
        }
        return key
    }

    private static func currentDay() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
