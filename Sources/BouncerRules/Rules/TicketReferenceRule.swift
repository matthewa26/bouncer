import Foundation
import BouncerCore

/// Flags a ticket ID from an issue tracker, such as a Jira key like `PAY-123`, written into a file.
///
/// Opt-in, and does nothing until `patterns` lists the ticket formats to flag as regular expressions, such as
/// `["\\b(?:PAY|OPS)-[0-9]+\\b"]`. It reads every line of every file, comments and strings included, since that's
/// where ticket IDs are written; `exclude` keeps it out of files that should name tickets, such as a changelog. An
/// invalid pattern is ignored.
public struct TicketReferenceRule: Rule {
    public static let ruleID = "ticket-reference"
    public let id = TicketReferenceRule.ruleID

    /// Creates the rule. Ticket IDs are matched as plain text, so no profile is needed.
    public init() {}

    /// Flags every ticket ID a `patterns` entry matches.
    ///
    /// - Parameters:
    ///   - file: The file to scan.
    ///   - context: Repo-wide state, including this rule's `patterns` parameter.
    /// - Returns: One finding per ticket ID, in line order.
    public func evaluate(file: SourceFile, context: AnalysisContext) -> [Finding] {
        guard let settings = SourceText.optInSettings(id, context) else { return [] }
        let patterns = settings.parameters.stringList("patterns", default: []).compactMap(TextMatching.configuredRegex)
        guard !patterns.isEmpty else { return [] }
        return file.lines.enumerated().flatMap { index, line in
            Self.tickets(in: String(line), patterns).map { SourceText.finding(id, settings, file, index, message($0)) }
        }
    }

    /// Lists the ticket IDs on a line, each once, in the order they appear.
    ///
    /// - Parameters:
    ///   - line: The line's text.
    ///   - patterns: The compiled ticket formats.
    /// - Returns: The matched text of every distinct ticket ID.
    static func tickets(in line: String, _ patterns: [NSRegularExpression]) -> [String] {
        let range = NSRange(line.startIndex..., in: line)
        let matches = patterns.flatMap { $0.matches(in: line, range: range) }.filter { $0.range.length > 0 }
        let ordered = matches.sorted { $0.range.location < $1.range.location }.compactMap { Range($0.range, in: line) }
        var seen = Set<String>()
        return ordered.map { String(line[$0]) }.filter { seen.insert($0).inserted }
    }

    /// Describes one ticket ID.
    ///
    /// - Parameter ticket: The ticket ID's text.
    /// - Returns: The finding's message.
    private func message(_ ticket: String) -> String {
        "`\(ticket)` references a ticket; say in the code what it needs, and keep the ticket in the commit message."
    }
}
