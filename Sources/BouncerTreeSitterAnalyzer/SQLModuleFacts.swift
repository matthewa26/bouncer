import Foundation
import SwiftTreeSitter
import BouncerCore

/// SQL: each script a client command reads by a literal path, for the project pass's dependency graph.
///
/// psql's `\i` and `\include` read a path from where psql runs, and `\ir` and `\include_relative` from the script's
/// own folder; SQLite's `.read` reads one from where the shell runs. These lines aren't SQL, so the grammar never sees
/// them (`SQLSourceMask` blanks them); they're read from the text instead. A path relative to the script is recorded as
/// `./path`, and any other as written, which the resolver tries from the script's folder and then from the repository
/// root. An absolute path, or one built from a psql variable (`:dir`), isn't recorded. SQL declares no exports.
struct SQLModuleFacts: ModuleFactsExtractor {
    /// A command that reads another script, capturing its name and the path.
    private static let include = try? NSRegularExpression(
        pattern: #"^\s*(\\ir|\\include_relative|\\i|\\include|\.read)\s+(\S+)"#
    )
    /// The commands whose path is relative to the script.
    private static let relativeCommands: Set = [#"\ir"#, #"\include_relative"#]
    /// What marks a path the commands can't be followed through: absolute, a psql variable, or a home folder.
    private static let unfollowable: Set<Character> = ["/", ":", "~"]
    /// The prefix that makes a path relative to the script.
    private static let scriptFolder = "./"

    /// Extracts the scripts a file includes.
    ///
    /// - Parameters:
    ///   - root: The parse tree's root.
    ///   - text: Reads a node's source text.
    /// - Returns: The file's include edges.
    func facts(root: Node, text: (Node) -> String?) -> ModuleFacts {
        let firstLine = TreeWalk.line(root)
        let lines = SourceFile.lines(of: text(root) ?? "")
        return ModuleFacts(imports: lines.enumerated().compactMap { offset, line in
            Self.includedPath(in: String(line)).map { ImportFact(specifier: $0, line: firstLine + offset) }
        })
    }

    /// Reads the path one line includes.
    ///
    /// - Parameter line: A line of the file.
    /// - Returns: The path as the resolver takes it, or `nil` if the line includes nothing it can follow.
    static func includedPath(in line: String) -> String? {
        guard let include, let match = include.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let command = Range(match.range(at: 1), in: line).map({ String(line[$0]) }),
              let written = Range(match.range(at: 2), in: line).map({ TreeWalk.unquote(String(line[$0])) }),
              let first = written.first, !unfollowable.contains(first) else { return nil }
        let isRelative = relativeCommands.contains(command) && !written.hasPrefix(".")
        return isRelative ? scriptFolder + written : written
    }
}
