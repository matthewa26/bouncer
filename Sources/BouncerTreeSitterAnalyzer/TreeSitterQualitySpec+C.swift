/// C's and C++'s node types for the function-shape, cohesion, flow, and size rules.
///
/// Statements and expressions are C's in both grammars; C++ adds `try`/`catch` (`try_statement`, `catch_clause`),
/// `throw_statement`, the range `for` (`for_range_loop`), lambdas (`lambda_expression`, measured as closures), and
/// `this->x` member access (`field_expression`), which LCOM4 reads as a method touching field `x`, beside a field
/// reached by its bare name. Preprocessor lines inside a block are never unreachable. A `bool` parameter is a flag.
/// The design-smell facts (coupling, feature envy) aren't mapped.
extension TreeSitterQualitySpec {
    /// C's quality node types; C has no classes, so cohesion isn't measured.
    static let c = TreeSitterQualitySpec( // bouncer:disable-line short-identifier -- the language's name
        complexity: cComplexity(loops: CNode.loops, closures: []),
        parameters: cParameters,
        statements: cStatements,
        numbers: cNumbers(extraNamingParents: []),
        markers: [],
        cohesion: nil,
        initializerNames: [],
        conventions: cConventions(loops: CNode.loops, tests: cTests),
        shapes: .c,
        flow: .c
    )

    /// C++'s quality node types; a constructor and destructor are initializers.
    static let cpp = TreeSitterQualitySpec(
        complexity: cComplexity(loops: CNode.cppLoops, closures: [CNode.lambda]),
        parameters: cParameters,
        statements: cppStatements,
        numbers: cNumbers(extraNamingParents: ["optional_parameter_declaration", "template_argument_list"]),
        markers: [],
        cohesion: cppCohesion,
        initializerNames: [CDeclarationSpec.constructorName, CDeclarationSpec.destructorName],
        conventions: cConventions(loops: CNode.cppLoops, tests: cppTests),
        shapes: .cpp,
        flow: .cpp
    )

    /// Values written as declarations, assignments, `case` labels, enumerators, initializers, array sizes, and
    /// bit-field widths name their numbers.
    static let cNumberNamingParents: Set<String> = [
        "init_declarator", "assignment_expression", CNode.caseStatement, "enumerator", "initializer_pair",
        "bitfield_clause", "array_declarator", CNode.field
    ]

    /// The expressions a number passes through on its way to what names it.
    static let cNumberTransparentParents: Set<String> = [
        "parenthesized_expression", "unary_expression", CNode.binaryExpression, "argument_list", CNode.callExpression,
        "initializer_list", "cast_expression"
    ]

    /// Zero, one, two, and minus one, with their float and suffixed spellings.
    private static let cAllowedNumbers: Set<String> = [
        "0", "1", "2", "-1", "0.0", "1.0", "0.0f", "1.0f", "0u", "1u", "0U", "1U", "0L", "1L", "0UL", "1UL"
    ]

    /// C's jumps.
    private static let cJumps: Set<String> = [
        "return_statement", "break_statement", "continue_statement", "goto_statement"
    ]

    /// What may follow a jump without being unreachable: comments, labels, `case`s, and preprocessor lines.
    private static let cHoisted: Set<String> = [
        "comment", "labeled_statement", CNode.caseStatement, "preproc_if", "preproc_ifdef", "preproc_call",
        "preproc_def", "preproc_function_def", "preproc_include"
    ]

    /// C's blocks and jumps.
    private static let cStatements = StatementSpec(
        catchNodeType: nil, noOpNodeTypes: [], blockNodeTypes: [CNode.compoundStatement, CNode.caseStatement],
        jumpNodeTypes: cJumps, hoistedNodeTypes: cHoisted
    )

    /// C++'s blocks and jumps: C's, plus `catch` and `throw`.
    private static let cppStatements = StatementSpec(
        catchNodeType: CNode.catchClause, noOpNodeTypes: [],
        blockNodeTypes: [CNode.compoundStatement, CNode.caseStatement],
        jumpNodeTypes: cJumps.union(["throw_statement"]), hoistedNodeTypes: cHoisted
    )

