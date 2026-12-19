import BouncerCore

/// One normalized token: the hash of its normalized text, the line it starts on, and for an identifier the
/// hash of its actual name (otherwise 0), which tells whether two placeholders stand for the same name.
struct CloneToken: Equatable {
    let hash: UInt64
    let line: Int
    var name: UInt64 = 0
}

/// The comment and string syntax a language's tokens are read with.
struct CloneSyntax { // bouncer:disable-line too-many-fields -- one syntax per tokenized language
    let lineComment: [UInt8]
    let blockComment: (open: [UInt8], close: [UInt8])?
    let quotes: Set<UInt8>
    /// Whether `"""` (and `'''` where `'` quotes) opens a multi-line string.
    let tripleQuotes: Bool
    /// Whether `#` also opens a line comment, unless it opens a `#[` attribute, as in PHP.
    var hashComments = false
    /// The language's own string and comment rules, beyond the ones above.
    var dialect = CloneDialect.plain

    private typealias Byte = CloneBytes
    private static let slashes = Array("//".utf8), block = (open: Array("/*".utf8), close: Array("*/".utf8))
    private static let swift = CloneSyntax(
        lineComment: slashes, blockComment: block, quotes: [Byte.quote], tripleQuotes: true
    )
    /// TypeScript, JavaScript, Go, and Objective-C: `'` and `` ` `` quote too (runes, chars, template and raw
    /// strings).
    private static let cFamily = CloneSyntax(
        lineComment: slashes, blockComment: block, quotes: [Byte.quote, Byte.apostrophe, Byte.backtick],
        tripleQuotes: false
    )
    private static let python = CloneSyntax(
        lineComment: Array("#".utf8), blockComment: nil, quotes: [Byte.quote, Byte.apostrophe], tripleQuotes: true
    )
    /// Rust: only `"` quotes, since `'` also opens a lifetime (`'a`); a char literal reads as punctuation.
    private static let rust = CloneSyntax(
        lineComment: slashes, blockComment: block, quotes: [Byte.quote], tripleQuotes: false
    )

    /// PHP: `//`, `#`, and `/* */` comments, and `"`, `'`, and `` ` `` (shell) strings.
    private static let php = CloneSyntax(
        lineComment: slashes, blockComment: block, quotes: [Byte.quote, Byte.apostrophe, Byte.backtick],
        tripleQuotes: false, hashComments: true
    )
    /// Groovy: `//` and `/* */` comments; `"` (GString) and `'` strings, triple-quoted or not; and slashy strings.
    private static let groovy = CloneSyntax(
        lineComment: slashes, blockComment: block, quotes: [Byte.quote, Byte.apostrophe], tripleQuotes: true,
        dialect: .groovy
    )
    /// C and C++: `//` and `/* */` comments, `"` strings and `'` chars, and C++'s raw strings.
    private static let cAndCPlusPlus = CloneSyntax(
        lineComment: slashes, blockComment: block, quotes: [Byte.quote, Byte.apostrophe], tripleQuotes: false,
        dialect: .cpp
    )
    /// Each tokenized language's syntax; Java's is Groovy's without slashy strings: `//` and `/* */` comments, `"`
    /// strings and `'` chars, and `"""` text blocks.
    private static let byLanguage: [Language: CloneSyntax] = [
        .swift: swift, .typescript: cFamily, .javascript: cFamily, .go: cFamily, .objc: cFamily, .python: python,
        .rust: rust, .php: php, .groovy: groovy, .c: cAndCPlusPlus, .cpp: cAndCPlusPlus, .bash: shell, .zsh: shell,
        .java: CloneSyntax(lineComment: slashes, blockComment: block, quotes: groovy.quotes, tripleQuotes: true),
        .powershell: powershell, .sql: sql
    ]

    /// Looks up a language's syntax.
    ///
    /// - Parameter language: The file's language.
    /// - Returns: Its syntax, or `nil` for a language duplicate-code doesn't tokenize.
    static func of(_ language: Language) -> CloneSyntax? {
        byLanguage[language]
    }
}

/// A language's own string and comment rules, beyond line and block comments, quotes, and triple quotes.
enum CloneDialect {
    /// No rules of its own.
    case plain
    /// Groovy: `/…/` and `$/…/$` are (slashy) strings, and `"` strings interpolate `${…}` code.
    case groovy
    /// A shell: `#` opens a comment only at the start of a word (not in `$#` or `${x#y}`), `'…'` takes no escapes
    /// (`$'…'` does), quoted strings may span lines, and `<<EOF` opens a heredoc.
    case shell
    /// C and C++: `R"(...)"` and its prefixed spellings are raw strings, as C++ has them.
    case cpp
    /// PowerShell: `#` opens a comment only at the start of a word, `"…"` escapes with a backtick and `'…'` with
    /// nothing, strings may span lines, and `@"…"@` and `@'…'@` are here-strings.
    case powershell
    /// SQL: `'…'` strings double a quote to escape it and take no backslash escapes, strings span lines, `"…"` and
    /// `` `…` `` quote names, `$tag$ … $tag$` is a dollar-quoted string, and keywords are case-insensitive.
    case sql
}

