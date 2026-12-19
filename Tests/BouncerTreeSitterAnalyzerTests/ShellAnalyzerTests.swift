import XCTest
import Foundation
import BouncerCore
import BouncerRules
@testable import BouncerTreeSitterAnalyzer

/// Stands in for the heuristic analyzer, reporting one `fallback` finding so a test can tell it took the file.
struct FallbackMarker: LanguageAnalyzer {
    let supportedLanguage = Language.zsh

    func analyze(file: SourceFile, context: AnalysisContext) throws -> [Finding] {
        [Finding(ruleID: "fallback", severity: .warning, filePath: file.path, line: 1, message: "")]
    }

    func measureFunctions(file: SourceFile) throws -> [FunctionMeasure]? { nil }
}

final class ShellAnalyzerTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "scripts/deploy.sh", settings: [String: RuleSettings] = [:]
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let url = URL(fileURLWithPath: "/repo/\(name)")
        let language = Language.from(file: url, contents: contents)
        let file = SourceFile(path: url, language: language, contents: contents)
        let spec: TreeSitterLanguageSpec = language == .zsh ? .zsh : .bash
        return try TreeSitterAnalyzer(spec: spec, fallback: FallbackMarker()).analyze(file: file, context: context)
    }

    private func messages(
        of ruleID: String, in contents: String, file: String = "scripts/deploy.sh",
        settings: [String: RuleSettings] = [:]
    ) throws -> [String] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func lines(
        of ruleID: String, in contents: String, file: String = "scripts/deploy.sh",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private let deploy = """
        #!/bin/bash
        set -euo pipefail

        # Deploys a build to a host.
        deploy_build() {
          local host="$1" retries=0
          local -a targets
          for target in "${targets[@]}"; do
            while [[ -n "$host" && $retries -lt 3 ]]; do
              retries=$((retries + 1))
            done
          done
          case "$host" in
            prod) echo prod ;;
            *) echo "$target" ;;
          esac
          check_host "$host" && echo ok || echo bad
        }
        """

    // MARK: Language and dispatch

    func testMapsShellExtensionsAndShebangsToTheirShell() {
        XCTAssertEqual(Language.from(fileExtension: "sh"), .bash)
        XCTAssertEqual(Language.from(fileExtension: "zsh"), .zsh)
        let bin = URL(fileURLWithPath: "/repo/bin/deploy")
        XCTAssertEqual(Language.from(file: bin, contents: "#!/bin/bash\necho hi\n"), .bash)
        XCTAssertEqual(Language.from(file: bin, contents: "#!/usr/bin/env zsh\nprint hi\n"), .zsh)
        XCTAssertEqual(Language.from(file: bin, contents: "#!/usr/bin/env -S sh -e\necho hi\n"), .bash)
        XCTAssertEqual(Language.from(file: bin, contents: "#!/usr/bin/env python3\nprint()\n"), .other(""))
        XCTAssertEqual(Language.from(file: bin, contents: "echo #!/bin/bash\n"), .other(""))
        let text = URL(fileURLWithPath: "/repo/notes.txt")
        XCTAssertEqual(Language.from(file: text, contents: "#!/bin/bash\n"), .other("txt"))
    }

    // MARK: Function shape

    func testMeasuresComplexityAndNesting() throws {
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: deploy,
                                    settings: setting("cyclomatic-complexity", ["max": .int(3)])),
                       ["Function \"deploy_build\" has complexity 8, over the 3 limit."])
        XCTAssertEqual(try messages(of: "cognitive-complexity", in: deploy,
                                    settings: setting("cognitive-complexity", ["max": .int(3)])),
                       ["Function \"deploy_build\" has cognitive complexity 5, over the 3 limit."])
        XCTAssertEqual(try messages(of: "nesting-depth", in: deploy,
                                    settings: setting("nesting-depth", ["maxDepth": .int(1)])),
                       ["Function \"deploy_build\" has control flow nested 2 deep, over the 1 limit."])
    }

    func testScoresElifAndElseOnceEach() throws {
        let source = """
            # Grades a score.
            grade() {
              if (( $1 > 90 )); then
                echo A
              elif (( $1 > 80 )); then
                echo B
              else
                echo C
              fi
            }
            """
        XCTAssertEqual(try messages(of: "cognitive-complexity", in: source,
                                    settings: setting("cognitive-complexity", ["max": .int(0)])),
                       ["Function \"grade\" has cognitive complexity 3, over the 0 limit."])
    }

    func testCountsLocalDeclarationsAsLocals() throws {
        let source = """
            # Sums.
            sum() {
              local a=1 b
              declare -a c
              typeset d=4
              declare -g shared=1
              export PATH_EXTRA=1
              total=0
              local a=2
            }
            """
        XCTAssertEqual(try messages(of: "too-many-locals", in: source,
                                    settings: setting("too-many-locals", ["maxLocals": .int(3)])),
                       ["Function \"sum\" has 4 local variables, over the 3 limit."])
        XCTAssertEqual(try messages(of: "long-function", in: source,
                                    settings: setting("long-function", ["maxLines": .int(5)])),
                       ["Function \"sum\" has 8 logical lines, over the 5-line limit."])
    }

    func testMeasuresBothFunctionForms() throws {
        let source = """
            # One.
            first() {
              echo 1
              echo 1
            }
            # Two.
            function second {
              echo 2
              echo 2
            }
            # Three.
            function third() {
              echo 3
              echo 3
            }
            """
        let found = try messages(of: "long-function", in: source, settings: setting("long-function",
                                                                                    ["maxLines": .int(1)]))
        XCTAssertEqual(found.count, 3)
        XCTAssertTrue(found.allSatisfy { $0.contains("first") || $0.contains("second") || $0.contains("third") })
    }

    // MARK: Documentation and naming

    func testCountsACommentDirectlyAboveAsDocumentation() throws {
        let source = """
            # Builds everything.
            build() { make; }

            # Separated by a blank line.

            clean() { make clean; }
            install() { make install; }
            """
        XCTAssertEqual(try lines(of: "missing-documentation", in: source,
                                 settings: setting("missing-documentation", ["scope": .string("all")])), [6, 7])
    }

    func testAcceptsSnakeKebabNamespacedAndPrivateNames() throws {
        let source = """
            # Ok.
            build_all() { :; }
            # Ok.
            git-sync() { :; }
            # Ok.
            pkg::install() { :; }
            # Ok.
            _helper() { :; }
            # Not ok.
            BuildAll() { :; }
            # Not ok.
            function camelCase { :; }
            """
        XCTAssertEqual(try lines(of: "naming-convention", in: source), [10, 12])
    }

    // MARK: Single-location rules

    func testFlagsMagicNumbersInTestsButNotExitCodesOrSettings() throws {
        let source = """
            # Waits.
            wait_for() {
              local tries=0 limit=30
              sleep 15
              head -n 20 "$1" >&2
              echo "${1:0:8}" $(( tries * 60 ))
              for size in 4 8 16; do echo "$size"; done
              case "$1" in 404) exit 3 ;; esac
              if [[ $tries -gt 5 ]] || (( limit > 99 )); then
                return 2
              fi
            }
            """
        XCTAssertEqual(try lines(of: "magic-number", in: source), [9, 9])
    }

    func testFlagsCodeAfterExitOrReturnButNotLaterBranches() throws {
        let source = """
            # Stops.
            stop() {
              if [[ -z "$1" ]]; then
                return 1
              else
                echo go
              fi
              case "$1" in
                quit) exit 0; echo never ;;
              esac
              while true; do
                break 2>/dev/null
                echo skipped
              done
              exit 0
              # a comment is fine
              echo unreachable
            }
            """
        XCTAssertEqual(try lines(of: "unreachable-code", in: source).sorted(), [9, 13, 17])
        XCTAssertEqual(try lines(of: "else-after-return", in: source), [5])
    }

    func testFlagsElifAfterExitButNotABranchThatFallsThrough() throws {
        let source = """
            # Checks.
            check() {
              if [[ $1 == a ]]; then
                exit 1
              elif [[ $1 == b ]]; then
                echo b
              fi
              if [[ $1 == c ]]; then
                echo c
              else
                echo d
              fi
            }
            """
        XCTAssertEqual(try lines(of: "else-after-return", in: source), [5])
    }

    func testFlagsLongBooleanTests() throws {
        let source = """
            # Validates.
            valid() {
              [[ -n $a && -n $b && -n $c && -n $d && -n $e ]]
            }
            """
        XCTAssertEqual(try lines(of: "long-boolean-expression", in: source), [3])
    }

    func testTreatsAComparisonWithTheArgumentCountAsNamed() throws {
        let source = "[ \"$#\" -eq 5 ] || exit 2\n[[ $# -lt 4 ]] && exit 2\n[[ ${#items[@]} -gt 7 ]] && echo many\n"
        XCTAssertEqual(try lines(of: "magic-number", in: source), [3])
    }

    func testLeavesArgumentParsingOutOfTheBranchCountRules() throws {
        let branches = (1...7).map { "    opt\($0)) echo \($0) ;;" }.joined(separator: "\n")
        let limit = setting("switch-on-type-smell", ["maxBranches": .int(6)])
        for subject in ["\"${1:-}\"", "$1", "\"$@\""] {
            let source = "case \(subject) in\n\(branches)\nesac\n"
            XCTAssertEqual(try lines(of: "switch-on-type-smell", in: source, settings: limit), [], subject)
        }
        let getopts = "while getopts abcdefg flag; do\n  case \"$flag\" in\n\(branches)\n  esac\ndone\n"
        XCTAssertEqual(try lines(of: "switch-on-type-smell", in: getopts, settings: limit), [])
        let value = "case \"$mode\" in\n\(branches)\nesac\n"
        XCTAssertEqual(try lines(of: "switch-on-type-smell", in: value, settings: limit), [1])
    }

    // MARK: zsh through the bash grammar

    func testKeepsZshThatParsesOnTheTree() throws {
        let source = """
            #!/usr/bin/env zsh
            setopt err_exit no_unset
            typeset -a parts
            parts=(a b c)
            local here=${0:A:h}
            if [[ -n $ZSH_VERSION && ${#parts} -gt 1 ]]; then
              print -r -- "many"
            fi
            autoload -Uz compinit && compinit
            # Stops.
            stop() {
              exit 0
              print never
            }
            """
        let found = try findings(source, file: "zsh/stop.zsh")
        XCTAssertFalse(found.contains { $0.ruleID == "fallback" })
        XCTAssertEqual(found.filter { $0.ruleID == "unreachable-code" }.map(\.line), [13])
    }

    func testFallsBackWhenZshSyntaxSwallowsTheFile() throws {
        let joined = """
            # Joins.
            join_all() {
              print ${(j:,:)@}
            }
            # Says.
            say() {
              print hi
            }
            """
        XCTAssertEqual(try findings(joined, file: "zsh/join.zsh").map(\.ruleID), ["fallback"])
        let qualified = """
            # Lists.
            list_files() {
              local f
              for f in **/*.txt(.N); do
                print $f
              done
            }
            # Runs.
            run() {
              list_files
            }
            """
        XCTAssertEqual(try findings(qualified, file: "zsh/list.zsh").map(\.ruleID), ["fallback"])
        let flag = "#!/usr/bin/env zsh\nsetopt no_unset\n(( $+commands[git] )) && print git\nprint done\n"
        XCTAssertEqual(try findings(flag, file: "zsh/git.zsh").map(\.ruleID), ["fallback"])
    }

    func testReadsBashFilesWithErrorsFromTheTree() throws {
        let source = "# Joins.\njoin_all() {\n  print ${(j:,:)@}\n}\n"
        XCTAssertFalse(try findings(source).contains { $0.ruleID == "fallback" })
    }
}
