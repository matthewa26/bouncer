import Foundation
import SwiftTreeSitter

/// Shell idioms the smells and module facts read: commands by name, sourced paths, and `set -e`.
enum ShellSyntax {
    /// The commands that read another script into this one.
    static let sourceCommands: Set = ["source", "."]
    /// What a path relative to the script's own folder starts with: `$(dirname "$0")`, `$(dirname
    /// "${BASH_SOURCE[0]}")`, `$(cd "$(dirname "$0")" && pwd)`, `${BASH_SOURCE%/*}`, `${0%/*}`, or zsh's `${0:A:h}`,
    /// read with the quotes taken out.
    private static let scriptFolder = #"^(\$\(\s*(cd\s+)?\$\(\s*dirname\s+\$\{?(0|BASH_SOURCE(\[0\])?)\}?\s*\)"#
        + #"(\s*(&&|;)\s*pwd)?\s*\)|\$\(\s*dirname\s+\$\{?(0|BASH_SOURCE(\[0\])?)\}?\s*\)"#
        + #"|\$\{(0|BASH_SOURCE(\[0\])?)(%/\*|:A:h|:a:h|:h)\})/"#
    /// The characters that make a path computed rather than literal: expansions, substitutions, globs, and `~`.
    private static let computed = Set("$`*?[~")
    /// A line that stops the script at the first failing command: `set -e` (alone or with other options, such as
    /// `set -euo pipefail`), `set -o errexit`, zsh's `setopt err_exit`, or `-e` on the shebang line.
    private static let errexit = #"(?m)^\s*set\s+(-[A-Za-z]*e[A-Za-z]*\b|.*-o\s+errexit\b)"#
        + #"|^\s*setopt\s+.*(?i:\berr_?exit\b)|\A#!\S*(\s+\S+)?\s+-[A-Za-z]*e"#

    /// Reads a command's name.
    ///
    /// - Parameters:
    ///   - node: Any node.
    ///   - text: Reads a node's source text.
    /// - Returns: The name of the command it runs, or `nil` if it isn't a command.
    static func commandName(of node: Node, text: (Node) -> String?) -> String? {
        guard node.nodeType == ShellNode.command else { return nil }
        return node.child(byFieldName: ShellNode.nameField).flatMap(text)
    }

    /// Lists a command's arguments: its named children after its name.
    ///
    /// - Parameter command: A `command` node.
    /// - Returns: The arguments, in order.
    static func arguments(of command: Node) -> [Node] {
        Array(TreeWalk.namedChildren(command).dropFirst())
    }

    /// Reads the path a `source` or `.` command names, relative to the sourcing script's folder when written from
    /// it (`"$(dirname "$0")/lib.sh"` is `./lib.sh`), or as written.
    ///
    /// - Parameter argument: The command's first argument's source text.
    /// - Returns: The path, or `nil` for an absolute or computed one (`$LIB/x.sh`, `~/.bashrc`).
    static func sourcedPath(_ argument: String) -> String? {
        let bare = argument.filter { $0 != "\"" && $0 != "'" }
        let path = bare.replacingOccurrences(of: scriptFolder, with: "./", options: .regularExpression)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains(where: computed.contains) else { return nil }
        return path
    }

    /// Reports whether a script stops at the first failing command.
    ///
    /// - Parameter contents: The script's text.
    /// - Returns: Whether it turns on `errexit`.
    static func exitsOnError(_ contents: String) -> Bool {
        contents.range(of: errexit, options: .regularExpression) != nil
    }
}
