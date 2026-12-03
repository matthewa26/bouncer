import Foundation
import SwiftTreeSitter
import BouncerCore

/// Finds `.execute()` run on a command built from variables, which a shell or the program parses.
struct GroovyCommandCheck {
    /// `execute()` takes no arguments, or an environment and a working folder.
    private static let arities: Set = [0, 2]
    private static let shells: Set = ["sh", "bash", "zsh", "dash", "ksh", "cmd", "cmd.exe", "powershell", "pwsh"]
    private static let commandName = #"(?i)(cmd|command|commandline|cmdline)$"#

    private let tree: SmellTree
    private let bindings: GroovyBindings

    /// Prepares the check for one file.
    ///
    /// - Parameters:
    ///   - tree: The parsed file.
    ///   - bindings: The file's variables.
    init(tree: SmellTree, bindings: GroovyBindings) {
        self.tree = tree
        self.bindings = bindings
    }

    /// Flags `.execute()` on a built command.
    ///
    /// - Parameter call: A call.
    /// - Returns: Its finding, or `nil`.
    func finding(_ call: GroovyCall) -> Finding? {
        guard call.name == "execute", Self.arities.contains(call.arguments.count), let receiver = call.receiver,
              isBuilt(receiver, depth: 0) else { return nil }
        return tree.finding("groovy-command-execution", at: call.node,
                            "execute() runs a command built from variables, so their contents can change what runs; "
                                + "pass a list with a literal program, such as ['git', 'log', ref].execute().")
    }

    /// Reports whether a command is built from something other than literals.
    ///
    /// - Parameters:
    ///   - node: The command: a string, list, concatenation, or variable.
    ///   - depth: How many variables have been followed to reach it.
    /// - Returns: Whether variables can change what it runs.
    private func isBuilt(_ node: Node, depth: Int) -> Bool {
        switch node.nodeType {
        case GroovyNode.string: !GroovyStrings.interpolations(in: node).isEmpty
        case "list": isBuiltList(TreeWalk.namedChildren(node))
        case "binary_op": TreeWalk.namedChildren(node).contains { !GroovyStrings.isPlain($0) }
        case "parenthesized_expression": node.namedChild(at: 0).map { isBuilt($0, depth: depth) } ?? false
        case GroovyNode.identifier, GroovyNode.dotted: isBuiltVariable(node, depth: depth)
        default: false
        }
    }

    /// Reports whether an argument list runs something variables choose: a program that isn't a literal, or a shell
    /// given anything that isn't one.
    ///
    /// - Parameter elements: The list's elements.
    /// - Returns: Whether it's a built command.
    private func isBuiltList(_ elements: [Node]) -> Bool {
        guard let program = elements.first else { return false }
        guard GroovyStrings.isPlain(program) else { return true }
        let isShell = tree.text(of: program).map { Self.shells.contains(TreeWalk.unquote($0).lowercased()) } ?? false
        return isShell && elements.dropFirst().contains { !GroovyStrings.isPlain($0) }
    }

    /// Reports whether a variable or property holds a built command: by what the file assigns it, or, when the file
    /// never assigns it, by a name such as `cmd` or `command`.
    ///
    /// - Parameters:
    ///   - node: An identifier or a property such as `job.cmd`.
    ///   - depth: How many variables have been followed to reach it.
    /// - Returns: Whether it holds a built command.
    private func isBuiltVariable(_ node: Node, depth: Int) -> Bool {
        guard let name = tree.text(of: node)?.split(separator: ".").last.map(String.init) else { return false }
        let values = node.nodeType == GroovyNode.identifier ? bindings.values(of: name) : []
        guard values.isEmpty else {
            return depth < GroovyBindings.maxDepth && values.contains { isBuilt($0, depth: depth + 1) }
        }
        return name.range(of: Self.commandName, options: .regularExpression) != nil
    }
}

/// Finds a Jenkins pipeline shell step that interpolates a build parameter or a bound credential into its script.
struct JenkinsShellCheck {
    private static let ruleID = "jenkins-sh-interpolation"
    private static let steps: Set = ["sh", "bat", "powershell", "pwsh"]
    private static let credentialsStep = "withCredentials"
    private static let parameter = #"^\$\{?\s*params\s*[.\[]"#
    /// The keys a credential binding names its variables with: `variable`, `usernameVariable`, `keyFileVariable`, ….
    private static let variableKey = #"(?i)variable$"#

    private let tree: SmellTree

