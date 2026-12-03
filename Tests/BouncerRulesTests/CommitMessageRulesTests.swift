import XCTest
import Foundation
@testable import BouncerCore
@testable import BouncerRules

final class CommitMessageTests: XCTestCase {
    private let file = URL(fileURLWithPath: "/repo/.git/COMMIT_EDITMSG")

    func testStripsCommentsScissorsAndSurroundingBlankLinesKeepingLineNumbers() {
        let text = "\n# leading comment\nparser: fix a crash\n\nBody text.\n# Please enter the message\n\n"
            + "# ------------------------ >8 ------------------------\ndiff --git a/x b/x\n"
        let message = CommitMessage(text: text, file: file)
        XCTAssertEqual(message.subject, CommitLine(number: 3, text: "parser: fix a crash"))
        XCTAssertEqual(message.lines.map(\.number), [3, 4, 5])
        XCTAssertEqual(message.kind, .regular)
    }

    func testHonorsACustomCommentCharacterAndNone() {
        let text = "; note\nlib: add a flag\n# not a comment\n"
        XCTAssertEqual(CommitMessage(text: text, file: file, commentCharacter: ";").lines.map(\.text),
                       ["lib: add a flag", "# not a comment"])
        XCTAssertEqual(CommitMessage(text: text, file: file, commentCharacter: nil).lines.count, 3)
    }

    func testClassifiesMergeRevertAndAutosquashSubjects() {
        XCTAssertEqual(CommitMessage(text: "Merge branch 'topic'", file: file).kind, .generated)
        XCTAssertEqual(CommitMessage(text: "Revert \"lib: add a flag\"", file: file).kind, .generated)
        XCTAssertEqual(CommitMessage(text: "fixup! lib: add a flag", file: file).kind, .autosquash)
        XCTAssertEqual(CommitMessage(text: "squash! lib: add a flag", file: file).kind, .autosquash)
        XCTAssertEqual(CommitMessage(text: "Mergeable: tidy up", file: file).kind, .regular)
    }

    func testFindsTheTrailerBlockOnlyBelowABlankLine() {
        let text = "lib: add a flag\n\nExplain it.\n\nCloses #12\nReviewed-by: Sam Doe\n  continued\n"
        XCTAssertEqual(CommitMessage(text: text, file: file).trailers.map(\.number), [5, 6, 7])
        XCTAssertEqual(CommitMessage(text: "lib: add\nCloses #12\n", file: file).trailers, [])
        XCTAssertEqual(CommitMessage(text: "lib: add\n\nSee https://example.com/x\n", file: file).trailers, [])
        XCTAssertEqual(CommitMessage(text: "lib: add\n\nCloses #12\nJust prose.\n", file: file).trailers, [])
    }
}

final class CommitRulesTests: XCTestCase {
    private let file = URL(fileURLWithPath: "/repo/.git/COMMIT_EDITMSG")

    /// Runs the rules over a message with some rules configured.
    private func findings(_ text: String, _ rules: [String: RuleSettings]) -> [Finding] {
        CommitRules.findings(in: CommitMessage(text: text, file: file), ruleSettings: rules)
    }

    /// Settings that enable a rule as an error, with parameters.
    private func on(_ params: [String: RuleParameterValue] = [:]) -> RuleSettings {
        RuleSettings(enabled: true, severity: .error, parameters: RuleParameters(values: params))
    }

    /// The rule IDs and lines of some findings.
    private func summary(_ findings: [Finding]) -> [String] {
        findings.map { "\($0.line) \($0.ruleID)" }
    }

    func testOnlyTheBlankLineRuleRunsByDefault() {
        XCTAssertEqual(summary(findings("Fixed stuff.\nno blank line\n", [:])), ["2 commit-blank-line"])
        let off = ["commit-blank-line": RuleSettings(enabled: false, severity: .warning, parameters: .empty)]
        XCTAssertEqual(findings("Fixed stuff.\nno blank line\n", off), [])
    }

