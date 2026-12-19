import Foundation
import BouncerCore

/// One line of a commit message, with where it sits in the message as written.
public struct CommitLine: Sendable, Equatable {
    /// The 1-indexed line number in the message file, counting the comment lines git strips.
    public let number: Int

    /// The line's text, without its line ending.
    public let text: String

    /// Creates a commit message line.
    ///
    /// - Parameters:
    ///   - number: The 1-indexed line number in the message file.
    ///   - text: The line's text, without its line ending.
    public init(number: Int, text: String) {
        self.number = number
        self.text = text
    }

    /// Whether the line is empty or only whitespace.
    public var isBlank: Bool {
        text.allSatisfy(\.isWhitespace)
    }
}

/// A commit message, split into the parts the commit rules check: the subject, the body, and the trailers.
///
/// Built from the text git hands a `commit-msg` hook, so it drops what git itself would strip before committing:
/// comment lines, everything from the scissors line down, and leading and trailing blank lines.
public struct CommitMessage: Sendable {
    /// What a commit is, which decides the rules that apply to its message.
    public enum Kind: Sendable, Equatable {
        /// An ordinary commit: every rule applies.
        case regular
        /// A merge or a revert, whose subject git writes (`Merge branch …`, `Revert "…"`), so the subject rules
        /// skip it.
        case generated
        /// A `fixup!`, `squash!`, or `amend!` commit, which a rebase folds away, so no rule checks it.
        case autosquash
    }

    /// The file the message was read from, which findings point at.
    public let file: URL

    /// The message's lines, after git's cleanup, each with its line number in the file.
    public let lines: [CommitLine]

    /// What kind of commit the message is for.
    public let kind: Kind

    /// Parses a commit message.
    ///
    /// - Parameters:
    ///   - text: The message as written, such as the contents of `.git/COMMIT_EDITMSG`.
    ///   - file: The file the message was read from, which findings point at.
    ///   - commentCharacter: The character that starts git's comment lines (`core.commentChar`), or `nil` when the
    ///     text has none, as with a commit already made.
    public init(text: String, file: URL, commentCharacter: Character? = CommitMessage.defaultCommentCharacter) {
        let numbered = SourceFile.lines(of: text).enumerated().map { CommitLine(number: $0 + 1, text: String($1)) }
        self.file = file
        self.lines = Self.trimmed(Self.uncommented(numbered, commentCharacter: commentCharacter))
        self.kind = Self.kind(ofSubject: lines.first?.text ?? "")
    }

    /// The comment character git uses unless `core.commentChar` says otherwise.
    public static let defaultCommentCharacter: Character = "#"

    /// The subject: the message's first line, or `nil` for an empty message.
    public var subject: CommitLine? {
        lines.first
    }

    /// Every line after the subject, starting with the line that should be blank.
    public var body: ArraySlice<CommitLine> {
        lines.dropFirst()
    }

    /// The trailer block: the body's last paragraph when it's all `Key: value` lines, else empty.
    public var trailers: [CommitLine] {
        CommitTrailers.block(in: body)
    }

    /// The subject, when the subject rules apply to it: not for merges and reverts, whose subject git writes.
    public var checkedSubject: CommitLine? {
        kind == .regular ? subject : nil
    }
}

extension CommitMessage {
    /// The subject prefixes of commits that `git rebase --autosquash` folds into an earlier one.
    static let autosquashPrefixes = ["fixup! ", "squash! ", "amend! "]

    /// The subject prefixes of the merge and revert commits git writes.
    static let generatedPrefixes = ["Merge ", "Revert \""]

    /// The text after the comment character on the line below which git drops everything (`commit -v`'s diff).
    static let scissors = " ------------------------ >8 ------------------------"

    /// Classifies a commit by its subject.
    ///
    /// - Parameter subject: The subject line.
    /// - Returns: `.autosquash` for `fixup!`-style subjects, `.generated` for git's merge and revert subjects, else
    ///   `.regular`.
    static func kind(ofSubject subject: String) -> Kind {
        if autosquashPrefixes.contains(where: subject.hasPrefix) { return .autosquash }
        return generatedPrefixes.contains(where: subject.hasPrefix) ? .generated : .regular
    }

    /// Drops the scissors line and everything after it, then every comment line.
    ///
    /// - Parameters:
    ///   - lines: The message's numbered lines.
    ///   - commentCharacter: The comment character, or `nil` to keep every line.
    /// - Returns: The lines git would keep.
    static func uncommented(_ lines: [CommitLine], commentCharacter: Character?) -> [CommitLine] {
        guard let commentCharacter else { return lines }
        let scissors = String(commentCharacter) + Self.scissors
        let kept = lines.prefix { $0.text != scissors }
        return kept.filter { $0.text.first != commentCharacter }
    }

    /// Drops leading and trailing blank lines, as git's cleanup does.
    ///
    /// - Parameter lines: The message's lines.
    /// - Returns: The lines from the first non-blank one through the last.
    static func trimmed(_ lines: [CommitLine]) -> [CommitLine] {
        guard let first = lines.firstIndex(where: { !$0.isBlank }),
              let last = lines.lastIndex(where: { !$0.isBlank }) else { return [] }
        return Array(lines[first...last])
    }
}
