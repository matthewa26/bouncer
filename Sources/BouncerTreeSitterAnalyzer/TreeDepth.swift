import SwiftTreeSitter

/// How deeply a parse tree nests, which bounds how long the tree-based rules take on it.
///
/// tree-sitter finds a node's parent by walking down from the root, so the rules' many parent lookups cost time
/// proportional to the depth, and a tree that nests hundreds of thousands of levels deep, such as a generated stress
/// test of nested loops, takes hours. No hand-written code nests anywhere near `maxAnalyzedDepth`.
enum TreeDepth {
    /// The deepest tree the tree-based rules read; a deeper one goes to the line-based fallback.
    static let maxAnalyzedDepth = 1_000

    /// Reports whether a tree nests deeper than a limit, walking it with a cursor so the check takes time linear in
    /// the tree's size, uses no recursion, and stops as soon as the limit is passed.
    ///
    /// - Parameters:
    ///   - root: The tree's root.
    ///   - limit: The deepest nesting allowed.
    /// - Returns: Whether some node sits more than `limit` levels below the root.
    static func exceeds(_ limit: Int, root: Node) -> Bool {
        let cursor = root.treeCursor
        var depth = 0
        while depth <= limit {
            if cursor.goToFirstChild() { depth += 1; continue }
            guard let climbed = advance(cursor) else { return false }
            depth -= climbed
        }
        return true
    }

    /// Moves a cursor past its node's subtree: to the node's next sibling, or to the next sibling of the nearest
    /// ancestor that has one.
    ///
    /// - Parameter cursor: The cursor, on a node whose subtree has been walked.
    /// - Returns: How many levels it climbed, or `nil` once the whole tree has been walked.
    private static func advance(_ cursor: TreeCursor) -> Int? {
        var climbed = 0
        while !cursor.gotoNextSibling() {
            guard cursor.gotoParent() else { return nil }
            climbed += 1
        }
        return climbed
    }
}