extension CloneSyntax {
    /// bash and zsh: `#` comments, `"`, `'`, `$'…'`, and `` ` `` strings, and heredocs.
    static let shell = CloneSyntax(
        lineComment: [CloneBytes.hash], blockComment: nil,
        quotes: [CloneBytes.quote, CloneBytes.apostrophe, CloneBytes.backtick], tripleQuotes: false, dialect: .shell
    )
}

/// Splits source text into normalized tokens for clone detection, language-neutrally.
///
/// Whitespace and comments are dropped. Keywords and punctuation keep their text, every other identifier
/// becomes one placeholder (remembering its name, for consistent-renaming matching), and every string or
/// number literal becomes another (unless literals are kept), so a copy with renamed variables tokenizes the
/// same as the original. Punctuation is one token per character, which is consistent across copies and so
/// doesn't need per-language operator tables.
struct CloneTokenizer {
    private typealias Byte = CloneBytes
    private static let identifierHash = StableHash.value("ID".utf8)
    private static let literalHash = StableHash.value("LIT".utf8)
    private static let keywords = Set(CloneKeywords.all.map { StableHash.value($0.utf8) })
    /// How many bytes a backslash escape takes: the backslash and the escaped character.
    private static let escapeLength = 2
    /// What opens a GString interpolation.
    private static let interpolationOpen = Array("${".utf8)
    /// What opens and closes a Groovy dollar-slashy string.
    private static let dollarSlashy = (open: Array("$/".utf8), close: Array("/$".utf8))
    /// The bytes after which a Groovy `/` opens a slashy string rather than dividing: operators, opening brackets,
    /// and separators.
    private static let slashyPredecessors = Set("=(,:[!&|?{};~".utf8)
    /// The bytes after a `/` that make it a comment, a division, or `/=` rather than a slashy string.
    private static let slashyNonOpeners = Set("/*= \t\r\n".utf8)

    private let bytes: [UInt8]
    private let syntax: CloneSyntax
    private let keepLiterals: Bool
    private var index = 0
    private var line = 1
    private var tokens: [CloneToken] = []
    /// The heredocs opened on the current line, whose bodies start on the next one.
    private var heredocs: [CloneHeredoc] = []

    /// Creates a tokenizer over one file's bytes.
    ///
    /// - Parameters:
    ///   - bytes: The file's UTF-8 contents.
    ///   - syntax: Its language's comment and string syntax.
    ///   - keepLiterals: Whether literals keep their values instead of becoming a placeholder.
    private init(bytes: [UInt8], syntax: CloneSyntax, keepLiterals: Bool) {
        self.bytes = bytes
        self.syntax = syntax
        self.keepLiterals = keepLiterals
    }

    /// Tokenizes a file.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - keepLiterals: Whether literals keep their values instead of becoming a placeholder.
    /// - Returns: Its normalized tokens, or `nil` for a language that isn't tokenized.
    static func tokens(of file: SourceFile, keepLiterals: Bool) -> [CloneToken]? {
        guard let syntax = CloneSyntax.of(file.language) else { return nil }
        var tokenizer = CloneTokenizer(bytes: Array(file.contents.utf8), syntax: syntax, keepLiterals: keepLiterals)
        while tokenizer.index < tokenizer.bytes.count { tokenizer.step() }
        return tokenizer.tokens
    }

    /// Consumes one piece of input: a newline, whitespace, a comment, or a token.
    private mutating func step() {
        let byte = bytes[index]
        if byte <= Byte.space {
            line += byte == Byte.newline ? 1 : 0
            index += 1
            skipHeredocBodies(after: byte)
        } else if !readSlashyString() {
            readToken(startingWith: byte)
        }
    }

    /// Reads a word, a comment, a string, or one punctuation character.
    ///
    /// - Parameter byte: The current byte.
    private mutating func readToken(startingWith byte: UInt8) {
        if readDollarQuote() { return }
        if Self.isWordByte(byte) {
            readWord(startingWith: byte)
        } else if !skipComment() && !readString() {
            readOperator()
        }
    }

    /// Reads one punctuation character as its own token.
    private mutating func readPunctuation() {
        emit(StableHash.value(bytes[index...index]))
        index += 1
    }

    /// Reads an identifier, keyword, or number; a number may contain `.`, as in `1.5`.
    ///
    /// - Parameter first: The word's first byte.
    private mutating func readWord(startingWith first: UInt8) {
        let start = index, isNumber = Self.isDigit(first)
        while index < bytes.count, Self.isWordByte(bytes[index]) || (isNumber && bytes[index] == Byte.dot) {
            index += 1
        }
        if !isNumber, readRawString(prefixedFrom: start) { return }
        let hash = StableHash.value(bytes[start..<index])
        if isNumber { return emitLiteral(hash) }
        if let keyword = keyword(start..<index, hash: hash) { return emit(keyword) }
        tokens.append(CloneToken(hash: Self.identifierHash, line: line, name: hash))
    }

