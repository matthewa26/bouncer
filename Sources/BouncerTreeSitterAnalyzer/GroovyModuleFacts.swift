import Foundation
import SwiftTreeSitter
import BouncerCore

/// Groovy: each class an `import` brings in, for the project pass's dependency graph; the classes, interfaces,
/// traits, and enums a file declares at the top level; the names it uses; and its structure.
///
/// Specifiers keep the form `GroovyImportResolver` looks up:
/// - a class import is its qualified name (`com.acme.billing.Invoice`), with an alias as the imported name
///   rather than part of the specifier;
/// - a static import keeps its keyword (`static com.acme.Util.helper`, `static com.acme.Util.*`), so the resolver
///   can map it to its class's file;
/// - a wildcard import (`com.acme.billing.*`) is one import per capitalized name the file uses that no other
///   import or declaration in the file accounts for (`com.acme.billing.Ledger`), so it links only to the classes
///   the file really uses from that package. Names it doesn't use, and names from packages outside the project,
///   resolve to nothing.
///
/// The file's own `package` isn't recorded: the resolver reads it from each file it indexes. Gradle scripts and
/// Jenkins pipelines usually have no imports, and their blocks declare nothing.
struct GroovyModuleFacts: ModuleFactsExtractor {
    /// The keyword a static import's specifier keeps.
    static let staticPrefix = "static "
    /// The suffix of a wildcard import.
    static let wildcardSuffix = ".*"
    /// The node types whose identifiers name packages rather than things the file uses.
    private static let packageNodes: Set<String> = ["groovy_import", "groovy_package"]

    /// Extracts Groovy imports, exports, references, and structure.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The file's imports, its top-level types as exports, the names it uses, and its structure.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        let declared = GroovyTypeDeclarations.find(in: root, text: text)
        let exports = declared.map { ExportFact(name: $0.header.name, line: TreeWalk.line($0.node)) }
        let references = Self.references(in: root, text: text)
        let statements = TreeWalk.namedChildren(root).compactMap { GroovyImport($0, text: text) }
        let imports = Self.imports(statements, used: references.subtracting(exports.map(\.name)))
        let structure = TreeWalk.structure(GroovyStructure.self, root: root, text: text)
        return ModuleFacts(imports: imports, exports: exports, references: references.sorted(), structure: structure)
    }

    /// Turns import statements into import facts, expanding each wildcard over the names it can account for.
    ///
    /// - Parameters:
    ///   - statements: The file's imports, in order.
    ///   - used: The names the file uses, without those it declares.
    /// - Returns: One fact per class import, per static import, and per name a wildcard may supply.
    static func imports(_ statements: [GroovyImport], used: Set<String>) -> [ImportFact] {
        let named = Set(statements.filter { !$0.isWildcard }.map(\.importedName))
        let candidates = used.subtracting(named).filter(FactText.isProjectTypeCandidate).sorted()
        return statements.flatMap { statement in
            guard statement.isWildcard, !statement.isStatic else { return [statement.fact] }
            return candidates.map {
                ImportFact(specifier: statement.name + "." + $0, line: statement.line, names: [$0])
            }
        }
    }

    /// Lists the names a file uses: every identifier outside its `package` and `import` statements, with a
    /// dotted interpolation such as `$order.total` split into its names.
    ///
    /// - Parameters:
    ///   - node: The subtree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The distinct names.
    static func references(in node: Node, text: (Node) -> String?) -> Set<String> {
        if packageNodes.contains(node.nodeType ?? "") { return [] }
        if node.nodeType == "identifier" {
            return Set(text(node).map { $0.split(separator: ".").map(String.init) } ?? [])
        }
        return TreeWalk.namedChildren(node).reduce(into: Set<String>()) {
            $0.formUnion(references(in: $1, text: text))
        }
    }
}

/// One Groovy `import` statement.
struct GroovyImport {
    /// The keyword the grammar reads as an import's modifier when it's static.
    private static let staticKeyword = "static"

    /// The qualified name, without a wildcard's `.*`.
    let name: String
    /// The alias after `as`, if any.
    let alias: String?
    /// Whether it's `import static`.
    let isStatic: Bool
    /// Whether it ends in `.*`.
    let isWildcard: Bool
    /// The statement's line.
    let line: Int

    /// Reads an import statement.
    ///
    /// - Parameters:
    ///   - node: Any top-level node.
    ///   - text: Reads a node's source text.
    /// - Returns: `nil` unless the node is an import with a name.
    init?(_ node: Node, text: (Node) -> String?) {
        guard node.nodeType == "groovy_import",
              let name = node.child(byFieldName: "import").flatMap(text) else { return nil }
        let children = TreeWalk.namedChildren(node)
        self.name = name.filter { !$0.isWhitespace }
        alias = node.child(byFieldName: "import_alias").flatMap(text)
        isStatic = children.contains { $0.nodeType == "modifier" && text($0) == Self.staticKeyword }
        isWildcard = children.contains { $0.nodeType == "wildcard_import" }
        line = TreeWalk.line(node)
    }

    /// The name the import brings into the file: its alias, or the last segment of its name.
    var importedName: String {
        alias ?? name.split(separator: ".").last.map(String.init) ?? name
    }

    /// The import as a fact, with its static keyword and wildcard kept in the specifier.
    var fact: ImportFact {
        let specifier = (isStatic ? GroovyModuleFacts.staticPrefix : "") + name
            + (isWildcard ? GroovyModuleFacts.wildcardSuffix : "")
        return ImportFact(specifier: specifier, line: line, names: [isWildcard ? "*" : importedName])
    }
}

