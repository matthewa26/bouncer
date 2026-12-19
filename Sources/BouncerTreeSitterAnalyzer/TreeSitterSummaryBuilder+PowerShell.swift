import SwiftTreeSitter

/// PowerShell's comment-based help: a `<# … #>` block with a help keyword such as `.SYNOPSIS`, which PowerShell reads
/// above a function (with at most one blank line between), at the start of its body, or at its end.
extension TreeSitterSummaryBuilder {
    /// The most rows a help block may end above its function: the line just above, or one blank line between.
    private static let helpGap = 2

    /// Reports whether a function or method is documented: any comment directly above it, comment-based help with at
    /// most one blank line between, or comment-based help inside it.
    ///
    /// - Parameter node: The function or method.
    /// - Returns: Whether it's documented.
    func hasCommentBasedHelp(_ node: Node) -> Bool {
        if let above = comment(above: node) {
            let gap = node.pointRange.lowerBound.row - above.pointRange.upperBound.row
            if gap == 1 || (gap <= Self.helpGap && isHelp(above)) { return true }
        }
        return helpHolders(of: node).contains { holder in TreeWalk.namedChildren(holder).contains(where: isHelp) }
    }

    /// Lists the nodes whose own comments are a function's help: the function, its body, and the statement list
    /// opening it.
    ///
    /// - Parameter node: The function.
    /// - Returns: The nodes whose direct children may be its help.
    private func helpHolders(of node: Node) -> [Node] {
        let body = TreeWalk.namedChildren(node).first { $0.nodeType == PowerShellNode.scriptBlock }
        let inner = body.flatMap { TreeWalk.namedChildren($0).first { $0.nodeType == PowerShellNode.scriptBlockBody } }
        let statements = inner.flatMap { TreeWalk.namedChildren($0).first }
        return [node, body, inner, statements].compactMap { $0 }
    }

    /// Reports whether a node is a comment-based help block.
    ///
    /// - Parameter node: Any node.
    /// - Returns: Whether it's a `<# … #>` comment with a help keyword.
    private func isHelp(_ node: Node) -> Bool {
        node.nodeType == PowerShellNode.comment && (text(of: node).map(PowerShellSyntax.isHelp) ?? false)
    }
    /// Finds the comment just above a statement. The grammar keeps the comments before a statement list's first
    /// statement beside the list rather than inside it, so the first statement looks above its list.
    ///
    /// - Parameter node: The statement.
    /// - Returns: The comment, or `nil` if something else, or nothing, comes before it.
    private func comment(above node: Node) -> Node? {
        var current = node
        while current.previousNamedSibling == nil, let parent = current.parent,
              parent.nodeType == PowerShellNode.statementList {
            current = parent
        }
        return current.previousNamedSibling.flatMap { $0.nodeType == PowerShellNode.comment ? $0 : nil }
    }
}
