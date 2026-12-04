import SwiftTreeSitter
import CTreeSitterPython
import TreeSitterGo
import CTreeSitterTypeScript
import CTreeSitterTSX
import CTreeSitterJavaScript
import BouncerCore
import BouncerRules

/// How a language marks a declaration as documented.
enum DocumentationStyle: Sendable {
    /// A string literal as the first statement in the body, as in Python.
    case docstring
    /// A comment directly above with no blank line gap, as in Go.
    case precedingComment
    /// A `/** */` comment directly above the declaration or its enclosing wrapper, as in TypeScript.
    case jsdoc
    /// A `///` or `/** */` comment directly above the declaration or its enclosing wrapper, as in Objective-C.
    case cDocComment
    /// A `///` or `/** */` comment above the declaration's attributes, a `#[doc = …]` attribute, or a `//!`
    /// comment opening its body, as in Rust.
    case rustDoc
    /// A Groovydoc or Javadoc `/** */` comment directly above the declaration, whose annotations sit inside it, as in
    /// Groovy and Java.
    case groovydoc
    /// PowerShell's comment-based help (`<# .SYNOPSIS … #>`) directly above the declaration or inside it, or any
    /// comment directly above.
    case commentBasedHelp
    /// A `--` or `/* */` comment directly above the statement that creates the declaration, as in SQL.
    case sqlComment
}

/// How a language's naming convention signals a declaration's access level.
enum VisibilityConvention: Sendable {
    /// No leading underscore is public; one leading underscore is internal; two is private, as in Python.
    case leadingUnderscore
    /// An initial uppercase letter is public (exported); anything else is internal, as in Go.
    case leadingCase
    /// An `export` wrapper or public class member is public; `private`/`#name` is private, as in TypeScript.
    case exportKeyword
    /// A C function is public unless `static`; a method is internal, since its header declares the public
    /// contract, or private with a leading underscore, as in Objective-C.
    case fileScope
    /// A `visibility_modifier` child: bare `pub` is public, a restricted `pub(…)` is internal, and none is private;
    /// a trait's methods take the trait's visibility, as in Rust.
    case visibilityModifier
    /// A `visibility_modifier` child that may be left out: `public` is public, `protected` is internal, `private` is
    /// private, and none is the spec's `omittedAccess`: public in PHP, internal (package-private) in Java.
    case accessModifier
}

/// A call expression that loads a module, such as CommonJS `require("x")`.
struct ImportCall: Sendable {
    let nodeType: String
    let functionNames: Set<String>
    /// The call's field naming what it calls, such as a shell command's `name` (`source ./lib.sh`).
    var calleeField = "function"
}

