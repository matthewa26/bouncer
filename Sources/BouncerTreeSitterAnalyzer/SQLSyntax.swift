import Foundation
import SwiftTreeSitter

/// SQL grammar node and field names the SQL specs, roles, and smells share.
enum SQLNode {
    /// The file, a statement, and a `BEGIN … END` block or transaction holding statements.
    static let program = "program", statement = "statement", block = "block", transaction = "transaction"
    /// A `--` comment and a `/* */` comment, which the grammar calls marginalia.
    static let comment = "comment", marginalia = "marginalia"
    /// Both kinds of comment.
    static let comments: Set = [comment, marginalia]
    /// A parse error.
    static let error = "ERROR"
    /// The naming pattern every routine name passes: SQL names follow each schema's own convention.
    static let anyName = "^.*$"
    /// `CREATE FUNCTION`, `CREATE PROCEDURE`, and `CREATE TRIGGER`.
    static let createFunction = "create_function", createProcedure = "create_procedure",
        createTrigger = "create_trigger"
    /// The routines measured as functions.
    static let routines: Set = [createFunction, createProcedure]
    /// The statements whose own parse errors don't count against the file: routines, whose bodies hold procedural
    /// code the grammar doesn't read, and triggers, whose bodies it doesn't read at all.
    static let routineDefinitions = routines.union([createTrigger])
    /// A routine's body, its parameter list, and one parameter.
    static let functionBody = "function_body", procedureBody = "procedure_body"
    /// Both kinds of routine body.
    static let bodies: Set = [functionBody, procedureBody]
    /// A routine's parameter list, and one parameter.
    static let arguments = "function_arguments", argument = "function_argument"
    /// A qualified name, and its field holding the last part.
    static let objectReference = "object_reference", nameField = "name"
    /// `UPDATE`, `DELETE`, the `FROM` clause holding a `DELETE`'s `WHERE`, and `WHERE`.
    static let update = "update", delete = "delete", from = "from", whereClause = "where"
    /// A `SELECT`, its column list, a `*` column, a parenthesized subquery, and `EXISTS`.
    static let select = "select", selectExpression = "select_expression", allFields = "all_fields",
        subquery = "subquery", exists = "exists"
    /// A `CASE` expression, and the `WHEN` that opens each of its arms.
    static let caseExpression = "case", when = "keyword_when"
    /// A binary operation, its operator field, and the `AND` and `OR` keywords.
    static let binaryExpression = "binary_expression", operatorField = "operator"
    /// The `AND` and `OR` keywords.
    static let and = "keyword_and", or = "keyword_or"
    /// A `WHILE` loop, which the grammar reads in T-SQL bodies.
    static let whileStatement = "while_statement"
    /// `GRANT`, and the `ALL` and `PUBLIC` keywords that make one broad.
    static let grant = "grant_statement", all = "keyword_all", publicRole = "keyword_public"
}

/// Rewrites, before parsing, the lines a SQL file may hold that aren't SQL: psql meta-commands (`\i`, `\set`),
/// SQLite dot-commands (`.read`, `.mode`), and MySQL's `DELIMITER` lines read as `--` comments; T-SQL's `GO` batch
/// separator, and the custom delimiter that ends statements while a `DELIMITER` is set, read as `;`; Jinja
/// templating, as in dbt models (see `SQLTemplateMask`); and PostgreSQL's anonymous `DO` blocks and procedural routine
/// bodies (see `SQLBlankMask`). Every rewrite keeps the text's UTF-16 length, so the tree's ranges still index the
/// original file.
struct SQLSourceMask: SourceMask {
    /// A line holding only a psql meta-command or a SQLite dot-command.
    private static let clientCommand = #"^\s*(\\[A-Za-z!?]|\.[A-Za-z])"#
    /// A line holding only T-SQL's batch separator, with an optional repeat count.
    private static let batchSeparator = #"(?i)^\s*GO(\s+[0-9]+)?\s*$"#
    /// A MySQL `DELIMITER` line, capturing the new delimiter.
    private static let delimiterCommand = #"(?i)^\s*DELIMITER\s+(\S+)\s*$"#
    /// The standard statement terminator.
    private static let terminator = ";"
    /// What a client command is read as: the start of a line comment.
    private static let commentOpen = "--"
    /// The characters that may trail a delimiter: spaces, tabs, and a CRLF file's carriage return.
    private static let blanks: Set<UInt16> = Set(" \t\r".utf16)

