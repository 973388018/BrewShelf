import Darwin
import Foundation
import os

enum BrewAction: Hashable, Sendable {
    case version, installed, outdated, services, taps, update, doctor
    case cleanupPreview, cleanup, autoremovePreview, autoremove, config
    case info(String, Bool), install(String, Bool), reinstall(String, Bool)
    case upgrade(String, Bool), uninstall(String, Bool), pin(String, Bool), unpin(String, Bool)
    case dryRun(String, Bool), service(String, String), tap(String), untap(String)

    var command: String {
        guard let arguments = try? arguments() else { return "无效的 Homebrew 命令参数" }
        return (["brew"] + arguments).joined(separator: " ")
    }

    func arguments() throws -> [String] {
        func package(_ name: String) throws -> String {
            let parts = name.split(separator: "/", omittingEmptySubsequences: false)
            guard (parts.count == 1 || (parts.count == 3 && Self.validTap(parts.prefix(2)))),
                  let token = parts.last, token.utf8.count <= 255,
                  token.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_.+-]*(?:@[A-Za-z0-9][A-Za-z0-9_.+-]*)?\z"#,
                              options: .regularExpression) != nil,
                  !token.contains(".."), !token.hasSuffix("."),
                  ![".rb", ".json", ".tar.gz"].contains(where: token.lowercased().hasSuffix)
            else { throw BrewProcessError.invalidPackage }
            return name
        }

        func named(_ prefix: [String], _ name: String, _ cask: Bool) throws -> [String] {
            prefix + [cask ? "--cask" : "--formula", try package(name)]
        }

        switch self {
        case .version: return ["--version"]
        case .installed: return ["info", "--json=v2", "--installed"]
        case .outdated: return ["outdated", "--json=v2", "--greedy-auto-updates"]
        case .services: return ["services", "list", "--json"]
        case .taps: return ["tap"]
        case .update: return ["update"]
        case .doctor: return ["doctor"]
        case .config: return ["config"]
        case .cleanupPreview: return ["cleanup", "--dry-run"]
        case .cleanup: return ["cleanup"]
        case .autoremovePreview: return ["autoremove", "--dry-run"]
        case .autoremove: return ["autoremove"]
        case let .info(name, cask): return try named(["info", "--json=v2"], name, cask)
        case let .install(name, cask): return try named(["install"], name, cask)
        case let .dryRun(name, cask): return try named(["install", "--dry-run"], name, cask)
        case let .reinstall(name, cask): return try named(["reinstall"], name, cask)
        case let .upgrade(name, cask): return try named(["upgrade"], name, cask)
        case let .uninstall(name, cask): return try named(["uninstall"], name, cask)
        case let .pin(name, cask): return try named(["pin"], name, cask)
        case let .unpin(name, cask): return try named(["unpin"], name, cask)
        case let .service(name, operation):
            guard ["start", "stop", "restart", "run", "kill"].contains(operation)
            else { throw BrewProcessError.invalidService }
            return ["services", operation, try package(name)]
        case let .tap(name), let .untap(name):
            guard Self.validTap(name.split(separator: "/", omittingEmptySubsequences: false)[...])
            else { throw BrewProcessError.invalidTap }
            return [self == .tap(name) ? "tap" : "untap", name]
        }
    }

    private static func validTap(_ parts: ArraySlice<Substring>) -> Bool {
        parts.count == 2 && parts.allSatisfy {
            $0.utf8.count <= 255 && !$0.contains("..") && !$0.hasSuffix(".") &&
            $0.range(of: #"\A[A-Za-z0-9][A-Za-z0-9_.-]*\z"#, options: .regularExpression) != nil
        }
    }

    // Long builds and downloads must not be interrupted by the query deadline.
    fileprivate var timeout: TimeInterval? {
        switch self {
        case .version, .config, .taps, .services: return 30
        case .installed, .outdated, .info, .doctor, .cleanupPreview, .autoremovePreview, .dryRun: return 180
        default: return nil
        }
    }
}

struct BrewResponse: Sendable {
    let stdout: String
    let stderr: String
    let code: Int32
    var success: Bool { code == 0 }
}

enum BrewProcessError: LocalizedError {
    case missingExecutable, invalidPackage, invalidTap, invalidService, timedOut

    var errorDescription: String? {
        switch self {
        case .missingExecutable: return "未在 /opt/homebrew/bin 或 /usr/local/bin 找到可运行的 brew。"
        case .invalidPackage: return "请使用软件名或“作者/仓库/软件名”，不支持路径、网址或额外选项。"
        case .invalidTap: return "请使用“作者/仓库”格式的仓库名称。"
        case .invalidService: return "不支持这项服务操作。"
        case .timedOut: return "Homebrew 查询超时，已停止等待。请稍后重试。"
        }
    }
}

enum BrewProcess {
    static var executable: String? {
        #if arch(arm64)
        let candidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        #else
        let candidates = ["/usr/local/bin/brew", "/opt/homebrew/bin/brew"]
        #endif
        return candidates.first(where: FileManager.default.isExecutableFile(atPath:))
    }

