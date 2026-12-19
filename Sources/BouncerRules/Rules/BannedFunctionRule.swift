import Foundation
import BouncerCore

/// Flags a call to a function the project bans, such as `gets` or a raw allocator a codebase wraps, naming the
/// replacement when the configuration gives one.
///
/// Opt-in, and does nothing until `functions` lists the banned names: an object mapping each name to its
/// replacement (empty for none), or a plain list of names. It reads each line's code with its strings and comments
/// blanked, so it needs no parse tree and works in every language. A name counts as called when it's followed by
/// `(` as a whole identifier, not as a member (`.name(`, `->name(`, `::name(`), and not where it's declared or
/// defined: after a return type or a keyword such as `def`, `function`, or `func`, or at the start of a line that
/// goes on to open the function's body. With `languages`, only files in those languages are checked. With
/// `allowInMacros` (false), a call in a `#define`, backslash-continued lines included, isn't flagged, for a project
/// whose macros wrap the functions it bans, as `#define DEBUGASSERT(x) assert(x)` does.
public struct BannedFunctionRule: Rule {
    public static let ruleID = "banned-function"
    public let id = BannedFunctionRule.ruleID

    /// Flags every call to a banned function, in files `.bouncer` enables it for.
    ///
    /// - Parameters:
    ///   - file: The file to scan.
    ///   - context: Repo-wide state, including this rule's `functions`, `languages`, and `allowInMacros`
    ///     parameters.
    /// - Returns: One finding per banned call, in line order.
    public func evaluate(file: SourceFile, context: AnalysisContext) -> [Finding] {
        guard let settings = SourceText.optInSettings(id, context), Self.checks(file.language, settings.parameters),
              let banned = BannedCalls(functions: settings.parameters.stringMap("functions", default: [:])) else {
            return []
        }
        let code = MaskedCodeLines(file: file, profile: LanguageProfiles.profile(for: file.language))
        let macros = settings.parameters.bool("allowInMacros", default: false) ? Self.macroLines(in: file) : []
        return code.lines.indices.filter { !macros.contains($0) }.flatMap { index in
            banned.messages(calledOn: index, in: code).map { SourceText.finding(id, settings, file, index, $0) }
        }
    }

    /// Finds the lines of a file's `#define`s: each directive's line and the lines a trailing backslash continues
    /// it onto.
    ///
    /// - Parameter file: The file.
    /// - Returns: The lines' 0-based indexes.
    private static func macroLines(in file: SourceFile) -> Set<Int> {
        var lines = Set<Int>(), continues = false
        for (index, line) in file.lines.enumerated() {
            if continues || TextMatching.matches(macroDefinition, line) { lines.insert(index) }
            continues = lines.contains(index) && line.trimmingCharacters(in: .whitespaces).hasSuffix("\\")
        }
        return lines
    }

    /// A line that starts a macro definition.
    private static let macroDefinition = TextMatching.regex(#"^\s*#\s*define\b"#)

    /// Reports whether the rule reads a file in a language: a programming language, listed in `languages` if set.
    ///
    /// - Parameters:
    ///   - language: The file's language.
    ///   - parameters: The rule's parameters.
    /// - Returns: Whether to check the file.
    private static func checks(_ language: Language, _ parameters: RuleParameters) -> Bool {
        let names = parameters.stringList("languages", default: [])
        let listed = names.isEmpty || names.contains { Self.language(named: $0) == language }
        return SourceText.isProgram(language) && listed
    }

    /// The languages `languages` can name by their usual names; anything else is read as a file extension.
    private static let languageNames: [String: Language] = [
        "swift": .swift, "python": .python, "zsh": .zsh, "bash": .bash, "powershell": .powershell,
        "typescript": .typescript, "javascript": .javascript, "cpp": .cpp, "c++": .cpp, "java": .java, "go": .go,
        "sql": .sql, "c": .c, "objc": .objc, "objective-c": .objc, "rust": .rust, "php": .php, "groovy": .groovy
    ]

    /// Reads one entry of `languages`.
    ///
    /// - Parameter name: A language name, such as `"python"`, or a file extension, such as `"py"`.
    /// - Returns: The language it names.
    private static func language(named name: String) -> Language {
        languageNames[name.lowercased()] ?? Language.from(fileExtension: name)
    }
}

/// The banned functions and their replacements, with the pattern that finds a call to any of them.
struct BannedCalls {
    private let functions: [String: String]
    private let pattern: NSRegularExpression?

    /// Prepares the banned names.
    ///
    /// - Parameter functions: Each banned name mapped to its replacement, or to an empty string for none.
    /// - Returns: `nil` when nothing is banned.
    init?(functions: [String: String]) {
        let names = functions.keys.filter { !$0.isEmpty }.sorted().map(NSRegularExpression.escapedPattern(for:))
        guard !names.isEmpty else { return nil }
        self.functions = functions
        pattern = TextMatching.regex(#"(?<![\w$@])("# + names.joined(separator: "|") + #")\s*\("#)
    }

    /// Describes each banned call on a line.
    ///
    /// - Parameters:
    ///   - index: The line's 0-based index.
    ///   - code: The file's masked code lines.
    /// - Returns: One message per banned call on the line, in order.
    func messages(calledOn index: Int, in code: MaskedCodeLines) -> [String] {
        guard let line = code.lines[index], let pattern else { return [] }
        let matches = pattern.matches(in: line, range: NSRange(line.startIndex..., in: line))
        return matches.compactMap { calledName($0, in: line, at: index, code: code).map(message) }
    }

    /// Reads one match as a call, if it is one.
    ///
    /// - Parameters:
    ///   - match: The pattern's match: the name, then `(`.
    ///   - line: The line's masked code.
    ///   - index: The line's 0-based index.
    ///   - code: The file's masked code lines.
    /// - Returns: The banned name, or `nil` when the match is a member, declaration, or definition.
    private func calledName(_ match: NSTextCheckingResult, in line: String, at index: Int,
                            code: MaskedCodeLines) -> String? {
        guard let name = Range(match.range(at: 1), in: line), let whole = Range(match.range, in: line) else {
            return nil
        }
        let arguments = line[whole.upperBound...]
        let site = CallSite(code: code, index: index, prefix: line[..<name.lowerBound], arguments: arguments)
        return site.isCall ? String(line[name]) : nil
    }

    /// Describes a banned call, naming the replacement when there is one.
    ///
    /// - Parameter name: The banned function.
    /// - Returns: The finding's message.
    func message(_ name: String) -> String {
        let replacement = (functions[name] ?? "").trimmingCharacters(in: .whitespaces)
        guard !replacement.isEmpty else { return "`\(name)` is banned in this project." }
        let ending = replacement.last.map { ".!?".contains($0) } == true ? "" : "."
        return "`\(name)` is banned in this project: \(replacement)\(ending)"
    }
}
