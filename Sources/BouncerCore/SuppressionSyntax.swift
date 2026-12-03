import Foundation

/// Another tool's suppression comments, which `.bouncer`'s `suppressionComments` asks Bouncer to honour as its own,
/// so a repository that already silences a check inline, such as curl's `/* !checksrc! disable BANNEDFUNC 1 */`,
/// `// NOLINT(check)`, or `# noqa: E501`, needn't say it twice.
///
/// `pattern` is a regular expression matching one directive. Its `rule` named group holds the tool's check names
/// (several, separated by commas or spaces, are fine); without one, the directive covers every check in `rules`.
/// Its `scope` named group, or else the `scope` setting, says which lines the directive covers:
/// - `line` (the default): the line the comment is on.
/// - `next-line`: the next line that isn't blank.
/// - a number, `n`: the comment's line and the `n` lines after it.
/// - `all`: from the comment to the next match of `enable` naming the check, or the end of the file.
/// - `file`: the whole file.
///
/// `rules` maps each of the tool's check names to the Bouncer rule ID, or list of IDs, it stands for; a check it
/// doesn't map is ignored.
public struct SuppressionSyntax: Codable, Sendable, Equatable {
    /// The regular expression matching a directive, with optional `rule` and `scope` named groups.
    public var pattern: String
    /// The regular expression matching a directive that switches a check back on, ending an `all` scope, with an
    /// optional `rule` named group; `nil` when the tool has none.
    public var enable: String?
    /// The scope of a directive whose `scope` group is missing or empty; `nil` means `line`.
    public var scope: String?
    /// The tool's check names, mapped to the Bouncer rule IDs each stands for.
    public var rules: [String: RuleIDList]

    /// Describes another tool's suppression comments.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression matching a directive.
    ///   - enable: The regular expression matching a directive that switches a check back on, if any.
    ///   - scope: The scope of a directive without a `scope` group.
    ///   - rules: The tool's check names, mapped to Bouncer rule IDs.
    public init(pattern: String, enable: String? = nil, scope: String? = nil, rules: [String: RuleIDList]) {
        (self.pattern, self.enable, self.scope, self.rules) = (pattern, enable, scope, rules)
    }

    /// Whether `pattern`, and `enable` if set, compile as regular expressions.
    public var isValid: Bool {
        [pattern, enable].compactMap { $0 }.allSatisfy { (try? NSRegularExpression(pattern: $0)) != nil }
    }
}

/// One or more Bouncer rule IDs, written in `.bouncer` as a string or an array of strings.
public struct RuleIDList: Codable, Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByArrayLiteral {
    /// The rule IDs.
    public let ids: [String]

    /// Lists rule IDs.
    ///
    /// - Parameter ids: The rule IDs.
    public init(_ ids: [String]) {
        self.ids = ids
    }

    /// Names one rule ID.
    ///
    /// - Parameter value: The rule ID.
    public init(stringLiteral value: String) {
        ids = [value]
    }

    /// Lists rule IDs.
    ///
    /// - Parameter elements: The rule IDs.
    public init(arrayLiteral elements: String...) {
        ids = elements
    }

    /// Reads a rule ID or an array of them.
    ///
    /// - Parameter decoder: The decoder.
    /// - Throws: If the value is neither a string nor an array of strings.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let id = try? container.decode(String.self) {
            ids = [id]
        } else {
            ids = try container.decode([String].self)
        }
    }

    /// Writes the rule IDs as an array.
    ///
    /// - Parameter encoder: The encoder.
    /// - Throws: If encoding fails.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(ids)
    }
}

extension AnalysisEngine {
    /// This engine, also honouring other tools' suppression comments.
    ///
    /// - Parameter syntaxes: The other tools' comment syntaxes, from `.bouncer`'s `suppressionComments`.
    /// - Returns: The engine, with `suppressionSyntaxes` set.
    public func honouring(_ syntaxes: [SuppressionSyntax]) -> AnalysisEngine {
        var engine = self
        engine.suppressionSyntaxes = syntaxes
        return engine
    }
}
