import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class CStyleRulesTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "src/a.c", settings: [String: RuleSettings]
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let url = URL(fileURLWithPath: "/repo/\(name)")
        let language = Language.from(fileExtension: url.pathExtension, contents: contents)
        let file = SourceFile(path: url, language: language, contents: contents)
        let spec: TreeSitterLanguageSpec = language == .cpp ? .cpp : .c
        return try TreeSitterAnalyzer(spec: spec).analyze(file: file, context: context)
    }

    private func lines(
        _ ruleID: String, _ values: [String: RuleParameterValue] = [:], in contents: String, file: String = "src/a.c"
    ) throws -> [Int] {
        let settings = setting(ruleID, values)
        return try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func messages(_ ruleID: String, _ values: [String: RuleParameterValue] = [:], in contents: String)
        throws -> [String] {
        let settings = setting(ruleID, values)
        return try findings(contents, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private static let styleRules = [
        "c-cpp-comment", "c-else-placement", "c-call-paren-spacing", "c-explicit-null-comparison",
        "c-assignment-in-condition", "c-one-statement-per-line", "c-operator-spacing", "c-cast-spacing",
        "c-parenthesized-return", "c-sizeof-parens", "c-typedef-struct", "c-os-ifdef", "c-banned-format-specifier"
    ]

    // MARK: Off by default

    func testEveryStyleRuleIsOffUnlessConfigured() throws {
        let contents = """
            // note
            typedef struct node { int v; } node_t;
            #ifdef _WIN32
            #endif
            int f(int *p){ if(p!=NULL) return (sizeof *p); else return (int) 0; }
            """
        let ids = Set(try findings(contents, settings: [:]).map(\.ruleID))
        XCTAssertTrue(ids.isDisjoint(with: Self.styleRules), "\(ids)")
    }

    func testAStyleRuleTurnedOffStaysOff() throws {
        let settings = ["c-cpp-comment": RuleSettings(enabled: false, severity: .warning, parameters: .empty)]
        let found = try findings("// note\nint x;\n", settings: settings)
        XCTAssertEqual(found.filter { $0.ruleID == "c-cpp-comment" }, [])
    }

    // MARK: c-cpp-comment

    func testCppCommentFlagsEverySlashSlashCommentUnderC89() throws {
        let contents = """
            /* block */
            int x; // trailing
            // whole line
            const char *url = "http://example.com"; /* not // a comment */
            #if 0
            // guarded out, still a comment
            #endif
            """
        XCTAssertEqual(try lines("c-cpp-comment", in: contents), [2, 3, 6])
    }

    func testCppCommentUnderC99FlagsOnlyContinuedComments() throws {
        let contents = "int a; // fine\n// continued \\\nint b;\n"
        XCTAssertEqual(try lines("c-cpp-comment", ["standard": .string("c99")], in: contents), [2])
    }

    func testCppCommentSkipsCppFiles() throws {
        XCTAssertEqual(try lines("c-cpp-comment", in: "// fine in C++\nint x;\n", file: "src/a.cpp"), [])
    }

    // MARK: c-else-placement

    private let elseCode = """
        void pick(int a)
        {
          if(a) {
            one();
          } else if(a > 1) {
            two();
          }
          else {
            three();
          }
          if(a)
            four();
          else
            five();
          if(a) {
            six();
          }
          /* why */
          else {
            seven();
          }
        }
        """

    func testElsePlacementSameLineFlagsElseBelowItsBrace() throws {
        XCTAssertEqual(try lines("c-else-placement", in: elseCode), [8])
    }

    func testElsePlacementNewLineFlagsBraceElse() throws {
        XCTAssertEqual(try lines("c-else-placement", ["style": .string("new-line")], in: elseCode), [5])
    }

    func testElsePlacementReadsPreprocessorGuardedCode() throws {
        let contents = """
            void pick(int a)
            {
            #ifdef USE_FAST
              if(a) {
                fast();
              } else {
                slow();
              }
            #endif
            }
            """
        XCTAssertEqual(try lines("c-else-placement", ["style": .string("new-line")], in: contents), [6])
    }

    // MARK: c-call-paren-spacing

    func testCallParenSpacingFlagsCallsAndDeclarations() throws {
        let contents = """
            int run (int x);
            int run(int x)
            {
              void (*handler) (int) = 0;
              (*handler) (x);
              log_line (x);
              obj.method (x);
              return compute(x) + LOG_MACRO (x);
            }
            """
        XCTAssertEqual(try lines("c-call-paren-spacing", in: contents), [1, 6, 7, 8])
        XCTAssertEqual(try lines("c-call-paren-spacing", ["declarations": .bool(false)], in: contents), [6, 7, 8])
    }

    func testCallParenSpacingLeavesKeywordsAloneByDefault() throws {
        let contents = "void f(int x)\n{\n  if (x) {\n    g(x);\n  }\n  while(x) {\n    x--;\n  }\n}\n"
        XCTAssertEqual(try lines("c-call-paren-spacing", in: contents), [])
    }

    func testKeywordParenSpaceNone() throws {
        let contents = """
            void f(int x, int *p)
            {
              if (x) {
                g(x);
              }
              while(x) {
                x--;
              }
              for (;;) {
                break;
              }
              switch (x) {
              default:
                break;
              }
              do {
                x++;
              } while (x < 3);
              x = sizeof (int) + sizeof *p;
            }
            """
        XCTAssertEqual(try lines("c-call-paren-spacing", ["keywordParenSpace": .string("none")], in: contents),
                       [3, 9, 12, 18])
        let withSizeof: [String: RuleParameterValue] = [
            "keywordParenSpace": .string("none"), "keywords": .stringList(["if", "sizeof"])
        ]
        XCTAssertEqual(try lines("c-call-paren-spacing", withSizeof, in: contents), [3, 19])
    }

    func testKeywordParenSpaceOne() throws {
        let contents = "void f(int x)\n{\n  if(x) {\n    g(x);\n  }\n  while (x) {\n    x--;\n  }\n"
            + "  if  (x)\n    g(x);\n}\n"
        XCTAssertEqual(try lines("c-call-paren-spacing", ["keywordParenSpace": .string("one")], in: contents), [3, 9])
    }

    func testKeywordParenSpaceInCpp() throws {
        let contents = "void f(int x) {\n  if (x) {}\n  if constexpr (true) {}\n  for (int v : list) {}\n}\n"
        XCTAssertEqual(
            try lines("c-call-paren-spacing", ["keywordParenSpace": .string("none")], in: contents, file: "src/a.cpp"),
            [2, 4]
        )
    }

    // MARK: c-explicit-null-comparison

    func testNullComparisonFlagsTestedComparisons() throws {
        let contents = """
            int f(char *p, char *q)
            {
              if(p != NULL) {
                p++;
              }
              if(NULL == q || (p == NULL && q)) {
                q++;
              }
              while(!(p != NULL)) {
                p = q;
              }
              int ok = (p == NULL);
              x = p != NULL ? 1 : 0;
              if(count(p) != 0) {
                q++;
              }
              return p != NULL;
            }
            """
        XCTAssertEqual(try lines("c-explicit-null-comparison", in: contents), [3, 6, 6, 9, 13])
        let first = try messages("c-explicit-null-comparison", in: contents).first ?? ""
        XCTAssertTrue(first.contains("if(ptr)"), first)
    }

    func testNullComparisonInCppAndWithConfiguredNames() throws {
        let contents = "void f(int *p) {\n  if(p == nullptr) {}\n  if(p == NIL) {}\n}\n"
        XCTAssertEqual(try lines("c-explicit-null-comparison", in: contents, file: "src/a.cpp"), [2])
        XCTAssertEqual(
            try lines(
                "c-explicit-null-comparison", ["nullNames": .stringList(["NIL"])], in: contents, file: "src/a.cpp"
            ),
            [2, 3]
        )
    }

    // MARK: c-assignment-in-condition

    private let assignmentCode = """
        void f(FILE *in, char *p)
        {
          int c;
          if(c = next(in)) {
            use(c);
          }
          while((c = getc(in)) != EOF) {
            use(c);
          }
          if((p = strchr(p, ':'))) {
            p++;
          }
          for(c = 0; c < 3; c++) {
            use(c);
          }
          while(c += 1) {
            break;
          }
          if(c == 1) {
            c = 2;
          }
          do {
            c--;
          } while((c = c - 1) > 0);
        }
        """

    func testAssignmentInConditionAllowsParenthesizedByDefault() throws {
        XCTAssertEqual(try lines("c-assignment-in-condition", in: assignmentCode), [4, 16])
    }

    func testAssignmentInConditionWithoutParenthesizedAllowance() throws {
        XCTAssertEqual(try lines("c-assignment-in-condition", ["allowParenthesized": .bool(false)], in: assignmentCode),
                       [4, 7, 10, 16, 24])
    }

    func testAssignmentInConditionInCpp() throws {
        let contents = "void f(int x) {\n  if(x = 1) {}\n  if((x = 2)) {}\n  if(int y = x) {}\n}\n"
        XCTAssertEqual(try lines("c-assignment-in-condition", in: contents, file: "src/a.cpp"), [2])
    }

    // MARK: c-one-statement-per-line

    private let statementCode = """
        int f(int a)
        {
          int b = 1; int c = 2;
          if(a)
            return b;
          if(a) return c;
          if(a) {
            b++;
          }
          else c++;
          for(b = 0; b < a; b++) c++;
          while(*p++);
          do b--; while(b);
          switch(a) {
          case 1:
            b = 2; break;
          default:
            break;
          }
          if(a) { b = 3; }
          if(a) {
            b = 4;
          }
          else if(b) {
            b = 5;
          }
          return b + c;
        }
        static int g(void) { return 0; }
        """

    func testOneStatementPerLineFlagsSharedLinesAndBodies() throws {
        XCTAssertEqual(try lines("c-one-statement-per-line", in: statementCode), [3, 6, 10, 11, 13, 16, 20, 29])
    }

    func testOneStatementPerLineAllowingSameLineBodies() throws {
        XCTAssertEqual(try lines("c-one-statement-per-line", ["allowSameLineBody": .bool(true)], in: statementCode),
                       [3, 16])
    }

    func testOneStatementPerLineInsideMacroGuards() throws {
        let contents = """
            void f(int a)
            {
            #ifdef HAVE_TRACE
              trace(a); trace(a + 1);
            #else
              (void)a;
            #endif
              CHECK_OR_RETURN(a);
            }
            """
        XCTAssertEqual(try lines("c-one-statement-per-line", in: contents), [4])
    }

    // MARK: c-operator-spacing

    func testOperatorSpacingFlagsBinaryAndAssignmentOperators() throws {
        let contents = """
            #include <sys/types.h>
            #if MAX_SIZE>16
            #endif
            int f(int a, int *p, struct pair *s)
            {
              int b=a;
              int c = -a + !a + ~a + *p + s->x + s[0].y;
              c+=2;
              c = a*b;
              c = a
                + b;
              c = (a) - 1;
              c = a ? b : c;
              char *q = &c;
              return a<b;
            }
            """
        XCTAssertEqual(try lines("c-operator-spacing", in: contents), [2, 6, 8, 9, 15])
        XCTAssertEqual(try lines("c-operator-spacing", ["ignoredOperators": .stringList(["*", "<"])], in: contents),
                       [2, 6, 8])
    }

    // MARK: c-cast-spacing

    func testCastSpacing() throws {
        let contents = """
            void f(void *p, long n, size_t len)
            {
              int a = (int) n;
              int b = (int)n;
              char *c = (char *)  p;
              size_t d = (len) - 1;
              unsigned e = (unsigned)-1;
            }
            """
        XCTAssertEqual(try lines("c-cast-spacing", in: contents), [3, 5])
        XCTAssertEqual(try lines("c-cast-spacing", ["space": .string("one")], in: contents), [4, 5, 7])
    }

    // MARK: c-parenthesized-return

    func testParenthesizedReturn() throws {
        let contents = """
            int f(int a, int b)
            {
              if(a)
                return (a);
              if(b)
                return(b);
              if(a > b)
                return (a + b) * 2;
              if(a < b)
                return (int)b;
              return a;
            }
            """
        XCTAssertEqual(try lines("c-parenthesized-return", in: contents), [4, 6])
    }

    // MARK: c-sizeof-parens

    func testSizeofParens() throws {
        let contents = """
            struct item { int v; };
            void f(struct item *p, int arr[4])
            {
              size_t a = sizeof p;
              size_t b = sizeof *p;
              size_t c = sizeof(*p) + sizeof(struct item) + sizeof(arr[0]);
              size_t d = sizeof p->v;
            }
            """
        XCTAssertEqual(try lines("c-sizeof-parens", in: contents), [4, 5, 7])
        let message = try messages("c-sizeof-parens", in: contents).first ?? ""
        XCTAssertTrue(message.contains("sizeof(p)"), message)
    }

    func testSizeofParensSkipsVariadicSizeof() throws {
        let contents = "template <typename... T> int count() {\n  return sizeof...(T);\n}\n"
        XCTAssertEqual(try lines("c-sizeof-parens", in: contents, file: "src/a.cpp"), [])
    }

    // MARK: c-typedef-struct

    func testTypedefStruct() throws {
        let contents = """
            typedef struct node { int v; } node_t;
            typedef struct { int x, y; } point;
            typedef struct node *node_ptr;
            typedef struct node *(*visit_fn)(void);
            typedef struct list list;
            typedef int count_t;
            typedef enum { RED } color;
            struct plain { int v; };
            """
        XCTAssertEqual(try lines("c-typedef-struct", in: contents), [1, 2, 5])
        XCTAssertEqual(try lines("c-typedef-struct", ["namedOnly": .bool(true)], in: contents), [1, 5])
        let first = try messages("c-typedef-struct", in: contents).first ?? ""
        XCTAssertTrue(first.contains("struct node"), first)
    }

    // MARK: c-os-ifdef

    private let platformCode = """
        #ifndef HEADER_DEMO_H
        #define HEADER_DEMO_H
        #ifdef _WIN32
        #include <windows.h>
        #elif defined(__APPLE__) && !defined(HAVE_POLL)
        #include <poll.h>
        #endif
        #if defined(HAVE_SOCKETS) || _MSC_VER >= 1900
        int open_socket(void);
        #endif
        #ifdef __cplusplus
        extern "C" {
        #endif
        #if __MINGW64_VERSION_MAJOR > 3
        #endif
        #endif
        """

    func testOsIfdefFlagsPlatformMacros() throws {
        XCTAssertEqual(try lines("c-os-ifdef", in: platformCode), [3, 5, 8])
    }

    func testOsIfdefWithPrefixesAndAllowedPrefixes() throws {
        let values: [String: RuleParameterValue] = [
            "macros": .stringList(["_*", "__*"]), "allowedPrefixes": .stringList(["__cplusplus", "HAVE_"])
        ]
        XCTAssertEqual(try lines("c-os-ifdef", values, in: platformCode), [3, 5, 8, 14])
        XCTAssertEqual(try lines("c-os-ifdef", ["extraMacros": .stringList(["__MINGW*"])], in: platformCode),
                       [3, 5, 8, 14])
    }

    // MARK: c-banned-format-specifier

    func testBannedFormatSpecifier() throws {
        let contents = """
            void f(FILE *out, size_t n, int *count)
            {
              printf("%zu items\\n", n);
              fprintf(out, "%5.2f%%n done%n", 1.0, count);
              snprintf(buf, sizeof(buf), "%" PRIu64 " and %hn", n, count);
              log_info(out, "%zu", n);
              puts("%n");
            }
            """
        XCTAssertEqual(try lines("c-banned-format-specifier", in: contents), [4, 5])
        let custom: [String: RuleParameterValue] = [
            "specifiers": .stringList(["%zu"]), "functions": .stringList(["printf", "log_info"])
        ]
        XCTAssertEqual(try lines("c-banned-format-specifier", custom, in: contents), [3, 6])
    }

    func testFormatConversionsSkipPercentPercent() {
        XCTAssertEqual(FormatConversions.list(in: "\"%-10zu %% %lld %s %%d\""), ["%zu", "%lld", "%s"])
    }
}
