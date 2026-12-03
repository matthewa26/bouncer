import BouncerCore

/// A synthetic PostgreSQL migration that trips most of the rules SQL can trip, with tight limits, shared word for word
/// with the parse-tree analyzer's tests.
enum SQLRuleFixture {
    /// The rules the heuristic analyzer reports on `script`.
    static let heuristicRules: Set<String> = [
        "consecutive-blank-lines", "hardcoded-ip", "insecure-http-url", "missing-documentation",
        "missing-final-newline", "sql-missing-where", "sql-select-star", "switch-on-type-smell", "todo-density",
        "trailing-whitespace", "weak-crypto"
    ]

    /// Tight limits, so the size and shape rules fire on a short script.
    static let settings: [String: RuleSettings] = [
        "long-function": limit("maxLines", 4), "cyclomatic-complexity": limit("max", 1),
        "switch-on-type-smell": limit("maxBranches", 2),
        "missing-documentation": RuleSettings(
            enabled: true, severity: .warning, parameters: RuleParameters(values: ["scope": .string("all")])
        )
    ]

    /// Enables a rule with one integer limit.
    private static func limit(_ name: String, _ value: Int) -> RuleSettings {
        RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: [name: .int(value)]))
    }

    static let script = """
        -- TODO: tidy this migration
        -- FIXME: and this
        -- HACK: and this
        CREATE TABLE settings (name TEXT, value TEXT);
        INSERT INTO settings VALUES ('token', 'example-not-a-real-key');
        INSERT INTO settings VALUES ('mirror', 'http://mirror.acme-builds.net/pkgs');
        INSERT INTO settings VALUES ('server', '10.20.30.40');

        CREATE FUNCTION grade(score integer) RETURNS text AS $$
        BEGIN
          IF score > 90 THEN
            RETURN 'a';
          ELSIF score > 80 THEN
            RETURN 'b';
          END IF;
          RETURN 'c';
        END;
        $$ LANGUAGE plpgsql;

        SELECT
          CASE
            WHEN value = 'a' THEN 1
            WHEN value = 'b' THEN 2
            WHEN value = 'c' THEN 3
          END
        FROM settings;
        SELECT * FROM settings;
        UPDATE settings SET value = '';
        DELETE FROM settings;



        SELECT md5(value) FROM settings WHERE name = 'x'; 
        """
}
