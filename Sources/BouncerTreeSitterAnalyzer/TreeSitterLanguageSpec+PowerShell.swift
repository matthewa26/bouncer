import SwiftTreeSitter
import CTreeSitterPowerShell

/// PowerShell's grammar node types, for `.ps1` scripts, `.psm1` modules, and `.psd1` data files.
///
/// Functions are `function` and `filter` definitions (`function_statement`), advanced ones with `[CmdletBinding()]` and
/// a `param()` block included; PowerShell 5 class methods and constructors (`class_method_definition`, a constructor
/// measured as `new`, as `[Type]::new()` calls it); and script blocks (`{ … }`), measured as nested functions that are
/// anonymous, so a long `ForEach-Object { … }` block is a `long-closure` while a short one is nothing. Types are
/// `class` and `enum`. Branches are `if` and `elseif`, each `switch` clause but `default`, the loops, `catch`, `trap`,
/// `-and` and `-or`, and PowerShell 7's `&&` and `||` between pipelines. Comment-based help (`<# .SYNOPSIS … #>`)
/// directly above a function or inside it, or a comment directly above, documents it.
///
/// The grammar recovers from what it can't read, such as PowerShell 7's `?:` and `??`, locally, so a file whose
/// statements mostly parse stays on the tree; past `maxErrorShare` the file gets the heuristic checks instead.
extension TreeSitterLanguageSpec {
    /// The share of a file's statements, counting each statement in a function's or class's body, that may hold a
    /// parse error before the file gets the heuristic checks: one in four. A PowerShell 7 operator the grammar
    /// doesn't know breaks only the statement around it, so a file under the limit still reads well from the tree.
    static let powershellMaxErrorShare = 0.25

    /// The PowerShell grammar's node types and conventions.
    public static let powershell: TreeSitterLanguageSpec = {
        var spec = TreeSitterLanguageSpec(
            language: SwiftTreeSitter.Language(language: tree_sitter_powershell()), coreLanguage: .powershell,
            functionNodeTypes: PowerShellRoles.functions, classNodeTypes: PowerShellRoles.types, importNodeTypes: [],
            decisionNodeTypes: PowerShellRoles.decisions, logicalOperatorNodeType: PowerShellNode.logicalExpression,
            switchNodeTypes: [PowerShellNode.switchStatement], switchBranchNodeTypes: [PowerShellNode.switchClause],
            functionNamePattern: PowerShellRoles.namePattern, typeNamePattern: "^[A-Z][A-Za-z0-9]*$",
            documentationStyle: .commentBasedHelp, visibilityConvention: .leadingUnderscore,
            importCall: ImportCall(
                nodeType: PowerShellNode.command, functionNames: PowerShellRoles.importCommands,
                calleeField: PowerShellNode.commandNameField
            ),
            quality: .powershell, moduleFacts: PowerShellModuleFacts(), nonMemberNodeTypes: PowerShellRoles.nonMembers,
            smells: PowerShellSmells(), roles: PowerShellRoles()
        )
        (spec.maxErrorShare, spec.parseUnits) = (powershellMaxErrorShare, PowerShellRoles.parseUnits)
        return spec
    }()
}

/// Reads what the PowerShell grammar keeps outside the usual fields: functions' and methods' names, bodies, and
/// parameters (a `param()` block or a `function f($a)` list), a class's or enum's name, the `default` clause of a
/// `switch`, which isn't a branch, and the locals an assignment declares (`$count = 0`, `[int]$n = 1`, but not
/// `$script:x`, `$this.x`, or `$env:PATH`).
struct PowerShellRoles: NodeRoles { // bouncer:disable-line lack-of-cohesion -- one method per NodeRoles hook
    /// The functions: `function`/`filter` definitions, class methods and constructors, and script blocks.
    static let functions: Set = [
        PowerShellNode.functionStatement, PowerShellNode.classMethod, PowerShellNode.scriptBlockExpression
    ]
    /// The types: `class` and `enum`.
    static let types: Set = [PowerShellNode.classStatement, PowerShellNode.enumStatement]
    /// The decision points: `if` and `elseif`, the loops, each `switch` clause, `catch`, `trap`, and the `&&` and
    /// `||` between pipelines; `-and` and `-or` count through the logical expression.
    static let decisions = PowerShellNode.loops.union([
        PowerShellNode.ifStatement, PowerShellNode.elseifClause, PowerShellNode.switchClause,
        PowerShellNode.catchClause, PowerShellNode.trapStatement, PowerShellNode.chainOperator
    ])
    /// A function's `Verb-Noun` name, a method's PascalCase name, or `new`, the name a constructor is measured under;
    /// `PowerShellSmells` holds a function to `Verb-Noun`.
    static let namePattern = "^(new|[A-Z][A-Za-z0-9]*(-[A-Z][A-Za-z0-9]*)?)$"
    /// The name every constructor is measured under.
    static let constructorName = "new"
    /// The commands that load a module, as the import count reads them.
    static let importCommands: Set = ["Import-Module", "import-module", "ipmo", "using"]
    /// A class's children that aren't members: its name, base types, and comments.
    static let nonMembers: Set = [PowerShellNode.simpleName, PowerShellNode.comment]
    /// What the fallback counts as one statement: each statement at the top of the file and in a function's, script
    /// block's, or class's body.
    static let parseUnits = ParseUnitSpec(containerNodeTypes: [
        PowerShellNode.statementList, PowerShellNode.functionStatement, PowerShellNode.scriptBlock,
        PowerShellNode.scriptBlockBody, PowerShellNode.namedBlockList, PowerShellNode.namedBlock,
        PowerShellNode.statementBlock, PowerShellNode.classStatement, PowerShellNode.classMethod
    ])
    /// The scope prefixes and receivers whose assignments aren't locals, compared lowercased.
    private static let nonLocalPrefixes = ["$script:", "$global:", "$env:", "$using:", "$this", "$_", "$null"]

