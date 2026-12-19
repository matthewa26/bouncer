import Foundation
import BouncerCore

/// Groovy and Java: each file is a node, and an import of a class resolves to the file that declares it, in either
/// language, so a Groovy class importing a Java one (or the other way round) is an edge like any other.
///
/// A `.groovy`, `.gvy`, `.gy`, or `.java` file declares the class named after the file, in the package its `package`
/// statement names. A file without one is placed by its path under a conventional source root, a
/// `src/<source set>/groovy` or `src/<source set>/java` folder at any depth (so Gradle subprojects' roots count),
/// and is in the default package, which nothing imports, anywhere else. An import resolves to the file of the
/// class it names (`com.acme.billing.Invoice`), or of the outermost class it names a nested class or static
/// member of (`com.acme.billing.Invoice.Line`, `static com.acme.billing.Invoice.create`,
/// `static com.acme.billing.Invoice.*`). `GroovyModuleFacts` turns a package wildcard into one class import per
/// name the file uses. Imports of classes no project file declares, such as `groovy.*`, `java.*`, `spock.*`, and
/// third-party packages, resolve to nothing. `JavaModuleFacts` writes Java's imports the same way. Gradle scripts
/// and Jenkins pipelines declare no importable class; a Gradle script's imports of the project's own classes
/// (such as `buildSrc`'s) still resolve.
struct GroovyImportResolver: ImportResolver {
    /// The extensions of files that declare importable classes.
    private static let classExtensions = ["groovy", "gvy", "gy", "java"]
    /// The extensions this resolver handles: class files, Groovy shell scripts, and Gradle build scripts.
    static let extensions = classExtensions + ["gsh", "gradle"]
    /// The folders, two below a `src` folder, that hold a source set's packages.
    private static let sourceRoots: Set<String> = ["groovy", "java"]
    /// How far below a `src` folder a source root sits: `src/main/groovy`.
    private static let sourceRootDepth = 2

    /// Each qualified class name's file.
    private let classes: [String: String]

    /// Creates the resolver, reading each class file's package.
    ///
    /// - Parameters:
    ///   - paths: Every indexed file's repo-relative path.
    ///   - repoRoot: The repository root, for reading each file's `package` statement.
    init(paths: Set<String>, repoRoot: URL) {
        var classes: [String: String] = [:]
        for path in paths.sorted() where Self.classExtensions.contains((path as NSString).pathExtension.lowercased()) {
            let text = try? String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8)
            guard let name = Self.className(of: path, text: text), classes[name] == nil else { continue }
            classes[name] = path
        }
        self.classes = classes
    }

    /// The node for a Groovy file: the file itself.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The path.
    func node(of path: String) -> String { path }

    /// Resolves a class or static import, as `GroovyModuleFacts` records them.
    ///
    /// - Parameters:
    ///   - specifier: `com.acme.Invoice`, `static com.acme.Invoice.create`, or `static com.acme.Invoice.*`.
    ///   - path: The importing file.
    /// - Returns: The class's file, or `nil` for a class outside the project.
    func resolve(_ specifier: String, from path: String) -> String? {
        guard specifier.hasPrefix(GroovyImportSyntax.staticPrefix) else { return classFile(specifier) }
        let member = specifier.dropFirst(GroovyImportSyntax.staticPrefix.count)
        return member.lastIndex(of: ".").flatMap { classFile(String(member[..<$0])) }
    }

    /// Finds a class's file, or the file of the class it's nested in.
    ///
    /// - Parameter name: A qualified name, such as `com.acme.Invoice.Line`.
    /// - Returns: The file of the longest prefix naming a project class, through capitalized segments only.
    func classFile(_ name: String) -> String? {
        var segments = name.split(separator: ".")
        while segments.count > 1 {
            if let file = classes[segments.joined(separator: ".")] { return file }
            segments.removeLast()
            guard segments.last?.first?.isUppercase == true else { return nil }
        }
        return nil
    }

    /// Names the class a file declares: its package and its file name.
    ///
    /// - Parameters:
    ///   - path: The file's repo-relative path.
    ///   - text: Its contents, if readable.
    /// - Returns: `package.Name`, or `nil` for a file in the default package.
    static func className(of path: String, text: String?) -> String? {
        let package = text.flatMap(GroovyImportSyntax.package(in:)) ?? conventionalPackage(of: path)
        guard let package, !package.isEmpty else { return nil }
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        return package + "." + name
    }

    /// Reads a file's package from its folders under a conventional source root.
    ///
    /// - Parameter path: The file's repo-relative path.
    /// - Returns: The folders below the innermost `src/<source set>/groovy` or `src/<source set>/java`, joined with
    ///   `.`, or `nil` outside one.
    static func conventionalPackage(of path: String) -> String? {
        let folders = path.split(separator: "/").dropLast().map(String.init)
        let root = folders.indices.last { index in
            folders[index] == "src" && folders.indices.contains(index + sourceRootDepth)
                && sourceRoots.contains(folders[index + sourceRootDepth])
        }
        return root.map { folders[($0 + sourceRootDepth + 1)...].joined(separator: ".") }
    }
}

/// The Groovy syntax the resolver reads: the static-import prefix `GroovyModuleFacts` writes, and a file's
/// `package` statement.
enum GroovyImportSyntax {
    /// The keyword a static import's specifier keeps.
    static let staticPrefix = "static "
    /// The keyword that opens a package statement.
    private static let packageKeyword = "package "
    /// The openings of lines that may come before a package statement: comments, a shebang, and annotations.
    private static let preamble = ["//", "#!", "@", "*"]

    /// Reads a file's `package` statement: the first line that isn't blank, a comment, a shebang, or an annotation.
    ///
    /// - Parameter text: The file's contents.
    /// - Returns: The package's name, or `nil` when the file's first statement isn't one.
    static func package(in text: String) -> String? {
        var inComment = false
        for line in SourceFile.lines(of: text) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if inComment || trimmed.hasPrefix("/*") { inComment = !trimmed.contains("*/"); continue }
            if trimmed.isEmpty || preamble.contains(where: trimmed.hasPrefix) { continue }
            return packageName(trimmed)
        }
        return nil
    }

    /// Reads the name from a package statement.
    ///
    /// - Parameter line: A trimmed line.
    /// - Returns: The dotted name, or `nil` if the line isn't a package statement.
    private static func packageName(_ line: String) -> String? {
        guard line.hasPrefix(packageKeyword) else { return nil }
        let name = line.dropFirst(packageKeyword.count).drop { $0 == " " }
            .prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }
        return name.isEmpty ? nil : String(name)
    }
}
