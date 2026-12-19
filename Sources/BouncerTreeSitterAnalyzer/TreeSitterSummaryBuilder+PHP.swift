import Foundation
import SwiftTreeSitter
import BouncerCore
import BouncerRules

/// PHP's, Groovy's, and Java's declaration conventions: a method says how far it's visible, or takes its language's
/// default.
extension TreeSitterSummaryBuilder {
    /// The nodes holding a declaration's `public`, `protected`, or `private`: PHP's and Groovy's, and Java's
    /// `modifiers`, which hold them among its other keywords and annotations.
    private static let accessModifiers: Set<String> = ["visibility_modifier", "access_modifier", "modifiers"]

    /// Applies an access modifier: `public` is public, `protected` is internal, and `private` is private. A
    /// declaration without one takes the spec's `omittedAccess` (public in PHP and Groovy, so a free function, closure,
    /// or interface method is public), unless the language says otherwise, as Java does for an interface's members
    /// (public) and an anonymous class's (private).
    ///
    /// - Parameter node: The function node.
    /// - Returns: Its visibility.
    func visibilityByAccessModifier(_ node: Node) -> DeclarationVisibility {
        let modifier = TreeWalk.namedChildren(node).first { Self.accessModifiers.contains($0.nodeType ?? "") }
        let words = modifier.map { DeadCodeNodes.childTypes(of: $0).union(text(of: $0).map { [$0] } ?? []) } ?? []
        if words.contains("private") || isAnonymousClassMember(node) { return .private }
        if words.contains("protected") { return .internal }
        return words.contains("public") || hasPublicMembers(node.parent) ? .public : spec.omittedAccess
    }
}

/// PHP conventions shared by the quality spec and the PHP smell checks.
enum PHPSyntax {
    /// A path, relative to the repository root, that holds test code: anything under a `tests/` or `test/` folder,
    /// and any `…Test.php` file.
    static let testPathPattern = #"(^|/)[Tt]ests?/|Test\.php$"#

    /// Reports whether a file is test code by its path.
    ///
    /// - Parameter path: The file's path, relative to the repository root.
    /// - Returns: Whether it's under a test folder or named like a PHPUnit test case.
    static func isTestPath(_ path: String) -> Bool {
        path.range(of: testPathPattern, options: .regularExpression) != nil
    }
}
