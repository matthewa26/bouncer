import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

/// missing-file-header's `spdx` parameter, and the REUSE annotations that license files outside their headers.
final class SPDXHeaderTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("spdx-\(UUID().uuidString)")

    override func setUpWithError() throws {
        let reuse = root.appendingPathComponent(".reuse")
        try FileManager.default.createDirectory(at: reuse, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func findings(
        _ contents: String, at path: String, _ parameters: [String: RuleParameterValue]
    ) -> [Finding] {
        let file = SourceFile(path: root.appendingPathComponent(path), language: .c, contents: contents)
        let settings = RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: parameters))
        let context = AnalysisContext(repoRoot: root, ruleSettings: ["missing-file-header": settings])
        return MissingFileHeaderRule(profile: LanguageProfiles.profile(for: .c)).evaluate(file: file, context: context)
    }

    private let licensed = "/*\n * Widget parsing.\n *\n * SPDX-License-Identifier: MIT\n */\nint x;\n"
    private let unlicensed = "/*\n * Widget parsing.\n */\nint x;\n"

    func testRequiresAnSPDXLineNearTheTop() {
        XCTAssertTrue(findings(licensed, at: "lib/a.c", ["spdx": .bool(true)]).isEmpty)
        let found = findings(unlicensed, at: "lib/a.c", ["spdx": .bool(true)])
        XCTAssertEqual(found.map(\.message), ["File has no SPDX-License-Identifier line in its first 30 lines."])
        XCTAssertTrue(findings(unlicensed, at: "lib/a.c", [:]).isEmpty)
    }

    func testSpdxLinesBoundsTheSearch() {
        XCTAssertEqual(findings(licensed, at: "lib/a.c", ["spdx": .bool(true), "spdxLines": .int(3)]).count, 1)
    }

    func testAFileWithoutAHeaderIsReportedOnceForTheLicenseLine() {
        let found = findings("int x;\n", at: "lib/a.c", ["spdx": .bool(true)])
        XCTAssertEqual(found.map(\.message), ["File has no SPDX-License-Identifier line in its first 30 lines."])
        XCTAssertEqual(found.map(\.line), [1])
    }

    func testWithoutAPatternTheLicenseLineMaySitBelowAnIncludeGuard() {
        let guarded = "#ifndef WIDGET_H\n#define WIDGET_H\n" + licensed + "#endif\n"
        XCTAssertTrue(findings(guarded, at: "lib/widget.h", ["spdx": .bool(true)]).isEmpty)
        let found = findings(guarded, at: "lib/widget.h", ["spdx": .bool(true), "pattern": .string("SPDX")])
        XCTAssertEqual(found.map(\.message), ["File has no header comment."])
    }

    func testABannerAbovePreprocessorLinesIsTheFileHeader() {
        let banner = "/**********\n * Widget parsing.\n **********/\n#ifdef HAVE_WIDGETS\nint x;\n#endif\n"
        XCTAssertTrue(findings(banner, at: "lib/a.c", ["pattern": .string("Widget")]).isEmpty)
    }

    func testReuseTomlAnnotationsLicenseMatchingFiles() throws {
        let toml = """
        version = 1

        [[annotations]]
        path = ["docs/**", "tests/data/*.c"]
        SPDX-FileCopyrightText = "Example Authors"
        SPDX-License-Identifier = "MIT"

        [[annotations]]
        # copyright only, so no license
        path = "tests/nolicense/**"
        SPDX-FileCopyrightText = "Example Authors"

        [[annotations]]
        path = [
          'scripts/*.c',
        ]
        "SPDX-License-Identifier" = "MIT"
        """
        try toml.write(to: root.appendingPathComponent("REUSE.toml"), atomically: true, encoding: .utf8)
        let spdx: [String: RuleParameterValue] = ["spdx": .bool(true)]
        XCTAssertTrue(findings("int x;\n", at: "docs/a.c", spdx).isEmpty)
        XCTAssertTrue(findings("int x;\n", at: "tests/data/a.c", spdx).isEmpty)
        XCTAssertTrue(findings("int x;\n", at: "scripts/a.c", spdx).isEmpty)
        XCTAssertEqual(findings("int x;\n", at: "tests/data/deeper/a.c", spdx).count, 1)
        XCTAssertEqual(findings("int x;\n", at: "tests/nolicense/a.c", spdx).count, 1)
        XCTAssertEqual(findings("int x;\n", at: "docs/a.c", [:]).count, 1)
    }

    func testDep5StanzasLicenseMatchingFiles() throws {
        let dep5 = """
        Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
        Upstream-Name: widget

        Files: docs/* tests/data/*
         ./packages/*.c
        Copyright: Example Authors
        License: MIT

        Files: tests/nolicense/*
        Copyright: Example Authors
        """
        try dep5.write(to: root.appendingPathComponent(".reuse/dep5"), atomically: true, encoding: .utf8)
        let spdx: [String: RuleParameterValue] = ["spdx": .bool(true)]
        XCTAssertTrue(findings("int x;\n", at: "docs/deep/a.c", spdx).isEmpty)
        XCTAssertTrue(findings("int x;\n", at: "packages/a.c", spdx).isEmpty)
        XCTAssertEqual(findings("int x;\n", at: "tests/nolicense/a.c", spdx).count, 1)
        XCTAssertEqual(findings("int x;\n", at: "lib/a.c", spdx).count, 1)
    }
}
