import Foundation

/// Matches a relative path against a shell-style glob pattern.
public enum GlobMatcher {
    /// Reports whether a path matches a glob pattern.
    ///
    /// - Parameters:
    ///   - path: A path relative to some root, using `/` separators.
    ///   - pattern: A glob pattern, where `*` matches any run of characters except `/`,
    ///     `**` also matches across `/`, and `?` matches one character.
    /// - Returns: Whether the path matches the pattern.
    public static func matches(path: String, pattern: String) -> Bool {
        guard let regex = compiled.regex(for: pattern) else { return false }
        return regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil
    }

    /// Each pattern's regex, compiled once: rules and settings match the same few patterns against every file.
    private static let compiled = CompiledGlobs()

    /// Compiles glob patterns on first use and keeps them, safe to use from several threads.
    private final class CompiledGlobs: @unchecked Sendable { // bouncer:disable-line swift-unchecked-sendable -- NSLock
        private let lock = NSLock()
        private var regexes: [String: NSRegularExpression?] = [:]

        /// Returns a pattern's regex, compiling it the first time.
        ///
        /// - Parameter pattern: The glob pattern.
        /// - Returns: The anchored regex, or `nil` if the pattern doesn't translate into a valid one.
        func regex(for pattern: String) -> NSRegularExpression? {
            lock.withLock {
                if let known = regexes[pattern] { return known }
                let regex = try? NSRegularExpression(pattern: GlobMatcher.regexPattern(from: pattern))
                regexes[pattern] = .some(regex)
                return regex
            }
        }
    }

    /// Translates a glob pattern into an anchored regular expression.
    ///
    /// - Parameter pattern: The glob pattern to translate.
    /// - Returns: An equivalent, fully-anchored regex pattern.
    fileprivate static func regexPattern(from pattern: String) -> String {
        var result = "^"
        var chars = Array(pattern)
        var index = 0
        while index < chars.count {
            index = appendToken(chars: &chars, at: index, into: &result)
        }
        return result + "$"
    }

    /// Translates one glob token starting at `index` and appends its regex equivalent.
    ///
    /// - Parameters:
    ///   - chars: The pattern's characters.
    ///   - index: The position to translate from.
    ///   - result: The regex built so far, appended to.
    /// - Returns: The index to resume translation from.
    private static func appendToken(chars: inout [Character], at index: Int, into result: inout String) -> Int {
        guard chars[index] == "*", index + 1 < chars.count, chars[index + 1] == "*" else {
            result += regexFragment(for: chars[index])
            return index + 1
        }
        let spansADirectory = index + 2 < chars.count && chars[index + 2] == "/"
        result += spansADirectory ? "(?:.*/)?" : ".*"
        return spansADirectory ? index + 3 : index + 2
    }

    /// Translates a single glob character into its regex fragment.
    ///
    /// - Parameter character: The glob character to translate.
    /// - Returns: The equivalent regex fragment.
    private static func regexFragment(for character: Character) -> String {
        switch character {
        case "*": return "[^/]*"
        case "?": return "[^/]"
        case ".": return "\\."
        default: return String(character)
        }
    }
}
