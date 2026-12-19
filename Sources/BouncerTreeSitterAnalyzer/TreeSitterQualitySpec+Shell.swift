/// bash grammar node and field names the shell specs share, for bash and for zsh read with the bash grammar.
enum ShellNode {
    /// The script, a comment, and a plain word.
    static let program = "program", comment = "comment", word = "word"
    /// A simple command, and the field naming the program it runs.
    static let command = "command", nameField = "name"
    static let functionDefinition = "function_definition"
    /// An `if`, and its `elif` and `else` clauses, which the grammar keeps as the `if`'s children.
    static let ifStatement = "if_statement", elifClause = "elif_clause", elseClause = "else_clause"
    /// A `while` or `until` loop, a `case`, and one of its items.
    static let whileStatement = "while_statement", caseStatement = "case_statement", caseItem = "case_item"
    /// A `&&` or `||` command list (one operator each), a `!` command, and a command with redirections.
    static let list = "list", negatedCommand = "negated_command", redirectedStatement = "redirected_statement"
    /// A test's or arithmetic's binary operation, and the arithmetic ternary.
    static let binaryExpression = "binary_expression", ternaryExpression = "ternary_expression"
    /// A `local`/`declare`/`export` command, an assignment, and a variable's name.
    static let declarationCommand = "declaration_command", variableAssignment = "variable_assignment",
        variableName = "variable_name"
    /// A double-quoted string, and a word made of several parts (`$dir/build`).
    static let string = "string", concatenation = "concatenation"
    /// `$name` and `${…}` expansions, and a special parameter's name (the `#` of `$#`).
    static let simpleExpansion = "simple_expansion", expansion = "expansion",
        specialVariableName = "special_variable_name"
    /// `while` (which `until` is too), `for … in`, and the C-style `for ((…))`.
    static let loops: Set<String> = [whileStatement, "for_statement", "c_style_for_statement"]
    /// The statements that branch or repeat.
    static let branches = loops.union([ifStatement, caseStatement])
    /// The decision points: `if` and `elif`, the loops, each `case` item, a `&&`/`||` command list, and the
    /// arithmetic ternary; a `[[ a && b ]]` test's operators count through `binaryExpression`.
    static let decisions = loops.union([ifStatement, elifClause, caseItem, list, ternaryExpression])
    /// An `if`'s other branches.
    static let clauses: Set<String> = [elifClause, elseClause]
    static let logicalOperators: Set<String> = ["&&", "||"]
    /// The commands that leave a function, a script, or a loop.
    static let jumps: Set<String> = ["return", "exit", "break", "continue"]
    /// The nodes whose named children are statements: the script, `{ }` and `( )` groups, a loop's `do … done`, an
    /// `if`'s branches (after its condition), and a `case` item (after its patterns).
    static let blocks: Set<String> = clauses.union(
        [program, "compound_statement", "subshell", "do_group", ifStatement, caseItem]
    )
}

/// The shells' node types for the function-shape and single-location rules.
///
/// Shell functions take no declared parameters and shells have no types, so the parameter, cohesion, and
/// type-shape rules have nothing to read. `return`, `exit`, `break`, and `continue` are plain commands to the
/// grammar, so they're jumps by name, and an `if` keeps its `then` statements as its own children, ahead of its
/// `elif` and `else` clauses. Returns aren't counted, and the design-smell, call-chain, and flow facts aren't
/// mapped, since a shell has no objects or member calls.
extension TreeSitterQualitySpec {
    /// The shells' quality node types. Branches and loops nest; `elif` and `else` score one flat, and so does each
    /// new `&&`/`||` run in a test. There are no parameter lists: a shell function reads its arguments as `$1`, `$2`,
    /// and `$@`.
    static let shell = TreeSitterQualitySpec(
        complexity: ComplexitySpec(
            nestingNodeTypes: ShellNode.branches, elseNodeTypes: ShellNode.clauses, elseIfParentTypes: [],
            alternativeField: nil, ternaryNodeType: ShellNode.ternaryExpression,
            logicalNodeType: ShellNode.binaryExpression, logicalOperators: ShellNode.logicalOperators,
            closureNodeTypes: [], returnNodeType: "return_statement"
        ),
        parameters: ParameterSpec(
            ignoredNodeTypes: [], receiverNames: [], groupedNameNodeType: nil, booleanTypeField: "type",
            booleanTypeText: "", defaultFields: [], booleanLiteralNodeTypes: []
        ),
        statements: shellStatements, numbers: shellNumbers, markers: [], cohesion: nil, initializerNames: [],
        conventions: shellConventions, shapes: .shell
    )

    /// Statement lists, and jumps by command name, looked through a redirection (`return 1 2>/dev/null`); a
    /// comment, or an `if`'s `elif` and `else` after its `then` branch returns, isn't unreachable.
    private static let shellStatements: StatementSpec = {
        var spec = StatementSpec(
            catchNodeType: nil, noOpNodeTypes: [], blockNodeTypes: ShellNode.blocks, jumpNodeTypes: [],
            hoistedNodeTypes: ShellNode.clauses.union([ShellNode.comment]),
            wrapperNodeTypes: [ShellNode.redirectedStatement]
        )
        spec.jumpCalls = [FieldMatch(nodeType: ShellNode.command, field: ShellNode.nameField, texts: ShellNode.jumps)]
        return spec
    }()

    /// Number literals, and what names them. A command's argument reads as a setting (`exit 3`, `sleep 30`,
    /// `head -n 20`), as does an assignment, a redirection (`>&2`), a `case` pattern, a `for` list, and a
    /// `${x:0:8}` slice; arithmetic and strings pass a number up to those, and one compared with `$#` is the
    /// number of arguments expected. What's left is a number compared in a test (`[[ $tries -gt 5 ]]`,
    /// `(( n > 5 ))`) or bounding a C-style `for`.
    private static let shellNumbers = NumberSpec(
        literalNodeTypes: ["number"], allowed: ["0", "1", "2"],
        namingParents: [
            ShellNode.command, ShellNode.variableAssignment, ShellNode.declarationCommand, "file_redirect",
            ShellNode.caseItem, "for_statement", ShellNode.expansion
        ],
        transparentParents: [
            ShellNode.binaryExpression, "unary_expression", "postfix_expression", "parenthesized_expression",
            ShellNode.ternaryExpression, "arithmetic_expansion", ShellNode.string, ShellNode.concatenation,
            "subscript", "array"
        ],
        countOperands: ["$#"]
    )

    /// `else` after a jump, read from an `if`'s own children.
    private static let shellConventions: ConventionSpec = {
        var spec = ConventionSpec(ifNodeType: ShellNode.ifStatement, rootNodeTypes: [ShellNode.program])
        spec.ifClauseNodeTypes = ShellNode.clauses
        return spec
    }()
}

extension ShapeSpec {
    /// The shells' shape node types: `&&`/`||` chains in a `[[ ]]` test, and `local` declarations as locals (read by
    /// `ShellRoles`).
    static let shell: ShapeSpec = {
        var spec = ShapeSpec(rootNodeTypes: [ShellNode.program])
        spec.logical = LogicalSpec(
            nodeType: ShellNode.binaryExpression, operators: ShellNode.logicalOperators,
            parenthesizedNodeType: "parenthesized_expression", negationNodeType: "unary_expression",
            negationOperandField: ""
        )
        return spec
    }()
}
