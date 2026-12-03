import Foundation
import BouncerCore

/// Flags a line longer than a configured maximum character count.
///
/// `ignorePatterns` lists regular expressions; a line with a match anywhere isn't checked, such as `[" https://"]`
/// for a style that lets a link run past the limit rather than break it. An invalid pattern is ignored.
public struct LongLineRule: Rule {
    public static let ruleID = "long-lines"
    public let id = LongLineRule.ruleID

    /// Creates the rule. Line length is language-agnostic, so no profile is needed.
    public init() {}

    /// Flags every line longer than the configured maximum that no `ignorePatterns` entry matches.
    ///
    /// - Parameters:
    ///   - file: The file to scan.
    ///   - context: Repo-wide state, including this rule's `maxLength` and `ignorePatterns` parameters.
    /// - Returns: One finding per over-long line.
    public func evaluate(file: SourceFile, context: AnalysisContext) -> [Finding] {
        let settings = context.settings(for: id)
        guard settings.enabled else { return [] }
        let limit = LineLimit(settings.parameters)
        return file.lines.indices.filter { limit.isExceeded(by: file.lines[$0]) }.map { index in
            let message = "Line is \(file.lines[index].count) characters, over the \(limit.maxLength)-character limit."
            let line = index + 1
            return Finding(ruleID: id, severity: settings.severity, filePath: file.path, line: line, message: message)
        }
    }
}

/// The length a line may reach, and the lines exempt from it.
private struct LineLimit {
    /// The longest line allowed unless `maxLength` says otherwise.
    private static let defaultMaxLength = 120
    /// The longest line allowed.
    let maxLength: Int
    /// The patterns that exempt a line they match.
    private let ignored: [NSRegularExpression]

    /// Reads the rule's `maxLength` and `ignorePatterns`.
    ///
    /// - Parameter parameters: The rule's parameters.
    init(_ parameters: RuleParameters) {
        maxLength = parameters.int("maxLength", default: Self.defaultMaxLength)
        ignored = parameters.stringList("ignorePatterns", default: []).compactMap(Self.compiled)
    }

    /// Reports whether a line runs past the limit and no ignore pattern matches it.
    ///
    /// - Parameter line: The line.
    /// - Returns: Whether it's too long.
    func isExceeded(by line: Substring) -> Bool {
        line.count > maxLength && !ignored.contains { TextMatching.matches($0, line) }
    }

    /// Compiles one of `ignorePatterns`.
    ///
    /// - Parameter pattern: The regular expression.
    /// - Returns: The compiled expression, or `nil` when it doesn't compile, so it's ignored.
    private static func compiled(_ pattern: String) -> NSRegularExpression? {
        do {
            return try NSRegularExpression(pattern: pattern)
        } catch {
            return nil
        }
    }
}
