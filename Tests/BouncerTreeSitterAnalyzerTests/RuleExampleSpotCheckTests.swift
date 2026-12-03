import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

/// Checks that the rule examples article's `before` code really trips its rule, and the `after` code doesn't,
/// for a spread of rules across the parse-tree languages.
final class RuleExampleSpotCheckTests: XCTestCase {
    private let specs: [String: (spec: TreeSitterLanguageSpec, path: String)] = [
        "typescript": (.typescript, "src/example.ts"), "javascript": (.javascript, "src/example.js"),
        "python": (.python, "app/example.py"), "go": (.go, "pkg/example.go"), "rust": (.rust, "src/example.rs"),
        "php": (.php, "src/Example.php"), "objc": (.objc, "Sources/Example.m"),
        "java": (.java, "src/main/java/demo/Example.java"),
        "c": (.c, "src/example.c"), "cpp": (.cpp, "src/example.cpp"), "bash": (.bash, "scripts/example.sh"),
        "powershell": (.powershell, "scripts/Example.ps1"), "sql": (.sql, "db/example.sql")
    ]

    private let checkedRules = [
        "js-loose-equality", "js-var", "explicit-any", "nested-ternary", "magic-number", "else-after-return",
        "unsorted-imports", "duplicate-import", "trailing-whitespace", "consecutive-blank-lines", "insecure-http-url",
        "generic-error-message", "test-sleep", "file-name-mismatch", "python-bare-except", "python-debug-print",
        "resource-leak", "test-real-clock", "go-debug-print", "go-unwrapped-error", "rust-unwrap", "rust-debug-print",
        "php-debug-output", "php-loose-comparison", "objc-debug-log", "java-system-out", "java-generic-exception-catch",
        "java-print-stack-trace",
        "c-gets-usage", "c-unsafe-string-function", "c-debug-print", "c-command-injection", "c-format-string",
        "cpp-raw-new-delete", "cpp-using-namespace-std", "cpp-debug-print", "shell-unchecked-cd", "shell-unquoted-variable",
        "c-cpp-comment", "c-else-placement", "c-call-paren-spacing", "c-explicit-null-comparison",
        "c-assignment-in-condition", "c-one-statement-per-line", "c-operator-spacing", "c-cast-spacing",
        "c-parenthesized-return", "c-sizeof-parens", "c-typedef-struct", "c-os-ifdef", "c-banned-format-specifier",
        "powershell-command-injection", "powershell-invoke-expression", "powershell-plaintext-password", "pipe-to-shell",
        "sql-select-star", "sql-missing-where", "sql-broad-grant", "sql-nested-subquery"
    ]

    private func reports(_ ruleID: String, in code: String, language: String) throws -> Bool {
        let (spec, defaultPath) = try XCTUnwrap(specs[language], "No parser for \(language)")
        let path = RuleExampleFixture.path(in: code) ?? defaultPath
        let url = URL(fileURLWithPath: "/repo/\(path)")
        let file = SourceFile(path: url, language: Language.from(fileExtension: url.pathExtension), contents: code)
        let context = AnalysisContext(
            repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: RuleExampleFixture.settings(enabling: ruleID)
        )
        return try TreeSitterAnalyzer(spec: spec).analyze(file: file, context: context).contains { $0.ruleID == ruleID }
    }

    func testExamplesTripTheirRuleOnlyBeforeTheFix() throws {
        let examples = try RuleExampleFixture.all()
        for ruleID in checkedRules {
            let example = try XCTUnwrap(examples[ruleID], "No example for \(ruleID)")
            XCTAssertTrue(try reports(ruleID, in: example.before, language: example.language), "\(ruleID) before")
            XCTAssertFalse(try reports(ruleID, in: example.after, language: example.language), "\(ruleID) after")
        }
    }
}
