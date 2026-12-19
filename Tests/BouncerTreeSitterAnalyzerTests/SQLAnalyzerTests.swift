import XCTest
import Foundation
import SwiftTreeSitter
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class SQLAnalyzerTests: XCTestCase {
    private func file(_ contents: String) -> SourceFile {
        SourceFile(path: URL(fileURLWithPath: "/repo/db/routines.sql"), language: .sql, contents: contents)
    }

    private func findings(_ contents: String, settings: [String: RuleSettings] = [:]) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let analyzer = TreeSitterAnalyzer(spec: .sql, fallback: FallbackMarker())
        return try analyzer.analyze(file: file(contents), context: context)
    }

    private func measures(_ contents: String) throws -> [FunctionMeasure] {
        try TreeSitterAnalyzer(spec: .sql).measureFunctions(file: file(contents)) ?? []
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private let routines = """
        -- Grades a score.
        CREATE OR REPLACE FUNCTION grading.grade(score integer) RETURNS text AS $$
        BEGIN
          IF score > 90 AND score <= 100 THEN
            RETURN 'a';
          ELSIF score > 80 THEN
            RETURN 'b';
          END IF;
          FOR r IN SELECT id FROM grades LOOP
            EXIT WHEN r.id > 3;
          END LOOP;
          RETURN 'c'; -- IF this were code, it would count
        END;
        $$ LANGUAGE plpgsql;

        /* Counts the active users in a band. */
        CREATE FUNCTION "ActiveCount"(low integer, high integer) RETURNS bigint AS $$
          SELECT count(*) FROM users
          WHERE active AND (age BETWEEN low AND high OR vip)
        $$ LANGUAGE sql;

        CREATE PROCEDURE archive(cutoff date)
        LANGUAGE sql
        AS $$
          SELECT CASE WHEN cutoff < now() THEN 1 WHEN cutoff IS NULL THEN 2 ELSE 3 END
        $$;

        CREATE FUNCTION total(a integer, b integer) RETURNS integer LANGUAGE sql AS 'SELECT a + b';
        """

    func testRoutinesAreFunctionsNamedByTheirLastNamePart() throws {
        let found = try measures(routines)
        XCTAssertEqual(found.map(\.name), ["grade", "ActiveCount", "archive", "total"])
        XCTAssertEqual(found.map(\.line), [2, 17, 22, 28])
    }

    func testBranchesComeFromTheTreeOrTheTextOfAProceduralBody() throws {
        let found = Dictionary(uniqueKeysWithValues: try measures(routines).compactMap { m in m.name.map { ($0, m) } })
        XCTAssertEqual(found["grade"]?.complexity, 6, "IF, AND, ELSIF, FOR … IN, and EXIT WHEN")
        XCTAssertEqual(found["ActiveCount"]?.complexity, 3, "AND and OR, not BETWEEN's AND")
        XCTAssertEqual(found["archive"]?.complexity, 3, "two WHEN arms")
        XCTAssertEqual(found["total"]?.complexity, 1, "a '…' body isn't read")
    }

    func testACommentDirectlyAboveACreateDocumentsIt() throws {
        let all = setting("missing-documentation", ["scope": .string("all")])
        let messages = try findings(routines, settings: all).filter { $0.ruleID == "missing-documentation" }
        XCTAssertEqual(messages.map(\.line), [22, 28])
        let command = "\\set ON_ERROR_STOP on\nCREATE FUNCTION f() RETURNS int AS $$ SELECT 1 $$ LANGUAGE sql;\n"
        XCTAssertEqual(try findings(command, settings: all).filter { $0.ruleID == "missing-documentation" }.count, 1)
    }

    func testAnyNameAndNumberPasses() throws {
        let ids = Set(try findings(routines).map(\.ruleID))
        XCTAssertFalse(ids.contains("naming-convention"))
        XCTAssertFalse(ids.contains("magic-number"))
    }

    func testTooManyParametersAndComplexityUseTheSharedRules() throws {
        let settings = setting("cyclomatic-complexity", ["max": .int(5)])
            .merging(setting("long-parameter-list", ["maxParameters": .int(1)])) { $1 }
        let found = try findings(routines, settings: settings)
        XCTAssertEqual(found.filter { $0.ruleID == "cyclomatic-complexity" }.map(\.line), [2])
        XCTAssertEqual(found.filter { $0.ruleID == "long-parameter-list" }.map(\.line), [17, 28])
    }

    func testAProceduralBodyIsBlankedSoItsRoutineStillParses() throws {
        let source = """
            -- Empties a table.
            CREATE FUNCTION purge_table(tbl text) RETURNS void AS $$
            DECLARE
              n integer;
            BEGIN
              IF tbl IS NOT NULL THEN
                EXECUTE 'DELETE FROM ' || tbl;
              END IF;
            END;
            $$ LANGUAGE plpgsql;
            """
        XCTAssertEqual(try measures(source).map(\.name), ["purge_table"])
        XCTAssertEqual(try measures(source).map(\.complexity), [2])
        let ruleIDs = try findings(source).map(\.ruleID).filter { $0 != "missing-final-newline" }
        XCTAssertEqual(ruleIDs, ["sql-string-building"])
    }

    // MARK: Fallback

    func testDialectScriptsTheGrammarCantReadFallBack() throws {
        let mysql = """
            DELIMITER //
            CREATE PROCEDURE archive_orders(IN cutoff DATE)
            BEGIN
              DECLARE done INT DEFAULT 0;
              IF cutoff IS NULL THEN
                SET cutoff = CURDATE();
              END IF;
              WHILE done = 0 DO
                SET done = 1;
              END WHILE;
            END //
            DELIMITER ;
            UPDATE orders SET archived = 1;
            """
        let tsql = """
            SET NOCOUNT ON;
            GO
            CREATE PROCEDURE dbo.Purge @Days INT
            AS
            BEGIN
              IF @Days > 30
                DELETE FROM dbo.Orders WHERE Age > @Days;
              WHILE @Days > 0
              BEGIN
                SET @Days = @Days - 1;
              END
            END
            GO
            SELECT TOP 10 * FROM [dbo].[Orders] WITH (NOLOCK);
            GO
            """
        XCTAssertEqual(try findings(mysql).map(\.ruleID), ["fallback"])
        XCTAssertEqual(try findings(tsql).map(\.ruleID), ["fallback"])
    }

    func testClientCommandsAndAFewDialectStatementsStayOnTheTree() throws {
        let psql = """
            \\set ON_ERROR_STOP on
            \\i schema/tables.sql
            BEGIN;
            INSERT INTO people (email) VALUES ('a@b.c') ON CONFLICT (email) DO NOTHING;
            DO $$ BEGIN RAISE NOTICE 'seeded'; END $$;
            UPDATE people SET email = lower(email) WHERE id > 10;
            DELETE FROM people;
            COMMIT;
            """
        XCTAssertEqual(try findings(psql).map(\.ruleID).filter { $0.hasPrefix("sql-") || $0 == "fallback" },
                       ["sql-missing-where"])
        let share = try errorShare(psql)
        XCTAssertGreaterThan(share, 0)
        XCTAssertLessThanOrEqual(share, TreeSitterLanguageSpec.sqlMaxErrorShare)
    }

    private func errorShare(_ contents: String) throws -> Double {
        let parser = Parser()
        try parser.setLanguage(TreeSitterLanguageSpec.sql.grammar(forExtension: "sql"))
        let root = try XCTUnwrap(parser.parse(SQLSourceMask().masked(contents))?.rootNode)
        return SQLParseCheck().errorShare(of: root)
    }
}
