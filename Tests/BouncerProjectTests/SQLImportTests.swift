import XCTest
import Foundation
import BouncerCore
@testable import BouncerProject

final class SQLImportTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/repo")
    private let paths: Set<String> = ["db/main.sql", "db/schema/tables.sql", "db/functions.sql", "seed/rows.sql"]

    private func facts(_ path: String, _ imports: [String]) -> FileFacts {
        FileFacts(path: path, contentHash: "h", module: ModuleFacts(imports: imports.enumerated().map {
            ImportFact(specifier: $0.element, line: $0.offset + 1)
        }))
    }

    private func resolve(_ specifier: String, from path: String) -> String? {
        ImportResolvers(paths: paths, repoRoot: root).resolver(for: path)?.resolve(specifier, from: path)
    }

    func testResolvesIncludesFromTheScriptFolderThenTheRepositoryRoot() {
        XCTAssertEqual(resolve("./schema/tables.sql", from: "db/main.sql"), "db/schema/tables.sql")
        XCTAssertEqual(resolve("./../functions.sql", from: "db/schema/tables.sql"), "db/functions.sql")
        XCTAssertEqual(resolve("seed/rows.sql", from: "db/main.sql"), "seed/rows.sql")
        XCTAssertNil(resolve("./missing.sql", from: "db/main.sql"))
    }

    func testReportsAnIncludeCycle() {
        let files = [
            facts("db/main.sql", ["./schema/tables.sql", "seed/rows.sql"]),
            facts("db/schema/tables.sql", ["./../functions.sql"]),
            facts("db/functions.sql", ["db/main.sql"]),
            facts("seed/rows.sql", [])
        ]
        let context = AnalysisContext(repoRoot: root, ruleSettings: [:])
        let cycles = ProjectRules().findings(for: files, targets: [], context: context)
            .filter { $0.ruleID == "import-cycle" }.map(\.message)
        XCTAssertEqual(cycles, [
            "Import cycle: db/functions.sql → db/main.sql → db/schema/tables.sql → db/functions.sql."
        ])
    }
}
