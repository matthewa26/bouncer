import BouncerCore
import BouncerHeuristicAnalyzer
import BouncerSwiftAnalyzer
import BouncerTreeSitterAnalyzer

/// Builds the language-to-analyzer mapping every subcommand's engine uses.
enum AnalyzerFactory {
    /// Builds an analyzer for every language with dedicated support.
    ///
    /// - Returns: The real-AST analyzers (Swift, Python, Go, TS, JS, Objective-C, Rust, PHP, Groovy, Java, C, C++,
    ///   bash, zsh, PowerShell, SQL); a file in any other language gets the default heuristic analyzer.
    static func makeKnownAnalyzers() -> [Language: LanguageAnalyzer] {
        var analyzers: [Language: LanguageAnalyzer] = [.swift: SwiftSyntaxAnalyzer()]
        for analyzer in makeTreeSitterAnalyzers() { analyzers[analyzer.supportedLanguage] = analyzer }
        return analyzers
    }

    /// Builds the tree-sitter analyzers. A file whose tree nests too deeply to analyze in reasonable time, such as a
    /// generated stress test, falls back to the heuristic analyzer in every language, as do Objective-C files that
    /// fail to parse widely, as Objective-C++ does, C and C++ files built from macros the grammar can't read, zsh
    /// files the bash grammar can't read, PowerShell files with more than one statement in four broken, and SQL files
    /// mostly in a dialect the SQL grammar can't read.
    ///
    /// - Returns: One analyzer per tree-sitter grammar.
    private static func makeTreeSitterAnalyzers() -> [TreeSitterAnalyzer] {
        [TreeSitterLanguageSpec.python, .go, .typescript, .javascript, .rust, .php, .groovy, .java, .bash, .objc, .c,
         .cpp, .zsh, .powershell, .sql]
            .map { TreeSitterAnalyzer(spec: $0, fallback: HeuristicAnalyzer(language: $0.coreLanguage)) }
    }

    /// Builds the fallback analyzer used for any unrecognized language.
    ///
    /// - Returns: A heuristic analyzer that resolves its profile from the file's own language.
    static func makeFallbackAnalyzer() -> LanguageAnalyzer {
        HeuristicAnalyzer(language: .other(""))
    }
}
