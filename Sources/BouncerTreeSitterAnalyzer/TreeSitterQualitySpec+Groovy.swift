/// Groovy grammar node and field names the Groovy specs share.
enum GroovyNode {
    static let closure = "closure"
    static let classDefinition = "class_definition"
    static let functionDefinition = "function_definition"
    static let functionCall = "function_call"
    static let juxtFunctionCall = "juxt_function_call"
    static let argumentList = "argument_list"
    static let parameterList = "parameter_list"
    static let ifStatement = "if_statement"
    static let switchStatement = "switch_statement"
    static let tryStatement = "try_statement"
    static let caseClause = "case"
    static let ternaryOp = "ternary_op"
    static let binaryOp = "binary_op"
    static let declaration = "declaration"
    static let identifier = "identifier"
    static let sourceFile = "source_file"
    static let functionField = "function"
    static let argumentsField = "args"
    static let annotation = "annotation"
    static let loops: Set<String> = ["for_loop", "for_in_loop", "while_loop", "do_while_loop"]
    /// The statements that branch or repeat.
    static let branches = loops.union([ifStatement, switchStatement])
    /// The decision points: `if` (an `else if` is one too), the loops, each `case`, and the ternary.
    static let decisions = loops.union([ifStatement, caseClause, ternaryOp])
    /// Where a `closure` sits as a statement, in a block or at the top of a script.
    static let statementParents: Set<String> = [closure, sourceFile]
    /// The parents a `closure` is a block of rather than a closure: the constructs it's the body of, a block or the
    /// script it's a bare statement in, a `case`, and the grammar's error recovery.
    static let blockOwners = loops.union(statementParents).union(
        [classDefinition, functionDefinition, ifStatement, tryStatement, caseClause, "pipeline", "ERROR"]
    )
    /// The words that open an enum or trait, which the grammar reads as identifiers.
    static let typeKeywords: Set<String> = ["enum", "trait"]
    /// Line and block comments, and Groovydoc.
    static let comments: Set<String> = ["comment", "groovy_doc"]
    /// `&&` and `||`; the elvis `?:` picks a value rather than a path, so it isn't counted.
    static let logicalOperators: Set<String> = ["&&", "||"]
}

/// Groovy's node types for the function-shape, cohesion, flow, and size rules.
///
/// A `boolean` parameter, or one defaulting to `true`/`false`, is a flag. The grammar parses one `catch` per `try`,
/// in the `try_statement`'s own fields, so a second `catch` and its block are misread; only the first is checked
/// for being empty, and the catch isn't a branch of its own. A `throw` isn't a statement the grammar knows, so it
/// isn't a jump. The design-smell facts and the call-chain rules read a call's member access through fields, which
/// Groovy's `dotted_identifier` doesn't have, so they aren't mapped.
extension TreeSitterQualitySpec {
    /// Groovy's quality node types.
    static let groovy = TreeSitterQualitySpec(
        complexity: groovyComplexity, parameters: groovyParameters, statements: groovyStatements,
        numbers: groovyNumbers, markers: [], cohesion: groovyCohesion, initializerNames: [GroovyRoles.constructorName],
        conventions: groovyConventions, shapes: .groovy, flow: .groovy
    )

    /// Blocks and jumps; a `try_statement` holds its `catch` block in its `catch_body` field.
    private static let groovyStatements: StatementSpec = {
        var spec = StatementSpec(
            catchNodeType: GroovyNode.tryStatement, noOpNodeTypes: [],
            blockNodeTypes: [GroovyNode.closure, GroovyNode.caseClause], jumpNodeTypes: ["return", "break", "continue"],
            hoistedNodeTypes: GroovyNode.comments.union([GroovyNode.functionDefinition, GroovyNode.classDefinition])
        )
        spec.catchBodyField = "catch_body"
        return spec
    }()

    /// Parameters, without comments or the grammar's error nodes; a `boolean` one is a flag.
    private static let groovyParameters = ParameterSpec(
        ignoredNodeTypes: GroovyNode.comments.union(["ERROR"]), receiverNames: [], groupedNameNodeType: nil,
        booleanTypeField: "type", booleanTypeText: "boolean", defaultFields: ["value"],
        booleanLiteralNodeTypes: ["boolean_literal"], booleanTypeAliases: ["Boolean"]
    )

    /// Number literals (the grammar folds a leading `-` into one), and what names them: declarations,
    /// assignments, parameter defaults, map entries, `case` labels, annotations, and a command-style call's
    /// argument, such as Gradle's `maxParallelForks 4`, which reads as a setting.
    private static let groovyNumbers = NumberSpec(
        literalNodeTypes: ["number_literal"], allowed: ["0", "1", "2", "-1", "0.0", "1.0"],
        namingParents: [
            GroovyNode.declaration, "assignment", "parameter", "map_item", GroovyNode.caseClause, GroovyNode.annotation,
            GroovyNode.juxtFunctionCall
        ],
        transparentParents: [
            "parenthesized_expression", "unary_op", GroovyNode.binaryOp, GroovyNode.argumentList,
            GroovyNode.functionCall, "list", "index"
        ]
    )

