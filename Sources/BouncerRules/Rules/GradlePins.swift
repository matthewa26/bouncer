import Foundation

/// Finds dynamic versions in a Gradle build script, Groovy (`build.gradle`, `*.gradle`) or Kotlin (`*.gradle.kts`),
/// reading it line by line.
///
/// A dependency is read in the string notation (`implementation 'g:a:1.0'`, `implementation("g:a:1.0")`, also
/// wrapped in `platform(…)`) or the map notation (`implementation group: 'g', name: 'a', version: '1.0'`, or
/// Kotlin's `group = "g", name = "a", version = "1.0"`), under any configuration: `implementation`, `api`,
/// `compileOnly`, `runtimeOnly`, `classpath`, `kapt`, `ksp`, `annotationProcessor`, and the prefixed forms
/// (`testImplementation`, `debugApi`, …). A dynamic version (`+`, `1.+`, `latest.release`, `latest.integration`) or
/// a range (`[1.0,2.0)`) resolves to whatever is newest when the build runs, unless the script turns on
/// `dependencyLocking`, which pins it in a lockfile. A `-SNAPSHOT` is flagged only when the script declares its own
/// release `version` (one that isn't a snapshot), since a snapshot build may depend on snapshots. A dependency with
/// no version (managed by a platform or BOM), or a version from a variable (`$kotlinVersion`), isn't judged.
enum GradlePins {
    private static let configuration = #"\b(?:[a-z]\w*(?:Implementation|Api|CompileOnly|RuntimeOnly|"#
        + #"AnnotationProcessor|Kapt|Ksp)|implementation|api|compileOnly|compileOnlyApi|runtimeOnly|compile|runtime|"#
        + #"testCompile|testRuntime|classpath|kapt|ksp|annotationProcessor|developmentOnly)\b"#
    /// `configuration 'group:name:version'`, optionally in parentheses and `platform(…)`.
    private static let stringNotation = TextMatching.regex(
        configuration + #"\s*\(?\s*(?:(?:enforced)?[pP]latform\s*\(\s*)?["']([^"'\s:]+:[^"'\s:]+):([^"'\s:@]+)"#
    )
    private static let mapName = TextMatching.regex(#"\bname\s*[:=]\s*["']([^"']+)["']"#)
    private static let mapGroup = TextMatching.regex(#"\bgroup\s*[:=]\s*["']([^"']+)["']"#)
    private static let mapVersion = TextMatching.regex(#"\bversion\s*[:=]\s*["']([^"']+)["']"#)
    private static let configurationCall = TextMatching.regex(configuration)
    /// The project's own version: `version = '1.0'` or `version '1.0'` at the start of a line.
    private static let projectVersion = TextMatching.regex(#"^\s*(?:project\.)?version\s*=?\s*["']([^"']+)["']"#)
    private static let snapshot = "-SNAPSHOT"
    private static let locking = "dependencyLocking"

    /// Reports whether a file is a Gradle build script, by its name.
    ///
    /// - Parameter name: The file's name.
    /// - Returns: Whether it ends in `.gradle` or `.gradle.kts`.
    static func applies(to name: String) -> Bool {
        name.hasSuffix(".gradle") || name.hasSuffix(".gradle.kts")
    }

    /// Lists the script's unpinned dependencies.
    ///
    /// - Parameter lines: The script's lines.
    /// - Returns: The problems.
    static func problems(in lines: [Substring]) -> [PinProblem] {
        let code = lines.map { isComment($0) ? "" : $0 }
        let judge = Judge(locked: code.contains { $0.contains(locking) }, isRelease: isRelease(code))
        return code.enumerated().flatMap { index, line in
            dependencies(in: line).compactMap { name, version in
                judge.reason(for: version).map {
                    PinProblem(line: index + 1, message: "Dependency \"\(name)\" is \"\(version)\", which \($0)")
                }
            }
        }
    }

    /// Reads the dependencies one line declares, in either notation.
    ///
    /// - Parameter line: The line.
    /// - Returns: Each dependency's `group:name` and version.
    static func dependencies(in line: Substring) -> [(name: String, version: String)] {
        let strings = TextMatching.captures(stringNotation, line).map { ($0[1], $0[2]) }
        guard strings.isEmpty, TextMatching.matches(configurationCall, line),
              let name = TextMatching.captures(mapName, line).first?[1],
              let version = TextMatching.captures(mapVersion, line).first?[1] else { return strings }
        let group = TextMatching.captures(mapGroup, line).first.map { $0[1] + ":" } ?? ""
        return [(group + name, version)]
    }

    /// Reports whether the script builds a release: it declares its own version, and that isn't a snapshot.
    ///
    /// - Parameter lines: The script's lines, comments blanked.
    /// - Returns: Whether depending on a snapshot is a problem.
    private static func isRelease(_ lines: [Substring]) -> Bool {
        let declared = lines.lazy.compactMap { TextMatching.captures(projectVersion, $0).first?[1] }.first
        return declared.map { !$0.hasSuffix(snapshot) && !$0.contains("$") } ?? false
    }

    /// Reports whether a line is a comment: `//`, `/*`, or a block comment's `*`.
    ///
    /// - Parameter line: The line.
    /// - Returns: Whether it holds no code.
    private static func isComment(_ line: Substring) -> Bool {
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        return trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") || trimmed.hasPrefix("*")
    }

    /// Judges a version against what the script declares about locking and its own version.
    struct Judge {
        /// Whether the script turns on dependency locking, which pins dynamic versions.
        let locked: Bool
        /// Whether the script builds a release, where a snapshot dependency is a problem.
        let isRelease: Bool

        /// Explains why a version isn't reproducible.
        ///
        /// - Parameter version: The version as written, such as `1.+` or `[1.0,2.0)`.
        /// - Returns: The explanation, or `nil` for a fixed version, or one from a variable.
        func reason(for version: String) -> String? {
            if version.contains("$") { return nil }
            if isRelease, version.hasSuffix(GradlePins.snapshot) {
                return "is a snapshot that changes under the same version, in a release build; depend on a release."
            }
            guard !locked, GradlePins.isDynamic(version) else { return nil }
            return "resolves to whatever is newest when the build runs; declare an exact version, or turn on "
                + "dependency locking."
        }
    }

    /// Reports whether a version is dynamic: a `+`, a `latest.` status, or a range.
    ///
    /// - Parameter version: The version.
    /// - Returns: Whether Gradle picks the version at build time.
    static func isDynamic(_ version: String) -> Bool {
        let isRange = version.first.map { "[(]".contains($0) } == true && version.contains(",")
        return version.contains("+") || version.hasPrefix("latest.") || isRange
    }
}
