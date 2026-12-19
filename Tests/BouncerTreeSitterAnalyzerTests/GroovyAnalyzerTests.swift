import XCTest
import Foundation
import BouncerCore
import BouncerRules
@testable import BouncerTreeSitterAnalyzer

final class GroovyAnalyzerTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "src/main/groovy/Widget.groovy",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/\(name)"), language: .groovy, contents: contents)
        return try TreeSitterAnalyzer(spec: .groovy).analyze(file: file, context: context)
    }

    private func messages(
        of ruleID: String, in contents: String, file: String = "src/main/groovy/Widget.groovy",
        settings: [String: RuleSettings] = [:]
    ) throws -> [String] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func lines(
        of ruleID: String, in contents: String, file: String = "src/main/groovy/Widget.groovy",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private let widget = """
        package demo

        import groovy.transform.CompileStatic

        /** A widget. */
        @CompileStatic
        class Widget {
            private int size

            /** Configures the widget. */
            void configure(int width, String name, boolean animated) {
                if (width > 0) {
                    for (step in steps) {
                        while (animated && step > 0) {
                            break
                        }
                    }
                }
                size = width
            }

            /** Lays out the widget. */
            private int layout() {
                return size * 3
                println "never"
            }
        }
        """

    // MARK: Language and dispatch

    func testMapsGroovyGradleAndJenkinsfilesToGroovy() {
        XCTAssertEqual(Language.from(fileExtension: "groovy"), .groovy)
        XCTAssertEqual(Language.from(fileExtension: "gradle"), .groovy)
        XCTAssertEqual(LanguageProfiles.profile(for: .groovy).lineCommentPrefixes, ["//"])
    }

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

    func testScoresElseAndElseIfOnceEach() throws {
        let source = """
            /** Grades a score. */
            String grade(int score) {
                if (score > 90) {
                    return 'A'
                } else if (score > 80) {
                    return 'B'
                } else {
                    return 'C'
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
        let locals = (1...4).map { "    def value\($0) = $0" }.joined(separator: "\n")
        let source = "/** Sums. */\nint sum() {\n\(locals)\n    // a comment\n    /* and a block */\n    return 0\n}"
        XCTAssertEqual(try messages(of: "too-many-locals", in: source, settings: setting("too-many-locals",
                                                                                     ["maxLocals": .int(3)])),
                       ["Function \"sum\" has 4 local variables, over the 3 limit."])
        XCTAssertEqual(try messages(of: "long-function", in: source, settings: setting("long-function",
                                                                                   ["maxLines": .int(5)])),
                       ["Function \"sum\" has 7 logical lines, over the 5-line limit."])
    }

    func testMeasuresConstructorsAndScriptMethods() throws {
        let source = """
            /** A point. */
            class Point {
                /** Makes a point. */
                Point(x, y, z) {
                    this.x = x
                }
            }

            /** Says hello. */
            def greet(name, greeting, punctuation) {
                println "${greeting} ${name}${punctuation}"
            }
            """
        let limit = setting("long-parameter-list", ["maxParameters": .int(2)])
        XCTAssertEqual(try messages(of: "long-parameter-list", in: source, settings: limit), [
            "Function \"constructor\" has 3 parameters, over the 2 limit.",
            "Function \"greet\" has 3 parameters, over the 2 limit."
        ])
    }

    func testMeasuresClosuresAsAnonymousFunctionsButNotBlocks() throws {
        let source = """
            /** Doubles each. */
            List<Integer> doubled(List<Integer> values) {
                if (values) {
                    return values.collect { value -> value * 2 }
                }
                []
            }
            """
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/A.groovy"), language: .groovy, contents: source)
        let measures = try XCTUnwrap(try TreeSitterAnalyzer(spec: .groovy).measureFunctions(file: file))
        XCTAssertEqual(measures.map(\.name), ["doubled", nil])
    }

    // MARK: Documentation and naming

    func testRequiresGroovydocAboveAnnotationsAndRespectsScope() throws {
        let source = """
            class Service {
                /** Runs it. */
                @Override
                void run() { }

                void stop() { }

                protected void pause() { }

                private void reset() { }
            }
            """
        XCTAssertEqual(try lines(of: "missing-documentation", in: source), [6])
        let internalScope = setting("missing-documentation", ["scope": .string("internal")])
        XCTAssertEqual(try lines(of: "missing-documentation", in: source, settings: internalScope), [6, 8])
    }

    func testChecksNamingButAcceptsSpockFeatureNames() throws {
        let source = """
            /** A spec. */
            class widgetSpec extends Specification {
                def "adds two numbers"() {
                    expect:
                    1 + 1 == 2
                }

                /** Badly named. */
                def bad_name() { }
            }
            """
        XCTAssertEqual(try messages(of: "naming-convention", in: source), [
            "function \"bad_name\" doesn't match the expected naming convention.",
            "type \"widgetSpec\" doesn't match the expected naming convention."
        ])
        XCTAssertEqual(try messages(of: "missing-documentation", in: source), [])
    }

    // MARK: Closures and build scripts

    func testFlagsLongClosuresButNotClassOrMethodBodies() throws {
        let body = (1...4).map { "        println \($0)" }.joined(separator: "\n")
        let source = "/** A job. */\nclass Job {\n    /** Runs. */\n    void run() {\n"
            + "        items.each { item ->\n\(body)\n        }\n\(body)\n    }\n}"
        XCTAssertEqual(try lines(of: "long-closure", in: source, settings: setting("long-closure",
                                                                               ["maxLines": .int(3)])), [5])
    }

    func testSkipsConfigurationBlocksInGradleScriptsAndJenkinsfiles() throws {
        let gradle = """
            dependencies {
                implementation 'org.example:lib:1.0'
                implementation 'org.example:other:1.0'
                testImplementation 'org.example:test:1.0'
            }
            tasks.register('hello') {
                doLast {
                    println 'one'
                    println 'two'
                    println 'three'
                }
            }

            """
        let pipeline = """
            pipeline {
                stages {
                    stage('Build') {
                        steps {
                            sh 'make'
                            sh 'make check'
                            sh 'make install'
                        }
                    }
                }
            }

            """
        let limit = setting("long-closure", ["maxLines": .int(2)])
        XCTAssertEqual(try findings(gradle, file: "build.gradle", settings: limit).map(\.ruleID), [])
        XCTAssertEqual(try findings(pipeline, file: "Jenkinsfile", settings: limit).map(\.ruleID), [])
        XCTAssertEqual(try lines(of: "long-closure", in: gradle, file: "src/Tasks.groovy", settings: limit), [1, 6])
    }

    func testReadsAClosureSplitFromItsCallAsAClosure() throws {
        let source = """
            /** Doubles. */
            def doubled(values) {
                def result = values.collect {
                    println it
                    println it
                    it * 2
                }
                result
            }
            """
        let limit = setting("long-closure", ["maxLines": .int(2)])
        XCTAssertEqual(try lines(of: "long-closure", in: source, settings: limit), [3])
    }

    func testSkipsSpockBlocksAsClosures() throws {
        let source = """
            class ResultSpec extends Specification {
                def "reads the result"() {
                    expect:
                    with(result) {
                        name == 'a'
                        size == 1
                        valid
                    }
                }
            }
            """
        let limit = setting("long-closure", ["maxLines": .int(2)])
        XCTAssertEqual(try lines(of: "long-closure", in: source, file: "src/test/groovy/ResultSpec.groovy",
                                 settings: limit), [])
    }

    // MARK: Types

    func testDetectsClassesInterfacesEnumsAndTraitsAsTypes() throws {
        let source = """
            /** A shape. */
            interface Shape {
                double area()
            }

            enum Color {
                RED, GREEN
            }

            trait Flying {
                /** Flies. */
                void fly() { println 'fly' }
            }
            """
        let limit = setting("large-type", ["maxLines": .int(1)])
        XCTAssertEqual(try messages(of: "large-type", in: source, settings: limit), [
            "Type \"Shape\" has 3 logical lines, over the 1-line limit.",
            "Type \"Color\" has 3 logical lines, over the 1-line limit.",
            "Type \"Flying\" has 4 logical lines, over the 1-line limit."
        ])
    }

    func testFlagsGodClassesAndIncohesiveClasses() throws {
        let source = """
            import a.A
            import b.B

            /** Holds two unrelated things. */
            class Holder {
                int count
                String label

                /** Bumps. */
                void bump() { count++ }

                /** Renames. */
                void rename(String name) { this.label = name }
            }
            """
        let god = setting("god-class", ["maxMembers": .int(2), "maxImportsForGodClass": .int(1)])
        XCTAssertEqual(try messages(of: "god-class", in: source, settings: god),
                       ["Type \"Holder\" has 4 members in a file with 2 imports."])
        let cohesion = setting("lack-of-cohesion", ["maxGroups": .int(1)])
        XCTAssertEqual(try lines(of: "lack-of-cohesion", in: source, settings: cohesion), [5])
    }

    func testFlagsLongSwitches() throws {
        let source = """
            /** Names a code. */
            String name(int code) {
                switch (code) {
                    case 1: return 'one'
                    case 2: return 'two'
                    default: return 'many'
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
            /** Tries. */
            void attempt() {
                try { risky() } catch (IOException e) { }
                try { risky() } catch (IOException e) {
                    // nothing to do
                }
                try { risky() } finally { done() }
            }
            """
        XCTAssertEqual(try lines(of: "empty-catch", in: source), [3])
    }

    func testFlagsUnreachableCodeAndElseAfterReturn() throws {
        XCTAssertEqual(try lines(of: "unreachable-code", in: widget), [25])
        let source = """
            /** Picks. */
            int pick(boolean flag) {
                if (flag) {
                    return 1
                } else {
                    return 2
                }
            }
            """
        XCTAssertEqual(try lines(of: "else-after-return", in: source), [5])
    }

    func testFlagsSpockFeaturesWithoutAssertionsInTestFiles() throws {
        let source = """
            class WidgetSpec extends Specification {
                def "builds a widget"() {
                    given:
                    def widget = new Widget()
                }

                def "sizes a widget"() {
                    expect:
                    new Widget().size == 0
                }
            }
            """
        XCTAssertEqual(try lines(of: "test-without-assertions", in: source,
                                 file: "src/test/groovy/WidgetSpec.groovy"), [2])
        XCTAssertEqual(try lines(of: "test-without-assertions", in: source, file: "src/main/groovy/Widget.groovy"), [])
    }
}
