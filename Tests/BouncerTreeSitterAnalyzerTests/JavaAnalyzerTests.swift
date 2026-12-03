import XCTest
import Foundation
import BouncerCore
import BouncerRules
@testable import BouncerTreeSitterAnalyzer

final class JavaAnalyzerTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "src/main/java/demo/Widget.java",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/\(name)"), language: .java, contents: contents)
        return try TreeSitterAnalyzer(spec: .java).analyze(file: file, context: context)
    }

    private func messages(
        of ruleID: String, in contents: String, file: String = "src/main/java/demo/Widget.java",
        settings: [String: RuleSettings] = [:]
    ) throws -> [String] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func lines(
        of ruleID: String, in contents: String, file: String = "src/main/java/demo/Widget.java",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private let widget = """
        package demo;

        import java.util.List;

        /** A widget. */
        @Deprecated
        public class Widget {
            private int size;

            /** Configures the widget. */
            public void configure(int width, String name, boolean animated) {
                if (width > 0) {
                    for (String step : List.of(name)) {
                        while (animated && step.isEmpty()) {
                            break;
                        }
                    }
                }
                size = width;
            }

            /** Lays out the widget. */
            private int layout() {
                return size * 3;
                System.out.println("never");
            }
        }
        """

    // MARK: Function shape

    func testCountsParametersAndFlagsBooleanParameters() throws {
        let limit = setting("long-parameter-list", ["maxParameters": .int(2)])
        XCTAssertEqual(try messages(of: "long-parameter-list", in: widget, settings: limit),
                       ["Function \"configure\" has 3 parameters, over the 2 limit."])
        XCTAssertEqual(try messages(of: "boolean-parameter", in: widget),
                       ["Function \"configure\" has 1 boolean flag parameter(s), over the 0 limit."])
    }

    func testMeasuresComplexityAndNesting() throws {
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: widget, settings: setting("cyclomatic-complexity",
                                                                                            ["max": .int(3)])),
                       ["Function \"configure\" has complexity 5, over the 3 limit."])
        XCTAssertEqual(try messages(of: "nesting-depth", in: widget, settings: setting("nesting-depth",
                                                                                    ["maxDepth": .int(2)])),
                       ["Function \"configure\" has control flow nested 3 deep, over the 2 limit."])
        XCTAssertEqual(try messages(of: "cognitive-complexity", in: widget,
                                    settings: setting("cognitive-complexity", ["max": .int(3)])),
                       ["Function \"configure\" has cognitive complexity 7, over the 3 limit."])
    }

    func testCountsEveryKindOfBranchButNotDefault() throws {
        let source = """
            /** Branches every way Java can. */
            String route(Object value, int code, boolean flag) {
                String label = flag ? "on" : "off";
                switch (code) {
                    case 1:
                    case 2:
                        label = "low";
                        break;
                    default:
                        label = "other";
                }
                String kind = switch (value) {
                    case Integer number when number > 0 -> "positive";
                    case String text -> text;
                    default -> "unknown";
                };
                try {
                    label = kind.trim();
                } catch (IllegalStateException failure) {
                    label = "";
                }
                do { code--; } while (code > 0 || flag);
                return label;
            }
            """
        let limit = setting("cyclomatic-complexity", ["max": .int(1)])
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: source, settings: limit),
                       ["Function \"route\" has complexity 10, over the 1 limit."])
    }

    func testScoresElseAndElseIfOnceEach() throws {
        let source = """
            /** Grades a score. */
            String grade(int score) {
                if (score > 90) {
                    return "A";
                } else if (score > 80) {
                    return "B";
                } else {
                    return "C";
                }
            }
            """
        let limit = setting("cognitive-complexity", ["max": .int(0)])
        XCTAssertEqual(try messages(of: "cognitive-complexity", in: source, settings: limit),
                       ["Function \"grade\" has cognitive complexity 3, over the 0 limit."])
        XCTAssertEqual(try messages(of: "too-many-returns", in: source, settings: setting("too-many-returns",
                                                                                      ["maxReturns": .int(2)])),
                       ["Function \"grade\" has 3 return statements, over the 2 limit."])
    }

    func testCountsLocalsAndLogicalLines() throws {
        let locals = (1...4).map { "    int value\($0) = \($0);" }.joined(separator: "\n")
        let source = "/** Sums. */\nint sum() {\n\(locals)\n    // a comment\n    /* and a block */\n    return 0;\n}"
        XCTAssertEqual(try messages(of: "too-many-locals", in: source, settings: setting("too-many-locals",
                                                                                     ["maxLocals": .int(3)])),
                       ["Function \"sum\" has 4 local variables, over the 3 limit."])
        XCTAssertEqual(try messages(of: "long-function", in: source, settings: setting("long-function",
                                                                                   ["maxLines": .int(5)])),
                       ["Function \"sum\" has 7 logical lines, over the 5-line limit."])
    }

    func testMeasuresConstructorsCompactConstructorsAndLambdas() throws {
        let source = """
            /** A point. */
            class Point {
                /** Makes a point. */
                Point(int x, int y, int z) {
                    this.x = x;
                }
            }

            /** A range. */
            record Range(int low, int high) {
                /** Checks the range. */
                Range {
                    if (low > high) {
                        throw new IllegalArgumentException("inverted");
                    }
                }
            }
            """
        let limit = setting("long-parameter-list", ["maxParameters": .int(2)])
        XCTAssertEqual(try messages(of: "long-parameter-list", in: source, settings: limit),
                       ["Function \"constructor\" has 3 parameters, over the 2 limit."])
        XCTAssertEqual(try messages(of: "naming-convention", in: source), [])
        let complexity = setting("cyclomatic-complexity", ["max": .int(1)])
        XCTAssertEqual(try lines(of: "cyclomatic-complexity", in: source, settings: complexity), [12])
    }

    func testFlagsLongLambdasAndMeasuresAnonymousClassMethods() throws {
        let body = (1...4).map { "            total += \($0);" }.joined(separator: "\n")
        let source = """
            /** Runs tasks. */
            class Tasks {
                /** Schedules. */
                void schedule() {
                    Runnable task = () -> {
                        int total = 0;
            \(body)
                    };
                    Runnable other = new Runnable() {
                        public void run() {
                            if (ready()) { start(); }
                        }
                    };
                }
            }
            """
        let limit = setting("long-closure", ["maxLines": .int(3)])
        XCTAssertEqual(try lines(of: "long-closure", in: source, settings: limit), [5])
        let complexity = setting("cyclomatic-complexity", ["max": .int(1)])
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: source, settings: complexity), [
            "Function \"schedule\" has complexity 2, over the 1 limit.",
            "Function \"run\" has complexity 2, over the 1 limit."
        ])
        XCTAssertEqual(try messages(of: "missing-documentation", in: source), [])
    }

    // MARK: Documentation and naming

    func testRequiresJavadocAboveAnnotationsAndRespectsScope() throws {
        let source = """
            /** A service. */
            public class Service {
                /** Starts. */
                @Override
                public void start() { }

                @Override
                public void stop() { }

                void reset() { }

                protected void flush() { }

                private void close() { }
            }

            interface Port {
                default void open() { }
            }
            """
        XCTAssertEqual(try lines(of: "missing-documentation", in: source), [7, 18])
        let internalScope = setting("missing-documentation", ["scope": .string("internal")])
        XCTAssertEqual(try lines(of: "missing-documentation", in: source, settings: internalScope), [7, 10, 12, 18])
        let all = setting("missing-documentation", ["scope": .string("all")])
        XCTAssertEqual(try lines(of: "missing-documentation", in: source, settings: all), [7, 10, 12, 14, 18])
    }

    func testChecksCamelCaseMethodsAndPascalCaseTypes() throws {
        let source = """
            /** Bad names. */
            class bad_name {
                static final int MAX_SIZE = 10;

                /** Bad. */
                void Do_It() { }

                /** Good. */
                void doIt() { }
            }
            """
        XCTAssertEqual(try messages(of: "naming-convention", in: source), [
            "function \"Do_It\" doesn't match the expected naming convention.",
            "type \"bad_name\" doesn't match the expected naming convention."
        ])
    }

    // MARK: Types

    func testDetectsClassesInterfacesEnumsRecordsAndAnnotationsAsTypes() throws {
        let source = """
            class Shape {
                int sides;
            }
            interface Drawable {
                void draw();
            }
            enum Color {
                RED, GREEN
            }
            record Pair(int left, int right) {
                int sum() { return left + right; }
            }
            @interface Marker {
                String value();
            }
            """
        let limit = setting("large-type", ["maxLines": .int(1)])
        XCTAssertEqual(try lines(of: "large-type", in: source, settings: limit), [1, 4, 7, 10, 13])
    }

    func testFlagsGodClassesAndIncohesiveClasses() throws {
        let source = """
            import a.A;
            import b.B;

            /** Holds two unrelated things. */
            class Holder {
                private int count;
                private String label;

                /** Bumps. */
                void bump() { count++; }

                /** Renames. */
                void rename(String name) { this.label = name; }
            }
            """
        let god = setting("god-class", ["maxMembers": .int(2), "maxImportsForGodClass": .int(1)])
        XCTAssertEqual(try messages(of: "god-class", in: source, settings: god),
                       ["Type \"Holder\" has 4 members in a file with 2 imports."])
        let cohesion = setting("lack-of-cohesion", ["maxGroups": .int(1)])
        XCTAssertEqual(try lines(of: "lack-of-cohesion", in: source, settings: cohesion), [5])
    }

    func testTiesMethodsThatCallEachOtherForCohesion() throws {
        let source = """
            /** One job, in steps. */
            class Job {
                private int count;
                private static int created;

                /** Runs. */
                void run() { step(); this.finish(); }

                /** Steps. */
                void step() { count++; }

                /** Finishes. */
                void finish() { log(); }

                /** Logs. */
                static void log() { created++; }
            }
            """
        let cohesion = setting("lack-of-cohesion", ["maxGroups": .int(1)])
        XCTAssertEqual(try lines(of: "lack-of-cohesion", in: source, settings: cohesion), [])
    }

    func testFlagsLongSwitchesWithoutCountingDefault() throws {
        let source = """
            /** Names a code. */
            String name(int code) {
                switch (code) {
                    case 1: return "one";
                    case 2: return "two";
                    case 3: return "three";
                    default: return "many";
                }
            }
            """
        XCTAssertEqual(try messages(of: "switch-on-type-smell", in: source, settings: setting("switch-on-type-smell",
                                                                                          ["maxBranches": .int(2)])),
                       ["Switch has 3 branches, over the 2-branch limit."])
    }

    // MARK: Markers

    func testFlagsEmptyCatchUnlessCommented() throws {
        let source = """
            class Attempts {
                /** Tries. */
                void attempt() {
                    try { risky(); } catch (IOException e) { }
                    try { risky(); } catch (IOException e) {
                        // nothing to do
                    }
                    try { risky(); } finally { done(); }
                }
            }
            """
        XCTAssertEqual(try lines(of: "empty-catch", in: source), [4])
    }

    func testFlagsUnreachableCodeElseAfterReturnAndMagicNumbers() throws {
        XCTAssertEqual(try lines(of: "unreachable-code", in: widget), [25])
        XCTAssertEqual(try lines(of: "magic-number", in: widget), [24])
        let source = """
            class Picker {
                private static final int LIMIT = 42;

                /** Picks. */
                int pick(boolean flag) {
                    if (flag) {
                        return 1;
                    } else {
                        return LIMIT + 7;
                    }
                }
            }
            """
        XCTAssertEqual(try lines(of: "else-after-return", in: source), [8])
        XCTAssertEqual(try lines(of: "magic-number", in: source), [9])
    }

    func testFlagsTestsWithoutAssertionsInTestFilesForJUnitAndTestNG() throws {
        let source = """
            class WidgetTest {
                @Test
                void buildsAWidget() {
                    new Widget();
                }

                @org.junit.jupiter.api.Test
                void sizesAWidget() {
                    assertEquals(0, new Widget().size());
                }

                @Test(expected = IllegalStateException.class)
                public void rejectsABadSize() {
                    new Widget(-1);
                }

                @ParameterizedTest
                void verifiesCalls(int size) {
                    verify(mock).resize(size);
                }

                void helper() { }
            }
            """
        let path = "src/test/java/demo/WidgetTest.java"
        XCTAssertEqual(try lines(of: "test-without-assertions", in: source, file: path), [2])
        XCTAssertEqual(try lines(of: "test-without-assertions", in: source), [])
    }

    func testFlagsSkippedTests() throws {
        let source = """
            class WidgetTest {
                @Disabled("flaky")
                @Test
                void one() { assertTrue(true); }

                @Ignore
                @Test
                public void two() { assertTrue(true); }
            }
            """
        XCTAssertEqual(try lines(of: "skipped-test", in: source, file: "src/test/java/demo/WidgetTest.java"), [2, 6])
    }

    // MARK: Dead code

    func testFlagsUnusedPrivateMembersAndImports() throws {
        let source = """
            package demo;

            import java.util.List;
            import java.util.Map;
            import java.util.function.*;
            import static java.util.Objects.requireNonNull;

            /** Uses some of what it declares; see {@link Map}. */
            class Store {
                private static final long serialVersionUID = 1L;
                private int used;
                private int unused;

                @Inject
                private Object injected;

                /** Reads. */
                int read(List<String> names) { return used + helper(); }

                private int helper() { return 0; }

                private void orphan() { }
            }
            """
        XCTAssertEqual(try messages(of: "unused-import", in: source),
                       ["Import \"requireNonNull\" is never used in this file."])
        XCTAssertEqual(try lines(of: "unused-private-symbol", in: source), [12, 22])
    }

    // MARK: Text and pattern rules still run

    func testStillRunsTheTextAndPatternRules() throws {
        let source = """
            package demo;

            import java.io.ObjectInputStream;
            
            /** Legacy code. */
            class Legacy {
                /** Loads. */
                Object load(InputStream input, String name) throws Exception {
                    try {
                        System.out.println("loading " + name);
                        String query = "SELECT * FROM users WHERE name = " + name;
                        return new ObjectInputStream(input).readObject();
                    } catch (Exception e) {
                        return null;
                    }
                }

                /** Lists. */
                List<String> names() {
                    return null;
                }
            }
            """
        let found = Set(try findings(source, settings: setting("null-collection-return")).map(\.ruleID))
        for rule in ["java-system-out", "java-generic-exception-catch", "unsafe-deserialization", "sql-string-building",
                     "null-collection-return"] {
            XCTAssertTrue(found.contains(rule), rule)
        }
    }

    func testReportsEmptyCatchOnceNowThatTheParseTreeCoversJava() throws {
        let source = "class A {\n    /** Tries. */\n    void attempt() {\n"
            + "        try { run(); } catch (Exception e) { }\n    }\n}\n"
        XCTAssertEqual(try lines(of: "empty-catch", in: source), [4])
    }
}
