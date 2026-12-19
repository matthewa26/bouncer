import XCTest
import Foundation
import BouncerCore
import SwiftTreeSitter
import TreeSitterGroovy
@testable import BouncerTreeSitterAnalyzer

final class GroovySmellsTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String, settings: [String: RuleSettings] = [:]
    ) throws -> [Finding] {
        let parser = Parser()
        try parser.setLanguage(SwiftTreeSitter.Language(language: tree_sitter_groovy()))
        let root = try XCTUnwrap(parser.parse(contents)?.rootNode)
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/\(name)"), language: .groovy, contents: contents)
        return GroovySmells().findings(in: SmellTree(root: root, file: file, context: context))
    }

    private func lines(of ruleID: String, in contents: String, file: String = "src/main/groovy/Widget.groovy") throws
        -> [Int] {
        try findings(contents, file: file).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func messages(of ruleID: String, in contents: String, file: String = "Jenkinsfile") throws -> [String] {
        try findings(contents, file: file).filter { $0.ruleID == ruleID }.map(\.message)
    }

    // MARK: groovy-debug-print

    private let printingClass = """
        class Widget {
            def render(int size) {
                println "size ${size}"
                print('x')
                printf('%d', size)
                System.out.println("out")
                System.err.println 'err'
                log.println('kept')
                out.print('kept')
                return size
            }
        }
        """

    func testFlagsPrintsInApplicationClasses() throws {
        XCTAssertEqual(try lines(of: "groovy-debug-print", in: printingClass), [3, 4, 5, 6, 7])
        let message = try findings(printingClass, file: "src/main/groovy/Widget.groovy").first?.message
        XCTAssertEqual(message, "Remove println debug output, or log it with a logger instead.")
    }

    func testIgnoresPrintsInTestsScriptsAndPrograms() throws {
        for path in ["src/test/groovy/WidgetSpec.groovy", "src/integrationTest/groovy/Widget.groovy",
                     "lib/WidgetSpec.groovy", "lib/WidgetTest.groovy", "lib/WidgetTests.groovy",
                     "build.gradle", "tools/run.gsh", "Jenkinsfile"] {
            XCTAssertEqual(try lines(of: "groovy-debug-print", in: printingClass, file: path), [], path)
        }
        XCTAssertEqual(try lines(of: "groovy-debug-print", in: "def x = 1\nprintln x\n"), [], "No class: a script")
        let program = "class Tool {\n    static void main(String[] args) {\n        println 'hi'\n    }\n}\n"
        XCTAssertEqual(try lines(of: "groovy-debug-print", in: program), [])
        XCTAssertEqual(try lines(of: "groovy-debug-print", in: "interface Port {}\nprintln 'x'\n"), [2])
    }

    // MARK: groovy-eval

    func testFlagsCodeEvaluatedFromNonLiteralStrings() throws {
        let contents = """
            class Rules {
                GroovyShell shell
                def apply(String code, String name) {
                    Eval.me(code)
                    Eval.x(name, "x + ${code}")
                    groovy.util.Eval.xy(1, 2, code)
                    new GroovyShell().evaluate(code)
                    new GroovyShell(binding).parse(code)
                    shell.run(code, [])
                    def loader = new GroovyClassLoader()
                    loader.parseClass(code)
                    new GroovyClassLoader().parseClass(new File(name))
                }
            }
            """
        XCTAssertEqual(try lines(of: "groovy-eval", in: contents), [4, 5, 6, 7, 8, 9, 11, 12])
        XCTAssertTrue(try messages(of: "groovy-eval", in: contents).first?.hasPrefix("Eval.me runs a string") == true)
    }

    func testIgnoresLiteralCodeAndUnrelatedMethods() throws {
        let contents = """
            class Rules {
                def apply(String code) {
                    Eval.me('1 + 1')
                    Eval.x(4, "x * 2")
                    new GroovyShell().evaluate('''return 1''')
                    calculator.evaluate(code)
                    template.parse(code)
                    Eval.me()
                }
            }
            """
        XCTAssertEqual(try lines(of: "groovy-eval", in: contents), [])
    }

    // MARK: groovy-command-execution

    func testFlagsExecuteOnBuiltCommands() throws {
        let contents = """
            class Git {
                def log(String ref, String cmd, Job job) {
                    "git log ${ref}".execute()
                    cmd.execute()
                    ['sh', '-c', ref].execute()
                    ("git show " + ref).execute(null, new File('.'))
                    def line = "git tag $ref"
                    line.execute()
                    [ref, '--version'].execute()
                    job.command.execute()
                }
            }
            """
        XCTAssertEqual(try lines(of: "groovy-command-execution", in: contents), [3, 4, 5, 6, 8, 9, 10])
    }

    func testIgnoresLiteralCommandsArgumentListsAndOtherExecutes() throws {
        let contents = """
            class Git {
                def log(String ref, Statement statement) {
                    "ls -la".execute()
                    'git status'.execute()
                    ['git', 'log', ref].execute()
                    ['sh', '-c', 'make all'].execute()
                    def fixed = 'git fetch'
                    fixed.execute()
                    statement.execute()
                    executor.execute(task)
                    query.execute()
                }
            }
            """
        XCTAssertEqual(try lines(of: "groovy-command-execution", in: contents), [])
    }

    // MARK: jenkins-sh-interpolation

    func testFlagsShellStepsInterpolatingParameters() throws {
        let contents = """
            pipeline {
                stages {
                    stage('Build') {
                        steps {
                            sh "make ${params.TARGET}"
                            sh(script: "deploy --env ${params.ENV}", returnStdout: true)
                            sh script: "echo $params.NAME"
                            bat "build.cmd ${params['FLAVOR']}"
                            powershell("Write-Output ${params.MESSAGE}")
                        }
                    }
                }
            }
            """
        XCTAssertEqual(try findings(contents, file: "Jenkinsfile").map(\.line), [5, 6, 7, 8, 9])
        XCTAssertEqual(try messages(of: "jenkins-sh-interpolation", in: contents).first,
                       "sh interpolates ${params.TARGET} into its script, so a build parameter can inject commands; "
                           + "use a single-quoted script and let the shell expand the parameter's environment "
                           + "variable.")
    }

    func testFlagsShellStepsInterpolatingBoundCredentials() throws {
        let contents = """
            node {
                withCredentials([string(credentialsId: 'api', variable: 'API_KEY'),
                                 usernamePassword(credentialsId: 'db', usernameVariable: 'DB_USER',
                                                  passwordVariable: 'DB_PASS')]) {
                    sh "curl -H 'X-Key: ${API_KEY}' https://ci.acme.test/hook"
                    sh "psql -U $DB_USER --password=${env.DB_PASS}"
                    sh 'curl -H "X-Key: $API_KEY" https://ci.acme.test/hook'
                    sh "echo ${env.BUILD_ID}"
                }
                sh "echo ${API_KEY}"
            }
            """
        XCTAssertEqual(try lines(of: "jenkins-sh-interpolation", in: contents, file: "Jenkinsfile"), [5, 6])
        XCTAssertTrue(try messages(of: "jenkins-sh-interpolation", in: contents).first?
            .hasPrefix("sh interpolates the credential API_KEY into its script") == true)
    }

    func testIgnoresSingleQuotedAndHarmlessShellSteps() throws {
        let contents = """
            pipeline {
                steps {
                    sh 'make "$TARGET"'
                    sh '''deploy --env "$ENV"'''
                    sh "make ${env.BRANCH_NAME}"
                    sh(script: 'ls', returnStatus: true)
                    echo "Building ${params.TARGET}"
                    runner.sh "make ${params.TARGET}"
                }
            }
            """
        XCTAssertEqual(try lines(of: "jenkins-sh-interpolation", in: contents, file: "Jenkinsfile"), [])
    }

    // MARK: Rule examples

    func testExamplesTripTheirRuleOnlyBeforeTheFix() throws {
        let examples = try RuleExampleFixture.all()
        let rules = ["groovy-debug-print", "groovy-eval", "groovy-command-execution", "jenkins-sh-interpolation"]
        for ruleID in rules {
            let example = try XCTUnwrap(examples[ruleID], "No example for \(ruleID)")
            let path = ruleID.hasPrefix("jenkins") ? "Jenkinsfile" : "src/main/groovy/Example.groovy"
            XCTAssertNotEqual(try lines(of: ruleID, in: example.before, file: path), [], "\(ruleID) before")
            XCTAssertEqual(try lines(of: ruleID, in: example.after, file: path), [], "\(ruleID) after")
        }
    }

    // MARK: Settings

    func testADisabledRuleReportsNothing() throws {
        let off = [
            "groovy-eval": RuleSettings(enabled: false, severity: .warning, parameters: RuleParameters(values: [:]))
        ]
        let found = try findings("class A { def f(c) { Eval.me(c) } }\n", file: "src/A.groovy", settings: off)
        XCTAssertEqual(found, [])
    }
}
