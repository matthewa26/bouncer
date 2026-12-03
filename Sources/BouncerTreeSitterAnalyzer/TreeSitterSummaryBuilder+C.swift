import SwiftTreeSitter
import BouncerCore

/// C++'s visibility: a member takes its class's `public:`, `protected:`, or `private:` section, a test macro's
/// function is the test runner's, and a member defined out of line was declared, and documented, in its class.
extension TreeSitterSummaryBuilder {
    /// The macros that declare a GoogleTest or Catch2 test, whose function only the test runner calls.
    static let testMacroNames = CNode.catchBlockMacros.union(
        ["TEST", "TEST_F", "TEST_P", "TYPED_TEST", "TYPED_TEST_P", "FRIEND_TEST"]
    )

    /// Reads a C++ declaration's visibility where it differs from a C function's, which is public unless `static`.
    ///
    /// - Parameters:
    ///   - node: The function node.
    ///   - name: Its resolved name.
    /// - Returns: The member's section, `.private` for a test or a function in an anonymous namespace, `.internal`
    ///   for a method defined out of line, or `nil` for a plain C function.
    func cFamilyVisibility(_ node: Node, name: String) -> DeclarationVisibility? {
        if Self.testMacroNames.contains(name) || isInAnonymousNamespace(node) { return .private }
        guard let declarations = spec.cDeclarations, declarations.cPlusPlus.namesSpecialMembers else { return nil }
        if let section = memberSection(of: declarationAnchor(of: node)) { return section }
        let qualified = declarations.cPlusPlus.qualifiedNameFields
        let declarator = declarations.innermostDeclarator(of: node)
        return declarator.map { qualified[$0.nodeType ?? ""] != nil } == true ? .internal : nil
    }

    /// Reads a class member's section: the access specifier before it, or the class's default.
    ///
    /// - Parameter member: The member, or the template wrapping it.
    /// - Returns: Its visibility, or `nil` outside a class body.
    private func memberSection(of member: Node) -> DeclarationVisibility? {
        guard let body = member.parent, body.nodeType == CNode.fieldList else { return nil }
        var previous = member.previousNamedSibling
        while let sibling = previous, sibling.nodeType != CNode.accessSpecifier {
            previous = sibling.previousNamedSibling
        }
        let section = previous.flatMap(text) ?? (body.parent?.nodeType == CNode.classSpecifier ? "private" : "public")
        if section.hasPrefix("public") { return .public }
        return section.hasPrefix("protected") ? .internal : .private
    }

    /// Reports whether a function sits in an anonymous namespace, which keeps it to its file.
    ///
    /// - Parameter node: The function.
    /// - Returns: Whether an enclosing namespace has no name.
    private func isInAnonymousNamespace(_ node: Node) -> Bool {
        var current = node.parent
        while let ancestor = current {
            if ancestor.nodeType == "namespace_definition", ancestor.child(byFieldName: "name") == nil { return true }
            current = ancestor.parent
        }
        return false
    }
}
