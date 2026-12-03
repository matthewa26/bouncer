import Foundation
import SwiftTreeSitter
import BouncerCore

/// Reads a Groovy file's imports and exports for the project pass. None yet.
struct GroovyModuleFacts: ModuleFactsExtractor {
    /// Extracts a Groovy file's module facts.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The file's imports and exports.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        ModuleFacts(imports: [])
    }
}
