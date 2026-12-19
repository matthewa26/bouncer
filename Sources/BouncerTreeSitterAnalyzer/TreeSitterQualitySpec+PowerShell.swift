/// PowerShell's node types for the function-shape, cohesion, flow, and size rules.
///
/// `return`, `throw`, `exit`, `break`, and `continue` are one `flow_control_statement`, and an `if` keeps its branch in
/// a `statement_block` with no field. Locals are the variables a function assigns (read by `PowerShellRoles`). A
/// `[bool]` class-method parameter is a flag; a `[switch]` one is PowerShell's idiom for an option and isn't. Tests
/// are Pester's `It` blocks in `*.Tests.ps1` files, asserting with `Should` or `Assert-MockCalled`. Returns aren't
/// counted, and the design-smell and call-chain facts aren't mapped, since commands don't chain as member calls do.
extension TreeSitterQualitySpec {
    /// Branches, loops, `switch`, `catch`, and `trap` nest; an `elseif` and an `else` score one flat, and so does each
    /// new `-and`/`-or` run.
    private static let powershellComplexity = ComplexitySpec(
        nestingNodeTypes: PowerShellNode.branches,
        elseNodeTypes: [PowerShellNode.elseifClause, PowerShellNode.elseClause], elseIfParentTypes: [],
        alternativeField: nil, ternaryNodeType: nil, logicalNodeType: PowerShellNode.logicalExpression,
        logicalOperators: PowerShellQuality.logicalOperators, closureNodeTypes: [], returnNodeType: "return_statement"
    )

    /// `param()` entries and method parameters, without comments; a `[bool]` one is a flag.
    private static let powershellParameters = ParameterSpec(
        ignoredNodeTypes: [PowerShellNode.comment], receiverNames: [], groupedNameNodeType: nil,
        booleanTypeField: "type", booleanTypeText: "[bool]", defaultFields: [], booleanLiteralNodeTypes: [],
        booleanTypeAliases: ["[Bool]", "[boolean]", "[Boolean]", "[System.Boolean]"],
        typeChildNodeType: PowerShellNode.typeLiteral
    )

    /// Statement lists, the `{ }` blocks around them, and `catch`; every flow-control statement jumps, and only a
    /// comment may follow one.
    private static let powershellStatements = StatementSpec(
        catchNodeType: PowerShellNode.catchClause, noOpNodeTypes: [],
        blockNodeTypes: [PowerShellNode.statementList, PowerShellNode.statementBlock],
        jumpNodeTypes: [PowerShellNode.flowControl], hoistedNodeTypes: [PowerShellNode.comment]
    )

    /// Number literals, and what names them. A command's argument reads as a setting (`Start-Sleep -Seconds 30`), as
    /// does a method's (`$s.Substring(0, 8)`), an assignment, a parameter default, a hashtable entry, a class
    /// property, an enum member, an attribute's argument (`[ValidateRange(1, 10)]`), a `switch` clause, an index, a
    /// value a statement outputs (`default { 3 }`), and a `return` or `exit` code. What's left is a number compared
    /// in a condition (`if ($tries -gt 5)`) or bounding a `for`.
    private static let powershellNumbers = NumberSpec(
        literalNodeTypes: PowerShellNode.numbers, allowed: ["0", "1", "2", "0.0", "1.0"],
        namingParents: PowerShellQuality.numberNamingParents, transparentParents: PowerShellQuality.expressionNodeTypes
    )

    /// Class methods, properties (named by their `$variable`), `$this.x` access, and `static` as a member's attribute.
    private static let powershellCohesion: CohesionSpec = {
        var spec = CohesionSpec(
            methodNodeTypes: [PowerShellNode.classMethod], fieldNameFields: [PowerShellNode.classProperty: "name"],
            memberAccessNodeType: PowerShellNode.memberAccess, objectField: "", propertyField: "",
            receiverText: PowerShellQuality.receiver, staticKeyword: PowerShellQuality.staticKeyword
        )
        (spec.readsAccessText, spec.modifierNodeType) = (true, PowerShellNode.classAttribute)
        (spec.fieldNameNodeType, spec.fieldSigil) = (PowerShellNode.variable, "$")
        return spec
    }()

    /// `else` or `elseif` after a branch that exits, and Pester tests.
    private static let powershellConventions: ConventionSpec = {
        var spec = ConventionSpec(
            ifNodeType: PowerShellNode.ifStatement, rootNodeTypes: [PowerShellNode.program], tests: powershellTests
        )
        spec.ifClauseNodeTypes = [PowerShellNode.elseifClauses, PowerShellNode.elseClause]
        return spec
    }()

    /// Pester tests: the script block an `It` runs, in a `*.Tests.ps1` file, asserting with `Should` (Pester 4's
    /// `Should Be` and 5's `Should -Be` and `Should -Invoke`) or `Assert-MockCalled`/`Assert-VerifiableMock`.
    private static let powershellTests: TestSpec = {
        var spec = TestSpec(
            callbackCallees: PowerShellQuality.testCommands, namePattern: nil,
            assertionPattern: #"(?i)\bShould\b|\bAssert-(MockCalled|VerifiableMock)\b"#
        )
        spec.pathPattern = #"(?i)\.tests\.ps1$"#
        spec.callbackArgument = PowerShellQuality.blockArgument
        return spec
    }()

