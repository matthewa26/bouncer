import SwiftTreeSitter
import BouncerCore

/// Where an expression sits relative to the condition of an `if`, `while`, `do … while`, `for`, or `?:`.
enum CCondition {
    /// The statements whose `condition` field holds a condition.
    static let statements: Set<String> = [CNode.ifStatement, "while_statement", "do_statement", "for_statement"]
    /// The statements a rule's `statements` parameter names unless it's set.
    static let defaultStatements = ["if", "while", "do", "for"]
    /// The node each name in a rule's `statements` parameter stands for.
    private static let statementNames: [String: String] = [
        "if": CNode.ifStatement, "while": "while_statement", "do": "do_statement", "for": "for_statement",
        "ternary": "conditional_expression"
    ]
    /// The operators that combine truth values, so an operand of one is tested too.
    private static let logicalOperators: Set<String> = ["&&", "||", "!"]
    /// The node types that end the search for an enclosing condition.
    private static let boundaries: Set<String> = [
        CNode.compoundStatement, "declaration", "lambda_expression", CNode.functionDefinition, CNode.translationUnit
    ]

    /// Reads which statements' conditions a rule checks, from its `statements` parameter.
    ///
    /// - Parameters:
    ///   - parameters: The rule's parameters.
    ///   - names: The statements checked when the parameter isn't set: `if`, `while`, `do`, `for`, or `ternary`.
    /// - Returns: The node types whose condition counts; an unknown name is ignored.
    static func owners(_ parameters: RuleParameters, default names: [String]) -> Set<String> {
        Set(parameters.stringList("statements", default: names).compactMap { statementNames[$0] })
    }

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
    ///   - owners: The statements, and perhaps the ternary, whose condition counts.
    /// - Returns: Whether its value is only tested for truth.
    static func isTested(_ node: Node, source: CStyleSource, owners: Set<String>) -> Bool {
        var current = node
        while let parent = current.parent {
            if isCondition(current, of: parent, owners: owners) { return true }
            guard passesTruth(parent, source: source) else { return false }
            current = parent
        }
        return false
    }

    /// Reports whether an expression sits anywhere inside a statement's condition.
    ///
    /// - Parameters:
    ///   - node: An expression.
    ///   - owners: The statements whose condition counts.
    /// - Returns: Whether the condition of one of those statements holds it.
    static func isInside(_ node: Node, owners: Set<String>) -> Bool {
        var current = node
        while let parent = current.parent {
            if isCondition(current, of: parent, owners: owners) { return true }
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
/// and `nullptr` count, and so does each name in `nullNames` (`NULL`, `nullptr`). `statements` (`if`, `while`, `do`,
/// `for`, `ternary`) lists the conditions checked; `["if", "while"]` leaves `for` loops and `?:` alone.
struct NullComparisonCheck: CStyleCheck {
    /// The comparison operators.
    private static let comparisons: Set<String> = ["==", "!="]
    /// The node types the check reads.
    let nodeTypes: Set<String> = [CNode.binaryExpression]
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The names that spell a null pointer.
    private let nullNames: Set<String>
    /// The statements, and perhaps the ternary, whose conditions are checked.
    private let owners: Set<String>

    /// The rule the check enforces.
    static let ruleID = "c-explicit-null-comparison"

    /// Reads the names that spell a null pointer, and the conditions to check.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        nullNames = Set(rule.parameters.stringList("nullNames", default: ["NULL", "nullptr"]))
        owners = CCondition.owners(rule.parameters, default: CCondition.defaultStatements + ["ternary"])
    }

    /// Flags a tested comparison with a null pointer.
    ///
    /// - Parameter node: A binary expression.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let operation = node.child(byFieldName: "operator").map(rule.text(of:)),
              Self.comparisons.contains(operation), isNull(node.child(byFieldName: "left"))
                || isNull(node.child(byFieldName: "right")),
              CCondition.isTested(node, source: rule.source, owners: owners) else { return nil }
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
/// assignment in a lambda in the condition, aren't checked. `statements` (`if`, `while`, `do`, `for`) lists the
/// conditions checked; `["if"]` allows the `while((n = read(fd, buf, len)) > 0)` idiom.
struct AssignmentInConditionCheck: CStyleCheck {
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["assignment_expression"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The statements whose conditions are checked.
    private let owners: Set<String>

    /// The rule the check enforces.
    static let ruleID = "c-assignment-in-condition"

    /// Reads the conditions to check.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        owners = CCondition.owners(rule.parameters, default: CCondition.defaultStatements)
    }

    /// Whether an assignment in its own parentheses is allowed.
    private var allowsParenthesized: Bool {
        rule.parameters.bool("allowParenthesized", default: true)
    }

    /// Flags an assignment inside a condition.
    ///
    /// - Parameter node: An assignment.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard CCondition.isInside(node, owners: owners), !(allowsParenthesized && isOwnParenthesized(node)) else {
            return nil
        }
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
