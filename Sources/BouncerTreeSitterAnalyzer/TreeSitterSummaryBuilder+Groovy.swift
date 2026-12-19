import Foundation
import SwiftTreeSitter

/// Groovy's declaration conventions: a Groovydoc comment sits directly above a declaration, whose annotations
/// belong to the declaration itself.
extension TreeSitterSummaryBuilder {
    /// Checks whether a declaration is documented: by a Groovydoc comment, or for a Spock feature method, by the
    /// sentence it's named with.
    ///
    /// - Parameter node: The declaration.
    /// - Returns: Whether it counts as documented.
    func isGroovyDocumented(_ node: Node) -> Bool {
        GroovySyntax.isNamedByString(node) || hasGroovydoc(node)
    }

    /// Checks for a `/** */` comment directly above a declaration, with no blank line between.
    ///
    /// - Parameter node: The declaration.
    /// - Returns: Whether a Groovydoc comment documents it.
    func hasGroovydoc(_ node: Node) -> Bool {
        guard let previous = node.previousNamedSibling, GroovySyntax.isDoc(previous, text: text) else { return false }
        return previous.pointRange.upperBound.row + 1 == node.pointRange.lowerBound.row
    }
}

/// Groovy conventions shared by the Groovy specs and the summary builder.
enum GroovySyntax {
    /// A path, relative to the repository root, that holds test code: Gradle's and Maven's `src/test/`, a `test/`
    /// or `tests/` folder, and a file named like a Spock specification or a JUnit test case.
    static let testPathPattern = #"(^|/)(src/test|tests?)/|(Spec|Tests?)\.groovy$"#

    /// The Spock calls whose block groups conditions or interactions rather than code to name as a function:
    /// `with` and `verifyAll` around conditions, `interaction` around mocked calls, and the mock factories.
    static let spockBlockCallees: Set<String> = [
        "with", "verifyAll", "interaction", "Mock", "Stub", "Spy", "GroovyMock", "GroovyStub", "GroovySpy"
    ]

    /// The comment node types that hold a `/** */` doc: Groovy's plain `comment` and Java's `block_comment`.
    private static let docCommentTypes: Set<String> = ["comment", "block_comment"]

    /// Reports whether a file is a Gradle build script or a Jenkins pipeline, which configure through closures.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: Whether it's a `.gradle` file or a `Jenkinsfile`.
    static func isBuildScript(named name: String) -> Bool {
        let lowered = name.lowercased()
        return lowered.hasSuffix(".gradle") || lowered == "jenkinsfile"
    }

    /// Reports whether a method is named by a string, as a Spock feature method is (`def "adds two numbers"()`).
    ///
    /// - Parameter node: The method.
    /// - Returns: Whether its name is a quoted string.
    static func isNamedByString(_ node: Node) -> Bool {
        node.child(byFieldName: GroovyNode.functionField)?.nodeType == "quoted_identifier"
    }

    /// Drops the quotes around a method name written as a string.
    ///
    /// - Parameter name: The name as written.
    /// - Returns: The name without its quotes, or unchanged if it isn't quoted.
    static func unquoted(_ name: String) -> String {
        guard name.count > 1, let first = name.first, "\"'".contains(first), name.last == first else { return name }
        return String(name.dropFirst().dropLast())
    }

    /// Reports whether a node is a Groovydoc comment, which the grammar parses as `groovy_doc`, or as a plain
    /// `comment` when it can't read the doc's first line; or a Javadoc comment, a `block_comment` in Java's grammar.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - text: Reads a node's source text.
    /// - Returns: Whether it's a `/** */` comment.
    static func isDoc(_ node: Node, text: (Node) -> String?) -> Bool {
        guard node.nodeType != "groovy_doc" else { return true }
        return docCommentTypes.contains(node.nodeType ?? "") && (text(node)?.hasPrefix("/**") ?? false)
    }
}
