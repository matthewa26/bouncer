import Foundation
import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// SQL's own smells, found in one walk of a file's tree, plus the text checks for what the grammar can't read.
///
/// - `sql-missing-where`: an `UPDATE` or `DELETE` with no `WHERE`, read from the tree, so a statement spread over
///   lines, with comments, behind a `WITH`, or ending in `WHERE CURRENT OF` is judged whole.
/// - `sql-select-star`: a `SELECT *`, written on one line or several, except inside `EXISTS (…)`, where the columns
///   aren't read; `t.*` and `COUNT(*)` aren't flagged.
/// - `sql-broad-grant`: a `GRANT ALL [PRIVILEGES]`, or a `GRANT` to `PUBLIC`.
/// - `sql-nested-subquery`: a subquery nested deeper than `max` (3) levels; off unless configured.
/// - `sql-string-building`: dynamic SQL built by concatenation, read from the text (see `SQLDynamicQuery`).
///
/// Where the grammar couldn't read a statement, the two text rules' patterns still run on its lines, so every
/// one-line `UPDATE`, `DELETE`, or `SELECT *` they flagged before is still flagged.
struct SQLSmells: LanguageSmellExtractor {
    /// Lists a SQL file's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        let check = SQLSmellCheck(tree: tree)
        var found: [Finding] = []
        TreeWalk.forEach(tree.root) { node in found += check.findings(at: node) }
        return found + check.unreadLineFindings() + SQLDynamicQuery(tree: tree).findings()
    }
}

/// The per-node checks behind `SQLSmells`, and the line checks for statements the grammar couldn't read.
struct SQLSmellCheck {
    /// The rule for an `UPDATE` or `DELETE` with no `WHERE`.
    static let missingWhereRuleID = "sql-missing-where"
    /// The rule for a `SELECT *`.
    static let selectStarRuleID = "sql-select-star"
    /// The rule for a `GRANT` of every privilege, or to every role.
    static let broadGrantRuleID = "sql-broad-grant"
    /// The opt-in rule for subqueries nested too deep.
    static let nestedSubqueryRuleID = "sql-nested-subquery"
    /// How many subqueries may nest inside one another before `sql-nested-subquery` reports, unless configured.
    private static let defaultMaxSubqueryDepth = 3
    /// The `WHERE` keyword, as a whole word in any case.
    private static let wherePattern = #"(?i)\bWHERE\b"#
    /// What ends a statement, for reading the text of one the grammar broke off.
    private static let terminator = ";"
    /// What `sql-missing-where` says, word for word as its text pattern does.
    static let missingWhereMessage = "UPDATE/DELETE without a WHERE clause affects every row; confirm this is "
        + "intentional."
    /// What `sql-select-star` says, word for word as its text pattern does.
    static let selectStarMessage = "SELECT * is fragile against schema changes; list the needed columns "
        + "explicitly."

    /// The parsed file.
    let tree: SmellTree
    /// The deepest a subquery may nest, or `nil` while `sql-nested-subquery`, which is opt-in, isn't configured.
    private let maxSubqueryDepth: Int?

