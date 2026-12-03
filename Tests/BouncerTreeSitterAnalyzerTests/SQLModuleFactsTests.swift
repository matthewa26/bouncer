import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class SQLModuleFactsTests: XCTestCase {
    private func imports(_ contents: String) throws -> [ImportFact] {
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/db/main.sql"), language: .sql, contents: contents)
        return try XCTUnwrap(TreeSitterAnalyzer(spec: .sql).moduleFacts(file: file)).imports
    }

    func testRecordsPsqlAndSQLiteIncludesOfLiteralPaths() throws {
        let contents = """
            \\set ON_ERROR_STOP on
            \\i schema/tables.sql
            \\ir functions.sql
            \\include_relative ../shared/types.sql
            \\include 'seed/rows.sql'
            .read views.sql
            \\i /opt/db/absolute.sql
            \\i :dir/computed.sql
            \\ir ~/home.sql
            -- \\i commented.sql
            SELECT 1;
            """
        let found = try imports(contents)
        XCTAssertEqual(found.map(\.specifier), [
            "schema/tables.sql", "./functions.sql", "../shared/types.sql", "seed/rows.sql", "views.sql"
        ])
        XCTAssertEqual(found.map(\.line), [2, 3, 4, 5, 6])
    }

    func testAFileWithNoIncludesHasNoImports() throws {
        XCTAssertEqual(try imports("CREATE TABLE t (a int);\nSELECT a FROM t;\n").count, 0)
    }
}
