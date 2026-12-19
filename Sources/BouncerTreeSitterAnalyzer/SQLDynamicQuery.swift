import Foundation
import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// `sql-string-building` for SQL files: dynamic SQL run from a query built by concatenation, which lets a value that
/// reaches the string run as SQL.
///
/// The procedural code that builds dynamic SQL is what the grammar doesn't parse, so this reads text: PL/pgSQL's
/// `EXECUTE` (and Oracle's `EXECUTE IMMEDIATE`), T-SQL's `EXEC (…)`, `EXECUTE (…)`, and `sp_executesql`, and
/// MySQL's `PREPARE … FROM`. The query is built when it concatenates (`||`, `+`, `CONCAT(…)`) a string with anything
/// but string literals and quoting calls (`quote_ident`, `quote_literal`, `quote_nullable`, `QUOTENAME`), or is a
/// `format(…)` with a `%s` placeholder; a variable holding the query is judged by what's assigned to it in the same
/// scope. Each routine is one scope, and the statements outside routines another. A query given its values with
/// `USING` or `sp_executesql`'s parameters, or quoted with `format('%I')` and `%L`, isn't flagged; nor is
/// `EXECUTE FUNCTION` in a trigger.
struct SQLDynamicQuery {
    /// The rule this check reports under, shared with every language's text check for SQL built from strings.
    static let ruleID = "sql-string-building"
    /// The commands that run a query, each capturing the query: `EXECUTE`, `EXEC`, `EXECUTE IMMEDIATE`, or `PREPARE …
    /// FROM`, whose query runs to its `;`, `INTO`, `USING`, or `END`, a blank line, or a line opening another
    /// statement (T-SQL needs no `;`); and `sp_executesql`, whose first argument is the query.
    private static let runners = [
        #"\b(?:EXEC(?:UTE)?(?:\s+IMMEDIATE)?(?!\s+(?:FUNCTION|PROCEDURE|ON)\b)|PREPARE\s+\w+\s+FROM)\s*([^;]*?)"#
            + #"(?=;|\bINTO\b|\bUSING\b|\bEND\b|\n[ \t]*\n|\n(?=[ \t]*"# + statementStarts + #"\b)|\z)"#,
        #"\bsp_executesql\s+([Nn]?'(?:[^']|'')*'|@?\w+)"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    /// The keywords that open a T-SQL statement, ending the query before them.
    private static let statementStarts = "(?:GO|EXEC|EXECUTE|SET|DECLARE|IF|ELSE|RETURN|SELECT|INSERT|UPDATE|DELETE|"
        + "PRINT|BEGIN|END|WHILE)"
    /// A bare variable naming the query, as `@sql`, `v_sql`, or `(@sql)`.
    private static let variable = #"^\(?\s*(@?[A-Za-z_]\w*)\s*\)?$"#
    /// The shared text pattern for this rule, which also runs on SQL files.
    private static let textPattern = UniversalPatterns.specs.first { $0.id == ruleID }?.pattern
    /// What the finding says.
    private static let message = "Dynamic SQL built by concatenation risks injection; pass values with USING or "
        + "sp_executesql parameters, and quote names with quote_ident, format('%I'), or QUOTENAME."

    /// The parsed file.
    private let tree: SmellTree

    /// Prepares the check for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
    }

    /// Lists the file's dynamic queries built by concatenation.
    ///
    /// - Returns: One finding per such command, if the rule is enabled.
    func findings() -> [Finding] {
        guard tree.context.settings(for: Self.ruleID).enabled else { return [] }
        let code = SQLQueryText.withoutComments(tree.file.contents), flagged = textFlaggedLines()
        return SQLQueryText.scopes(of: code, routines: routineRanges()).flatMap { scope in
            builtQueries(in: scope).compactMap { finding(at: $0, in: code) }
        }.filter { !flagged.contains($0.line) }
    }

