import XCTest
import Foundation
import BouncerCore
@testable import BouncerHeuristicAnalyzer

/// Records which rules the heuristic analyzer reports on a synthetic SQL migration, the baseline `SQLRegressionTests`
/// holds the parse-tree analyzer to: every rule here must still fire there.
final class SQLBaselineTests: XCTestCase {
    func testHeuristicSQLRulesOnTheFixture() throws {
        let url = URL(fileURLWithPath: "/repo/db/release.sql")
        let file = SourceFile(path: url, language: .sql, contents: SQLRuleFixture.script)
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: SQLRuleFixture.settings)
        let ids = Set(try HeuristicAnalyzer(language: .sql).analyze(file: file, context: context).map(\.ruleID))
        XCTAssertEqual(ids, SQLRuleFixture.heuristicRules)
    }
}
