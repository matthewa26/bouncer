import SwiftTreeSitter
import BouncerCore

/// `c-cpp-comment`: a `//` comment in a C file.
///
/// `standard: "c89"` (the default) flags every one, since C89 has no `//` comments. `"c99"` flags only one continued
/// onto the next line by a trailing backslash, which comments out that line's code too. C++ files aren't checked.
struct CppCommentCheck: CStyleCheck {
    /// The standard that has no `//` comments.
    private static let c89 = "c89"
    /// The node types the check reads: comments, in a C file.
    let nodeTypes: Set<String>
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// Whether every `//` comment is flagged, not only a continued one.
    private let flagsEvery: Bool

    /// The rule the check enforces.
    static let ruleID = "c-cpp-comment"

    /// Reads which standard the file follows, and skips a C++ file.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        nodeTypes = rule.source.isCPlusPlus ? [] : ["comment"]
        flagsEvery = rule.parameters.string("standard", default: Self.c89).lowercased() == Self.c89
    }

    /// Flags a `//` comment, or under C99 only one that a backslash continues onto the next line.
    ///
    /// - Parameter node: A comment.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        let text = rule.text(of: node)
        guard text.hasPrefix("//") else { return nil }
        if flagsEvery { return rule.finding(at: node, "// comments aren't C89; write /* … */ instead.") }
        guard text.contains("\n") else { return nil }
        return rule.finding(at: node, "This // comment ends in a backslash, so it comments out the next line too.")
    }
}

/// `c-else-placement`: where `else` goes after the `}` that closes its `if` block.
///
/// `style: "same-line"` (the default) wants `} else`, and flags an `else` on the line after the `}`; `"new-line"`
/// wants the `else` on its own line, and flags `} else`. `else if` is judged the same way. An `if` whose body has no
/// braces, or a comment between the `}` and the `else`, isn't checked.
struct ElsePlacementCheck: CStyleCheck {
    /// The style that puts `else` on the line after the `}`.
    private static let newLine = "new-line"
    /// The node types the check reads.
    let nodeTypes: Set<String> = ["else_clause"]
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-else-placement"

    /// Whether `else` belongs on its own line.
    private var wantsNewLine: Bool {
        rule.parameters.string("style", default: "same-line") == Self.newLine
    }

    /// Flags an `else` placed against the configured style.
    ///
    /// - Parameter node: An `else` clause.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let brace = node.previousSibling, brace.nodeType == CNode.compoundStatement else { return nil }
        let sameLine = CStyleNode.startRow(node) == CStyleNode.endRow(brace)
        if wantsNewLine {
            return sameLine ? rule.finding(at: node, "Put else on its own line, below the } that ends the if.") : nil
        }
        guard !sameLine, CStyleNode.isBlank(rule.source.gap(between: brace, and: node)) else { return nil }
        return rule.finding(at: node, "Put else on the same line as the } that ends the if: } else.")
    }
}

/// `c-one-statement-per-line`: two statements on one line, or a body on the same line as its header.
///
/// A statement that starts on the line where the statement before it in the same block (or `case`) ends is
/// flagged, as in `a = 1; b = 2;`. Unless `allowSameLineBody` (false) is set, so is an unbraced body on its `if`,
/// `else`, loop, or `do` line (`if(x) return;`), and a block's first statement on the line of its `{`
/// (`{ return 0; }`). An `else if`, and an empty `;` body (`while(*p++);`), aren't flagged.
struct StatementPerLineCheck: CStyleCheck {
    /// The statements a block holds.
    private static let statements: Set<String> = [
        CNode.expressionStatement, "return_statement", "declaration", CNode.ifStatement, "for_statement",
        "while_statement", "do_statement", CNode.switchStatement, "break_statement", "continue_statement",
        "goto_statement", "labeled_statement", CNode.compoundStatement, CNode.caseStatement, "for_range_loop",
        "try_statement", "throw_statement", "type_definition"
    ]
    /// The statements whose body follows a header: the field naming the body, or `nil` for an `else`'s statement.
    private static let bodyFields: [String: String] = [
        CNode.ifStatement: "consequence", "while_statement": "body", "for_statement": "body",
        "for_range_loop": "body", "do_statement": "body"
    ]
    /// The nodes that hold a run of statements: a block, a `case`, and an `#if` branch inside a block.
    private static let blocks: Set<String> = [
        CNode.compoundStatement, CNode.caseStatement, "preproc_if", "preproc_ifdef", "preproc_else", "preproc_elif",
        "preproc_elifdef"
    ]
    /// The node types the check reads.
    let nodeTypes = statements
    /// The rule, as configured, with the file.
    let rule: CStyleRule

    /// The rule the check enforces.
    static let ruleID = "c-one-statement-per-line"

    /// Whether a body may share its header's line.
    private var allowsSameLineBody: Bool {
        rule.parameters.bool("allowSameLineBody", default: false)
    }

    /// Flags a statement that shares a line with the statement before it, or with its header.
    ///
    /// - Parameter node: A statement.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard !CStyleNode.isEmptyStatement(node) else { return nil }
        if followsStatementOnItsLine(node) {
            return rule.finding(at: node, "Put each statement on its own line.")
        }
        guard !allowsSameLineBody, sharesHeaderLine(node) else { return nil }
        return rule.finding(at: node, "Put the body on the line below its if, else, loop, or {.")
    }

    /// Reports whether a statement starts on the line where the statement before it ends.
    ///
    /// - Parameter node: A statement.
    /// - Returns: Whether it shares that line.
    private func followsStatementOnItsLine(_ node: Node) -> Bool {
        guard let parent = node.parent?.nodeType, Self.blocks.contains(parent),
              let previous = previousStatement(before: node) else { return false }
        return CStyleNode.endRow(previous) == CStyleNode.startRow(node)
    }

    /// Finds the statement just before one in its block, past any comments.
    ///
    /// - Parameter node: A statement.
    /// - Returns: The previous statement, or `nil` when the node opens its block or follows a `case` label.
    private func previousStatement(before node: Node) -> Node? {
        var previous = node.previousNamedSibling
        while let comment = previous, comment.nodeType == "comment" { previous = comment.previousNamedSibling }
        guard let previous, Self.statements.contains(previous.nodeType ?? "") else { return nil }
        return previous
    }

    /// Reports whether a statement is a body on its header's line, or a block's first statement on its `{` line.
    ///
    /// - Parameter node: A statement.
    /// - Returns: Whether it shares that line.
    private func sharesHeaderLine(_ node: Node) -> Bool {
        guard let parent = node.parent else { return false }
        if parent.nodeType == CNode.compoundStatement {
            return node.previousNamedSibling == nil && CStyleNode.startRow(parent) == CStyleNode.startRow(node)
        }
        guard isBody(node, of: parent), let header = node.previousSibling else { return false }
        return CStyleNode.endRow(header) == CStyleNode.startRow(node)
    }

    /// Reports whether a statement is the unbraced body of an `if`, `else`, loop, or `do`.
    ///
    /// - Parameters:
    ///   - node: A statement.
    ///   - parent: Its parent.
    /// - Returns: Whether it's a body without braces; an `else if`'s `if` isn't one.
    private func isBody(_ node: Node, of parent: Node) -> Bool {
        guard node.nodeType != CNode.compoundStatement else { return false }
        if parent.nodeType == "else_clause" { return node.nodeType != CNode.ifStatement }
        guard let field = Self.bodyFields[parent.nodeType ?? ""] else { return false }
        return CStyleNode.isSame(node, parent.child(byFieldName: field))
    }
}
