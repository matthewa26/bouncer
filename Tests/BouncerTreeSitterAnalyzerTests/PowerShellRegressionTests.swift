import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

/// Holds the parse-tree PowerShell analyzer to the heuristic one: every rule the heuristic analyzer reported on the
/// fixture (see `PowerShellBaselineTests`, which checks that list against it) still fires from the tree, for a script
/// and for a module.
final class PowerShellRegressionTests: XCTestCase {
    /// Lists the rules the parse-tree analyzer reports on the fixture at a path.
    ///
    /// - Parameter path: The fixture's repo-relative path.
    /// - Returns: The rule IDs.
    private func ruleIDs(path: String) throws -> Set<String> {
        let url = URL(fileURLWithPath: "/repo/\(path)")
        let file = SourceFile(path: url, language: .powershell, contents: PowerShellRuleFixture.script)
        let context = AnalysisContext(
            repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: PowerShellRuleFixture.settings
        )
        return Set(try TreeSitterAnalyzer(spec: .powershell).analyze(file: file, context: context).map(\.ruleID))
    }

    func testEveryHeuristicPowerShellRuleStillFiresFromTheTree() throws {
        for path in ["scripts/release.ps1", "Modules/Release/Release.psm1"] {
            let missing = PowerShellRuleFixture.heuristicRules.subtracting(try ruleIDs(path: path))
            XCTAssertEqual(missing, [], path)
        }
    }
}