    /// Skips a line or block comment at the current position.
    ///
    /// - Returns: Whether there was one.
    private mutating func skipComment() -> Bool {
        if opensLineComment() || opensHashComment() {
            advance(to: bytes[index...].firstIndex(of: Byte.newline) ?? bytes.count)
            return true
        }
        guard let block = syntax.blockComment, matches(block.open, at: index) else { return false }
        advance(to: end(of: block.close, from: index + block.open.count))
        return true
    }

    /// Reports whether a `#` line comment, rather than a `#[` attribute, starts at the current position.
    ///
    /// - Returns: Whether the language has `#` comments and one starts here.
    private func opensHashComment() -> Bool {
        guard syntax.hashComments, bytes[index] == Byte.hash else { return false }
        return index + 1 >= bytes.count || bytes[index + 1] != Byte.openBracket
    }

    /// Reads a string literal at the current position, single-line or triple-quoted.
    ///
    /// - Returns: Whether there was one.
    private mutating func readString() -> Bool {
        let quote = bytes[index], start = index, startLine = line
        guard syntax.quotes.contains(quote) else { return false }
        if readQuotedName(quote) { return true }
        let triple = [quote, quote, quote]
        let isTriple = syntax.tripleQuotes && matches(triple, at: index)
        advance(to: isTriple ? end(of: triple, from: index + 3) : closingQuote(quote))
        emitLiteral(StableHash.value(bytes[start..<index]), line: startLine)
        return true
    }

    /// Finds the end of a single-line string; an unterminated one ends at the line break, except in a shell, where
    /// strings span lines and a plain `'…'` takes no escapes, and in SQL, where strings span lines and a doubled
    /// quote (`''`) is part of the string.
    ///
    /// - Parameter quote: The opening quote.
    /// - Returns: The index just past the closing quote.
    private func closingQuote(_ quote: UInt8) -> Int {
        var cursor = index + 1
        while cursor < bytes.count, !isClosingQuote(at: cursor, quote) {
            if endsAtLineBreak(cursor, quote: quote) { return cursor }
            cursor = stringPosition(after: cursor, in: quote)
        }
        return min(cursor + 1, bytes.count)
    }

    /// Steps past one piece of a string's contents: a character, an escape, or a GString's `${…}` interpolation,
    /// whose code may hold quotes of its own.
    ///
    /// - Parameters:
    ///   - cursor: The piece's position.
    ///   - quote: The string's opening quote.
    /// - Returns: The position just past the piece.
    private func position(after cursor: Int, in quote: UInt8) -> Int {
        if bytes[cursor] == Byte.backslash { return cursor + Self.escapeLength }
        guard syntax.dialect == .groovy, quote == Byte.quote, matches(Self.interpolationOpen, at: cursor) else {
            return cursor + 1
        }
        return interpolationEnd(from: cursor + Self.interpolationOpen.count)
    }

    /// Finds the end of a `${…}` interpolation, counting nested braces; it ends at the line break if unclosed.
    ///
    /// - Parameter start: The position just past `${`.
    /// - Returns: The position just past the closing `}`.
    private func interpolationEnd(from start: Int) -> Int {
        var depth = 1, cursor = start
        while cursor < bytes.count, depth > 0, bytes[cursor] != Byte.newline {
            if bytes[cursor] == Byte.openBrace { depth += 1 } else if bytes[cursor] == Byte.closeBrace { depth -= 1 }
            cursor += 1
        }
        return cursor
    }

    /// Finds where a delimiter next ends, or the end of input if it never does.
    ///
    /// - Parameters:
    ///   - delimiter: The closing delimiter, such as `*/`.
    ///   - start: Where to start looking.
    /// - Returns: The index just past the delimiter.
    private func end(of delimiter: [UInt8], from start: Int) -> Int {
        var cursor = start
        while cursor + delimiter.count <= bytes.count {
            if matches(delimiter, at: cursor) { return cursor + delimiter.count }
            cursor += 1
        }
        return bytes.count
    }

    /// Reports whether a byte pattern occurs at a position.
    ///
    /// - Parameters:
    ///   - pattern: The bytes to look for.
    ///   - position: Where to look.
    /// - Returns: Whether they're there.
    private func matches(_ pattern: [UInt8], at position: Int) -> Bool {
        position + pattern.count <= bytes.count && bytes[position..<position + pattern.count].elementsEqual(pattern)
    }

    /// Moves to a later position, counting the line breaks skipped over.
    ///
    /// - Parameter end: The new position.
    private mutating func advance(to end: Int) {
        line += bytes[index..<end].reduce(0) { $0 + ($1 == Byte.newline ? 1 : 0) }
        index = end
    }

