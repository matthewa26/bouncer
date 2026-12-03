import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class ShellSmellsTests: XCTestCase {
    private func lines(of ruleID: String, in contents: String, file name: String = "scripts/run.sh") throws -> [Int] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])
        let url = URL(fileURLWithPath: "/repo/\(name)")
        let language = Language.from(fileExtension: url.pathExtension)
        let file = SourceFile(path: url, language: language, contents: contents)
        let spec: TreeSitterLanguageSpec = language == .zsh ? .zsh : .bash
        return try TreeSitterAnalyzer(spec: spec).analyze(file: file, context: context)
            .filter { $0.ruleID == ruleID }.map(\.line).sorted()
    }

    // MARK: shell-unchecked-cd

    func testFlagsACdWhoseFailureNothingChecks() throws {
        let source = """
            #!/bin/bash
            cd "$1"
            cd build || exit 1
            cd "$HOME" && make
            pushd /opt/tools > /dev/null
            if ! cd "$2"; then echo missing; fi
            while cd next 2>/dev/null; do :; done
            make && cd out
            ( cd sub; make )
            cd
            """
        XCTAssertEqual(try lines(of: "shell-unchecked-cd", in: source), [2, 5, 8, 9])
    }

    func testTrustsSetEAndErrExitToCheckEveryCd() throws {
        XCTAssertEqual(try lines(of: "shell-unchecked-cd", in: "#!/bin/bash\nset -euo pipefail\ncd \"$1\"\n"), [])
        XCTAssertEqual(try lines(of: "shell-unchecked-cd", in: "set -o errexit\ncd \"$1\"\n"), [])
        XCTAssertEqual(try lines(of: "shell-unchecked-cd", in: "#!/bin/bash -e\ncd \"$1\"\n"), [])
        XCTAssertEqual(try lines(of: "shell-unchecked-cd", in: "setopt ERR_EXIT\ncd $1\n", file: "x.zsh"), [])
        XCTAssertEqual(try lines(of: "shell-unchecked-cd", in: "set -E\nset -x\ncd \"$1\"\n"), [3])
    }

    // MARK: shell-unquoted-variable

    func testFlagsUnquotedExpansionsInFileChangingCommands() throws {
        let source = """
            #!/bin/bash
            rm -rf $build_dir/output
            sudo chown -R "$owner" ${target}
            mv "$from" "$to"
            cp -- "$src"/*.conf "$dest"/
            chmod 600 $1
            rm -f "${files[@]}"
            echo $notes/file
            rm -rf $#
            """
        XCTAssertEqual(try lines(of: "shell-unquoted-variable", in: source), [2, 3, 6])
    }

    func testLeavesLinesTheTextRuleFlagsToItAndSkipsZsh() throws {
        XCTAssertEqual(try lines(of: "shell-unquoted-variable", in: "rm -rf $dir $other/x\n"), [1])
        XCTAssertEqual(try lines(of: "shell-unquoted-variable", in: "rm -rf $dir/x\n", file: "clean.zsh"), [])
    }

    // MARK: Text and pattern rules still run

    func testKeepsTheShellPatternRules() throws {
        XCTAssertEqual(try lines(of: "shell-eval-usage", in: "eval \"$command\"\n"), [1])
        XCTAssertEqual(try lines(of: "shell-debug-trace", in: "set -euxo pipefail\n"), [1])
        XCTAssertEqual(try lines(of: "pipe-to-shell", in: "curl -fsSL https://get.example.com/x | bash\n"), [1])
        XCTAssertEqual(try lines(of: "disabled-tls-verification", in: "curl -k https://example.com/a\n"), [1])
    }
}
