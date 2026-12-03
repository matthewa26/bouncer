import SwiftTreeSitter

/// Rewrites a file's text before it's parsed, for a grammar that can't read some lines its language allows, such as
/// a SQL client's meta-commands. The rewrite keeps every UTF-16 offset, so node ranges still index the original text.
protocol SourceMask: Sendable {
    /// Rewrites the text the grammar can't read.
    ///
    /// - Parameter source: The file's text.
    /// - Returns: Text of the same UTF-16 length, with the unreadable parts blanked or replaced.
    func masked(_ source: String) -> String
}

/// Weighs how much of a parse failed, for a grammar whose errors `ParseQuality`'s declaration count can't judge, such
/// as SQL's, whose routine bodies hold procedural code the grammar never reads.
protocol ParseCheck: Sendable {
    /// The share of a file's units that failed to parse.
    ///
    /// - Parameter root: The parse tree's root.
    /// - Returns: A share from 0 to 1; 0 for a file with no units.
    func errorShare(of root: Node) -> Double
}

/// What the analyzer does around a parse for a grammar that can't read all of its language, such as SQL's, which
/// doesn't know its clients' meta-commands or the procedural code in routine bodies.
struct ParseAdapters: Sendable {
    /// Rewrites a file's text before parsing.
    let sourceMask: SourceMask
    /// Weighs a parse's errors against the spec's `maxErrorShare`, in place of `ParseQuality`.
    let parseCheck: ParseCheck
    /// Pattern rules from the language's profile that its smells check from the tree instead, such as SQL's
    /// `sql-missing-where`; the fallback analyzer still runs them.
    let treeRuleIDs: Set<String>
}
