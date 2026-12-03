import ArgumentParser
import Foundation
import BouncerCore
import BouncerGit
import BouncerRules

/// Checks a commit message, or the messages of a range of commits, against the commit-message rules.
///
/// This is what a git `commit-msg` hook calls with the message file git hands it, and what CI calls with
/// `--range` to check a pull request's commits.
struct CommitMsgCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "commit-msg", abstract: "Check a commit message against the project's commit conventions.",
        discussion: """
            Run it from a git commit-msg hook as bouncer commit-msg "$1" (bouncer configure --commit-msg installs \
            one), pass - to read the message from standard input, or pass --range to check existing commits, such \
            as a pull request's in CI. The commit-* rules are configured in .bouncer's "rules" like any other rule; \
            only commit-blank-line runs until others are enabled. Comment lines and everything below git's scissors \
            line are ignored, and fixup!, squash!, and amend! commits are skipped.
            """
    )

    @Argument(help: "The message file git passes a commit-msg hook, or - to read the message from standard input.")
    var file: String?

    @Option(help: "Check the messages of the commits in this git revision range instead, such as origin/main..HEAD.")
    var range: String?

    @Option(help: "The minimum severity that causes a non-zero exit.")
    var severityThreshold: Severity = .error

    @Option(help: "An explicit .bouncer path, overriding the layered config resolution.")
    var config: String?

    @Option(help: "Apply a bundled preset, such as kirby, as the base config layer.")
    var profile: String?

    @Option(help: "console, table, json, html, xcode, or agent; every format prints to standard output.")
    var format: OutputFormat = .console

    @Option(help: "verbose, normal, quiet, or condensed.")
    var verbosity: OutputVerbosity?

    /// How many characters of a commit's hash name it in `--range` findings.
    static let shortHashLength = 12

    /// The name findings give a message read from standard input.
    static let standardInputName = "<stdin>"

    /// The exit code when the message file or range can't be read, apart from the 1 that findings exit with.
    static let unreadableExitCode: Int32 = 2

    /// A message file or revision range that couldn't be read.
    struct Unreadable: Error {
        /// What couldn't be read.
        let description: String
    }

    /// Checks that exactly one source of messages was given.
    ///
    /// - Throws: `ValidationError` when both or neither of a message file and `--range` were given.
    func validate() throws {
        guard (file == nil) != (range == nil) else {
            throw ValidationError("Give a commit message file (or - for standard input), or --range, but not both.")
        }
    }

    /// Resolves config, checks the messages, prints the report, and exits with the mapped code.
    ///
    /// - Throws: `ExitCode` on completion, or an error when the config, message file, or range can't be read.
    func run() throws {
        let repoRoot = Self.repoRoot()
        let merged = try ConfigResolver.resolve(repoRoot: repoRoot, profile: profile, explicitPath: config).merged
        let result = try check(repoRoot: repoRoot, ruleSettings: merged.resolvedRuleSettings())
        let reporter = ReporterFactory.make(format: format, repoRoot: repoRoot)
        print(reporter.report(result, verbosity: verbosity ?? merged.output?.verbosity ?? .normal))
        throw ExitCode(ExitCodeMapper.exitCode(for: result, threshold: severityThreshold))
    }

    /// Runs the commit rules over every message this invocation checks.
    ///
    /// - Parameters:
    ///   - repoRoot: The repository root.
    ///   - ruleSettings: Resolved settings for every configured rule.
    /// - Returns: The findings, as a result the reporters render.
    /// - Throws: `ExitCode(2)`, after saying why, when the message file or range can't be read.
    private func check(repoRoot: URL, ruleSettings: [String: RuleSettings]) throws -> AnalysisResult {
        let messages: [CommitMessage]
        do { messages = try self.messages(repoRoot: repoRoot) } catch let failure as Unreadable {
            FileHandle.standardError.write(Data("bouncer: \(failure.description)\n".utf8))
            throw ExitCode(Self.unreadableExitCode)
        }
        let findings = messages.flatMap {
            CommitRules.findings(in: $0, ruleSettings: ruleSettings)
        }
        return AnalysisResult(findings: findings, coverage: nil)
    }

    /// Reads the messages this invocation checks.
    ///
    /// - Parameter repoRoot: The repository root.
    /// - Returns: The message file's or standard input's message, or each commit's in `--range`.
    /// - Throws: `Unreadable` when the file or range can't be read.
    private func messages(repoRoot: URL) throws -> [CommitMessage] {
        if let range { return try Self.rangeMessages(range, repoRoot: repoRoot) }
        let comment = GitCommitMessages.commentCharacter(in: repoRoot) ?? CommitMessage.defaultCommentCharacter
        return [CommitMessage(text: try messageText(), file: messageURL(repoRoot: repoRoot), commentCharacter: comment)]
    }

    /// Reads every commit message in a revision range. Their findings name each commit by its short hash.
    ///
    /// - Parameters:
    ///   - range: The revision range.
    ///   - repoRoot: The repository root.
    /// - Returns: The commits' messages, newest first.
    /// - Throws: `Unreadable` when git can't read the range.
    private static func rangeMessages(_ range: String, repoRoot: URL) throws -> [CommitMessage] {
        guard let commits = GitCommitMessages.messages(in: range, repoRoot: repoRoot) else {
            throw Unreadable(description: "git couldn't read the commits in \(range).")
        }
        return commits.map { commit in
            let file = repoRoot.appendingPathComponent(String(commit.hash.prefix(shortHashLength)))
            return CommitMessage(text: commit.message, file: file, commentCharacter: nil)
        }
    }

    /// Reads the message from the file or standard input.
    ///
    /// - Returns: The message text.
    /// - Throws: `Unreadable` when the file can't be read as UTF-8.
    private func messageText() throws -> String {
        guard let file, file != "-" else {
            return String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        }
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else {
            throw Unreadable(description: "can't read the commit message file \(file).")
        }
        return text
    }

    /// Where findings say the message came from.
    ///
    /// - Parameter repoRoot: The repository root, under which standard input is named.
    /// - Returns: The message file's location, or `<stdin>` under the repository root.
    private func messageURL(repoRoot: URL) -> URL {
        guard let file, file != "-" else { return repoRoot.appendingPathComponent(Self.standardInputName) }
        return URL(fileURLWithPath: file)
    }

    /// The repository the current directory is in, or the current directory outside one.
    ///
    /// Standardized, as reports standardize the paths they show relative to it, so the `<stdin>` and commit-hash
    /// names findings use, which aren't real files, stay under it (on macOS, `/tmp` and `/private/tmp` differ).
    ///
    /// - Returns: The repository root.
    private static func repoRoot() -> URL {
        let current = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return (GitRepoLocator.repoRoot(startingAt: current) ?? current).standardizedFileURL
    }
}
