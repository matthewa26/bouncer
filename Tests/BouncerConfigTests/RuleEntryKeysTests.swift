import XCTest
import Foundation
@testable import BouncerConfig

final class RuleEntryKeysTests: XCTestCase {
    private func warnings(_ json: String) -> [String] {
        RuleEntryKeys.warnings(in: Data(json.utf8), file: "/repo/.bouncer")
    }

    func testWarnsAboutAnUnknownKeyAndSuggestsTheKnownOne() {
        XCTAssertEqual(warnings(#"{"rules": {"banned-function": {"parameters": {"functions": ["gets"]}}}}"#), [
            #"warning: /repo/.bouncer: rule "banned-function" has unknown key "parameters", which is ignored; "#
                + #"did you mean "params"?"#
        ])
        XCTAssertEqual(warnings(#"{"rules": {"long-function": {"severty": "error"}}}"#), [
            #"warning: /repo/.bouncer: rule "long-function" has unknown key "severty", which is ignored; "#
                + #"did you mean "severity"?"#
        ])
    }

    func testWarnsAboutUnknownKeysInOverridesWithoutASuggestionWhenNothingIsClose() {
        let found = warnings(#"{"rules": {"r": {"overrides": [{"paths": ["a/**"]}, {"path": ["b"], "colour": 1}]}}}"#)
        XCTAssertEqual(found, [
            #"warning: /repo/.bouncer: rule "r" override 2 has unknown key "colour", which is ignored."#,
            #"warning: /repo/.bouncer: rule "r" override 2 has unknown key "path", which is ignored; did you mean "#
                + #""paths"?"#
        ])
    }

    func testKnownKeysAndOtherSectionsAreQuiet() {
        let json = #"""
        {"output": {"whatever": 1}, "rules": {"r": {"enabled": true, "severity": "info", "params": {},
          "include": [], "exclude": [],
          "overrides": [{"paths": [], "enabled": false, "severity": "error", "params": {}}]}}}
        """#
        XCTAssertEqual(warnings(json), [])
        XCTAssertEqual(warnings("not json"), [])
    }

    func testTheLoaderReportsWarningsButStillLoadsTheFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent(".bouncer")
        try Data(#"{"rules": {"r": {"severity": "error", "parameters": {"max": 1}}}}"#.utf8).write(to: path)
        let collected = WarningLog()
        let config = try ConfigLoader(warn: collected.append).read(path)
        XCTAssertEqual(config.rules?["r"]?.severity, .error)
        XCTAssertEqual(collected.lines.count, 1)
        XCTAssertTrue(collected.lines.first?.contains(path.path) == true)
    }

    func testEditDistance() {
        XCTAssertEqual(RuleEntryKeys.editDistance("severty", "severity"), 1)
        XCTAssertEqual(RuleEntryKeys.editDistance("", "abc"), 3)
        XCTAssertNil(RuleEntryKeys.suggestion(for: "xyz", among: RuleEntryKeys.entryKeys))
    }
}

/// Collects warnings a loader reports.
private final class WarningLog {
    private(set) var lines: [String] = []
    func append(_ line: String) { lines.append(line) }
}
