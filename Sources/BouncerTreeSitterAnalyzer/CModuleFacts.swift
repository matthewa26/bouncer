import SwiftTreeSitter
import BouncerCore

/// C and C++: each `#include`, for the project pass's dependency graph, and the file's types and functions.
///
/// A quoted include keeps its path (`util/log.h`) and a system include its angle brackets (`<stdio.h>`), the same
/// specifiers `ObjCModuleFacts` records, so the resolver tells local headers from the system's.
struct CModuleFacts: ModuleFactsExtractor {
    /// Extracts C and C++ includes and structure.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The file's includes, types, functions, and `switch` subjects; C has no explicit exports.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        let imports = TreeWalk.imports(in: root) { node in
            node.nodeType == CNode.include ? ObjCModuleFacts.specifier(of: node, text: text).map { [$0] } ?? [] : []
        }
        return ModuleFacts(imports: imports, structure: TreeWalk.structure(CStructure.self, root: root, text: text))
    }
}

/// Collects C and C++ structure facts: structs, unions, enums, and classes with their base classes, fields, and
/// methods (a pure virtual method makes a class abstract), and functions with their parameters, a method defined
/// out of line (`void Widget::resize(int n)`) owned by the class it names.
final class CStructure: StructureCollector {
    /// Each type specifier's kind.
    private static let kinds: [String: TypeKind] = [
        CNode.classSpecifier: .class, "struct_specifier": .struct, "union_specifier": .other, "enum_specifier": .enum
    ]
    /// The names a base class is written with.
    private static let baseTypes: Set<String> = ["type_identifier", "qualified_identifier", "template_type"]
    /// Where C++ keeps declarators; its reading of them covers C's too.
    private let declarations = TreeSitterLanguageSpec.cppDeclarations

    /// Records a declaration by its node type.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - owner: The enclosing class's name, if any.
    /// - Returns: A type's own name, for its methods; otherwise `owner`.
    override func record(_ node: Node, owner: String?) -> String? {
        switch node.nodeType {
        case let type? where Self.kinds[type] != nil && node.child(byFieldName: "body") != nil:
            return recordType(node) ?? owner
        case CNode.functionDefinition: recordFunction(node, owner: owner)
        case CNode.switchStatement: addSwitch(node.child(byFieldName: "condition"), node)
        default: break
        }
        return owner
    }

    /// Records a type with its kind, base classes, fields, and methods.
    ///
    /// - Parameter node: The type specifier.
    /// - Returns: The type's name, or `nil` for an anonymous one.
    private func recordType(_ node: Node) -> String? {
        guard let name = field(node, "name"), let kind = Self.kinds[node.nodeType ?? ""] else { return nil }
        let members = node.child(byFieldName: "body").map(declarations.members(of:)) ?? []
        let methods = members.filter(declarations.isMethod)
        var facts = TypeMembers(supertypes: baseClasses(of: node))
        facts.fields = members.flatMap { declarations.fieldNames(of: $0, text: text) ?? [] }
        addMethods(methods, to: &facts)
        let isAbstract = methods.contains(where: isPureVirtual)
        add(TypeFact(name: name, line: TreeWalk.line(node), kind: isAbstract ? .abstractClass : kind, members: facts))
        return name
    }

    /// Notes each method's name, and whether its body is empty or only throws.
    ///
    /// - Parameters:
    ///   - methods: The class's methods.
    ///   - facts: The class's members so far.
    private func addMethods(_ methods: [Node], to facts: inout TypeMembers) {
        for method in methods {
            declarations.name(of: method, text: text).map { Self.addMethod($0, body: classify(method), to: &facts) }
        }
    }

    /// Lists a class's base classes, without template arguments or namespaces.
    ///
    /// - Parameter node: The class or struct.
    /// - Returns: The base classes' names.
    private func baseClasses(of node: Node) -> [String] {
        let clause = TreeWalk.namedChildren(node).first { $0.nodeType == "base_class_clause" }
        return (clause.map(TreeWalk.namedChildren) ?? []).filter { Self.baseTypes.contains($0.nodeType ?? "") }
            .compactMap(text).map(CDeclarationSpec.plainTypeName)
    }

    /// Classifies a method's body: empty, only throwing, or neither. A pure virtual method refuses, as an abstract
    /// method that only throws does, so overriding it with an empty body isn't refusing what it inherits; any other
    /// declaration without a body is neither.
    ///
    /// - Parameter method: The method.
    /// - Returns: Its classification.
    private func classify(_ method: Node) -> MethodBody? {
        if isPureVirtual(method) { return .refused }
        guard let body = method.child(byFieldName: "body") else { return nil }
        let statements = TreeWalk.namedChildren(body).filter { $0.nodeType != "comment" }
        return Self.classify(statements, throwType: "throw_statement")
    }

    /// Reports whether a method is pure virtual, declared `= 0`.
    ///
    /// - Parameter method: The method.
    /// - Returns: Whether it has no implementation in its class.
    private func isPureVirtual(_ method: Node) -> Bool {
        let written = text(method)?.filter { !$0.isWhitespace } ?? ""
        return written.hasSuffix("=0;")
    }

    /// Records a function with its parameter names, owned by its enclosing class or, defined out of line, the
    /// class its name is qualified with.
    ///
    /// - Parameters:
    ///   - node: The function definition.
    ///   - owner: The enclosing class, if any.
    private func recordFunction(_ node: Node, owner: String?) {
        guard declarations.definesFunction(node) else { return }
        let qualified = declarations.innermostDeclarator(of: node)
            .flatMap { $0.nodeType == "qualified_identifier" ? field($0, "scope") : nil }
        let type = owner ?? qualified.map(CDeclarationSpec.plainTypeName)
        let name = declarations.name(of: node, text: text)
        addFunction(name == CDeclarationSpec.constructorName ? type.map { $0 + ".init" } : name, node,
                    parameters: parameterNames(of: node), owner: type, returns: field(node, "type"))
    }

    /// Lists a function's parameter names, leaving out unnamed ones such as `void`.
    ///
    /// - Parameter node: The function definition.
    /// - Returns: The names.
    private func parameterNames(of node: Node) -> [String] {
        (declarations.parameters(of: node) ?? []).compactMap { parameter -> String? in
            guard parameter.child(byFieldName: declarations.declaratorField) != nil else { return nil }
            return declarations.innermostDeclarator(of: parameter).flatMap(text)
        }
    }
}
