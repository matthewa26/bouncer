import SwiftTreeSitter
import BouncerCore

/// bash and zsh: each script a `source` or `.` command reads by a literal path, for the project pass's dependency
/// graph.
///
/// A path written from the script's own folder (`"$(dirname "$0")/lib.sh"`, `"${BASH_SOURCE%/*}/lib.sh"`, or zsh's
/// `${0:A:h}/lib.sh`) is recorded relative to it (`./lib.sh`); any other literal path is recorded as written, and
/// `ShellImportResolver` tries it from the script's folder and then from the repository root. A path built from
/// other variables or a `~`, or an absolute one, isn't recorded. Shells declare no exports.
struct ShellModuleFacts: ModuleFactsExtractor {
    /// Extracts the scripts a file sources.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The file's `source` edges.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        ModuleFacts(imports: TreeWalk.imports(in: root) { Self.sourcedPaths(of: $0, text: text) })
    }

    /// Reads the path one node sources.
    ///
    /// - Parameters:
    ///   - node: Any node.
    ///   - text: Reads a node's source text.
    /// - Returns: The sourced path, or nothing if this isn't a `source` of a literal path.
    private static func sourcedPaths(of node: Node, text: (Node) -> String?) -> [String] {
        guard let name = ShellSyntax.commandName(of: node, text: text), ShellSyntax.sourceCommands.contains(name),
              let path = ShellSyntax.arguments(of: node).first.flatMap(text).flatMap(ShellSyntax.sourcedPath)
        else { return [] }
        return [path]
    }
}