/// The tree-sitter node types and conventions one language's analyzer needs.
///
/// This is the tree-sitter analog of `LanguageProfile`: adding a language
/// here, with its grammar's real node type names, is what it takes to give
/// that language exact-AST rules instead of heuristic ones.
public struct TreeSitterLanguageSpec: Sendable {
    var language: SwiftTreeSitter.Language
    /// The language this grammar's files are reported as.
    public internal(set) var coreLanguage: BouncerCore.Language
    let functionNodeTypes: Set<String>
    let classNodeTypes: Set<String>
    let importNodeTypes: Set<String>
    let decisionNodeTypes: Set<String>
    let logicalOperatorNodeType: String?
    let switchNodeTypes: Set<String>
    let switchBranchNodeTypes: Set<String>
    let functionNamePattern: String
    let typeNamePattern: String?
    let documentationStyle: DocumentationStyle
    let visibilityConvention: VisibilityConvention
    /// Alternate grammars keyed by lowercased file extension, such as TSX for `.tsx`.
    var grammarOverrides: [String: SwiftTreeSitter.Language] = [:]
    /// A module-loading call counted as an import, alongside `importNodeTypes`.
    var importCall: ImportCall?
    /// Nodes that wrap a declaration, walked outward to find its doc comment and `export`.
    var declarationWrapperNodeTypes: Set<String> = []
    /// Parent node types that name an otherwise anonymous function, mapped to the naming field.
    var nameSourceParents: [String: String] = [:]
    /// The node types behind the function metrics and marker rules, or `nil` to skip them.
    var quality: TreeSitterQualitySpec?
    /// Reads imports and exports for the project pass, or `nil` for none.
    var moduleFacts: ModuleFactsExtractor?
    /// Finds unused private symbols, imports, and parameters, or `nil` for none, as for Go.
    var deadCode: DeadCodeExtractor?
    /// Where a C-family grammar keeps names, bodies, and parameters that have no field, or `nil` for none.
    var cDeclarations: CDeclarationSpec?
    /// Blocks that add members to a type declared elsewhere in the file, mapped to the field naming that type,
    /// such as Rust's `impl Foo { … }`; their members count toward the same-named type's.
    var typeExtensionNodeTypes: [String: String] = [:]
    /// A type body's children that aren't members, such as Rust's comments and attributes.
    var nonMemberNodeTypes: Set<String> = []
    /// Finds the language's own smells that need more than one node to judge, or `nil` for none.
    var smells: LanguageSmellExtractor?
    /// Tells apart what nodes of one type are, for a grammar that gives several things one node type, or `nil` when
    /// every function and type node type means just that.
    var roles: NodeRoles?
    /// The access a declaration without an access modifier has, under `VisibilityConvention.accessModifier`: public
    /// in PHP and Groovy, and internal in Java, whose package-private level sits between public and private.
    var omittedAccess = DeclarationVisibility.public
    /// The share of a file's top-level declarations that may contain a parse error before the analyzer's fallback
    /// takes the file, for a grammar without a `CDeclarationSpec`, such as zsh read with the bash grammar.
    var maxErrorShare: Double?
    /// What counts as one declaration when measuring that share, for a grammar without a `CDeclarationSpec` whose
    /// declarations sit inside containers, such as PowerShell's statement lists and function bodies.
    var parseUnits: ParseUnitSpec?
    /// What the analyzer does around a parse for a grammar that can't read all of its language, such as SQL's, or
    /// `nil` to parse the text as written and judge it with `ParseQuality`.
    var parseAdapters: ParseAdapters?

    /// Picks the grammar for a file, honoring any per-extension override.
    ///
    /// - Parameter fileExtension: The file's extension.
    /// - Returns: The grammar to parse the file with.
    func grammar(forExtension fileExtension: String) -> SwiftTreeSitter.Language {
        grammarOverrides[fileExtension.lowercased()] ?? language
    }

    /// Adapts the spec to one file, for a language whose roles depend on the kind of file, such as a Gradle script.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: The spec to analyze that file with.
    func forFile(named name: String) -> TreeSitterLanguageSpec {
        var spec = self
        spec.roles = roles?.forFile(named: name)
        return spec
    }

    /// Reports whether a node is a function: its type is a function node type, and the roles, if any, agree.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it's a function to measure.
    func isFunction(_ node: Node, text: (Node) -> String?) -> Bool {
        functionNodeTypes.contains(node.nodeType ?? "") && (roles?.isFunction(node, text: text) ?? true)
    }

    /// Reports whether a node is a type: its type is a class node type, and the roles, if any, agree.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it's a type declaration.
    func isType(_ node: Node, text: (Node) -> String?) -> Bool {
        classNodeTypes.contains(node.nodeType ?? "") && (roles?.isType(node, text: text) ?? true)
    }

    /// Reports whether a decision or switch-branch node is a branch, which the roles, if any, may deny.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count it.
    func isBranch(_ node: Node, text: (Node) -> String?) -> Bool {
        roles?.isBranch(node, text: text) ?? true
    }
}

/// Says what a node is, for a grammar whose node types each cover several things, such as Groovy's `closure`, which is
/// a closure, a class body, a method body, or an `if`'s block; and reads the names, bodies, and parameters such nodes
/// keep outside the usual `name`, `body`, and `parameters` fields.
protocol NodeRoles: Sendable {
    /// Adapts the roles to one file.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: The roles for that file.
    func forFile(named name: String) -> NodeRoles

    /// Reports whether a node of a function node type is a function.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to measure it as one.
    func isFunction(_ node: Node, text: (Node) -> String?) -> Bool

