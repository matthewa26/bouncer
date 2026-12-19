import XCTest
import Foundation
import BouncerCore
@testable import BouncerConfig

final class RulePathConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> BouncerConfig {
        try JSONDecoder().decode(BouncerConfig.self, from: Data(json.utf8))
    }

    func testDecodesIncludeExcludeAndOverridesIntoTheRulesScope() throws {
        let config = try decode(#"""
        {"rules": {"long-function": {"severity": "warning", "include": ["src/**"], "exclude": ["src/gen/**"],
          "overrides": [{"paths": ["src/legacy/**"], "severity": "info", "params": {"maxLines": 80}}]}}}
        """#)
        let settings = try XCTUnwrap(config.resolvedRuleSettings()["long-function"])
        XCTAssertFalse(settings.at("tests/a.c").enabled)
        XCTAssertFalse(settings.at("src/gen/a.c").enabled)
        XCTAssertEqual(settings.at("src/a.c").severity, .warning)
        XCTAssertEqual(settings.at("src/legacy/a.c").severity, .info)
        XCTAssertEqual(settings.at("src/legacy/a.c").parameters.int("maxLines", default: 0), 80)
    }

    func testAnEntryWithoutPathSettingsRunsEverywhere() throws {
        let config = try decode(#"{"rules": {"long-function": {"severity": "error"}}}"#)
        XCTAssertEqual(config.resolvedRuleSettings()["long-function"]?.scope, .everywhere)
    }

    func testAHigherLayerReplacesIncludeAndExcludeAndAppendsItsOverrides() {
        let profile = RuleConfigEntry(
            include: nil, exclude: ["tests/**"], overrides: [RuleOverrideEntry(paths: ["lib/**"], severity: .info)]
        )
        let strict = RuleOverrideEntry(paths: ["lib/**"], severity: .error)
        let repo = RuleConfigEntry(include: ["lib/**"], exclude: ["docs/**"], overrides: [strict])
        let merged = BouncerConfig(rules: ["weak-crypto": profile]).merging(BouncerConfig(rules: ["weak-crypto": repo]))
        let entry = merged.rules?["weak-crypto"]
        XCTAssertEqual(entry?.include, ["lib/**"])
        XCTAssertEqual(entry?.exclude, ["docs/**"])
        XCTAssertEqual(entry?.overrides?.map(\.severity), [.info, .error])
        XCTAssertEqual(merged.resolvedRuleSettings()["weak-crypto"]?.at("lib/a.c").severity, .error)
    }

    func testALayerWithoutPathSettingsKeepsTheLowerLayers() {
        let anyOverride = RuleOverrideEntry(paths: ["a/**"])
        let profile = RuleConfigEntry(include: nil, exclude: ["tests/**"], overrides: [anyOverride])
        let repo = BouncerConfig(rules: ["r": RuleConfigEntry(severity: .error)])
        let merged = BouncerConfig(rules: ["r": profile]).merging(repo)
        XCTAssertEqual(merged.rules?["r"]?.exclude, ["tests/**"])
        XCTAssertEqual(merged.rules?["r"]?.overrides?.count, 1)
        XCTAssertEqual(merged.rules?["r"]?.severity, .error)
    }

    func testDecodesAnObjectOfStringsAsAStringMapParameter() throws {
        let config = try decode(
            #"{"rules": {"banned-function": {"params": {"functions": {"gets": "", "strcpy": "strlcpy"}}}}}"#
        )
        let parameters = config.resolvedRuleSettings()["banned-function"]?.parameters
        XCTAssertEqual(parameters?.stringMap("functions", default: [:]), ["gets": "", "strcpy": "strlcpy"])
    }

    func testCustomRulesGetSettingsAtTheirDeclaredSeverityUnlessRulesRegradesThem() throws {
        let config = try decode(#"""
        {"customRules": [{"id": "no-todo", "type": "pattern", "pattern": "TODO", "message": "m", "severity": "error"},
                         {"id": "no-fixme", "type": "pattern", "pattern": "FIXME", "message": "m"}],
         "rules": {"no-fixme": {"severity": "info", "exclude": ["vendor/**"]}}}
        """#)
        let settings = config.resolvedRuleSettings()
        XCTAssertEqual(settings["no-todo"]?.severity, .error)
        XCTAssertEqual(settings["no-fixme"]?.severity, .info)
        XCTAssertFalse(settings["no-fixme"]?.at("vendor/x.c").enabled ?? true)
        XCTAssertEqual(config.customPatternRules.map(\.id), ["no-todo", "no-fixme"])
    }

    func testEncodingRoundTripsAnEntryWithPathSettings() throws {
        let off = RuleOverrideEntry(paths: ["src/x/**"], enabled: false)
        var entry = RuleConfigEntry(include: ["src/**"], exclude: nil, overrides: [off])
        entry.enabled = true
        let data = try JSONEncoder().encode(entry)
        XCTAssertEqual(try JSONDecoder().decode(RuleConfigEntry.self, from: data), entry)
    }
}
