import SwiftTreeSitter
import BouncerCore

/// Finds `Runtime.exec(…)` and `new ProcessBuilder(…)` run on a command built from strings, which a shell or the
/// program's own argument splitting parses, so a piece of it from outside can change what runs.
struct JavaCommandCheck {
    /// The calls that build a string from pieces.
    private static let formatters: Set = ["format", "formatted", "join", "concat"]
    /// The calls that wrap a command's arguments in a list.
    private static let listFactories: Set = ["of", "asList"]
    private static let shells: Set = ["sh", "bash", "zsh", "dash", "ksh", "cmd", "cmd.exe", "powershell", "pwsh"]
    private static let literals = JavaNode.numbers.union([JavaNode.stringLiteral, "character_literal", "null_literal"])
    /// How many variables to follow back to what they hold.
    private static let maxDepth = 2

    private let tree: SmellTree
    /// The variables, fields, and parameters the file declares as a `Runtime`.
    private let runtimes: Set<String>

    /// Prepares the check for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        var names: Set<String> = []
        TreeWalk.forEach(tree.root) { node in
            guard node.child(byFieldName: "type").flatMap(tree.text) == "Runtime" else { return }
            names.formUnion(Self.declaredNames(node, tree: tree))
        }
        runtimes = names
    }

    /// Flags a command run on something built from strings.
    ///
    /// - Parameter node: A method call or object creation.
    /// - Returns: Its finding, or `nil`.
    func finding(_ node: Node) -> Finding? {
        guard let api = commandAPI(node), let arguments = node.child(byFieldName: "arguments"),
              isBuilt(TreeWalk.namedChildren(arguments), scope: JavaScope.enclosing(node)) else { return nil }
        return tree.finding("java-command-execution", at: node,
                            api + " runs a command built from strings, so whoever controls a piece of it can change "
                                + "what runs; pass a fixed program and its arguments as separate strings, with no "
                                + "shell, such as new ProcessBuilder(\"git\", \"log\", ref).")
    }

    /// Names the API a node runs a command with: `Runtime.exec` or `new ProcessBuilder`.
    ///
    /// - Parameter node: A method call or object creation.
    /// - Returns: The API's name, or `nil` if it runs no command.
    private func commandAPI(_ node: Node) -> String? {
        if node.nodeType == JavaNode.objectCreation {
            return node.child(byFieldName: "type").flatMap(tree.text) == "ProcessBuilder" ? "new ProcessBuilder" : nil
        }
        guard node.child(byFieldName: "name").flatMap(tree.text) == "exec",
              let receiver = node.child(byFieldName: "object").flatMap(tree.text) else { return nil }
        return receiver.hasSuffix("getRuntime()") || runtimes.contains(receiver) ? "Runtime.exec" : nil
    }

    /// Reports whether a command's arguments are built: one is built from strings, or they run a shell given anything
    /// but literals.
    ///
    /// - Parameters:
    ///   - arguments: The call's arguments.
    ///   - scope: The method the call is in, where its variables are assigned.
    /// - Returns: Whether pieces from elsewhere can change what runs.
    private func isBuilt(_ arguments: [Node], scope: Node) -> Bool {
        let elements = arguments.count == 1 ? listElements(arguments[0]) ?? arguments : arguments
        return elements.contains { isBuilt($0, scope: scope, depth: 0) } || runsShell(elements)
    }

    /// Lists the elements of a command written as a list or array, such as `List.of("ls", dir)` or
    /// `new String[] { "ls", dir }`.
    ///
    /// - Parameter node: A command argument.
    /// - Returns: Its elements, or `nil` if it isn't a list or array.
    private func listElements(_ node: Node) -> [Node]? {
        switch node.nodeType {
        case "array_creation_expression":
            TreeWalk.namedChildren(node).first { $0.nodeType == "array_initializer" }.map(TreeWalk.namedChildren)
        case "array_initializer": TreeWalk.namedChildren(node)
        case JavaNode.methodInvocation where Self.listFactories.contains(name(of: node)):
            node.child(byFieldName: "arguments").map(TreeWalk.namedChildren)
        default: nil
        }
    }

    /// Reports whether one piece of a command is built from strings: a concatenation with anything but literals, a
    /// formatting call, or a variable the method assigns either.
    ///
    /// - Parameters:
    ///   - node: The piece.
    ///   - scope: The method it's in.
    ///   - depth: How many variables have been followed to reach it.
    /// - Returns: Whether it's built.
    private func isBuilt(_ node: Node, scope: Node, depth: Int) -> Bool {
        let type = node.nodeType ?? ""
        if type == JavaNode.parenthesized, let inner = node.namedChild(at: 0) {
            return isBuilt(inner, scope: scope, depth: depth)
        }
        if type == JavaNode.identifier { return holdsBuiltValue(node, scope: scope, depth: depth) }
        return type == JavaNode.binaryExpression ? isConcatenation(node)
            : type == JavaNode.methodInvocation && Self.formatters.contains(name(of: node))
    }

    /// Reports whether a variable holds a command built from strings, by what its method assigns it.
    ///
    /// - Parameters:
    ///   - variable: The variable's identifier.
    ///   - scope: The method it's in.
    ///   - depth: How many variables have been followed to reach it.
    /// - Returns: Whether one of its values is built, within `maxDepth` steps.
    private func holdsBuiltValue(_ variable: Node, scope: Node, depth: Int) -> Bool {
        guard depth < Self.maxDepth else { return false }
        return values(of: variable, in: scope).contains { isBuilt($0, scope: scope, depth: depth + 1) }
    }

    /// Reports whether a `+` joins something other than literals.
    ///
    /// - Parameter node: A binary expression.
    /// - Returns: Whether it's a concatenation with a variable or call in it.
    private func isConcatenation(_ node: Node) -> Bool {
        guard node.child(byFieldName: "operator").flatMap(tree.text) == "+" else { return false }
        return BinaryOperator.operands(of: node).contains { operand in
            operand.nodeType == JavaNode.binaryExpression ? isConcatenation(operand)
                : !Self.literals.contains(operand.nodeType ?? "")
        }
    }

    /// Reports whether a command runs a literal shell (`sh -c`, `cmd /c`) given anything but literals.
    ///
    /// - Parameter elements: The command's program and arguments.
    /// - Returns: Whether a variable reaches the shell.
    private func runsShell(_ elements: [Node]) -> Bool {
        guard let program = elements.first, program.nodeType == JavaNode.stringLiteral,
              let path = tree.text(of: program).map(TreeWalk.unquote),
              let shell = path.split(separator: "/").last, Self.shells.contains(shell.lowercased()) else {
            return false
        }
        return elements.dropFirst().contains { !Self.literals.contains($0.nodeType ?? "") }
    }

    /// Lists what a method assigns a variable: its declaration's value and later assignments.
    ///
    /// - Parameters:
    ///   - variable: The variable's identifier.
    ///   - scope: The method.
    /// - Returns: The assigned expressions.
    private func values(of variable: Node, in scope: Node) -> [Node] {
        guard let name = tree.text(of: variable) else { return [] }
        var values: [Node] = []
        TreeWalk.forEach(scope) { node in
            let target = node.child(byFieldName: node.nodeType == JavaNode.variableDeclarator ? "name" : "left")
            guard target.flatMap(tree.text) == name else { return }
            values += [node.child(byFieldName: "value") ?? node.child(byFieldName: "right")].compactMap { $0 }
        }
        return values
    }

    /// Names a method call's method.
    ///
    /// - Parameter call: A method call.
    /// - Returns: Its name, or `""`.
    private func name(of call: Node) -> String {
        call.child(byFieldName: "name").flatMap(tree.text) ?? ""
    }

    /// Lists the names a declaration declares: a field's or variable's declarators, or a parameter's name.
    ///
    /// - Parameters:
    ///   - node: A declaration with a `type` field.
    ///   - tree: The parsed file.
    /// - Returns: The declared names.
    private static func declaredNames(_ node: Node, tree: SmellTree) -> [String] {
        let declarators = TreeWalk.namedChildren(node).filter { $0.nodeType == JavaNode.variableDeclarator }
        let names = (declarators.isEmpty ? [node] : declarators).compactMap { $0.child(byFieldName: "name") }
        return names.compactMap(tree.text)
    }
}
