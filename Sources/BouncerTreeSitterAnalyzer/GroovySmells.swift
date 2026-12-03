import Foundation
import SwiftTreeSitter
import BouncerCore

/// Groovy's own smells, found in one walk of a file's tree. None yet.
struct GroovySmells: LanguageSmellExtractor {
    /// Lists a Groovy file's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        []
    }
}
