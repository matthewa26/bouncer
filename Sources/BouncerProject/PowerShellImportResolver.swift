/// PowerShell: each script and module is a node, and a dot-sourced script or a module imported by path, as
/// `PowerShellModuleFacts` records it, resolves to that file, from the loading file's folder first and then from the
/// repository root, as a shell's `source` does. A module imported by its folder (`Import-Module ./Tools`) resolves to
/// the folder's `Tools.psm1` or `Tools.psd1`, and a path without an extension to its `.psm1` or `.ps1`. A path that
/// names no indexed file resolves to nothing.
enum PowerShellImportResolver {
    /// The extensions this resolver handles.
    static let extensions = ["ps1", "psm1", "psd1"]

    /// Creates the resolver over the project's files.
    ///
    /// - Parameter paths: Every indexed file's repo-relative path.
    /// - Returns: A shell resolver that tries PowerShell's spellings of each path.
    static func make(paths: Set<String>) -> ImportResolver {
        ShellImportResolver(paths: paths, spellings: spellings)
    }

    /// Lists the files a loaded path may name: the path itself, then with a module's or script's extension, then a
    /// module folder's own `.psm1` or `.psd1`.
    ///
    /// - Parameter base: The joined path.
    /// - Returns: The candidates, most specific first.
    @Sendable private static func spellings(_ base: String) -> [String] {
        let folder = base.split(separator: "/").last.map(String.init) ?? base
        return [base, base + ".psm1", base + ".ps1", "\(base)/\(folder).psm1", "\(base)/\(folder).psd1"]
    }
}
