/// A single value inside a rule's parameter bag.
///
/// Mirrors the shape a JSON value can take, since rule parameters come from
/// the `.bouncer` config file but `BouncerCore` doesn't depend on the config
/// module that parses it.
public enum RuleParameterValue: Sendable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case stringList([String])
    /// A JSON object of string values, such as a banned function mapped to its replacement.
    case stringMap([String: String])
}

/// The configurable parameters for one rule, such as a length threshold.
///
/// Built by `BouncerConfig` from `.bouncer` and read by the `Rule`
/// implementations in `BouncerRules`, keeping both sides decoupled from each
/// other's concrete types.
public struct RuleParameters: Sendable, Equatable {
    private let values: [String: RuleParameterValue]

    /// An empty parameter bag, used when a rule has no config entry.
    public static let empty = RuleParameters(values: [:])

    /// Creates a parameter bag from a name-to-value map.
    ///
    /// - Parameter values: The parameter names and their values.
    public init(values: [String: RuleParameterValue]) {
        self.values = values
    }

    /// Reads an integer parameter, falling back to a default if absent.
    ///
    /// - Parameters:
    ///   - name: The parameter name.
    ///   - fallback: The value to use if the parameter isn't set.
    /// - Returns: The configured value, or `fallback`.
    public func int(_ name: String, default fallback: Int) -> Int {
        if case .int(let value)? = values[name] { return value }
        return fallback
    }

    /// Reads a string parameter, falling back to a default if absent.
    ///
    /// - Parameters:
    ///   - name: The parameter name.
    ///   - fallback: The value to use if the parameter isn't set.
    /// - Returns: The configured value, or `fallback`.
    public func string(_ name: String, default fallback: String) -> String {
        if case .string(let value)? = values[name] { return value }
        return fallback
    }

    /// Reads a string-list parameter, falling back to a default if absent.
    ///
    /// - Parameters:
    ///   - name: The parameter name.
    ///   - fallback: The value to use if the parameter isn't set.
    /// - Returns: The configured value, or `fallback`.
    public func stringList(_ name: String, default fallback: [String]) -> [String] {
        if case .stringList(let value)? = values[name] { return value }
        return fallback
    }

    /// Reads a string-map parameter, falling back to a default if absent. A string list reads as a map from each of
    /// its strings to an empty string, so a parameter can be written either way when the values are optional.
    ///
    /// - Parameters:
    ///   - name: The parameter name.
    ///   - fallback: The value to use if the parameter isn't set.
    /// - Returns: The configured value, or `fallback`.
    public func stringMap(_ name: String, default fallback: [String: String]) -> [String: String] {
        switch values[name] {
        case .stringMap(let value)?: return value
        case .stringList(let keys)?: return Dictionary(keys.map { ($0, "") }) { first, _ in first }
        default: return fallback
        }
    }

    /// These parameters with others merged over them, key by key, preferring the others on a collision.
    ///
    /// - Parameter others: The parameters that take precedence.
    /// - Returns: The merged parameters.
    public func merging(_ others: [String: RuleParameterValue]) -> RuleParameters {
        RuleParameters(values: values.merging(others) { _, new in new })
    }

    /// Reads a fractional parameter, accepting a whole number too, falling back to a default if absent.
    ///
    /// - Parameters:
    ///   - name: The parameter name.
    ///   - fallback: The value to use if the parameter isn't set.
    /// - Returns: The configured value, or `fallback`.
    public func double(_ name: String, default fallback: Double) -> Double {
        switch values[name] {
        case .double(let value)?: return value
        case .int(let value)?: return Double(value)
        default: return fallback
        }
    }

    /// Reads a boolean parameter, falling back to a default if absent.
    ///
    /// - Parameters:
    ///   - name: The parameter name.
    ///   - fallback: The value to use if the parameter isn't set.
    /// - Returns: The configured value, or `fallback`.
    public func bool(_ name: String, default fallback: Bool) -> Bool {
        if case .bool(let value)? = values[name] { return value }
        return fallback
    }
}
