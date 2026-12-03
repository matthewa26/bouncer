import XCTest
import SwiftTreeSitter
import TreeSitterC
import TreeSitterCPP
import TreeSitterBash

/// Checks the C, C++, and bash grammars load into the tree-sitter runtime and parse typical code without errors.
final class SystemGrammarSmokeTests: XCTestCase {
    /// Parses source with a grammar and reports whether the tree is free of errors.
    ///
    /// - Parameters:
    ///   - language: The grammar.
    ///   - source: The code.
    /// - Returns: Whether the parse has no error nodes.
    private func parsesCleanly(_ language: OpaquePointer, _ source: String) throws -> Bool {
        let parser = Parser()
        try parser.setLanguage(Language(language: language))
        return try !XCTUnwrap(XCTUnwrap(parser.parse(source)).rootNode).hasError
    }

    func testParsesC() throws {
        let source = "#include <stdio.h>\n/* Sums. */\nint sum(const int *xs, size_t n) {\n"
            + "    int total = 0;\n    for (size_t i = 0; i < n; i++) { total += xs[i]; }\n    return total;\n}\n"
        XCTAssertTrue(try parsesCleanly(tree_sitter_c(), source))
    }

    func testParsesCPlusPlus() throws {
        let source = "#include <vector>\nnamespace demo {\ntemplate <typename T>\nclass Stack {\npublic:\n"
            + "    void push(const T& value) { items_.push_back(value); }\n    auto size() const -> std::size_t "
            + "{ return items_.size(); }\nprivate:\n    std::vector<T> items_;\n};\n}\n"
        XCTAssertTrue(try parsesCleanly(tree_sitter_cpp(), source))
    }

    func testParsesBashAndCommonZsh() throws {
        let source = "#!/usr/bin/env bash\nset -euo pipefail\nbuild() {\n  local target=\"${1:-all}\"\n"
            + "  if [[ -z \"$target\" ]]; then echo none; fi\n  for f in *.c; do cc -c \"$f\"; done\n}\nbuild \"$@\"\n"
        XCTAssertTrue(try parsesCleanly(tree_sitter_bash(), source))
    }
}
