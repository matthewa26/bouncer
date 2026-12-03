import SwiftTreeSitter
import BouncerCore

/// Where an expression sits relative to the condition of an `if`, `while`, `do … while`, `for`, or `?:`.
enum CCondition {
    /// The statements whose `condition` field holds a condition.
    static let statements: Set<String> = [CNode.ifStatement, "while_statement", "do_statement", "for_statement"]
    /// Those statements and the ternary.
    static let statementsAndTernary = statements.union(["conditional_expression"])
    /// The operators that combine truth values, so an operand of one is tested too.
    private static let logicalOperators: Set<String> = ["&&", "||", "!"]
    /// The node types that end the search for an enclosing condition.
    private static let boundaries: Set<String> = [
        CNode.compoundStatement, "declaration", "lambda_expression", CNode.functionDefinition, CNode.translationUnit
    ]

    /// Reports whether a node is the condition of its parent.
    ///
    /// - Parameters:
    ///   - node: A node.
    ///   - parent: Its parent.
    ///   - owners: The node types whose condition counts.
    /// - Returns: Whether `node` is `parent`'s condition.
    static func isCondition(_ node: Node, of parent: Node, owners: Set<String>) -> Bool {
        owners.contains(parent.nodeType ?? "") && CStyleNode.isSame(node, parent.child(byFieldName: "condition"))
    }

    /// Reports whether an expression is tested for truth: a condition, or a parenthesized, negated, `&&`, or `||`
    /// part of one.
    ///
    /// - Parameters:
    ///   - node: An expression.
    ///   - source: The file.
    /// - Returns: Whether its value is only tested for truth.
    static func isTested(_ node: Node, source: CStyleSource) -> Bool {
        var current = node
        while let parent = current.parent {
            if isCondition(current, of: parent, owners: statementsAndTernary) { return true }
            guard passesTruth(parent, source: source) else { return false }
            current = parent
        }
        return false
    }

    /// Reports whether an expression sits anywhere inside a statement's condition.
    ///
    /// - Parameter node: An expression.
    /// - Returns: Whether an `if`, `while`, `do`, or `for` condition holds it.
    static func isInside(_ node: Node) -> Bool {
        var current = node
        while let parent = current.parent {
            if isCondition(current, of: parent, owners: statements) { return true }
            let type = parent.nodeType ?? ""
            if type.hasSuffix("_statement") || boundaries.contains(type) { return false }
            current = parent
        }
        return false
    }

    /// Reports whether a parent passes its child's truth on: parentheses, C++'s condition clause, `!`, `&&`, `||`.
    ///
    /// - Parameters:
    ///   - parent: The parent.
    ///   - source: The file.
    /// - Returns: Whether the child is tested when the parent is.
    private static func passesTruth(_ parent: Node, source: CStyleSource) -> Bool {
        switch parent.nodeType {
        case "parenthesized_expression", "condition_clause": return true
        case CNode.binaryExpression, "unary_expression":
            let operation = parent.child(byFieldName: "operator").map(source.text(of:))
            return operation.map(logicalOperators.contains) ?? false
        default: return false
        }
    }
}

/// `c-explicit-null-comparison`: `x == NULL`, `x != NULL`, or `NULL == x` as a condition, where a style tests the
/// pointer itself: `if(x)`, `if(!x)`.
///
/// Only a comparison whose value is tested is flagged: an `if`, `while`, `do`, `for`, or `?:` condition, or a
/// parenthesized, negated, `&&`, or `||` part of one. `return x != NULL;` and `ok = (p == NULL);` aren't. `NULL`
/// and `nullptr` count, and so does each name in `nullNames` (`NULL`, `nullptr`).
struct NullComparisonCheck: CStyleCheck {
    /// The comparison operators.
    private static let comparisons: Set<String> = ["==", "!="]
    /// The node types the check reads.
    let nodeTypes: Set<String> = [CNode.binaryExpression]
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The names that spell a null pointer.
    private let nullNames: Set<String>

    /// The rule the check enforces.
    static let ruleID = "c-explicit-null-comparison"

    /// Reads the names that spell a null pointer.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        nullNames = Set(rule.parameters.stringList("nullNames", default: ["NULL", "nullptr"]))
    }

    /// Flags a tested comparison with a null pointer.
    ///
    /// - Parameter node: A binary expression.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let operation = node.child(byFieldName: "operator").map(rule.text(of:)),
              Self.comparisons.contains(operation), isNull(node.child(byFieldName: "left"))
                || isNull(node.child(byFieldName: "right")),
              CCondition.isTested(node, source: rule.source) else { return nil }
        let test = operation == "==" ? "if(!ptr)" : "if(ptr)"
        return rule.finding(at: node, "Test the pointer itself, as in " + test + ", not a comparison with NULL.")
    }

    /// Reports whether an operand is a null pointer.
    ///
    /// - Parameter operand: An operand, if any.
    /// - Returns: Whether it's `NULL`, `nullptr`, or a configured null name.
    private func isNull(_ operand: Node?) -> Bool {
        guard let operand else { return false }
        return operand.nodeType == "null" || nullNames.contains(rule.text(of: operand))
    }
}

/// `c-assignment-in-condition`: an assignment (`=`, or a compound one such as `+=`) inside the condition of an `if`,
/// `while`, `do … while`, or `for`, as in `if(n = read(fd, buf, len))`.
///
/// With `allowParenthesized` (true), an assignment in its own parentheses inside the condition is allowed, as in
/// `while((c = getc(f)) != EOF)` or `if((p = next(p)))`. A `for` loop's initializer and update, and an
/// assignment in a lambda in the condition, aren't checked.
struct AssignmentInConditionCheck: CStyleCheck {
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["assignment_expression"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-assignment-in-condition"

    /// Whether an assignment in its own parentheses is allowed.
    private var allowsParenthesized: Bool {
        rule.parameters.bool("allowParenthesized", default: true)
    }

    /// Flags an assignment inside a condition.
    ///
    /// - Parameter node: An assignment.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard CCondition.isInside(node), !(allowsParenthesized && isOwnParenthesized(node)) else { return nil }
        return rule.finding(at: node, "Assign before the condition, then test the result on its own.")
    }

    /// Reports whether an assignment has parentheses of its own, beyond the ones around the whole condition.
    ///
    /// - Parameter node: An assignment.
    /// - Returns: Whether it's wrapped in its own parentheses.
    private func isOwnParenthesized(_ node: Node) -> Bool {
        guard let parent = node.parent, parent.nodeType == "parenthesized_expression",
              let owner = parent.parent else { return false }
        return !CCondition.isCondition(parent, of: owner, owners: CCondition.statements)
    }
}
