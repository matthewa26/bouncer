import BouncerCore

/// Runs extra rules, such as `.bouncer`'s `customRules`, alongside another analyzer's own, in every file that
/// analyzer reads.
public struct ExtraRulesAnalyzer: LanguageAnalyzer {
    /// The analyzer whose findings the extra rules' are added to.
    private let base: LanguageAnalyzer
    /// The extra rules.
    private let rules: [Rule]

    /// The language the wrapped analyzer handles.
    public var supportedLanguage: Language { base.supportedLanguage }

    /// Wraps an analyzer.
    ///
    /// - Parameters:
    ///   - base: The analyzer to wrap.
    ///   - rules: The rules to run alongside it.
    public init(base: LanguageAnalyzer, rules: [Rule]) {
        self.base = base
        self.rules = rules
    }

    /// Wraps every analyzer in a language map, or returns it unchanged when there are no extra rules.
    ///
    /// - Parameters:
    ///   - analyzers: The analyzers, keyed by language.
    ///   - rules: The rules to run alongside each.
    /// - Returns: The wrapped analyzers.
    public static func wrapping(
        _ analyzers: [Language: LanguageAnalyzer], rules: [Rule]
    ) -> [Language: LanguageAnalyzer] {
        guard !rules.isEmpty else { return analyzers }
        return analyzers.mapValues { ExtraRulesAnalyzer(base: $0, rules: rules) }
    }

    /// Analyzes a file with the wrapped analyzer, then runs the extra rules over it.
    ///
    /// - Parameters:
    ///   - file: The file to analyze.
    ///   - context: Repo-wide state, including every rule's resolved settings.
    /// - Returns: The wrapped analyzer's findings, then the extra rules'.
    /// - Throws: Whatever the wrapped analyzer throws.
    public func analyze(file: SourceFile, context: AnalysisContext) throws -> [Finding] {
        try base.analyze(file: file, context: context) + extraFindings(in: file, context: context)
    }

    /// Analyzes a file and extracts its facts with the wrapped analyzer, then runs the extra rules over it.
    ///
    /// - Parameters:
    ///   - file: The file to analyze.
    ///   - context: Repo-wide state, including every rule's resolved settings.
    /// - Returns: The wrapped analyzer's findings and facts, with the extra rules' findings added.
    /// - Throws: Whatever the wrapped analyzer throws.
    public func analyzeWithFacts(file: SourceFile, context: AnalysisContext) throws -> FileAnalysis {
        let analysis = try base.analyzeWithFacts(file: file, context: context)
        let extra = extraFindings(in: file, context: context)
        return FileAnalysis(findings: analysis.findings + extra, facts: analysis.facts)
    }

    /// Extracts a file's module facts with the wrapped analyzer.
    ///
    /// - Parameter file: The file to read.
    /// - Returns: The wrapped analyzer's facts.
    /// - Throws: Whatever the wrapped analyzer throws.
    public func moduleFacts(file: SourceFile) throws -> ModuleFacts? {
        try base.moduleFacts(file: file)
    }

    /// Measures a file's functions with the wrapped analyzer.
    ///
    /// - Parameter file: The file to measure.
    /// - Returns: The wrapped analyzer's measures.
    /// - Throws: Whatever the wrapped analyzer throws.
    public func measureFunctions(file: SourceFile) throws -> [FunctionMeasure]? {
        try base.measureFunctions(file: file)
    }

    /// Runs the extra rules over a file.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - context: Repo-wide state.
    /// - Returns: Their findings, in rule order.
    private func extraFindings(in file: SourceFile, context: AnalysisContext) -> [Finding] {
        rules.flatMap { $0.evaluate(file: file, context: context) }
    }
}
