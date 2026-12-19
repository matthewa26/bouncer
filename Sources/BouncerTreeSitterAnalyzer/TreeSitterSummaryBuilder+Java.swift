import Foundation
import SwiftTreeSitter

/// Java's declaration conventions beyond its access modifiers: an interface's members are public without saying so,
/// and an anonymous class's are private.
extension TreeSitterSummaryBuilder {
    /// The bodies whose members are public without saying so: an interface's and an annotation type's.
    private static let publicBodies: Set<String> = ["interface_body", "annotation_type_body"]
    /// The nodes whose class body has no name to call its methods by: an anonymous class and an enum constant.
    private static let anonymousOwners: Set<String> = [JavaNode.objectCreation, "enum_constant"]

    /// Reports whether a body's members are public without a modifier, as an interface's are.
    ///
    /// - Parameter body: The body a declaration sits in.
    /// - Returns: Whether it's an interface's or an annotation type's body.
    func hasPublicMembers(_ body: Node?) -> Bool {
        Self.publicBodies.contains(body?.nodeType ?? "")
    }

    /// Reports whether a method belongs to an anonymous class (`new Runnable() { … }`) or an enum constant's body,
    /// which nothing outside can call by that class's name.
    ///
    /// - Parameter node: The function node.
    /// - Returns: Whether its class has no name.
    func isAnonymousClassMember(_ node: Node) -> Bool {
        guard let body = node.parent, body.nodeType == JavaNode.classBody else { return false }
        return Self.anonymousOwners.contains(body.parent?.nodeType ?? "")
    }
}

/// Java conventions shared by the quality spec and the Java smell checks.
enum JavaSyntax {
    /// A path, relative to the repository root, that holds test code: Maven's and Gradle's `src/test/` (and any
    /// `src/…Test…/` source set, such as `src/integrationTest/`), a `test/` or `tests/` folder, and a file named like
    /// a JUnit or TestNG test case (`…Test.java`, `…Tests.java`, `…IT.java`).
    static let testPathPattern = #"(^|/)(src/[^/]*[tT]est[^/]*|tests?)/|(Tests?|IT)\.java$"#

    /// Reports whether a file is test code by its path.
    ///
    /// - Parameter path: The file's path, relative to the repository root.
    /// - Returns: Whether it's under a test folder or named like a test case.
    static func isTestPath(_ path: String) -> Bool {
        path.range(of: testPathPattern, options: .regularExpression) != nil
    }
}
