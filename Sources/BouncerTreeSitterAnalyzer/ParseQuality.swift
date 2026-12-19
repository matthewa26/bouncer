import SwiftTreeSitter

/// How much of a parse tree failed, measured per declaration.
///
/// tree-sitter recovers from syntax it doesn't know by wrapping a few tokens in small `ERROR` nodes, so the
/// share of bytes in error stays low even when most declarations are broken. Counting the declarations that
/// contain an error is a steadier signal: an Objective-C++ file breaks at nearly every C++ construct
/// (namespaces, templates, `::`, references), while a plain Objective-C file with one macro the grammar
/// misreads loses only the declaration around it.
enum ParseQuality {
    /// The share of a file's declarations that contain a parse error.
    ///
    /// Declarations are the root's children other than comments and preprocessor lines, with an Objective-C
    /// `@interface` or `@implementation` counted as its members rather than as one declaration, and a C or C++
    /// container such as an `#ifdef` block or a namespace opened to its own declarations.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - declarations: Where the grammar keeps type members, or `nil` to count top-level nodes only.
    ///   - units: What counts as a declaration without a `CDeclarationSpec`, or `nil` for the root's children.
    /// - Returns: A share from 0 to 1; 0 for a file with no declarations, and 1 for a file the grammar couldn't read
    ///   at all, whose root is an error.
    static func errorShare(of root: Node, declarations: CDeclarationSpec?, units: ParseUnitSpec? = nil) -> Double {
        guard root.nodeType != "ERROR" else { return 1 }
        let parseUnits = declarations?.parseUnits ?? units
        let units = topLevelNodes(of: root, units: parseUnits).filter { isDeclaration($0, units: parseUnits) }
            .flatMap { node in members(of: node, declarations: declarations) }
        guard !units.isEmpty else { return 0 }
        let broken = units.filter { isBroken($0, units: declarations?.parseUnits) }
        return Double(broken.count) / Double(units.count)
    }

    /// Lists the nodes at the top of a file, opening the containers that wrap declarations.
    ///
    /// - Parameters:
    ///   - node: The root, or a container.
    ///   - units: What counts as a declaration, or `nil` to open nothing.
    /// - Returns: The top-level nodes.
    private static func topLevelNodes(of node: Node, units: ParseUnitSpec?) -> [Node] {
        TreeWalk.namedChildren(node).flatMap { child in
            units?.containerNodeTypes.contains(child.nodeType ?? "") == true
                ? topLevelNodes(of: child, units: units) : [child]
        }
    }

    /// Reports whether a top-level node is a declaration rather than a comment or preprocessor line.
    ///
    /// - Parameters:
    ///   - node: A top-level node.
    ///   - units: What else isn't a declaration, if anything.
    /// - Returns: Whether it counts.
    private static func isDeclaration(_ node: Node, units: ParseUnitSpec?) -> Bool {
        let type = node.nodeType ?? ""
        return type != "comment" && !type.hasPrefix("preproc_")
            && !(units?.nonDeclarationNodeTypes.contains(type) ?? false)
    }

    /// Reports whether a declaration failed to parse: it holds an error, other than a lone macro name.
    ///
    /// - Parameters:
    ///   - node: The declaration.
    ///   - units: Which errors are only macro names, if any.
    /// - Returns: Whether it's broken.
    private static func isBroken(_ node: Node, units: ParseUnitSpec?) -> Bool {
        guard node.hasError else { return false }
        guard let names = units?.macroNameNodeTypes, !names.isEmpty else { return true }
        return hasSeriousError(node, macroNames: names)
    }

    /// Reports whether a subtree holds a missing token or an error other than a lone macro name.
    ///
    /// - Parameters:
    ///   - node: The subtree's root.
    ///   - macroNames: The node types a lone macro name parses as.
    /// - Returns: Whether any error in it is serious.
    private static func hasSeriousError(_ node: Node, macroNames: Set<String>) -> Bool {
        if node.isMissing { return true }
        if node.nodeType == "ERROR" {
            let children = TreeWalk.namedChildren(node)
            return children.count != 1 || !children.allSatisfy { macroNames.contains($0.nodeType ?? "") }
        }
        return (0..<node.childCount).compactMap { node.child(at: $0) }
            .contains { $0.hasError && hasSeriousError($0, macroNames: macroNames) }
    }

    /// Splits a type into its members, so one broken method counts as one declaration.
    ///
    /// - Parameters:
    ///   - node: A top-level declaration.
    ///   - declarations: Where the grammar keeps type members.
    /// - Returns: The type's members, or the node itself if it isn't a type or declares none.
    private static func members(of node: Node, declarations: CDeclarationSpec?) -> [Node] {
        guard let declarations, declarations.typeNodeTypes.contains(node.nodeType ?? "") else { return [node] }
        let members = declarations.members(of: node)
        return members.isEmpty ? [node] : members
    }
}