    /// Names a function by its `function_name`, a method by its own name, and a constructor `new`; a script block
    /// is anonymous.
    ///
    /// - Parameters:
    ///   - node: The function.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name, or `nil` for a script block.
    func functionName(of node: Node, text: (Node) -> String?) -> String? {
        switch node.nodeType {
        case PowerShellNode.functionStatement: child(of: node, type: PowerShellNode.functionName).flatMap(text)
        case PowerShellNode.classMethod: methodName(node, text: text)
        default: nil
        }
    }

    /// Names a class method, or `new` for a constructor, whose own name is its class's.
    ///
    /// - Parameters:
    ///   - node: The method.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name.
    private func methodName(_ node: Node, text: (Node) -> String?) -> String? {
        let name = child(of: node, type: PowerShellNode.simpleName).flatMap(text)
        let owner = node.parent.flatMap { child(of: $0, type: PowerShellNode.simpleName) }.flatMap(text)
        return name?.lowercased() == owner?.lowercased() ? Self.constructorName : name
    }

    /// Finds a function's body: its `script_block`, or for an empty one the function itself.
    ///
    /// - Parameter node: The function.
    /// - Returns: Its body.
    func functionBody(of node: Node) -> Node? {
        child(of: node, type: PowerShellNode.scriptBlock) ?? node
    }

    /// Lists a function's parameters: a method's list, a `function f($a)` list, or the entries of a `param()` block
    /// on the function, script block, or its body.
    ///
    /// - Parameter node: The function.
    /// - Returns: The parameter entries; none without a list.
    func parameters(of node: Node) -> [Node]? {
        if let list = child(of: node, type: PowerShellNode.methodParameterList) { return TreeWalk.namedChildren(list) }
        let holders = [node, child(of: node, type: PowerShellNode.functionParameters)].compactMap { $0 }
            + [child(of: node, type: PowerShellNode.paramBlock), paramBlock(inBodyOf: node)].compactMap { $0 }
        let list = holders.lazy.compactMap { child(of: $0, type: PowerShellNode.parameterList) }.first
        return list.map(TreeWalk.namedChildren) ?? []
    }

    /// Finds the `param()` block opening a function's or script block's body.
    ///
    /// - Parameter node: The function.
    /// - Returns: The block, or `nil`.
    private func paramBlock(inBodyOf node: Node) -> Node? {
        child(of: node, type: PowerShellNode.scriptBlock).flatMap { child(of: $0, type: PowerShellNode.paramBlock) }
    }

    /// Names a class or enum by the first name it holds.
    ///
    /// - Parameters:
    ///   - node: The type.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name.
    func typeName(of node: Node, text: (Node) -> String?) -> String? {
        child(of: node, type: PowerShellNode.simpleName).flatMap(text)
    }

    /// Finds a type's body, which is the type: its members are its own children.
    ///
    /// - Parameter node: The type.
    /// - Returns: The type.
    func typeBody(of node: Node) -> Node? {
        node
    }

    /// Reports whether a decision node is a branch: any but a `switch`'s `default` clause.
    ///
    /// - Parameters:
    ///   - node: A decision or clause node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count it.
    func isBranch(_ node: Node, text: (Node) -> String?) -> Bool {
        guard node.nodeType == PowerShellNode.switchClause else { return true }
        let condition = child(of: node, type: PowerShellNode.switchClauseCondition).flatMap(text)
        return condition?.lowercased() != PowerShellSyntax.defaultClause
    }

    /// Reads the local an assignment declares: a plain or typed variable on its left, lowercased, since PowerShell
    /// ignores case.
    ///
    /// - Parameters:
    ///   - node: Any node in a function body.
    ///   - text: Reads a node's source text.
    /// - Returns: The name, none for a scoped variable, member, or index, or `nil` for any other node.
    func localNames(of node: Node, text: (Node) -> String?) -> [String]? {
        guard node.nodeType == PowerShellNode.assignment else { return nil }
        guard let target = child(of: node, type: PowerShellNode.assignmentTarget),
              let name = assignedVariable(target).flatMap(text)?.lowercased(),
              !Self.nonLocalPrefixes.contains(where: name.hasPrefix) else { return [] }
        return [name]
    }

    /// Finds the variable an assignment's left side names, through a cast such as `[int]$n`.
    ///
    /// - Parameter target: The assignment's left side.
    /// - Returns: The variable, or `nil` for a member, index, or anything else.
    private func assignedVariable(_ target: Node) -> Node? {
        var current = target
        while current.nodeType != PowerShellNode.variable {
            let children = TreeWalk.namedChildren(current).filter { $0.nodeType != PowerShellNode.typeLiteral }
            guard children.count == 1, let only = children.first else { return nil }
            current = only
        }
        return current
    }

    /// Finds a node's first named child of a type.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - type: The child's type.
    /// - Returns: The child, or `nil`.
    private func child(of node: Node, type: String) -> Node? {
        TreeWalk.namedChildren(node).first { $0.nodeType == type }
    }
}
