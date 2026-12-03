import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

/// banned-function: calls to configured functions, in any language, outside comments, strings, members, and the
/// function's own declaration.
final class BannedFunctionRuleTests: XCTestCase {
    private let banned: [String: RuleParameterValue] = [
        "functions": .stringMap(["alloc_raw": "use pool_alloc", "read_line": "", "fmt_into": "use fmt_bounded."])
    ]

    private func findings(_ contents: String, _ language: Language, path: String = "/repo/src/a",
                          parameters: [String: RuleParameterValue]? = nil) -> [Finding] {
        RuleTestSupport.findings(contents, language, rule: "banned-function", path: path, enabling: true,
                                 parameters: parameters ?? banned)
    }

    private func lines(_ contents: String, _ language: Language, path: String = "/repo/src/a") -> [Int] {
        findings(contents, language, path: path).map(\.line)
    }

    func testFlagsCallsInCAndNamesTheReplacement() {
        let code = """
        #include <stdio.h>
        static int fill(struct box *b)
        {
          char *p = alloc_raw(16);
          if(!read_line(p)) return 1;
          return fmt_into(p, "%d", b->size);
        }
        """
        let found = findings(code, .c, path: "/repo/lib/fill.c")
        XCTAssertEqual(found.map(\.line), [4, 5, 6])
        XCTAssertEqual(found.map(\.message), [
            "`alloc_raw` is banned in this project: use pool_alloc.", "`read_line` is banned in this project.",
            "`fmt_into` is banned in this project: use fmt_bounded."
        ])
    }

    func testSkipsCommentsStringsMembersAndLongerNames() {
        let code = """
        /* alloc_raw(1) in a block
           comment that alloc_raw(2) spans */
        int a = 1; /* alloc_raw(3) */ int b = 2; // read_line(x)
        const char *s = "alloc_raw(4)";
        p->alloc_raw(5); q.read_line(6); ns::alloc_raw(7);
        alloc_raw_ex(8); my_alloc_raw(9);
        """
        XCTAssertEqual(lines(code, .c), [])
    }

    func testSkipsTheFunctionsOwnDeclarationsAndDefinitions() {
        let code = """
        void *alloc_raw(size_t n);
        static char *
        read_line(char *buf)
        {
          return buf;
        }
        #define fmt_into(b, f) snprintf(b, sizeof(b), f)
        """
        XCTAssertEqual(lines(code, .c), [])
    }

    func testFlagsACallAtTheStartOfALineAndInsideAMacroBody() {
        let code = "void f(void)\n{\n  read_line(buf);\n}\n#define GRAB(n) alloc_raw(n)\n"
        XCTAssertEqual(lines(code, .c), [3, 5])
    }

    func testPython() {
        let code = """
        def read_line(stream):
            return stream.readline()
        line = read_line(sys.stdin)
        # read_line(sys.stdin)
        if not read_line(f):
            print("read_line(x)")
        """
        XCTAssertEqual(lines(code, .python, path: "/repo/src/a.py"), [3, 5])
    }

    func testJavaScript() {
        let code = """
        function alloc_raw(n) { return new ArrayBuffer(n); }
        class Pool {
          alloc_raw(n) {
            return this.alloc_raw(n);
          }
        }
        const buf = await alloc_raw(8);
        const text = `alloc_raw(${n})`;
        """
        XCTAssertEqual(lines(code, .javascript, path: "/repo/src/a.js"), [7])
    }

    func testSwift() {
        let code = """
        func read_line(_ handle: FileHandle) -> String? { nil }
        let first = try read_line(handle)
        let label = "read_line(handle)"
        reader.read_line(handle)
        read_line(handle) { line in print(line) }
        """
        XCTAssertEqual(lines(code, .swift, path: "/repo/Sources/A.swift"), [2, 5])
    }

    func testAListOfNamesBansWithoutReplacements() {
        let found = findings("x = read_line(f)\n", .python, parameters: ["functions": .stringList(["read_line"])])
        XCTAssertEqual(found.map(\.message), ["`read_line` is banned in this project."])
    }

    func testLanguagesLimitsWhichFilesAreChecked() {
        let parameters = banned.merging(["languages": .stringList(["c", "cpp"])]) { _, new in new }
        XCTAssertEqual(findings("x = read_line(f)\n", .python, parameters: parameters).count, 0)
        XCTAssertEqual(findings("int x = read_line(f);\n", .c, parameters: parameters).count, 1)
        let byExtension = banned.merging(["languages": .stringList(["py"])]) { _, new in new }
        XCTAssertEqual(findings("x = read_line(f)\n", .python, parameters: byExtension).count, 1)
    }

    func testDoesNothingUntilConfigured() {
        XCTAssertTrue(RuleTestSupport.findings("x = read_line(f)\n", .python, rule: "banned-function",
                                               path: "/repo/a.py", enabling: false, parameters: [:]).isEmpty)
        XCTAssertTrue(findings("x = read_line(f)\n", .python, parameters: ["functions": .stringMap([:])]).isEmpty)
    }

    func testAllowInMacrosSkipsTheDefinitionsThatWrapABannedFunction() {
        let code = """
        #define POOL_ALLOC(n) alloc_raw(n)
        #define READ_ALL(p) \\
          read_line(p)
        static void f(char *p) { p = alloc_raw(4); }
        """
        XCTAssertEqual(lines(code, .c), [1, 3, 4])
        var parameters = banned
        parameters["allowInMacros"] = .bool(true)
        XCTAssertEqual(findings(code, .c, parameters: parameters).map(\.line), [4])
    }
}
