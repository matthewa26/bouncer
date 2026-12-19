import BouncerCore
import BouncerConfig
import BouncerRules

/// The analyzers a run uses under one config: `AnalyzerFactory`'s, each also running the config's `customRules`.
enum ConfiguredAnalyzers {
    /// Builds an analyzer for every language with dedicated support, running the config's custom rules too.
    ///
    /// - Parameter config: The merged config.
    /// - Returns: The analyzers, keyed by language.
    static func known(for config: BouncerConfig) -> [Language: LanguageAnalyzer] {
        ExtraRulesAnalyzer.wrapping(AnalyzerFactory.makeKnownAnalyzers(), rules: config.customPatternRules)
    }

    /// Builds the analyzer for every other language, running the config's custom rules too.
    ///
    /// - Parameter config: The merged config.
    /// - Returns: The fallback analyzer.
    static func fallback(for config: BouncerConfig) -> LanguageAnalyzer {
        let rules = config.customPatternRules, base = AnalyzerFactory.makeFallbackAnalyzer()
        return rules.isEmpty ? base : ExtraRulesAnalyzer(base: base, rules: rules)
    }
}
