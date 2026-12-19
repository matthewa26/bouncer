import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

/// The C style rules stay silent where the parser misread the code, and their parameters narrow them to a house
/// style's own definition, while each still reports a genuine violation.
final class CStylePrecisionTests: XCTestCase {
    private func reported(
        _ ruleID: String, _ values: [String: RuleParameterValue] = [:], in contents: String
    ) throws -> [Int] {
        let settings = RuleSettings(enabled: true, severity: .error, parameters: RuleParameters(values: values))
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [ruleID: settings])
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/lib/a.c"), language: .c, contents: contents)
        return try TreeSitterAnalyzer(spec: .c).analyze(file: file, context: context)
            .filter { $0.ruleID == ruleID }.map(\.line)
    }

    // MARK: Misparsed code

    func testAMacroPrefixedPrototypeIsntReadAsMultiplication() throws {
        let contents = """
            EXPORT result run(widget *w);
            EXPORT result make(int size,
                               widget *parent);
            int scale(int a, int b)
            {
              return a*b;
            }
            """
        XCTAssertEqual(try reported("c-operator-spacing", in: contents), [6])
        let linked = "extern \"C\" {\nEXPORT result stop(widget *w);\n}\n"
        XCTAssertEqual(try reported("c-operator-spacing", in: linked), [])
    }

    func testADeclarationAfterAMacroWithoutASemicolonIsntASecondStatement() throws {
        let contents = """
            int f(void)
            {
              SETUP_TEST
              struct widget w;
              int a = 1; int b = 2;
              return a + b;
            }
            """
        XCTAssertEqual(try reported("c-one-statement-per-line", in: contents), [5])
    }

    func testACastOfANegatedOrAddressedValueIsntASubtraction() throws {
        let contents = """
            long f(long a, int v)
            {
              void *p = (LPVOID)&v;
              if(a == (time_t)-1)
                return (DWORD)-1;
              return a-1;
            }
            """
        XCTAssertEqual(try reported("c-operator-spacing", in: contents), [6])
    }

    func testAConditionalInsideAConditionIsntACall() throws {
        let contents = """
            int f(int proxy, int data)
            {
              if(
            #ifndef NO_PROXY
                (proxy && check(data)) ||
            #endif
                (!proxy && data)) {
                run (data);
              }
              return 0;
            }
            """
        XCTAssertEqual(try reported("c-call-paren-spacing", in: contents), [8])
    }

    func testConditionalEntriesInAnInitializerArentOperands() throws {
        let contents = """
            static const struct backend *backends[] = {
            #ifdef USE_FIRST
              &backend_first,
            #endif
              NULL
            };
            int total=1;
            """
        XCTAssertEqual(try reported("c-operator-spacing", in: contents), [7])
    }

    // MARK: Narrower definitions

    func testACastWrappedOntoTheNextLineIsntSpaced() throws {
        let contents = """
            void f(long n)
            {
              unsigned int a = (unsigned int)
                n;
              unsigned int b = (unsigned int) n;
            }
            """
        XCTAssertEqual(try reported("c-cast-spacing", in: contents), [5])
    }

    private let conditions = """
        void f(int fd, char *buf, char **list)
        {
          int n;
          char *p;
          if((n = read(fd, buf, 1)) > 0) {}
          while((n = read(fd, buf, 1)) > 0) {}
          for(n = 0; (p = list[n]) != NULL; n++) {}
          while(p != NULL) {}
          if(p == NULL) {}
        }
        """

    func testAssignmentInConditionCanBeLimitedToSomeStatements() throws {
        let strict: [String: RuleParameterValue] = ["allowParenthesized": .bool(false)]
        XCTAssertEqual(try reported("c-assignment-in-condition", strict, in: conditions), [5, 6, 7])
        var ifOnly = strict
        ifOnly["statements"] = .stringList(["if"])
        XCTAssertEqual(try reported("c-assignment-in-condition", ifOnly, in: conditions), [5])
    }

    func testNullComparisonCanBeLimitedToSomeStatements() throws {
        XCTAssertEqual(try reported("c-explicit-null-comparison", in: conditions), [7, 8, 9])
        let values: [String: RuleParameterValue] = ["statements": .stringList(["if", "while"])]
        XCTAssertEqual(try reported("c-explicit-null-comparison", values, in: conditions), [8, 9])
    }

    func testParenthesizedReturnCanAllowExpressions() throws {
        let contents = """
            int f(int a, int b)
            {
              if(a)
                return (a == b);
              if(b)
                return (b);
              return (0);
            }
            """
        XCTAssertEqual(try reported("c-parenthesized-return", in: contents), [4, 6, 7])
        let values: [String: RuleParameterValue] = ["allowExpressions": .bool(true)]
        XCTAssertEqual(try reported("c-parenthesized-return", values, in: contents), [6, 7])
    }
}
