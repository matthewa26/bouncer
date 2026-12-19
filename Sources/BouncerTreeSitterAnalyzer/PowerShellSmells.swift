import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// PowerShell's own smells, found in one walk of a file's tree.
///
/// - `powershell-command-injection`: a command line built from strings and handed to something that parses it as
///   code: a shell run directly or with `&` (`cmd /c "dir $path"`, `pwsh -Command "…$x"`), `Start-Process` running a
///   shell with a built `-ArgumentList`, or `[scriptblock]::Create`, `$ExecutionContext.InvokeCommand.ExpandString`, or
///   `InvokeScript` given anything but a constant string. A string is built when it interpolates a variable or `$( … )`
///   other than `$PSScriptRoot`, `$PSHOME`, or `$PSCommandPath`, or joins strings with `+` or `-f`. `Invoke-Expression`
///   is left to `powershell-invoke-expression`, which flags every use.
/// - `naming-convention`: beside the parse tree's pattern, which takes PascalCase methods, a `function` or `filter`
///   whose name isn't `Verb-Noun`; with the rule's `approvedVerbs` parameter on, one whose verb isn't on PowerShell's
///   published list of approved verbs (`Get-Verb`).
struct PowerShellSmells: LanguageSmellExtractor {
    /// Lists a PowerShell file's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        let injection = PowerShellInjectionCheck(tree: tree), naming = PowerShellVerbNounCheck(tree: tree)
        var found: [Finding] = []
        TreeWalk.forEach(tree.root) { node in
            found += [injection.finding(at: node), naming.finding(at: node)].compactMap { $0 }
        }
        return found
    }
}

/// The command-building check behind `powershell-command-injection`.
struct PowerShellInjectionCheck {
    static let ruleID = "powershell-command-injection"
    /// The shells that parse their command-line argument as code, lowercased.
    private static let shells: Set = [
        "cmd", "cmd.exe", "powershell", "powershell.exe", "pwsh", "pwsh.exe", "bash", "sh", "bash.exe"
    ]
    /// The command that starts another program, lowercased.
    private static let startProcess: Set = ["start-process", "saps", "start"]
    /// `Start-Process`'s parameters naming the program, lowercased.
    private static let fileParameters: Set = ["-filepath", "-path"]
    /// `Start-Process`'s parameters naming the arguments it passes, lowercased.
    private static let argumentParameters: Set = ["-argumentlist", "-args"]
    /// The operator that runs a script in the caller's scope rather than a program.
    private static let dotSource = "."
    /// The methods that turn a string into code, lowercased.
    private static let codeMethods: Set = ["create", "expandstring", "invokescript"]
    /// The receivers whose `Create`, `ExpandString`, or `InvokeScript` turns a string into code, lowercased.
    private static let codeReceivers = ["[scriptblock]", "[system.management.automation.scriptblock]",
                                        "$executioncontext.invokecommand"]

    private let tree: SmellTree

    /// Prepares the check for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) { self.tree = tree }

