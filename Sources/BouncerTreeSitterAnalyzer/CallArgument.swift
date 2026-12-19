import SwiftTreeSitter

/// Where a block passed to a call sits, for the rules that judge a block by the call it's given to, such as a test
/// callback (`it("works", () => { … })`) or a test-suite block (`describe(…)`).
struct CallArgument: Sendable {
    /// The argument list the block sits in, such as `arguments`, or `nil` for any.
    var listNodeType: String?
    /// The call's field naming what it calls, such as `function`, or PowerShell's `command_name`.
    var calleeField = "function"
    /// The nodes that may wrap the block inside the list, such as PowerShell's single-operand expressions around a
    /// script block argument (`It 'works' { … }`).
    var wrapperNodeTypes: Set<String> = []

    /// Finds the call a block is an argument of.
    ///
    /// - Parameter block: The block, or the wrapper the language gives each argument.
    /// - Returns: The call, or `nil` if the block isn't an argument.
    func call(of block: Node) -> Node? {
        var current = block.parent
        while let node = current, wrapperNodeTypes.contains(node.nodeType ?? "") { current = node.parent }
        guard let list = current, listNodeType.map({ list.nodeType == $0 }) ?? true else { return nil }
        return list.parent
    }

    /// Reads what the call a block is an argument of calls.
    ///
    /// - Parameters:
    ///   - block: The block, or the wrapper the language gives each argument.
    ///   - text: Reads a node's source text.
    /// - Returns: The callee's text, or `nil`.
    func callee(of block: Node, text: (Node) -> String?) -> String? {
        call(of: block)?.child(byFieldName: calleeField).flatMap(text)
    }
}
