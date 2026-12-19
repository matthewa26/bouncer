import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

/// Holds the parse-tree shell analyzer to the heuristic one: every rule the heuristic analyzer reported on the
/// fixture (see `ShellBaselineTests`, which checks that list against it) still fires from the tree, for bash and
/// for zsh that parses.
final class ShellRegressionTests: XCTestCase {
    private func ruleIDs(spec: TreeSitterLanguageSpec, path: String) throws -> Set<String> {
        let url = URL(fileURLWithPath: "/repo/\(path)")
        let file = SourceFile(path: url, language: spec.coreLanguage, contents: ShellRuleFixture.script)
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: ShellRuleFixture.settings)
        return Set(try TreeSitterAnalyzer(spec: spec).analyze(file: file, context: context).map(\.ruleID))
    }

    func testEveryHeuristicShellRuleStillFiresFromTheTree() throws {
        for (spec, path) in [(TreeSitterLanguageSpec.bash, "scripts/release.sh"), (.zsh, "scripts/release.zsh")] {
            let missing = ShellRuleFixture.heuristicRules.subtracting(try ruleIDs(spec: spec, path: path))
            XCTAssertEqual(missing, [], path)
        }
    }
}
