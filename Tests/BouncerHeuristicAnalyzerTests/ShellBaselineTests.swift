import XCTest
import Foundation
import BouncerCore
@testable import BouncerHeuristicAnalyzer

/// Records which rules the heuristic analyzer reports on a synthetic bash script, the baseline
/// `ShellRegressionTests` holds the parse-tree analyzer to: every rule here must still fire there.
final class ShellBaselineTests: XCTestCase {
    func testHeuristicShellRulesOnTheFixture() throws {
        let url = URL(fileURLWithPath: "/repo/scripts/release.sh")
        let file = SourceFile(path: url, language: .bash, contents: ShellRuleFixture.script)
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: ShellRuleFixture.settings)
        let ids = Set(try HeuristicAnalyzer(language: .bash).analyze(file: file, context: context).map(\.ruleID))
        XCTAssertEqual(ids, ShellRuleFixture.heuristicRules)
    }
}