    func testSubjectFormatUsesThePatternAndHint() {
        let pattern = "^[a-z0-9][a-z0-9_./+-]*: [a-z]"
        XCTAssertEqual(findings("lib: add a flag", ["commit-subject-format": on(["pattern": .string(pattern)])]), [])
        let missing = findings("Add a flag", ["commit-subject-format": on(["pattern": .string(pattern)])])
        XCTAssertEqual(summary(missing), ["1 commit-subject-format"])
        XCTAssertTrue(missing[0].message.contains(pattern), missing[0].message)
        let hinted = ["commit-subject-format": on(["pattern": .string(pattern), "hint": .string("area: description")])]
        XCTAssertTrue(findings("Add a flag", hinted)[0].message.hasSuffix("area: description"))
        XCTAssertEqual(findings("Add a flag", ["commit-subject-format": on()]), [], "No pattern, no check")
        XCTAssertTrue(findings("x", ["commit-subject-format": on(["pattern": .string("(")])])[0].message
            .contains("isn't a valid regular expression"))
    }

    func testSubjectLengthAndPeriod() {
        let long = "lib: " + String(repeating: "a", count: 70)
        XCTAssertEqual(summary(findings(long, ["commit-subject-length": on()])), ["1 commit-subject-length"])
        XCTAssertEqual(findings(long, ["commit-subject-length": on(["maxLength": .int(80)])]), [])
        let period = findings("lib: add a flag.", ["commit-subject-period": on()])
        XCTAssertEqual(summary(period), ["1 commit-subject-period"])
        XCTAssertEqual(findings("lib: wait for it...", ["commit-subject-period": on()]), [])
    }

    func testSubjectRulesSkipGeneratedSubjectsAndAutosquashSkipsEverything() {
        let rules = ["commit-subject-period": on(), "commit-imperative-mood": on()]
        XCTAssertEqual(findings("Merge branch 'topic'.", rules), [])
        XCTAssertEqual(findings("fixup! Fixed stuff.\nno blank\n", rules), [])
        XCTAssertEqual(summary(findings("Merge branch 'topic'\nno blank\n", [:])), ["2 commit-blank-line"])
    }

    func testImperativeMoodFlagsInflectedVerbsAfterThePrefix() {
        let rules = ["commit-imperative-mood": on()]
        for subject in ["lib: added a flag", "fixes the parser", "feat(cli)!: Updated docs", "docs: wrote a guide",
                        "tool: applies the patch", "http2: stopped leaking", "Refactoring the cache"] {
            XCTAssertEqual(summary(findings(subject, rules)), ["1 commit-imperative-mood"], subject)
        }
        XCTAssertTrue(findings("lib: added a flag", rules)[0].message.hasSuffix("use the imperative mood: \"add\"."))
    }

    func testImperativeMoodLeavesImperativesAndLookalikesAlone() {
        let rules = ["commit-imperative-mood": on()]
        for subject in ["lib: add a flag", "tests: speed up the suite", "lib: embed the icon", "process: pass the fd",
                        "url: address a corner case", "lib: string up the parts", "status: bring back the bar",
                        "docs: use the new name", "", "lib: 3 fixes"] {
            XCTAssertEqual(findings(subject, rules), [], subject)
        }
        XCTAssertEqual(findings("lib: fixed it", ["commit-imperative-mood": on(["allow": .stringList(["Fixed"])])]), [])
    }

    func testBodyWrapSkipsTrailersURLsCodeQuotesAndSingleWords() {
        let long = String(repeating: "word ", count: 16)
        let body = "lib: add a flag\n\n\(long)\n    \(long)\n> \(long)\nsee https://example.com/\(long)\n"
            + String(repeating: "x", count: 90) + "\n\nReported-by: \(long)\n"
        XCTAssertEqual(summary(findings(body, ["commit-body-wrap": on()])), ["3 commit-body-wrap"])
        XCTAssertEqual(findings(body, ["commit-body-wrap": on(["maxLength": .int(100)])]), [])
    }

