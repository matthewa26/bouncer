/// Java's node types for the function-shape, cohesion, flow, and size rules.
///
/// A `boolean` or `Boolean` parameter is a flag. Methods call each other bare (`helper()`) or through `this`, which
/// ties them together for cohesion, and reach fields bare or through `this`. The design-smell facts, the call-chain
/// rules, and the recursion check read a call's callee field, which Java's `method_invocation` doesn't have (it
/// names its receiver and method apart), so they aren't mapped. Javadoc's `@param` tags aren't checked for
/// completeness.
extension TreeSitterQualitySpec {
    /// Branches, loops, `switch`, and `catch` nest; an `else` (an `alternative` field) scores one flat, and so does
    /// each new logical run.
    private static let javaComplexity = ComplexitySpec(
        nestingNodeTypes: JavaNode.branches.union([JavaNode.catchClause]), elseNodeTypes: [],
        elseIfParentTypes: [JavaNode.ifStatement], alternativeField: "alternative", ternaryNodeType: JavaNode.ternary,
        logicalNodeType: JavaNode.binaryExpression, logicalOperators: JavaNode.logicalOperators, closureNodeTypes: [],
        returnNodeType: "return_statement"
    )

    /// Parameters and varargs, without comments or a receiver parameter (`Widget this`); a `boolean` one is a flag.
    private static let javaParameters = ParameterSpec(
        ignoredNodeTypes: JavaNode.comments.union(["receiver_parameter"]), receiverNames: [],
        groupedNameNodeType: nil, booleanTypeField: "type", booleanTypeText: JavaNode.booleanType, defaultFields: [],
        booleanLiteralNodeTypes: [], booleanTypeAliases: ["Boolean"]
    )

    /// Blocks, a constructor's body, and a classic `case` group; a local class may follow a jump.
    private static let javaStatements = StatementSpec(
        catchNodeType: JavaNode.catchClause, noOpNodeTypes: [],
        blockNodeTypes: ["block", "constructor_body", JavaNode.caseGroup], jumpNodeTypes: JavaNode.jumps,
        hoistedNodeTypes: JavaNode.comments.union(JavaNode.types)
    )

    /// Number literals (a leading `-` is a `unary_expression`), and what names them: variables and fields,
    /// assignments, annotation arguments and defaults, `case` labels, and an enum constant's arguments.
    private static let javaNumbers = NumberSpec(
        literalNodeTypes: JavaNode.numbers, allowed: ["0", "1", "2", "0L", "1L", "0.0", "1.0"],
        namingParents: [
            JavaNode.variableDeclarator, "assignment_expression", "element_value_pair", "annotation_argument_list",
            "annotation_type_element_declaration", JavaNode.switchLabel, "enum_constant"
        ],
        transparentParents: [
            JavaNode.parenthesized, JavaNode.unaryExpression, JavaNode.binaryExpression, "argument_list",
            JavaNode.methodInvocation, JavaNode.objectCreation, "array_initializer", "array_creation_expression",
            "dimensions_expr", "cast_expression", "element_value_array_initializer"
        ]
    )

    /// Methods, fields (each `variable_declarator` of a `field_declaration`), `this.x` and bare field access, and
    /// calls between methods; `static` is one of a member's `modifiers`.
    private static let javaCohesion: CohesionSpec = {
        var spec = CohesionSpec(
            methodNodeTypes: [JavaNode.methodDeclaration], fieldNameFields: [JavaNode.fieldDeclaration: "name"],
            memberAccessNodeType: JavaNode.fieldAccess, objectField: "object", propertyField: "field",
            receiverText: "this", staticKeyword: JavaNode.staticKeyword
        )
        (spec.fieldElementNodeType, spec.reachesBareFields) = (JavaNode.variableDeclarator, true)
        (spec.modifierNodeType, spec.selfCallNodeType) = (JavaNode.modifiers, JavaNode.methodInvocation)
        return spec
    }()

    /// `else` after a jump, `instanceof`, tests, declared names, and plain string literals.
    private static let javaConventions = ConventionSpec(
        ifNodeType: JavaNode.ifStatement, rootNodeTypes: [JavaNode.program],
        typeChecks: [FieldMatch(nodeType: "instanceof_expression", field: nil, texts: [])],
        tests: javaTests,
        nameFields: [JavaNode.variableDeclarator: "name", "formal_parameter": "name"],
        loopNodeTypes: ["for_statement"],
        stringNodeTypes: [JavaNode.stringLiteral], stringContentTypes: ["string_fragment", "multiline_string_fragment"],
        interpolationTypes: ["string_interpolation"]
    )