    /// Prepares the check for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
    }

    /// Flags a shell step whose script interpolates a parameter or credential.
    ///
    /// - Parameter call: A call.
    /// - Returns: Its finding, or `nil`.
    func finding(_ call: GroovyCall) -> Finding? {
        guard call.receiver == nil, Self.steps.contains(call.name), let script = script(of: call) else { return nil }
        let interpolations = GroovyStrings.interpolations(in: script).compactMap(tree.text)
        if let parameter = interpolations.first(where: Self.readsParameter) {
            return tree.finding(Self.ruleID, at: call.node, Self.parameterMessage(call.name, parameter))
        }
        let credentials = boundCredentials(around: call.node)
        let secret = interpolations.lazy.compactMap { Self.names(in: $0).first(where: credentials.contains) }.first
        return secret.flatMap { tree.finding(Self.ruleID, at: call.node, Self.credentialMessage(call.name, $0)) }
    }

    /// Finds a step's script: its `script:` argument, or its first positional argument.
    ///
    /// - Parameter call: A shell step.
    /// - Returns: The script, when it's a string.
    private func script(of call: GroovyCall) -> Node? {
        let script = call.argument(named: "script", in: tree) ?? call.arguments.first
        return script?.nodeType == GroovyNode.string ? script : nil
    }

    /// Reports whether an interpolation reads a build parameter, such as `${params.TARGET}`.
    ///
    /// - Parameter interpolation: The interpolation's text.
    /// - Returns: Whether it starts with `params`.
    private static func readsParameter(_ interpolation: String) -> Bool {
        interpolation.range(of: parameter, options: .regularExpression) != nil
    }

    /// Lists the identifiers an interpolation reads, such as `env` and `TOKEN` in `${env.TOKEN}`.
    ///
    /// - Parameter interpolation: The interpolation's text.
    /// - Returns: Its identifiers, in order.
    private static func names(in interpolation: String) -> [String] {
        interpolation.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init)
    }

    /// Collects the variables every enclosing `withCredentials` binds.
    ///
    /// - Parameter node: A node inside the pipeline.
    /// - Returns: The bound variables' names.
    private func boundCredentials(around node: Node) -> Set<String> {
        var names = Set<String>(), current = node
        while let parent = current.parent {
            if current.nodeType == GroovyNode.closure, let step = parent.parent, let call = GroovyCall(step, in: tree),
               call.name == Self.credentialsStep, call.receiver == nil {
                names.formUnion(variables(boundBy: call))
            }
            current = parent
        }
        return names
    }

    /// Lists the variable names a `withCredentials` step's bindings declare, such as `variable: 'TOKEN'`.
    ///
    /// - Parameter call: The `withCredentials` step.
    /// - Returns: The names.
    private func variables(boundBy call: GroovyCall) -> Set<String> {
        var names = Set<String>()
        for argument in call.arguments where argument.nodeType != GroovyNode.closure {
            TreeWalk.forEach(argument) { node in
                if let name = boundVariable(node) { names.insert(name) }
            }
        }
        return names
    }

    /// Reads one credential binding's variable, such as `passwordVariable: 'PASS'`.
    ///
    /// - Parameter node: A node inside a `withCredentials` step's bindings.
    /// - Returns: The variable's name, or `nil` if the node isn't a `…Variable:` argument with a literal name.
    private func boundVariable(_ node: Node) -> String? {
        guard node.nodeType == GroovyNode.mapItem, let key = node.child(byFieldName: "key").flatMap(tree.text),
              key.range(of: Self.variableKey, options: .regularExpression) != nil,
              let value = node.child(byFieldName: GroovyNode.valueField), GroovyStrings.isPlain(value) else {
            return nil
        }
        return tree.text(of: value).map(TreeWalk.unquote)
    }

    /// Explains a step that interpolates a build parameter.
    ///
    /// - Parameters:
    ///   - step: The step's name.
    ///   - parameter: The interpolation, such as `${params.TARGET}`.
    /// - Returns: The message.
    private static func parameterMessage(_ step: String, _ parameter: String) -> String {
        step + " interpolates " + parameter + " into its script, so a build parameter can inject commands; use a "
            + "single-quoted script and let the shell expand the parameter's environment variable."
    }

    /// Explains a step that interpolates a credential.
    ///
    /// - Parameters:
    ///   - step: The step's name.
    ///   - secret: The bound variable.
    /// - Returns: The message.
    private static func credentialMessage(_ step: String, _ secret: String) -> String {
        step + " interpolates the credential " + secret + " into its script, which exposes the secret in the "
            + "process list and build log; use a single-quoted script so the shell expands $" + secret + " itself."
    }
}