    /// Branches and loops nest; `else` scores one flat, and an `else if`'s `if` adds nothing of its own.
    ///
    /// - Parameters:
    ///   - loops: The language's loops.
    ///   - closures: Its function expressions.
    /// - Returns: The complexity spec.
    private static func cComplexity(loops: Set<String>, closures: Set<String>) -> ComplexitySpec {
        ComplexitySpec(
            nestingNodeTypes: loops.union([CNode.ifStatement, CNode.switchStatement, CNode.catchClause]),
            elseNodeTypes: ["else_clause"], elseIfParentTypes: ["else_clause"], alternativeField: nil,
            ternaryNodeType: "conditional_expression", logicalNodeType: CNode.binaryExpression,
            logicalOperators: ["&&", "||"], closureNodeTypes: closures, returnNodeType: "return_statement"
        )
    }

    /// Parameters, without `...` or a lone `void`; a `bool` one is a flag.
    private static let cParameters = ParameterSpec(
        ignoredNodeTypes: ["comment", "variadic_parameter"], receiverNames: ["void"], groupedNameNodeType: nil,
        booleanTypeField: "type", booleanTypeText: "bool", defaultFields: ["default_value"],
        booleanLiteralNodeTypes: ["true", "false"], booleanTypeAliases: ["_Bool"]
    )

    /// Number literals, with zero, one, two, and minus one allowed.
    ///
    /// - Parameter extraNamingParents: Constructs beyond C's that name a number, such as a default argument.
    /// - Returns: The number spec.
    private static func cNumbers(extraNamingParents: Set<String>) -> NumberSpec {
        NumberSpec(
            literalNodeTypes: ["number_literal"], allowed: cAllowedNumbers,
            namingParents: cNumberNamingParents.union(extraNamingParents), transparentParents: cNumberTransparentParents
        )
    }

    /// Methods, fields reached as `this->x` or by their bare name; `static` is a storage class specifier.
    private static let cppCohesion: CohesionSpec = {
        var spec = CohesionSpec(
            methodNodeTypes: [CNode.functionDefinition], fieldNameFields: [:], memberAccessNodeType: CNode.fieldAccess,
            objectField: "argument", propertyField: "field", receiverText: "this", staticKeyword: "static"
        )
        (spec.reachesBareFields, spec.modifierNodeType) = (true, "storage_class_specifier")
        return spec
    }()

    /// What counts as an assertion in a C test: Unity's `TEST_ASSERT…`, CMocka's `assert_…`, Check's
    /// `ck_assert…`, CUnit's `CU_ASSERT…`, and the standard `assert`.
    private static let cAssertions = #"\b(TEST_ASSERT\w*|assert\w*|ck_assert\w*|CU_ASSERT\w*|TEST_FAIL\w*)\s*\("#

    /// C tests: `test…` functions in a `test/` or `tests/` folder or a `test_….c` or `…_test.c` file.
    private static let cTests: TestSpec = {
        var spec = TestSpec(callbackCallees: [], namePattern: "^test", assertionPattern: cAssertions)
        spec.pathPattern = #"(^|/)tests?/|(^|/)test_[^/]*\.c$|_test\.c$"#
        return spec
    }()

    /// What counts as an assertion in a C++ test: GoogleTest's `EXPECT_…`, `ASSERT_…`, and `FAIL()`, Catch2's and
    /// doctest's `REQUIRE…` and `CHECK…`, and the standard `assert`.
    private static let cppAssertions =
        #"\b(EXPECT_\w+|ASSERT_\w+|FAIL|ADD_FAILURE|REQUIRE\w*|CHECK\w*|STATIC_REQUIRE\w*|assert)\s*\("#

    /// C++ tests: GoogleTest's `TEST`, `TEST_F`, `TEST_P`, and `TYPED_TEST` macros, and the block after Catch2's
    /// and doctest's `TEST_CASE` and `SCENARIO`.
    private static let cppTests = TestSpec(
        callbackCallees: [], namePattern: "^(TEST|TEST_F|TEST_P|TYPED_TEST|TYPED_TEST_P|TEST_CASE|TEST_CASE_METHOD|"
            + "SCENARIO|TEMPLATE_TEST_CASE|TEMPLATE_PRODUCT_TEST_CASE)$",
        assertionPattern: cppAssertions
    )

    /// C calls and member chains: `a.b()` and `a->b()`.
    private static let cChain = ChainSpec(
        callNodeType: CNode.callExpression, calleeField: "function", memberNodeType: CNode.fieldAccess,
        objectField: "argument", propertyField: "field"
    )

