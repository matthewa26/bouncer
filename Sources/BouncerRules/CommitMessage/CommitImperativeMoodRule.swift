import Foundation
import BouncerCore

/// Flags a subject whose description starts with a past-tense, `-ing`, or third-person verb, such as `added`,
/// `fixing`, or `changes`, where the imperative (`add`, `fix`, `change`) reads as a command.
///
/// A heuristic on the description's first word, after any `area:` or `type(scope):` prefix. It flags the forms of
/// common commit verbs, irregular past tenses, and other words ending in `-ed` or `-ing`, and leaves alone anything
/// it isn't sure of; `allow` lists words it should never flag.
public struct CommitImperativeMoodRule: CommitRule {
    public static let ruleID = "commit-imperative-mood"
    public let id = CommitImperativeMoodRule.ruleID

    /// A subject's `area: `, `type(scope): `, or `type!: ` prefix, which the description follows.
    static let prefixPattern = #"^[^\s:]+(?:\([^)]*\))?!?:\s+"#

    /// Creates the rule.
    public init() {}

    /// Flags the subject when its description's first word isn't in the imperative mood.
    ///
    /// - Parameters:
    ///   - message: The parsed commit message.
    ///   - settings: The rule's settings, with its `allow` parameter.
    /// - Returns: One finding for a non-imperative subject.
    public func evaluate(_ message: CommitMessage, settings: RuleSettings) -> [Finding] {
        guard let subject = message.checkedSubject else { return [] }
        let word = Self.firstWord(of: subject.text)
        let allowed = Set(settings.parameters.stringList("allow", default: []).map { $0.lowercased() })
        guard !allowed.contains(word), let mood = ImperativeMood.verdict(on: word) else { return [] }
        return [finding(at: subject, Self.describe(word, imperative: mood.imperative), in: message, settings: settings)]
    }

    /// The first word of a subject's description, lower-cased.
    ///
    /// - Parameter subject: The subject line.
    /// - Returns: The letters of the first word after any prefix, or an empty string.
    static func firstWord(of subject: String) -> String {
        let prefix = subject.range(of: prefixPattern, options: .regularExpression)
        let description = subject[(prefix?.upperBound ?? subject.startIndex)...]
        return String(description.prefix { $0.isLetter }).lowercased()
    }

    /// Describes a non-imperative first word.
    ///
    /// - Parameters:
    ///   - word: The word.
    ///   - imperative: Its imperative form, when known.
    /// - Returns: The finding's message.
    static func describe(_ word: String, imperative: String?) -> String {
        let fix = imperative.map { ": \"\($0)\"" } ?? ", as a command such as \"fix …\" or \"add …\""
        return "Subject starts with \"\(word)\"; use the imperative mood\(fix)."
    }
}

/// The word lists and suffix rules `commit-imperative-mood` judges a word with.
enum ImperativeMood {
    /// A word judged not to be imperative, with its imperative form when the rule knows it.
    struct Verdict: Equatable {
        /// The imperative form, such as `add` for `added`, or `nil` when only a suffix rule matched.
        let imperative: String?
    }

    /// The shortest word the generic `-ed` rule judges, so `bed` and `red` are left alone.
    static let minimumEdWordLength = 5

    /// The shortest word the generic `-ing` rule judges, so `ring` and `bring` are left alone.
    static let minimumIngWordLength = 6

    /// Judges a word.
    ///
    /// - Parameter word: A lower-cased word.
    /// - Returns: A verdict when the word isn't imperative, or `nil` when it is or the rule can't tell.
    static func verdict(on word: String) -> Verdict? {
        if let imperative = irregularPast[word] { return Verdict(imperative: imperative) }
        if let stem = stems(of: word).first(where: verbs.contains) { return Verdict(imperative: stem) }
        return hasGenericSuffix(word) ? Verdict(imperative: nil) : nil
    }

