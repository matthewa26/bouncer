import Foundation

/// Why a `.bouncer` file that decoded is still unusable.
public enum ConfigError: Error, Equatable, CustomStringConvertible, LocalizedError {
    /// `jobs` is below one.
    case invalidJobs(path: String, value: Int)
    /// A `suppressionComments` entry's `pattern` or `enable` isn't a valid regular expression.
    case invalidSuppressionPattern(path: String, pattern: String)

    /// A human-readable explanation, shown by the CLI when the error ends a command.
    public var description: String {
        switch self {
        case .invalidJobs(let path, let value):
            return "\(path): \"jobs\" must be at least 1, found \(value)."
        case .invalidSuppressionPattern(let path, let pattern):
            return "\(path): a \"suppressionComments\" pattern isn't a valid regular expression: \(pattern)"
        }
    }

    /// The same text as `description`, for `localizedDescription`.
    public var errorDescription: String? { description }
}
