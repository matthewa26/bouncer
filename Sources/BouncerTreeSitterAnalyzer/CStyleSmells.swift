import Foundation
import SwiftTreeSitter
import BouncerCore

/// C's and C++'s opt-in style rules, for a project with a strict house style. Every one is off until `.bouncer`
/// turns it on, and each reads only the file in front of it, so a per-path setting can scope it to some folders.
///
/// The rules read the parse tree, and the text between nodes where the tree drops what they judge (whitespace and
/// line breaks). A file that falls back to the heuristic analyzer isn't checked, and neither is code the parser
/// misread, such as a declaration behind an unknown macro (`CStyleParseDoubt`).
///
/// - `c-cpp-comment`: a `//` comment in a C file (`CppCommentCheck`).
/// - `c-else-placement`: `} else` on one line, or on two (`ElsePlacementCheck`).
/// - `c-call-paren-spacing`: a space before a call's or a declarator's `(`, and the keyword spacing
///   (`ParenSpacingCheck`).
/// - `c-explicit-null-comparison`: `x == NULL` or `x != NULL` as a condition (`NullComparisonCheck`).
/// - `c-assignment-in-condition`: `=` inside an `if`, `while`, `do`, or `for` condition
///   (`AssignmentInConditionCheck`).
/// - `c-one-statement-per-line`: two statements on a line, or a body on its header's line (`StatementPerLineCheck`).
/// - `c-operator-spacing`: a binary or assignment operator without a space on both sides (`OperatorSpacingCheck`).
/// - `c-cast-spacing`: a space after a cast (`CastSpacingCheck`).
/// - `c-parenthesized-return`: `return (x);` (`ParenthesizedReturnCheck`).
/// - `c-sizeof-parens`: `sizeof x` (`SizeofParensCheck`).
/// - `c-typedef-struct`: `typedef struct … name;` (`TypedefStructCheck`).
/// - `c-os-ifdef`: an `#if` or `#ifdef` on an operating system or compiler macro (`PlatformConditionCheck`).
/// - `c-banned-format-specifier`: a configured conversion, such as `%n`, in a `printf`-family format
///   (`FormatSpecifierCheck`).
enum CStyleSmells {
    /// Lists a file's findings from every C style rule `.bouncer` turns on.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per broken rule, in walk order; none when no style rule is on.
    static func findings(in tree: SmellTree) -> [Finding] {
        let checksByType = byNodeType(checks(for: CStyleSource(tree: tree)))
        guard !checksByType.isEmpty else { return [] }
        var findings: [Finding] = []
        TreeWalk.forEach(tree.root) { node in
            guard let checks = checksByType[node.nodeType ?? ""], isTrusted(node) else { return }
            findings += checks.compactMap { $0.finding(at: node) }
        }
        return findings
    }

    /// Reports whether a node's parse is sound enough to judge (see `CStyleParseDoubt`); a comment or preprocessor
    /// line always is, since the grammar reads one even beside code it can't parse.
    ///
    /// - Parameter node: A node a check reads.
    /// - Returns: Whether the checks may judge it.
    private static func isTrusted(_ node: Node) -> Bool {
        let type = node.nodeType ?? ""
        return type == "comment" || type.hasPrefix("preproc_") || !CStyleParseDoubt.isInDoubt(node)
    }

    /// The check behind each rule.
    private static var checkTypes: [CStyleCheck.Type] {
        [
            CppCommentCheck.self, ElsePlacementCheck.self, ParenSpacingCheck.self, NullComparisonCheck.self,
            AssignmentInConditionCheck.self, StatementPerLineCheck.self, OperatorSpacingCheck.self,
            CastSpacingCheck.self, ParenthesizedReturnCheck.self, SizeofParensCheck.self, TypedefStructCheck.self,
            PlatformConditionCheck.self, FormatSpecifierCheck.self
        ]
    }

    /// Builds the check of each rule that's on.
    ///
    /// - Parameter source: The file.
    /// - Returns: The checks to run.
    private static func checks(for source: CStyleSource) -> [CStyleCheck] {
        checkTypes.compactMap { type in CStyleRule(type.ruleID, source: source).map { type.init(rule: $0) } }
    }

    /// Files each check under the node types it reads.
    ///
    /// - Parameter checks: The checks.
    /// - Returns: The checks for each node type.
    private static func byNodeType(_ checks: [CStyleCheck]) -> [String: [CStyleCheck]] {
        var byType: [String: [CStyleCheck]] = [:]
        for check in checks {
            for type in check.nodeTypes { byType[type, default: []].append(check) }
        }
        return byType
    }
}

/// One C style rule, run on the node types it judges.
protocol CStyleCheck { // bouncer:disable-line parallel-inheritance -- one check per style rule, by design
    /// The rule the check enforces.
    static var ruleID: String { get }

    /// Sets the check up for one file.
    ///
    /// - Parameter rule: The rule, as `.bouncer` configures it, with the file.
    init(rule: CStyleRule)

    /// The node types the check reads.
    var nodeTypes: Set<String> { get }

    /// Judges one node of a type the check reads.
    ///
    /// - Parameter node: The node.
    /// - Returns: Its finding, or `nil` when it follows the style.
    func finding(at node: Node) -> Finding?
}

