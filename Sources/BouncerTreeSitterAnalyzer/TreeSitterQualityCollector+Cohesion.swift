import SwiftTreeSitter
import BouncerRules

/// A class body's methods, fields, and `this.x` references, from which `structure(of:body:complexity:)`
/// builds LCOM4 and the other cohesion measures.
extension TreeSitterQualityCollector {
    /// Reads one class member as an instance method, if it is one. A method named by a sentence, as a Spock feature
    /// method is, is a test the runner calls, not part of the class's interface, so it isn't one.
    ///
    /// - Parameter member: A class-body member node.
    /// - Returns: The method's name and node: a method, or a field holding a function.
    func method(from member: Node) -> (name: String, node: Node)? {
        guard let type = member.nodeType, !isStatic(member), let cohesion = quality.cohesion else { return nil }
        if cohesion.methodNodeTypes.contains(type) {
            let name = ownName(of: member)
            return name.isEmpty || name.contains(" ") ? nil : (name, member)
        }
        guard let nameField = cohesion.fieldNameFields[type], let value = member.child(byFieldName: "value"),
              spec.isFunction(value, text: text) else { return nil }
        return member.child(byFieldName: nameField).flatMap(text).map { ($0, value) }
    }

    /// Counts a class's methods (excluding initializers) and fields, where the language declares fields.
    ///
    /// - Parameter body: The class body node.
    /// - Returns: The class's shape, or `nil` without a cohesion spec that names field declarations.
    func shape(of body: Node) -> TypeShape? {
        if let declarations = spec.cDeclarations { return memberShape(of: body, declarations: declarations) }
        guard let cohesion = quality.cohesion, !cohesion.fieldNameFields.isEmpty else { return nil }
        let members = (0..<body.namedChildCount).compactMap { body.namedChild(at: $0) }
        let methods = members.compactMap(method(from:)).filter { !quality.initializerNames.contains($0.name) }
        let fields = members.filter { member in
            cohesion.fieldNameFields[member.nodeType ?? ""] != nil && !holdsFunction(member)
        }
        return TypeShape(methodCount: methods.count, fieldCount: fields.count, isClass: true)
    }

    /// Counts an Objective-C type's methods (excluding initializers) and its properties and instance variables, or a
    /// C or C++ type's methods and fields; a struct, union, or enum isn't a class.
    ///
    /// - Parameters:
    ///   - type: The type node, which holds its members.
    ///   - declarations: Where the grammar keeps members.
    /// - Returns: The type's shape.
    private func memberShape(of type: Node, declarations: CDeclarationSpec) -> TypeShape {
        let members = declarations.members(of: type)
        let methods = members.filter(declarations.isMethod)
            .filter { !quality.initializerNames.contains(ownName(of: $0)) }
        let fields = members.filter { declarations.fieldMemberNodeTypes.contains($0.nodeType ?? "") }
            .filter { !declarations.isMethod($0) }
        return TypeShape(
            methodCount: methods.count, fieldCount: fields.count, isClass: !declarations.isValueType(type)
        )
    }

    /// Lists a class body's members: its named children, or an Objective-C type's declared members.
    ///
    /// - Parameter body: The class body (for Objective-C, the type node itself).
    /// - Returns: The member nodes.
    func classMembers(of body: Node) -> [Node] {
        spec.cDeclarations?.members(of: body) ?? namedChildren(of: body)
    }

    /// Reads a function's body: its `body` field, a C-family grammar's body block child, or one its language's roles
    /// find.
    ///
    /// - Parameter function: The function node.
    /// - Returns: The body, if it has one.
    func body(of function: Node) -> Node? {
        function.child(byFieldName: "body") ?? spec.cDeclarations?.body(of: function)
            ?? spec.roles?.functionBody(of: function)
    }

    /// Reports whether a field's value is a function, which makes it a method for these counts.
    ///
    /// - Parameter field: The field declaration.
    /// - Returns: Whether its value is a function expression.
    func holdsFunction(_ field: Node) -> Bool {
        field.child(byFieldName: "value").map { spec.isFunction($0, text: text) } ?? false
    }

    /// Collects every member name a method reaches through `this`, such as `count` in `this.count`.
    ///
    /// - Parameter node: The method node.
    /// - Returns: The referenced member names.
    func thisReferences(in node: Node) -> Set<String> {
        var names: Set<String> = thisMember(of: node).map { [$0] } ?? []
        for index in 0..<node.namedChildCount {
            guard let child = node.namedChild(at: index) else { continue }
            names.formUnion(thisReferences(in: child))
        }
        return names
    }

    /// Reads the member name from a `this.name` access.
    ///
    /// - Parameter node: Any node.
    /// - Returns: The member name if the node is a `this.name` access, otherwise `nil`.
    func thisMember(of node: Node) -> String? {
        guard let cohesion = quality.cohesion, node.nodeType == cohesion.memberAccessNodeType else { return nil }
        guard !cohesion.readsAccessText else { return memberInText(of: node, receiver: cohesion.receiverText) }
        guard node.child(byFieldName: cohesion.objectField).flatMap(text) == cohesion.receiverText else { return nil }
        return node.child(byFieldName: cohesion.propertyField).flatMap(text)
    }

    /// Reads the member name from a member access spelled only in its text, such as Groovy's `this.count.size`.
    ///
    /// - Parameters:
    ///   - node: The member access.
    ///   - receiver: The receiver it must start with, such as `this`.
    /// - Returns: The member right after the receiver, or `nil` if the access doesn't start with it.
    private func memberInText(of node: Node, receiver: String) -> String? {
        let parts = (text(node) ?? "").split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1, parts[0] == receiver else { return nil }
        return String(parts[1])
    }

    /// Reports whether a class member is declared `static`.
    ///
    /// - Parameter member: The class-body member node.
    /// - Returns: Whether one of its tokens is the `static` keyword, or a modifier node spelling or holding it.
    func isStatic(_ member: Node) -> Bool {
        guard let keyword = quality.cohesion?.staticKeyword else { return false }
        let wrapper = quality.cohesion?.modifierNodeType
        return (0..<member.childCount).compactMap { member.child(at: $0) }.contains { child in
            child.nodeType == keyword
                || (child.nodeType == wrapper && (text(child) == keyword || holds(keyword, child)))
        }
    }

    /// Reports whether a modifier node holds a keyword among others, as Java's `modifiers` holds `static`.
    ///
    /// - Parameters:
    ///   - keyword: The keyword token's type.
    ///   - wrapper: The modifier node.
    /// - Returns: Whether one of its tokens is the keyword.
    private func holds(_ keyword: String, _ wrapper: Node) -> Bool {
        (0..<wrapper.childCount).contains { wrapper.child(at: $0)?.nodeType == keyword }
    }
}
