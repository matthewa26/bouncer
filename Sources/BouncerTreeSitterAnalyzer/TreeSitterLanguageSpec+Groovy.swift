import SwiftTreeSitter
import TreeSitterGroovy

/// Groovy's grammar node types, for `.groovy`, `.gradle`, `.gvy`, `.gy`, and `.gsh` files and `Jenkinsfile`s.
///
/// The grammar gives one node type, `closure`, to every brace block: a real closure (`{ x -> x * 2 }`), but also a
/// class's body, a method's body, and an `if`'s, loop's, or `try`'s block. `GroovyRoles` tells them apart, so
/// functions are methods and top-level script methods (`function_definition`), constructors (a call to the class's
/// own name, followed by a block, directly in its body), and real closures, measured as nested functions that are
/// anonymous. Types are classes and interfaces (`class_definition`), plus enums and traits, which the grammar
/// doesn't know and reads as two identifiers before a block. Branches are `if_statement` (an `else if` is an
/// `if_statement` in the `else_body` field), the four loops, `switch_statement`'s `case`s (a `default` is a
/// `case` too), and `ternary_op`; `&&` and `||` are `binary_op`s, which keep their operator as a bare token.
extension TreeSitterLanguageSpec {
    /// The Groovy grammar's node types and conventions.
    public static let groovy = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_groovy()),
        coreLanguage: .groovy,
        functionNodeTypes: [GroovyNode.functionDefinition, GroovyNode.closure, GroovyNode.functionCall],
        classNodeTypes: [GroovyNode.classDefinition, GroovyNode.closure],
        importNodeTypes: ["groovy_import"],
        decisionNodeTypes: GroovyNode.decisions,
        logicalOperatorNodeType: GroovyNode.binaryOp,
        switchNodeTypes: [GroovyNode.switchStatement],
        switchBranchNodeTypes: [GroovyNode.caseClause],
        // camelCase, or a Spock feature method's sentence, named by a string (`def "adds two numbers"()`).
        functionNamePattern: "^([a-z][A-Za-z0-9]*|.*[^A-Za-z0-9_$].*)$",
        typeNamePattern: "^[A-Z][A-Za-z0-9]*$",
        documentationStyle: .groovydoc,
        visibilityConvention: .accessModifier,
        quality: .groovy,
        moduleFacts: GroovyModuleFacts(),
        nonMemberNodeTypes: GroovyNode.comments,
        smells: GroovySmells(),
        roles: GroovyRoles()
    )
}

/// Tells apart what Groovy's `closure` and `function_call` nodes are, and reads what they keep outside fields.
///
/// A `closure` is a real closure only in an expression: an argument, a value, an operand. Under a class, method,
/// `if`, loop, `try`, or `pipeline`, it's that construct's block. As a statement of its own, it's a block too (Groovy
/// rejects a bare closure there), such as a Java-style `for (x : xs)` body the grammar doesn't know, or an enum's
/// or trait's body, unless it starts on the line the statement before it ends: then it's the last argument of a
/// call without parentheses (`values.collect { … }`) that the grammar split off. In a Gradle script or a
/// Jenkinsfile, a closure passed to a call is configuration (`dependencies { … }`, `stage('Build') { steps { … } }`),
/// not code to measure.
struct GroovyRoles: NodeRoles {
    /// The name every constructor is measured under, since its own name is its class's.
    static let constructorName = "constructor"

    /// The node type the grammar gives every brace block, closure or not.
    let block = GroovyNode.closure
    /// The field naming a method, or a call's callee.
    let functionField = GroovyNode.functionField
    /// Whether the file is a Gradle script or a Jenkinsfile, whose call arguments are configuration blocks.
    var isBuildScript = false

    /// Reads whether a file is a build script.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: The roles for that file.
    func forFile(named name: String) -> NodeRoles {
        var roles = self
        roles.isBuildScript = GroovySyntax.isBuildScript(named: name)
        return roles
    }

    /// Reports whether a node is a function: any method, a constructor's call, or a real closure.
    ///
    /// - Parameters:
    ///   - node: A `function_definition`, `function_call`, or `closure`.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to measure it.
    func isFunction(_ node: Node, text: (Node) -> String?) -> Bool {
        switch node.nodeType {
        case block: isClosure(node, text: text)
        case GroovyNode.functionCall: isConstructor(node, text: text)
        default: true
        }
    }

    /// Reports whether a node is a type: any class or interface, or the block of an `enum` or `trait`.
    ///
    /// - Parameters:
    ///   - node: A `class_definition` or `closure`.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to measure it as a type.
    func isType(_ node: Node, text: (Node) -> String?) -> Bool {
        node.nodeType != block || keywordTypeName(of: node, text: text) != nil
    }

    /// Names a method by its `function` field (a Spock feature's string without its quotes), or a constructor as
    /// `constructor`.
    ///
    /// - Parameters:
    ///   - node: The function.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name, or `nil` for a closure.
    func functionName(of node: Node, text: (Node) -> String?) -> String? {
        switch node.nodeType {
        case GroovyNode.functionDefinition:
            node.child(byFieldName: functionField).flatMap(text).map(GroovySyntax.unquoted)
        case GroovyNode.functionCall: Self.constructorName
        default: nil
        }
    }