    /// Reports whether a node of a class node type is a type.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to measure it as one.
    func isType(_ node: Node, text: (Node) -> String?) -> Bool

    /// Names a function that has no `name` field.
    ///
    /// - Parameters:
    ///   - node: The function.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name, or `nil` for an anonymous one.
    func functionName(of node: Node, text: (Node) -> String?) -> String?

    /// Finds a function's body when it has no `body` field.
    ///
    /// - Parameter node: The function.
    /// - Returns: Its body, which may be the node itself.
    func functionBody(of node: Node) -> Node?

    /// Lists a function's parameters when it has no `parameters` field.
    ///
    /// - Parameter node: The function.
    /// - Returns: Its parameter entries, or `nil` if it has no list.
    func parameters(of node: Node) -> [Node]?

    /// Names a type that has no `name` field.
    ///
    /// - Parameters:
    ///   - node: The type.
    ///   - text: Reads a node's source text.
    /// - Returns: Its name, or `nil`.
    func typeName(of node: Node, text: (Node) -> String?) -> String?

    /// Finds a type's body when it has no `body` field.
    ///
    /// - Parameter node: The type.
    /// - Returns: Its body, which may be the node itself.
    func typeBody(of node: Node) -> Node?

    /// Reports whether a node of a decision or switch-branch node type is a branch, such as a `case` but not a
    /// `default`.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count it as a branch.
    func isBranch(_ node: Node, text: (Node) -> String?) -> Bool

    /// Reads the local variable names a node the `LocalSpec` doesn't list declares, for a grammar whose declarations it
    /// can't describe, such as a shell's `local a=1 b`.
    ///
    /// - Parameters:
    ///   - node: Any node in a function body.
    ///   - text: Reads a node's source text.
    /// - Returns: The names, or `nil` to read the node by the `LocalSpec`.
    func localNames(of node: Node, text: (Node) -> String?) -> [String]?

    /// Reports whether a node of a switch node type is a switch the branch-count rules judge, rather than one a
    /// language uses for something else, such as a shell script dispatching on its command-line arguments.
    ///
    /// - Parameters:
    ///   - node: The switch.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether to count its branches.
    func isSwitch(_ node: Node, text: (Node) -> String?) -> Bool

    /// Estimates a function's decision points from its body's text, for a body the grammar couldn't read, such as a SQL
    /// routine's procedural code.
    ///
    /// - Parameters:
    ///   - body: The function's body.
    ///   - text: Reads a node's source text.
    /// - Returns: The count, or `nil` to count the body's nodes.
    func estimatedBranchCount(of body: Node, text: (Node) -> String?) -> Int?
}

/// Reads a binary expression's operator.
enum BinaryOperator {
    /// Finds a binary expression's operator: its `operator` field, or in a grammar without one, such as Groovy's
    /// `binary_op`, its first unnamed token after the left operand.
    ///
    /// - Parameter node: The binary expression.
    /// - Returns: The operator token, or `nil`.
    static func token(of node: Node) -> Node? {
        if let field = node.child(byFieldName: "operator") { return field }
        guard node.childCount > 1 else { return nil }
        return (1..<node.childCount).lazy.compactMap { node.child(at: $0) }.first { !$0.isNamed }
    }

    /// Lists a binary expression's operands: its `left` and `right` fields, or without them its named children.
    ///
    /// - Parameter node: The binary expression.
    /// - Returns: The operands.
    static func operands(of node: Node) -> [Node] {
        let fields = ["left", "right"].compactMap { node.child(byFieldName: $0) }
        return fields.isEmpty ? TreeWalk.namedChildren(node) : fields
    }
}