    /// Whether a word ends in `-ed` or `-ing` and isn't a known exception, such as `embed`, `speed`, or `string`.
    ///
    /// - Parameter word: A lower-cased word.
    /// - Returns: `true` when the suffix rules say it's a past tense or a gerund.
    static func hasGenericSuffix(_ word: String) -> Bool {
        if verbs.contains(word) || exceptions.contains(word) { return false }
        let pastTense = word.count >= minimumEdWordLength && word.hasSuffix("ed") && !word.hasSuffix("eed")
        return pastTense || (word.count >= minimumIngWordLength && word.hasSuffix("ing"))
    }

    /// The imperative forms a word could be an inflection of: `fixes` → `fix`, `applied` → `apply`,
    /// `making` → `make`, `stopped` → `stop`.
    ///
    /// - Parameter word: A lower-cased word.
    /// - Returns: The candidate stems, most likely first; none for a word with no inflection suffix.
    static func stems(of word: String) -> [String] {
        suffixRewrites.compactMap { suffix, replacement in
            guard word.hasSuffix(suffix), word.count > suffix.count else { return nil }
            return String(word.dropLast(suffix.count)) + replacement
        } + doubledConsonantStems(of: word)
    }

    /// The stem of a word that doubled its last consonant before `-ed` or `-ing`, such as `stopped` or `running`.
    ///
    /// - Parameter word: A lower-cased word.
    /// - Returns: The stem, or none when the word doesn't end that way.
    static func doubledConsonantStems(of word: String) -> [String] {
        ["ed", "ing"].compactMap { suffix -> String? in
            guard word.hasSuffix(suffix) else { return nil }
            let stem = word.dropLast(suffix.count)
            return stem.count > 2 && stem.last == stem.dropLast().last ? String(stem.dropLast()) : nil
        }
    }

    /// Inflection suffixes and what replaces them to give the imperative, tried in order.
    static let suffixRewrites: [(String, String)] = [
        ("ies", "y"), ("ied", "y"), ("es", ""), ("s", ""), ("ed", ""), ("ed", "e"), ("ing", ""), ("ing", "e")
    ]

    /// Common commit verbs, in the imperative. Their `-s`, `-ed`, and `-ing` forms are flagged.
    static let verbs: Set<String> = [
        "add", "adjust", "allow", "apply", "avoid", "bump", "change", "check", "clarify", "clean", "convert",
        "correct", "create", "define", "delete", "deprecate", "describe", "detect", "disable", "document", "drop",
        "enable", "ensure", "expose", "extend", "extract", "fix", "handle", "implement", "improve", "include",
        "increase", "inline", "introduce", "limit", "mention", "merge", "migrate", "move", "optimize", "parse",
        "pass", "polish", "prefer", "prevent", "provide", "reduce", "refactor", "reject", "remove", "rename",
        "reorder", "replace", "require", "restore", "return", "revert", "rework", "rewrite", "simplify", "skip",
        "sort", "support", "switch", "test", "tidy", "tweak", "unify", "update", "upgrade", "use", "validate",
        "verify", "warn", "wrap"
    ]

    /// Irregular past tenses and participles of verbs commits start with, and their imperatives.
    static let irregularPast: [String: String] = [
        "began": "begin", "broke": "break", "brought": "bring", "built": "build", "chose": "choose",
        "did": "do", "done": "do", "drew": "draw", "found": "find", "gave": "give", "got": "get", "had": "have",
        "held": "hold", "kept": "keep", "left": "leave", "made": "make", "ran": "run", "rebuilt": "rebuild",
        "rewrote": "rewrite", "sent": "send", "shown": "show", "taught": "teach", "took": "take", "undid": "undo",
        "went": "go", "wrote": "write"
    ]

    /// Words the `-ed` and `-ing` rules would misjudge: imperatives and nouns that happen to end that way.
    static let exceptions: Set<String> = [
        "anything", "ceiling", "during", "embed", "everything", "imbed", "nothing", "offspring", "shred",
        "something", "spring", "string", "thing"
    ]
}
