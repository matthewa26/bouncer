import SwiftTreeSitter

/// What `ParseQuality` counts as one declaration in a C or C++ file.
///
/// C and C++ wrap declarations in `#ifdef` blocks, include guards, namespaces, and `extern "C" { … }`, so those are
/// opened rather than counted whole; a macro call standing alone (`DEFINE_HANDLER(x)`, Catch2's
/// `TEST_CASE(…) { … }`) isn't a declaration; and a lone macro name the grammar can't place
/// (`API_EXPORT int f(void)`) leaves the declaration around it intact.
struct ParseUnitSpec: Sendable {
    /// Nodes whose children are declarations, such as `preproc_ifdef` and `namespace_definition`.
    var containerNodeTypes: Set<String> = []
    /// Top-level nodes that aren't declarations, such as a macro call parsed as an `expression_statement`.
    var nonDeclarationNodeTypes: Set<String> = []
    /// The names an error node may hold and still be a macro the grammar couldn't place, such as `identifier`.
    var macroNameNodeTypes: Set<String> = []
}

/// What C++ adds to C's declarations, all left empty or off for C and Objective-C.
struct CPlusPlusDeclarators: Sendable {
    /// Declarators that hold the next declarator as a plain child rather than in the `declarator` field, such as
    /// the `&` and `&&` reference declarators.
    var unfieldedDeclaratorNodeTypes: Set<String> = []
    /// Declarators that name a function whole, though they hold another declarator, such as `operator bool()`.
    var terminalDeclaratorNodeTypes: Set<String> = []
    /// Declarators that qualify a name, mapped to the field holding the name, such as `Widget::resize`.
    var qualifiedNameFields: [String: String] = [:]
    /// Functions without a name, whose `declarator` field holds only their parameters, such as lambdas.
    var anonymousFunctionNodeTypes: Set<String> = []
    /// Whether a constructor and a destructor are named `constructor` and `destructor`.
    var namesSpecialMembers = false
    /// Whether a field declaration whose declarator is a function declares a method, as `void run();` does.
    var declaresMethodsAsFields = false
}

/// C++ declaration names: a qualified definition's own name (`resize` in `Widget::resize`), and a constructor and
/// destructor named by their role, so the rules that skip initializers recognize them.
extension CDeclarationSpec {
    /// The name a constructor is measured under.
    static let constructorName = "constructor"
    /// The name a destructor is measured under.
    static let destructorName = "destructor"
    /// The declarator node of a destructor's `~Widget`.
    private static let destructorNodeType = "destructor_name"

    /// Reads the name a declarator declares, without its qualifier, naming a constructor or destructor by its role.
    ///
    /// - Parameters:
    ///   - declarator: The innermost declarator.
    ///   - node: The declaration, for the class a member is defined inside.
    ///   - text: Reads a node's source text.
    /// - Returns: The name, or `nil` if it can't be read.
    func declaredName(_ declarator: Node, in node: Node, text: (Node) -> String?) -> String? {
        let (named, scope) = unqualified(declarator, text: text)
        guard let name = text(named) else { return nil }
        guard cPlusPlus.namesSpecialMembers else { return name }
        if named.nodeType == Self.destructorNodeType { return Self.destructorName }
        let owner = scope.map(Self.plainTypeName) ?? enclosingTypeName(of: node, text: text)
        return name == owner ? Self.constructorName : name
    }

    /// Follows a qualified declarator to the name it qualifies, as `Widget::resize` to `resize`.
    ///
    /// - Parameters:
    ///   - declarator: The innermost declarator.
    ///   - text: Reads a node's source text.
    /// - Returns: The name's node, and the innermost scope written before it, such as `Widget`, if any.
    private func unqualified(_ declarator: Node, text: (Node) -> String?) -> (name: Node, scope: String?) {
        var current = declarator, scope: String?
        while let field = cPlusPlus.qualifiedNameFields[current.nodeType ?? ""],
              let inner = current.child(byFieldName: field) {
            scope = current.child(byFieldName: "scope").flatMap(text) ?? scope
            current = inner
        }
        return (current, scope)
    }

    /// Names the class a member is declared inside, through any template wrapper.
    ///
    /// - Parameters:
    ///   - node: The member.
    ///   - text: Reads a node's source text.
    /// - Returns: The class's name, or `nil` outside one.
    func enclosingTypeName(of node: Node, text: (Node) -> String?) -> String? {
        var parent = node.parent
        while let wrapper = parent, memberWrapperNodeTypes.contains(wrapper.nodeType ?? "") { parent = wrapper.parent }
        guard let list = parent, list.nodeType == "field_declaration_list" else { return nil }
        return list.parent?.child(byFieldName: "name").flatMap(text).map(Self.plainTypeName)
    }

    /// Names the fields a C++ field declaration declares: each declarator's name, as `next` in `Node *next, *prev;`.
    ///
    /// - Parameters:
    ///   - member: A class member.
    ///   - text: Reads a node's source text.
    /// - Returns: The names (none for a method declaration), or `nil` for a grammar whose fields this doesn't read.
    func fieldNames(of member: Node, text: (Node) -> String?) -> [String]? {
        guard cPlusPlus.declaresMethodsAsFields, fieldMemberNodeTypes.contains(member.nodeType ?? "") else {
            return nil
        }
        guard !isMethod(member) else { return [] }
        let declarators = (0..<member.childCount).filter { member.fieldNameForChild(at: $0) == declaratorField }
            .compactMap { member.child(at: $0) }
        return declarators.compactMap { text(innermost(declarator: $0)) }
    }

    /// Follows a declarator through the declarators it wraps, as `*next` to `next`.
    ///
    /// - Parameter declarator: The outermost declarator.
    /// - Returns: The innermost one.
    private func innermost(declarator: Node) -> Node {
        var innermost = declarator
        while let inner = innerDeclarator(of: innermost) { innermost = inner }
        return innermost
    }

    /// Reports whether a type's body belongs to a struct, union, or enum rather than a class.
    ///
    /// - Parameter body: The type's body, or for Objective-C the type node itself.
    /// - Returns: Whether it's a value type.
    func isValueType(_ body: Node) -> Bool {
        [body, body.parent].contains { valueTypeNodeTypes.contains($0?.nodeType ?? "") }
    }

    /// Drops a type name's namespace and template arguments, as `ui::Box<T>` is `Box`.
    ///
    /// - Parameter name: The name as written.
    /// - Returns: The plain name.
    static func plainTypeName(_ name: String) -> String {
        let plain = name.split(separator: "<", maxSplits: 1).first.map(String.init) ?? name
        return plain.split(separator: ":").last.map(String.init) ?? plain
    }

    /// Reports whether a `function_definition` defines a function: a function declarator (or a conversion operator)
    /// declares it, and no macro call is glued to that declarator, as when the grammar reads
    /// `DECLARE(a) DECLARE(b) int f(void) { … }` as one definition named `DECLARE`.
    ///
    /// - Parameter node: The definition.
    /// - Returns: Whether to measure it.
    func definesFunction(_ node: Node) -> Bool {
        guard let declarator = functionDeclarator(of: node) else {
            return node.child(byFieldName: declaratorField)?.nodeType == "operator_cast"
        }
        return !TreeWalk.namedChildren(declarator).contains { $0.nodeType == "call_expression" }
    }
}
