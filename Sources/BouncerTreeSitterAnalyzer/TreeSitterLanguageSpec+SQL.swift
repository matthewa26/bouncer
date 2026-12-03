import SwiftTreeSitter
import TreeSitterSql

/// The SQL grammar's node types, for `.sql` files in any dialect the grammar reads: PostgreSQL, MySQL and MariaDB,
/// SQLite, T-SQL, BigQuery, and the like.
///
/// Functions are routines: `CREATE [OR REPLACE] FUNCTION` and `CREATE PROCEDURE`, named by their last name part
/// (`dbo.archive` is `archive`), with their declared arguments as parameters. A trigger has no body the grammar reads,
/// so it isn't one. SQL has no types: a `CREATE TABLE` is data, not a class, and a wide table isn't a design smell
/// the way a large class is. Branches are each `CASE` arm's `WHEN` (and a `CASE` is a switch, its `WHEN`s its cases),
/// each `AND` and `OR`, and the `WHILE` loops the grammar reads in T-SQL bodies. A `--` or `/* */` comment directly
/// above a `CREATE` documents it. Every routine is public, and any name passes, as the heuristic SQL checks have
/// always allowed.
///
/// The grammar reads SQL, not the procedural languages routine bodies are often written in: a PL/pgSQL, MySQL, or
/// T-SQL body's `IF`, `LOOP`, and assignments break its parse. Such a body is still a function, measured for size,
/// parameters, and documentation from the tree, but its decision points are counted from its text (see
/// `SQLBodyScan`), and its nesting and cognitive complexity count only what the grammar read. Its errors don't count
/// against the file; any other statement's do, and a file with more than `sqlMaxErrorShare` of its statements broken
/// is analyzed heuristically instead. A PostgreSQL `$$` body that holds plain SQL parses, and its nodes are counted;
/// one written as a `'…'` string is measured for size, but the SQL inside the string isn't read, so its branches
/// aren't counted.
extension TreeSitterLanguageSpec {
    /// The share of a file's statements, outside routine and trigger definitions, that may fail to parse before the
    /// file falls back to the heuristic analyzer: a half. The grammar recovers at each `;`, so a few statements in a
    /// dialect it doesn't know (PostgreSQL's `ON CONFLICT` or `DELETE … USING`, MySQL's `LIMIT` on an `UPDATE`)
    /// leave the rest intact, while a file mostly written in one is better read line by line. On synthetic scripts,
    /// PostgreSQL migrations, functions, and dumps, plain MySQL, plain T-SQL, and SQLite broke at most 0.3 of their
    /// statements; T-SQL procedures split by `GO`, MySQL procedures behind `DELIMITER //`, BigQuery, and a SQLite
    /// trigger script broke 0.57 or more.
    static let sqlMaxErrorShare = 0.5

    /// The SQL grammar's node types and conventions.
    public static let sql = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_sql()),
        coreLanguage: .sql,
        functionNodeTypes: SQLNode.routines,
        classNodeTypes: [],
        importNodeTypes: [],
        decisionNodeTypes: [SQLNode.when, SQLNode.and, SQLNode.or, SQLNode.whileStatement],
        logicalOperatorNodeType: nil,
        switchNodeTypes: [SQLNode.caseExpression],
        switchBranchNodeTypes: [SQLNode.when],
        functionNamePattern: SQLNode.anyName,
        typeNamePattern: nil,
        documentationStyle: .sqlComment,
        visibilityConvention: .fileScope,
        declarationWrapperNodeTypes: [SQLNode.statement],
        quality: .sql,
        moduleFacts: SQLModuleFacts(),
        smells: SQLSmells(),
        roles: SQLRoles(),
        maxErrorShare: sqlMaxErrorShare,
        parseAdapters: ParseAdapters(
            sourceMask: SQLSourceMask(), parseCheck: SQLParseCheck(),
            treeRuleIDs: [SQLSmellCheck.missingWhereRuleID, SQLSmellCheck.selectStarRuleID]
        )
    )
}

/// Reads what the SQL grammar leaves to the reader: a routine's name (the last part of its qualified name, without
/// quotes or brackets), body, and parameters; which `WHEN`, `AND`, and `OR` keywords are branches (a `CASE` arm's, and
/// a predicate's operators, not `BETWEEN … AND` or `CREATE OR REPLACE`); and a body the grammar couldn't read, whose
/// branches are counted from its text.
struct SQLRoles: NodeRoles { // bouncer:disable-line lack-of-cohesion -- each method answers one protocol question
    /// The characters that quote a name: standard double quotes, MySQL backticks, and T-SQL brackets.
    private static let nameQuotes: Set<Character> = ["\"", "`", "[", "]"]
    /// A routine's name as written after `FUNCTION` or `PROCEDURE`, with its schema.
    private static let writtenName = #"(?i)\b(?:FUNCTION|PROCEDURE)\s+(?:IF\s+NOT\s+EXISTS\s+)?([^\s(]+)"#

    /// Names a routine by the last part of its qualified name, read from the tree, or from the routine's first words
    /// when the grammar broke the name, as T-SQL's `@parameter` list after it does.
    ///
    /// - Parameters:
    ///   - node: The routine.
    ///   - text: Reads a node's source text.
    /// - Returns: The name, unquoted, or `nil` without one.
    func functionName(of node: Node, text: (Node) -> String?) -> String? {
        let reference = TreeWalk.namedChildren(node).first { $0.nodeType == SQLNode.objectReference }
        let name = reference.flatMap { $0.hasError ? nil : $0.child(byFieldName: SQLNode.nameField) ?? $0 }
            .flatMap(text) ?? text(node).flatMap { SQLText.firstCapture(of: Self.writtenName, in: $0) }
        return name?.split(separator: ".").last.map { String($0.filter { !Self.nameQuotes.contains($0) }) }
    }

