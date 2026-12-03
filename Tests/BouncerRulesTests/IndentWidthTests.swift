import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

/// inconsistent-indent's `width` parameter: every code line indented by a multiple of it, aligned continuation lines
/// aside.
final class IndentWidthTests: XCTestCase {
    private func lines(_ contents: String, _ language: Language, width: Int?) -> [Int] {
        let parameters: [String: RuleParameterValue] = width.map { ["width": .int($0)] } ?? [:]
        return RuleTestSupport.findings(contents, language, rule: "inconsistent-indent", path: "/repo/lib/a",
                                        enabling: true, parameters: parameters).map(\.line)
    }

    /// Two-space C with arguments, conditions, and declarations aligned under their opening parenthesis.
    private let twoSpaceC = """
    /*
     * A block comment whose star column is one space in.
     */
    static int parse_widget(struct widget *w,
                            const char *input)
    {
      int rc = 0;
      if(!input) {
        rc = report_failure(w, "no input given for %s",
                            w->name);
        return rc;
      }
      while(*input &&
            is_blank(*input))
        input++;
      rc = combine(w->first, w->second) +
           w->third;
      switch(w->kind) {
      case KIND_A:
        rc = 1;
        break;
      }
      return rc ? rc :
             0;
    }
    """

    func testAcceptsTwoSpaceCWithAlignedContinuations() {
        XCTAssertEqual(lines(twoSpaceC, .c, width: 2), [])
    }

    func testFlagsEachLineOffTheWidth() {
        let code = "int f(void)\n{\n  int a = 1;\n   int b = 2;\n  if(a) {\n     b = 3;\n  }\n  return b;\n}\n"
        XCTAssertEqual(lines(code, .c, width: 2), [4, 6])
        let found = RuleTestSupport.findings(code, .c, rule: "inconsistent-indent", path: "/repo/lib/a.c",
                                             enabling: true, parameters: ["width": .int(2)])
        XCTAssertEqual(found.first?.message, "Line indented by 3 spaces, not a multiple of 2.")
    }

    func testAWiderWidthFlagsTwoSpaceIndentation() {
        XCTAssertEqual(lines("def a():\n  return 1\n", .python, width: 4), [2])
        XCTAssertEqual(lines("def a():\n    return f(1,\n             2)\n", .python, width: 4), [])
    }

    func testABracketInAPythonCommentOrStringDoesNotHideLaterLines() {
        let code = "def a():\n    x = 1  # see (note\n    y = \"(\"\n   z = 3\n"
        XCTAssertEqual(lines(code, .python, width: 4), [4])
    }

    func testWithoutAWidthTheRuleStillComparesBlocks() {
        XCTAssertEqual(lines("def a():\n   return 1\n", .python, width: nil), [])
        XCTAssertEqual(lines("def a():\n   return 1\n", .python, width: 2), [2])
    }
}