    /// Rewrites the lines the grammar can't read.
    ///
    /// - Parameter source: The file's text.
    /// - Returns: Text of the same UTF-16 length that the grammar can read.
    func masked(_ source: String) -> String {
        var delimiter: String?
        let lines = source.components(separatedBy: "\n").map { line in Self.masked(line, delimiter: &delimiter) }
        let templated = SQLTemplateMask.masked(lines.joined(separator: "\n"))
        return SQLBlankMask.routineBodies.masked(SQLBlankMask.anonymousBlocks.masked(templated))
    }

    /// Rewrites one line, tracking the delimiter a `DELIMITER` line sets.
    ///
    /// - Parameters:
    ///   - line: The line, without its line break.
    ///   - delimiter: The custom delimiter in force, if any; a `DELIMITER` line changes it.
    /// - Returns: The line, commented out or with its separator read as `;`, or unchanged.
    private static func masked(_ line: String, delimiter: inout String?) -> String {
        if let newDelimiter = SQLText.firstCapture(of: delimiterCommand, in: line) {
            delimiter = newDelimiter == terminator ? nil : newDelimiter
            return commented(line)
        }
        if SQLText.matches(clientCommand, line) { return commented(line) }
        if SQLText.matches(batchSeparator, line) { return terminated(line, replacing: line.utf16.count) }
        return delimited(line, by: delimiter)
    }

    /// Reads a custom delimiter that ends a line as `;`.
    ///
    /// - Parameters:
    ///   - line: The line, without its line break.
    ///   - delimiter: The custom delimiter in force, if any.
    /// - Returns: The line ending in `;` in place of the delimiter, or unchanged.
    private static func delimited(_ line: String, by delimiter: String?) -> String {
        let content = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let delimiter, content.hasSuffix(delimiter) else { return line }
        return terminated(line, replacing: delimiter.utf16.count + trailingBlanks(line))
    }

    /// Replaces a line's last characters with `;` and blanks, as many as it replaces.
    ///
    /// - Parameters:
    ///   - line: The line.
    ///   - count: How many UTF-16 units to replace, at the line's end.
    /// - Returns: The line ending in `;`.
    private static func terminated(_ line: String, replacing count: Int) -> String {
        let kept = String(decoding: line.utf16.dropLast(count), as: UTF16.self)
        return kept + terminator + String(repeating: " ", count: count - terminator.utf16.count)
    }

    /// Counts the blanks a line ends with.
    ///
    /// - Parameter line: The line.
    /// - Returns: The number of trailing spaces, tabs, and carriage returns.
    private static func trailingBlanks(_ line: String) -> Int {
        line.utf16.reversed().prefix { Self.blanks.contains($0) }.count
    }

    /// Turns a line into a `--` comment, keeping its length, so the tree still spans it and module facts can read it.
    ///
    /// - Parameter line: A line whose first two characters, after any indentation, are the command's.
    /// - Returns: The line with those two characters replaced by `--`.
    private static func commented(_ line: String) -> String {
        var units = Array(line.utf16)
        guard let start = units.firstIndex(where: { !blanks.contains($0) }), start + 1 < units.count else {
            return line
        }
        units.replaceSubrange(start...(start + 1), with: commentOpen.utf16)
        return String(decoding: units, as: UTF16.self)
    }
}

/// Jinja templating in a SQL file, as dbt models use it: an expression (`{{ ref('orders') }}`) stands where a name
/// would, so it reads as a placeholder name of the same length, unless it stands alone on its line, as a
/// `{{ config(…) }}` does; that, a statement (`{% if … %}`), and a comment (`{# … #}`) read as blanks.
enum SQLTemplateMask {
    /// A Jinja tag, which may span lines, capturing what precedes it on its line and what follows it on its last.
    private static let tag = try? NSRegularExpression(
        pattern: #"([^\n]*?)(\{\{.*?\}\}|\{%.*?%\}|\{#.*?#\})(?=([^\n]*))"#, options: [.dotMatchesLineSeparators]
    )
    /// What an expression is read as, one per UTF-16 unit: a name.
    private static let placeholder: UInt16 = UInt16(UInt8(ascii: "_"))
    /// What a statement or comment is read as, one per UTF-16 unit, other than its line breaks.
    private static let blank: UInt16 = UInt16(UInt8(ascii: " "))
    /// A line break, which every rewrite keeps.
    private static let newline: UInt16 = UInt16(UInt8(ascii: "\n"))
    /// What opens an expression.
    private static let expressionOpen = "{{"
    /// The capture groups: the text before the tag on its line, the tag, and the text after it.
    private static let before = 1, tagGroup = 2, after = 3

