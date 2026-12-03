import Foundation
import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// Finds Java's unused private fields, methods, and nested types, and its unused single-type and static imports.
///
/// A private member counts as used when its name appears anywhere else in the file, so an overload or a same-named
/// local keeps it. Members with an annotation (`@Inject`, `@EventListener`, a JUnit `@MethodSource`'s provider is
/// named in a string) and the members serialization calls by name (`serialVersionUID`, `writeObject`, `readResolve`,
/// …) are left alone, since something outside the file's code uses them. A wildcard import binds no one name, so it's
/// never flagged; a name a Javadoc comment mentions (`{@link Widget}`, `@throws WidgetException`) counts as a use.
struct JavaDeadCode: DeadCodeExtractor {
    private static let useTypes: Set<String> = [JavaNode.identifier, JavaNode.typeIdentifier]
    /// The private members the JVM's serialization reaches by name.
    private static let serialization: Set<String> = [
        "serialVersionUID", "serialPersistentFields", "writeObject", "readObject", "readObjectNoData",
        "writeReplace", "readResolve"
    ]
    /// The members whose name a private declaration binds, and how the finding describes each.
    private static let details: [String: String] = [
        JavaNode.methodDeclaration: "Private method", JavaNode.fieldDeclaration: "Private field",
        "class_declaration": "Private class", "interface_declaration": "Private interface",
        "enum_declaration": "Private enum", "record_declaration": "Private record"
    ]
    private static let wordPattern = try? NSRegularExpression(pattern: "[A-Za-z_$][A-Za-z0-9_$]*")

    /// Lists a Java file's unused private members and imports.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One entry per unused declaration.
    func unusedDeclarations(in tree: DeadCodeTree) -> [UnusedDeclaration] {
        let uses = UseIndex(tree, types: Self.useTypes) { javadocWords(of: $0, tree: tree) }
        var unused: [UnusedDeclaration] = []
        TreeWalk.forEach(tree.root) { node in unused += privateMembers(node, tree: tree, uses: uses) }
        return unused + unusedImports(tree, uses: uses)
    }

    /// Lists the words a Javadoc comment mentions, which may name an imported type or a private member.
    ///
    /// - Parameters:
    ///   - node: A node.
    ///   - tree: The parsed file.
    /// - Returns: The comment's words, or none for any other node.
    private func javadocWords(of node: Node, tree: DeadCodeTree) -> [String] {
        guard node.nodeType == "block_comment", let comment = tree.text(node), comment.hasPrefix("/**"),
              let pattern = Self.wordPattern else { return [] }
        return pattern.matches(in: comment, range: NSRange(comment.startIndex..., in: comment))
            .compactMap { Range($0.range, in: comment).map { String(comment[$0]) } }
    }

    /// Lists a private member's names that nothing else in the file uses.
    ///
    /// - Parameters:
    ///   - node: A node, which may be a class member.
    ///   - tree: The parsed file.
    ///   - uses: Where each name appears.
    /// - Returns: Its unused names.
    private func privateMembers(_ node: Node, tree: DeadCodeTree, uses: UseIndex) -> [UnusedDeclaration] {
        guard let detail = Self.details[node.nodeType ?? ""], node.parent?.nodeType == JavaNode.classBody,
              isPrivateAndPlain(node) else { return [] }
        return boundNames(of: node).compactMap { binding in
            guard let name = tree.text(binding), !Self.serialization.contains(name),
                  !uses.isUsed(name, outside: binding.byteRange) else { return nil }
            return tree.unused(.privateSymbol, name, at: binding, detail: detail)
        }
    }

    /// Reports whether a member is `private` and carries no annotation, which could mean something outside the file's
    /// code uses it.
    ///
    /// - Parameter node: A class member.
    /// - Returns: Whether to check it.
    private func isPrivateAndPlain(_ node: Node) -> Bool {
        guard let modifiers = TreeWalk.namedChildren(node).first(where: { $0.nodeType == JavaNode.modifiers }) else {
            return false
        }
        let tokens = DeadCodeNodes.childTypes(of: modifiers)
        return tokens.contains("private") && tokens.isDisjoint(with: ["marker_annotation", "annotation"])
    }

    /// Lists the name nodes a member declares: a field declaration's declarators, or a method's or type's name.
    ///
    /// - Parameter node: A class member.
    /// - Returns: Its name nodes.
    private func boundNames(of node: Node) -> [Node] {
        guard node.nodeType == JavaNode.fieldDeclaration else {
            return [node.child(byFieldName: "name")].compactMap { $0 }
        }
        return TreeWalk.namedChildren(node).filter { $0.nodeType == JavaNode.variableDeclarator }
            .compactMap { $0.child(byFieldName: "name") }
    }

    /// Lists the single-type and static imports whose name the file never uses.
    ///
    /// - Parameters:
    ///   - tree: The parsed file.
    ///   - uses: Where each name appears.
    /// - Returns: One entry per unused import.
    private func unusedImports(_ tree: DeadCodeTree, uses: UseIndex) -> [UnusedDeclaration] {
        TreeWalk.namedChildren(tree.root).compactMap { statement in
            guard let found = JavaImport(statement, text: { tree.text($0) }), !found.isWildcard,
                  !uses.isUsed(found.importedName, outside: statement.byteRange) else { return nil }
            return tree.unused(.importBinding, found.importedName, at: statement, detail: "import")
        }
    }
}
