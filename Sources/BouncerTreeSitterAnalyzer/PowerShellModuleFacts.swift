import SwiftTreeSitter
import BouncerCore

/// PowerShell: each script a file dot-sources (`. ./lib.ps1`) and each module it imports by path
/// (`Import-Module ./Mod.psm1`), for the project pass's dependency graph.
///
/// A path written from the script's own folder (`$PSScriptRoot/lib.ps1`, `"$PSScriptRoot\lib.ps1"`, or
/// `(Join-Path $PSScriptRoot 'lib.ps1')`) is recorded relative to it (`./lib.ps1`), and backslashes become slashes;
/// `PowerShellImportResolver` tries a path from the script's folder and then from the repository root. A module
/// imported by name (`Import-Module Pester`), and a path built from other variables, aren't recorded. Exports aren't
/// read, since a module's `Export-ModuleMember` and manifest decide them at run time.
struct PowerShellModuleFacts: ModuleFactsExtractor {
    /// The commands that load a module, lowercased.
    private static let importCommands: Set = ["import-module", "ipmo"]
    /// The parameters naming the module an import loads, lowercased.
    private static let moduleParameters: Set = ["-name", "-fullyqualifiedname"]
    /// The operator that runs a script in the caller's scope.
    private static let dotSource = "."

    /// Extracts the scripts and modules a file loads.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The file's dot-source and import edges.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        ModuleFacts(imports: TreeWalk.imports(in: root) { Self.loadedPaths(of: $0, text: text) })
    }

    /// Reads the path one node loads.
    ///
    /// - Parameters:
    ///   - node: Any node.
    ///   - text: Reads a node's source text.
    /// - Returns: The loaded path, or nothing if this isn't a dot-source or import of a script-relative path.
    static func loadedPaths(of node: Node, text: (Node) -> String?) -> [String] {
        guard node.nodeType == PowerShellNode.command else { return [] }
        let target = dotSourced(node, text: text) ?? imported(node, text: text)
        return target.flatMap(text).flatMap(PowerShellSyntax.scriptPath).map { [$0] } ?? []
    }

    /// Finds what a `. path` command runs.
    ///
    /// - Parameters:
    ///   - command: A command.
    ///   - text: Reads a node's source text.
    /// - Returns: The path's node, or `nil` if the command isn't dot-sourced.
    private static func dotSourced(_ command: Node, text: (Node) -> String?) -> Node? {
        guard PowerShellSyntax.invocationOperator(of: command, text: text) == dotSource else { return nil }
        return command.child(byFieldName: PowerShellNode.commandNameField)
    }

    /// Finds the module an `Import-Module` command loads.
    ///
    /// - Parameters:
    ///   - command: A command.
    ///   - text: Reads a node's source text.
    /// - Returns: The module's node, or `nil` if the command isn't an import.
    private static func imported(_ command: Node, text: (Node) -> String?) -> Node? {
        guard let name = PowerShellSyntax.commandName(of: command, text: text), importCommands.contains(name) else {
            return nil
        }
        return PowerShellSyntax.argument(named: moduleParameters, of: command, text: text)
    }
}