    /// Adds a literal token, normalized unless literals are kept.
    ///
    /// - Parameters:
    ///   - hash: The hash of the literal's text.
    ///   - line: The line it starts on; defaults to the current line.
    private mutating func emitLiteral(_ hash: UInt64, line: Int? = nil) {
        tokens.append(CloneToken(hash: keepLiterals ? hash : Self.literalHash, line: line ?? self.line))
    }

    /// Adds a token on the current line.
    ///
    /// - Parameter hash: The hash of its normalized text.
    private mutating func emit(_ hash: UInt64) {
        tokens.append(CloneToken(hash: hash, line: line))
    }

    /// Reports whether a byte can be part of an identifier or number: ASCII letters and digits, `_`, `$`,
    /// and any non-ASCII byte, so Unicode identifiers stay whole.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether it's a word byte.
    private static func isWordByte(_ byte: UInt8) -> Bool {
        let lowercased = byte | Byte.caseBit
        return isDigit(byte) || Byte.lowercaseLetters.contains(lowercased)
            || byte == Byte.underscore || byte == Byte.dollar || byte >= Byte.firstNonASCII
    }

    /// Reports whether a byte is an ASCII digit.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether it's `0`–`9`.
    private static func isDigit(_ byte: UInt8) -> Bool {
        Byte.digits.contains(byte)
    }
}

/// Groovy's slashy strings: `/…/`, where a `/` can't be a division, and `$/…/$`.
extension CloneTokenizer {
    /// Reads a slashy or dollar-slashy string at the current position, in a language that has them.
    ///
    /// - Returns: Whether there was one.
    private mutating func readSlashyString() -> Bool {
        guard syntax.dialect == .groovy, let end = slashyStringEnd() else { return false }
        let start = index, startLine = line
        advance(to: end)
        emitLiteral(StableHash.value(bytes[start..<index]), line: startLine)
        return true
    }

    /// Finds where a slashy string at the current position ends; a dollar-slashy one may span lines.
    ///
    /// - Returns: The position just past it, or `nil` if none starts here.
    private func slashyStringEnd() -> Int? {
        if matches(Self.dollarSlashy.open, at: index) {
            return end(of: Self.dollarSlashy.close, from: index + Self.dollarSlashy.open.count)
        }
        guard bytes[index] == Byte.slash, opensSlashyString() else { return nil }
        return closingSlash()
    }

    /// Reports whether the `/` at the current position opens a slashy string: it starts the file or follows an
    /// operator, an opening bracket, or a separator, and isn't followed by a space, `/`, `*`, or `=`.
    ///
    /// - Returns: Whether it opens one.
    private func opensSlashyString() -> Bool {
        guard index + 1 < bytes.count, !Self.slashyNonOpeners.contains(bytes[index + 1]) else { return false }
        let previous = bytes[..<index].last { $0 > Byte.space }
        return previous.map(Self.slashyPredecessors.contains) ?? true
    }

    /// Finds the closing `/` of a slashy string on the current line.
    ///
    /// - Returns: The position just past it, or `nil` if the line ends first, so the `/` isn't a string after all.
    private func closingSlash() -> Int? {
        var cursor = index + 1
        while cursor < bytes.count, bytes[cursor] != Byte.newline {
            if bytes[cursor] == Byte.slash { return cursor + 1 }
            cursor += bytes[cursor] == Byte.backslash ? Self.escapeLength : 1
        }
        return nil
    }
}

/// C++'s raw strings: `R"(…)"`, `R"tag(…)tag"`, and their `L`, `u`, `U`, and `u8` spellings.
extension CloneTokenizer {
    /// The words that open a raw string when a `"` follows them directly.
    private static let rawPrefixes: Set<[UInt8]> = Set(["R", "LR", "uR", "UR", "u8R"].map { Array($0.utf8) })
    /// The longest delimiter a raw string may have.
    private static let maxRawDelimiter = 16

    /// Reads a raw string whose prefix was just read as a word, in a language that has them.
    ///
    /// - Parameter start: Where the prefix starts.
    /// - Returns: Whether there was one.
    private mutating func readRawString(prefixedFrom start: Int) -> Bool {
        guard syntax.dialect == .cpp, index < bytes.count, bytes[index] == Byte.quote,
              Self.rawPrefixes.contains(Array(bytes[start..<index])), let close = rawStringClose() else { return false }
        let startLine = line
        advance(to: end(of: close, from: index))
        emitLiteral(StableHash.value(bytes[start..<index]), line: startLine)
        return true
    }

