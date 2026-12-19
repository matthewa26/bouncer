import SwiftTreeSitter

/// Spots the places where the C grammar's parse can't be trusted, so the style checks stay silent there rather than
/// judge spacing or layout the parser invented.
///
/// tree-sitter recovers from what it can't parse, most often an unknown macro such as `CURL_EXTERN` or `UNITTEST`
/// in front of a declaration, by wrapping tokens in an `ERROR` node or inventing a missing `;`. The pieces it
/// recovers into are often plausible but wrong: `CURL_EXTERN CURLcode run(CURL *curl);` becomes a declaration of
/// `CURLcode` and a call that multiplies `CURL` by `curl`. A node is in doubt when one of its own tokens is an error
/// or was invented, when an error sits right beside it or holds it, when the node before it lacks a token, or when
/// it's part of an expression statement outside any function, which C doesn't allow and only a misread declaration
/// produces.
enum CStyleParseDoubt {
    /// The node type tree-sitter wraps unparsed tokens in.
    private static let errorType = "ERROR"
    /// The nodes besides the file and preprocessor blocks that hold file-scope items: `extern "C" { … }`, and a
    /// C++ namespace and its body.
    private static let fileScopes: Set<String> = [
        CNode.translationUnit, "linkage_specification", "namespace_definition", CNode.declarationList
    ]

    /// Reports whether the parse at a node is in doubt.
    ///
    /// - Parameter node: A node a style check is about to judge.
    /// - Returns: Whether the check should leave it alone.
    static func isInDoubt(_ node: Node) -> Bool {
        let ownTokenBroken = CStyleNode.children(node).contains(where: isBrokenToken)
        return ownTokenBroken || hasBrokenNeighbour(node) || isInsideError(node) || isFileScopeExpression(node)
    }

    /// Reports whether an error or an invented token sits right beside a node, in token order, or the node before
    /// it lacks a token the parser invented, as a declaration after an unknown macro does.
    ///
    /// - Parameter node: A node.
    /// - Returns: Whether a neighbour is broken.
    private static func hasBrokenNeighbour(_ node: Node) -> Bool {
        let beside = [adjacent(to: node, \.previousSibling), adjacent(to: node, \.nextSibling)]
        if beside.contains(where: { $0.map(isBrokenToken) == true }) { return true }
        guard let previous = node.previousNamedSibling else { return false }
        return CStyleNode.children(previous).contains(where: isBrokenToken)
    }

    /// Finds the node right before or after another in the text: its own sibling, or the sibling of the nearest
    /// ancestor it starts or ends.
    ///
    /// - Parameters:
    ///   - node: A node.
    ///   - sibling: Which way to look: `\.previousSibling` or `\.nextSibling`.
    /// - Returns: The neighbouring node, or `nil` at the file's edge.
    private static func adjacent(to node: Node, _ sibling: KeyPath<Node, Node?>) -> Node? {
        var current: Node? = node
        while let each = current {
            if let found = each[keyPath: sibling] { return found }
            current = each.parent
        }
        return nil
    }

    /// Reports whether a node is an error or a token the parser invented.
    ///
    /// - Parameter node: A node.
    /// - Returns: Whether it's broken.
    private static func isBrokenToken(_ node: Node) -> Bool {
        node.isMissing || node.nodeType == errorType
    }

    /// Reports whether an `ERROR` node holds a node.
    ///
    /// - Parameter node: A node.
    /// - Returns: Whether an ancestor is an error.
    private static func isInsideError(_ node: Node) -> Bool {
        var current = node.parent
        while let ancestor = current, ancestor.nodeType != errorType { current = ancestor.parent }
        return current != nil
    }

    /// Reports whether a node belongs to an expression statement at file scope, outside every function, where
    /// only a misread declaration puts one.
    ///
    /// - Parameter node: A node.
    /// - Returns: Whether its outermost item is an expression statement.
    private static func isFileScopeExpression(_ node: Node) -> Bool {
        var item = node, current: Node? = node
        while let each = current, let parent = each.parent {
            if isFileLevel(parent), !isFileLevel(each) { item = each }
            current = parent
        }
        return item.nodeType == CNode.expressionStatement && isFileLevel(item.parent)
    }

    /// Reports whether a node holds file-scope items: the file itself, a preprocessor block, an `extern "C"` block,
    /// or a namespace.
    ///
    /// - Parameter node: A node, if any.
    /// - Returns: Whether it holds file-scope items.
    private static func isFileLevel(_ node: Node?) -> Bool {
        guard let type = node?.nodeType else { return false }
        return fileScopes.contains(type) || type.hasPrefix("preproc_")
    }
}
