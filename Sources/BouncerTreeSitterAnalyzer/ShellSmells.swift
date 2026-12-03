import Foundation
import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// The shells' own smells, found in one walk of a file's tree.
///
/// - `shell-unchecked-cd`: a `cd` or `pushd` to a folder whose failure nothing checks, in a script without `set -e`
///   (or zsh's `setopt err_exit`), so the commands after it run in the wrong folder. A `cd` is checked when it's the
///   left side of `&&` or `||` (`cd "$dir" || exit`), or the condition of an `if`, `elif`, `while`, or `until`
///   (`if ! cd "$dir"; then`), looked through `!` and redirections.
/// - `shell-unquoted-variable`: beside the text rule, which flags `$name` with whitespace on both sides, an unquoted
///   expansion (`$dir`, `${dir}`, `$1`, `$@`) that `rm`, `mv`, `cp`, `chmod`, or `chown` (directly or through
///   `sudo`) takes as an argument or as part of one (`rm -rf $dir/build`), where word splitting and globbing pick
///   the files it acts on. A line the text rule already flags isn't reported twice, and zsh, which doesn't split or
///   glob an expansion unless told to, isn't checked.
struct ShellSmells: LanguageSmellExtractor {
    /// Lists a shell script's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        let check = ShellSmellCheck(tree: tree)
        var found: [Finding] = []
        TreeWalk.forEach(tree.root) { node in found += check.findings(at: node) }
        return found
    }
}

/// The per-command checks behind `ShellSmells`.
struct ShellSmellCheck {
    static let uncheckedCDRuleID = "shell-unchecked-cd"
    static let unquotedVariableRuleID = "shell-unquoted-variable"
    /// The commands that change folder.
    private static let folderChanges: Set = ["cd", "pushd"]
    /// The commands that delete, move, copy, or change the permissions of the files they're given.
    private static let fileChanges: Set = ["rm", "mv", "cp", "chmod", "chown"]
    /// A command that runs the command after it, as another user.
    private static let elevation = "sudo"
    /// Special parameters that expand to a single number or flag word, which neither split nor glob: `$#`, `$?`,
    /// `$$`, `$!`, and `$-`.
    private static let scalarParameters: Set = ["#", "?", "$", "!", "-"]
    /// What a `${…}` that measures a length (`${#items[@]}`) starts with.
    private static let lengthPrefix = "${#"
    /// The keyword or body that ends an `if`'s or loop's condition.
    private static let conditionEnds: Set = ["then", "do_group"]
    /// The statements whose condition checks a `cd`.
    private static let conditionals: Set = [ShellNode.ifStatement, ShellNode.elifClause, ShellNode.whileStatement]
    /// What a checked command may sit inside on its way to a check: a `&&`/`||` list, `!`, or a redirection.
    private static let passThrough: Set = [ShellNode.list, ShellNode.negatedCommand, ShellNode.redirectedStatement]

    private let tree: SmellTree
    /// Whether the script stops at the first failing command, which checks every `cd`.
    private let exitsOnError: Bool
    /// Whether the script is zsh, which doesn't split or glob an unquoted expansion by default.
    private let isZsh: Bool
    /// The text rule's pattern, whose lines this check leaves to it.
    private let unquotedText: NSRegularExpression?