    /// Reads the closing sequence of the raw string whose `"` is at the current position: `)`, its delimiter, `"`.
    ///
    /// - Returns: The closing bytes, or `nil` if no `(` follows a short enough delimiter.
    private func rawStringClose() -> [UInt8]? {
        let limit = min(bytes.count, index + 2 + Self.maxRawDelimiter)
        guard let open = bytes[(index + 1)..<limit].firstIndex(of: UInt8(ascii: "(")) else { return nil }
        return [UInt8(ascii: ")")] + bytes[(index + 1)..<open] + [Byte.quote]
    }
}

/// A heredoc whose body starts on the next line: its delimiter, and whether `<<-` lets the closing line be indented
/// with tabs.
struct CloneHeredoc {
    let delimiter: [UInt8]
    let stripsTabs: Bool
}

/// A shell's comments, strings, and heredocs, and the line breaks that end other languages' strings.
extension CloneTokenizer {
    /// What opens a heredoc; a third `<` would make it a here-string (`<<<`) instead.
    private static let heredocOpen = Array("<<".utf8)
    /// What follows `<<` to let the closing line be indented with tabs, and may appear in a delimiter.
    private static let heredocDash = UInt8(ascii: "-")
    /// The bytes before a `#` that make it start a word, and so a comment: line breaks, blanks, and separators.
    private static let wordStarts = Set(" \t\r\n;&|()".utf8)
    /// The quotes and backslash a heredoc's delimiter may be written with (`<<'EOF'`, `<<"EOF"`, `<<\EOF`).
    private static let delimiterQuotes = Set("'\"\\".utf8)

    /// Reports whether a line comment opens at the current position; a shell's `#` opens one only at the start of a
    /// word.
    ///
    /// - Returns: Whether one opens here.
    private func opensLineComment() -> Bool {
        guard matches(syntax.lineComment, at: index) else { return false }
        return !syntax.dialect.isCommandLine || index == 0 || Self.wordStarts.contains(bytes[index - 1])
    }

    /// Reports whether a line break ends an unterminated string: one that isn't a backtick string, outside a shell
    /// or SQL, where strings span lines.
    ///
    /// - Parameters:
    ///   - cursor: A position inside the string.
    ///   - quote: The string's opening quote.
    /// - Returns: Whether the string ends here.
    private func endsAtLineBreak(_ cursor: Int, quote: UInt8) -> Bool {
        bytes[cursor] == Byte.newline && quote != Byte.backtick && !Self.multilineDialects.contains(syntax.dialect)
    }

    /// The dialects whose strings span lines.
    private static let multilineDialects: Set<CloneDialect> = [.shell, .powershell, .sql]

    /// Steps past one piece of a string's contents, where a shell's `'…'` takes no escapes (`$'…'` does), nor does
    /// any SQL string.
    ///
    /// - Parameters:
    ///   - cursor: The piece's position.
    ///   - quote: The string's opening quote.
    /// - Returns: The position just past the piece.
    private func stringPosition(after cursor: Int, in quote: UInt8) -> Int {
        if syntax.dialect == .powershell { return powershellStringPosition(after: cursor, in: quote) }
        guard syntax.dialect != .sql else { return sqlStringPosition(after: cursor, in: quote) }
        let isRaw = syntax.dialect == .shell && quote == Byte.apostrophe
            && (index == 0 || bytes[index - 1] != Byte.dollar)
        return isRaw ? cursor + 1 : position(after: cursor, in: quote)
    }

    /// Reads a shell heredoc's opening, or else one punctuation character.
    private mutating func readOperator() {
        if !readHeredocStart() && !readHereString() { readPunctuation() }
    }

    /// Reads a heredoc's `<<EOF` or `<<-'EOF'` as one token, noting its delimiter so its body is skipped from the
    /// next line.
    ///
    /// - Returns: Whether one starts here.
    private mutating func readHeredocStart() -> Bool {
        let afterOpen = index + Self.heredocOpen.count
        guard syntax.dialect == .shell, matches(Self.heredocOpen, at: index), afterOpen < bytes.count,
              bytes[afterOpen] != Byte.angle else { return false }
        return noteHeredoc(openedBefore: afterOpen)
    }

    /// Reads a heredoc's optional `-`, its delimiter, and the quote closing it, notes the heredoc, and emits the `<<`.
    ///
    /// - Parameter afterOpen: The position just past `<<`.
    /// - Returns: Whether there was a delimiter; a bare `<<` is punctuation.
    private mutating func noteHeredoc(openedBefore afterOpen: Int) -> Bool {
        let stripsTabs = bytes[afterOpen] == Self.heredocDash
        let start = delimiterStart(from: afterOpen + (stripsTabs ? 1 : 0))
        let end = bytes[start...].firstIndex { !Self.isWordByte($0) && $0 != Self.heredocDash } ?? bytes.count
        guard end > start else { return false }
        heredocs.append(CloneHeredoc(delimiter: Array(bytes[start..<end]), stripsTabs: stripsTabs))
        emit(StableHash.value(Self.heredocOpen))
        index = end + (end < bytes.count && Self.delimiterQuotes.contains(bytes[end]) ? 1 : 0)
        return true
    }

