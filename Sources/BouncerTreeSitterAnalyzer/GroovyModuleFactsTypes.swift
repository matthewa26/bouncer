import SwiftTreeSitter
import BouncerCore

/// A Groovy type declaration's header: its name, kind, and supertypes.
///
/// The header is read from text, since the grammar only partly parses it: it has no `implements` clause and no
/// `trait` or `enum` declarations, and it reads `abstract` before `class` as an expression of its own. Generic
/// parameters and arguments, annotations and their arguments, and modifiers are skipped, so
/// `@CompileStatic abstract class Box<T> extends Base<T> implements Payable, Comparable<Box>` is the abstract
/// class `Box` with supertypes `Base`, `Payable`, and `Comparable`.
struct GroovyTypeHeader: Equatable {
    /// The keywords that open a type declaration, with the kind each declares; a trait is reused code rather
    /// than an abstraction, so it's `.other`, as PHP's are.
    private static let kinds: [String: TypeKind] = [
        "class": .class, "interface": .interface, "@interface": .interface, "trait": .other, "enum": .enum
    ]
    /// The keywords that open a supertype list.
    private static let supertypeKeywords: Set<String> = ["extends", "implements"]
    /// The modifier that makes a class abstract.
    private static let abstractModifier = "abstract"
    /// Bracket pairs whose contents a header's words leave out: generics and annotation arguments.
    private static let skippedBrackets: [(open: Character, close: Character)] = [("<", ">"), ("(", ")")]

    /// The type's name.
    let name: String
    /// What kind of type it declares.
    let kind: TypeKind
    /// The types it extends and implements, as bare names, extended ones first.
    let supertypes: [String]

    /// Parses a header.
    ///
    /// - Parameter header: The declaration's text up to its body, such as `class Invoice extends Document`.
    /// - Returns: `nil` when the text declares no named type.
    init?(_ header: String) {
        let words = Self.words(of: header)
        guard let index = words.firstIndex(where: { Self.kinds[$0] != nil }), let kind = Self.kinds[words[index]],
              let name = words.dropFirst(index + 1).first, name.first.map({ $0.isLetter || $0 == "_" }) == true
        else { return nil }
        let isAbstract = kind == .class && words[..<index].contains(Self.abstractModifier)
        self.name = name
        self.kind = isAbstract ? .abstractClass : kind
        supertypes = words.dropFirst(index + 2).drop { !Self.supertypeKeywords.contains($0) }
            .filter { !Self.supertypeKeywords.contains($0) }.map(FactText.typeName)
    }

    /// Splits a header into words, without generics, annotations, or commas.
    ///
    /// - Parameter header: The header's text.
    /// - Returns: Its keywords, modifiers, and names, in order.
    private static func words(of header: String) -> [String] {
        let plain = skippedBrackets.reduce(header) { without($1.open, $1.close, in: $0) }
        return plain.split { $0.isWhitespace || $0 == "," }.map(String.init)
            .filter { !$0.hasPrefix("@") || $0 == "@interface" }
    }

    /// Drops every bracketed span, nested or not, leaving a space in its place.
    ///
    /// - Parameters:
    ///   - open: The opening bracket.
    ///   - close: The closing bracket.
    ///   - text: The text.
    /// - Returns: The text outside the brackets.
    private static func without(_ open: Character, _ close: Character, in text: String) -> String {
        var depth = 0, kept = ""
        for character in text {
            if character == open { depth += 1 }
            if depth == 0 { kept.append(character) }
            if character == close, depth > 0 { depth -= 1; kept.append(" ") }
        }
        return kept
    }
}

/// A type declared among a block's statements: its header, the node it starts at, and its body.
struct GroovyTypeDeclaration {
    /// The declaration's name, kind, and supertypes.
    let header: GroovyTypeHeader
    /// The node the declaration starts at, for its line.
    let node: Node
    /// The body's closure, if the declaration has one.
    let body: Node?
}

