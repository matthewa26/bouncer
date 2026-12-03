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
        let mask = SourceText.codeMask(of: file, profile: profile)
        let syntax = CommentSyntax(language: file.language, profile: profile)
        var blocks = BlockCommentMasker(syntax: syntax)
        lines = file.lines.indices.map { index in
            let code = Self.cuttingLineComment(blocks.mask(SourceText.blankingStrings(file.lines[index])), syntax)
            return mask[index] ? code : nil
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
            let searchFrom = start + (isInside ? 0 : open.count)
            let end = Self.find(close, in: characters, from: searchFrom).map { $0 + close.count }
            isInside = end == nil
            from = end ?? characters.count
            characters.replaceSubrange(start..<from, with: repeatElement(" ", count: from - start))
            if isInside { break }
        }
        return String(characters)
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

/// One place a name is followed by `(`, read to tell a call from a member access, a declaration, or a definition.
struct CallSite {
    /// The file's masked code.
    let code: MaskedCodeLines
    /// The 0-based line.
    let index: Int
    /// The line's code before the name.
    let prefix: Substring
    /// The line's code after the name's `(`.
    let arguments: Substring

    /// Words that can come right before a call: a statement keyword or an operator spelled as a word. Any other word
    /// there is a type or a declaring keyword (`void`, `def`, `func`), so the name is being declared.
    private static let callKeywords: Set = [
        "return", "throw", "raise", "new", "delete", "typeof", "instanceof", "await", "yield", "case", "default",
        "else", "elif", "do", "then", "if", "while", "until", "unless", "when", "in", "of", "is", "not", "and", "or",
        "assert", "del", "go", "defer", "try", "echo", "print", "puts", "with", "sizeof", "goto", "include", "require"
    ]
    /// Characters only an expression or statement puts before a call, never a declaration's type.
    private static let expressionCharacters = Set("=(){};,?!+-/%|^~[]\"'`")
    /// Languages whose functions can be defined with the name first on its line, as a C definition with its return
    /// type on the line above, a JavaScript class method, or a shell function.
    private static let bareDefinitionLanguages: Set<Language> = [.c, .cpp, .objc, .javascript, .typescript, .bash, .zsh]
    /// Languages whose definitions can put the return type on the line above the name.
    private static let returnTypeAboveLanguages: Set<Language> = [.c, .cpp, .objc]

    /// Whether the name is called here, rather than accessed as a member, declared, or defined.
    var isCall: Bool {
        !isMemberAccess && !followsAType && !isGoMethod && !startsADefinition
    }

    /// The code before the name, without surrounding whitespace.
    private var lead: String {
        prefix.trimmingCharacters(in: .whitespaces)
    }

    /// Whether the name is a member: `.name(`, `->name(`, or `::name(`.
    private var isMemberAccess: Bool {
        [".", "->", "::"].contains { lead.hasSuffix($0) }
    }

    /// Whether the name follows a type or declaring keyword, as in `void *malloc(` or `def gets(`.
    private var followsAType: Bool {
        guard !lead.isEmpty, !lead.contains(where: Self.expressionCharacters.contains) else { return false }
        return Self.declaresWithLastWord(lead)
    }

    /// Whether the name is a Go method being declared, as in `func (b *Buffer) gets(`.
    private var isGoMethod: Bool {
        code.language == .go && lead.hasPrefix("func") && lead.hasSuffix(")")
    }

    /// Whether the name starts its line and begins a definition: below a C return type, or followed by the body.
    private var startsADefinition: Bool {
        guard lead.isEmpty, Self.bareDefinitionLanguages.contains(code.language) else { return false }
        if Self.returnTypeAboveLanguages.contains(code.language), let above = code.previousCode(before: index),
           !above.hasPrefix("#"), !above.contains(where: Self.expressionCharacters.contains),
           Self.declaresWithLastWord(above) { return true }
        guard let tail = tailAfterArguments else { return false }
        return tail.hasPrefix("{") || (tail.isEmpty && code.nextCode(after: index)?.hasPrefix("{") == true)
    }

    /// The line's code after the argument list's closing `)`, trimmed, or `nil` if the line doesn't close it.
    private var tailAfterArguments: String? {
        var depth = 1
        guard let close = arguments.firstIndex(where: { character in
            depth += character == "(" ? 1 : character == ")" ? -1 : 0
            return depth == 0
        }) else { return nil }
        return arguments[arguments.index(after: close)...].trimmingCharacters(in: .whitespaces)
    }

    /// Reports whether code before a name ends with a word that declares it: a type or declaring keyword, after any
    /// pointer or reference marks, rather than a statement keyword.
    ///
    /// - Parameter text: The code before the name.
    /// - Returns: Whether its last word declares the name.
    private static func declaresWithLastWord(_ text: String) -> Bool {
        let trimmed = text.reversed().drop { $0 == "*" || $0 == "&" || $0.isWhitespace }
        let word = String(trimmed.prefix { $0.isLetter || $0.isNumber || $0 == "_" }.reversed())
        return !word.isEmpty && !callKeywords.contains(word)
    }
}
