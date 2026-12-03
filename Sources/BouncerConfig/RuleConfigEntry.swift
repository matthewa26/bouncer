import BouncerCore

/// The JSON shape of one rule's entry under `.bouncer`'s `rules` key.
///
/// Besides switching the rule on or off, grading it, and tuning it, an entry can scope it by path: `include` and
/// `exclude` decide which files it runs in, and each of `overrides` changes its settings in the files its `paths`
/// match (see `RulePathScope`). When layers merge, a higher layer's `include` or `exclude` replaces a lower one's,
/// and its `overrides` are appended after the lower layer's, so they win where both match.
public struct RuleConfigEntry: Codable, Sendable, Equatable {
    public var enabled: Bool?
    public var severity: Severity?
    public var params: [String: RuleParamValue]?
    /// Globs of the files the rule runs in; unset means every file.
    public var include: [String]?
    /// Globs of the files the rule never runs in.
    public var exclude: [String]?
    /// Path-specific changes to the rule's settings, applied in order.
    public var overrides: [RuleOverrideEntry]?

    /// Creates a rule config entry.
    ///
    /// - Parameters:
    ///   - enabled: Whether the rule should run.
    ///   - severity: The severity to report findings at.
    ///   - params: The rule's tunable thresholds.
    ///   - include: Globs of the files the rule runs in; `nil` for every file.
    ///   - exclude: Globs of the files the rule never runs in.
    ///   - overrides: Path-specific changes to the rule's settings, applied in order.
    public init(
        enabled: Bool? = nil, severity: Severity? = nil, params: [String: RuleParamValue]? = nil,
        include: [String]? = nil, exclude: [String]? = nil, overrides: [RuleOverrideEntry]? = nil
    ) {
        (self.enabled, self.severity, self.params) = (enabled, severity, params)
        (self.include, self.exclude, self.overrides) = (include, exclude, overrides)
    }

    /// The severity of a rule whose entry doesn't set one, for the rules that don't default to `warning`.
    public static let defaultSeverities: [String: Severity] = ["unpinned-ci-action": .info]

    /// Converts this JSON entry into the `RuleSettings` a `Rule` reads from.
    ///
    /// - Parameter defaultSeverity: The severity to use when the entry doesn't set one.
    /// - Returns: The equivalent, fully-resolved settings, path scope included.
    public func resolved(defaultSeverity: Severity = .warning) -> RuleSettings {
        let values = (params ?? [:]).mapValues { $0.coreValue }
        return RuleSettings(
            enabled: enabled ?? true, severity: severity ?? defaultSeverity, parameters: RuleParameters(values: values),
            scope: pathScope
        )
    }

    /// This entry's `include`, `exclude`, and `overrides`, as the scope its settings apply.
    private var pathScope: RulePathScope {
        RulePathScope(include: include ?? [], exclude: exclude ?? [], overrides: (overrides ?? []).map(\.resolved))
    }

    /// Merges another entry's fields over this one's, preferring the other's when both are set; `overrides`
    /// concatenate, the other's last, so they win where both layers' overrides match a file.
    ///
    /// - Parameter other: The entry whose fields take precedence.
    /// - Returns: The merged entry.
    public func merging(_ other: RuleConfigEntry) -> RuleConfigEntry {
        RuleConfigEntry(
            enabled: other.enabled ?? enabled, severity: other.severity ?? severity, params: mergedParams(with: other),
            include: other.include ?? include, exclude: other.exclude ?? exclude,
            overrides: other.overrides.map { (overrides ?? []) + $0 } ?? overrides
        )
    }

    /// Merges this entry's `params` with another's, preferring the other's on key collision.
    ///
    /// - Parameter other: The entry whose params take precedence.
    /// - Returns: The merged params, or `nil` if neither entry has any.
    private func mergedParams(with other: RuleConfigEntry) -> [String: RuleParamValue]? {
        guard params != nil || other.params != nil else { return nil }
        return (params ?? [:]).merging(other.params ?? [:]) { _, new in new }
    }
}

/// A JSON-decodable rule parameter value, mirroring `RuleParameterValue`.
public enum RuleParamValue: Codable, Sendable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case stringList([String])
    /// A JSON object of string values, such as a banned function mapped to its replacement.
    case stringMap([String: String])

    /// Converts this JSON value into the `RuleParameterValue` `BouncerCore` understands.
    public var coreValue: RuleParameterValue {
        switch self {
        case .string(let value): return .string(value)
        case .int(let value): return .int(value)
        case .double(let value): return .double(value)
        case .bool(let value): return .bool(value)
        case .stringList(let value): return .stringList(value)
        case .stringMap(let value): return .stringMap(value)
        }
    }

    /// Decodes whichever JSON scalar, string array, or object of strings is present.
    ///
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: If the value isn't a bool, int, double, string, string array, or object of strings.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Int.self) { self = .int(value); return }
        if let value = try? container.decode(Double.self) { self = .double(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        if let value = try? container.decode([String].self) { self = .stringList(value); return }
        self = .stringMap(try container.decode([String: String].self))
    }

    /// Encodes this value as its underlying JSON scalar, string array, or object.
    ///
    /// - Parameter encoder: The encoder to write to.
    /// - Throws: If the encoder rejects the value.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .stringList(let value): try container.encode(value)
        case .stringMap(let value): try container.encode(value)
        }
    }
}
