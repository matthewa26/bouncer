/// Java grammar node names the Java specs share.
enum JavaNode {
    static let program = "program"
    static let classBody = "class_body"
    static let objectCreation = "object_creation_expression"
    static let importDeclaration = "import_declaration"
    static let packageDeclaration = "package_declaration"
    static let methodDeclaration = "method_declaration"
    static let methodInvocation = "method_invocation"
    static let fieldDeclaration = "field_declaration"
    static let fieldAccess = "field_access"
    static let variableDeclarator = "variable_declarator"
    static let lambda = "lambda_expression"
    static let modifiers = "modifiers"
    static let ifStatement = "if_statement"
    static let switchExpression = "switch_expression"
    static let switchLabel = "switch_label"
    static let caseGroup = "switch_block_statement_group"
    static let catchClause = "catch_clause"
    static let ternary = "ternary_expression"
    static let binaryExpression = "binary_expression"
    static let throwStatement = "throw_statement"
    static let stringLiteral = "string_literal"
    static let identifier = "identifier"
    static let typeIdentifier = "type_identifier"
    static let defaultKeyword = "default"
    static let staticKeyword = "static"
    static let booleanType = "boolean"
    static let parenthesized = "parenthesized_expression"
    static let unaryExpression = "unary_expression"
    static let typeParameters = "type_parameters"
    /// Methods, both kinds of constructor, and lambdas.
    static let functions = constructors.union([methodDeclaration, lambda])
    /// A constructor, and a record's compact constructor (`Point { … }`).
    static let constructors: Set<String> = ["constructor_declaration", "compact_constructor_declaration"]
    /// Classes, interfaces, enums, records, and annotation types.
    static let types: Set<String> = [
        "class_declaration", "interface_declaration", "enum_declaration", "record_declaration",
        "annotation_type_declaration"
    ]
    static let loops: Set<String> = ["for_statement", "enhanced_for_statement", "while_statement", "do_statement"]
    /// A classic `switch`'s `case …:` group and an arrow `switch`'s `case … ->` rule; a `default` is one too.
    static let cases: Set<String> = [caseGroup, "switch_rule"]
    /// The decision points: `if` (an `else if` is one too), the loops, each `case`, a pattern's `when` guard,
    /// `catch`, and the ternary.
    static let decisions = loops.union(cases).union([ifStatement, "guard", catchClause, ternary])
    /// The statements that branch or repeat.
    static let branches = loops.union([ifStatement, switchExpression])
    /// Line and block comments, Javadoc included.
    static let comments: Set<String> = ["line_comment", "block_comment"]
    /// `&&` and `||`.
    static let logicalOperators: Set<String> = ["&&", "||"]
    /// Integer and floating-point literals in every base.
    static let numbers: Set<String> = [
        "decimal_integer_literal", "hex_integer_literal", "octal_integer_literal", "binary_integer_literal",
        "decimal_floating_point_literal", "hex_floating_point_literal"
    ]
    /// Statements that end a block's flow.
    static let jumps: Set<String> = [
        "return_statement", throwStatement, "break_statement", "continue_statement", "yield_statement"
    ]
}