    /// Lists the lines the shared text pattern for this rule already flags, such as a T-SQL `EXEC('…' + @x)` on one
    /// line, so a command there isn't reported twice.
    ///
    /// - Returns: The 1-indexed lines.
    private func textFlaggedLines() -> Set<Int> {
        guard let pattern = Self.textPattern else { return [] }
        let lines = tree.file.lines.enumerated().filter { SQLText.matches(pattern, String($0.element)) }
        return Set(lines.map { $0.offset + 1 })
    }

    /// Lists the ranges of the file's routines and triggers, each a scope of its own.
    ///
    /// - Returns: Their UTF-16 ranges.
    private func routineRanges() -> [NSRange] {
        var ranges: [NSRange] = []
        TreeWalk.forEach(tree.root) { node in
            if SQLNode.routineDefinitions.contains(node.nodeType ?? "") { ranges.append(node.range) }
        }
        return ranges
    }

    /// Finds the commands in one scope that run a built query.
    ///
    /// - Parameter scope: The file's text with everything outside the scope blanked.
    /// - Returns: The UTF-16 offset of each such command.
    private func builtQueries(in scope: String) -> [Int] {
        let whole = NSRange(location: 0, length: (scope as NSString).length)
        return Self.runners.flatMap { $0.matches(in: scope, range: whole) }.filter { match in
            isBuilt((scope as NSString).substring(with: match.range(at: 1)), in: scope)
        }.map(\.range.location).sorted()
    }

    /// Reports whether a query expression, or the variable it names, is built by concatenation.
    ///
    /// - Parameters:
    ///   - query: The expression a command runs.
    ///   - scope: The scope's text, for the variable's assignments.
    /// - Returns: Whether it's built from something other than literals and quoted names.
    private func isBuilt(_ query: String, in scope: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name = SQLText.firstCapture(of: Self.variable, in: trimmed) else {
            return SQLQueryText.isConcatenated(trimmed)
        }
        return SQLQueryText.assignments(to: name, in: scope).contains(where: SQLQueryText.isConcatenated)
    }

    /// Builds the finding for a command.
    ///
    /// - Parameters:
    ///   - offset: The command's UTF-16 offset.
    ///   - code: The file's text.
    /// - Returns: The finding at the command's line.
    private func finding(at offset: Int, in code: String) -> Finding? {
        let line = 1 + code.utf16.prefix(offset).filter { $0 == SQLQueryText.newline }.count
        let settings = tree.context.settings(for: Self.ruleID)
        return Finding(
            ruleID: Self.ruleID, severity: settings.severity, filePath: tree.file.path, line: line,
            message: Self.message
        )
    }
}

/// The text helpers behind `SQLDynamicQuery`.
enum SQLQueryText {
    /// A comment or a string literal (with an optional `N` or `E` prefix and doubled `''` quotes).
    private static let commentOrString = try? NSRegularExpression(
        pattern: #"--[^\n]*|/\*.*?\*/|[NnEe]?'(?:[^']|'')*'"#, options: [.dotMatchesLineSeparators]
    )
    /// A string literal alone.
    private static let string = #"[NnEe]?'(?:[^']|'')*'"#
    /// A call that quotes what it's given, and so makes it safe to concatenate.
    private static let quotingCall = #"(?i)\b(quote_ident|quote_literal|quote_nullable|QUOTENAME)\s*\([^()]*\)"#
    /// What joins strings: `||`, `+`, or `CONCAT(`.
    private static let concatenation = #"(?i)\|\||\+|\bCONCAT\s*\("#
    /// A `format(…)` whose format string has a `%s` placeholder, which inserts a value unquoted.
    private static let unquotedFormat = #"(?i)\bformat\s*\(\s*[Ee]?'[^']*%s"#
    /// An operand that holds a value: a variable, a column, a parameter, or a positional `$1`, other than the
    /// functions that join strings.
    private static let valueOperand = #"(?i)(?<![\w.$])(?!(?:CONCAT|format|CAST|AS)\b)[@A-Za-z_][\w.]*|\$[0-9]+"#
    /// The blank a comment or out-of-scope text becomes.
    private static let blank: UTF16.CodeUnit = UInt16(UInt8(ascii: " "))
    static let newline: UTF16.CodeUnit = UInt16(UInt8(ascii: "\n"))
    /// The first characters of a `--` and a `/* */` comment.
    private static let commentOpeners: Set<UTF16.CodeUnit> = [UInt16(UInt8(ascii: "-")), UInt16(UInt8(ascii: "/"))]

