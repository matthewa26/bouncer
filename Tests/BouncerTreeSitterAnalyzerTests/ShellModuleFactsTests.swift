import XCTest
import Foundation
import SwiftTreeSitter
import TreeSitterBash
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class ShellModuleFactsTests: XCTestCase {
    private func specifiers(_ contents: String) throws -> [String] {
        let parser = Parser()
        try parser.setLanguage(SwiftTreeSitter.Language(language: tree_sitter_bash()))
        let root = try XCTUnwrap(parser.parse(contents)?.rootNode)
        return ShellModuleFacts().facts(root: root) { node in
            Range(node.range, in: contents).map { String(contents[$0]) }
        }.imports.map(\.specifier)
    }

    func testRecordsLiteralSourcesRelativeToTheScriptFolder() throws {
        let contents = """
            #!/bin/bash
            source ./lib/env.sh
            . lib/log.sh
            source "$(dirname "$0")/common.sh"
            source "$(dirname "${BASH_SOURCE[0]}")/../shared/paths.sh"
            . "${BASH_SOURCE%/*}/util.sh"
            source "$(cd "$(dirname "$0")" && pwd)/helpers.sh"
            source ${0:A:h}/zsh/prompt.zsh
            source 'quoted dir/tool.sh'
            """
        XCTAssertEqual(try specifiers(contents), [
            "./lib/env.sh", "lib/log.sh", "./common.sh", "./../shared/paths.sh", "./util.sh", "./helpers.sh",
            "./zsh/prompt.zsh", "quoted dir/tool.sh"
        ])
    }

    func testSkipsComputedAndAbsolutePaths() throws {
        let contents = """
            source "$LIB_DIR/env.sh"
            source ~/.bashrc
            . /etc/profile
            source "$(git rev-parse --show-toplevel)/env.sh"
            source lib/*.sh
            source
            echo source ./not-a-source.sh
            """
        XCTAssertEqual(try specifiers(contents), [])
    }

    func testCountsSourcesAsImportsForCoupling() throws {
        let contents = (1...3).map { "source ./lib/part\($0).sh" }.joined(separator: "\n") + "\n"
        let settings = ["high-coupling": RuleSettings(
            enabled: true, severity: .warning, parameters: RuleParameters(values: ["maxImports": .int(2)])
        )]
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/run.sh"), language: .bash, contents: contents)
        let found = try TreeSitterAnalyzer(spec: .bash).analyze(file: file, context: context)
        XCTAssertEqual(found.filter { $0.ruleID == "high-coupling" }.count, 1)
    }
}
