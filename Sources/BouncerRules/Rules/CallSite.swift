import Foundation
import BouncerCore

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
            depth += MaskedCodeLines.depthChange(of: character, opening: "(", closing: ")")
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
