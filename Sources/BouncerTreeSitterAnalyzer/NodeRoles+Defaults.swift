import SwiftTreeSitter

/// The roles of a grammar whose node types mean what they say: every function and type node is one, with its name,
/// body, and parameters in the usual fields, its locals read by the `LocalSpec`, and every switch judged. A language's
/// roles implement only what its grammar does differently.
extension NodeRoles {
    /// Keeps the roles the same for every file.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: These roles.
    func forFile(named name: String) -> NodeRoles {
        self
    }

    /// Reports that a node of a function node type is a function.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: `true`.
    func isFunction(_ node: Node, text: (Node) -> String?) -> Bool {
        true
    }

    /// Reports that a node of a class node type is a type.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: `true`.
    func isType(_ node: Node, text: (Node) -> String?) -> Bool {
        true
    }

    /// Leaves a function's name to its `name` field.
    ///
    /// - Parameters:
    ///   - node: The function.
    ///   - text: Reads a node's source text.
    /// - Returns: `nil`.
    func functionName(of node: Node, text: (Node) -> String?) -> String? {
        nil
    }

    /// Leaves a function's body to its `body` field.
    ///
    /// - Parameter node: The function.
    /// - Returns: `nil`.
    func functionBody(of node: Node) -> Node? {
        nil
    }

    /// Leaves a function's parameters to its `parameters` field.
    ///
    /// - Parameter node: The function.
    /// - Returns: `nil`.
    func parameters(of node: Node) -> [Node]? {
        nil
    }

    /// Leaves a type's name to its `name` field.
    ///
    /// - Parameters:
    ///   - node: The type.
    ///   - text: Reads a node's source text.
    /// - Returns: `nil`.
    func typeName(of node: Node, text: (Node) -> String?) -> String? {
        nil
    }

    /// Leaves a type's body to its `body` field.
    ///
    /// - Parameter node: The type.
    /// - Returns: `nil`.
    func typeBody(of node: Node) -> Node? {
        nil
    }

    /// Leaves every node's locals to the `LocalSpec`.
    ///
    /// - Parameters:
    ///   - node: Any node in a function body.
    ///   - text: Reads a node's source text.
    /// - Returns: `nil`.
    func localNames(of node: Node, text: (Node) -> String?) -> [String]? {
        nil
    }

    /// Reports that every switch is judged.
    ///
    /// - Parameters:
    ///   - node: The switch.
    ///   - text: Reads a node's source text.
    /// - Returns: `true`.
    func isSwitch(_ node: Node, text: (Node) -> String?) -> Bool {
        true
    }

    /// Leaves a function's decision points to its body's nodes.
    ///
    /// - Parameters:
    ///   - body: The function's body.
    ///   - text: Reads a node's source text.
    /// - Returns: `nil`.
    func estimatedBranchCount(of body: Node, text: (Node) -> String?) -> Int? {
        nil
    }

    /// Reports whether a node of a decision or switch-branch node type is a branch; any is, unless a grammar gives a
    /// `case` and a `default` one node type, as Java does.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: `true`.
    func isBranch(_ node: Node, text: (Node) -> String?) -> Bool {
        true
    }
}