    /// Prepares the checks for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        exitsOnError = ShellSyntax.exitsOnError(tree.file.contents)
        isZsh = tree.file.language == .zsh
        unquotedText = try? NSRegularExpression(pattern: LanguageProfiles.shellUnquotedVariablePattern)
    }

    /// Lists the smells at one node.
    ///
    /// - Parameter node: Any node.
    /// - Returns: The findings for a command that changes folder or files; none otherwise.
    func findings(at node: Node) -> [Finding] {
        guard var name = ShellSyntax.commandName(of: node, text: tree.text(of:)) else { return [] }
        var arguments = ShellSyntax.arguments(of: node)
        if name == Self.elevation, let first = arguments.first, let command = tree.text(of: first) {
            (name, arguments) = (command, Array(arguments.dropFirst()))
        }
        if Self.folderChanges.contains(name) { return uncheckedFolderChange(node, arguments: arguments) }
        guard Self.fileChanges.contains(name), !isZsh else { return [] }
        return arguments.filter(isUnquoted).compactMap { unquotedFinding($0, command: name) }
    }

    /// Flags a `cd` or `pushd` whose failure nothing checks.
    ///
    /// - Parameters:
    ///   - command: The command.
    ///   - arguments: Its arguments.
    /// - Returns: The finding, or none for a checked `cd`, a bare `cd` (home), or a script with `set -e`.
    private func uncheckedFolderChange(_ command: Node, arguments: [Node]) -> [Finding] {
        guard !exitsOnError, !arguments.isEmpty, !isChecked(command) else { return [] }
        let message = "This cd isn't checked, so if it fails the commands after it run in the wrong folder; "
            + "add || exit, or set -e."
        return tree.finding(Self.uncheckedCDRuleID, at: command, message).map { [$0] } ?? []
    }

    /// Reports whether a command's failure is checked: it's the left side of `&&` or `||`, or the condition of an
    /// `if`, `elif`, `while`, or `until`, looked through `!` and redirections.
    ///
    /// - Parameter command: The command.
    /// - Returns: Whether something acts on its exit status.
    private func isChecked(_ command: Node) -> Bool {
        var current = command
        while let parent = current.parent, Self.passThrough.contains(parent.nodeType ?? "") {
            if parent.nodeType == ShellNode.list, parent.namedChild(at: 0)?.range == current.range { return true }
            current = parent
        }
        guard let parent = current.parent, Self.conditionals.contains(parent.nodeType ?? "") else { return false }
        return isCondition(current, of: parent)
    }

    /// Reports whether a statement is an `if`'s, `elif`'s, or loop's condition: it comes before the `then` or the
    /// `do … done` body.
    ///
    /// - Parameters:
    ///   - statement: A child of the statement.
    ///   - conditional: The `if`, `elif`, or loop.
    /// - Returns: Whether it's part of the condition.
    private func isCondition(_ statement: Node, of conditional: Node) -> Bool {
        let children = (0..<conditional.childCount).compactMap { conditional.child(at: $0) }
        guard let end = children.first(where: { Self.conditionEnds.contains($0.nodeType ?? "") }) else { return false }
        return statement.range.location < end.range.location
    }

    /// Reports whether an argument expands a variable outside quotes, by itself or as part of a word.
    ///
    /// - Parameter argument: A command's argument.
    /// - Returns: Whether word splitting and globbing apply to an expansion in it.
    private func isUnquoted(_ argument: Node) -> Bool {
        guard argument.nodeType == ShellNode.concatenation else { return isSplittable(argument) }
        return TreeWalk.namedChildren(argument).contains(where: isSplittable)
    }

    /// Reports whether a node is an expansion that splits and globs: a `$name` or `${…}`, but not a number-valued
    /// special parameter or length.
    ///
    /// - Parameter node: A word or part of one.
    /// - Returns: Whether it's a splittable expansion.
    private func isSplittable(_ node: Node) -> Bool {
        switch node.nodeType {
        case ShellNode.simpleExpansion:
            let special = TreeWalk.namedChildren(node).first { $0.nodeType == ShellNode.specialVariableName }
            return !(special.flatMap(tree.text(of:)).map(Self.scalarParameters.contains) ?? false)
        case ShellNode.expansion: return !(tree.text(of: node)?.hasPrefix(Self.lengthPrefix) ?? false)
        default: return false
        }
    }

    /// Builds the finding for an unquoted expansion, unless the text rule already flags its line.
    ///
    /// - Parameters:
    ///   - argument: The argument holding the expansion.
    ///   - command: The command taking it.
    /// - Returns: The finding, or `nil`.
    private func unquotedFinding(_ argument: Node, command: String) -> Finding? {
        let index = TreeWalk.line(argument) - 1
        guard index < tree.file.lines.count, !isFlaggedByText(String(tree.file.lines[index])) else { return nil }
        let message = "Unquoted variable in an argument to \(command) can split on whitespace or glob into other "
            + "files; wrap it in quotes."
        return tree.finding(Self.unquotedVariableRuleID, at: argument, message)
    }

    /// Reports whether the text rule flags a line.
    ///
    /// - Parameter line: The line's text.
    /// - Returns: Whether its pattern matches.
    private func isFlaggedByText(_ line: String) -> Bool {
        unquotedText?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }
}
