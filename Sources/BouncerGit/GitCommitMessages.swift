import Foundation

/// One commit's full message, as `git log` reads it.
public struct GitCommitMessage: Sendable, Equatable {
    /// The commit's full hash.
    public let hash: String

    /// The commit's raw message: subject, body, and trailers.
    public let message: String

    /// Creates a commit message record.
    ///
    /// - Parameters:
    ///   - hash: The commit's full hash.
    ///   - message: The commit's raw message.
    public init(hash: String, message: String) {
        self.hash = hash
        self.message = message
    }
}

/// Reads commit messages and the git settings `bouncer commit-msg` needs.
public enum GitCommitMessages {
    /// Reads the messages of every commit in a revision range, newest first, merges included.
    ///
    /// - Parameters:
    ///   - range: A revision range, such as `origin/main..HEAD`, or a single revision.
    ///   - repoRoot: The repository root.
    /// - Returns: The commits' messages, or `nil` when git fails, such as for an unknown revision.
    public static func messages(in range: String, repoRoot: URL) -> [GitCommitMessage]? {
        let arguments = ["log", "-z", "--format=%H%n%B", "--end-of-options", range]
        guard let output = ProcessRunner.output("git", arguments, currentDirectory: repoRoot) else { return nil }
        return output.split(separator: "\0").compactMap(record)
    }

    /// Parses one `git log -z --format=%H%n%B` record.
    ///
    /// - Parameter text: The record: the hash on the first line, then the message.
    /// - Returns: The commit, or `nil` for a record without a hash line.
    static func record(_ text: Substring) -> GitCommitMessage? {
        let trimmed = text.drop { $0 == "\n" }
        guard let newline = trimmed.firstIndex(of: "\n") else { return nil }
        let message = trimmed[trimmed.index(after: newline)...]
        return GitCommitMessage(hash: String(trimmed[..<newline]), message: String(message))
    }

    /// The character `core.commentChar` sets to start comment lines in a message being edited.
    ///
    /// - Parameter repoRoot: The repository root.
    /// - Returns: The configured character, or `nil` when it's unset, `auto`, or longer than one character.
    public static func commentCharacter(in repoRoot: URL) -> Character? {
        let value = ProcessRunner.run("git", ["config", "--get", "core.commentChar"], currentDirectory: repoRoot)
        return value?.count == 1 ? value?.first : nil
    }

    /// The directory git runs hooks from, honoring `core.hooksPath`.
    ///
    /// - Parameter repoRoot: The repository root.
    /// - Returns: The hooks directory, or `nil` outside a git repository.
    public static func hooksDirectory(in repoRoot: URL) -> URL? {
        let path = ProcessRunner.run("git", ["rev-parse", "--git-path", "hooks"], currentDirectory: repoRoot)
        guard let path, !path.isEmpty else { return nil }
        let isAbsolute = NSString(string: path).isAbsolutePath
        return isAbsolute ? URL(fileURLWithPath: path) : repoRoot.appendingPathComponent(path)
    }
}
