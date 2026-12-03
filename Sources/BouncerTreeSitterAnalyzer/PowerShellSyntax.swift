import Foundation
import SwiftTreeSitter

/// PowerShell grammar node and field names the PowerShell specs, roles, smells, and module facts share.
enum PowerShellNode {
    /// The script, its statement lists, a comment, and a `{ }` block of statements.
    static let program = "program", statementList = "statement_list", comment = "comment",
        statementBlock = "statement_block"
    /// A `function` or `filter`, a class method or constructor, and a `{ … }` script block expression.
    static let functionStatement = "function_statement", classMethod = "class_method_definition",
        scriptBlockExpression = "script_block_expression"
    /// A function's name, the body a function or script block keeps its statements in, and its `begin`, `process`,
    /// and `end` blocks.
    static let functionName = "function_name", scriptBlock = "script_block", scriptBlockBody = "script_block_body",
        namedBlockList = "named_block_list", namedBlock = "named_block"
    /// A `param( … )` block, a `function f($a)` parameter list, the list inside either, and a class method's list.
    static let paramBlock = "param_block", functionParameters = "function_parameter_declaration",
        parameterList = "parameter_list", methodParameterList = "class_method_parameter_list"
    /// A `class`, an `enum`, a class's property, a `hidden` or `static` keyword on a member, and the names they use.
    static let classStatement = "class_statement", enumStatement = "enum_statement",
        classProperty = "class_property_definition", classAttribute = "class_attribute", simpleName = "simple_name"
    /// An `if`, its `elseif` clauses (and the wrapper holding them), and its `else`.
    static let ifStatement = "if_statement", elseifClause = "elseif_clause", elseifClauses = "elseif_clauses",
        elseClause = "else_clause"
    /// A `switch`, its body, the wrapper holding its clauses, one clause, and the condition opening a clause.
    static let switchStatement = "switch_statement", switchBody = "switch_body", switchClauses = "switch_clauses",
        switchClause = "switch_clause", switchClauseCondition = "switch_clause_condition"
    /// A `try`, the wrapper holding its `catch` clauses, one `catch`, and a `trap`.
    static let tryStatement = "try_statement", catchClauses = "catch_clauses", catchClause = "catch_clause",
        trapStatement = "trap_statement"
    /// `return`, `throw`, `exit`, `break`, and `continue`, which the grammar gives one node type.
    static let flowControl = "flow_control_statement"
    /// The loops: `foreach`, `for`, `while`, and `do … while`/`do … until`.
    static let loops: Set<String> = ["foreach_statement", "for_statement", "while_statement", "do_statement"]
    /// A pipeline, the `&&` or `||` between two of its chains, and an assignment and its left side.
    static let pipeline = "pipeline", chainOperator = "pipeline_chain_tail",
        assignment = "assignment_expression", assignmentTarget = "left_assignment_expression"
    /// A command, the `&` or `.` invoking a command by expression, the command's name, and its arguments.
    static let command = "command", invocationOperator = "command_invokation_operator",
        commandNameField = "command_name", elementsField = "command_elements"
    /// A `-Name` parameter and the separator before each argument.
    static let commandParameter = "command_parameter", argumentSeparator = "command_argument_sep"
    /// A `$name`, and a type such as `[int]`.
    static let variable = "variable", typeLiteral = "type_literal"
    /// Number literals.
    static let numbers: Set<String> = ["decimal_integer_literal", "hexadecimal_integer_literal", "real_literal"]
    /// A `"…"` string with `$x` or `$( … )` inside, and a `@"…"@` here-string.
    static let expandableString = "expandable_string_literal", expandableHereString = "expandable_here_string_literal"
    /// The strings a command or path may be written as: those two, a `'…'` string, and a `@'…'@` one.
    static let strings: Set<String> = [
        expandableString, expandableHereString, "verbatim_string_characters", "verbatim_here_string_characters"
    ]
    /// A `$( … )` inside a string, a `( … )`, and a `$x.Method( … )` call.
    static let subExpression = "sub_expression", parenthesized = "parenthesized_expression",
        invocation = "invokation_expression"
    /// `$this.x`, a `-and`/`-or` chain, and a `+` or `-` expression.
    static let memberAccess = "member_access", logicalExpression = "logical_expression",
        additiveExpression = "additive_expression"
    /// The statements that branch or repeat and deepen nesting.
    static let branches = loops.union([ifStatement, switchStatement, catchClause, trapStatement])
}

