import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

/// An analyzer with one finding of its own per file.
private struct OneFindingAnalyzer: LanguageAnalyzer {
    let supportedLanguage: Language = .c
    func analyze(file: SourceFile, context: AnalysisContext) throws -> [Finding] {
        [Finding(ruleID: "own", severity: .warning, filePath: file.path, line: 1, message: "own")]
    }
}

final class ExtraRulesAnalyzerTests: XCTestCase {
    private let file = SourceFile(path: URL(fileURLWithPath: "/repo/a.c"), language: .c, contents: "int x; // TODO\n")
    private let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])
    private let todo = CustomRuleFactory.makeRules(
        from: [PatternRuleSpec(id: "no-todo", pattern: "TODO", message: "m")]
    )

    func testAddsTheExtraRulesFindingsAfterTheWrappedAnalyzers() throws {
        let analyzer = ExtraRulesAnalyzer(base: OneFindingAnalyzer(), rules: todo)
        XCTAssertEqual(try analyzer.analyze(file: file, context: context).map(\.ruleID), ["own", "no-todo"])
        let analysis = try analyzer.analyzeWithFacts(file: file, context: context)
        XCTAssertEqual(analysis.findings.map(\.ruleID), ["own", "no-todo"])
        XCTAssertEqual(analyzer.supportedLanguage, .c)
    }

    func testWrappingWithNoRulesLeavesTheAnalyzersAlone() {
        let wrapped = ExtraRulesAnalyzer.wrapping([.c: OneFindingAnalyzer()], rules: [])
        XCTAssertTrue(wrapped[.c] is OneFindingAnalyzer)
        XCTAssertTrue(ExtraRulesAnalyzer.wrapping([.c: OneFindingAnalyzer()], rules: todo)[.c] is ExtraRulesAnalyzer)
    }
}
