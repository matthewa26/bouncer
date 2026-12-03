import XCTest
import Foundation
@testable import BouncerCore

/// Other tools' suppression comments, honoured through `suppressionComments` as Bouncer's own.
final class SuppressionSyntaxTests: XCTestCase {
    /// A checksrc-style syntax: `!lint! disable CHECK [n|all]`, ended by `!lint! enable CHECK`.
    private let lintStyle = SuppressionSyntax(
        pattern: "!lint! disable (?<rule>[A-Z]+)(?: (?<scope>[0-9]+|all))?",
        enable: "!lint! enable (?<rule>[A-Z]+)", scope: "1",
        rules: ["BANNED": "banned-function", "LONG": "long-lines", "SPACING": ["c-operator-spacing", "c-cast-spacing"]]
    )

    private func suppressions(_ contents: String, _ syntaxes: [SuppressionSyntax]) -> Suppressions {
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/a.c"), language: .c, contents: contents)
        return Suppressions(file: file, syntaxes: syntaxes)
    }

    func testACountCoversTheCommentsLineAndTheLinesAfterIt() {
        let source = """
            /* !lint! disable BANNED 1 */
            p = alloc_raw(4);
            q = alloc_raw(8);
            /* !lint! disable SPACING */
            x = (int) y-1;
            """
        let s = suppressions(source, [lintStyle])
        XCTAssertTrue(s.suppresses("banned-function", at: 2))
        XCTAssertFalse(s.suppresses("banned-function", at: 3))
        XCTAssertTrue(s.suppresses("c-operator-spacing", at: 5))
        XCTAssertTrue(s.suppresses("c-cast-spacing", at: 5))
        XCTAssertFalse(s.suppresses("long-lines", at: 2))
    }

    func testAllRunsToTheMatchingEnableOrTheEndOfTheFile() {
        let source = """
            /* !lint! disable LONG all */
            /* !lint! disable BANNED all */
            a();
            /* !lint! enable LONG */
            b();
            """
        let s = suppressions(source, [lintStyle])
        XCTAssertTrue(s.suppresses("long-lines", at: 3))
        XCTAssertFalse(s.suppresses("long-lines", at: 5))
        XCTAssertTrue(s.suppresses("banned-function", at: 5))
    }

    func testAnUnmappedCheckOrAnotherToolsCommentSilencesNothing() {
        let s = suppressions("/* !lint! disable TABS 1 */\na();\n// NOLINT(banned)\n", [lintStyle])
        XCTAssertFalse(s.suppresses("mixed-indentation", at: 2))
        XCTAssertFalse(s.suppresses("banned-function", at: 3))
    }

    func testALineScopeListsSeveralChecks() {
        let noqa = SuppressionSyntax(
            pattern: "# noqa: (?<rule>[A-Z0-9, ]+)", rules: ["E501": "long-lines", "W291": "trailing-whitespace"]
        )
        let s = suppressions("x = 1  # noqa: E501, W291\ny = 2\n", [noqa])
        XCTAssertTrue(s.suppresses("long-lines", at: 1))
        XCTAssertTrue(s.suppresses("trailing-whitespace", at: 1))
        XCTAssertFalse(s.suppresses("long-lines", at: 2))
    }

    func testWithoutARuleGroupADirectiveCoversEveryMappedCheck() {
        let nolint = SuppressionSyntax(
            pattern: "NOLINTNEXTLINE", scope: "next-line", rules: ["a": "long-lines", "b": "banned-function"]
        )
        let s = suppressions("// NOLINTNEXTLINE\n\nrun();\nrun();\n", [nolint])
        XCTAssertTrue(s.suppresses("long-lines", at: 3))
        XCTAssertTrue(s.suppresses("banned-function", at: 3))
        XCTAssertFalse(s.suppresses("banned-function", at: 4))
    }

    func testAFileScopeCoversEveryLine() {
        let generated = SuppressionSyntax(pattern: "@generated", scope: "file", rules: ["any": "long-lines"])
        let s = suppressions("int a;\n/* @generated */\nint b;\n", [generated])
        XCTAssertTrue(s.suppresses("long-lines", at: 1))
        XCTAssertTrue(s.suppresses("long-lines", at: 3))
    }

    func testBouncersOwnCommentsStillWorkAlongsideOthers() {
        let s = suppressions("a(); // bouncer:disable-line magic-number\n/* !lint! disable LONG 0 */\n", [lintStyle])
        XCTAssertTrue(s.suppresses("magic-number", at: 1))
        XCTAssertTrue(s.suppresses("long-lines", at: 2))
        XCTAssertFalse(s.suppresses("long-lines", at: 3))
    }

    func testRuleIDsDecodeFromAStringOrAnArray() throws {
        let json = #"{"pattern": "x", "rules": {"A": "long-lines", "B": ["c-cast-spacing", "c-operator-spacing"]}}"#
        let syntax = try JSONDecoder().decode(SuppressionSyntax.self, from: Data(json.utf8))
        XCTAssertEqual(syntax.rules["A"]?.ids, ["long-lines"])
        XCTAssertEqual(syntax.rules["B"]?.ids, ["c-cast-spacing", "c-operator-spacing"])
        XCTAssertTrue(syntax.isValid)
        XCTAssertFalse(SuppressionSyntax(pattern: "(", rules: [:]).isValid)
        XCTAssertFalse(SuppressionSyntax(pattern: "x", enable: "[", rules: [:]).isValid)
    }
}
