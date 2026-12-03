import SwiftTreeSitter
import BouncerCore

/// Reads a Java file's imports, exports, references, and structure for the project pass.
///
/// Imports are written the way Groovy's are, so one resolver links both languages: `com.acme.Widget`,
/// `static com.acme.Widget.create` for a static import, and for a package wildcard (`com.acme.*`), one import per
/// capitalized name the file uses, such as `com.acme.Gadget`. Exports are the file's top-level types. Structure facts
/// list each type with its `extends` and `implements` (or an interface's `extends`), its instance fields, and its
/// methods, noting those whose body is empty or only throws; and each method and constructor with its parameters.
struct JavaModuleFacts: ModuleFactsExtractor {
    /// The declarations a reference inside isn't a use of another type.
    private static let declarations: Set<String> = [JavaNode.packageDeclaration, JavaNode.importDeclaration]

    /// Reads a Java file's module facts.
    ///
    /// - Parameters:
    ///   - root: The file's parse tree.
    ///   - text: Reads a node's source text.
    /// - Returns: Its facts.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        let exports = TreeWalk.namedChildren(root).filter { JavaNode.types.contains($0.nodeType ?? "") }
            .compactMap { type in
                type.child(byFieldName: "name").flatMap(text).map { ExportFact(name: $0, line: TreeWalk.line(type)) }
            }
        let references = Self.references(in: root, text: text)
        let statements = TreeWalk.namedChildren(root).compactMap { JavaImport($0, text: text) }
        let imports = GroovyModuleFacts.imports(statements, used: references.subtracting(exports.map(\.name)))
        let structure = TreeWalk.structure(JavaStructure.self, root: root, text: text)
        return ModuleFacts(imports: imports, exports: exports, references: references.sorted(), structure: structure)
    }

    /// Lists the names a subtree uses, outside its `package` and `import` declarations.
    ///
    /// - Parameters:
    ///   - node: The subtree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: Every identifier and type name in it.
    static func references(in node: Node, text: (Node) -> String?) -> Set<String> {
        if declarations.contains(node.nodeType ?? "") { return [] }
        if [JavaNode.identifier, JavaNode.typeIdentifier].contains(node.nodeType) {
            return Set(text(node).map { [$0] } ?? [])
        }
        return TreeWalk.namedChildren(node).reduce(into: Set<String>()) {
            $0.formUnion(references(in: $1, text: text))
        }
    }
}

/// One `import` statement in a JVM language, which `GroovyModuleFacts.imports` writes as import facts.
protocol JVMImport {
    /// The imported name as written, such as `com.acme.Widget`, without its `static` or `.*`.
    var name: String { get }
    /// The name the file uses for it: its alias, or its last segment.
    var importedName: String { get }
    /// Whether it's a `static` import of a class's members.
    var isStatic: Bool { get }
    /// Whether it imports a whole package or class with `.*`.
    var isWildcard: Bool { get }
    /// Its 1-indexed line.
    var line: Int { get }
}

extension JVMImport {
    /// The import as a fact: `static ` before a static import and `.*` after a wildcard, naming what it binds.
    var fact: ImportFact {
        let specifier = (isStatic ? GroovyModuleFacts.staticPrefix : "") + name
            + (isWildcard ? GroovyModuleFacts.wildcardSuffix : "")
        return ImportFact(specifier: specifier, line: line, names: [isWildcard ? "*" : importedName])
    }
}

/// One Java `import` declaration: a class, a static member, or a wildcard.
struct JavaImport: JVMImport {
    let name: String
    let isStatic: Bool
    let isWildcard: Bool
    let line: Int

    /// Reads an `import` declaration.
    ///
    /// - Parameters:
    ///   - node: A top-level node.
    ///   - text: Reads a node's source text.
    /// - Returns: The import, or `nil` if the node isn't one.
    init?(_ node: Node, text: (Node) -> String?) {
        guard node.nodeType == JavaNode.importDeclaration,
              let written = TreeWalk.namedChildren(node).first.flatMap(text) else { return nil }
        name = written.filter { !$0.isWhitespace }
        isStatic = (0..<node.childCount).contains { node.child(at: $0)?.nodeType == JavaNode.staticKeyword }
        isWildcard = TreeWalk.namedChildren(node).contains { $0.nodeType == "asterisk" }
        line = TreeWalk.line(node)
    }

    /// The imported name's last segment, which is what the file uses.
    var importedName: String {
        name.split(separator: ".").last.map(String.init) ?? name
    }
}

/// Collects a Java file's types and functions for the structure facts.
final class JavaStructure: StructureCollector {
    private static let kinds: [String: TypeKind] = [
        "class_declaration": .class, "interface_declaration": .interface, "enum_declaration": .enum,
        "record_declaration": .other, "annotation_type_declaration": .interface
    ]
    /// The clauses that list a type's supertypes: a class's `extends` and `implements`, and an interface's `extends`.
    private static let supertypeClauses: Set<String> = ["superclass", "super_interfaces", "extends_interfaces"]
    private static let abstractKeyword = "abstract"

