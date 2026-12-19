import SwiftTreeSitter

/// SQL's documentation convention: a comment directly above the statement that creates a routine.
extension TreeSitterSummaryBuilder {
    /// What a SQL comment starts with, in the file as written: a client command that `SQLSourceMask` reads as a
    /// comment, such as `\set`, doesn't document anything.
    private static let sqlCommentOpeners = ["--", "/*"]

    /// Checks for a `--` or `/* */` comment ending on the line just above the statement that holds a declaration.
    ///
    /// - Parameter node: The declaration node, such as a `create_function`.
    /// - Returns: Whether such a comment documents it.
    func hasSQLComment(_ node: Node) -> Bool {
        let anchor = declarationAnchor(of: node)
        guard let previous = anchor.previousNamedSibling, SQLNode.comments.contains(previous.nodeType ?? ""),
              let comment = text(of: previous), Self.sqlCommentOpeners.contains(where: comment.hasPrefix) else {
            return false
        }
        return previous.pointRange.upperBound.row + 1 == anchor.pointRange.lowerBound.row
    }
}
