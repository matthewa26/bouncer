import SwiftTreeSitter
import TreeSitterC
import TreeSitterCPP

/// C's and C++'s grammar node types, for `.c` and C `.h` files, and `.cpp`, `.cc`, `.cxx`, `.hpp`, `.hh`, and C++
/// `.h` files.
///
/// C++'s grammar extends C's and keeps its names. Functions are `function_definition`s (a C function, and in C++ a
/// method defined in its class or out of line as `Widget::resize`, a constructor, a destructor, an operator, or a
/// template's function), named through their nested declarators; a definition the grammar pieced together from
/// macros, with no function declarator, isn't one. C++ lambdas (`lambda_expression`) are measured as nested
/// functions that are anonymous, and so is the block after a Catch2 `TEST_CASE("…")`, which the grammar reads as a
/// call and a separate block. Types are structs, unions, and enums with a body, and C++ classes; a namespace isn't
/// one. Branches are `if_statement` (an `else if` is an `if_statement` in an `else_clause`), the loops (C++'s
/// range `for` included), `case_statement` (a `default` too), `conditional_expression`, and C++'s `catch_clause`;
/// `&&` and `||` are `binary_expression`s.
extension TreeSitterLanguageSpec {
    /// The C grammar's node types and conventions.
    public static let c = TreeSitterLanguageSpec( // bouncer:disable-line short-identifier -- the language's name
        language: SwiftTreeSitter.Language(language: tree_sitter_c()),
        coreLanguage: .c,
        functionNodeTypes: [CNode.functionDefinition],
        classNodeTypes: CNode.cTypes,
        importNodeTypes: [CNode.include],
        decisionNodeTypes: CNode.loops.union(CNode.decisions),
        logicalOperatorNodeType: CNode.binaryExpression,
        switchNodeTypes: [CNode.switchStatement],
        switchBranchNodeTypes: [CNode.caseStatement],
        // C projects name functions and types in snake_case, camelCase, or PascalCase, often behind a prefix.
        functionNamePattern: CNode.anyIdentifier,
        typeNamePattern: CNode.anyIdentifier,
        documentationStyle: .cDocComment,
        visibilityConvention: .fileScope,
        quality: .c,
        moduleFacts: CModuleFacts(),
        cDeclarations: cDeclarations,
        smells: CSmells(),
        roles: CFamilyRoles(declarations: cDeclarations, blockMacros: [])
    )

    /// The C++ grammar's node types and conventions.
    public static let cpp = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_cpp()),
        coreLanguage: .cpp,
        functionNodeTypes: [CNode.functionDefinition, CNode.lambda, CNode.compoundStatement],
        classNodeTypes: CNode.cppTypes,
        importNodeTypes: [CNode.include],
        decisionNodeTypes: CNode.cppLoops.union(CNode.decisions).union([CNode.catchClause]),
        logicalOperatorNodeType: CNode.binaryExpression,
        switchNodeTypes: [CNode.switchStatement],
        switchBranchNodeTypes: [CNode.caseStatement],
        // Any identifier (Google style's PascalCase functions included), or an operator such as `operator==`.
        functionNamePattern: #"^(_*[A-Za-z][A-Za-z0-9_]*|operator\b.*)$"#,
        // PascalCase or the standard library's snake_case.
        typeNamePattern: "^_*([A-Z][A-Za-z0-9_]*|[a-z][a-z0-9_]*)$",
        documentationStyle: .cDocComment,
        visibilityConvention: .fileScope,
        declarationWrapperNodeTypes: [CNode.templateDeclaration],
        quality: .cpp,
        moduleFacts: CModuleFacts(),
        cDeclarations: cppDeclarations,
        smells: CSmells(),
        roles: CFamilyRoles(declarations: cppDeclarations, blockMacros: CNode.catchBlockMacros)
    )

    /// Where C keeps the names, bodies, parameters, and members the shared rules read.
    ///
    /// More than a third of a file's declarations failing to parse sends it to the fallback analyzer: C leans on the
    /// preprocessor, and a file built from macros the grammar can't read is better measured by its lines.
    static let cDeclarations = cFamilyDeclarations(methods: [], wrappers: [])

    /// Where C++ keeps them: C's places, plus methods inside classes and templates, reference and qualified
    /// declarators, lambdas, and constructors and destructors named by their role.
    static let cppDeclarations: CDeclarationSpec = {
        var spec = cFamilyDeclarations(methods: [CNode.functionDefinition], wrappers: CNode.memberWrappers)
        spec.cPlusPlus = CPlusPlusDeclarators(
            unfieldedDeclaratorNodeTypes: CNode.referenceDeclarators, terminalDeclaratorNodeTypes: ["operator_cast"],
            qualifiedNameFields: CNode.qualifiedNameFields, anonymousFunctionNodeTypes: [CNode.lambda],
            namesSpecialMembers: true, declaresMethodsAsFields: true
        )
        return spec
    }()

    /// Builds the declaration layout C and C++ share: names and parameters in nested declarators, fields in
    /// `field_declaration`s, `static` functions private to their file, and structs, unions, and enums as value types.
    ///
    /// - Parameters:
    ///   - methods: The member node types that are methods.
    ///   - wrappers: The wrappers a member may sit inside, such as a template.
    /// - Returns: The declaration spec.
    private static func cFamilyDeclarations(methods: Set<String>, wrappers: Set<String>) -> CDeclarationSpec {
        var spec = CDeclarationSpec(
            selectorMethodNodeTypes: [], selectorParameterNodeType: "", bodyNodeType: CNode.compoundStatement,
            typeNodeTypes: [], categoryField: "", methodMemberNodeTypes: methods, fieldMemberNodeTypes: [CNode.field],
            memberWrapperNodeTypes: wrappers, fileScopeKeyword: "static", maxErrorShare: CNode.maxErrorShare
        )
        (spec.valueTypeNodeTypes, spec.parseUnits) = (CNode.cTypes, CNode.parseUnits)
        return spec
    }
}

