import Foundation
import SwiftTreeSitter
import BouncerCore

/// `c-call-paren-spacing`: a space between a function's name and its `(`, and the space after a keyword.
///
/// A call (`run (x)`) is flagged, and with `declarations` (true) so is a function's declaration or definition
/// (`int run (int x)`); a callee or declarator in parentheses, as in `(*handler) (x)`, isn't. `keywordParenSpace`
/// sets the space between each keyword in `keywords` (`if`, `while`, `for`, `switch`) and its `(`: `"none"`
/// (`if(x)`), `"one"` (`if (x)`), or `"any"` (the default, unchecked). `while` covers a `do … while`, and `sizeof`
/// may be listed too; a keyword not followed by `(`, as in `sizeof x` or `if constexpr`, isn't checked.
struct ParenSpacingCheck: CStyleCheck {
    /// The keywords checked unless `keywords` is set.
    private static let defaultKeywords = ["if", "while", "for", "switch"]
    /// The statements and expressions each keyword opens.
    private static let keywordNodes: [String: [String]] = [
        "if": [CNode.ifStatement], "while": ["while_statement", "do_statement"],
        "for": ["for_statement", "for_range_loop"], "switch": [CNode.switchStatement], "sizeof": ["sizeof_expression"]
    ]
    /// The keyword spacing that leaves keywords unchecked.
    private static let anySpacing = "any"
    /// The declarator holding a function's name and parameters.
    private static let functionDeclarator = "function_declarator"
    /// The node types the check reads.
    let nodeTypes: Set<String>
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The keyword spacing, `"none"` or `"one"`, or `"any"`.
    private let keywordSpacing: String
    /// The node type each checked keyword opens, mapped to the keyword.
    private let keywordsByNode: [String: String]

    /// The rule the check enforces.
    static let ruleID = "c-call-paren-spacing"

    /// Reads which names and keywords to check, and the keyword spacing wanted.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        keywordSpacing = rule.parameters.string("keywordParenSpace", default: Self.anySpacing)
        keywordsByNode = keywordSpacing == Self.anySpacing ? [:] : Self.keywordNodes(rule.parameters)
        let declarations = rule.parameters.bool("declarations", default: true) ? [Self.functionDeclarator] : []
        nodeTypes = Set([CNode.callExpression] + declarations + keywordsByNode.keys)
    }

    /// Maps the node type each configured keyword opens to the keyword.
    ///
    /// - Parameter parameters: The rule's parameters.
    /// - Returns: The keywords, by node type.
    private static func keywordNodes(_ parameters: RuleParameters) -> [String: String] {
        let keywords = parameters.stringList("keywords", default: defaultKeywords)
        let pairs = keywords.flatMap { keyword in (keywordNodes[keyword] ?? []).map { ($0, keyword) } }
        return Dictionary(pairs) { first, _ in first }
    }

    /// Flags a space before a call's or declarator's `(`, or a keyword spaced against the configured style.
    ///
    /// - Parameter node: A call, a function declarator, or a keyword's statement.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        switch node.nodeType {
        case CNode.callExpression: return nameSpacing(node, name: "function", list: "arguments")
        case Self.functionDeclarator: return nameSpacing(node, name: "declarator", list: "parameters")
        default: return keywordSpacing(node)
        }
    }

    /// Flags whitespace between a name and the parenthesized list after it.
    ///
    /// - Parameters:
    ///   - node: A call or function declarator.
    ///   - name: The field holding the name.
    ///   - list: The field holding the arguments or parameters.
    /// - Returns: Its finding, or `nil`.
    private func nameSpacing(_ node: Node, name: String, list: String) -> Finding? {
        guard let callee = node.child(byFieldName: name), let arguments = node.child(byFieldName: list),
              !(callee.nodeType ?? "").hasPrefix("parenthesized"),
              CStyleNode.isBlank(rule.source.gap(between: callee, and: arguments)) else { return nil }
        let written = rule.text(of: callee)
        return rule.finding(at: arguments, "Remove the space between " + written + " and its (: " + written + "(.")
    }

    /// Flags a keyword whose `(` is spaced against the configured style.
    ///
    /// - Parameter node: The keyword's statement or expression.
    /// - Returns: Its finding, or `nil`.
    private func keywordSpacing(_ node: Node) -> Finding? {
        guard let keyword = keywordsByNode[node.nodeType ?? ""],
              let token = CStyleNode.child(ofType: keyword, in: node), let next = token.nextSibling,
              rule.source.character(at: next.range.location) == "(" else { return nil }
        let gap = rule.source.gap(between: token, and: next)
        let wantsSpace = keywordSpacing == "one"
        guard gap != (wantsSpace ? " " : "") else { return nil }
        return rule.finding(at: token, "Write " + keyword + (wantsSpace ? " (" : "(") + ", as the style asks.")
    }
}