    /// Tests, only in test files (see `JavaSyntax.testPathPattern`): a method annotated `@Test` (JUnit 4 and 5, and
    /// TestNG), `@ParameterizedTest`, `@RepeatedTest`, `@TestFactory`, or `@TestTemplate`. Assertions are `assert` and
    /// the `assert…` calls (JUnit, AssertJ, Hamcrest, Truth), `fail(…)`, Mockito's `verify…`, and an expected
    /// exception declared on the annotation (`expected =`, `expectedExceptions =`).
    private static let javaTests: TestSpec = {
        var spec = TestSpec(
            callbackCallees: [], namePattern: nil,
            assertionPattern: #"\bassert\w*\b|\b(verify\w*|fail|expect\w*)\s*\(|\bexpected(Exceptions)?\s*="#,
            attributePattern: #"@(\w+\.)*(Test|ParameterizedTest|RepeatedTest|TestFactory|TestTemplate)\b"#
        )
        (spec.attributeChildNodeType, spec.pathPattern) = (JavaNode.modifiers, JavaSyntax.testPathPattern)
        return spec
    }()

    /// Java's quality node types, from the parts above.
    static let java = TreeSitterQualitySpec(
        complexity: javaComplexity, parameters: javaParameters, statements: javaStatements, numbers: javaNumbers,
        markers: [], cohesion: javaCohesion, initializerNames: [JavaRoles.constructorName],
        conventions: javaConventions, shapes: .java, flow: .java
    )
}


extension FlowSpec {
    /// Java's flow node types. A `switch`'s `default` is a case like any other here, so a `switch` always counts a
    /// path for nothing matching.
    static let java: FlowSpec = {
        var spec = FlowSpec(
            loopNodeTypes: JavaNode.loops, switchNodeTypes: [JavaNode.switchExpression], caseNodeTypes: JavaNode.cases,
            defaultCaseNodeTypes: [], tryNodeTypes: ["try_statement", "try_with_resources_statement"],
            handlerNodeTypes: [JavaNode.catchClause], breakTargetNodeTypes: [JavaNode.switchExpression],
            labeledNodeType: "labeled_statement", labelNodeTypes: [JavaNode.identifier],
            caseContainerNodeTypes: ["switch_block"],
            baseCaseNodeTypes: JavaNode.branches.union([JavaNode.ternary, "try_statement", JavaNode.throwStatement]),
            selfReceiver: "this", atomicOperandTypes: [JavaNode.stringLiteral, "character_literal"]
        )
        spec.classDecorationTypes = ["super_interfaces", JavaNode.typeParameters, "permits"]
        return spec
    }()
}

extension ShapeSpec {
    /// Java's shape node types: classes, interfaces, enums, records, and annotation types as types; lambdas as
    /// closures; `&&`/`||` chains; type parameters; and variables, fields, and parameters as names and locals.
    static let java = ShapeSpec(
        typeNodeTypes: Dictionary(uniqueKeysWithValues: JavaNode.types.map { ($0, "name") }),
        rootNodeTypes: [JavaNode.program], closureNodeTypes: [JavaNode.lambda], logical: javaLogical,
        generics: GenericSpec(listNodeType: JavaNode.typeParameters, parameterNodeType: "type_parameter",
                              groupedNameNodeType: nil),
        names: javaNames, locals: LocalSpec(declarationNodeTypes: [JavaNode.variableDeclarator: "name"])
    )

    /// `&&` and `||` chains, through parentheses and `!`.
    private static let javaLogical = LogicalSpec(
        nodeType: JavaNode.binaryExpression, operators: JavaNode.logicalOperators,
        parenthesizedNodeType: JavaNode.parenthesized, negationNodeType: JavaNode.unaryExpression,
        negationOperandField: "operand"
    )

    /// Variables and fields, typed by their value; and parameters, typed by their declaration.
    private static let javaNames = NameSpec(
        sources: [
            NameSource(nodeType: JavaNode.variableDeclarator, nameField: "name", valueField: "value"),
            NameSource(nodeType: "formal_parameter", nameField: "name", typeField: "type", isParameter: true)
        ],
        literalTypes: [
            JavaNode.stringLiteral: "String", "decimal_integer_literal": "int",
            "decimal_floating_point_literal": "double", "true": JavaNode.booleanType, "false": JavaNode.booleanType,
            "character_literal": "char"

        ],
        constructorFields: [JavaNode.objectCreation: "type"]
    )
}
