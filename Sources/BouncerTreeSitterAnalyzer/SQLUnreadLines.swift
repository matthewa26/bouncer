import Foundation
import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// The text versions of `sql-missing-where` and `sql-select-star`, for the lines the grammar couldn't read.
///
/// A line the old pattern matches is still flagged unless the tree read a statement of that kind starting on it,
/// whose verdict stands instead, or the line sits in a comment.
extension SQLSmellCheck {
    /// Each text rule, its pattern, its message, and the node types whose start on a line means the tree judged it.
    private static let lineRules: [(id: String, pattern: String, message: String, judgedBy: Set<String>)] = [
        (missingWhereRuleID, LanguageProfiles.sqlMissingWherePattern, missingWhereMessage,
         [SQLNode.update, SQLNode.delete]),
        (selectStarRuleID, LanguageProfiles.sqlSelectStarPattern, selectStarMessage, [SQLNode.select])
    ]

    /// Lists the text rules' findings on the lines the tree didn't judge.
    ///
    /// - Returns: One finding per such line whose rule is enabled.
    func unreadLineFindings() -> [Finding] {
        let (commented, starts) = lineFacts()
        return Self.lineRules.flatMap { rule -> [Finding] in
            let judged = Set(rule.judgedBy.flatMap { starts[$0] ?? [] })
            return matchingLines(rule.pattern).filter { !commented.contains($0) && !judged.contains($0) }
                .compactMap { lineFinding(rule.id, line: $0, message: rule.message) }
        }
    }

    /// Reads the lines comments cover, and the lines each node type starts on.
    ///
    /// - Returns: The commented lines, and each node type's start lines.
    private func lineFacts() -> (commented: Set<Int>, starts: [String: Set<Int>]) {
        var commented: Set<Int> = [], starts: [String: Set<Int>] = [:]
        TreeWalk.forEach(tree.root) { node in
            let type = node.nodeType ?? ""
            starts[type, default: []].insert(TreeWalk.line(node))
            guard SQLNode.comments.contains(type) else { return }
            commented.formUnion(TreeWalk.line(node)...Int(node.pointRange.upperBound.row) + 1)
        }
        return (commented, starts)
    }

    /// Lists the 1-indexed lines a pattern matches.
    ///
    /// - Parameter pattern: The rule's regular expression.
    /// - Returns: The matching lines.
    private func matchingLines(_ pattern: String) -> [Int] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return tree.file.lines.map(String.init).enumerated().filter { _, line in
            regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
        }.map { $0.offset + 1 }
    }

    /// Builds a finding on a line, at the rule's configured severity.
    ///
    /// - Parameters:
    ///   - ruleID: The rule reporting it.
    ///   - line: The 1-indexed line.
    ///   - message: What's wrong.
    /// - Returns: The finding, or `nil` if the rule is disabled.
    private func lineFinding(_ ruleID: String, line: Int, message: String) -> Finding? {
        let settings = tree.context.settings(for: ruleID)
        guard settings.enabled else { return nil }
        return Finding(
            ruleID: ruleID, severity: settings.severity, filePath: tree.file.path, line: line, message: message
        )
    }
}