    /// PowerShell's quality node types, from the parts above.
    static let powershell = TreeSitterQualitySpec(
        complexity: powershellComplexity, parameters: powershellParameters, statements: powershellStatements,
        numbers: powershellNumbers, markers: [], cohesion: powershellCohesion,
        initializerNames: [PowerShellRoles.constructorName], conventions: powershellConventions, shapes: .powershell,
        flow: .powershell
    )
}

/// The PowerShell words and node groups the quality, shape, and flow specs share.
enum PowerShellQuality {
    /// `-and` and `-or` in every case they're commonly written in, since the parse tree keeps the source's spelling.
    static let logicalOperators: Set<String> = ["-and", "-And", "-AND", "-or", "-Or", "-OR"]
    /// A method's own object, and the attribute that makes a member belong to its class.
    static let receiver = "$this", staticKeyword = "static"
    /// The Pester command whose script block is a test.
    static let testCommands: Set = ["It", "it", "IT"]
    /// The Pester and DSC commands whose script blocks are a suite or configuration, not code to measure.
    static let suiteCommands: Set = [
        "Describe", "describe", "Context", "context", "It", "it", "BeforeAll", "BeforeEach", "AfterAll", "AfterEach",
        "BeforeDiscovery", "InModuleScope", "Configuration", "Node"
    ]
    /// Where a script block passed to a command sits: in its `command_elements`, wrapped in the single-operand
    /// expressions every argument is.
    static let blockArgument = CallArgument(
        listNodeType: PowerShellNode.elementsField, calleeField: PowerShellNode.commandNameField,
        wrapperNodeTypes: ["unary_expression", "array_literal_expression"]
    )
    /// The nodes that give a number a name: see `powershellNumbers`.
    static let numberNamingParents: Set<String> = [
        PowerShellNode.assignment, "script_parameter_default", "hash_entry", PowerShellNode.classProperty,
        "enum_member", PowerShellNode.elementsField, "attribute_argument", PowerShellNode.switchClauseCondition,
        "element_access", "argument_list", PowerShellNode.flowControl, PowerShellNode.statementList
    ]
    /// The expression nodes a number passes through on its way to what names it, one per precedence level.
    static let expressionNodeTypes: Set<String> = [
        "integer_literal", "unary_expression", "expression_with_unary_operator", "array_literal_expression",
        "range_expression", "format_expression", "multiplicative_expression", PowerShellNode.additiveExpression,
        "comparison_expression",
        "bitwise_expression", PowerShellNode.logicalExpression, PowerShellNode.parenthesized, PowerShellNode.pipeline,
        "pipeline_chain", "cast_expression", "argument_expression", "argument_expression_list",
        "logical_argument_expression", "bitwise_argument_expression", "comparison_argument_expression",
        "additive_argument_expression", "multiplicative_argument_expression", "format_argument_expression",
        "range_argument_expression"
    ]
}

extension ShapeSpec {
    /// PowerShell's shape node types: classes and enums as types, script blocks as closures (Pester and DSC blocks
    /// aside), and `-and`/`-or` chains; locals are read by `PowerShellRoles`.
    static let powershell: ShapeSpec = {
        var spec = ShapeSpec(
            typeNodeTypes: Dictionary(uniqueKeysWithValues: PowerShellRoles.types.map { ($0, "name") }),
            rootNodeTypes: [PowerShellNode.statementList], closureNodeTypes: [PowerShellNode.scriptBlockExpression],
            suiteCallees: PowerShellQuality.suiteCommands, suiteArgument: PowerShellQuality.blockArgument
        )
        spec.logical = LogicalSpec(
            nodeType: PowerShellNode.logicalExpression, operators: PowerShellQuality.logicalOperators,
            parenthesizedNodeType: PowerShellNode.parenthesized, negationNodeType: "expression_with_unary_operator",
            negationOperandField: ""
        )
        return spec
    }()
}

extension FlowSpec {
    /// PowerShell's flow node types: an `if`'s branch is its block, its `elseif`s sit in a wrapper, a `switch`'s
    /// clauses in another, and a `try`'s `catch`es in a third. Loop jumps aren't counted, since `break` and `continue`
    /// share a node type with `return`.
    static let powershell: FlowSpec = {
        var spec = FlowSpec(
            elifNodeType: PowerShellNode.elseifClause, loopNodeTypes: PowerShellNode.loops,
            switchNodeTypes: [PowerShellNode.switchStatement], caseNodeTypes: [PowerShellNode.switchClause],
            defaultCaseNodeTypes: [], tryNodeTypes: [PowerShellNode.tryStatement],
            handlerNodeTypes: [PowerShellNode.catchClauses], breakTargetNodeTypes: [PowerShellNode.switchStatement],
            caseContainerNodeTypes: [PowerShellNode.switchBody, PowerShellNode.switchClauses],
            baseCaseNodeTypes: PowerShellNode.branches.union([PowerShellNode.tryStatement, PowerShellNode.flowControl]),
            selfReceiver: PowerShellQuality.receiver, atomicOperandTypes: PowerShellNode.strings
        )
        spec.alternativeFields = [PowerShellNode.elseifClauses, PowerShellNode.elseClause]
        spec.elifContainerNodeType = PowerShellNode.elseifClauses
        return spec
    }()
}
