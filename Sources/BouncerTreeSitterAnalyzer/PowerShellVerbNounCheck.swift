import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// The `Verb-Noun` half of `naming-convention` for PowerShell functions, which the parse tree's single name pattern
/// can't hold apart from PascalCase class methods.
///
/// A `function` or `filter` whose name is PascalCase but has no `-Noun` (`DoStuff`) is flagged; one that isn't
/// PascalCase at all is left to the pattern, so no name is reported twice. With the rule's `approvedVerbs` parameter
/// on, a `Verb-Noun` name whose verb isn't on PowerShell's published list (`Get-Verb`) is flagged too, since
/// `Import-Module` warns about every such command a module exports.
struct PowerShellVerbNounCheck {
    /// The parameter that turns on the approved-verb check.
    static let approvedVerbsParameter = "approvedVerbs"
    /// A PascalCase name with no `-Noun`, which the parse tree's pattern accepts for a method.
    private static let bareName = "^[A-Z][A-Za-z0-9]*$"

    private let tree: SmellTree
    /// Whether verbs are checked against the approved list.
    private let checksVerbs: Bool

    /// Prepares the check for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        let settings = tree.context.settings(for: NamingConventionRule.ruleID)
        checksVerbs = settings.parameters.bool(Self.approvedVerbsParameter, default: false)
    }

    /// Flags a function whose name isn't `Verb-Noun`, or whose verb isn't approved when that's checked.
    ///
    /// - Parameter node: Any node.
    /// - Returns: The finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard node.nodeType == PowerShellNode.functionStatement,
              let nameNode = TreeWalk.namedChildren(node).first(where: { $0.nodeType == PowerShellNode.functionName }),
              let name = tree.text(of: nameNode), let problem = problem(with: name) else { return nil }
        return tree.finding(NamingConventionRule.ruleID, at: node, "function \"\(name)\" \(problem).")
    }

    /// Describes what's wrong with a function's name.
    ///
    /// - Parameter name: The name.
    /// - Returns: The problem, or `nil` for a good name or one the parse tree's pattern already flags.
    private func problem(with name: String) -> String? {
        if name.range(of: Self.bareName, options: .regularExpression) != nil {
            return "doesn't match the expected naming convention (Verb-Noun, such as Get-Item)"
        }
        guard checksVerbs, name.range(of: PowerShellRoles.namePattern, options: .regularExpression) != nil,
              let verb = name.split(separator: "-").first, !PowerShellVerbs.approved.contains(String(verb)) else {
            return nil
        }
        return "uses \"\(verb)\", which isn't an approved PowerShell verb (see Get-Verb)"
    }
}

/// PowerShell's approved verbs, as `Get-Verb` lists them in PowerShell 7.
enum PowerShellVerbs {
    /// Every approved verb, by group: common, communications, data, diagnostic, lifecycle, security, and other.
    static let approved: Set<String> = [
        "Add", "Clear", "Close", "Copy", "Enter", "Exit", "Find", "Format", "Get", "Hide", "Join", "Lock", "Move",
        "New", "Open", "Optimize", "Pop", "Push", "Redo", "Remove", "Rename", "Reset", "Resize", "Search", "Select",
        "Set", "Show", "Skip", "Split", "Step", "Switch", "Undo", "Unlock", "Watch",
        "Connect", "Disconnect", "Read", "Receive", "Send", "Write",
        "Backup", "Checkpoint", "Compare", "Compress", "Convert", "ConvertFrom", "ConvertTo", "Dismount", "Edit",
        "Expand", "Export", "Group", "Import", "Initialize", "Limit", "Merge", "Mount", "Out", "Publish", "Restore",
        "Save", "Sync", "Unpublish", "Update",
        "Debug", "Measure", "Ping", "Repair", "Resolve", "Test", "Trace",
        "Approve", "Assert", "Build", "Complete", "Confirm", "Deny", "Deploy", "Disable", "Enable", "Install",
        "Invoke", "Register", "Request", "Restart", "Resume", "Start", "Stop", "Submit", "Suspend", "Uninstall",
        "Unregister", "Wait",
        "Block", "Grant", "Protect", "Revoke", "Unblock", "Unprotect",
        "Use"
    ]
}