    /// Flags a command line built from strings, at a command or method call.
    ///
    /// - Parameter node: Any node.
    /// - Returns: The finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let built = builtCommand(at: node) else { return nil }
        let message = "This command line is built from strings, so a value with a quote, ; or $( ) in it runs as "
            + "code; pass the values as separate arguments or a parameter hashtable instead."
        return tree.finding(Self.ruleID, at: built, message)
    }

    /// Finds a built command line at a node: a shell's argument, `Start-Process`'s argument list, or the string a
    /// script block is made from.
    ///
    /// - Parameter node: Any node.
    /// - Returns: The built string, or `nil`.
    private func builtCommand(at node: Node) -> Node? {
        switch node.nodeType {
        case PowerShellNode.command: commandLine(of: node).flatMap { isBuilt($0) ? $0 : nil }
        case PowerShellNode.invocation: codeArgument(of: node)
        default: nil
        }
    }

    /// Reads the command line a command hands a shell: a shell's arguments, or a shell's `Start-Process` arguments.
    ///
    /// - Parameter command: A command.
    /// - Returns: The first built argument, or `nil` if the command doesn't run a shell.
    private func commandLine(of command: Node) -> Node? {
        let name = programName(of: command)
        if Self.shells.contains(name) { return PowerShellSyntax.arguments(of: command).first(where: isBuilt) }
        guard Self.startProcess.contains(name),
              let file = PowerShellSyntax.argument(named: Self.fileParameters, of: command, text: tree.text(of:)),
              Self.shells.contains(TreeWalk.unquote(tree.text(of: file) ?? "").lowercased()) else { return nil }
        return startArguments(of: command, after: file)
    }

    /// Reads `Start-Process`'s argument list: its `-ArgumentList`, or the positional argument after the program.
    ///
    /// - Parameters:
    ///   - command: The `Start-Process` command.
    ///   - file: The program's argument.
    /// - Returns: The argument list, or `nil`.
    private func startArguments(of command: Node, after file: Node) -> Node? {
        let elements = PowerShellSyntax.arguments(of: command)
        let named = elements.firstIndex { Self.argumentParameters.contains(tree.text(of: $0)?.lowercased() ?? "") }
        if let named { return elements.dropFirst(named + 1).first }
        let index = elements.firstIndex { $0.range == file.range }
        return index.flatMap { elements.dropFirst($0 + 1).first { $0.nodeType != PowerShellNode.commandParameter } }
    }

    /// Names the program a command runs: its name, or with `&`, the name it's given, lowercased. A dot-sourced script
    /// runs no program.
    ///
    /// - Parameter command: A command.
    /// - Returns: The program's name, without quotes.
    private func programName(of command: Node) -> String {
        let invocation = PowerShellSyntax.invocationOperator(of: command, text: tree.text(of:))
        guard invocation != Self.dotSource else { return "" }
        let name = command.child(byFieldName: PowerShellNode.commandNameField).flatMap(tree.text(of:)) ?? ""
        return TreeWalk.unquote(name).lowercased()
    }

    /// Finds the argument of a method call that turns a string into code, unless it's a constant string.
    ///
    /// - Parameter call: A method call.
    /// - Returns: The argument, or `nil`.
    private func codeArgument(of call: Node) -> Node? {
        let parts = TreeWalk.namedChildren(call)
        guard parts.count > 2, let receiver = tree.text(of: parts[0])?.lowercased(),
              Self.codeReceivers.contains(receiver),
              Self.codeMethods.contains(tree.text(of: parts[1])?.lowercased() ?? ""),
              let argument = parts.last, !isConstant(argument) else { return nil }
        return argument
    }

    /// Reports whether a call's arguments are only constant strings or none at all.
    ///
    /// - Parameter arguments: The call's `argument_list`.
    /// - Returns: Whether nothing in them varies.
    private func isConstant(_ arguments: Node) -> Bool {
        var varies = false
        TreeWalk.forEach(arguments) { node in
            if node.nodeType == PowerShellNode.variable || node.nodeType == PowerShellNode.invocation { varies = true }
        }
        return !varies
    }

    /// Reports whether an argument is a string built from values: an interpolating string, or `+` or `-f` joining
    /// strings.
    ///
    /// - Parameter argument: A command's argument.
    /// - Returns: Whether it's built.
    private func isBuilt(_ argument: Node) -> Bool {
        var built = false
        TreeWalk.forEach(argument) { node in built = built || isInterpolating(node) || isJoin(node) }
        return built
    }

    /// Reports whether a node is a string that interpolates a variable or `$( … )`, other than the script's own
    /// folder and PowerShell's.
    ///
    /// - Parameter node: Any node.
    /// - Returns: Whether it interpolates a value.
    private func isInterpolating(_ node: Node) -> Bool {
        guard node.nodeType == PowerShellNode.expandableString || node.nodeType == PowerShellNode.expandableHereString
        else { return false }
        return TreeWalk.namedChildren(node).contains { part in
            part.nodeType == PowerShellNode.subExpression
                || (part.nodeType == PowerShellNode.variable && !PowerShellInjectionCheck.isSafe(part, tree: tree))
        }
    }

    /// Reports whether a node joins strings with `+` or formats one with `-f`, with a value among its operands.
    ///
    /// - Parameter node: Any node.
    /// - Returns: Whether it builds a string.
    private func isJoin(_ node: Node) -> Bool {
        let isFormat = node.nodeType == "format_expression" && node.namedChildCount > 1
        let isPlus = node.nodeType == PowerShellNode.additiveExpression
            && BinaryOperator.token(of: node).flatMap(tree.text(of:)) == "+"
        return (isFormat || isPlus) && joinsValue(node)
    }

    /// Reports whether a join's operands hold both a string and a value someone may control.
    ///
    /// - Parameter node: A `+` or `-f` expression.
    /// - Returns: Whether it joins a value into a string.
    private func joinsValue(_ node: Node) -> Bool {
        var hasString = false, hasValue = false
        TreeWalk.forEach(node) { part in
            hasString = hasString || PowerShellNode.strings.contains(part.nodeType ?? "")
            hasValue = hasValue || (part.nodeType == PowerShellNode.variable && !Self.isSafe(part, tree: tree))
        }
        return hasString && hasValue
    }

    /// The variables that name PowerShell's or the script's own folders, which no caller controls, lowercased.
    private static let safeVariables: Set = ["$psscriptroot", "$pshome", "$pscommandpath"]

    /// Reports whether a variable is one no caller controls.
    ///
    /// - Parameters:
    ///   - variable: A `variable` node.
    ///   - tree: The parsed file.
    /// - Returns: Whether it's safe to build a command from.
    static func isSafe(_ variable: Node, tree: SmellTree) -> Bool {
        safeVariables.contains(tree.text(of: variable)?.lowercased() ?? "")
    }
}
