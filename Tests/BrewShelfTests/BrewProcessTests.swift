import Foundation
import XCTest
import os
@testable import BrewShelf

final class BrewProcessTests: XCTestCase {
    func testCommandsMatchConfirmationAndKeepThePackageType() throws {
        let commands: [(BrewAction, [String])] = [
            (.version, ["--version"]),
            (.installed, ["info", "--json=v2", "--installed"]),
            (.outdated, ["outdated", "--json=v2", "--greedy-auto-updates"]),
            (.services, ["services", "list", "--json"]),
            (.taps, ["tap"]),
            (.update, ["update"]),
            (.doctor, ["doctor"]),
            (.config, ["config"]),
            (.cleanupPreview, ["cleanup", "--dry-run"]),
            (.cleanup, ["cleanup"]),
            (.autoremovePreview, ["autoremove", "--dry-run"]),
            (.autoremove, ["autoremove"]),
            (.info("libsigc++", false), ["info", "--json=v2", "--formula", "libsigc++"]),
            (.install("foo/bar/font-demo", true), ["install", "--cask", "foo/bar/font-demo"]),
            (.reinstall("python@3.13", false), ["reinstall", "--formula", "python@3.13"]),
            (.upgrade("firefox@beta", true), ["upgrade", "--cask", "firefox@beta"]),
            (.uninstall("foo", false), ["uninstall", "--formula", "foo"]),
            (.pin("example", true), ["pin", "--cask", "example"]),
            (.unpin("example", false), ["unpin", "--formula", "example"]),
            (.dryRun("wget", false), ["install", "--dry-run", "--formula", "wget"]),
            (.dryRun("iina+", true), ["install", "--dry-run", "--cask", "iina+"]),
            (.service("postgresql@17", "restart"), ["services", "restart", "postgresql@17"]),
            (.tap("some-org/repo"), ["tap", "some-org/repo"]),
            (.untap("some-org/repo"), ["untap", "some-org/repo"])
        ]
        for (action, expected) in commands {
            XCTAssertEqual(try action.arguments(), expected)
            XCTAssertEqual(action.command, (["brew"] + expected).joined(separator: " "))
        }
    }

    func testRejectsOptionsPathsURLsAndMultipleTargetsBeforeLaunch() async {
        for name in ["", " ", "foo bar", "-v", "--all", "foo\n", "foo\0bar", "a;b", "$(true)",
                     "user/repo", "a//b", "a/b/../c", "a/b/--all", "../repo/name", "/tmp/demo",
                     "http://example.org", "local.rb", "local.json", ".", "..", "软件"] {
            XCTAssertThrowsError(try BrewAction.upgrade(name, true).arguments(), name)
            XCTAssertThrowsError(try BrewAction.install(name, false).arguments(), name)
        }
        for tap in ["org", "org/", "/repo", "--force/x", "a/..", "a/b/c", "user/repo\n"] {
            XCTAssertThrowsError(try BrewAction.tap(tap).arguments())
            XCTAssertThrowsError(try BrewAction.untap(tap).arguments())
        }
        XCTAssertThrowsError(try BrewAction.service("--all", "stop").arguments())
        XCTAssertThrowsError(try BrewAction.service("redis", "cleanup").arguments())
        XCTAssertFalse(BrewAction.install("name\nspoofed", true).command.contains("spoofed"))
        do {
            _ = try await BrewProcess.run(.info("--all", true))
            XCTFail("无效参数必须在运行前返回错误")
        } catch BrewProcessError.invalidPackage {} catch { XCTFail("\(error)") }
    }

