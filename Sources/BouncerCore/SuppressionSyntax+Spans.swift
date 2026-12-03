import Foundation

/// One suppression directive's effect: the rules it silences on a span of lines.
struct SuppressionSpan: Sendable {
    /// The rules it silences.
    let rules: Set<String>
    /// The 1-indexed lines it covers.
    let lines: ClosedRange<Int>
}

/// One match of another tool's directive.
private struct ForeignDirective {
    /// The 1-indexed line it's on.
    let line: Int
    /// The tool's checks it names, or `nil` when the pattern has no `rule` group, meaning every mapped check.
    let checks: [String]?
    /// The scope it gives, or `nil` when the pattern has no `scope` group or it's empty.
    let scope: String?
}

/// What a directive's scope is worked out against: the file and the directives that switch checks back on.
private struct ScopeContext {
    /// The file's lines.
    let lines: [Substring]
    /// The `enable` directives, in file order.
    let enables: [ForeignDirective]

    /// The file's last line, at least 1.
    var lastLine: Int {
        max(1, lines.count)
    }

    /// Finds the first line after one that isn't blank.
    ///
    /// - Parameter line: The 1-indexed line to start after.
    /// - Returns: The line, or `nil` when none follows.
    func nextNonBlankLine(after line: Int) -> Int? {
        (line + 1..<(lines.count + 1)).first { !lines[$0 - 1].allSatisfy(\.isWhitespace) }
    }
}

extension SuppressionSyntax {
    /// The named group holding the checks a directive names.
    private static let ruleGroup = "rule"
    /// The named group holding a directive's scope.
    private static let scopeGroup = "scope"
    /// The scope that runs to the matching `enable`.
    private static let untilEnabled = "all"
    /// The characters between check names in a `rule` group.
    private static let nameSeparators = CharacterSet(charactersIn: ",").union(.whitespaces)

    /// Lists the spans this syntax's directives cover in a file.
    ///
    /// - Parameter file: The file.
    /// - Returns: The spans, in the order of the directives.
    func spans(in file: SourceFile) -> [SuppressionSpan] {
        let disables = Self.directives(matching: pattern, in: file.contents)
        guard !disables.isEmpty else { return [] }
        let enables = enable.map { Self.directives(matching: $0, in: file.contents) } ?? []
        let context = ScopeContext(lines: file.lines, enables: enables)
        return disables.flatMap { spans(for: $0, context) }
    }