/// Finds the types declared directly in a Groovy block: `class` and `interface` definitions, which the grammar
/// parses, and `trait` and `enum` declarations, which it reads as a keyword identifier followed by calls, one of
/// which holds the body's closure.
enum GroovyTypeDeclarations {
    /// The declaration keywords the grammar reads as plain identifiers.
    private static let looseKeywords: Set<String> = ["trait", "enum"]
    /// The modifiers the grammar reads as plain identifiers before a declaration.
    private static let looseModifiers: Set<String> = ["abstract", "final", "sealed", "static"]
    /// How many statements after a loose keyword may make up its header before its body.
    private static let maxHeaderStatements = 4

    /// Lists the types declared directly in a block.
    ///
    /// - Parameters:
    ///   - block: The source file or a body's closure.
    ///   - text: Reads a node's source text.
    /// - Returns: Each declaration, in order.
    static func find(in block: Node, text: (Node) -> String?) -> [GroovyTypeDeclaration] {
        let statements = TreeWalk.namedChildren(block)
        return statements.indices.compactMap { index in
            let modifier = index > 0 ? statements[index - 1] : nil
            return declaration(statements[index...], modifier: modifier, text: text)
        }
    }

    /// Reads the declaration that starts at a block's statement, if one does.
    ///
    /// - Parameters:
    ///   - statements: The block's statements from this one on.
    ///   - modifier: The statement before it, which may be a modifier such as `abstract`.
    ///   - text: Reads a node's source text.
    /// - Returns: The declaration, or `nil`.
    private static func declaration(
        _ statements: ArraySlice<Node>, modifier: Node?, text: (Node) -> String?
    ) -> GroovyTypeDeclaration? {
        guard let first = statements.first else { return nil }
        let prefix = modifier.flatMap { $0.nodeType == "identifier" ? text($0) : nil }
            .flatMap { looseModifiers.contains($0) ? $0 + " " : nil } ?? ""
        if first.nodeType == "class_definition" { return classDefinition(first, prefix: prefix, text: text) }
        guard first.nodeType == "identifier", text(first).map(looseKeywords.contains) == true else { return nil }
        return looseDeclaration(statements.prefix(maxHeaderStatements + 1), prefix: prefix, text: text)
    }

    /// Reads a `class` or `interface` definition.
    ///
    /// - Parameters:
    ///   - node: The `class_definition`.
    ///   - prefix: A modifier written before it that the grammar left outside, such as `abstract `.
    ///   - text: Reads a node's source text.
    /// - Returns: The declaration, or `nil` without a name.
    private static func classDefinition(
        _ node: Node, prefix: String, text: (Node) -> String?
    ) -> GroovyTypeDeclaration? {
        let body = node.child(byFieldName: "body")
        guard let written = text(node) else { return nil }
        let header = written.dropLast(body.flatMap(text)?.count ?? 0)
        return GroovyTypeHeader(prefix + header).map { GroovyTypeDeclaration(header: $0, node: node, body: body) }
    }

    /// Reads a `trait` or `enum` declaration from its keyword and the statements after it, up to the one that
    /// holds its body.
    ///
    /// - Parameters:
    ///   - statements: The keyword and the statements after it.
    ///   - prefix: A modifier written before the keyword, such as `abstract `.
    ///   - text: Reads a node's source text.
    /// - Returns: The declaration, or `nil` when no statement holds a body.
    private static func looseDeclaration(
        _ statements: ArraySlice<Node>, prefix: String, text: (Node) -> String?
    ) -> GroovyTypeDeclaration? {
        guard let first = statements.first,
              let last = statements.firstIndex(where: { firstClosure(in: $0) != nil }) else { return nil }
        let written = statements[...last].compactMap(text).joined(separator: " ")
        return GroovyTypeHeader(prefix + written.prefix { $0 != "{" }).map {
            GroovyTypeDeclaration(header: $0, node: first, body: firstClosure(in: statements[last]))
        }
    }

    /// Finds the first closure in a subtree, parents before children.
    ///
    /// - Parameter node: The subtree's root.
    /// - Returns: The closure, or `nil`.
    static func firstClosure(in node: Node) -> Node? {
        node.nodeType == "closure" ? node : TreeWalk.namedChildren(node).lazy.compactMap(firstClosure).first
    }
}