    static func run(_ action: BrewAction, onOutput: (@Sendable (String) -> Void)? = nil) async throws -> BrewResponse {
        try Task.checkCancellation()
        let arguments = try action.arguments()
        guard let executable else { throw BrewProcessError.missingExecutable }
        return try await launch(executable: executable, arguments: arguments, timeout: action.timeout, onOutput: onOutput)
    }

    // Isolated test programs use this same transport without invoking a Homebrew write command.
    static func launch(executable: String, arguments: [String], timeout: TimeInterval?,
                       onOutput: (@Sendable (String) -> Void)? = nil) async throws -> BrewResponse {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        let process = Process()
                        let url = URL(fileURLWithPath: executable)
                        process.executableURL = url
                        process.arguments = arguments
                        process.environment = environment(bin: url.deletingLastPathComponent().path)
                        process.standardInput = FileHandle.nullDevice
                        let output = Pipe(), errors = Pipe()
                        process.standardOutput = output
                        process.standardError = errors
                        guard !cancelled.withLock({ $0 }) else { throw CancellationError() }
                        try process.run()
                        return try drain(process, output: output, errors: errors, timeout: timeout,
                                         cancelled: cancelled, onOutput: onOutput)
                    })
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private static func environment(bin: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = bin + ":" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        env["LC_ALL"] = "en_US.UTF-8"
        env["NONINTERACTIVE"] = "1"
        env["GIT_TERMINAL_PROMPT"] = "0"
        for flag in ["NO_AUTO_UPDATE", "NO_INSTALL_CLEANUP", "NO_INSTALL_UPGRADE",
                     "NO_INSTALLED_DEPENDENTS_CHECK", "NO_AUTOREMOVE", "NO_SUDO", "NO_ASK",
                     "NO_ANALYTICS", "NO_ENV_HINTS", "NO_COLOR"] {
            env["HOMEBREW_" + flag] = "1"
        }
        return env
    }

    // poll multiplexes both pipes on one background queue. Never wait for exit
    // before draining them: brew can block writing either descriptor.
    private static func drain(_ process: Process, output: Pipe, errors: Pipe, timeout: TimeInterval?,
                              cancelled: OSAllocatedUnfairLock<Bool>,
                              onOutput: (@Sendable (String) -> Void)?) throws -> BrewResponse {
        var descriptors = [output, errors].map {
            pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        }
        var streams = [StreamBuffer(), StreamBuffer()]
        var bytes = [UInt8](repeating: 0, count: 32_768)
        let deadline = timeout.map { ProcessInfo.processInfo.systemUptime + $0 }
        var stopReason: Error?
        var stopTime: TimeInterval?
        var drainDeadline: TimeInterval?
        let pid = process.processIdentifier
        let target = getpgid(pid) == pid ? -pid : pid

        while true {
            let now = ProcessInfo.processInfo.systemUptime
            let exited = !process.isRunning
            if cancelled.withLock({ $0 }) {
                stopReason = CancellationError()
            } else if !exited, let deadline, now >= deadline {
                stopReason = BrewProcessError.timedOut
            }
            if stopReason != nil {
                guard process.isRunning else { break }
                if let stopTime {
                    if now - stopTime >= 2 {
                        kill(target, SIGKILL)
                        process.waitUntilExit()
                        break
                    }
                } else {
                    kill(target, SIGINT)
                    stopTime = now
                }
            }

            // A detached helper may inherit the pipes. After brew exits, drain
            // already buffered data without waiting for the helper to close them.
            if exited {
                if let drainDeadline, now >= drainDeadline { break }
                if drainDeadline == nil { drainDeadline = now + 2 }
            }
            let ready = poll(&descriptors, nfds_t(descriptors.count), exited ? 0 : 50)
            if exited && ready == 0 { break }
            if ready < 0 && errno != EINTR {
                stopReason = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            guard ready > 0 else { continue }
            for i in descriptors.indices where descriptors[i].revents != 0 {
                let size = read(descriptors[i].fd, &bytes, bytes.count)
                if size > 0 {
                    streams[i].data.append(contentsOf: bytes.prefix(size))
                    streams[i].emit(onOutput)
                } else if size == 0 {
                    descriptors[i].fd = -1
                } else if errno != EINTR && errno != EAGAIN {
                    stopReason = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    descriptors[i].fd = -1
                }
            }
        }
        if let stopReason { throw stopReason }
        for i in streams.indices { streams[i].emit(onOutput, final: true) }
        return BrewResponse(stdout: String(decoding: streams[0].data, as: UTF8.self),
                            stderr: String(decoding: streams[1].data, as: UTF8.self),
                            code: process.terminationStatus)
    }

    private struct StreamBuffer {
        var data = Data()
        private var sent = 0

        // A read can end inside a UTF-8 scalar. Retain its prefix on this stream only.
        mutating func emit(_ callback: (@Sendable (String) -> Void)?, final: Bool = false) {
            guard let callback, sent < data.count else { return }
            var end = data.count
            if !final {
                var start = end - 1
                while start > sent && end - start < 4 && data[start] & 0xC0 == 0x80 { start -= 1 }
                let lead = data[start]
                let length = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : lead >= 0xC0 ? 2 : 1
                if end - start < length { end = start }
            }
            guard sent < end else { return }
            callback(String(decoding: data[sent..<end], as: UTF8.self))
            sent = end
        }
    }
}
