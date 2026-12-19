import XCTest
import SwiftTreeSitter
import CTreeSitterPowerShell
import TreeSitterSql

/// Checks the PowerShell and SQL grammars load into the tree-sitter runtime and parse typical code without errors.
final class DataGrammarSmokeTests: XCTestCase {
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

    func testParsesPowerShell() throws {
        let source = "<#\n.SYNOPSIS\nCopies files.\n#>\nfunction Copy-Build {\n    param([string]$Target = 'dist')\n"
            + "    if (-not (Test-Path $Target)) { New-Item -ItemType Directory $Target | Out-Null }\n"
            + "    foreach ($file in Get-ChildItem *.zip) { Copy-Item $file $Target }\n}\nCopy-Build -Target out\n"
        XCTAssertTrue(try parsesCleanly(tree_sitter_powershell(), source))
    }

    func testParsesSQL() throws {
        let source = "-- Active customers.\nCREATE TABLE customers (id INTEGER PRIMARY KEY, name TEXT NOT NULL);\n"
            + "SELECT c.name, COUNT(o.id) AS orders FROM customers c LEFT JOIN orders o ON o.customer_id = c.id\n"
            + "WHERE c.active = TRUE GROUP BY c.name HAVING COUNT(o.id) > 2 ORDER BY orders DESC;\n"
            + "UPDATE customers SET name = 'x' WHERE id = 1;\n"
        XCTAssertTrue(try parsesCleanly(tree_sitter_sql(), source))
    }
}
