import XCTest
import Foundation
import BouncerCore
@testable import BouncerConfig

/// `.bouncer`'s `suppressionComments`: decoding, layering, and the error for a pattern that doesn't compile.
final class SuppressionCommentsConfigTests: XCTestCase {
    private var scratchDir: URL!

    override func setUpWithError() throws {
        scratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bouncer-suppression-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratchDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: scratchDir)
    }

    private func decode(_ json: String) throws -> BouncerConfig {
        try JSONDecoder().decode(BouncerConfig.self, from: Data(json.utf8))
    }

    func testDecodesAndTheRepoLayerReplacesTheGlobalOne() throws {
        let global = try decode(#"{"suppressionComments": [{"pattern": "NOLINT", "rules": {"x": "long-lines"}}]}"#)
        let repo = try decode(#"{"suppressionComments": [{"pattern": "noqa", "scope": "line", "rules": {}}]}"#)
        XCTAssertEqual(global.suppressionComments?.first?.rules["x"]?.ids, ["long-lines"])
        XCTAssertEqual(global.merging(repo).suppressionComments?.map(\.pattern), ["noqa"])
        XCTAssertEqual(global.merging(.empty).suppressionComments?.map(\.pattern), ["NOLINT"])
    }

    func testAPatternThatDoesntCompileIsAConfigError() throws {
        let path = scratchDir.appendingPathComponent(".bouncer")
        try #"{"suppressionComments": [{"pattern": "!lint! (", "rules": {}}]}"#
            .write(to: path, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ConfigLoader().read(path)) {
            XCTAssertEqual($0 as? ConfigError, .invalidSuppressionPattern(path: path.path, pattern: "!lint! ("))
        }
    }
}