    /// Rewrites every Jinja tag.
    ///
    /// - Parameter source: The file's text.
    /// - Returns: The text with each tag replaced, keeping its length and line breaks.
    static func masked(_ source: String) -> String {
        guard source.contains("{"), let tag else { return source }
        var units = Array(source.utf16)
        for match in tag.matches(in: source, range: NSRange(location: 0, length: units.count)) {
            let range = match.range(at: tagGroup)
            let filler = readsAsName(match, in: source as NSString) ? placeholder : blank
            fill(&units, range, with: filler)
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// Reports whether a tag is an expression sharing its line with SQL, which reads it as a name.
    ///
    /// - Parameters:
    ///   - match: The tag's match.
    ///   - source: The file's text.
    /// - Returns: Whether to read it as a placeholder name rather than blanks.
    private static func readsAsName(_ match: NSTextCheckingResult, in source: NSString) -> Bool {
        let isBlank = { (group: Int) in source.substring(with: match.range(at: group)).allSatisfy(\.isWhitespace) }
        return source.substring(with: match.range(at: tagGroup)).hasPrefix(expressionOpen)
            && !(isBlank(before) && isBlank(after))
    }

    /// Overwrites a range of a text, keeping its line breaks.
    ///
    /// - Parameters:
    ///   - units: The text's UTF-16 units.
    ///   - range: The range to overwrite.
    ///   - filler: The unit each one, other than a line break, becomes.
    static func fill(_ units: inout [UInt16], _ range: NSRange, with filler: UInt16) {
        for index in range.lowerBound..<range.upperBound where units[index] != newline { units[index] = filler }
    }
}

/// Text the grammar can't read and the statements around it don't need, read as blanks that keep its line breaks:
/// PostgreSQL's anonymous `DO $$ … $$` blocks, whose `BEGIN … END` the grammar takes for a transaction, swallowing
/// the statements after it; and a routine's procedural body, a dollar-quoted PL/pgSQL block that opens with
/// `DECLARE`, `BEGIN`, or a `<<label>>`, whose parse errors can swallow the routine around it. A routine whose body
/// is blanked parses with an empty body, whose branches `SQLRoles` counts from the text; a body of plain SQL is left
/// to the grammar. The checks that read text, such as `SQLDynamicQuery`, still see both.
struct SQLBlankMask {
    /// A `DO` block, with an optional `LANGUAGE`, up to the dollar quote that closes it.
    static let anonymousBlocks = SQLBlankMask(
        pattern: #"\bDO\s+(?:LANGUAGE\s+\w+\s+)?(\$\w*\$)[\s\S]*?\1"#, group: wholeMatch
    )
    /// A dollar quote whose contents open with a procedural block; the contents are blanked, not the quotes.
    static let routineBodies = SQLBlankMask(
        pattern: #"(\$[A-Za-z_]*\$)(\s*(?:DECLARE|BEGIN|<<)[\s\S]*?)\1"#, group: quotedContents
    )
    /// The capture group of a whole match, and of the contents between a routine body's dollar quotes.
    private static let wholeMatch = 0, quotedContents = 2
    /// What blanked text reads as, one per UTF-16 unit.
    private static let blank: UInt16 = UInt16(UInt8(ascii: " "))

    /// The pattern finding the text, if it compiled.
    private let regex: NSRegularExpression?
    /// The capture group to blank.
    private let group: Int

    /// Creates a mask.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression finding the text, matched in any case.
    ///   - group: The capture group to blank.
    private init(pattern: String, group: Int) {
        regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        self.group = group
    }

    /// Blanks every match.
    ///
    /// - Parameter source: The file's text.
    /// - Returns: The text with each match's group blanked, keeping its length and line breaks.
    func masked(_ source: String) -> String {
        guard source.contains("$"), let regex else { return source }
        var units = Array(source.utf16)
        for match in regex.matches(in: source, range: NSRange(location: 0, length: units.count)) {
            SQLTemplateMask.fill(&units, match.range(at: group), with: Self.blank)
        }
        return String(decoding: units, as: UTF16.self)
    }
}

/// Small regular-expression helpers for the SQL checks that read text.
enum SQLText {
    /// Reports whether a pattern matches anywhere in a text.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression.
    ///   - text: The text.
    /// - Returns: Whether it matches.
    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Reads a pattern's first capture group in a text.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression, with one capture group.
    ///   - text: The text.
    /// - Returns: The captured text, or `nil` if the pattern doesn't match.
    static func firstCapture(of pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
