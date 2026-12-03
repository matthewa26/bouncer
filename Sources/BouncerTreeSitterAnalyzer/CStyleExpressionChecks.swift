import SwiftTreeSitter
import BouncerCore

/// `c-parenthesized-return`: a `return` whose whole value is in parentheses, as in `return (x);` or `return(x);`.
///
/// Only parentheses around the whole value count: `return (a + b) * c;` and `return (int)x;` aren't flagged.
struct ParenthesizedReturnCheck: CStyleCheck {
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["return_statement"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-parenthesized-return"

    /// Flags a `return` of a parenthesized value.
    ///
    /// - Parameter node: A `return` statement.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        let value = TreeWalk.namedChildren(node).first { $0.nodeType != "comment" }
        guard value?.nodeType == "parenthesized_expression" else { return nil }
        return rule.finding(at: node, "Drop the parentheses around the returned value, as in return x;")
    }
}

/// `c-sizeof-parens`: `sizeof` applied to an expression without parentheses, as in `sizeof x` or `sizeof *p`.
///
/// `sizeof(x)` and `sizeof(int)` are fine, and so is C++'s `sizeof...(Args)`.
struct SizeofParensCheck: CStyleCheck {
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["sizeof_expression"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-sizeof-parens"

    /// Flags a `sizeof` whose operand has no parentheses.
    ///
    /// - Parameter node: A `sizeof` expression.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let value = node.child(byFieldName: "value"), value.nodeType != "parenthesized_expression",
              !rule.text(of: node).hasPrefix("sizeof...") else { return nil }
        return rule.finding(at: node, "Put sizeof's operand in parentheses: sizeof(" + rule.text(of: value) + ").")
    }
}

/// `c-typedef-struct`: a `typedef` that names a struct type, as in `typedef struct node { … } node_t;` or
/// `typedef struct node node_t;`, where a style writes `struct node` wherever the type is used.
///
/// With `namedOnly` (false), only a typedef of a struct with a tag (`struct node`) is flagged, leaving
/// `typedef struct { … } point;`, whose type has no other name. A typedef of a pointer or function type built on a
/// struct, as in `typedef struct node *(*visit)(void);`, isn't flagged.
struct TypedefStructCheck: CStyleCheck {
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["type_definition"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-typedef-struct"

    /// Whether only a struct with a tag is flagged.
    private var namedOnly: Bool {
        rule.parameters.bool("namedOnly", default: false)
    }

    /// Flags a typedef that gives a struct type a second name.
    ///
    /// - Parameter node: A `typedef`.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let type = node.child(byFieldName: "type"), type.nodeType == "struct_specifier",
              let alias = directAlias(of: node) else { return nil }
        let tag = type.child(byFieldName: "name").map(rule.text(of:))
        guard tag != nil || !namedOnly else { return nil }
        return rule.finding(at: node, "Use struct " + (tag ?? rule.text(of: alias)) + " rather than typedef "
            + rule.text(of: alias) + ".")
    }

    /// Finds the name a typedef gives the struct type itself, not a pointer or function type built on it.
    ///
    /// - Parameter node: A `typedef`.
    /// - Returns: The new type name, or `nil`.
    private func directAlias(of node: Node) -> Node? {
        let declarators = (0..<node.childCount).filter { node.fieldNameForChild(at: $0) == CNode.declaratorField }
        return declarators.compactMap { node.child(at: $0) }.first { $0.nodeType == "type_identifier" }
    }
}