/// PowerShell idioms the roles, smells, and module facts read: command names and arguments, and script-relative
/// paths.
enum PowerShellSyntax {
    /// The `default` clause of a `switch`, compared lowercased.
    static let defaultClause = "default"
    /// The help keywords that make a block comment comment-based help, such as `.SYNOPSIS`.
    static let helpKeyword = #"(?im)^\s*\.(SYNOPSIS|DESCRIPTION|PARAMETER|EXAMPLE|NOTES|OUTPUTS|INPUTS|LINK)\b"#
    /// A path computed from the script's folder, quoted or not: `$PSScriptRoot/lib.ps1`, `"$PSScriptRoot\lib.ps1"`,
    /// or `(Join-Path $PSScriptRoot 'lib.ps1')`, capturing what follows the folder.
    private static let scriptRootPath = #"(?i)^\(?\s*join-path\s+\$PSScriptRoot\s+['"]?([^'")]+)['"]?\s*\)$"#
        + #"|^["']?\$PSScriptRoot[\\/]([^"']+)["']?$"#
    /// What makes a path computed rather than literal: a variable, a subexpression, or a wildcard.
    private static let computed = Set("$*?(")

    /// Reads a command's name, lowercased, since PowerShell ignores case.
    ///
    /// - Parameters:
    ///   - node: Any node.
    ///   - text: Reads a node's source text.
    /// - Returns: The name of the command it runs, or `nil` if it isn't a command run by name.
    static func commandName(of node: Node, text: (Node) -> String?) -> String? {
        guard node.nodeType == PowerShellNode.command, invocationOperator(of: node, text: text) == nil else {
            return nil
        }
        return node.child(byFieldName: PowerShellNode.commandNameField).flatMap(text)?.lowercased()
    }

    /// Reads the `&` or `.` a command is invoked with, if any.
    ///
    /// - Parameters:
    ///   - command: A command.
    ///   - text: Reads a node's source text.
    /// - Returns: The operator, or `nil` for a command run by name.
    static func invocationOperator(of command: Node, text: (Node) -> String?) -> String? {
        TreeWalk.namedChildren(command).first { $0.nodeType == PowerShellNode.invocationOperator }.flatMap(text)
    }

    /// Lists a command's arguments and parameters, leaving out the separators between them.
    ///
    /// - Parameter command: A command.
    /// - Returns: Its elements, in order.
    static func arguments(of command: Node) -> [Node] {
        guard let elements = command.child(byFieldName: PowerShellNode.elementsField) else { return [] }
        return TreeWalk.namedChildren(elements).filter { $0.nodeType != PowerShellNode.argumentSeparator }
    }

    /// Reads the value a command passes for a parameter, or else its first positional argument.
    ///
    /// - Parameters:
    ///   - names: The parameter's names, lowercased with their dash, such as `-name`.
    ///   - command: A command.
    ///   - text: Reads a node's source text.
    /// - Returns: The argument, or `nil` without one.
    static func argument(named names: Set<String>, of command: Node, text: (Node) -> String?) -> Node? {
        let elements = arguments(of: command)
        if let index = elements.firstIndex(where: { text($0).map { names.contains($0.lowercased()) } ?? false }) {
            return elements.dropFirst(index + 1).first
        }
        return elements.first { $0.nodeType != PowerShellNode.commandParameter }
    }

    /// Reads a dot-sourced or imported path as a path from the script's folder: `./lib.ps1` for `.\lib.ps1`,
    /// `$PSScriptRoot/lib.ps1`, `"$PSScriptRoot\lib.ps1"`, or `(Join-Path $PSScriptRoot 'lib.ps1')`.
    ///
    /// - Parameter argument: The path's source text.
    /// - Returns: The path with forward slashes, or `nil` for an absolute or computed one, or a bare module name.
    static func scriptPath(_ argument: String) -> String? {
        let trimmed = argument.trimmingCharacters(in: .whitespaces)
        let relative = scriptRootRelative(trimmed).map { "./" + $0 } ?? TreeWalk.unquote(trimmed)
        let path = relative.replacingOccurrences(of: "\\", with: "/")
        guard path.hasPrefix("./") || path.hasPrefix("../") || path.contains("/") || path.contains(".ps") else {
            return nil
        }
        return path.hasPrefix("/") || path.contains(":") || path.contains(where: computed.contains) ? nil : path
    }

    /// Reads what follows `$PSScriptRoot` in a path built from it.
    ///
    /// - Parameter path: The path's source text.
    /// - Returns: The rest of the path, or `nil` if it isn't built from the script's folder.
    private static func scriptRootRelative(_ path: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: scriptRootPath),
              let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) else { return nil }
        let captured = (1..<match.numberOfRanges).lazy.compactMap { Range(match.range(at: $0), in: path) }.first
        return captured.map { String(path[$0]).trimmingCharacters(in: CharacterSet(charactersIn: "\\/")) }
    }

    /// Reports whether a comment is comment-based help: a `<# … #>` block with a help keyword such as `.SYNOPSIS`.
    ///
    /// - Parameter comment: The comment's text.
    /// - Returns: Whether it's help.
    static func isHelp(_ comment: String) -> Bool {
        comment.hasPrefix("<#") && comment.range(of: helpKeyword, options: .regularExpression) != nil
    }
}
