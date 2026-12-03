import Foundation

/// One reported violation of a rule.
public struct Finding: Sendable, Equatable {
    /// The identifier of the rule that produced this finding, such as `"long-function"`.
    public let ruleID: String

    /// The severity this finding was reported at.
    public let severity: Severity

    /// The file the finding applies to.
    public let filePath: URL

    /// The 1-indexed line the finding points to.
    public let line: Int

    /// The 1-indexed last line of the code the finding is about, such as the closing brace of a function that's
    /// too long, or `nil` when the finding is about `line` alone. Always after `line` when set.
    public private(set) var endLine: Int?

    /// A human-readable explanation of the violation.
    public let message: String

    /// Creates a finding about one line; `spanning(to:)` extends it over the code it's about.
    ///
    /// - Parameters:
    ///   - ruleID: The identifier of the rule that produced this finding.
    ///   - severity: The severity this finding was reported at.
    ///   - filePath: The file the finding applies to.
    ///   - line: The 1-indexed line the finding points to.
    ///   - message: A human-readable explanation of the violation.
    public init(ruleID: String, severity: Severity, filePath: URL, line: Int, message: String) {
        self.ruleID = ruleID
        self.severity = severity
        self.filePath = filePath
        self.line = line
        self.message = message
    }

    /// The same finding at another severity, as when a path override in `.bouncer` re-grades it.
    ///
    /// - Parameter severity: The new severity.
    /// - Returns: The re-graded finding, its span kept.
    public func regraded(to severity: Severity) -> Finding {
        let copy = Finding(ruleID: ruleID, severity: severity, filePath: filePath, line: line, message: message)
        return copy.spanning(to: endLine)
    }

    /// The same finding, about the code from its line through another, such as a whole function.
    ///
    /// - Parameter endLine: The 1-indexed last line of that code; `nil`, or a line at or before `line`, leaves the
    ///   finding about its line alone.
    /// - Returns: The finding with its `endLine` set.
    public func spanning(to endLine: Int?) -> Finding {
        var copy = self
        copy.endLine = endLine.flatMap { $0 > line ? $0 : nil }
        return copy
    }
}
