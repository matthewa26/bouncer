import XCTest
import BouncerCore
@testable import BouncerReporting

final class QuickFixCStyleTests: XCTestCase {
    private func fixed(_ ruleID: String, _ line: String, file: String = "src/a.c") -> String? {
        quickFix(ruleID, at: 1, in: [line], file: file)?.added.first
    }

    // MARK: c-parenthesized-return

    func testDropsParenthesesAroundAWholeReturnedValue() {
        XCTAssertEqual(fixed("c-parenthesized-return", "  return (count);"), "  return count;")
        XCTAssertEqual(fixed("c-parenthesized-return", "\treturn(a + b);  "), "\treturn a + b;  ")
        XCTAssertEqual(fixed("c-parenthesized-return", "  return (f(a), \")\"); // done"),
                       "  return f(a), \")\"; // done")
        XCTAssertEqual(fixed("c-parenthesized-return", "  return ( x );"), "  return x;")
    }

    func testLeavesReturnsItCannotProveSafe() {
        XCTAssertNil(fixed("c-parenthesized-return", "  return (a + b) * 2;"))
        XCTAssertNil(fixed("c-parenthesized-return", "  return (a) + (b);"))
        XCTAssertNil(fixed("c-parenthesized-return", "  return (x); /* why */"))
        XCTAssertNil(fixed("c-parenthesized-return", "  return (x"))
        XCTAssertNil(fixed("c-parenthesized-return", "  return ();"))
        XCTAssertNil(fixed("c-parenthesized-return", "  case 1: return (x);"))
        XCTAssertNil(fixed("c-parenthesized-return", "  return (x);", file: "src/a.cpp"))
        XCTAssertNil(fixed("c-parenthesized-return", "  return (x);", file: "src/a.h"))
    }

    // MARK: c-sizeof-parens

    func testWrapsSizeofOperandInParentheses() {
        XCTAssertEqual(fixed("c-sizeof-parens", "  n = sizeof buf;"), "  n = sizeof(buf);")
        XCTAssertEqual(fixed("c-sizeof-parens", "  memset(p, 0, sizeof *p);"), "  memset(p, 0, sizeof(*p));")
        XCTAssertEqual(fixed("c-sizeof-parens", "  n = sizeof  buf - 1;", file: "src/a.cpp"), "  n = sizeof(buf) - 1;")
    }

    func testLeavesSizeofOperandsAPostfixOperatorExtends() {
        for line in ["n = sizeof p->len;", "n = sizeof p.len;", "n = sizeof buf[0];", "n = sizeof f(x);",
                     "n = sizeof x++;", "n = sizeof a + sizeof b;", "n = sizeof(buf);", "s = \"sizeof x\";"] {
            XCTAssertNil(fixed("c-sizeof-parens", line), line)
        }
        XCTAssertNil(fixed("c-sizeof-parens", "n = sizeof buf;", file: "src/a.py"))
    }
}