    /// Skips the blanks and opening quote before a heredoc's delimiter.
    ///
    /// - Parameter position: Just past `<<` or `<<-`.
    /// - Returns: Where the delimiter word starts.
    private func delimiterStart(from position: Int) -> Int {
        bytes[position...].firstIndex { $0 != Byte.space && !Self.delimiterQuotes.contains($0) } ?? bytes.count
    }

    /// After a line break, skips the bodies of the heredocs opened on the line it ended, each as one literal,
    /// through its closing delimiter line.
    ///
    /// - Parameter byte: The whitespace byte just read.
    private mutating func skipHeredocBodies(after byte: UInt8) {
        guard byte == Byte.newline else { return }
        for heredoc in heredocs {
            let start = index, startLine = line
            advance(to: end(of: heredoc))
            emitLiteral(StableHash.value(bytes[start..<index]), line: startLine)
        }
        heredocs.removeAll()
    }

    /// Finds the end of a heredoc body: just past the line holding only its delimiter (after tabs, for `<<-`).
    ///
    /// - Parameter heredoc: The heredoc.
    /// - Returns: The position after that line, or the end of input if it never comes.
    private func end(of heredoc: CloneHeredoc) -> Int {
        var lineStart = index
        while lineStart < bytes.count {
            let lineEnd = bytes[lineStart...].firstIndex(of: Byte.newline) ?? bytes.count
            let text = bytes[lineStart..<lineEnd].drop { heredoc.stripsTabs && $0 == Byte.tab }
            if text.elementsEqual(heredoc.delimiter) { return min(lineEnd + 1, bytes.count) }
            lineStart = lineEnd + 1
        }
        return bytes.count
    }
}

extension CloneSyntax {
    /// PowerShell: `#` and `<# #>` comments, `"` and `'` strings, and here-strings.
    static let powershell = CloneSyntax(
        lineComment: [CloneBytes.hash], blockComment: (open: Array("<#".utf8), close: Array("#>".utf8)),
        quotes: [CloneBytes.quote, CloneBytes.apostrophe], tripleQuotes: false, dialect: .powershell
    )
}

extension CloneDialect {
    /// Whether the language is a command line's, a shell's or PowerShell's: `#` opens a comment only at the start of
    /// a word, and strings span lines.
    var isCommandLine: Bool { self == .shell || self == .powershell }
}

/// PowerShell's strings: a backtick escapes in `"…"`, nothing does in `'…'`, and `@"…"@` and `@'…'@` here-strings run
/// from the line after their opening to a line that starts with their closing.
extension CloneTokenizer {
    /// What a here-string opens with, before its quote.
    private static let hereStringSigil = UInt8(ascii: "@")

    /// Steps past one piece of a PowerShell string's contents: a backtick escape in `"…"`, or one character.
    ///
    /// - Parameters:
    ///   - cursor: The piece's position.
    ///   - quote: The string's opening quote.
    /// - Returns: The position just past the piece.
    private func powershellStringPosition(after cursor: Int, in quote: UInt8) -> Int {
        quote == Byte.quote && bytes[cursor] == Byte.backtick ? cursor + Self.escapeLength : cursor + 1
    }

    /// Reads a PowerShell here-string, `@"` or `@'` at the end of a line through its closing `"@` or `'@` at the start
    /// of a later one, as one literal.
    ///
    /// - Returns: Whether one starts here.
    private mutating func readHereString() -> Bool {
        guard syntax.dialect == .powershell, bytes[index] == Self.hereStringSigil, index + 1 < bytes.count,
              syntax.quotes.contains(bytes[index + 1]), opensLine(after: index + 2) else { return false }
        let start = index, startLine = line, close = [Byte.newline, bytes[index + 1], Self.hereStringSigil]
        advance(to: end(of: close, from: index + 2))
        emitLiteral(StableHash.value(bytes[start..<index]), line: startLine)
        return true
    }

    /// Reports whether only blanks lie between a position and the end of its line, as after a here-string's opening.
    ///
    /// - Parameter position: The position.
    /// - Returns: Whether the line ends after blanks.
    private func opensLine(after position: Int) -> Bool {
        let rest = bytes[position...].prefix { $0 != Byte.newline }
        return rest.allSatisfy { $0 == Byte.space || $0 == Byte.tab || $0 == Byte.carriageReturn }
    }
}

/// SQL's dollar-quoted strings, quoted names, doubled quotes, and case-insensitive keywords.
extension CloneTokenizer {
    /// The quotes that wrap a name rather than a string in SQL: standard `"…"` and MySQL's `` `…` ``.
    private static let nameQuotes: Set = [Byte.quote, Byte.backtick]