    /// Finds every match of a directive pattern in a file.
    ///
    /// - Parameters:
    ///   - pattern: The regular expression.
    ///   - contents: The file's text.
    /// - Returns: The directives, in file order; none when the pattern doesn't compile.
    private static func directives(matching pattern: String, in contents: String) -> [ForeignDirective] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let text = contents as NSString
        let matches = regex.matches(in: contents, range: NSRange(location: 0, length: text.length))
        guard !matches.isEmpty else { return [] }
        let offsets = LineOffsets(contents)
        return matches.map { match in
            directive(from: match, text: text, pattern: pattern, line: offsets.line(at: match.range.location))
        }
    }

    /// Reads one directive from a match.
    ///
    /// - Parameters:
    ///   - match: The match.
    ///   - text: The text matched.
    ///   - pattern: The pattern, to know which named groups it has.
    ///   - line: The 1-indexed line the match starts on.
    /// - Returns: The directive.
    private static func directive(
        from match: NSTextCheckingResult, text: NSString, pattern: String, line: Int
    ) -> ForeignDirective {
        let checks = captured(ruleGroup, in: match, text: text, pattern: pattern).map(checkNames)
        let scope = captured(scopeGroup, in: match, text: text, pattern: pattern).flatMap { $0.isEmpty ? nil : $0 }
        return ForeignDirective(line: line, checks: checks, scope: scope)
    }

    /// Reads a named group's text from a match.
    ///
    /// - Parameters:
    ///   - name: The group's name.
    ///   - match: The match.
    ///   - text: The text matched.
    ///   - pattern: The pattern, to check the group exists before asking for it.
    /// - Returns: The group's text, empty when it didn't take part, or `nil` when the pattern has no such group.
    private static func captured(
        _ name: String, in match: NSTextCheckingResult, text: NSString, pattern: String
    ) -> String? {
        guard pattern.contains("(?<\(name)>") else { return nil }
        let range = match.range(withName: name)
        return range.location == NSNotFound ? "" : text.substring(with: range)
    }

    /// Splits a `rule` group's text into check names.
    ///
    /// - Parameter text: The group's text, such as `E501,W291`.
    /// - Returns: The names.
    private static func checkNames(_ text: String) -> [String] {
        text.components(separatedBy: nameSeparators).filter { !$0.isEmpty }
    }

    /// Works out the spans one directive covers.
    ///
    /// - Parameters:
    ///   - directive: The directive.
    ///   - context: The file and its `enable` directives.
    /// - Returns: Its spans; none when it names no mapped check.
    private func spans(for directive: ForeignDirective, _ context: ScopeContext) -> [SuppressionSpan] {
        let checks = directive.checks ?? Array(rules.keys)
        let scope = directive.scope ?? self.scope ?? "line"
        if scope == Self.untilEnabled {
            return checks.compactMap { spanUntilEnabled(check: $0, from: directive.line, context) }
        }
        let ids = Set(checks.flatMap { rules[$0]?.ids ?? [] })
        guard !ids.isEmpty, let lines = Self.lines(scope, from: directive.line, context) else { return [] }
        return [SuppressionSpan(rules: ids, lines: lines)]
    }

    /// Works out the lines a scope other than `all` covers.
    ///
    /// - Parameters:
    ///   - scope: `line`, `next-line`, `file`, or a number of lines after the comment's.
    ///   - line: The comment's 1-indexed line.
    ///   - context: The file.
    /// - Returns: The lines, or `nil` for a negative count or no next line; an unknown scope means `line`.
    private static func lines(_ scope: String, from line: Int, _ context: ScopeContext) -> ClosedRange<Int>? {
        if let count = Int(scope) { return count < 0 ? nil : line...(line + count) }
        switch scope {
        case "next-line": return context.nextNonBlankLine(after: line).map { $0...$0 }
        case "file": return 1...context.lastLine
        default: return line...line
        }
    }

    /// Covers the lines from a directive to the first later `enable` naming its check, or to the end of the file.
    ///
    /// - Parameters:
    ///   - check: The tool's check name.
    ///   - line: The directive's 1-indexed line.
    ///   - context: The file and its `enable` directives.
    /// - Returns: The span, or `nil` when the check isn't mapped.
    private func spanUntilEnabled(check: String, from line: Int, _ context: ScopeContext) -> SuppressionSpan? {
        guard let ids = rules[check]?.ids, !ids.isEmpty else { return nil }
        let enabled = context.enables.first { $0.line > line && ($0.checks?.contains(check) ?? true) }
        let end = enabled.map { $0.line - 1 } ?? context.lastLine
        return SuppressionSpan(rules: Set(ids), lines: line...max(line, end))
    }
}

/// Where each line of a text starts, in UTF-16 units as `NSRegularExpression` reports offsets, to turn a match's
/// offset into its line.
private struct LineOffsets {
    /// The line break, as a UTF-16 unit.
    private static let newline = UInt16(UInt8(ascii: "\n"))
    /// Each line's first offset, in order.
    private let starts: [Int]

    /// Indexes a text's lines.
    ///
    /// - Parameter text: The text.
    init(_ text: String) {
        var starts = [0]
        for (offset, unit) in text.utf16.enumerated() where unit == Self.newline { starts.append(offset + 1) }
        self.starts = starts
    }

    /// Finds the line holding an offset.
    ///
    /// - Parameter offset: The UTF-16 offset.
    /// - Returns: Its 1-indexed line.
    func line(at offset: Int) -> Int {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
