import Foundation
import BouncerCore

/// Fixes for the C style rules whose fix can't change what the code means: dropping the parentheses around a whole
/// returned value, and adding them around `sizeof`'s operand.
///
/// The spacing rules have no fixer: the space they want depends on parameters a finding doesn't carry.
enum CStyleFixes {
    /// The fixers, keyed by rule ID.
    static let fixers: [String: QuickFixes.Fixer] = [
        "c-parenthesized-return": parenthesizedReturn,
        "c-sizeof-parens": sizeofParens
    ]

    /// The `sizeof` keyword.
    private static let sizeofKeyword = "sizeof"
    /// A line's `return` followed by `(`, after its indentation.
    private static let returnOpening = TextPattern(#"^\s*return\s*\("#)
    /// `sizeof` and a space, then a name, or a name behind `*`s, that no postfix operator (`.`, `->`, `[`, `(`, `++`,
    /// `--`) follows, since those bind tighter than `sizeof`.
    private static let bareSizeof = TextPattern(
        #"\bsizeof\s+\**[A-Za-z_][A-Za-z0-9_]*(?![A-Za-z0-9_])(?!\s*(?:\.|->|\[|\(|\+\+|--))"#
    )

    /// Turns `return (value);` into `return value;`.
    ///
    /// - Parameter site: The finding's site.
    /// - Returns: The edit, or `nil` unless the line is in a `.c` file (a C++ `decltype(auto)` function returns a
    ///   reference for `return (x);`), has no block comment, and is one `return` whose parentheses close just before
    ///   its `;`.
    @Sendable static func parenthesizedReturn(_ site: FixSite) -> QuickFix? {
        guard site.finding.filePath.pathExtension == "c", let code = site.code, !code.masked.contains("/*"),
              let opening = code.ranges(of: returnOpening).first,
              let close = code.closingBracket(of: opening.upperBound - 1),
              code.code((close + 1)..<code.original.count).trimmingCharacters(in: .whitespaces) == ";"
        else { return nil }
        let value = code.text(opening.upperBound..<close).trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        let indent = code.text(opening).prefix(while: \.isWhitespace).count
        return site.replacingLine(with: code.replacing(indent..<(close + 1), with: "return " + value))
    }

    /// Turns `sizeof name` or `sizeof *name` into `sizeof(name)` or `sizeof(*name)`.
    ///
    /// - Parameter site: The finding's site.
    /// - Returns: The edit, or `nil` unless the line is C or C++ with one `sizeof`, applied to a plain name.
    @Sendable static func sizeofParens(_ site: FixSite) -> QuickFix? {
        guard [.c, .cpp].contains(site.language), let code = site.code,
              code.masked.range(of: sizeofKeyword) == code.masked.range(of: sizeofKeyword, options: .backwards),
              let match = code.ranges(of: bareSizeof).first else { return nil }
        let operand = code.text(match).dropFirst(sizeofKeyword.count).trimmingCharacters(in: .whitespaces)
        return site.replacingLine(with: code.replacing(match, with: sizeofKeyword + "(" + operand + ")"))
    }
}
