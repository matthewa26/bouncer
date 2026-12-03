import BouncerCore

/// A check on a commit message, run by `bouncer commit-msg` rather than on source files.
///
/// Configured through `.bouncer`'s `rules` map like any rule: each has a stable ID that can be enabled, disabled,
/// re-severitied, and given parameters.
public protocol CommitRule: Sendable {
    /// The rule's stable identifier, such as `"commit-subject-length"`.
    var id: String { get }

    /// Inspects a commit message and returns every violation found.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's resolved settings.
    /// - Returns: Zero or more findings.
    func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding]
}

extension CommitRule {
    /// Builds one of this rule's findings.
    ///
    /// - Parameters:
    ///   - line: The message line the finding is about.
    ///   - text: What's wrong, and how to fix it.
    ///   - message: The commit message, for the file it was read from.
    ///   - settings: The rule's settings, for its severity.
    /// - Returns: The finding.
    func finding(at line: CommitLine, _ text: String, in message: CommitMessage, settings: RuleSettings) -> Finding {
        Finding(ruleID: id, severity: settings.severity, filePath: message.file, line: line.number, message: text)
    }

    /// The line length the rule allows: its `maxLength` parameter, or `CommitRules.defaultMaxLength`.
    ///
    /// - Parameter settings: The rule's settings.
    /// - Returns: The most characters a line may have.
    func maxLength(_ settings: RuleSettings) -> Int {
        settings.parameters.int("maxLength", default: CommitRules.defaultMaxLength)
    }
}

/// Every built-in commit-message rule, and which run when `.bouncer` doesn't mention them.
public enum CommitRules {
    /// Every commit-message rule, in the order the catalog lists them.
    public static let all: [any CommitRule] = [
        CommitSubjectFormatRule(), CommitSubjectLengthRule(), CommitSubjectPeriodRule(), CommitImperativeMoodRule(),
        CommitBlankLineRule(), CommitBodyWrapRule(), CommitTrailersRule(), CommitEmailRule()
    ]

    /// The rules that run without a `.bouncer` entry. The rest are off until configured, since commit conventions
    /// differ between projects; a blank line after the subject is the one that git's own tools rely on.
    public static let onByDefault: Set<String> = [CommitBlankLineRule.ruleID]

    /// The longest subject or body line the length rules allow when `maxLength` isn't set: 72 columns leave room
    /// for the indent `git log` adds in an 80-column terminal, and most style guides use the same limit.
    public static let defaultMaxLength = 72

    /// Every rule ID, for documentation and tests.
    public static var ruleIDs: [String] {
        all.map(\.id)
    }

    /// Runs every enabled rule over a message. `fixup!`, `squash!`, and `amend!` commits are skipped, since a
    /// rebase folds them into the commit they name.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - ruleSettings: Resolved settings for every configured rule, keyed by ID.
    /// - Returns: The findings, in line order.
    public static func findings(in message: CommitMessage, ruleSettings: [String: RuleSettings]) -> [Finding] {
        guard message.kind != .autosquash else { return [] }
        let findings = all.flatMap { rule in
            settings(for: rule.id, in: ruleSettings).map { rule.evaluate(message, settings: $0) } ?? []
        }
        return findings.sorted { ($0.line, $0.ruleID) < ($1.line, $1.ruleID) }
    }

    /// A rule's settings when it should run: its `.bouncer` entry, or the defaults for a rule that's on by default.
    ///
    /// - Parameters:
    ///   - ruleID: The rule.
    ///   - ruleSettings: Resolved settings for every configured rule.
    /// - Returns: The settings, or `nil` when the rule is off.
    static func settings(for ruleID: String, in ruleSettings: [String: RuleSettings]) -> RuleSettings? {
        let fallback = onByDefault.contains(ruleID) ? RuleSettings.defaultEnabled : nil
        let settings = ruleSettings[ruleID] ?? fallback
        return settings?.enabled == true ? settings : nil
    }
}
