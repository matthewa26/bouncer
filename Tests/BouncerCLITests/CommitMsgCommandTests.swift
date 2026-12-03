import XCTest
import BouncerCore
import Foundation

/// A throwaway git repository with curl-like commit rules, for running `bouncer commit-msg` and its hook.
private struct CommitRepo {
    /// The scratch directory holding the repository and a home directory; removed by `remove()`.
    let work: URL

    /// The repository root.
    var root: URL { work.appendingPathComponent("repo") }

    /// The home directory commands run with, so the user's own settings stay out of the test.
    var home: URL { work.appendingPathComponent("home") }

    /// Commit rules like a project with `area: description` subjects might set, every one an error.
    static let config = """
        { "rules": {
          "commit-subject-format": { "severity": "error", "params": {
            "pattern": "^[a-z0-9][a-z0-9_./+-]*: [a-z]", "hint": "area: lower-case description" } },
          "commit-subject-period": { "severity": "error" },
          "commit-imperative-mood": { "severity": "error" },
          "commit-blank-line": { "severity": "error" },
          "commit-trailers": { "severity": "error", "params": { "forbidden": ["Signed-off-by"] } },
          "commit-email": { "severity": "error", "params": { "allow": ["users.noreply.github.com"] } }
        } }
        """

    /// Creates the repository with the config committed.
    init() throws {
        work = FileManager.default.temporaryDirectory.appendingPathComponent("bouncer-commitmsg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try git(["init", "-q"])
        try git(["config", "user.email", "test@example.com"])
        try git(["config", "user.name", "Test"])
        try Self.config.write(to: root.appendingPathComponent(".bouncer"), atomically: true, encoding: .utf8)
        try git(["add", "-A"])
        _ = try commit("build: add the config")
    }

    /// The environment for child processes: the fixture's home, and the built `bouncer` first on `PATH`.
    var environment: [String: String] {
        let base = ProcessInfo.processInfo.environment
        #if os(Windows)
        let separator = ";"
        #else
        let separator = ":"
        #endif
        let path = BouncerBinary.productsDirectory.path + separator + (base["PATH"] ?? "")
        return base.merging(["HOME": home.path, "USERPROFILE": home.path, "PATH": path]) { $1 }
    }

    /// Runs a program in the repository.
    func run(_ executable: URL, _ arguments: [String], input: String? = nil) throws -> (status: Int32, output: String) {
        let process = Process()
        let output = Pipe()
        let stdin = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = root
        process.environment = environment
        process.standardOutput = output
        process.standardError = output
        process.standardInput = stdin
        try process.run()
        stdin.fileHandleForWriting.write(Data((input ?? "").utf8))
        try stdin.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// Runs `bouncer` in the repository.
    func bouncer(_ arguments: [String], input: String? = nil) throws -> (status: Int32, output: String) {
        try run(try BouncerBinary.url(), arguments, input: input)
    }

    /// Runs git in the repository, failing on a non-zero exit.
    @discardableResult
    func git(_ arguments: [String]) throws -> String {
        let git = URL(fileURLWithPath: try XCTUnwrap(ExecutableLocator.path(of: "git")))
        let result = try run(git, arguments)
        guard result.status == 0 else { throw EndToEndFailure("git \(arguments) failed: \(result.output)") }
        return result.output
    }

    /// Makes an empty commit, returning git's exit status and output, so a hook's refusal shows.
    func commit(_ message: String) throws -> (status: Int32, output: String) {
        let git = URL(fileURLWithPath: try XCTUnwrap(ExecutableLocator.path(of: "git")))
        return try run(git, ["-c", "commit.gpgsign=false", "commit", "-q", "--allow-empty", "-m", message])
    }

    /// Writes a file in the repository.
    func write(_ path: String, _ contents: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Reads a file in the repository.
    func read(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Deletes the scratch directory.
    func remove() {
        try? FileManager.default.removeItem(at: work)
    }
}

final class CommitMsgCommandTests: XCTestCase {
    func testChecksAMessageFileAndExitsNonZeroOnErrors() throws {
        let repo = try CommitRepo()
        defer { repo.remove() }
        try repo.write("bad.txt", "Fixed the parser.\nSigned-off-by: Sam <sam@example.org>\n# a comment\n")
        let bad = try repo.bouncer(["commit-msg", "bad.txt"])
        XCTAssertEqual(bad.status, 1, bad.output)
        for rule in ["commit-subject-format", "commit-subject-period", "commit-imperative-mood", "commit-blank-line",
                     "commit-email"] {
            XCTAssertTrue(bad.output.contains(rule), "\(rule) missing from \(bad.output)")
        }
        XCTAssertTrue(bad.output.contains("bad.txt:1:"), bad.output)
        try repo.write("good.txt", "parser: fix a crash on empty input\n\nCloses #12\n")
        let good = try repo.bouncer(["commit-msg", "good.txt"])
        XCTAssertEqual(good.status, 0, good.output)
    }

    func testReadsStandardInputAndPrintsJSON() throws {
        let repo = try CommitRepo()
        defer { repo.remove() }
        let result = try repo.bouncer(["commit-msg", "-", "--format", "json"], input: "lib: add a flag.\n")
        XCTAssertEqual(result.status, 1, result.output)
        XCTAssertTrue(result.output.contains("\"commit-subject-period\""), result.output)
        XCTAssertTrue(result.output.contains("<stdin>"), result.output)
    }

    func testChecksARangeOfCommits() throws {
        let repo = try CommitRepo()
        defer { repo.remove() }
        _ = try repo.commit("lib: add a flag")
        _ = try repo.commit("Updated the docs.")
        let hash = String(try repo.git(["rev-parse", "HEAD"]).prefix(12))
        let result = try repo.bouncer(["commit-msg", "--range", "HEAD~2..HEAD", "--format", "agent"])
        XCTAssertEqual(result.status, 1, result.output)
        XCTAssertTrue(result.output.contains(hash), result.output)
        XCTAssertTrue(result.output.contains("commit-imperative-mood"), result.output)
        XCTAssertEqual(try repo.bouncer(["commit-msg", "--range", "nope..HEAD"]).status, 2, "An unreadable range")
        XCTAssertNotEqual(try repo.bouncer(["commit-msg"]).status, 0, "Needs a file or --range")
    }

    func testInstalledHookBlocksBadCommitsAndIsNeverInstalledTwice() throws {
        #if os(Windows)
        throw XCTSkip("Git for Windows runs hooks through its own shell, which this test doesn't set up.")
        #endif
        let repo = try CommitRepo()
        defer { repo.remove() }
        let installed = try repo.bouncer(["configure", "--commit-msg"])
        XCTAssertTrue(installed.output.contains("Installed a commit-msg hook"), installed.output)
        XCTAssertTrue(try repo.bouncer(["configure", "--commit-msg"]).output.contains("already"))
        XCTAssertEqual(try repo.read(".git/hooks/commit-msg"), "#!/usr/bin/env sh\nbouncer commit-msg \"$1\"\n")
        let refused = try repo.commit("Fixed it.")
        XCTAssertNotEqual(refused.status, 0, refused.output)
        XCTAssertTrue(refused.output.contains("commit-subject-period"), refused.output)
        XCTAssertEqual(try repo.commit("lib: fix it").status, 0)
    }

    func testLeavesAnExistingPlainHookAloneAndAppendsToHusky() throws {
        let repo = try CommitRepo()
        defer { repo.remove() }
        try repo.write(".git/hooks/commit-msg", "#!/bin/sh\nexit 0\n")
        let skipped = try repo.bouncer(["configure", "--commit-msg"])
        XCTAssertTrue(skipped.output.contains("left alone"), skipped.output)
        XCTAssertEqual(try repo.read(".git/hooks/commit-msg"), "#!/bin/sh\nexit 0\n")
        try repo.write(".husky/commit-msg", "npx --no -- commitlint --edit \"$1\"")
        _ = try repo.bouncer(["configure", "--commit-msg"])
        XCTAssertEqual(try repo.read(".husky/commit-msg"),
                       "npx --no -- commitlint --edit \"$1\"\nbouncer commit-msg \"$1\"\n")
    }
}
