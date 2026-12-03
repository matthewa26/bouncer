import Foundation

/// Reads a SQL routine's body from its text, for the procedural code the grammar doesn't parse: PL/pgSQL, MySQL's
/// stored-program language, and T-SQL.
///
/// Comments and string literals are taken out first, so a keyword in either doesn't count. A decision point is an
/// `IF` (not `END IF`, nor the `IF EXISTS` of a `DROP TABLE` or `CREATE … IF NOT EXISTS`), `ELSIF` or `ELSEIF`, a
/// `WHEN` (a `CASE` arm, an `EXCEPTION` handler, or `EXIT WHEN`), a `WHILE` or `REPEAT` (not their `END`), a
/// `FOR x IN` loop, and each `AND` and `OR`, less the `AND` of each `BETWEEN … AND`. A bare `LOOP` runs until an
/// `EXIT WHEN`, which counts instead.
enum SQLBodyScan {
    /// A `--` comment, a `/* */` comment, or a `'…'` string, whose doubled `''` is a quote.
    private static let commentOrString = try? NSRegularExpression(
        pattern: #"--[^\n]*|/\*.*?\*/|[Nn]?'(?:[^']|'')*'"#, options: [.dotMatchesLineSeparators]
    )
    /// The keywords that branch, outside the `END` that closes them and the `IF` of a DDL `IF [NOT] EXISTS`.
    private static let decision = try? NSRegularExpression(
        pattern: #"(?<!\bEND\s|\bEND\s\s|\bTABLE\s|\bVIEW\s|\bINDEX\s|\bTRIGGER\s|\bSCHEMA\s|\bFUNCTION\s)"#
            + #"\b(IF|ELSIF|ELSEIF|WHEN|WHILE|REPEAT|AND|OR)\b|\bFOR\s+\w+\s+IN\b"#,
        options: [.caseInsensitive]
    )
    /// The `BETWEEN` whose `AND` bounds a range rather than joining conditions.
    private static let between = try? NSRegularExpression(pattern: #"\bBETWEEN\b"#, options: [.caseInsensitive])
    /// What a comment or string is replaced with.
    private static let blank = " "

    /// Estimates a body's decision points.
    ///
    /// - Parameter body: The body's text.
    /// - Returns: The number of branching keywords.
    static func branchCount(in body: String) -> Int {
        let code = withoutCommentsOrStrings(body)
        return max(0, count(decision, in: code) - count(between, in: code))
    }

    /// Replaces a body's comments and string literals with a blank.
    ///
    /// - Parameter body: The body's text.
    /// - Returns: The code alone.
    static func withoutCommentsOrStrings(_ body: String) -> String {
        guard let commentOrString else { return body }
        let range = NSRange(body.startIndex..., in: body)
        return commentOrString.stringByReplacingMatches(in: body, range: range, withTemplate: blank)
    }

    /// Counts a pattern's matches in a text.
    ///
    /// - Parameters:
    ///   - regex: The pattern, if it compiled.
    ///   - text: The text.
    /// - Returns: The number of matches.
    private static func count(_ regex: NSRegularExpression?, in text: String) -> Int {
        regex?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
    }
}
