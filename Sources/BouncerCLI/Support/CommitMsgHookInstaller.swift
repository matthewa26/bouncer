import Foundation
import BouncerGit

/// Installs a git `commit-msg` hook that runs `bouncer commit-msg` on the message being committed.
///
/// With a `.husky` directory, the line is appended to `.husky/commit-msg`, as `configure --husky` does for
/// `pre-commit`. Otherwise the hook goes in git's hooks directory (honoring `core.hooksPath`), but only when there's
/// no `commit-msg` hook there already: an existing hook is never changed, and the line to add is printed instead.
enum CommitMsgHookInstaller {
    /// The line the hook runs: git passes the message file as the hook's first argument.
    static let hookLine = #"bouncer commit-msg "$1""#

    /// What an installed hook contains, so installing twice changes nothing.
    static let marker = "bouncer commit-msg"

    /// The first line of a new hook file, matching what Husky and `configure --husky` write.
    static let shebang = "#!/usr/bin/env sh\n"

    /// The help text for `configure --commit-msg`.
    static let flagHelp = "Install a commit-msg hook running 'bouncer commit-msg': in .husky/commit-msg when .husky "
        + "exists, else in git's hooks directory, unless a commit-msg hook is already there."

    /// The hook's file name, in `.husky` and in git's hooks directory alike.
    static let hookName = "commit-msg"

    /// The permissions a new plain git hook needs to run: read and execute for everyone, write for the owner.
    static let executablePermissions = 0o755

    /// Installs the hook for a repository.
    ///
    /// - Parameter repoRoot: The repository root.
    /// - Returns: What was done, for the user.
    /// - Throws: If the hook file can't be read or written.
    static func install(repoRoot: URL) throws -> String {
        let huskyDirectory = repoRoot.appendingPathComponent(".husky")
        if FileManager.default.fileExists(atPath: huskyDirectory.path) { return try installHusky(in: huskyDirectory) }
        guard let hooksDirectory = GitCommitMessages.hooksDirectory(in: repoRoot) else {
            return "Not in a git repository, so there's nowhere to install a commit-msg hook."
        }
        return try installPlain(in: hooksDirectory)
    }

    /// Appends the hook line to `.husky/commit-msg`, creating it if needed.
    ///
    /// - Parameter huskyDirectory: The `.husky` directory.
    /// - Returns: What was done.
    /// - Throws: If the file can't be written.
    static func installHusky(in huskyDirectory: URL) throws -> String {
        let hookPath = huskyDirectory.appendingPathComponent(hookName)
        let existing = (try? String(contentsOf: hookPath, encoding: .utf8)) ?? shebang
        guard !existing.contains(marker) else { return "bouncer commit-msg is already wired into .husky/commit-msg." }
        let separator = existing.hasSuffix("\n") ? "" : "\n"
        try (existing + separator + hookLine + "\n").write(to: hookPath, atomically: true, encoding: .utf8)
        return "Added '\(hookLine)' to .husky/commit-msg."
    }

    /// Writes a new `commit-msg` hook in git's hooks directory, leaving an existing hook untouched.
    ///
    /// - Parameter hooksDirectory: Git's hooks directory.
    /// - Returns: What was done, or the line to add by hand when a hook is already there.
    /// - Throws: If the directory or file can't be written.
    static func installPlain(in hooksDirectory: URL) throws -> String {
        let hookPath = hooksDirectory.appendingPathComponent(hookName)
        guard !FileManager.default.fileExists(atPath: hookPath.path) else { return existingHookNote(hookPath) }
        try FileManager.default.createDirectory(at: hooksDirectory, withIntermediateDirectories: true)
        try (shebang + hookLine + "\n").write(to: hookPath, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: executablePermissions], ofItemAtPath: hookPath.path)
        return "Installed a commit-msg hook at \(hookPath.path)."
    }

    /// Describes a `commit-msg` hook that was already there, which is never changed.
    ///
    /// - Parameter hookPath: The existing hook.
    /// - Returns: That it already runs Bouncer, or the line to add to it by hand.
    static func existingHookNote(_ hookPath: URL) -> String {
        let existing = (try? String(contentsOf: hookPath, encoding: .utf8)) ?? ""
        if existing.contains(marker) { return "bouncer commit-msg is already in \(hookPath.path)." }
        return "\(hookPath.path) already exists, so it was left alone; add this line to it: \(hookLine)"
    }
}