    /// Blanks a text's comments, keeping its strings and length.
    ///
    /// - Parameter text: The file's text.
    /// - Returns: The text with every comment replaced by spaces, line breaks kept.
    static func withoutComments(_ text: String) -> String {
        guard let commentOrString else { return text }
        var units = Array(text.utf16)
        for match in commentOrString.matches(in: text, range: NSRange(location: 0, length: units.count))
        where commentOpeners.contains(units[match.range.location]) {
            blankOut(&units, match.range)
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// Splits a file into scopes: each routine, and everything outside them.
    ///
    /// - Parameters:
    ///   - code: The file's text.
    ///   - routines: The routines' UTF-16 ranges.
    /// - Returns: One text per scope, each the file's full length with everything else blanked.
    static func scopes(of code: String, routines: [NSRange]) -> [String] {
        let units = Array(code.utf16)
        let inside = routines.map { range in only(range, of: units) }
        var outside = units
        routines.forEach { blankOut(&outside, $0) }
        return (inside + [outside]).map { String(decoding: $0, as: UTF16.self) }
    }

    /// Blanks everything outside a range.
    ///
    /// - Parameters:
    ///   - range: The range to keep.
    ///   - units: The text's UTF-16 units.
    /// - Returns: The units, blanked outside the range.
    private static func only(_ range: NSRange, of units: [UTF16.CodeUnit]) -> [UTF16.CodeUnit] {
        units.enumerated().map { index, unit in
            NSLocationInRange(index, range) || unit == newline ? unit : blank
        }
    }

    /// Blanks a range of a text, keeping its line breaks.
    ///
    /// - Parameters:
    ///   - units: The text's UTF-16 units.
    ///   - range: The range to blank.
    private static func blankOut(_ units: inout [UTF16.CodeUnit], _ range: NSRange) {
        for index in range.lowerBound..<min(range.upperBound, units.count) where units[index] != newline {
            units[index] = blank
        }
    }

    /// Reads what a scope assigns to a variable: `SET @v = …`, `v := …`, or `DECLARE @v type = …`.
    ///
    /// - Parameters:
    ///   - name: The variable, with its `@` if it has one.
    ///   - scope: The scope's text.
    /// - Returns: Each assigned expression, up to its `;`.
    static func assignments(to name: String, in scope: String) -> [String] {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        let pattern = #"(?<![\w@])"# + escaped + #"(?:\s+\w+(?:\s*\([^)]*\))?)?\s*:?=\s*([^;]*)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let matches = regex.matches(in: scope, range: NSRange(location: 0, length: (scope as NSString).length))
        return matches.map { (scope as NSString).substring(with: $0.range(at: 1)) }
    }

    /// Reports whether an expression builds a query from a value: it concatenates a value with strings, or formats
    /// one in with `%s`.
    ///
    /// - Parameter expression: The expression.
    /// - Returns: Whether a value reaches the query's text unquoted.
    static func isConcatenated(_ expression: String) -> Bool {
        if SQLText.matches(unquotedFormat, expression) { return true }
        let bare = expression.replacingOccurrences(of: string, with: " ", options: .regularExpression)
            .replacingOccurrences(of: quotingCall, with: " ", options: .regularExpression)
        return SQLText.matches(concatenation, bare) && SQLText.matches(valueOperand, bare)
            && expression.range(of: string, options: .regularExpression) != nil
    }
}