extension TreeSitterLanguageSpec {
    /// The Python grammar's node types and conventions.
    public static let python = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_python()),
        coreLanguage: .python,
        functionNodeTypes: ["function_definition"],
        classNodeTypes: ["class_definition"],
        importNodeTypes: ["import_statement", "import_from_statement"],
        decisionNodeTypes: [
            "if_statement", "elif_clause", "for_statement", "while_statement",
            "except_clause", "boolean_operator", "case_clause"
        ],
        logicalOperatorNodeType: nil,
        switchNodeTypes: ["match_statement"],
        switchBranchNodeTypes: ["case_clause"],
        functionNamePattern: "^[a-z_][a-z0-9_]*$",
        typeNamePattern: "^[A-Z][A-Za-z0-9_]*$",
        documentationStyle: .docstring,
        visibilityConvention: .leadingUnderscore,
        quality: .python,
        moduleFacts: PythonModuleFacts(),
        deadCode: PythonDeadCode()
    )

    /// The Go grammar's node types and conventions.
    public static let go = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_go()),
        coreLanguage: .go,
        functionNodeTypes: ["function_declaration", "method_declaration"],
        classNodeTypes: [],
        importNodeTypes: ["import_spec"],
        decisionNodeTypes: ["if_statement", "for_statement", "expression_case", "type_case"],
        logicalOperatorNodeType: "binary_expression",
        switchNodeTypes: ["expression_switch_statement", "type_switch_statement"],
        switchBranchNodeTypes: ["expression_case", "type_case"],
        functionNamePattern: "^[A-Za-z][A-Za-z0-9]*$",
        typeNamePattern: nil,
        documentationStyle: .precedingComment,
        visibilityConvention: .leadingCase,
        quality: .go,
        moduleFacts: GoModuleFacts()
    )

    /// The JavaScript grammar's node types and conventions; the grammar parses JSX natively.
    public static let javascript = TreeSitterLanguageSpec(
        language: SwiftTreeSitter.Language(language: tree_sitter_javascript()), coreLanguage: .javascript,
        functionNodeTypes: javascriptFunctionNodeTypes, classNodeTypes: javascriptClassNodeTypes,
        importNodeTypes: ["import_statement"], decisionNodeTypes: javascriptDecisionNodeTypes,
        logicalOperatorNodeType: "binary_expression", switchNodeTypes: ["switch_statement"],
        switchBranchNodeTypes: ["switch_case"], functionNamePattern: "^[_$]*[A-Za-z][A-Za-z0-9$]*$",
        typeNamePattern: "^[A-Z][A-Za-z0-9]*$", documentationStyle: .jsdoc, visibilityConvention: .exportKeyword,
        importCall: ImportCall(nodeType: "call_expression", functionNames: ["require"]),
        declarationWrapperNodeTypes: javascriptWrapperNodeTypes, nameSourceParents: javascriptNameSourceParents,
        quality: .javascript,
        moduleFacts: JavaScriptModuleFacts(),
        deadCode: JavaScriptDeadCode()
    )

    /// The TypeScript grammar's node types and conventions, with TSX for `.tsx` files.
    ///
    /// TypeScript's grammar extends JavaScript's and keeps its node names, so this is the
    /// JavaScript spec pointed at a different grammar.
    public static let typescript: TreeSitterLanguageSpec = {
        var spec = javascript
        spec.language = SwiftTreeSitter.Language(language: tree_sitter_typescript())
        spec.coreLanguage = .typescript
        spec.grammarOverrides = ["tsx": SwiftTreeSitter.Language(language: tree_sitter_tsx())]
        return spec
    }()

    private static let javascriptClassNodeTypes: Set<String> = [
        "class_declaration", "abstract_class_declaration", "class"
    ]

    private static let javascriptFunctionNodeTypes: Set<String> = [
        "function_declaration", "generator_function_declaration", "function_expression",
        "arrow_function", "method_definition"
    ]

    private static let javascriptDecisionNodeTypes: Set<String> = [
        "if_statement", "for_statement", "for_in_statement", "while_statement", "do_statement",
        "switch_case", "catch_clause", "ternary_expression"
    ]

    private static let javascriptWrapperNodeTypes: Set<String> = [
        "variable_declarator", "lexical_declaration", "variable_declaration", "export_statement",
        "public_field_definition", "field_definition", "pair"
    ]

    private static let javascriptNameSourceParents: [String: String] = [
        "variable_declarator": "name", "public_field_definition": "name", "field_definition": "property",
        "pair": "key", "assignment_expression": "left"
    ]
}
