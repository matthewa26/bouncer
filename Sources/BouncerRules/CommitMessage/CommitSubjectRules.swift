import Foundation
import BouncerCore

/// Flags a subject that doesn't match the project's pattern, such as `area: description`. Off until a `pattern`
/// is configured.
public struct CommitSubjectFormatRule: CommitRule {
    public static let ruleID = "commit-subject-format"
    public let id = CommitSubjectFormatRule.ruleID

    /// Creates the rule.
    public init() {}

    /// Flags the subject when it doesn't match `pattern`, describing the format with `hint` when one is set.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's settings, with its `pattern` and `hint` parameters.
    /// - Returns: One finding for a mismatched subject, or for a pattern that isn't a valid regular expression.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        let pattern = settings.parameters.string("pattern", default: "")
        guard let subject = message.checkedSubject, !pattern.isEmpty else { return [] }
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [finding(at: subject, "The pattern \(pattern) isn't a valid regular expression.", in: message,
                            settings: settings)]
        }
        let range = NSRange(subject.text.startIndex..., in: subject.text)
        guard regex.firstMatch(in: subject.text, range: range) == nil else { return [] }
        return [finding(at: subject, mismatch(pattern: pattern, settings: settings), in: message, settings: settings)]
    }

    /// Describes a mismatched subject.
    ///
    /// - Parameters:
    ///   - pattern: The configured pattern.
    ///   - settings: The rule's settings, with its optional `hint`.
    /// - Returns: The finding's message, naming the hint when one is configured and the pattern otherwise.
    private func mismatch(pattern: String, settings: RuleSettings) -> String {
        let hint = settings.parameters.string("hint", default: "")
        return "Subject doesn't follow the project's format: " + (hint.isEmpty ? "it must match \(pattern)." : hint)
    }
}

/// Flags a subject longer than a configured maximum character count.
public struct CommitSubjectLengthRule: CommitRule {
    public static let ruleID = "commit-subject-length"
    public let id = CommitSubjectLengthRule.ruleID

    /// Creates the rule.
    public init() {}

    /// Flags the subject when it's over `maxLength` characters.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's settings, with its `maxLength` parameter.
    /// - Returns: One finding for an over-long subject.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        let limit = maxLength(settings)
        guard let subject = message.checkedSubject, subject.text.count > limit else { return [] }
        let text = "Subject is \(subject.text.count) characters, over the \(limit)-character limit; "
            + "move the detail to the body."
        return [finding(at: subject, text, in: message, settings: settings)]
    }
}

/// Flags a subject ending in a period. An ellipsis is left alone.
public struct CommitSubjectPeriodRule: CommitRule {
    public static let ruleID = "commit-subject-period"
    public let id = CommitSubjectPeriodRule.ruleID

    /// Creates the rule.
    public init() {}

    /// Flags the subject when its last character is a single period.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's resolved settings.
    /// - Returns: One finding for a subject ending in a period.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        let ending = message.checkedSubject?.text.trimmingCharacters(in: .whitespaces) ?? ""
        guard let subject = message.checkedSubject, ending.hasSuffix("."), !ending.hasSuffix("..") else { return [] }
        return [finding(at: subject, "Subject ends with a period; drop it, as a title has none.", in: message,
                        settings: settings)]
    }
}

/// Flags a message whose second line isn't blank, so git's tools can't tell the subject from the body.
public struct CommitBlankLineRule: CommitRule {
    public static let ruleID = "commit-blank-line"
    public let id = CommitBlankLineRule.ruleID

    /// Creates the rule.
    public init() {}

    /// Flags the line after the subject when it isn't blank.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's resolved settings.
    /// - Returns: One finding at the second line, when it has text.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        guard let second = message.body.first, !second.isBlank else { return [] }
        let text = "The line after the subject isn't blank; add a blank line between the subject and the body."
        return [finding(at: second, text, in: message, settings: settings)]
    }
}
