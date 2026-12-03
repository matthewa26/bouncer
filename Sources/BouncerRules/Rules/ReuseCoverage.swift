import Foundation
import BouncerCore

/// The files a REUSE-compliant repository licenses outside their own headers: those an `[[annotations]]` table in
/// `REUSE.toml`, or a `Files:` stanza in the older `.reuse/dep5`, gives an SPDX license. Only the files at the
/// repository root are read.
struct ReuseCoverage {
    /// Globs, relative to the repository root, of the files those annotations license.
    let globs: [String]

    /// Reads a repository's REUSE annotations.
    ///
    /// - Parameter repoRoot: The repository root.
    init(repoRoot: URL) {
        let toml = try? String(contentsOf: repoRoot.appendingPathComponent("REUSE.toml"), encoding: .utf8)
        let dep5 = try? String(contentsOf: repoRoot.appendingPathComponent(".reuse/dep5"), encoding: .utf8)
        globs = (toml.map(ReuseToml.licensedGlobs) ?? []) + (dep5.map(ReuseDep5.licensedGlobs) ?? [])
    }

    /// Reports whether the annotations license a file.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: Whether one of their globs matches it.
    func covers(_ path: String) -> Bool {
        globs.contains { GlobMatcher.matches(path: path, pattern: $0) }
    }
}

/// Reads the parts of `REUSE.toml` that license files: each `[[annotations]]` table's `path` globs, kept when the
/// table sets `SPDX-License-Identifier`.
enum ReuseToml {
    /// One `[[annotations]]` table.
    struct Annotation {
        /// The table's `path` globs.
        var paths: [String] = []
        /// Whether it sets `SPDX-License-Identifier`.
        var isLicensed = false
    }

    private static let quoted = TextMatching.regex(#""((?:[^"\\]|\\.)*)"|'([^']*)'"#)

    /// Lists the globs of the files the annotations license.
    ///
    /// - Parameter text: `REUSE.toml`'s contents.
    /// - Returns: The globs, in the order written.
    static func licensedGlobs(in text: String) -> [String] {
        tables(in: text).map(annotation).filter(\.isLicensed).flatMap(\.paths)
    }

    /// Splits the file into its `[[annotations]]` tables, each as its key-value lines, a multi-line array joined.
    ///
    /// - Parameter text: The file's contents.
    /// - Returns: Each annotations table's lines.
    private static func tables(in text: String) -> [[String]] {
        var tables: [[String]] = [], current: [String]?
        for line in logicalLines(of: text) {
            guard line.hasPrefix("[") else { current?.append(line); continue }
            if let current { tables.append(current) }
            current = line.replacingOccurrences(of: " ", with: "") == "[[annotations]]" ? [] : nil
        }
        return tables + (current.map { [$0] } ?? [])
    }

    /// Reads one table's `path` globs and whether it sets a license.
    ///
    /// - Parameter lines: The table's key-value lines.
    /// - Returns: The annotation.
    private static func annotation(_ lines: [String]) -> Annotation {
        lines.reduce(into: Annotation()) { annotation, line in
            let parts = line.split(separator: "=", maxSplits: 1)
            let key = parts.first.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'")) } ?? ""
            if key == "SPDX-License-Identifier" { annotation.isLicensed = true }
            guard key == "path", parts.count > 1 else { return }
            annotation.paths += TextMatching.captures(quoted, parts[1]).map { $0[1].isEmpty ? $0[2] : $0[1] }
        }
    }

    /// Joins the file's lines into logical lines: comments and blank lines dropped, and an array's lines joined
    /// until its brackets close.
    ///
    /// - Parameter text: The file's contents.
    /// - Returns: The logical lines, trimmed.
    private static func logicalLines(of text: String) -> [String] {
        var lines: [String] = [], open = 0
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            if open > 0, let last = lines.popLast() { lines.append(last + " " + line) } else { lines.append(line) }
            open += arrayDepthChange(of: line)
        }
        return lines
    }

    /// Counts the array brackets a line opens, less those it closes, outside strings.
    ///
    /// - Parameter line: The line.
    /// - Returns: The balance.
    private static func arrayDepthChange(of line: String) -> Int {
        SourceText.blankingStrings(line).reduce(0) { balance, character in
            balance + MaskedCodeLines.depthChange(of: character, opening: "[", closing: "]")
        }
    }
}

/// Reads the parts of a `.reuse/dep5` (Debian copyright format) file that license files: the `Files:` patterns of
/// each stanza that has a `License:` field.
enum ReuseDep5 {
    /// Lists the globs of the files the stanzas license, translated to `GlobMatcher` syntax: dep5's `*` matches
    /// across directories.
    ///
    /// - Parameter text: The file's contents.
    /// - Returns: The globs, in the order written.
    static func licensedGlobs(in text: String) -> [String] {
        stanzas(in: text).map(fields).filter { $0["License"] != nil }.flatMap { fields in
            (fields["Files"] ?? "").split(whereSeparator: \.isWhitespace).map(glob)
        }
    }

    /// Splits the file into stanzas at its blank lines.
    ///
    /// - Parameter text: The file's contents.
    /// - Returns: Each stanza's lines.
    private static func stanzas(in text: String) -> [[String]] {
        text.components(separatedBy: .newlines)
            .split { $0.allSatisfy(\.isWhitespace) }
            .map(Array.init)
    }

    /// Reads a stanza's fields, joining each field's continuation lines (those starting with whitespace).
    ///
    /// - Parameter stanza: The stanza's lines.
    /// - Returns: Each field's value, keyed by name.
    private static func fields(_ stanza: [String]) -> [String: String] {
        var fields: [String: String] = [:], key: String?
        for line in stanza {
            let value = line.trimmingCharacters(in: .whitespaces)
            if line.first?.isWhitespace == true, let key { fields[key, default: ""] += " " + value; continue }
            let parts = value.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            key = parts.first
            if let key { fields[key] = parts.count > 1 ? parts[1] : "" }
        }
        return fields
    }

    /// Translates one dep5 pattern into a `GlobMatcher` glob.
    ///
    /// - Parameter pattern: The pattern, where `*` matches any characters, `/` included.
    /// - Returns: The equivalent glob.
    private static func glob(_ pattern: Substring) -> String {
        let relative = pattern.hasPrefix("./") ? pattern.dropFirst(2) : pattern
        return relative.replacingOccurrences(of: "*", with: "**")
    }
}
