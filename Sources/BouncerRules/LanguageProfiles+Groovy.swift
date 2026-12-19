/// Groovy's profile: `//` and `/* */` comments, methods, `switch`, and `import` for the heuristic fallback, and a
/// skipped JUnit or Spock test.
///
/// Groovy, Gradle scripts, and Jenkinsfiles are parsed with tree-sitter, so these patterns only back the text rules
/// that count logical lines and comments, and any file the heuristic analyzer reads.
extension LanguageProfiles {
    /// Groovy's bundled profile.
    static let groovy = LanguageProfile(
        lineCommentPrefixes: ["//"],
        functionStartPattern: #"^\s*((public|protected|private|static|final|synchronized|abstract)\s+)*"#
            + #"(def|void|[A-Z][\w.<>,\[\] ]*|boolean|int|long|double|float|char|short|byte)\s+"#
            + #"(\w+|"[^"]*"|'[^']*')\s*\([^)]*\)\s*(throws\s+[\w.,\s]+)?\{\s*$"#,
        switchStartPattern: #"^\s*switch\s*\("#,
        switchBranchPattern: #"^\s*(case\s+.*|default\s*):"#,
        importLinePattern: #"^\s*import\s+"#,
        namingRules: groovyNamingRules,
        extraPatternRules: [
            PatternRuleSpec(
                id: "skipped-test", pattern: #"^\s*@(Ignore|Disabled|PendingFeature|IgnoreRest)\b"#,
                message: "Skipped test; fix it or delete it."
            )
        ]
    )

    /// camelCase methods (a Spock feature named by a string isn't an identifier, so it isn't checked) and PascalCase
    /// classes, interfaces, enums, and traits, for the heuristic fallback.
    private static let groovyNamingRules = [
        NamingRule(
            declarationPattern: #"^\s*(?:(?:public|protected|private|static|final|synchronized|abstract)\s+)*"#
                + #"(?:def|void)\s+([A-Za-z_]\w*)\s*\("#,
            expectedIdentifierPattern: #"^[a-z][A-Za-z0-9]*$"#, kindLabel: "function"
        ),
        NamingRule(
            declarationPattern: #"^\s*(?:(?:public|protected|private|static|final|abstract)\s+)*"#
                + #"(?:class|interface|enum|trait)\s+([A-Za-z_]\w*)"#,
            expectedIdentifierPattern: #"^[A-Z][A-Za-z0-9]*$"#, kindLabel: "type"
        )
    ]
}
