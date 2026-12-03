import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class CAnalyzerTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "src/a.c", settings: [String: RuleSettings] = [:],
        fallback: LanguageAnalyzer? = nil
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let url = URL(fileURLWithPath: "/repo/\(name)")
        let language = Language.from(fileExtension: url.pathExtension, contents: contents)
        let file = SourceFile(path: url, language: language, contents: contents)
        let spec: TreeSitterLanguageSpec = language == .cpp ? .cpp : .c
        return try TreeSitterAnalyzer(spec: spec, fallback: fallback).analyze(file: file, context: context)
    }

    private func messages(
        of ruleID: String, in contents: String, file: String = "src/a.c", settings: [String: RuleSettings] = [:]
    ) throws -> [String] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func lines(
        of ruleID: String, in contents: String, file: String = "src/a.c", settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private let queue = """
        #include "queue.h"
        #include <stdio.h>

        static int clamp_size(int size) { return size; }

        int queue_drain(struct queue *q, int limit, bool verbose, char *label) {
          int drained = 0;
          for (int i = 0; i < limit; i++) {
            if (q->count > 3 && verbose) {
              while (q->head != NULL) {
                q->head = q->head->next;
                drained++;
              }
            } else if (q->count < 0 || label == NULL) {
              return -1;
            } else {
              drained += 4;
            }
          }
          return drained;
          drained = 0;
        }

        /** Peeks at the head. */
        int queue_peek(const struct queue *q) {
          if (q->head == NULL) {
            return 0;
          } else {
            return q->head->value;
          }
        }
        """

    // MARK: Functions

    func testMeasuresFunctionsThroughTheirDeclarators() throws {
        let limit = setting("long-parameter-list", ["maxParameters": .int(3)])
        XCTAssertEqual(try messages(of: "long-parameter-list", in: queue, settings: limit),
                       ["Function \"queue_drain\" has 4 parameters, over the 3 limit."])
        XCTAssertEqual(try messages(of: "boolean-parameter", in: queue),
                       ["Function \"queue_drain\" has 1 boolean flag parameter(s), over the 0 limit."])
        XCTAssertEqual(try lines(of: "long-function", in: queue, settings: setting("long-function", ["maxLines": .int(5)])),
                       [6, 25])
        // for (1) + nested if (2) + && run (1) + nested while (3) + else if (1) + || run (1) + else (1) = 10
        XCTAssertEqual(try messages(of: "cognitive-complexity", in: queue,
                                    settings: setting("cognitive-complexity", ["max": .int(1)])),
                       ["Function \"queue_drain\" has cognitive complexity 10, over the 1 limit.",
                        "Function \"queue_peek\" has cognitive complexity 2, over the 1 limit."])
        XCTAssertEqual(try messages(of: "nesting-depth", in: queue, settings: setting("nesting-depth", ["maxDepth": .int(2)])),
                       ["Function \"queue_drain\" has control flow nested 3 deep, over the 2 limit."])
    }

    func testCountsBranchesForCyclomaticComplexity() throws {
        // 1 + for + if + && + while + else-if + || = 7
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: queue,
                                    settings: setting("cyclomatic-complexity", ["max": .int(2)])),
                       ["Function \"queue_drain\" has complexity 7, over the 2 limit."])
    }

    func testFlagsUnreachableCodeElseAfterReturnAndMagicNumbers() throws {
        XCTAssertEqual(try lines(of: "unreachable-code", in: queue), [21])
        XCTAssertEqual(try lines(of: "else-after-return", in: queue), [16, 28])
        XCTAssertEqual(try lines(of: "magic-number", in: queue), [9])
    }

    func testDocumentsWithADocCommentAndTreatsStaticFunctionsAsPrivate() throws {
        XCTAssertEqual(try messages(of: "missing-documentation", in: queue),
                       ["Function \"queue_drain\" has no doc comment above its declaration."])
        let plain = "/* Adds. */\nint add(int a, int b) { return a + b; }\n/// Subtracts.\nint sub(int a, int b) { return a - b; }\n"
        XCTAssertEqual(try lines(of: "missing-documentation", in: plain), [2])
    }

    func testAcceptsSnakeCaseCamelCaseAndPrefixedNames() throws {
        let contents = """
            typedef struct { int x; } point_t;
            struct ListNode { int value; };
            int parse_header(void) { return 0; }
            int parseBody(void) { return 0; }
            int MyLib_Init(void) { return 0; }
            int __internal_helper(void) { return 0; }
            """
        XCTAssertEqual(try lines(of: "naming-convention", in: contents), [])
    }

    func testIgnoresDefinitionsPiecedTogetherFromMacros() throws {
        let contents = """
            FOO_BEGIN_DECLS
            enum color { RED, GREEN };
            DECLARE_HANDLER(alpha)
            DECLARE_HANDLER(beta)
            API_EXPORT int exported_one(void) { return 0; }
            MODULE_INIT(demo) {
                register_all();
            }
            """
        let all = setting("missing-documentation", ["scope": .string("all")])
        XCTAssertEqual(try messages(of: "missing-documentation", in: contents, settings: all), [])
        let measured = try XCTUnwrap(TreeSitterAnalyzer(spec: .c).measureFunctions(file: SourceFile(
            path: URL(fileURLWithPath: "/repo/a.c"), language: .c, contents: "API_EXPORT int one(void) { return 0; }\n"
        )))
        XCTAssertEqual(measured.map { $0.name ?? "" }, ["one"])
    }

    func testFallsBackWhenMostDeclarationsFailToParse() throws {
        let contents = """
            int good(void) { return 0; }
            int broken(void { return ((; }
            int worse(int a,, ) { return a +; }
            """
        let fallback = MarkerAnalyzer()
        XCTAssertEqual(try findings(contents, fallback: fallback).map(\.ruleID), ["fallback"])
        XCTAssertNotEqual(try findings(queue, fallback: fallback).map(\.ruleID), ["fallback"])
    }

    // MARK: Types and switches

    func testMeasuresStructsUnionsAndEnumsWithABodyAsValueTypes() throws {
        let contents = """
            struct node {
                struct node *next;
                int value;
            };
            typedef struct {
                int x;
                int y;
            } point_t;
            union number { int i; float f; };
            enum color { RED, GREEN, BLUE };
            int length(struct node *head);
            """
        let limit = setting("large-type", ["maxLines": .int(1)])
        XCTAssertEqual(try messages(of: "large-type", in: contents, settings: limit), [
            "Type \"node\" has 4 logical lines, over the 1-line limit.",
            "Type \"point_t\" has 4 logical lines, over the 1-line limit."
        ])
        XCTAssertEqual(try lines(of: "data-class", in: contents, settings: setting("data-class")), [])
    }

    func testFlagsLongSwitches() throws {
        let contents = """
            /** Names a code. */
            const char *name(int code) {
              switch (code) {
                case 1: return "one";
                case 2: return "two";
                default: return "many";
              }
            }
            """
        XCTAssertEqual(try messages(of: "switch-on-type-smell", in: contents,
                                    settings: setting("switch-on-type-smell", ["maxBranches": .int(2)])),
                       ["Switch has 3 branches, over the 2-branch limit."])
    }

    // MARK: Tests

    func testFlagsCTestsWithoutAssertionsOnlyInTestFiles() throws {
        let contents = """
            void test_push_adds(void) {
                TEST_ASSERT_EQUAL(1, queue_push(&q, 1));
            }

            void test_push_runs(void) {
                queue_push(&q, 1);
            }
            """
        XCTAssertEqual(try lines(of: "test-without-assertions", in: contents, file: "tests/test_queue.c"), [5])
        XCTAssertEqual(try lines(of: "test-without-assertions", in: contents, file: "src/queue.c"), [])
    }

    // MARK: Rules that ran before parsing

    func testKeepsTheTextAndPatternRules() throws {
        let contents = """
            /** Copies a name. */
            void copy_name(char *out, const char *name) {
              char line[64];
              gets(line);
              strcpy(out, name);
              printf("DEBUG: copied %s\\n", name);
            }
            """
        let ruleIDs = try findings(contents).map(\.ruleID)
        for ruleID in ["c-gets-usage", "c-unsafe-string-function", "c-debug-print"] {
            XCTAssertTrue(ruleIDs.contains(ruleID), ruleID)
        }
    }

    // MARK: Smells

    func testFlagsShellCommandsBuiltAtRuntime() throws {
        let contents = """
            /** Runs. */
            void run(const char *user) {
              char cmd[128];
              snprintf(cmd, sizeof cmd, "ls %s", user);
              system(cmd);
              system("ls -l");
              system(NULL);
              FILE *pipe = popen(user, "r");
              system(LIST_COMMAND);
            }
            """
        XCTAssertEqual(try lines(of: "c-command-injection", in: contents), [5, 8])
    }

    func testFlagsFormatStringsThatAreNotLiterals() throws {
        let contents = """
            /** Logs. */
            void log_line(FILE *out, const char *message, const char *fmt, va_list args) {
              printf(message);
              fprintf(out, message);
              printf("%s", message);
              printf(fmt, 1);
              vfprintf(out, fmt, args);
              printf(_("translated"));
              printf(USAGE_TEXT);
            }
            """
        XCTAssertEqual(try lines(of: "c-format-string", in: contents), [3, 4])
    }
}

/// An analyzer that reports one `fallback` finding, to show when a file falls back.
private struct MarkerAnalyzer: LanguageAnalyzer {
    let supportedLanguage: BouncerCore.Language = .c

    func analyze(file: SourceFile, context: AnalysisContext) throws -> [Finding] {
        [Finding(ruleID: "fallback", severity: .warning, filePath: file.path, line: 1, message: "fallback")]
    }
}
