import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

/// A tree nested past `TreeDepth.maxAnalyzedDepth` goes to the fallback instead of the tree-based rules, whose
/// parent lookups would take hours on it.
final class TreeDepthTests: XCTestCase {
    private let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])

    /// JavaScript nesting `count` loops inside each other, each in the one before.
    private func nestedLoops(_ count: Int) -> SourceFile {
        let loops = String(repeating: "for (let i = 0; i < 1; i++) ", count: count)
        let contents = "let total = 0;\n" + loops + "total++;\n"
        return SourceFile(path: URL(fileURLWithPath: "/repo/test/nested.js"), language: .javascript, contents: contents)
    }

    func testADeeplyNestedFileGoesToTheFallbackWithoutModuleFacts() throws {
        let analyzer = TreeSitterAnalyzer(spec: .javascript, fallback: FallbackMarker())
        let deep = nestedLoops(TreeDepth.maxAnalyzedDepth)
        XCTAssertEqual(try analyzer.analyze(file: deep, context: context).map(\.ruleID), ["fallback"])
        XCTAssertNil(try analyzer.analyzeWithFacts(file: deep, context: context).facts)
        XCTAssertNil(try analyzer.moduleFacts(file: deep))
    }

    func testOrdinaryNestingStaysOnTheTree() throws {
        let analyzer = TreeSitterAnalyzer(spec: .javascript, fallback: FallbackMarker())
        let shallow = nestedLoops(20)
        XCTAssertFalse(try analyzer.analyze(file: shallow, context: context).map(\.ruleID).contains("fallback"))
        XCTAssertNotNil(try analyzer.moduleFacts(file: shallow))
    }
}