    /// The declarations whose names the naming rules check, each named through its `declarator`.
    private static let cNameFields = Dictionary(uniqueKeysWithValues: [
        "declaration", "init_declarator", "pointer_declarator", "parameter_declaration"
    ].map { ($0, CNode.declaratorField) })

    /// `else` after a jump, C calls and member chains, tests, and the names the naming rules check.
    ///
    /// - Parameters:
    ///   - loops: The loops whose declared variables are exempt from the naming rules.
    ///   - tests: How to recognize tests.
    /// - Returns: The convention spec.
    private static func cConventions(loops: Set<String>, tests: TestSpec) -> ConventionSpec {
        ConventionSpec(
            ifNodeType: CNode.ifStatement, rootNodeTypes: [CNode.translationUnit], chain: cChain, tests: tests,
            nameFields: cNameFields, loopNodeTypes: loops.intersection(["for_statement", "for_range_loop"]),
            stringNodeTypes: ["string_literal"], stringContentTypes: ["string_content"]
        )
    }
}

extension FlowSpec {
    /// C's flow node types. Doxygen's `@param` tags aren't checked for completeness.
    static let c = cFamily( // bouncer:disable-line short-identifier -- the language's name
        loops: CNode.loops, tryNodeTypes: [], handlers: [], selfReceiver: nil
    )

    /// C++'s flow node types: C's, plus `try`/`catch` and a base class marking a deliberate class.
    static let cpp: FlowSpec = {
        var spec = cFamily(
            loops: CNode.cppLoops, tryNodeTypes: ["try_statement"], handlers: [CNode.catchClause], selfReceiver: "this"
        )
        spec.classDecorationTypes = ["base_class_clause"]
        return spec
    }()

    /// What can stop a recursion besides loops and `try`: a branch, the ternary, or a `throw`.
    private static let cBaseCases: Set<String> = [
        CNode.ifStatement, CNode.switchStatement, "conditional_expression", "throw_statement"
    ]

    /// Literals counted as one Halstead operand.
    private static let cAtomicOperands: Set<String> = [
        "string_literal", "char_literal", "concatenated_string", "raw_string_literal"
    ]

    /// Builds a C-family flow spec.
    ///
    /// - Parameters:
    ///   - loops: The loops.
    ///   - tryNodeTypes: The `try` statements.
    ///   - handlers: The clauses that handle an error.
    ///   - selfReceiver: The receiver a method calls itself through.
    /// - Returns: The flow spec.
    private static func cFamily(
        loops: Set<String>, tryNodeTypes: Set<String>, handlers: Set<String>, selfReceiver: String?
    ) -> FlowSpec {
        FlowSpec(
            loopNodeTypes: loops, switchNodeTypes: [CNode.switchStatement], caseNodeTypes: [CNode.caseStatement],
            defaultCaseNodeTypes: [], tryNodeTypes: tryNodeTypes, handlerNodeTypes: handlers,
            breakTargetNodeTypes: [CNode.switchStatement], labeledNodeType: "labeled_statement",
            labelNodeTypes: ["statement_identifier"], caseContainerNodeTypes: [CNode.compoundStatement],
            baseCaseNodeTypes: loops.union(cBaseCases).union(tryNodeTypes), selfReceiver: selfReceiver,
            atomicOperandTypes: cAtomicOperands
        )
    }
}

extension ShapeSpec {
    /// C's shape node types: structs, unions, and enums as types, `&&`/`||` chains, and declared locals.
    static let c = cFamily(types: CNode.cTypes, closures: []) // bouncer:disable-line short-identifier -- the language

    /// C++'s shape node types: C's, plus classes, and lambdas as closures.
    static let cpp = cFamily(types: CNode.cppTypes, closures: [CNode.lambda])

    /// Builds a C-family shape spec.
    ///
    /// - Parameters:
    ///   - types: The type specifiers, each named by its `name` field.
    ///   - closures: The function expressions.
    /// - Returns: The shape spec.
    private static func cFamily(types: Set<String>, closures: Set<String>) -> ShapeSpec {
        var spec = ShapeSpec(
            rootNodeTypes: [CNode.translationUnit], closureNodeTypes: closures,
            logical: ShapeSpec.objc.logical, locals: LocalSpec(declarationNodeTypes: objcDeclarators)
        )
        spec.typeNodeTypes = Dictionary(uniqueKeysWithValues: types.map { ($0, "name") })
        return spec
    }
}
