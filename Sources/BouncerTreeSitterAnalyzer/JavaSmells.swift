import Foundation
import SwiftTreeSitter
import BouncerCore

/// Java's own smells, found in one walk of a file's tree.
///
/// - `java-command-execution`: `Runtime.getRuntime().exec(…)` (or `exec` on a variable of type `Runtime`) or
///   `new ProcessBuilder(…)` given a command built from strings: a concatenation with anything but literals,
///   `String.format`, `formatted`, `join`, or `concat`, a variable the same method assigns one of those, or a shell
///   (`sh -c`, `cmd /c`) given anything but literals (see `JavaCommandCheck`).
/// - `java-xxe`: an XML parser factory (`DocumentBuilderFactory`, `SAXParserFactory`, `XMLInputFactory`,
///   `TransformerFactory`, `SchemaFactory`) created in a method that never turns off DTDs or external entities.
/// - `java-print-stack-trace`: `e.printStackTrace()` (or to `System.out`/`System.err`) outside test code.
struct JavaSmells: LanguageSmellExtractor {
    /// Lists a Java file's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        var nodes: [Node] = []
        TreeWalk.forEach(tree.root) { nodes.append($0) }
        return nodes.flatMap(JavaSmellCheck(tree: tree).findings(at:))
    }

}

/// The per-node checks behind `JavaSmells`.
struct JavaSmellCheck {
    /// The XML factories that parse or transform documents, and the static methods that create them.
    private static let xmlFactories: Set = [
        "DocumentBuilderFactory", "SAXParserFactory", "XMLInputFactory", "TransformerFactory", "SchemaFactory",
        "SAXTransformerFactory"
    ]
    private static let factoryMethods: Set = ["newInstance", "newDefaultInstance", "newFactory", "newDefaultFactory"]
    /// A setting that turns off DTDs, external entities, or external access, in any of the factories' spellings.
    private static let hardening = #"disallow-doctype-decl|external-(general|parameter)-entities|load-external-dtd|"#
        + #"ACCESS_EXTERNAL_(DTD|SCHEMA|STYLESHEET)|SUPPORT_DTD|supportDTD|IS_SUPPORTING_EXTERNAL_ENTITIES|"#
        + #"isSupportingExternalEntities|FEATURE_SECURE_PROCESSING|feature/secure-processing"#
    private static let printStreams: Set = ["System.out", "System.err"]

    private let tree: SmellTree
    private let isTestCode: Bool
    private let commands: JavaCommandCheck

    /// Prepares the checks for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        isTestCode = JavaSyntax.isTestPath(tree.file.relativePath(under: tree.context.repoRoot))
        commands = JavaCommandCheck(tree: tree)
    }

    /// Checks one node for each smell it can have.
    ///
    /// - Parameter node: A node.
    /// - Returns: Its findings; usually none.
    func findings(at node: Node) -> [Finding] {
        switch node.nodeType {
        case JavaNode.methodInvocation: [printStackTrace(node), xmlFactory(node), commands.finding(node)]
            .compactMap { $0 }
        case JavaNode.objectCreation: [commands.finding(node)].compactMap { $0 }
        default: []
        }
    }

    /// Flags `printStackTrace()`, or printing a stack trace to `System.out` or `System.err`, outside tests.
    ///
    /// - Parameter call: A method call.
    /// - Returns: Its finding, or `nil`.
    private func printStackTrace(_ call: Node) -> Finding? {
        guard !isTestCode, text(call.child(byFieldName: "name")) == "printStackTrace" else { return nil }
        let arguments = call.child(byFieldName: "arguments").map(TreeWalk.namedChildren) ?? []
        guard arguments.isEmpty || arguments.count == 1 && Self.printStreams.contains(text(arguments[0]) ?? "")
        else { return nil }
        return tree.finding("java-print-stack-trace", at: call,
                            "printStackTrace() writes to stderr silently; use a logger instead.")
    }

    /// Flags an XML factory created in a method that never turns off DTDs or external entities.
    ///
    /// - Parameter call: A method call.
    /// - Returns: Its finding, or `nil`.
    private func xmlFactory(_ call: Node) -> Finding? {
        guard let factory = text(call.child(byFieldName: "object")),
              Self.xmlFactories.contains(String(factory.split(separator: ".").last ?? "")),
              Self.factoryMethods.contains(text(call.child(byFieldName: "name")) ?? ""),
              tree.text(of: JavaScope.enclosing(call))?.range(of: Self.hardening, options: .regularExpression) == nil
        else { return nil }
        return tree.finding("java-xxe", at: call,
                            factory + " is created without turning off DTDs or external entities in the same method, "
                                + "so a document can read local files or reach internal hosts (XXE); set "
                                + "disallow-doctype-decl, or the factory's external-entity and DTD settings, to off.")
    }

    /// Reads an optional node's source text.
    ///
    /// - Parameter node: The node, if any.
    /// - Returns: Its text, or `nil` without a node.
    private func text(_ node: Node?) -> String? {
        node.flatMap { tree.text(of: $0) }
    }
}

/// Finds the code a check reads around a node.
enum JavaScope {
    /// The declarations whose body is a method's own code: methods and constructors, but not lambdas inside them.
    private static let owners = JavaNode.constructors.union([JavaNode.methodDeclaration])

    /// Finds the method or constructor around a node, or failing that, the type or file it sits in, such as for a
    /// field's initializer.
    ///
    /// - Parameter node: A node.
    /// - Returns: The enclosing method, type body, or root.
    static func enclosing(_ node: Node) -> Node {
        var current = node
        while let parent = current.parent {
            if owners.contains(parent.nodeType ?? "") || parent.nodeType == JavaNode.classBody { return parent }
            current = parent
        }
        return current
    }
}

