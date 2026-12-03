import BouncerCore

/// The JSON shape of one entry in a rule's `overrides` list: the settings it changes in the files its `paths` match.
public struct RuleOverrideEntry: Codable, Sendable, Equatable {
    public var paths: [String]
    public var enabled: Bool?
    public var severity: Severity?
    public var params: [String: RuleParamValue]?

    /// Creates an override entry.
    ///
    /// - Parameters:
    ///   - paths: Globs, relative to the repo root, of the files the override applies to.
    ///   - enabled: Whether the rule runs in them, or `nil` to leave it.
    ///   - severity: The severity it reports at in them, or `nil` to leave it.
    ///   - params: Parameters merged over the rule's own in them.
    public init(
        paths: [String], enabled: Bool? = nil, severity: Severity? = nil, params: [String: RuleParamValue]? = nil
    ) {
        self.paths = paths
        self.enabled = enabled
        self.severity = severity
        self.params = params
    }

    /// Converts this JSON entry into the `RulePathOverride` a rule's settings apply.
    public var resolved: RulePathOverride {
        RulePathOverride(
            paths: paths, enabled: enabled, severity: severity, parameters: (params ?? [:]).mapValues(\.coreValue)
        )
    }
}