/// C and C++ grammar node names the C-family specs share.
enum CNode {
    static let functionDefinition = "function_definition"
    static let compoundStatement = "compound_statement"
    static let lambda = "lambda_expression"
    static let classSpecifier = "class_specifier"
    static let templateDeclaration = "template_declaration"
    static let include = "preproc_include"
    static let binaryExpression = "binary_expression"
    static let switchStatement = "switch_statement"
    static let caseStatement = "case_statement"
    static let catchClause = "catch_clause"
    static let ifStatement = "if_statement"
    static let field = "field_declaration"
    static let fieldAccess = "field_expression"
    static let declaratorField = "declarator"
    static let fieldList = "field_declaration_list"
    static let accessSpecifier = "access_specifier"
    static let translationUnit = "translation_unit"
    static let declarationList = "declaration_list"
    static let callExpression = "call_expression"
    static let expressionStatement = "expression_statement"
    /// Any identifier, with leading underscores allowed.
    static let anyIdentifier = "^_*[A-Za-z][A-Za-z0-9_]*$"
    /// The share of declarations that may fail to parse before the heuristic analyzer takes the file.
    static let maxErrorShare = 0.35
    /// C's loops.
    static let loops: Set<String> = ["for_statement", "while_statement", "do_statement"]
    /// C++'s loops: C's and the range `for`.
    static let cppLoops = loops.union(["for_range_loop"])
    /// The decision points besides loops: `if`, each `case`, and the ternary.
    static let decisions: Set<String> = [ifStatement, caseStatement, "conditional_expression"]
    /// C's types with a body: structs, unions, and enums.
    static let cTypes: Set<String> = ["struct_specifier", "union_specifier", "enum_specifier"]
    /// C++'s types: C's and classes.
    static let cppTypes = cTypes.union([classSpecifier])
    /// The `&` and `&&` declarators, which hold the next declarator with no field.
    static let referenceDeclarators: Set<String> = ["reference_declarator"]
    /// The declarators that qualify a name, mapped to the field holding it: `Widget::resize`, and a template's
    /// `swap<T>`.
    static let qualifiedNameFields = [
        "qualified_identifier": "name", "template_function": "name", "template_method": "name"
    ]
    /// Wrappers around a class member: a template, and a `friend` declaration.
    static let memberWrappers: Set<String> = [templateDeclaration, "friend_declaration"]
    /// Where a declaration sits directly in a file or namespace.
    static let declarationParents: Set<String> = [translationUnit, declarationList]
    /// The Catch2 and doctest macros whose block is a test case: `TEST_CASE("adds") { … }`.
    static let catchBlockMacros: Set<String> = [
        "TEST_CASE", "TEST_CASE_METHOD", "SCENARIO", "TEMPLATE_TEST_CASE", "TEMPLATE_PRODUCT_TEST_CASE"
    ]

    /// What counts as a declaration for the fallback check: `#if` blocks, namespaces, and `extern "C"` are opened;
    /// stray statements, the blocks after them, and names are left out; a lone macro name in an error is fine.
    static let parseUnits = ParseUnitSpec(
        containerNodeTypes: [
            "preproc_if", "preproc_ifdef", "preproc_else", "preproc_elif", "preproc_elifdef", "namespace_definition",
            declarationList, "linkage_specification"
        ],
        nonDeclarationNodeTypes: [
            expressionStatement, compoundStatement, "identifier", "namespace_identifier", "nested_namespace_specifier",
            "string_literal", "preproc_defined", "binary_expression", "parenthesized_expression", "unary_expression",
            "number_literal", "call_expression"
        ],
        macroNameNodeTypes: ["identifier", "type_identifier"]
    )
}

