/// bash and zsh: each script is a node, and a `source` or `.` of a literal path, as `ShellModuleFacts` records it,
/// resolves to that script, from the sourcing script's folder first and then from the repository root, where
/// scripts are usually run from. An absolute or computed path was never recorded, and one that names no indexed
/// file resolves to nothing.
struct ShellImportResolver: ImportResolver {
    /// The extensions this resolver handles.
    static let extensions = ["sh", "bash", "zsh"]

    private let paths: Set<String>

    /// Creates the resolver over the project's files.
    ///
    /// - Parameter paths: Every indexed file's repo-relative path.
    init(paths: Set<String>) { self.paths = paths }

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
        let candidates = [ProjectPath.join(ProjectPath.directory(of: path), specifier), ProjectPath.join("", specifier)]
        return candidates.lazy.compactMap { $0 }.first { paths.contains($0) && $0 != path }
    }
}
