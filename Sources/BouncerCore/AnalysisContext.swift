import Foundation

/// The state a `Rule` or `LanguageAnalyzer` needs beyond the file itself.
///
/// Everything a rule might need that isn't the file's own content lives here,
/// so `Rule.evaluate` stays a pure function of `(SourceFile, AnalysisContext)`
/// and is trivial to unit test with a hand-built context.
public struct AnalysisContext: Sendable {
    /// The repository root, used by rules that report paths relative to it.
    public let repoRoot: URL

    /// Resolved settings for every rule, keyed by rule identifier.
    public let ruleSettings: [String: RuleSettings]

    /// Whether any rule's settings change by path, so `forFile(at:)` and `keepingInScope(_:)` have work to do.
    private let hasPathScopes: Bool

    /// Creates an analysis context.
    ///
    /// - Parameters:
    ///   - repoRoot: The repository root.
    ///   - ruleSettings: Resolved settings for every rule, keyed by rule identifier.
    public init(repoRoot: URL, ruleSettings: [String: RuleSettings]) {
        self.repoRoot = repoRoot
        self.ruleSettings = ruleSettings
        hasPathScopes = ruleSettings.values.contains { !$0.scope.isEverywhere }
    }

    /// Looks up a rule's settings, falling back to enabled-with-defaults.
    ///
    /// - Parameter ruleID: The rule's identifier.
    /// - Returns: The configured settings, or `RuleSettings.defaultEnabled`.
    public func settings(for ruleID: String) -> RuleSettings {
        ruleSettings[ruleID] ?? .defaultEnabled
    }

    /// This context as the per-file rules see it in one file: every rule's settings resolved for its path.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The file's context.
    public func forFile(at path: String) -> AnalysisContext {
        guard hasPathScopes else { return self }
        return AnalysisContext(repoRoot: repoRoot, ruleSettings: ruleSettings.mapValues { $0.at(path) })
    }

    /// This context as the rules that look at every file at once see it: a rule an override switches on in some
    /// paths runs, and `keepingInScope(_:)` then drops its findings elsewhere.
    public var forWholeProject: AnalysisContext {
        guard hasPathScopes else { return self }
        return AnalysisContext(repoRoot: repoRoot, ruleSettings: ruleSettings.mapValues(\.anywhere))
    }

    /// Applies every rule's path settings to its findings, judging each by the file it's reported in: drops a
    /// finding where its rule is off, and re-grades one where a matching override sets a severity.
    ///
    /// - Parameter findings: The findings.
    /// - Returns: The findings left, in order.
    public func keepingInScope(_ findings: [Finding]) -> [Finding] {
        guard hasPathScopes else { return findings }
        return findings.compactMap { finding in
            guard let scope = ruleSettings[finding.ruleID]?.scope, !scope.isEverywhere else { return finding }
            let path = RepoPath.relative(finding.filePath, to: repoRoot)
            guard settings(for: finding.ruleID).at(path).enabled else { return nil }
            return scope.overrides(at: path).compactMap(\.severity).last.map(finding.regraded(to:)) ?? finding
        }
    }
}
