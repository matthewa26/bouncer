import XCTest
import Foundation
@testable import BouncerCore

/// The files a path-scope engine test analyzes.
private struct ScopedFiles: TargetFileProvider {
    let files: [URL]
    func targetFiles() throws -> [URL] { files }
}

/// The same one line for every file.
private struct OneLineContents: FileContentsProvider {
    func contents(of url: URL) throws -> String { "let x = 1\n" }
}

/// Reports `scoped-rule` once per file when its settings there enable it, at their severity, with their `tag`.
private struct SettingsReadingAnalyzer: LanguageAnalyzer {
    let supportedLanguage: Language = .swift
    func analyze(file: SourceFile, context: AnalysisContext) throws -> [Finding] {
        let settings = context.settings(for: "scoped-rule")
        guard settings.enabled else { return [] }
        let tag = settings.parameters.string("tag", default: "base")
        return [Finding(ruleID: "scoped-rule", severity: settings.severity, filePath: file.path, line: 1, message: tag)]
    }
}

/// Reports `whole-rule` in every file it's given when its settings enable it, as a cross-file rule would.
private struct EveryFileWholeAnalyzer: ChangeAnalyzer {
    func findings(for files: [SourceFile], context: AnalysisContext) -> [Finding] {
        guard context.settings(for: "whole-rule").enabled else { return [] }
        return files.map { Finding(ruleID: "whole-rule", severity: .warning, filePath: $0.path, line: 1, message: "") }
    }
}

final class RulePathScopeTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/repo")

    private func run(_ settings: [String: RuleSettings]) throws -> [Finding] {
        let files = ["src/a.swift", "tests/b.swift", "docs/c.swift"].map { root.appendingPathComponent($0) }
        let engine = AnalysisEngine(
            fileProvider: ScopedFiles(files: files), contentsProvider: OneLineContents(),
            knownAnalyzers: [.swift: SettingsReadingAnalyzer()], fallbackAnalyzer: SettingsReadingAnalyzer(),
            context: AnalysisContext(repoRoot: root, ruleSettings: settings), change: EveryFileWholeAnalyzer()
        )
        return try engine.run().findings
    }

    private func paths(_ findings: [Finding], _ ruleID: String) -> [String] {
        findings.filter { $0.ruleID == ruleID }.map { RepoPath.relative($0.filePath, to: root) }
    }

    private func settings(enabled: Bool = true, _ scope: RulePathScope) -> RuleSettings {
        RuleSettings(enabled: enabled, severity: .warning, parameters: .empty, scope: scope)
    }

    func testExcludeKeepsAPerFileRuleOutOfMatchingFiles() throws {
        let findings = try run(["scoped-rule": settings(RulePathScope(exclude: ["tests/**", "docs/**"]))])
        XCTAssertEqual(paths(findings, "scoped-rule"), ["src/a.swift"])
    }

    func testIncludeLimitsAPerFileRuleToMatchingFiles() throws {
        let findings = try run(["scoped-rule": settings(RulePathScope(include: ["tests/**"]))])
        XCTAssertEqual(paths(findings, "scoped-rule"), ["tests/b.swift"])
    }

    func testTheLastMatchingOverrideWinsAndParametersMergeOverTheRules() throws {
        let overrides = [
            RulePathOverride(paths: ["tests/**", "docs/**"], severity: .info, parameters: ["tag": .string("first")]),
            RulePathOverride(paths: ["docs/**"], severity: .error)
        ]
        let findings = try run(["scoped-rule": settings(RulePathScope(overrides: overrides))])
        XCTAssertEqual(findings.filter { $0.ruleID == "scoped-rule" }.map(\.severity), [.warning, .info, .error])
        XCTAssertEqual(findings.filter { $0.ruleID == "scoped-rule" }.map(\.message), ["base", "first", "first"])
    }

    func testAnOverrideCanSwitchAnOffRuleOnInSomePaths() throws {
        let scope = RulePathScope(overrides: [RulePathOverride(paths: ["src/**"], enabled: true)])
        let off = settings(enabled: false, scope)
        let findings = try run(["scoped-rule": off, "whole-rule": off])
        XCTAssertEqual(paths(findings, "scoped-rule"), ["src/a.swift"])
        XCTAssertEqual(paths(findings, "whole-rule"), ["src/a.swift"])
    }

    func testIncludeAndExcludeAreFinalEvenAgainstAnOverride() {
        let reenabled = RulePathOverride(paths: ["tests/**"], enabled: true)
        let scope = RulePathScope(exclude: ["tests/**"], overrides: [reenabled])
        XCTAssertFalse(settings(scope).at("tests/b.swift").enabled)
        XCTAssertTrue(settings(scope).at("src/a.swift").enabled)
    }

    func testFindingsOfRulesThatSeeEveryFileAreFilteredAndRegradedByTheirFile() throws {
        let strict = RulePathOverride(paths: ["tests/**"], severity: .error)
        let scope = RulePathScope(exclude: ["docs/**"], overrides: [strict])
        let findings = try run(["whole-rule": settings(scope)]).filter { $0.ruleID == "whole-rule" }
        XCTAssertEqual(paths(findings, "whole-rule"), ["src/a.swift", "tests/b.swift"])
        XCTAssertEqual(findings.map(\.severity), [.warning, .error])
    }

    func testAFileSettingsResolutionHasNoScopeOfItsOwn() {
        let scoped = settings(RulePathScope(include: ["src/**"])).at("src/a.swift")
        XCTAssertEqual(scoped.scope, .everywhere)
        XCTAssertTrue(scoped.enabled)
    }

    func testRegradingAFindingKeepsItsSpan() {
        let finding = Finding(ruleID: "r", severity: .warning, filePath: root, line: 2, message: "m").spanning(to: 9)
        XCTAssertEqual(finding.regraded(to: .info).endLine, 9)
        XCTAssertEqual(finding.regraded(to: .info).severity, .info)
    }

    func testStringMapParametersAcceptAListAsKeysWithEmptyValues() {
        let parameters = RuleParameters(values: ["a": .stringList(["gets"]), "b": .stringMap(["malloc": "xmalloc"])])
        XCTAssertEqual(parameters.stringMap("a", default: [:]), ["gets": ""])
        XCTAssertEqual(parameters.stringMap("b", default: [:]), ["malloc": "xmalloc"])
        XCTAssertEqual(parameters.stringMap("c", default: ["x": "y"]), ["x": "y"])
    }
}