/// `c-operator-spacing`: a binary or assignment operator without a space (or line break) on each side, as in
/// `a=b+1`.
///
/// It reads binary expressions (`#if` conditions included), assignments (`+=` too), and a declaration's `= value`;
/// the parse tree keeps unary operators (`-x`, `!x`, `*p`, `&x`), member access (`->`, `.`), a declarator's `*`, and
/// an `#include <a/b.h>` path out of them, and a parenthesized lone name right against `-`, `+`, `*`, or `&`, as in
/// `(time_t)-1`, is likely a cast the parser misread, so it isn't checked. `ignoredOperators` lists operators left
/// unchecked, such as `["*", "/"]` for a style that writes `a*b + c`.
struct OperatorSpacingCheck: CStyleCheck {
    /// The node types the check reads.
    let nodeTypes: Set<String> = [CNode.binaryExpression, "assignment_expression", "init_declarator"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The operators left unchecked.
    private let ignored: Set<String>
    /// The operators that, written against a parenthesized name, may be a cast's unary operand the parser read as
    /// a binary operator, as in `(DWORD)-1` or `(LPVOID)&value`.
    private static let unaryLookalikes: Set<String> = ["-", "+", "*", "&"]

    /// The rule the check enforces.
    static let ruleID = "c-operator-spacing"

    /// Reads the operators to leave alone.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        ignored = Set(rule.parameters.stringList("ignoredOperators", default: []))
    }

    /// Flags an operator missing a space on either side.
    ///
    /// - Parameter node: A binary expression, assignment, or initialized declarator.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard !node.hasError, let operation = operatorToken(of: node) else { return nil }
        let written = rule.text(of: operation)
        guard !ignored.contains(written), !isSpaced(operation), !mayBeCast(node, operation: operation) else {
            return nil
        }
        return rule.finding(at: operation, "Put a space on each side of " + written + ".")
    }

    /// Finds an expression's or declarator's operator token.
    ///
    /// - Parameter node: A binary expression, assignment, or initialized declarator.
    /// - Returns: The operator, or `nil` for a declarator initialized without `=`, as C++'s `int x{1}`.
    private func operatorToken(of node: Node) -> Node? {
        node.nodeType == "init_declarator"
            ? CStyleNode.child(ofType: "=", in: node) : node.child(byFieldName: "operator")
    }

    /// Reports whether a binary expression may be a cast the parser misread: a parenthesized lone name right
    /// against a `-`, `+`, `*`, or `&`, as in `(time_t)-1`, where the name is likely a type.
    ///
    /// - Parameters:
    ///   - node: A binary expression, assignment, or initialized declarator.
    ///   - operation: Its operator.
    /// - Returns: Whether the parse is in doubt.
    private func mayBeCast(_ node: Node, operation: Node) -> Bool {
        guard Self.unaryLookalikes.contains(rule.text(of: operation)), let left = node.child(byFieldName: "left"),
              left.nodeType == "parenthesized_expression", left.namedChildCount == 1,
              left.namedChild(at: 0)?.nodeType == "identifier" else { return false }
        return NSMaxRange(left.range) == operation.range.location
    }

    /// Reports whether an operator has whitespace on both sides.
    ///
    /// - Parameter operation: The operator token.
    /// - Returns: Whether it's spaced.
    private func isSpaced(_ operation: Node) -> Bool {
        let before = rule.source.character(at: operation.range.location - 1)
        let after = rule.source.character(at: operation.range.location + operation.range.length)
        return (before?.isWhitespace ?? true) && (after?.isWhitespace ?? true)
    }
}

/// `c-cast-spacing`: the space between a cast's `)` and the value it casts.
///
/// `space: "none"` (the default) flags `(int) x` and wants `(int)x`; `"one"` flags `(int)x` and wants exactly one
/// space. A cast to a bare type name of a value starting with `-`, `+`, `*`, or `&`, as in `(len) - 1`, may be a
/// parenthesized name the parser misread, so it isn't checked. A cast wrapped onto the next line, with the line break
/// right after the `)`, isn't checked either.
struct CastSpacingCheck: CStyleCheck {
    /// The expressions that could be the right side of a misread subtraction, addition, or multiplication.
    private static let ambiguousValues: Set<String> = ["unary_expression", "pointer_expression"]
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["cast_expression"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-cast-spacing"

    /// The space wanted after the `)`: empty, or one space.
    private var wanted: String {
        rule.parameters.string("space", default: "none") == "one" ? " " : ""
    }

    /// Flags a cast spaced against the configured style.
    ///
    /// - Parameter node: A cast expression.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let close = CStyleNode.child(ofType: ")", in: node), let value = node.child(byFieldName: "value"),
              !isAmbiguous(node, value: value) else { return nil }
        let gap = rule.source.gap(between: close, and: value)
        guard !gap.contains("\n"), gap != wanted else { return nil }
        let message = wanted.isEmpty ? "Remove the space after the cast: (type)value." : "Put one space after the cast."
        return rule.finding(at: node, message)
    }

    /// Reports whether a cast might be a parenthesized name followed by a binary operator.
    ///
    /// - Parameters:
    ///   - node: A cast expression.
    ///   - value: The value it casts.
    /// - Returns: Whether the parse is in doubt.
    private func isAmbiguous(_ node: Node, value: Node) -> Bool {
        guard Self.ambiguousValues.contains(value.nodeType ?? ""),
              let type = node.child(byFieldName: "type"), type.namedChildCount == 1 else { return false }
        return type.namedChild(at: 0)?.nodeType == "type_identifier"
    }
}