    /// Finds a routine's body, or the routine itself when the grammar found none.
    ///
    /// - Parameter node: The routine.
    /// - Returns: Its body.
    func functionBody(of node: Node) -> Node? {
        TreeWalk.namedChildren(node).first { SQLNode.bodies.contains($0.nodeType ?? "") } ?? node
    }

    /// Lists a routine's declared arguments.
    ///
    /// - Parameter node: The routine.
    /// - Returns: Its arguments, or `nil` without a list the grammar read, as for T-SQL's `@name type` parameters.
    func parameters(of node: Node) -> [Node]? {
        let list = TreeWalk.namedChildren(node).first { $0.nodeType == SQLNode.arguments }
        return list.map { TreeWalk.namedChildren($0).filter { $0.nodeType == SQLNode.argument } }
    }

    /// Reports whether a `WHEN`, `AND`, or `OR` is a branch: a `CASE` arm, or a binary operation's operator.
    ///
    /// - Parameters:
    ///   - node: The keyword, or a `WHILE` loop.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count it.
    func isBranch(_ node: Node, text: (Node) -> String?) -> Bool {
        switch node.nodeType {
        case SQLNode.when: node.parent?.nodeType == SQLNode.caseExpression
        case SQLNode.and, SQLNode.or: isOperator(node)
        default: true
        }
    }

    /// Counts the decision points of a body the grammar couldn't read, or that `SQLBlankMask` blanked, from its text.
    ///
    /// - Parameters:
    ///   - body: The routine's body.
    ///   - text: Reads a node's source text, as written.
    /// - Returns: The estimated count, or `nil` for a body that parsed, whose nodes are counted.
    func estimatedBranchCount(of body: Node, text: (Node) -> String?) -> Int? {
        guard body.hasError || Self.isBlanked(body), let source = text(body) else { return nil }
        return SQLBodyScan.branchCount(in: source)
    }

    /// Reports whether a body's procedural code was blanked before parsing: its dollar quotes hold only an empty
    /// statement.
    ///
    /// - Parameter body: The routine's body.
    /// - Returns: Whether every statement the grammar read in it is empty.
    private static func isBlanked(_ body: Node) -> Bool {
        let statements = TreeWalk.namedChildren(body).filter { $0.nodeType == SQLNode.statement }
        return !statements.isEmpty && statements.allSatisfy { $0.namedChildCount == 0 }
    }

    /// Reports whether a keyword is its binary operation's operator.
    ///
    /// - Parameter node: The keyword.
    /// - Returns: Whether its parent is a binary operation whose `operator` field it is.
    private func isOperator(_ node: Node) -> Bool {
        guard let parent = node.parent, parent.nodeType == SQLNode.binaryExpression else { return false }
        return parent.child(byFieldName: SQLNode.operatorField)?.range == node.range
    }
}

/// Weighs a SQL file's parse: the share of its statements, opened out of `BEGIN … END` blocks and transactions, that
/// hold a parse error, where an error that swallowed several statements counts each of them. A routine's or
/// trigger's errors don't count, since the procedural code in its body is expected to break the grammar and is
/// measured from its text instead; nor do comments.
struct SQLParseCheck: ParseCheck {
    /// The nodes whose statements are counted one by one.
    private static let containers: Set = [SQLNode.block, SQLNode.transaction]
    /// The token that ends a statement.
    private static let terminator = ";"

    /// The share of a file's statements that failed to parse.
    ///
    /// - Parameter root: The parse tree's root.
    /// - Returns: A share from 0 to 1; 0 for a file with no statements.
    func errorShare(of root: Node) -> Double {
        let units = Self.units(of: root)
        let broken = units.filter(Self.isBroken).map(Self.statementCount).reduce(0, +)
        let total = broken + units.filter { !Self.isBroken($0) }.count
        return total == 0 ? 0 : Double(broken) / Double(total)
    }

    /// Lists a node's statements and parse errors, opening blocks and transactions.
    ///
    /// - Parameter node: The root, or a container.
    /// - Returns: The statements and top-level errors.
    private static func units(of node: Node) -> [Node] {
        TreeWalk.namedChildren(node).flatMap { child -> [Node] in
            let type = child.nodeType ?? ""
            if containers.contains(type) { return units(of: child) }
            return type == SQLNode.statement || type == SQLNode.error ? [child] : []
        }
    }

    /// Reports whether a statement failed to parse outside a routine or trigger definition.
    ///
    /// - Parameter unit: A statement or error.
    /// - Returns: Whether it's broken.
    private static func isBroken(_ unit: Node) -> Bool {
        guard unit.hasError else { return false }
        guard unit.nodeType == SQLNode.statement else { return true }
        return !TreeWalk.namedChildren(unit).contains { SQLNode.routineDefinitions.contains($0.nodeType ?? "") }
    }

    /// Counts the statements a broken unit swallowed, by the `;` tokens inside it, since the grammar's recovery may
    /// wrap several statements, or the rest of the file, in one error.
    ///
    /// - Parameter unit: A broken statement or error.
    /// - Returns: At least 1.
    private static func statementCount(_ unit: Node) -> Int {
        var count = 0
        TreeWalk.forEach(unit) { node in count += node.nodeType == terminator ? 1 : 0 }
        return max(1, count)
    }
}
