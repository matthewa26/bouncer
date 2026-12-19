import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

/// Holds the parse-tree SQL analyzer to the heuristic one: every rule the heuristic analyzer reported on the fixture
/// (see `SQLBaselineTests`, which checks that list against it) still fires from the tree.
final class SQLRegressionTests: XCTestCase {
    private func ruleIDs(_ contents: String) throws -> Set<String> {
        let url = URL(fileURLWithPath: "/repo/db/release.sql")
        let file = SourceFile(path: url, language: .sql, contents: contents)
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: SQLRuleFixture.settings)
        return Set(try TreeSitterAnalyzer(spec: .sql).analyze(file: file, context: context).map(\.ruleID))
    }

    func testEveryHeuristicSQLRuleStillFiresFromTheTree() throws {
        let found = try ruleIDs(SQLRuleFixture.script)
        XCTAssertEqual(SQLRuleFixture.heuristicRules.subtracting(found), [])
        XCTAssertTrue(found.isSuperset(of: ["long-function", "cyclomatic-complexity"]), "\(found)")
    }
}
