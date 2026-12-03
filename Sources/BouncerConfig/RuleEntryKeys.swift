import Foundation

/// Finds keys in `.bouncer` rule entries, and in their `overrides`, that Bouncer doesn't read, such as `parameters`
/// for `params` or a typo like `severty`. Decoding ignores them, so the rule would quietly run with its defaults;
/// these warnings say so instead, without making the file fail to load.
public enum RuleEntryKeys {
    /// The keys a rule entry may set.
    static let entryKeys = ["enabled", "severity", "params", "include", "exclude", "overrides"]
    /// The keys one of a rule entry's `overrides` may set.
    static let overrideKeys = ["paths", "enabled", "severity", "params"]
    /// Keys people plausibly write for a known one that edit distance alone wouldn't suggest.
    private static let aliases = [
        "parameters": "params", "parameter": "params", "param": "params", "options": "params",
        "path": "paths", "files": "paths", "level": "severity", "enable": "enabled", "disabled": "enabled"
    ]
    /// The most edits apart a key may be from a known one for it to be suggested.
    private static let maxSuggestionDistance = 2

    /// Lists a warning for every unknown key in a config file's rule entries and their overrides.
    ///
    /// - Parameters:
    ///   - data: The file's contents.
    ///   - file: The file's path, named in each warning.
    /// - Returns: One `warning:` line per unknown key, by rule ID; none if the file isn't a JSON object.
    public static func warnings(in data: Data, file: String) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rules = root["rules"] as? [String: Any] else { return [] }
        return rules.keys.sorted().flatMap { rule in
            (rules[rule] as? [String: Any]).map { entryWarnings($0, rule: rule, file: file) } ?? []
        }
    }

    /// Lists the warnings for one rule entry and its overrides.
    ///
    /// - Parameters:
    ///   - entry: The entry's JSON object.
    ///   - rule: The rule ID it's keyed under.
    ///   - file: The file's path.
    /// - Returns: The warnings, the entry's own first.
    private static func entryWarnings(_ entry: [String: Any], rule: String, file: String) -> [String] {
        let overrides = (entry["overrides"] as? [Any] ?? []).enumerated().flatMap { index, item in
            unknownKeys(in: item as? [String: Any] ?? [:], known: overrideKeys).map { key in
                warning(file: file, place: "rule \"\(rule)\" override \(index + 1)", key: key, known: overrideKeys)
            }
        }
        let own = unknownKeys(in: entry, known: entryKeys).map { key in
            warning(file: file, place: "rule \"\(rule)\"", key: key, known: entryKeys)
        }
        return own + overrides
    }

    /// Lists an object's keys that aren't among the known ones.
    ///
    /// - Parameters:
    ///   - object: The JSON object.
    ///   - known: The keys Bouncer reads there.
    /// - Returns: The unknown keys, sorted.
    private static func unknownKeys(in object: [String: Any], known: [String]) -> [String] {
        object.keys.filter { !known.contains($0) }.sorted()
    }

    /// Words one warning.
    ///
    /// - Parameters:
    ///   - file: The file's path.
    ///   - place: Where the key is, such as `rule "long-function"`.
    ///   - key: The unknown key.
    ///   - known: The keys Bouncer reads there.
    /// - Returns: The warning line.
    private static func warning(file: String, place: String, key: String, known: [String]) -> String {
        let hint = suggestion(for: key, among: known).map { "; did you mean \"\($0)\"?" } ?? "."
        return "warning: \(file): \(place) has unknown key \"\(key)\", which is ignored\(hint)"
    }

    /// Picks the known key an unknown one was most likely meant to be.
    ///
    /// - Parameters:
    ///   - key: The unknown key.
    ///   - known: The keys Bouncer reads there.
    /// - Returns: An alias's target, or the closest known key within `maxSuggestionDistance` edits, or `nil`.
    static func suggestion(for key: String, among known: [String]) -> String? {
        if let alias = aliases[key.lowercased()], known.contains(alias) { return alias }
        let scored = known.map { (key: $0, distance: editDistance(key.lowercased(), $0)) }
        let best = scored.min { $0.distance < $1.distance }
        return best.flatMap { $0.distance <= maxSuggestionDistance && $0.distance < key.count ? $0.key : nil }
    }

    /// Counts the single-character insertions, deletions, and substitutions that turn one string into another.
    ///
    /// - Parameters:
    ///   - lhs: The first string.
    ///   - rhs: The second string.
    /// - Returns: The Levenshtein distance.
    static func editDistance(_ lhs: String, _ rhs: String) -> Int {
        let right = Array(rhs)
        var row = Array(0...right.count)
        for (index, character) in lhs.enumerated() {
            var next = [index + 1]
            for (column, other) in right.enumerated() {
                next.append(min(row[column + 1] + 1, next[column] + 1, row[column] + (character == other ? 0 : 1)))
            }
            row = next
        }
        return row[right.count]
    }
}

/// Where config warnings go when no one asks for them elsewhere.
public enum ConfigWarnings {
    /// Writes one warning line to standard error.
    ///
    /// - Parameter message: The warning.
    public static func standardError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
