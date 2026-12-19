import SwiftTreeSitter
import BouncerRules

/// Jumps, `if` branches, and counts for a command language's grammar, as bash's: a jump is a plain command, an `if`
/// keeps its `then` statements as its own children (`if …; then return 1; else …; fi`), and `$#` counts the
/// arguments.
extension TreeSitterQualityCollector {
    /// Reports whether a statement is a command that jumps, such as `return 1` or `exit`, looked through a wrapper
    /// such as a redirection.
    ///
    /// - Parameter statement: A block's statement.
    /// - Returns: Whether it matches one of the language's jump commands.
    func isJumpCall(_ statement: Node) -> Bool {
        let spec = quality.statements
        guard !spec.jumpCalls.isEmpty else { return false }
        let wrapped = spec.wrapperNodeTypes.contains(statement.nodeType ?? "")
        let command = wrapped ? statement.namedChild(at: 0) ?? statement : statement
        return spec.jumpCalls.contains { match in
            guard match.nodeType == command.nodeType, let field = match.field else { return false }
            return command.child(byFieldName: field).flatMap(text).map(match.texts.contains) ?? false
        }
    }

    /// Reports whether an `if` has an `elif` or `else` clause after a `then` branch that always exits, reading the
    /// branch from the `if`'s own children.
    ///
    /// - Parameters:
    ///   - node: Any node.
    ///   - type: Its type.
    /// - Returns: The first clause, to report at, or `nil`.
    func clauseAfterExit(_ node: Node, type: String) -> Node? {
        let conventions = quality.conventions
        guard type == conventions.ifNodeType else { return nil }
        let children = TreeWalk.namedChildren(node)
        guard let index = children.firstIndex(where: { conventions.ifClauseNodeTypes.contains($0.nodeType ?? "") })
        else { return nil }
        let last = children[..<index].last { !quality.statements.hoistedNodeTypes.contains($0.nodeType ?? "") }
        return last.map(endsInJump) == true ? children[index] : nil
    }

    /// Reports whether a branch ends in a jump: it is a jump command or statement, or it's a block, as PowerShell's
    /// `if ($x) { return }` keeps its branch in, whose last statement jumps.
    ///
    /// - Parameter branch: The statement or block.
    /// - Returns: Whether it always jumps.
    private func endsInJump(_ branch: Node) -> Bool {
        let statements = quality.statements
        var last: Node? = branch
        while let block = last, statements.blockNodeTypes.contains(block.nodeType ?? "") {
            last = TreeWalk.namedChildren(block).last { !statements.hoistedNodeTypes.contains($0.nodeType ?? "") }
        }
        return last.map { statements.jumpNodeTypes.contains($0.nodeType ?? "") || isJumpCall($0) } ?? false
    }

    /// Reports whether a number is compared with a count, such as `[ "$#" -eq 3 ]`, which makes it the count expected.
    ///
    /// - Parameter number: The number literal.
    /// - Returns: Whether an operand beside it, without its quotes, is one of the language's count operands.
    func comparesWithCount(_ number: Node) -> Bool {
        let counts = quality.numbers.countOperands
        guard !counts.isEmpty, let comparison = number.parent else { return false }
        return TreeWalk.namedChildren(comparison).contains { operand in
            counts.contains(text(operand).map(TreeWalk.unquote) ?? "")
        }
    }
}