    func testTrailersCheckSyntaxAllowedAndForbiddenKeys() {
        let rules = ["commit-trailers": on([
            "allowed": .stringList(["Closes", "Fixes", "Reported-by", "Reviewed-by"]),
            "forbidden": .stringList(["Signed-off-by"])
        ])]
        let text = "lib: add a flag\n\nSigned-off-by: Sam Doe\n\nCloses #12\nreviewed-by:Sam Doe\nAcked-by: Lee\n"
        let found = findings(text, rules)
        XCTAssertEqual(summary(found), ["3 commit-trailers", "6 commit-trailers", "7 commit-trailers"])
        XCTAssertTrue(found[0].message.hasPrefix("Signed-off-by isn't used"), found[0].message)
        XCTAssertTrue(found[1].message.contains("\"reviewed-by: value\""), found[1].message)
        XCTAssertTrue(found[2].message.contains("Closes, Fixes, Reported-by, Reviewed-by"), found[2].message)
        XCTAssertEqual(findings("lib: add a flag\n\nFixes #3\nReviewed-by: Sam Doe\n", rules), [])
    }

    func testEmailFlagsAddressesOutsideTheAllowList() {
        let text = "lib: add a flag\n\nReported-by: Sam <sam@example.org>\n"
            + "Co-authored-by: Lee <1+lee@users.noreply.github.com>\n"
        XCTAssertEqual(summary(findings(text, ["commit-email": on()])), ["3 commit-email", "4 commit-email"])
        let allowed = ["commit-email": on(["allow": .stringList(["noreply.github.com", "SAM@example.org"])])]
        XCTAssertEqual(findings(text, allowed), [])
    }

    func testEveryRuleIsListedOnce() {
        XCTAssertEqual(Set(CommitRules.ruleIDs).count, CommitRules.ruleIDs.count)
        XCTAssertTrue(CommitRules.ruleIDs.allSatisfy { $0.hasPrefix("commit-") })
    }
}

/// Checks that each commit rule's example in the rule examples article trips the rule only before the fix.
final class CommitRuleExampleTests: XCTestCase {
    /// Parameters the examples assume, for the rules that do nothing without them.
    private let params: [String: [String: RuleParameterValue]] = [
        "commit-subject-format": ["pattern": .string("^[a-z0-9][a-z0-9_./+-]*: [a-z]")],
        "commit-trailers": ["forbidden": .stringList(["Signed-off-by"])]
    ]

    /// The `text before` and `text after` blocks under one rule's heading.
    private func example(_ id: String, in markdown: String) throws -> (before: String, after: String) {
        let section = try XCTUnwrap(markdown.components(separatedBy: "### `\(id)`\n").dropFirst().first, id)
        let blocks = section.components(separatedBy: "```").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        let bodies = blocks.prefix(2).map { $0.split(separator: "\n", maxSplits: 1).last.map(String.init) ?? "" }
        XCTAssertEqual(blocks.prefix(2).map { $0.prefix { $0 != "\n" } }, ["text before", "text after"], id)
        return (bodies[0], bodies[1])
    }

    func testExamplesTripTheirRuleOnlyBeforeTheFix() throws {
        let article = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/BouncerCore/BouncerCore.docc/Articles/RuleExamples.md")
        let markdown = try String(contentsOf: article, encoding: .utf8).replacingOccurrences(of: "\r", with: "")
        let file = URL(fileURLWithPath: "/repo/message")
        for id in CommitRules.ruleIDs {
            let parameters = RuleParameters(values: params[id] ?? [:])
            let settings = [id: RuleSettings(enabled: true, severity: .error, parameters: parameters)]
            let (before, after) = try example(id, in: markdown)
            let tripped = { (text: String) in
                CommitRules.findings(in: CommitMessage(text: text, file: file), ruleSettings: settings)
                    .contains { $0.ruleID == id }
            }
            XCTAssertTrue(tripped(before), "\(id) before")
            XCTAssertFalse(tripped(after), "\(id) after")
        }
    }
}