/// A style rule that `.bouncer` turns on, with its settings and the file it checks, ready to report.
struct CStyleRule {
    /// The rule's ID.
    let id: String
    /// Its settings, from `.bouncer`.
    let settings: RuleSettings
    /// The file it checks.
    let source: CStyleSource

    /// Reads a rule's settings, which only exist once `.bouncer` turns the rule on.
    ///
    /// - Parameters:
    ///   - id: The rule's ID.
    ///   - source: The file.
    init?(_ id: String, source: CStyleSource) {
        guard let settings = source.tree.context.ruleSettings[id], settings.enabled else { return nil }
        self.id = id
        self.settings = settings
        self.source = source
    }

    /// The rule's parameters.
    var parameters: RuleParameters {
        settings.parameters
    }

    /// Builds a finding at a node's first line.
    ///
    /// - Parameters:
    ///   - node: Where it's found.
    ///   - message: What's wrong.
    /// - Returns: The finding, at the rule's severity.
    func finding(at node: Node, _ message: String) -> Finding {
        Finding(
            ruleID: id, severity: settings.severity, filePath: source.tree.file.path, line: TreeWalk.line(node),
            message: message
        )
    }

    /// Reads a node's text.
    ///
    /// - Parameter node: The node.
    /// - Returns: Its text.
    func text(of node: Node) -> String {
        source.text(of: node)
    }
}

/// A C or C++ file's tree and text, read the way the style checks need: the text between nodes, and the
/// characters around one, indexed in UTF-16 units as tree-sitter's node ranges are.
struct CStyleSource {
    /// The parsed file.
    let tree: SmellTree
    /// The file's text.
    private let text: NSString

    /// Wraps a parsed file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        text = tree.file.contents as NSString
    }

    /// Whether the file is C++ rather than C.
    var isCPlusPlus: Bool {
        tree.file.language == .cpp
    }

    /// Reads a node's text.
    ///
    /// - Parameter node: The node.
    /// - Returns: Its text, or an empty string when its range doesn't fit the file.
    func text(of node: Node) -> String {
        text(from: node.range.location, to: NSMaxRange(node.range))
    }

    /// Reads the text between two nodes, such as the spaces between a function's name and its `(`.
    ///
    /// - Parameters:
    ///   - first: The earlier node.
    ///   - second: The later node.
    /// - Returns: The text after `first` and before `second`, or an empty string when they touch or overlap.
    func gap(between first: Node, and second: Node) -> String {
        text(from: NSMaxRange(first.range), to: second.range.location)
    }

    /// Reads one character.
    ///
    /// - Parameter offset: Its offset, in UTF-16 units.
    /// - Returns: The character, or `nil` outside the file.
    func character(at offset: Int) -> Character? {
        text(from: offset, to: offset + 1).first
    }

    /// Reads a span of the text.
    ///
    /// - Parameters:
    ///   - start: The first offset, in UTF-16 units.
    ///   - end: The offset just past the span.
    /// - Returns: The span, or an empty string when it doesn't fit the file.
    private func text(from start: Int, to end: Int) -> String {
        guard start >= 0, start <= end, end <= text.length else { return "" }
        return text.substring(with: NSRange(location: start, length: end - start))
    }
}

/// Node helpers the style checks share.
enum CStyleNode {
    /// Reports whether a node is the empty statement, a lone `;`, which the layout checks leave alone, as in
    /// `while(*p++);`.
    ///
    /// - Parameter node: The node.
    /// - Returns: Whether it's an empty statement.
    static func isEmptyStatement(_ node: Node) -> Bool {
        node.nodeType == CNode.expressionStatement && node.namedChildCount == 0
    }

    /// The 0-based row a node starts on.
    ///
    /// - Parameter node: The node.
    /// - Returns: Its first row.
    static func startRow(_ node: Node) -> UInt32 {
        node.pointRange.lowerBound.row
    }

    /// The 0-based row a node ends on.
    ///
    /// - Parameter node: The node.
    /// - Returns: Its last row.
    static func endRow(_ node: Node) -> UInt32 {
        node.pointRange.upperBound.row
    }

    /// Lists a node's children, the unnamed tokens (`(`, `else`, `=`) included.
    ///
    /// - Parameter node: The node.
    /// - Returns: Its children, in order.
    static func children(_ node: Node) -> [Node] {
        (0..<node.childCount).compactMap { node.child(at: $0) }
    }

    /// Finds a node's first child of a type, such as the `)` token of a cast.
    ///
    /// - Parameters:
    ///   - type: The child's type.
    ///   - node: The node.
    /// - Returns: The child, or `nil`.
    static func child(ofType type: String, in node: Node) -> Node? {
        children(node).first { $0.nodeType == type }
    }

    /// Reports whether two nodes are the same node, by type and range.
    ///
    /// - Parameters:
    ///   - first: A node.
    ///   - second: Another node, if any.
    /// - Returns: Whether they're one node.
    static func isSame(_ first: Node, _ second: Node?) -> Bool {
        guard let second else { return false }
        return first.nodeType == second.nodeType && first.range == second.range
    }

    /// Reports whether text is a run of whitespace: one or more spaces, tabs, or line breaks.
    ///
    /// - Parameter text: The text.
    /// - Returns: Whether it's only whitespace, and not empty.
    static func isBlank(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy(\.isWhitespace)
    }
}