    /// Methods, declared fields, and fields reached as `this.x` or by their bare name; `static` is a `modifier`.
    private static let groovyCohesion: CohesionSpec = {
        var spec = CohesionSpec(
            methodNodeTypes: [GroovyNode.functionDefinition], fieldNameFields: [GroovyNode.declaration: "name"],
            memberAccessNodeType: "dotted_identifier", objectField: "", propertyField: "", receiverText: "this",
            staticKeyword: "static"
        )
        (spec.readsAccessText, spec.reachesBareFields, spec.modifierNodeType) = (true, true, "modifier")
        return spec
    }()

    /// Branches and loops nest; an `else` (an `else_body` field) scores one flat, and so does each new logical run.
    private static let groovyComplexity = ComplexitySpec(
        nestingNodeTypes: GroovyNode.branches, elseNodeTypes: [], elseIfParentTypes: [GroovyNode.ifStatement],
        alternativeField: FlowSpec.groovyElseField, ternaryNodeType: GroovyNode.ternaryOp,
        logicalNodeType: GroovyNode.binaryOp, logicalOperators: GroovyNode.logicalOperators, closureNodeTypes: [],
        returnNodeType: "return"
    )

    /// `else` after a jump, `instanceof`, tests, and plain string literals.
    private static let groovyConventions = ConventionSpec(
        ifNodeType: GroovyNode.ifStatement, rootNodeTypes: [GroovyNode.sourceFile],
        typeChecks: [
            FieldMatch(nodeType: GroovyNode.binaryOp, field: "operator", texts: ["instanceof", "!instanceof"])
        ],
        tests: groovyTests,
        stringNodeTypes: ["string"], stringContentTypes: ["string_content"], interpolationTypes: ["interpolation"]
    )

    /// Tests, only in test files (see `GroovySyntax.testPathPattern`): a Spock feature method, named by a string, a
    /// JUnit 3 `test…` method, or one annotated `@Test`. Assertions are `assert` and the `assert…` calls, a Spock
    /// `then:` or `expect:` block, whose lines are conditions, and Spock's `thrown`, `notThrown`, and
    /// `noExceptionThrown`, and Mockito's `verify`.
    private static let groovyTests: TestSpec = {
        var spec = TestSpec(
            callbackCallees: [], namePattern: #"\s|^test"#,
            assertionPattern: #"(?m)\bassert\w*\b|^\s*(then|expect)\s*:|\b(thrown|notThrown|noExceptionThrown|"#
                + #"verify\w*)\s*\("#,
            attributePattern: #"^@Test\b"#
        )
        (spec.attributeChildNodeType, spec.pathPattern) = (GroovyNode.annotation, GroovySyntax.testPathPattern)
        return spec
    }()
}

extension FlowSpec {
    /// The field holding an `if`'s `else` branch, or the `if_statement` of an `else if`.
    static let groovyElseField = "else_body"

    /// Groovy's flow node types. Groovydoc's `@param` tags aren't checked for completeness, and a `switch`'s
    /// `default` is a `case` like any other, so a `switch` always counts a path for nothing matching.
    static let groovy: FlowSpec = {
        var spec = FlowSpec(
            loopNodeTypes: GroovyNode.loops, switchNodeTypes: [GroovyNode.switchStatement],
            caseNodeTypes: [GroovyNode.caseClause], defaultCaseNodeTypes: [], tryNodeTypes: [GroovyNode.tryStatement],
            handlerNodeTypes: [], breakTargetNodeTypes: [GroovyNode.switchStatement],
            jumps: LoopJumpSpec(breakNodeTypes: ["break"], continueNodeTypes: ["continue"]),
            caseContainerNodeTypes: ["switch_block"],
            baseCaseNodeTypes: GroovyNode.branches.union([GroovyNode.ternaryOp, GroovyNode.tryStatement]),
            selfReceiver: "this", atomicOperandTypes: ["string"]
        )
        (spec.ifNodeType, spec.consequenceField) = (GroovyNode.ifStatement, "body")
        spec.classDecorationTypes = [GroovyNode.annotation, "generic_parameters"]
        return spec
    }()
}

extension ShapeSpec {
    /// Groovy's shape node types: classes and interfaces, and enum and trait blocks, as types; real closures, outside
    /// a build script's configuration and a Spock block such as `with(result) { … }`; `&&`/`||` chains; and
    /// declarations as locals.
    static let groovy: ShapeSpec = {
        var spec = ShapeSpec(rootNodeTypes: [GroovyNode.sourceFile], closureNodeTypes: [GroovyNode.closure])
        spec.typeNodeTypes = [GroovyNode.classDefinition: "name", GroovyNode.closure: "name"]
        spec.suiteCallees = GroovySyntax.spockBlockCallees
        spec.logical = LogicalSpec(
            nodeType: GroovyNode.binaryOp, operators: GroovyNode.logicalOperators,
            parenthesizedNodeType: "parenthesized_expression", negationNodeType: "unary_op", negationOperandField: ""
        )
        spec.locals = LocalSpec(declarationNodeTypes: [GroovyNode.declaration: "name"])
        return spec
    }()
}