    func testEnvironmentAndClosedInputAreChildOnly() async throws {
        let original = ProcessInfo.processInfo.environment
        let result = try await BrewProcess.launch(
            executable: "/usr/bin/perl",
            arguments: ["-e", #"""
            exit 2 if defined(<STDIN>);
            for (qw(NO_AUTO_UPDATE NO_INSTALL_CLEANUP NO_INSTALL_UPGRADE NO_INSTALLED_DEPENDENTS_CHECK
                    NO_AUTOREMOVE NO_SUDO NO_ASK NO_ANALYTICS)) {
              die $_ unless $ENV{"HOMEBREW_$_"} eq "1";
            }
            print $ENV{"GIT_TERMINAL_PROMPT"};
            """#], timeout: 5
        )
        XCTAssertTrue(result.success, result.stderr)
        XCTAssertEqual(result.stdout, "0")
        XCTAssertTrue(ProcessInfo.processInfo.environment == original)
    }

    func testConcurrentPipesSplitUTF8AndFailureStatus() async throws {
        let log = OSAllocatedUnfairLock(initialState: "")
        // These writes exceed the pipe capacity. Split Chinese and emoji bytes across reads.
        let result = try await BrewProcess.launch(
            executable: "/usr/bin/perl",
            arguments: ["-e", #"""
            $|=1;
            print "\xe4"; print STDERR "\xf0\x9f";
            select(undef, undef, undef, 0.1);
            print STDERR "\x8d\xba", "e" x 262144;
            print "\xb8\xad", "o" x 262144;
            exit 23;
            """#], timeout: 10, onOutput: { part in log.withLock { $0 += part } }
        )
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.code, 23)
        XCTAssertEqual(result.stdout, "中" + String(repeating: "o", count: 262144))
        XCTAssertEqual(result.stderr, "🍺" + String(repeating: "e", count: 262144))
        let text = log.withLock { $0 }
        XCTAssertFalse(text.contains("�"))
        XCTAssertTrue(text.contains("中"))
        XCTAssertTrue(text.contains("🍺"))
        XCTAssertEqual(text.utf8.count, result.stdout.utf8.count + result.stderr.utf8.count)
    }

    func testTimeoutAndMissingExecutableThrow() async {
        do {
            _ = try await BrewProcess.launch(executable: "/bin/sleep", arguments: ["5"], timeout: 0.1)
            XCTFail("超时必须报告错误")
        } catch BrewProcessError.timedOut {} catch { XCTFail("\(error)") }
        do {
            _ = try await BrewProcess.launch(executable: "/nonexistent/brew", arguments: [], timeout: 1)
            XCTFail("无法启动必须报告错误")
        } catch {}
    }

    func testCancellationBeforeLaunch() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await BrewProcess.launch(executable: "/nonexistent/brew", arguments: [], timeout: 1)
        }
        do {
            _ = try await task.value
            XCTFail("已取消的任务不能启动进程")
        } catch is CancellationError {} catch { XCTFail("\(error)") }
    }

    func testCancellationWhileRunning() async throws {
        let started = expectation(description: "已收到子进程实时输出")
        let pid = OSAllocatedUnfairLock<pid_t?>(initialState: nil)
        let task = Task {
            try await BrewProcess.launch(executable: "/usr/bin/perl", arguments: ["-e", "$|=1; print $$; sleep 10;"],
                                         timeout: 5, onOutput: { text in
                pid.withLock { $0 = pid_t(text) }
                started.fulfill()
            })
        }
        await fulfillment(of: [started], timeout: 2)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("取消不能作为成功或普通退出码返回")
        } catch is CancellationError {} catch { XCTFail("\(error)") }
        let child = try XCTUnwrap(pid.withLock { $0 })
        XCTAssertEqual(kill(child, 0), -1, "取消返回时子进程应已终止")
    }

    func testClosedPipesDoNotHideDelayedExitCode() async throws {
        let result = try await BrewProcess.launch(
            executable: "/usr/bin/perl",
            arguments: ["-e", "close STDOUT; close STDERR; select(undef, undef, undef, 0.1); exit 43;"],
            timeout: 2
        )
        XCTAssertEqual(result.code, 43)
    }

    func testHelperInheritingPipesDoesNotDelayACompletedCommand() async throws {
        let result = try await BrewProcess.launch(
            executable: "/usr/bin/perl",
            arguments: ["-e", #"""
            my $pid = fork(); die unless defined($pid);
            if (!$pid) { select(undef, undef, undef, 1); exit 0; }
            print "done";
            """#],
            timeout: 0.5
        )
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.stdout, "done")
    }
}
