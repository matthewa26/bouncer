import Foundation
import SwiftTreeSitter
import BouncerCore

/// The node types of the Groovy grammar the smells read.
enum GroovyNode {
    static let call = "function_call"
    static let commandCall = "juxt_function_call"
    static let dotted = "dotted_identifier"
    static let identifier = "identifier"
    static let string = "string"
    static let interpolation = "interpolation"
    static let closure = "closure"
    static let mapItem = "map_item"
    static let assignment = "assignment"
    /// The field holding a map item's or a declaration's value.
    static let valueField = "value"
}

/// One call, `name(…)`, `name …`, or `receiver.name(…)`, split into its parts.
struct GroovyCall {
    /// The call.
    let node: Node
    /// The method or function's name.
    let name: String
    /// What it's called on, if anything other than `this`.
    let receiver: Node?
    /// Its arguments, positional and named.
    let arguments: [Node]

    /// Reads a call node, if the node is a call.
    ///
    /// - Parameters:
    ///   - node: Any node; a `function_call` or `juxt_function_call` is read.
    ///   - tree: The parsed file.
    init?(_ node: Node, in tree: SmellTree) {
        guard node.nodeType == GroovyNode.call || node.nodeType == GroovyNode.commandCall,
              let parts = node.child(byFieldName: "function").map(Self.parts(of:)), let last = parts.last,
              last.nodeType == GroovyNode.identifier, let name = tree.text(of: last) else { return nil }
        self.node = node
        self.name = name
        receiver = parts.count > 1 ? parts.first : nil
        arguments = node.child(byFieldName: "args").map(TreeWalk.namedChildren) ?? []
    }

    /// Splits a callee into what it's called on and the name, such as `System.out` and `println`.
    ///
    /// - Parameter callee: A call's `function`.
    /// - Returns: The receiver, if any, then the name.
    private static func parts(of callee: Node) -> [Node] {
        callee.nodeType == GroovyNode.dotted ? TreeWalk.namedChildren(callee) : [callee]
    }

    /// Finds a named argument's value, such as `script:` in `sh(script: "…")`.
    ///
    /// - Parameters:
    ///   - key: The argument's name.
    ///   - tree: The parsed file.
    /// - Returns: Its value, or `nil` if the call has no such argument.
    func argument(named key: String, in tree: SmellTree) -> Node? {
        let item = arguments.first {
            $0.nodeType == GroovyNode.mapItem && $0.child(byFieldName: "key").flatMap(tree.text) == key
        }
        return item?.child(byFieldName: GroovyNode.valueField)
    }
}

/// What a Groovy string is: a plain literal, or one that interpolates.
enum GroovyStrings {
    /// Reports whether an expression is a string literal with nothing interpolated into it.
    ///
    /// - Parameter node: The expression.
    /// - Returns: Whether it's a constant string.
    static func isPlain(_ node: Node) -> Bool {
        node.nodeType == GroovyNode.string && interpolations(in: node).isEmpty
    }

    /// Lists a string's `${…}` and `$name` interpolations.
    ///
    /// - Parameter node: A string.
    /// - Returns: The interpolations, in order; none for a single-quoted string.
    static func interpolations(in node: Node) -> [Node] {
        TreeWalk.namedChildren(node).filter { $0.nodeType == GroovyNode.interpolation }
    }
}

/// The names a file declares, assigns, or takes as parameters, so a check can see what a variable holds.
struct GroovyBindings {
    private static let binders: Set = ["declaration", GroovyNode.assignment, "parameter"]
    /// How many variables deep a value is followed, so `a = b; b = a` ends.
    static let maxDepth = 2

    /// Every declaration, assignment, and parameter in the file, by the name it binds.
    private let byName: [String: [Node]]

    /// Collects a file's bindings.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        var byName: [String: [Node]] = [:]
        TreeWalk.forEach(tree.root) { node in
            guard Self.binders.contains(node.nodeType ?? ""), let name = Self.boundName(node).flatMap(tree.text) else {
                return
            }
            byName[name, default: []].append(node)
        }
        self.byName = byName
    }

    /// Names the node a declaration, assignment, or parameter binds.
    ///
    /// - Parameter node: The binding.
    /// - Returns: Its name node.
    private static func boundName(_ node: Node) -> Node? {
        node.nodeType == GroovyNode.assignment ? node.namedChild(at: 0) : node.child(byFieldName: "name")
    }

    /// Lists the values a name is given, by `=` in a declaration or assignment.
    ///
    /// - Parameter name: The variable.
    /// - Returns: The values, in order.
    func values(of name: String) -> [Node] {
        (byName[name] ?? []).compactMap {
            $0.nodeType == GroovyNode.assignment ? $0.namedChild(at: 1) : $0.child(byFieldName: GroovyNode.valueField)
        }
    }

    /// Lists the types a name is declared with.
    ///
    /// - Parameter name: The variable.
    /// - Returns: The type nodes of its typed declarations and parameters.
    func types(of name: String) -> [Node] {
        (byName[name] ?? []).compactMap { $0.child(byFieldName: "type") }
    }
}