    /// Prepares the checks for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        let settings = tree.context.ruleSettings[Self.nestedSubqueryRuleID]
        maxSubqueryDepth = settings.flatMap { settings in
            settings.enabled ? settings.parameters.int("max", default: Self.defaultMaxSubqueryDepth) : nil
        }
    }

    /// Lists the smells at one node.
    ///
    /// - Parameter node: Any node.
    /// - Returns: The findings for an unfiltered `UPDATE` or `DELETE`, a `SELECT *`, a broad `GRANT`, or a subquery
    ///   nested too deep; none otherwise.
    func findings(at node: Node) -> [Finding] {
        let finding: Finding? = switch node.nodeType {
        case SQLNode.update: unfiltered(node, clause: node)
        case SQLNode.delete: node.parent.flatMap { unfiltered(node, clause: $0) }
        case SQLNode.select: selectStar(node)
        case SQLNode.grant: broadGrant(node)
        case SQLNode.subquery: nestedSubquery(node)
        default: nil
        }
        return finding.map { [$0] } ?? []
    }

    /// Flags an `UPDATE` or `DELETE` with no `WHERE`.
    ///
    /// - Parameters:
    ///   - node: The `update` node, or a `DELETE`'s `delete` keyword node.
    ///   - clause: The node holding its `WHERE`: the `update` itself, or the statement holding a `DELETE`'s `FROM`.
    /// - Returns: The finding, or `nil` when a `WHERE` filters it.
    private func unfiltered(_ node: Node, clause: Node) -> Finding? {
        guard !Self.hasWhere(clause), !brokenStatementHasWhere(node) else { return nil }
        return tree.finding(Self.missingWhereRuleID, at: node, Self.missingWhereMessage)
    }

    /// Reports whether a clause holds a `WHERE`, directly or in its `FROM` (`UPDATE … FROM … WHERE`,
    /// `DELETE FROM … WHERE`).
    ///
    /// - Parameter clause: The `update` node, or a `DELETE`'s statement.
    /// - Returns: Whether it filters its rows.
    private static func hasWhere(_ clause: Node) -> Bool {
        TreeWalk.namedChildren(clause).contains { child in
            child.nodeType == SQLNode.whereClause || (child.nodeType == SQLNode.from && hasWhere(child))
        }
    }

    /// Reports whether a statement the grammar broke off has a `WHERE` in its text, up to its `;`.
    ///
    /// - Parameter node: The `update` or `delete` node.
    /// - Returns: Whether the statement around it holds an error and its text names a `WHERE`.
    private func brokenStatementHasWhere(_ node: Node) -> Bool {
        guard let statement = node.parent, statement.hasError || statement.nextSibling?.nodeType == SQLNode.error else {
            return false
        }
        let contents = tree.file.contents as NSString, start = node.range.location
        let end = contents.range(of: Self.terminator, range: NSRange(location: start, length: contents.length - start))
        let length = (end.location == NSNotFound ? contents.length : end.location) - start
        let written = contents.substring(with: NSRange(location: start, length: length))
        let text = SQLBodyScan.withoutCommentsOrStrings(written)
        return SQLText.matches(Self.wherePattern, text)
    }

    /// Flags a `SELECT` whose columns are a bare `*`, outside `EXISTS (…)`.
    ///
    /// - Parameter node: The `select` node.
    /// - Returns: The finding, or `nil`.
    private func selectStar(_ node: Node) -> Finding? {
        guard Self.selectsAll(node), !Self.isInsideExists(node) else { return nil }
        return tree.finding(Self.selectStarRuleID, at: node, Self.selectStarMessage)
    }

    /// Reports whether a `SELECT` lists a bare `*` (not `t.*`) among its columns.
    ///
    /// - Parameter node: The `select` node.
    /// - Returns: Whether it selects every column.
    private static func selectsAll(_ node: Node) -> Bool {
        let columns = TreeWalk.namedChildren(node).filter { $0.nodeType == SQLNode.selectExpression }
        return columns.flatMap(TreeWalk.namedChildren).flatMap(TreeWalk.namedChildren).contains {
            $0.nodeType == SQLNode.allFields && $0.namedChildCount == 0
        }
    }

    /// Reports whether a `SELECT` is an `EXISTS` subquery's, whose columns nothing reads.
    ///
    /// - Parameter node: The `select` node.
    /// - Returns: Whether an `EXISTS` holds it, up to the statement around it.
    private static func isInsideExists(_ node: Node) -> Bool {
        var current = node.parent
        while let parent = current, parent.nodeType != SQLNode.statement {
            if parent.nodeType == SQLNode.exists { return true }
            current = parent.parent
        }
        return false
    }

    /// Flags a `GRANT` of every privilege, or to every role.
    ///
    /// - Parameter node: The `grant_statement` node.
    /// - Returns: The finding, or `nil` for a `GRANT` of named privileges to named roles.
    private func broadGrant(_ node: Node) -> Finding? {
        let keywords = Set(TreeWalk.namedChildren(node).compactMap(\.nodeType))
        let what = keywords.contains(SQLNode.all) ? "every privilege" : nil
        let whom = keywords.contains(SQLNode.publicRole) ? "every role (PUBLIC)" : nil
        let granted = [what, whom].compactMap { $0 }.joined(separator: " to ")
        guard !granted.isEmpty else { return nil }
        let message = "This GRANT gives \(granted); grant only the privileges each role needs, to the roles that need "
            + "them."
        return tree.finding(Self.broadGrantRuleID, at: node, message)
    }

    /// Flags a subquery nested one level past the limit; deeper ones inside it aren't reported again.
    ///
    /// - Parameter node: The `subquery` node.
    /// - Returns: The finding, or `nil` for one within the limit or below a reported one.
    private func nestedSubquery(_ node: Node) -> Finding? {
        guard let limit = maxSubqueryDepth else { return nil }
        let depth = Self.subqueryDepth(of: node)
        guard depth == limit + 1 else { return nil }
        let message = "This subquery is nested \(depth) levels deep (limit \(limit)); name the inner "
            + "queries with WITH (common table expressions) so the query reads top to bottom."
        return tree.finding(Self.nestedSubqueryRuleID, at: node, message)
    }

    /// Counts the subqueries a subquery sits in, itself included.
    ///
    /// - Parameter node: The `subquery` node.
    /// - Returns: Its depth, 1 for one at the top of its statement.
    private static func subqueryDepth(of node: Node) -> Int {
        var depth = 1, current = node.parent
        while let parent = current {
            depth += parent.nodeType == SQLNode.subquery ? 1 : 0
            current = parent.parent
        }
        return depth
    }
}