    /// Finds a closure's body, which is the closure, or a constructor's, which is the block after its call.
    ///
    /// - Parameter node: The function.
    /// - Returns: Its body.
    func functionBody(of node: Node) -> Node? {
        node.nodeType == block ? node : trailingBlock(of: node)
    }

    /// Lists a closure's parameters, before its `->`, or a constructor's, which are its call's arguments.
    ///
    /// - Parameter node: The function.
    /// - Returns: The parameter entries; the grammar misreads a typed constructor parameter as an error and a name,
    ///   so each counts once.
    func parameters(of node: Node) -> [Node]? {
        guard node.nodeType != block else {
            let list = TreeWalk.namedChildren(node).first { $0.nodeType == GroovyNode.parameterList }
            return list.map(TreeWalk.namedChildren) ?? []
        }
        return node.child(byFieldName: GroovyNode.argumentsField).map(TreeWalk.namedChildren)?
            .filter { $0.nodeType != block }
    }

    /// Names an enum or trait by the identifier before its block.
    ///
    /// - Parameters:
    ///   - node: The type.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name.
    func typeName(of node: Node, text: (Node) -> String?) -> String? {
        keywordTypeName(of: node, text: text)
    }

    /// Finds an enum's or trait's body, which is its block.
    ///
    /// - Parameter node: The type.
    /// - Returns: Its body.
    func typeBody(of node: Node) -> Node? {
        node.nodeType == block ? node : nil
    }

    /// Reports whether a `closure` is a real closure, in an expression rather than a construct's block.
    ///
    /// - Parameters:
    ///   - node: The closure.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it's a closure to measure.
    private func isClosure(_ node: Node, text: (Node) -> String?) -> Bool {
        let parent = node.parent?.nodeType ?? ""
        if GroovyNode.statementParents.contains(parent) { return !isBuildScript && isSplitArgument(node, text: text) }
        if parent == GroovyNode.argumentList { return isArgument(node, text: text) }
        return !parent.isEmpty && !GroovyNode.blockOwners.contains(parent)
    }

    /// Reports whether a closure passed to a call is a closure: not a constructor's body, and not a build script's
    /// configuration.
    ///
    /// - Parameters:
    ///   - node: The closure, in a call's arguments.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it's a closure to measure.
    private func isArgument(_ node: Node, text: (Node) -> String?) -> Bool {
        guard let call = node.parent?.parent else { return false }
        return !isBuildScript && !isConstructor(call, text: text)
    }

    /// Reports whether a closure standing as a statement is the last argument of a call that the statement before
    /// it ends with, on the same line: the grammar reads `def doubled = values.collect { it * 2 }` as a declaration,
    /// then a closure. After an error (a Java-style `for (x : xs)`) or an enum's or trait's name, it's a block.
    ///
    /// - Parameters:
    ///   - node: The closure.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it's a call's argument the grammar split off.
    private func isSplitArgument(_ node: Node, text: (Node) -> String?) -> Bool {
        guard let previous = node.previousNamedSibling, previous.nodeType != "ERROR",
              previous.pointRange.upperBound.row == node.pointRange.lowerBound.row else { return false }
        return keywordTypeName(of: node, text: text) == nil
    }

    /// Reports whether a call is a constructor: a call to its class's own name, ending in a block, directly in the
    /// class's body.
    ///
    /// - Parameters:
    ///   - call: The `function_call`.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it declares a constructor.
    private func isConstructor(_ call: Node, text: (Node) -> String?) -> Bool {
        guard call.nodeType == GroovyNode.functionCall, trailingBlock(of: call) != nil,
              let body = call.parent, body.nodeType == block,
              let type = body.parent, type.nodeType == GroovyNode.classDefinition else { return false }
        let callee = call.child(byFieldName: functionField).flatMap(text)
        return callee != nil && callee == type.child(byFieldName: "name").flatMap(text)
    }

    /// Finds the block a call ends with, as in `Widget(size) { … }`.
    ///
    /// - Parameter call: The call.
    /// - Returns: Its last argument when that's a closure.
    private func trailingBlock(of call: Node) -> Node? {
        let last = call.child(byFieldName: GroovyNode.argumentsField).flatMap { TreeWalk.namedChildren($0).last }
        return last?.nodeType == block ? last : nil
    }

    /// Names the enum or trait a block declares: the grammar reads `enum Color { … }` as the identifiers `enum` and
    /// `Color`, then the block, as statements side by side.
    ///
    /// - Parameters:
    ///   - node: The block.
    ///   - text: Reads a node's source text.
    /// - Returns: The type's name, or `nil` if the block doesn't follow `enum` or `trait` and a name.
    private func keywordTypeName(of node: Node, text: (Node) -> String?) -> String? {
        guard node.nodeType == block, GroovyNode.statementParents.contains(node.parent?.nodeType ?? ""),
              let name = node.previousNamedSibling, name.nodeType == GroovyNode.identifier,
              let keyword = name.previousNamedSibling, keyword.nodeType == GroovyNode.identifier,
              GroovyNode.typeKeywords.contains(text(keyword) ?? "") else { return nil }
        return text(name)
    }
}
