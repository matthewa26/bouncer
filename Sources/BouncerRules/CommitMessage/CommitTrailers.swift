import Foundation

/// Finds a commit message's trailers, the `Key: value` lines such as `Reviewed-by:` that end it.
///
/// Follows git's own notion: the trailers are the body's last paragraph, below a blank line, when every line in it
/// starts with a key. A key is a word of letters, digits, and hyphens, followed by a colon (`Ref: …`) or by a space
/// and `#` (`Fixes #123`). A line starting with whitespace continues the trailer above it.
public enum CommitTrailers {
    /// A line that starts with a key, written loosely: `Key: value`, `Key:value`, `Key : value`, or `Key #N`.
    /// A URL's scheme (`https://`) isn't a key.
    static let loosePattern = #"^([A-Za-z][A-Za-z0-9-]*)(?:\s*:(?!//)| #)"#

    /// A trailer written the way git writes one: `Key: value` or `Key #N`, with a value.
    static let strictPattern = #"^[A-Za-z][A-Za-z0-9-]*(?:: \S| #\S)"#

    /// The trailer block at the end of a message's body.
    ///
    /// - Parameter body: The lines after the subject.
    /// - Returns: The block's lines, or none when the last paragraph isn't all trailers or there's no blank line
    ///   above it.
    static func block(in body: ArraySlice<CommitLine>) -> [CommitLine] {
        guard let blank = body.lastIndex(where: \.isBlank) else { return [] }
        let paragraph = Array(body[body.index(after: blank)...])
        guard let first = paragraph.first, key(of: first.text) != nil else { return [] }
        let isBlock = paragraph.allSatisfy { key(of: $0.text) != nil || $0.text.first?.isWhitespace == true }
        return isBlock ? paragraph : []
    }

    /// The trailer key a line starts with, however loosely it's written.
    ///
    /// - Parameter line: The line.
    /// - Returns: The key, such as `Reviewed-by` or `Fixes`, or `nil` when the line doesn't start with one.
    public static func key(of line: String) -> String? {
        guard let match = line.range(of: loosePattern, options: .regularExpression) else { return nil }
        return String(line[match].prefix { $0.isLetter || $0.isNumber || $0 == "-" })
    }

    /// Whether a trailer line is written the way git writes trailers.
    ///
    /// - Parameter line: A line from the trailer block.
    /// - Returns: `true` for `Key: value` or `Key #N`, and for continuation lines.
    static func isWellFormed(_ line: String) -> Bool {
        line.first?.isWhitespace == true || line.range(of: strictPattern, options: .regularExpression) != nil
    }
}