/// Tells apart what C's and C++'s `function_definition` and `compound_statement` nodes are, and reads the names
/// and bodies that C keeps outside fields.
///
/// A `function_definition` is a function only if a function declarator declares it, with no macro call glued on:
/// the grammar reads `FOO_BEGIN_DECLS enum color { … }` as a definition named `color`, with the enum's body as its
/// body. A
/// `compound_statement` is a function only as the block after a test macro the grammar reads as a call, such as
/// Catch2's `TEST_CASE("adds") { … }`. A struct, union, enum, or class is a type only with a body, not where it's
/// merely named, as in `struct node *next`; an anonymous one is named by the `typedef` around it.
struct CFamilyRoles: NodeRoles { // bouncer:disable-line lack-of-cohesion -- one method per NodeRoles hook
    /// Where the grammar keeps declarators.
    let declarations: CDeclarationSpec
    /// The macros whose following block is a test case.
    let blockMacros: Set<String>

    /// Returns the roles unchanged: every C and C++ file reads the same way.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: These roles.
    func forFile(named name: String) -> NodeRoles {
        self
    }

    /// Reports whether a node is a function: a definition with a function declarator, a lambda, or a test block.
    ///
    /// - Parameters:
    ///   - node: A `function_definition`, `lambda_expression`, or `compound_statement`.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to measure it.
    func isFunction(_ node: Node, text: (Node) -> String?) -> Bool {
        switch node.nodeType {
        case CNode.functionDefinition: declarations.definesFunction(node)
        case CNode.compoundStatement: macroName(of: node, text: text) != nil
        default: true
        }
    }

    /// Reports whether a node is a type: a struct, union, enum, or class with a body.
    ///
    /// - Parameters:
    ///   - node: The type specifier.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it declares a type's members.
    func isType(_ node: Node, text: (Node) -> String?) -> Bool {
        node.child(byFieldName: "body") != nil
    }

    /// Names a test macro's block by its macro, such as `TEST_CASE`.
    ///
    /// - Parameters:
    ///   - node: The function.
    ///   - text: Reads a node's source text.
    /// - Returns: The macro's name, or `nil` for a lambda.
    func functionName(of node: Node, text: (Node) -> String?) -> String? {
        macroName(of: node, text: text)
    }

    /// Finds a test macro's block's body, which is the block itself.
    ///
    /// - Parameter node: The function.
    /// - Returns: The block, or `nil` for any other function.
    func functionBody(of node: Node) -> Node? {
        node.nodeType == CNode.compoundStatement ? node : nil
    }

    /// Lists a test macro's block's parameters: it has none.
    ///
    /// - Parameter node: The function.
    /// - Returns: `nil`, so it counts none.
    func parameters(of node: Node) -> [Node]? {
        nil
    }

    /// Names an anonymous struct, union, or enum by the `typedef` that names it, as in
    /// `typedef struct { … } point_t`.
    ///
    /// - Parameters:
    ///   - node: The type.
    ///   - text: Reads a node's source text.
    /// - Returns: The `typedef`'s name, or `nil` outside one.
    func typeName(of node: Node, text: (Node) -> String?) -> String? {
        guard let definition = node.parent, definition.nodeType == "type_definition" else { return nil }
        return definition.child(byFieldName: "declarator").flatMap(text)
    }

    /// Finds a type's body, which C and C++ always keep in the `body` field.
    ///
    /// - Parameter node: The type.
    /// - Returns: `nil`, since the field is read first.
    func typeBody(of node: Node) -> Node? {
        nil
    }

    /// Names the test macro a block follows: a call to one of `blockMacros`, standing as a statement directly
    /// before the block at the top of a file or namespace.
    ///
    /// - Parameters:
    ///   - node: A `compound_statement`.
    ///   - text: Reads a node's source text.
    /// - Returns: The macro's name, or `nil` if the block isn't a test macro's.
    private func macroName(of node: Node, text: (Node) -> String?) -> String? {
        guard node.nodeType == CNode.compoundStatement, CNode.declarationParents.contains(node.parent?.nodeType ?? ""),
              let statement = node.previousNamedSibling, statement.nodeType == CNode.expressionStatement,
              let call = statement.namedChild(at: 0), call.nodeType == CNode.callExpression,
              let name = call.child(byFieldName: "function").flatMap(text), blockMacros.contains(name)
        else { return nil }
        return name
    }
}
