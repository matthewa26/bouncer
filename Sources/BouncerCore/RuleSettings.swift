/// The resolved, per-rule configuration a `RuleRegistry` builds rules from.
///
/// This is what "every check is individually configurable" means in practice:
/// a `RuleRegistry` never hardcodes whether a rule runs or how strict it is,
/// it reads that from the `RuleSettings` the caller (ultimately `.bouncer`)
/// supplied.
public struct RuleSettings: Sendable, Equatable {
    /// Whether the rule should run at all.
    public let enabled: Bool

    /// The severity findings from this rule are reported at.
    public let severity: Severity

    /// The rule's tunable thresholds, such as a maximum line count.
    public let parameters: RuleParameters

    /// Where the rule runs and how its settings change by path; `at(_:)` applies it to one file.
    public let scope: RulePathScope

    /// The default settings a rule uses when `.bouncer` doesn't mention it.
    public static let defaultEnabled = RuleSettings(enabled: true, severity: .warning, parameters: .empty)

    /// Creates a rule's settings.
    ///
    /// - Parameters:
    ///   - enabled: Whether the rule should run at all.
    ///   - severity: The severity findings from this rule are reported at.
    ///   - parameters: The rule's tunable thresholds.
    ///   - scope: Where the rule runs and how its settings change by path; everywhere and unchanged by default.
    public init(enabled: Bool, severity: Severity, parameters: RuleParameters, scope: RulePathScope = .everywhere) {
        self.enabled = enabled
        self.severity = severity
        self.parameters = parameters
        self.scope = scope
    }

    /// These settings as they apply in one file: off outside `include` or inside `exclude`, and otherwise with each
    /// matching override applied in order. The result has no scope of its own.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The file's settings.
    public func at(_ path: String) -> RuleSettings {
        guard !scope.isEverywhere else { return self }
        let unscoped = RuleSettings(enabled: enabled, severity: severity, parameters: parameters)
        guard scope.admits(path) else { return unscoped.switchedOff }
        return scope.overrides(at: path).reduce(unscoped) { $0.applying($1) }
    }

    /// These settings for a rule that looks at every file at once, such as a project rule: switched on if an
    /// override switches it on anywhere, since its findings are filtered by their files' paths afterwards.
    public var anywhere: RuleSettings {
        guard !enabled, scope.enablesSomewhere else { return self }
        return switchedOn
    }

    /// These settings with the rule switched on, scope kept.
    private var switchedOn: RuleSettings {
        RuleSettings(enabled: true, severity: severity, parameters: parameters, scope: scope)
    }

    /// These settings with the rule switched off, scope kept.
    private var switchedOff: RuleSettings {
        RuleSettings(enabled: false, severity: severity, parameters: parameters, scope: scope)
    }

    /// These settings with one override's fields applied over them.
    ///
    /// - Parameter override: The override.
    /// - Returns: The changed settings.
    private func applying(_ override: RulePathOverride) -> RuleSettings {
        RuleSettings(
            enabled: override.enabled ?? enabled, severity: override.severity ?? severity,
            parameters: parameters.merging(override.parameters), scope: scope
        )
    }
}