    /// Reads a word as a keyword: a SQL keyword in any case, in SQL, or any language's keyword as written.
    ///
    /// - Parameters:
    ///   - range: The word's bytes.
    ///   - hash: The word's hash, as written.
    /// - Returns: The keyword's hash, or `nil` for an identifier.
    private func keyword(_ range: Range<Int>, hash: UInt64) -> UInt64? {
        let sql = syntax.dialect == .sql ? SQLCloneSyntax.keyword(bytes[range]) : nil
        return sql ?? (Self.keywords.contains(hash) ? hash : nil)
    }

    /// Reads a `$$ … $$` or `$tag$ … $tag$` string at the current position, in SQL.
    ///
    /// - Returns: Whether there was one.
    private mutating func readDollarQuote() -> Bool {
        guard syntax.dialect == .sql, let tagEnd = SQLCloneSyntax.dollarTagEnd(in: bytes, at: index) else {
            return false
        }
        let tag = Array(bytes[index...tagEnd]), start = index, startLine = line
        advance(to: end(of: tag, from: tagEnd + 1))
        emitLiteral(StableHash.value(bytes[start..<index]), line: startLine)
        return true
    }

    /// Reads a SQL `"…"` or `` `…` `` name as an identifier, in SQL.
    ///
    /// - Parameter quote: The opening quote.
    /// - Returns: Whether there was one.
    private mutating func readQuotedName(_ quote: UInt8) -> Bool {
        guard syntax.dialect == .sql, Self.nameQuotes.contains(quote) else { return false }
        let start = index, startLine = line
        advance(to: closingQuote(quote))
        let name = StableHash.value(bytes[start..<index])
        tokens.append(CloneToken(hash: Self.identifierHash, line: startLine, name: name))
        return true
    }

    /// Reports whether a quote inside a SQL string is doubled, which makes it part of the string.
    ///
    /// - Parameters:
    ///   - cursor: A position inside the string.
    ///   - quote: The string's opening quote.
    /// - Returns: Whether the quote there and the one after it are an escaped quote.
    private func isDoubledQuote(at cursor: Int, _ quote: UInt8) -> Bool {
        syntax.dialect == .sql && SQLCloneSyntax.isDoubled(quote, in: bytes, at: cursor)
    }

    /// Reports whether a quote closes the string it's in: it's the opening quote, and in SQL not doubled.
    ///
    /// - Parameters:
    ///   - cursor: A position inside the string.
    ///   - quote: The string's opening quote.
    /// - Returns: Whether the string ends there.
    private func isClosingQuote(at cursor: Int, _ quote: UInt8) -> Bool {
        bytes[cursor] == quote && !isDoubledQuote(at: cursor, quote)
    }

    /// Steps past one piece of a SQL string's contents, which takes no backslash escapes: a character, or a doubled
    /// quote.
    ///
    /// - Parameters:
    ///   - cursor: The piece's position.
    ///   - quote: The string's opening quote.
    /// - Returns: The position just past the piece.
    private func sqlStringPosition(after cursor: Int, in quote: UInt8) -> Int {
        cursor + (isDoubledQuote(at: cursor, quote) ? 2 : 1)
    }
}

/// The SQL lexing the clone tokenizer needs that doesn't touch its state.
enum SQLCloneSyntax {
    /// Finds the end of a dollar quote's opening tag: `$$`, or `$tag$` with a tag of letters, digits, and `_` that
    /// doesn't start with a digit, so a positional `$1` isn't one.
    ///
    /// - Parameters:
    ///   - bytes: The file's bytes.
    ///   - index: The position of a possible opening `$`.
    /// - Returns: The position of the tag's closing `$`, or `nil` if no dollar quote opens there.
    static func dollarTagEnd(in bytes: [UInt8], at index: Int) -> Int? {
        guard bytes[index] == CloneBytes.dollar,
              let tagEnd = bytes[(index + 1)...].firstIndex(where: { !isTagByte($0) }),
              bytes[tagEnd] == CloneBytes.dollar else { return nil }
        return index + 1 == tagEnd || !CloneBytes.digits.contains(bytes[index + 1]) ? tagEnd : nil
    }

    /// Reports whether a byte may be part of a dollar quote's tag: an ASCII letter, digit, or `_`.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether it's a tag byte.
    private static func isTagByte(_ byte: UInt8) -> Bool {
        CloneBytes.digits.contains(byte) || isLetter(byte) || byte == CloneBytes.underscore
    }

    /// Reports whether a byte is an ASCII letter.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: Whether it's `a` to `z` or `A` to `Z`.
    private static func isLetter(_ byte: UInt8) -> Bool {
        CloneBytes.lowercaseLetters.contains(byte | CloneBytes.caseBit)
    }

    /// Reads a word as a SQL keyword in any case.
    ///
    /// - Parameter word: The word's bytes.
    /// - Returns: The lowercased keyword's hash, or `nil` for a word that isn't a SQL keyword.
    static func keyword(_ word: ArraySlice<UInt8>) -> UInt64? {
        let hash = StableHash.value(word.map { isLetter($0) ? $0 | CloneBytes.caseBit : $0 })
        return CloneKeywords.sqlKeywords.contains(hash) ? hash : nil
    }

