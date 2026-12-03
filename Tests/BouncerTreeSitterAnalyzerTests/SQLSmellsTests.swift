import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class SQLSmellsTests: XCTestCase {
    private func lines(
        of ruleID: String, in contents: String, settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/db/change.sql"), language: .sql, contents: contents)
        return try TreeSitterAnalyzer(spec: .sql).analyze(file: file, context: context)
            .filter { $0.ruleID == ruleID }.map(\.line).sorted()
    }

    // MARK: sql-missing-where

    func testFlagsAnUpdateOrDeleteWithNoWhereAcrossLinesAndComments() throws {
        let source = """
            UPDATE accounts
            SET balance = 0
            -- every account, on purpose?
            ;
            DELETE FROM sessions;
            UPDATE accounts SET balance = 0; -- WHERE id = 1 was dropped
            UPDATE accounts
            SET balance = 1
            /* only the frozen ones */
            WHERE frozen;
            DELETE
            FROM sessions
            WHERE expires_at < now();
            -- UPDATE accounts SET balance = 0;
            """
        XCTAssertEqual(try lines(of: "sql-missing-where", in: source), [1, 5, 6])
    }

    func testReadsCommonTableExpressionsJoinsAndCursors() throws {
        let source = """
            WITH stale AS (SELECT id FROM sessions WHERE expires_at < now())
            DELETE FROM sessions WHERE id IN (SELECT id FROM stale);
            WITH stale AS (SELECT id FROM sessions)
            DELETE FROM sessions;
            UPDATE accounts SET balance = t.total FROM totals t WHERE t.id = accounts.id;
            DELETE FROM queue WHERE CURRENT OF queue_cursor;
            """
        XCTAssertEqual(try lines(of: "sql-missing-where", in: source), [4])
    }

    // MARK: sql-select-star

    func testFlagsSelectStarInViewsProceduresAndAcrossLines() throws {
        let source = """
            CREATE VIEW active_users AS SELECT * FROM users WHERE active;
            SELECT
              *
            FROM users;
            SELECT u.*, count(*) FROM users u GROUP BY u.id;
            SELECT id FROM users WHERE EXISTS (SELECT * FROM orders WHERE orders.user_id = users.id);
            CREATE FUNCTION active_count() RETURNS bigint AS $$
            BEGIN
              RETURN (SELECT count(*) FROM (SELECT * FROM users) AS u);
            END;
            $$ LANGUAGE plpgsql;
            """
        XCTAssertEqual(try lines(of: "sql-select-star", in: source), [1, 2, 9])
    }

    // MARK: sql-broad-grant

    func testFlagsGrantsOfEveryPrivilegeOrToEveryRole() throws {
        let source = """
            GRANT ALL PRIVILEGES ON accounts TO app_user;
            GRANT SELECT ON accounts TO PUBLIC;
            GRANT SELECT, INSERT ON accounts TO app_user;
            REVOKE ALL ON accounts FROM PUBLIC;
            """
        XCTAssertEqual(try lines(of: "sql-broad-grant", in: source), [1, 2])
    }

    // MARK: sql-nested-subquery

    func testNestedSubqueriesAreFlaggedOnlyWhenConfigured() throws {
        let source = """
            SELECT id FROM a WHERE id IN (
              SELECT a_id FROM b WHERE b_id IN (
                SELECT id FROM c WHERE c_id IN (SELECT id FROM d)
              )
            );
            """
        XCTAssertEqual(try lines(of: "sql-nested-subquery", in: source), [])
        let limit = ["sql-nested-subquery": RuleSettings(
            enabled: true, severity: .warning, parameters: RuleParameters(values: ["max": .int(2)])
        )]
        XCTAssertEqual(try lines(of: "sql-nested-subquery", in: source, settings: limit), [3])
    }

    // MARK: sql-string-building

    func testFlagsDynamicSQLBuiltByConcatenation() throws {
        let source = """
            CREATE FUNCTION purge(tbl text, cutoff date) RETURNS void AS $$
            DECLARE
              q text;
              r text;
            BEGIN
              EXECUTE 'DELETE FROM ' || tbl || ' WHERE created < ' || cutoff;
              EXECUTE format('DELETE FROM %I WHERE created < $1', tbl) USING cutoff;
              EXECUTE format('DELETE FROM %s', tbl);
              q := 'TRUNCATE ' || quote_ident(tbl);
              EXECUTE q;
              r := 'VACUUM ' || tbl;
              -- EXECUTE 'DROP TABLE ' || tbl;
              EXECUTE r;
            END;
            $$ LANGUAGE plpgsql;
            CREATE TRIGGER audit AFTER INSERT ON orders FOR EACH ROW EXECUTE FUNCTION audit_row();
            """
        XCTAssertEqual(try lines(of: "sql-string-building", in: source), [6, 8, 13])
    }

    func testFlagsTSQLExecOfABuiltStringOnce() throws {
        let source = """
            DECLARE @sql NVARCHAR(MAX) = N'SELECT name FROM ' + @table;
            EXEC(@sql);
            EXEC sp_executesql N'SELECT name FROM users WHERE id = @id', N'@id INT', @id = 1;
            EXEC('SELECT name FROM ' + @table);
            """
        XCTAssertEqual(try lines(of: "sql-string-building", in: source), [1, 2, 4])
    }
}
