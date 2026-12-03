import Foundation
import BouncerCore

/// Flags a body line longer than a configured maximum, so the message reads whole in `git log` on a terminal.
///
/// Leaves alone the lines that can't or shouldn't be wrapped: trailers, lines with a URL, indented lines (code,
/// logs, and output), quoted lines (`>`), and lines that are a single word, such as a long path.
public struct CommitBodyWrapRule: CommitRule {
    public static let ruleID = "commit-body-wrap"
    public let id = CommitBodyWrapRule.ruleID

    /// Creates the rule.
    public init() {}

    /// Flags every wrappable body line over `maxLength` characters.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's settings, with its `maxLength` parameter.
    /// - Returns: One finding per over-long line.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        let limit = maxLength(settings)
        let trailers = Set(message.trailers.map(\.number))
        let overLong = message.body.filter {
            $0.text.count > limit && !trailers.contains($0.number) && Self.isWrappable($0)
        }
        return overLong.map { line in
            let text = "Body line is \(line.text.count) characters, over the \(limit)-character limit; wrap it."
            return finding(at: line, text, in: message, settings: settings)
        }
    }

    /// Whether a line is prose that could be wrapped.
    ///
    /// - Parameter line: A body line.
    /// - Returns: `false` for indented, quoted, single-word, and URL-bearing lines.
    static func isWrappable(_ line: CommitLine) -> Bool {
        guard let first = line.text.first, !first.isWhitespace, first != ">" else { return false }
        return line.text.contains(" ") && !line.text.contains("://")
    }
}

/// Flags trailers a project doesn't use, or forbids, and trailers that aren't written `Key: value`.
public struct CommitTrailersRule: CommitRule {
    public static let ruleID = "commit-trailers"
    public let id = CommitTrailersRule.ruleID

    /// Creates the rule.
    public init() {}

    /// Checks the trailer block's syntax and keys, and every body line for a forbidden key.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's settings, with its `allowed` and `forbidden` key lists.
    /// - Returns: One finding per offending line.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        let policy = TrailerPolicy(settings.parameters)
        let trailerNumbers = Set(message.trailers.map(\.number))
        return message.body.compactMap { line in
            let trailerProblem = trailerNumbers.contains(line.number) ? policy.trailerProblem(line.text) : nil
            return (policy.forbiddenKeyProblem(line.text) ?? trailerProblem)
                .map { finding(at: line, $0, in: message, settings: settings) }
        }
    }
}

/// Which trailer keys a project allows and forbids, compared without regard to case.
struct TrailerPolicy {
    /// The keys the trailer block may use, as configured; empty allows any key.
    let allowed: [String]
    /// The keys no line may start with, lower-cased.
    let forbidden: Set<String>

    /// Reads the policy from the rule's parameters.
    ///
    /// - Parameter parameters: The rule's `allowed` and `forbidden` lists.
    init(_ parameters: RuleParameters) {
        allowed = parameters.stringList("allowed", default: [])
        forbidden = Set(parameters.stringList("forbidden", default: []).map { $0.lowercased() })
    }

    /// What's wrong with a body line that starts with a forbidden key, wherever it is.
    ///
    /// - Parameter line: The line's text.
    /// - Returns: The finding's message, or `nil` when the line doesn't start with a forbidden key.
    func forbiddenKeyProblem(_ line: String) -> String? {
        guard let key = CommitTrailers.key(of: line), forbidden.contains(key.lowercased()) else { return nil }
        return "\(key) isn't used in this project; remove it."
    }

    /// What's wrong with a line in the trailer block: how it's written, or a key the project doesn't use.
    ///
    /// - Parameter line: The line's text.
    /// - Returns: The finding's message, or `nil` for a well-formed trailer with an allowed key, or a continuation.
    func trailerProblem(_ line: String) -> String? {
        guard let key = CommitTrailers.key(of: line) else { return nil }
        if !CommitTrailers.isWellFormed(line) { return "Trailer \(key) isn't written \"\(key): value\"." }
        guard allowed.isEmpty || allowed.contains(where: { $0.caseInsensitiveCompare(key) == .orderedSame }) else {
            return "\(key) isn't a trailer this project uses; use one of " + allowed.joined(separator: ", ") + "."
        }
        return nil
    }
}

/// Flags email addresses in a commit message, apart from allowed addresses and domains.
public struct CommitEmailRule: CommitRule {
    public static let ruleID = "commit-email"
    public let id = CommitEmailRule.ruleID

    /// An email address.
    static let addressPattern = #"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#

    /// Creates the rule.
    public init() {}

    /// Flags every line with an address that isn't allowed.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's settings, with its `allow` list of addresses and domains.
    /// - Returns: One finding per line with a disallowed address.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        let allow = settings.parameters.stringList("allow", default: []).map { $0.lowercased() }
        return message.lines.compactMap { line in
            Self.addresses(in: line.text).first { !Self.isAllowed($0, allow: allow) }.map { address in
                finding(at: line, "Email address \(address) in the message; leave it out unless it's already public.",
                        in: message, settings: settings)
            }
        }
    }

    /// Every email address in a line.
    ///
    /// - Parameter text: The line.
    /// - Returns: The addresses, in order.
    static func addresses(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: addressPattern) else { return [] }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap { Range($0.range, in: text).map { String(text[$0]) } }
    }

    /// Whether an address is allowed: listed itself, or at a listed domain or one of its subdomains.
    ///
    /// - Parameters:
    ///   - address: The address.
    ///   - allow: The allowed addresses and domains, lower-cased.
    /// - Returns: `true` when the address may appear.
    static func isAllowed(_ address: String, allow: [String]) -> Bool {
        let lowered = address.lowercased()
        let domain = lowered.split(separator: "@").last.map(String.init) ?? ""
        return allow.contains { $0 == lowered || $0 == domain || domain.hasSuffix("." + $0) }
    }
}