    /// Records a type or function, and names the type that owns what's inside it.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - owner: The type around it, if any.
    /// - Returns: The owner for its children.
    override func record(_ node: Node, owner: String?) -> String? {
        let type = node.nodeType ?? ""
        if Self.kinds[type] != nil { return recordType(node) ?? owner }
        if JavaNode.functions.subtracting([JavaNode.lambda]).contains(type), node.child(byFieldName: "body") != nil {
            recordFunction(node, owner: owner)
        }
        if type == JavaNode.switchExpression {
            addSwitch(node.child(byFieldName: "condition")?.namedChild(at: 0), node)
        }
        return owner
    }

    /// Records a type with its kind, supertypes, and members.
    ///
    /// - Parameter node: The type's declaration.
    /// - Returns: Its name, or `nil` without one.
    private func recordType(_ node: Node) -> String? {
        guard let name = field(node, "name"), var kind = Self.kinds[node.nodeType ?? ""] else { return nil }
        if kind == .class, modifierTokens(of: node).contains(Self.abstractKeyword) { kind = .abstractClass }
        add(TypeFact(name: name, line: TreeWalk.line(node), kind: kind, members: members(of: node)))
        return name
    }

    /// Lists a type's supertypes, instance fields, and methods.
    ///
    /// - Parameter node: The type's declaration.
    /// - Returns: Its members.
    private func members(of node: Node) -> TypeMembers {
        let clauses = TreeWalk.namedChildren(node).filter { Self.supertypeClauses.contains($0.nodeType ?? "") }
        var members = TypeMembers(supertypes: clauses.flatMap(supertypes))
        let body = node.child(byFieldName: "body").map(memberNodes) ?? []
        members.fields = body.filter { $0.nodeType == JavaNode.fieldDeclaration }.flatMap(fields)
        for method in body where method.nodeType == JavaNode.methodDeclaration {
            guard let name = field(method, "name") else { continue }
            Self.addMethod(name, body: method.child(byFieldName: "body").flatMap(classify), to: &members)
        }
        return members
    }

    /// Lists a type body's members, looking inside an enum's declarations after its constants.
    ///
    /// - Parameter body: The type's body.
    /// - Returns: Its members.
    private func memberNodes(_ body: Node) -> [Node] {
        TreeWalk.namedChildren(body).flatMap { member in
            member.nodeType == "enum_body_declarations" ? TreeWalk.namedChildren(member) : [member]
        }
    }

    /// Reads the bare type names a supertype clause lists, such as `Base` from `extends Base<T>`.
    ///
    /// - Parameter clause: A `superclass`, `super_interfaces`, or `extends_interfaces` clause.
    /// - Returns: The supertypes' names.
    private func supertypes(_ clause: Node) -> [String] {
        let types = TreeWalk.namedChildren(clause).flatMap { child in
            child.nodeType == "type_list" ? TreeWalk.namedChildren(child) : [child]
        }
        return types.compactMap(text).map(FactText.typeName)
    }

    /// Lists a field declaration's instance fields as `name:Type`; a `static` one isn't an instance's.
    ///
    /// - Parameter node: A field declaration.
    /// - Returns: Its fields.
    private func fields(_ node: Node) -> [String] {
        guard !modifierTokens(of: node).contains(JavaNode.staticKeyword) else { return [] }
        let type = field(node, "type")
        return TreeWalk.namedChildren(node).filter { $0.nodeType == JavaNode.variableDeclarator }
            .compactMap { field($0, "name") }.map { FactText.member($0, type: type) }
    }

    /// Classifies a method's body: empty (comments aside), or only a `throw`.
    ///
    /// - Parameter body: The method's block.
    /// - Returns: `.empty`, `.refused`, or `nil`.
    private func classify(_ body: Node) -> MethodBody? {
        let statements = TreeWalk.namedChildren(body).filter { !JavaNode.comments.contains($0.nodeType ?? "") }
        return Self.classify(statements, throwType: JavaNode.throwStatement)
    }

    /// Records a method or constructor with its parameters and return type.
    ///
    /// - Parameters:
    ///   - node: The declaration.
    ///   - owner: The type it belongs to.
    private func recordFunction(_ node: Node, owner: String?) {
        let list = node.child(byFieldName: "parameters").map(TreeWalk.namedChildren) ?? []
        let parameters = list.filter { $0.nodeType == "formal_parameter" }.compactMap { parameter in
            field(parameter, "name").map { FactText.member($0, type: field(parameter, "type")) }
        }
        let isConstructor = JavaNode.constructors.contains(node.nodeType ?? "")
        let name = isConstructor ? (owner ?? "") + ".init" : field(node, "name")
        addFunction(name, node, parameters: parameters, owner: owner, returns: field(node, "type"))
    }

    /// Lists a declaration's modifier keywords, such as `public` and `static`.
    ///
    /// - Parameter node: The declaration.
    /// - Returns: Its modifiers' token types.
    private func modifierTokens(of node: Node) -> Set<String> {
        guard let list = TreeWalk.namedChildren(node).first(where: { $0.nodeType == JavaNode.modifiers }) else {
            return []
        }
        return Set((0..<list.childCount).compactMap { list.child(at: $0)?.nodeType })
    }
}
