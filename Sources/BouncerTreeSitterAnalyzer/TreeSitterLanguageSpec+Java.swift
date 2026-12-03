import SwiftTreeSitter
import CTreeSitterJava

/// Java's grammar node types, for `.java` files.
///
/// Functions are methods (an abstract or interface method has no body and isn't measured), constructors, a record's
/// compact constructor, and lambdas (`lambda_expression`), measured as nested functions that are anonymous; both
/// kinds of constructor are named `constructor`. Types are classes, interfaces, enums, records, and annotation types;
/// an anonymous class (`new Runnable() { … }`) isn't a type of its own, but its methods are measured, as private
/// ones. Branches are `if_statement` (an `else if` is an `if_statement` in the `alternative` field), the four loops
/// (`for (x : xs)` is `enhanced_for_statement`), each `case` of a classic or arrow `switch`
/// (`switch_block_statement_group` and `switch_rule`, whose `default` isn't a branch), a pattern case's `when` guard,
/// `catch_clause`, and `ternary_expression`; `&&` and `||` are `binary_expression`s.
extension TreeSitterLanguageSpec {
    /// The Java grammar's node types and conventions; a method without an access modifier is package-private.
    public static let java = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_java()),
        coreLanguage: .java,
        functionNodeTypes: JavaNode.functions,
        classNodeTypes: JavaNode.types,
        importNodeTypes: [JavaNode.importDeclaration],
        decisionNodeTypes: JavaNode.decisions,
        logicalOperatorNodeType: JavaNode.binaryExpression,
        switchNodeTypes: [JavaNode.switchExpression],
        switchBranchNodeTypes: JavaNode.cases,
        functionNamePattern: "^[a-z][A-Za-z0-9]*$",
        typeNamePattern: "^[A-Z][A-Za-z0-9]*$",
        documentationStyle: .groovydoc,
        visibilityConvention: .accessModifier,
        quality: .java,
        moduleFacts: JavaModuleFacts(),
        deadCode: JavaDeadCode(),
        nonMemberNodeTypes: JavaNode.comments,
        smells: JavaSmells(),
        roles: JavaRoles(),
        omittedAccess: .internal
    )
}

/// Tells apart a Java `case` from a `default`, and names constructors.
///
/// A `case` and a `default` are both a `switch_block_statement_group` or a
/// `switch_rule`, so only one whose label starts with `case` is a branch. A constructor's own name is its class's, so
/// it's measured as `constructor`, which the camelCase naming rule accepts.
struct JavaRoles: NodeRoles { // bouncer:disable-line lack-of-cohesion -- each method answers one protocol question

    /// The name every constructor is measured under.
    static let constructorName = "constructor"

    /// Java's roles don't depend on the file.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: These roles.
    func forFile(named name: String) -> NodeRoles { self }

    /// Reports whether a node is a function: every function node type is one.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: `true`.
    func isFunction(_ node: Node, text: (Node) -> String?) -> Bool { true }

    /// Reports whether a node is a type: every type node type is one.
    ///
    /// - Parameters:
    ///   - node: A type declaration.
    ///   - text: Reads a node's source text.
    /// - Returns: `true`.
    func isType(_ node: Node, text: (Node) -> String?) -> Bool { true }

    /// Names a constructor `constructor`, and leaves every other function to its `name` field.
    ///
    /// - Parameters:
    ///   - node: The function.
    ///   - text: Reads a node's source text.
    /// - Returns: `constructor`, or `nil`.
    func functionName(of node: Node, text: (Node) -> String?) -> String? {
        JavaNode.constructors.contains(node.nodeType ?? "") ? Self.constructorName : nil
    }

    /// Every Java function keeps its body in its `body` field.
    ///
    /// - Parameter node: The function.
    /// - Returns: `nil`.
    func functionBody(of node: Node) -> Node? { nil }

    /// Lists the parameters of a function without a `parameters` field, which is a compact constructor: it has none.
    ///
    /// - Parameter node: The function.
    /// - Returns: No parameters.
    func parameters(of node: Node) -> [Node]? { [] }

    /// Every Java type keeps its name in its `name` field.
    ///
    /// - Parameters:
    ///   - node: The type.
    ///   - text: Reads a node's source text.
    /// - Returns: `nil`.
    func typeName(of node: Node, text: (Node) -> String?) -> String? { nil }

    /// Every Java type keeps its body in its `body` field.
    ///
    /// - Parameter node: The type.
    /// - Returns: `nil`.
    func typeBody(of node: Node) -> Node? { nil }

    /// Reports whether a switch case is a branch: any but a `default` one.
    ///
    /// - Parameters:
    ///   - node: A decision or case node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count it.
    func isBranch(_ node: Node, text: (Node) -> String?) -> Bool {
        guard JavaNode.cases.contains(node.nodeType ?? "") else { return true }
        let label = TreeWalk.namedChildren(node).first { $0.nodeType == JavaNode.switchLabel }
        return !(label.flatMap(text)?.hasPrefix(JavaNode.defaultKeyword) ?? false)
    }
}
