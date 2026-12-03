/// SQL's node types for the function-shape rules, for the routines `TreeSitterLanguageSpec.sql` measures.
///
/// A `CASE`, a T-SQL `WHILE`, and a subquery nest: each scores cognitive complexity and deepens nesting, so a routine
/// whose query stacks subqueries reads as deep. Each new run of `AND` or `OR` in a predicate scores one. Routine
/// arguments are parameters, but SQL has no boolean flags worth counting, no `catch` the grammar reads, no jumps, and
/// no objects, so the parameter-flag, empty-catch, unreachable-code, cohesion, and design facts aren't mapped. Magic
/// numbers aren't either: a number in SQL is usually data (a status code, a limit, a seed row) rather than a hidden
/// setting.
extension TreeSitterQualitySpec {
    /// The `AND` and `OR` operators, as written in any case.
    private static let sqlLogicalOperators: Set = ["AND", "and", "And", "OR", "or", "Or"]

    /// SQL's quality node types.
    static let sql = TreeSitterQualitySpec(
        complexity: ComplexitySpec(
            nestingNodeTypes: [SQLNode.caseExpression, SQLNode.whileStatement, SQLNode.subquery],
            elseNodeTypes: [], elseIfParentTypes: [], alternativeField: nil, ternaryNodeType: nil,
            logicalNodeType: SQLNode.binaryExpression, logicalOperators: sqlLogicalOperators,
            closureNodeTypes: [], returnNodeType: "keyword_return"
        ),
        parameters: ParameterSpec(
            ignoredNodeTypes: [], receiverNames: [], groupedNameNodeType: nil, booleanTypeField: "type",
            booleanTypeText: "", defaultFields: [], booleanLiteralNodeTypes: []
        ),
        statements: StatementSpec(
            catchNodeType: nil, noOpNodeTypes: [], blockNodeTypes: [], jumpNodeTypes: [], hoistedNodeTypes: []
        ),
        numbers: NumberSpec(literalNodeTypes: [], allowed: [], namingParents: [], transparentParents: []),
        markers: [], cohesion: nil, initializerNames: []
    )
}
