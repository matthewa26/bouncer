import Foundation

/// C and C++: a header and its source (`list.h` beside `list.c`) are one node, named by their shared path without
/// an extension, as Objective-C's are, so `a.h` including `b.h` while `b.h` includes `a.h` is a cycle.
///
/// A quoted `#include "util/log.h"` resolves beside the including file, then under an `include/` or `src/` folder
/// or at the top of each folder above it, up to the repository root, then anywhere in the project when only one
/// file has that path suffix. An angle-bracket `#include <stdio.h>` is the system's or a package's. A `.h` header
/// may be Objective-C, so its angle-bracket, `@import`, and generated `-Swift.h` imports go to the Objective-C
/// resolver.
struct CImportResolver: ImportResolver {
    /// The extensions this resolver handles: C's, C++'s, and the `.h` headers all three languages share.
    static let extensions = ["c", "cc", "cpp", "cxx", "hpp", "hh", "hxx", "h"]
    /// The folders an include is commonly resolved against.
    private static let includeRoots = ["include", "src"]

    private let paths: Set<String>
    /// Every C and C++ file, keyed by its file name, for resolving a quoted include repo-wide.
    private let byFileName: [String: [String]]
    /// Resolves an Objective-C header's imports, and names every node the way it does.
    private let objc: ObjCImportResolver

    /// Creates the resolver over the project's files.
    ///
    /// - Parameter paths: Every indexed file's repo-relative path.
    init(paths: Set<String>) {
        self.paths = paths
        objc = ObjCImportResolver(paths: paths)
        let cFamily = paths.filter { Self.extensions.contains(($0 as NSString).pathExtension.lowercased()) }
        byFileName = Dictionary(grouping: cFamily.sorted()) { ($0 as NSString).lastPathComponent }
    }

    /// The node for a C or C++ file: its header-and-source pair.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The path without its extension, as the Objective-C resolver names it.
    func node(of path: String) -> String {
        objc.node(of: path)
    }

    /// Resolves an `#include` to the project node it refers to.
    ///
    /// - Parameters:
    ///   - specifier: `util/log.h`, or `<stdio.h>`, as `CModuleFacts` records them.
    ///   - path: The including file.
    /// - Returns: The included node, or `nil` for a system or package header.
    func resolve(_ specifier: String, from path: String) -> String? {
        let isHeader = (path as NSString).pathExtension.lowercased() == "h"
        if specifier.hasPrefix("<") || specifier.hasPrefix("@") || specifier.hasSuffix("-Swift.h") {
            return isHeader ? objc.resolve(specifier, from: path) : nil
        }
        return localHeader(specifier, from: path).map(node(of:))
    }

    /// Finds a quoted header: beside the including file, under an include root or at the top of each folder above
    /// it, else the one C or C++ file with that path suffix.
    ///
    /// - Parameters:
    ///   - header: The quoted path.
    ///   - path: The including file.
    /// - Returns: The header's path, or `nil` if none, or several, match.
    private func localHeader(_ header: String, from path: String) -> String? {
        let candidates = Self.searchFolders(from: path).compactMap { ProjectPath.join($0, header) }
        return candidates.first(where: paths.contains) ?? uniqueFile(endingWith: header)
    }

    /// Lists the folders an include is looked up in, nearest first: the including file's own, then for it and
    /// each folder above it, its `include/` and `src/` folders and the folder itself.
    ///
    /// - Parameter path: The including file.
    /// - Returns: The folders, repo-relative.
    private static func searchFolders(from path: String) -> [String] {
        var folder = ProjectPath.directory(of: path), folders = [folder]
        while true {
            folders += includeRoots.map { ProjectPath.join(folder, $0) ?? $0 } + [folder]
            guard !folder.isEmpty else { return folders }
            folder = ProjectPath.directory(of: folder)
        }
    }

    /// Finds the one C or C++ file whose path ends in a header path, on a folder boundary.
    ///
    /// - Parameter suffix: The header path, such as `log.h` or `util/log.h`.
    /// - Returns: The file, or `nil` if none or several match.
    private func uniqueFile(endingWith suffix: String) -> String? {
        let name = (suffix as NSString).lastPathComponent
        let candidates = (byFileName[name] ?? []).filter { $0 == suffix || $0.hasSuffix("/" + suffix) }
        return candidates.count == 1 ? candidates.first : nil
    }
}