/// Collects Groovy structure facts: classes (abstract or not), interfaces, traits, and enums with their
/// supertypes, fields, and methods; methods and script functions with bodies, with their parameters; and `switch`
/// subjects.
///
/// Types come from `GroovyTypeDeclarations`, block by block, since the grammar nests a trait's or an enum's body
/// under a call rather than under the declaration; each body is remembered so its methods get the right owner.
/// Constructors aren't recorded: the grammar reads them as calls.
final class GroovyStructure: StructureCollector {
    /// The node type of a body: a type's, a method's, or a closure's.
    private static let body = "closure"
    /// The node types that may declare types directly: the file, and any body.
    private static let blocks: Set<String> = ["source_file", body]
    /// The node types of a method: one with a body, and an abstract or interface one without.
    private static let methodTypes: Set<String> = ["function_definition", "function_declaration"]
    /// The type written for an untyped declaration.
    private static let untyped = "def"
    /// The modifier that makes a field a class's rather than an instance's.
    private static let staticModifier = "static"
    /// The keyword the grammar reads as the function of a call when it opens a `throw` statement.
    private static let throwKeyword = "throw"

    /// The type each body belongs to, by the body closure's byte range.
    private var owners: [Range<UInt32>: String] = [:]

    /// Records a declaration by its node type.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - owner: The enclosing type's name, if any.
    /// - Returns: A type body's type, for its methods; otherwise `owner`.
    override func record(_ node: Node, owner: String?) -> String? {
        let type = node.nodeType ?? ""
        if Self.blocks.contains(type) { recordTypes(in: node) }
        if type == "function_definition" { recordFunction(node, owner: owner) }
        if type == "switch_statement" { addSwitch(node.child(byFieldName: "value"), node) }
        return type == Self.body ? owners[node.byteRange] ?? owner : owner
    }

    /// Records the types declared directly in a block, and remembers each one's body.
    ///
    /// - Parameter block: The source file or a closure.
    private func recordTypes(in block: Node) {
        for declaration in GroovyTypeDeclarations.find(in: block, text: text) {
            let header = declaration.header
            let body = declaration.body.map(TreeWalk.namedChildren) ?? []
            add(TypeFact(name: header.name, line: TreeWalk.line(declaration.node), kind: header.kind,
                         members: members(header, body: body)))
            if let range = declaration.body?.byteRange { owners[range] = header.name }
        }
    }

    /// Reads a type's supertypes, instance fields, and methods, noting which methods are empty or only throw.
    ///
    /// - Parameters:
    ///   - header: The type's header.
    ///   - body: Its body's statements.
    /// - Returns: Its members.
    private func members(_ header: GroovyTypeHeader, body: [Node]) -> TypeMembers {
        var members = TypeMembers(supertypes: header.supertypes)
        members.fields = body.filter { $0.nodeType == "declaration" }.compactMap(fieldFact)
        for method in body where Self.methodTypes.contains(method.nodeType ?? "") {
            guard let name = functionName(method) else { continue }
            Self.addMethod(name, body: method.child(byFieldName: "body").flatMap(classify), to: &members)
        }
        return members
    }

    /// Reads an instance field as `name:Type`, or `name` when it's declared with `def`.
    ///
    /// - Parameter node: A `declaration` in a type's body.
    /// - Returns: The field, or `nil` for a static one.
    private func fieldFact(_ node: Node) -> String? {
        let modifiers = TreeWalk.namedChildren(node).filter { $0.nodeType == "modifier" }.compactMap(text)
        guard !modifiers.contains(Self.staticModifier), let name = field(node, "name") else { return nil }
        return FactText.member(name, type: written(field(node, "type")))
    }

    /// Classifies a method body: empty, only a `throw`, or neither.
    ///
    /// - Parameter body: The body's closure.
    /// - Returns: `.empty`, `.refused`, or `nil`.
    private func classify(_ body: Node) -> MethodBody? {
        let statements = TreeWalk.namedChildren(body).filter { $0.nodeType != "comment" }
        if statements.isEmpty { return .empty }
        let isThrow = statements.first.flatMap { $0.child(byFieldName: "function") }.flatMap(text) == Self.throwKeyword
        return statements.count == 1 && isThrow ? .refused : nil
    }

    /// Records a method or script function with its parameters and return type.
    ///
    /// - Parameters:
    ///   - node: The `function_definition`.
    ///   - owner: The enclosing type, for a method.
    private func recordFunction(_ node: Node, owner: String?) {
        let list = node.child(byFieldName: "parameters").map(TreeWalk.namedChildren) ?? []
        let parameters = list.filter { $0.nodeType == "parameter" }.compactMap { parameter in
            field(parameter, "name").map { FactText.member($0, type: written(field(parameter, "type"))) }
        }
        addFunction(functionName(node), node, parameters: parameters, owner: owner,
                    returns: written(field(node, "type")))
    }

    /// Reads a method's name, unquoting a string name such as Spock's `def "adds two numbers"()`.
    ///
    /// - Parameter node: The method.
    /// - Returns: Its name, or `nil`.
    private func functionName(_ node: Node) -> String? {
        field(node, "function").map(TreeWalk.unquote)
    }

    /// Drops `def`, which declares no type.
    ///
    /// - Parameter type: A written type, or `nil`.
    /// - Returns: The type, or `nil` for `def` or none.
    private func written(_ type: String?) -> String? {
        type == Self.untyped ? nil : type
    }
}
