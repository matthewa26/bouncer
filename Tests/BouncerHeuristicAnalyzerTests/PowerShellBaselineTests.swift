import XCTest
import Foundation
import BouncerCore
@testable import BouncerHeuristicAnalyzer

/// Records which rules the heuristic analyzer reports on a synthetic PowerShell script, the baseline
/// `PowerShellRegressionTests` holds the parse-tree analyzer to: every rule here must still fire there.
final class PowerShellBaselineTests: XCTestCase {
    func testHeuristicPowerShellRulesOnTheFixture() throws {
        let url = URL(fileURLWithPath: "/repo/scripts/release.ps1")
        let file = SourceFile(path: url, language: .powershell, contents: PowerShellRuleFixture.script)
        let context = AnalysisContext(
            repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: PowerShellRuleFixture.settings
        )
        let ids = Set(try HeuristicAnalyzer(language: .powershell).analyze(file: file, context: context).map(\.ruleID))
        XCTAssertEqual(ids, PowerShellRuleFixture.heuristicRules)
    }
}
