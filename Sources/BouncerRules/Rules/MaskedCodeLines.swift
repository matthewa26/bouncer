import Foundation
import BouncerCore

/// A file's lines reduced to their code, for rules that match calls without a parse tree: string contents, block
/// comments (across lines too), and trailing line comments blanked, keeping every other character in place.
struct MaskedCodeLines {
    /// Each line's masked code, or `nil` for a line holding none: blank, comment-only, or inside a multi-line string.
    let lines: [String?]
    /// The file's language.
    let language: Language

    /// Masks a file.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - profile: Its language's profile, for its comment syntax.
    init(file: SourceFile, profile: LanguageProfile) {
        let syntax = CommentSyntax(language: file.language, profile: profile)
        self.init(file: file, syntax: syntax, isCode: SourceText.codeMask(of: file, profile: profile))
    }

    /// Masks a file whose code lines are already known.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - syntax: Its comment syntax, or `nil` for a language without one.
    ///   - isCode: Whether each line holds code.
    init(file: SourceFile, syntax: CommentSyntax?, isCode: [Bool]) {
        var blocks = BlockCommentMasker(syntax: syntax)
        lines = file.lines.indices.map { index in
            let code = Self.cuttingLineComment(blocks.mask(SourceText.blankingStrings(file.lines[index])), syntax)
            return isCode[index] ? code : nil
        }
        language = file.language
    }

    /// Cuts a line at its first line-comment marker.
    ///
    /// - Parameters:
    ///   - line: The line, strings already blanked.
    ///   - syntax: The language's comment syntax, or `nil` to cut at `//`.
    /// - Returns: The code before the comment.
    private static func cuttingLineComment(_ line: String, _ syntax: CommentSyntax?) -> String {
        let cuts = (syntax?.linePrefixes ?? ["//"]).compactMap { line.range(of: $0)?.lowerBound }
        return cuts.min().map { String(line[..<$0]) } ?? line
    }

    /// Reports how a character changes bracket depth.
    ///
    /// - Parameters:
    ///   - character: The character.
    ///   - opening: The brackets that open, such as `"(["`.
    ///   - closing: The brackets that close, such as `")]"`.
    /// - Returns: 1 for an opening bracket, -1 for a closing one, and 0 otherwise.
    static func depthChange(of character: Character, opening: String, closing: String) -> Int {
        (opening.contains(character) ? 1 : 0) - (closing.contains(character) ? 1 : 0)
    }

    /// Finds the first line after one that holds code.
    ///
    /// - Parameter index: The 0-based line to start after.
    /// - Returns: That line's masked code, trimmed, or `nil` at the end of the file.
    func nextCode(after index: Int) -> String? {
        lines[(index + 1)...].lazy.compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }

    /// Finds the last line before one that holds code.
    ///
    /// - Parameter index: The 0-based line to start before.
    /// - Returns: That line's masked code, trimmed, or `nil` at the start of the file.
    func previousCode(before index: Int) -> String? {
        lines[..<index].reversed().lazy.compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
    }
}

/// Blanks block comments line by line, remembering one left open at the end of a line.
struct BlockCommentMasker {
    private let open: String?
    private let close: String?
    private var isInside = false

    /// Prepares to mask a language's block comments.
    ///
    /// - Parameter syntax: The language's comment syntax, or `nil` for none.
    init(syntax: CommentSyntax?) {
        (open, close) = (syntax?.blockOpen, syntax?.blockClose)
    }

    /// Blanks every block comment, or part of one, on a line.
    ///
    /// - Parameter line: The line, strings already blanked.
    /// - Returns: The line with its comment characters replaced by spaces.
    mutating func mask(_ line: String) -> String {
        guard let open, let close else { return line }
        var characters = Array(line), from = 0
        while let start = isInside ? .some(from) : Self.find(open, in: characters, from: from) {
            from = commentEnd(in: characters, start: start, open: open, close: close)
            characters.replaceSubrange(start..<from, with: repeatElement(" ", count: from - start))
            if isInside { break }
        }
        return String(characters)
    }

    /// Finds where the comment starting at an offset ends, noting whether it runs past the line.
    ///
    /// - Parameters:
    ///   - characters: The line's characters.
    ///   - start: Where the comment, or the part of it on this line, starts.
    ///   - open: The block-comment opener.
    ///   - close: The block-comment closer.
    /// - Returns: The offset just past its closer, or the line's length when it stays open.
    private mutating func commentEnd(in characters: [Character], start: Int, open: String, close: String) -> Int {
        let searchFrom = start + (isInside ? 0 : open.count)
        let end = Self.find(close, in: characters, from: searchFrom).map { $0 + close.count }
        isInside = end == nil
        return end ?? characters.count
    }

    /// Finds a marker in a line.
    ///
    /// - Parameters:
    ///   - marker: The marker, such as `/*`.
    ///   - characters: The line's characters.
    ///   - from: The offset to search from.
    /// - Returns: The marker's offset, or `nil` if it isn't there.
    private static func find(_ marker: String, in characters: [Character], from: Int) -> Int? {
        let needle = Array(marker)
        guard characters.count >= needle.count, from <= characters.count - needle.count else { return nil }
        let last = characters.count - needle.count
        return (from...last).first { characters[$0..<($0 + needle.count)].elementsEqual(needle) }
    }
}
