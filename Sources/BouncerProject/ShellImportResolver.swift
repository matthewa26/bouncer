/// bash, zsh, and SQL: each script is a node, and a `source` or `.` of a literal path, as `ShellModuleFacts` records
/// it, or a psql `\i` or `\ir` or SQLite `.read` one, as `SQLModuleFacts` does, resolves to that script, from the
/// including script's folder first and then from the repository root, where scripts are usually run from. An absolute
/// or computed path was never recorded, and one that names no indexed file resolves to nothing. PowerShell's
/// dot-sourcing and imports resolve the same way, with a module's own spellings tried for each path (see
/// `PowerShellImportResolver`).
struct ShellImportResolver: ImportResolver {
    /// The extensions this resolver handles.
    static let extensions = ["sh", "bash", "zsh", "sql"]

    private let paths: Set<String>
    /// The files a joined path may name, most specific first: for a shell, just the path itself.
    private let spellings: @Sendable (String) -> [String]

    /// Creates the resolver over the project's files.
    ///
    /// - Parameters:
    ///   - paths: Every indexed file's repo-relative path.
    ///   - spellings: The files a joined path may name, most specific first; the path itself by default.
    init(paths: Set<String>, spellings: @escaping @Sendable (String) -> [String] = { [$0] }) {
        (self.paths, self.spellings) = (paths, spellings)
    }

    /// The node for a script: the file itself.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The path.
    func node(of path: String) -> String { path }

    /// Resolves a sourced path to a project script.
    ///
    /// - Parameters:
    ///   - specifier: The path, such as `./lib/common.sh` or `scripts/env.sh`.
    ///   - path: The sourcing script.
    /// - Returns: The sourced script, or `nil` if no indexed file has that path.
    func resolve(_ specifier: String, from path: String) -> String? {
        let bases = [ProjectPath.join(ProjectPath.directory(of: path), specifier), ProjectPath.join("", specifier)]
        return bases.lazy.compactMap { $0 }.flatMap(spellings).first { paths.contains($0) && $0 != path }
    }
}
