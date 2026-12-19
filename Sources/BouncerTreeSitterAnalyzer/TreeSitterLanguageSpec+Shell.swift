import SwiftTreeSitter
import TreeSitterBash

/// The bash grammar's node types, for bash (`.sh`, `.bash`) and zsh (`.zsh`), which has no maintained grammar of its
/// own.
///
/// Functions are `function_definition`s, written `name() { … }` or `function name { … }`. Shells have no types.
/// Branches are `if` and `elif`, the loops (`until` is a `while_statement`), each `case` item, each `&&` or `||` in
/// a command list (a `list` node holds one operator), each `&&` or `||` in a `[[ ]]` test (a `binary_expression`),
/// and the arithmetic ternary. A comment directly above a function documents it, since shells have no doc-comment
/// syntax, and a leading `_` makes a function internal. `source` and `.` are imports.
///
/// zsh is read with the same grammar. zsh that is also valid bash, such as `setopt`, `typeset`, `[[ ]]` tests, and
/// `${0:A:h}`, parses cleanly and is analyzed from the tree; zsh-only syntax the grammar can't parse, such as
/// `${(j:,:)array}`, a glob qualifier like `*.txt(N)`, or `$+commands[git]`, sends the file to the heuristic
/// analyzer (see `zshMaxErrorShare`).
extension TreeSitterLanguageSpec {
    /// The share of a zsh file's top-level statements that may hold a parse error and still be read from the tree:
    /// none. The grammar's recovery from one zsh-only construct is unpredictable: it may wrap one expansion, or
    /// every statement before it, or the rest of the file into a single function, so even one error makes the
    /// tree's functions and branches untrustworthy.
    static let zshMaxErrorShare = 0.0

    /// The bash grammar's node types and conventions, for bash.
    public static let bash = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_bash()),
        coreLanguage: .bash,
        functionNodeTypes: [ShellNode.functionDefinition],
        classNodeTypes: [],
        importNodeTypes: [],
        decisionNodeTypes: ShellNode.decisions,
        logicalOperatorNodeType: ShellNode.binaryExpression,
        switchNodeTypes: [ShellNode.caseStatement],
        switchBranchNodeTypes: [ShellNode.caseItem],
        // snake_case, with the `kebab-case`, `name::sub`, and `_private` forms common in shell code.
        functionNamePattern: "^[a-z_][a-z0-9_]*((::|-)[a-z0-9_]+)*$",
        typeNamePattern: nil,
        documentationStyle: .precedingComment,
        visibilityConvention: .leadingUnderscore,
        importCall: ImportCall(
            nodeType: ShellNode.command, functionNames: ShellSyntax.sourceCommands, calleeField: ShellNode.nameField
        ),
        quality: .shell,
        moduleFacts: ShellModuleFacts(),
        smells: ShellSmells(),
        roles: ShellRoles()
    )

    /// The bash grammar's node types and conventions, for zsh, falling back to heuristics past `zshMaxErrorShare`.
    public static let zsh: TreeSitterLanguageSpec = {
        var spec = bash
        spec.coreLanguage = .zsh
        spec.maxErrorShare = zshMaxErrorShare
        return spec
    }()
}

/// Reads what the bash grammar's nodes leave to the reader: the locals a shell function declares (the names a
/// `local`, `declare`, or `typeset` lists, with or without a value, unless `-g` makes them global), and which `case`
/// statements are a script's command-line parsing (on `$1`, `"${1:-}"`, `$@`, or inside a `while getopts` loop)
/// rather than a branch on a value, so the branch-count rules leave them alone. Every other node means what its type
/// says.
struct ShellRoles: NodeRoles {
    /// The commands that declare a function's locals.
    private static let localKeywords: Set = ["local", "declare", "typeset"]
    /// The option letter that makes `declare` or `typeset` global.
    private static let globalFlag: Character = "g"
    /// A `case` subject that's a positional parameter or all of them, read with the quotes taken out.
    private static let argumentSubject = #"^\$\{?([0-9]+|@|\*)"#
    /// The command a loop parses options with.
    private static let optionParser = "getopts"
    /// The field holding a `case` statement's subject, or a loop's condition.
    private static let subjectField = "value", conditionField = "condition"

    /// Reads the names a `local`, `declare`, or `typeset` declares, as bare names (`local f`) or assignments
    /// (`local count=0`); `-g` (`declare -g`) declares globals instead.
    ///
    /// - Parameters:
    ///   - node: Any node in a function body.
    ///   - text: Reads a node's source text.
    /// - Returns: The declared names, none for a global or another command, or `nil` for any other node.
    func localNames(of node: Node, text: (Node) -> String?) -> [String]? {
        guard node.nodeType == ShellNode.declarationCommand else { return nil }
        guard let keyword = node.child(at: 0).flatMap(text), Self.localKeywords.contains(keyword) else { return [] }
        let parts = TreeWalk.namedChildren(node)
        let options = parts.filter { $0.nodeType == ShellNode.word }.compactMap(text).filter { $0.hasPrefix("-") }
        guard !options.contains(where: { $0.contains(Self.globalFlag) }) else { return [] }
        return parts.compactMap { declaredName($0, text: text) }
    }

    /// Reads one declared name: a bare `variable_name`, or an assignment's `name`.
    ///
    /// - Parameters:
    ///   - part: A declaration's argument.
    ///   - text: Reads a node's source text.
    /// - Returns: The name, or `nil` for an option.
    private func declaredName(_ part: Node, text: (Node) -> String?) -> String? {
        switch part.nodeType {
        case ShellNode.variableName: text(part)
        case ShellNode.variableAssignment: part.child(byFieldName: ShellNode.nameField).flatMap(text)
        default: nil
        }
    }

    /// Reports whether a `case` branches on a value, rather than parsing the script's arguments.
    ///
    /// - Parameters:
    ///   - node: The `case` statement.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count its branches.
    func isSwitch(_ node: Node, text: (Node) -> String?) -> Bool {
        let subject = node.child(byFieldName: Self.subjectField).flatMap(text)?.filter { $0 != "\"" } ?? ""
        let isArgument = subject.range(of: Self.argumentSubject, options: .regularExpression) != nil
        return !isArgument && !isOptionLoop(around: node, text: text)
    }

    /// Reports whether a `case` is the body of a `while getopts …` loop.
    ///
    /// - Parameters:
    ///   - node: The `case` statement.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether the loop around it parses options.
    private func isOptionLoop(around node: Node, text: (Node) -> String?) -> Bool {
        guard let loop = node.parent?.parent, loop.nodeType == ShellNode.whileStatement,
              let condition = loop.child(byFieldName: Self.conditionField) else { return false }
        return ShellSyntax.commandName(of: condition, text: text) == Self.optionParser
    }
}
