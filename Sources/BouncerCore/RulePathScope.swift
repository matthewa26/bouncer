/// Where a rule runs and how its settings change from one file to another, read from a rule entry's `include`,
/// `exclude`, and `overrides` in `.bouncer`.
///
/// Every glob is matched by `GlobMatcher` against the file's repo-relative path, the same way the top-level
/// `exclude` is. `include` and `exclude` decide where the rule runs at all, and are final: no override switches
/// the rule back on outside them. Within them, each override whose `paths` match the file applies in order,
/// setting the fields it gives, so the last matching override to set a field wins.
public struct RulePathScope: Sendable, Equatable {
    /// Globs a file must match one of for the rule to run in it; empty means every file.
    public let include: [String]

    /// Globs whose files the rule never runs in.
    public let exclude: [String]

    /// Path-specific changes, applied in order to each file their globs match.
    public let overrides: [RulePathOverride]

    /// The scope of a rule entry that sets none of the three: the rule runs everywhere, unchanged.
    public static let everywhere = RulePathScope()

    /// Creates a scope.
    ///
    /// - Parameters:
    ///   - include: Globs a file must match one of for the rule to run in it; empty means every file.
    ///   - exclude: Globs whose files the rule never runs in.
    ///   - overrides: Path-specific changes, applied in order.
    public init(include: [String] = [], exclude: [String] = [], overrides: [RulePathOverride] = []) {
        self.include = include
        self.exclude = exclude
        self.overrides = overrides
    }

    /// Whether the scope changes nothing in any file.
    public var isEverywhere: Bool {
        include.isEmpty && exclude.isEmpty && overrides.isEmpty
    }

    /// Whether some override switches the rule on, so a rule that's off by default still runs in part of the repo.
    public var enablesSomewhere: Bool {
        overrides.contains { $0.enabled == true }
    }

    /// Reports whether the rule may run in a file at all: it matches `include`, if set, and not `exclude`.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: Whether the file is in scope.
    public func admits(_ path: String) -> Bool {
        (include.isEmpty || Self.matches(path, any: include)) && !Self.matches(path, any: exclude)
    }

    /// Lists the overrides that apply to a file.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The overrides whose `paths` match it, in order.
    public func overrides(at path: String) -> [RulePathOverride] {
        overrides.filter { Self.matches(path, any: $0.paths) }
    }

    /// Reports whether a path matches any of a list of globs.
    ///
    /// - Parameters:
    ///   - path: The repo-relative path.
    ///   - globs: The glob patterns.
    /// - Returns: Whether one of them matches.
    private static func matches(_ path: String, any globs: [String]) -> Bool {
        globs.contains { GlobMatcher.matches(path: path, pattern: $0) }
    }
}

/// One `overrides` entry of a rule: the settings it changes in the files its `paths` globs match.
public struct RulePathOverride: Sendable, Equatable {
    /// Globs, relative to the repo root, of the files the override applies to.
    public let paths: [String]

    /// Whether the rule runs in those files, or `nil` to leave it as it is.
    public let enabled: Bool?

    /// The severity the rule reports at in those files, or `nil` to leave it as it is.
    public let severity: Severity?

    /// Parameters merged over the rule's own in those files, key by key.
    public let parameters: [String: RuleParameterValue]

    /// Creates an override.
    ///
    /// - Parameters:
    ///   - paths: Globs of the files the override applies to.
    ///   - enabled: Whether the rule runs in them, or `nil` to leave it.
    ///   - severity: The severity it reports at in them, or `nil` to leave it.
    ///   - parameters: Parameters merged over the rule's own in them.
    public init(
        paths: [String], enabled: Bool? = nil, severity: Severity? = nil, parameters: [String: RuleParameterValue] = [:]
    ) {
        self.paths = paths
        self.enabled = enabled
        self.severity = severity
        self.parameters = parameters
    }
}