    /// Reports whether a quote inside a string is doubled, which makes it part of the string.
    ///
    /// - Parameters:
    ///   - quote: The string's opening quote.
    ///   - bytes: The file's bytes.
    ///   - cursor: A position inside the string.
    /// - Returns: Whether the quote there and the one after it are an escaped quote.
    static func isDoubled(_ quote: UInt8, in bytes: [UInt8], at cursor: Int) -> Bool {
        bytes[cursor] == quote && bytes[cursor...].dropFirst().first == quote
    }
}

extension CloneSyntax {
    /// SQL: `--` and `/* */` comments, `'…'` strings, `"…"` and `` `…` `` names, and dollar quotes.
    static let sql = CloneSyntax(
        lineComment: Array("--".utf8), blockComment: (open: Array("/*".utf8), close: Array("*/".utf8)),
        quotes: [CloneBytes.quote, CloneBytes.apostrophe, CloneBytes.backtick], tripleQuotes: false, dialect: .sql
    )
}

extension CloneKeywords {
    /// SQL's keywords, lowercased, kept verbatim in any case so a query's structure tells it apart from another's.
    static let sqlKeywords = Set([
        "select", "from", "where", "and", "or", "not", "in", "is", "null", "like", "between", "exists", "as", "on",
        "join", "inner", "left", "right", "full", "outer", "cross", "group", "by", "having", "order", "asc", "desc",
        "limit", "offset", "union", "all", "distinct", "case", "when", "then", "else", "end", "insert", "into",
        "values", "update", "set", "delete", "create", "table", "view", "index", "function", "procedure", "trigger",
        "returns", "return", "begin", "declare", "if", "elsif", "loop", "while", "for", "each", "row", "alter", "drop",
        "add", "column", "primary", "key", "foreign", "references", "default", "unique", "check", "constraint", "with",
        "grant", "revoke", "to", "true", "false", "execute", "language", "replace", "cast", "over", "partition"
    ].map { StableHash.value($0.utf8) })
}

/// Keywords for every tokenized language, kept verbatim so structure still distinguishes code.
///
/// One shared list keeps the tokenizer language-neutral; a word that's a keyword in another language
/// only matters if it's also used as a name, and then it's kept consistently across copies.
enum CloneKeywords {
    static let all = swift + typeScript + python + go

    private static let swift = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func", "import", "init", "inout",
        "internal", "let", "open", "operator", "private", "protocol", "public", "rethrows", "static", "struct",
        "subscript", "typealias", "var", "break", "case", "continue", "default", "defer", "do", "else",
        "fallthrough", "for", "guard", "if", "in", "repeat", "return", "switch", "where", "while", "as", "catch",
        "false", "is", "nil", "super", "self", "Self", "throw", "throws", "true", "try", "async", "await", "actor",
        "some", "any", "mutating", "override", "final", "lazy", "weak", "unowned", "convenience", "required",
        "indirect", "get", "set", "willSet", "didSet"
    ]
    private static let typeScript = [
        "abstract", "const", "debugger", "delete", "export", "extends", "finally", "from", "function",
        "implements", "instanceof", "interface", "new", "null", "of", "package", "protected", "readonly", "this",
        "type", "typeof", "undefined", "void", "with", "yield", "declare", "namespace", "keyof"
    ]
    private static let python = [
        "False", "None", "True", "and", "assert", "def", "del", "elif", "except", "global", "lambda", "nonlocal",
        "not", "or", "pass", "raise", "match"
    ]
    private static let go = ["chan", "go", "goto", "map", "range", "select"]
}

/// The ASCII bytes the tokenizer looks for.
enum CloneBytes {
    static let newline = UInt8(ascii: "\n"), backslash = UInt8(ascii: "\\"), space = UInt8(ascii: " ")
    static let dot = UInt8(ascii: "."), underscore = UInt8(ascii: "_"), dollar = UInt8(ascii: "$")
    static let hash = UInt8(ascii: "#"), openBracket = UInt8(ascii: "[")
    static let slash = UInt8(ascii: "/"), quote = UInt8(ascii: "\""), apostrophe = UInt8(ascii: "'")
    static let backtick = UInt8(ascii: "`")
    static let tab = UInt8(ascii: "\t"), angle = UInt8(ascii: "<"), carriageReturn = UInt8(ascii: "\r")
    static let openBrace = UInt8(ascii: "{"), closeBrace = UInt8(ascii: "}")
    static let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
    static let lowercaseLetters = UInt8(ascii: "a")...UInt8(ascii: "z")
    /// ORing an ASCII letter with this lowercases it.
    static let caseBit = UInt8(ascii: "a") - UInt8(ascii: "A")
    static let firstNonASCII = UInt8(ascii: "\u{7F}") + 1
}
