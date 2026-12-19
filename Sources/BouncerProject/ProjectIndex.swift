import BouncerCore

/// One resolved import between two project nodes, with where it's written.
public struct ImportEdge: Sendable, Equatable {
    public let from: String
    public let to: String
    public let file: String
    public let line: Int
    public let specifier: String
    /// The names imported, as in `ImportFact.names`.
    public let names: [String]
}

/// The project's dependency graph: one node per file (TS/JS, Python), Swift target, or Go package, and
/// an edge for each import that resolves to another node in the project.
public struct ProjectIndex: Sendable {
    public let facts: [String: FileFacts]
    public let edges: [ImportEdge]
    /// Each file's node.
    public let nodeOfFile: [String: String]
    /// Each node's outgoing edges.
    public let edgesFrom: [String: [ImportEdge]]
    /// Each node's files, sorted by path.
    public let filesOfNode: [String: [String]]
    /// Each node's distinct project dependencies.
    public let dependencies: [String: Set<String>]
    /// Each node's distinct dependents: the nodes that import it.
    public let dependents: [String: Set<String>]
    /// Each importing file's first line with a project import.
    let firstImportLine: [String: Int]

    /// Builds the index from every indexed file's facts.
    ///
    /// - Parameters:
    ///   - facts: Every indexed file's facts.
    ///   - resolvers: Resolves each language's imports; files with no resolver are left out.
    public init(facts: [FileFacts], resolvers: ImportResolvers) {
        self.facts = Dictionary(facts.map { ($0.path, $0) }) { first, _ in first }
        nodeOfFile = Self.nodes(of: facts, resolvers: resolvers)
        edges = facts.flatMap { Self.edges(of: $0, resolvers: resolvers) }
        edgesFrom = Dictionary(grouping: edges, by: \.from)
        filesOfNode = Self.files(of: nodeOfFile)
        dependencies = edgesFrom.mapValues { Set($0.map(\.to)) }
        dependents = Dictionary(grouping: edges, by: \.to).mapValues { Set($0.map(\.from)) }
        firstImportLine = Self.firstLines(of: edges)
    }

    /// Finds each file's node.
    ///
    /// - Parameters:
    ///   - facts: Every indexed file's facts.
    ///   - resolvers: The language resolvers; files with no resolver are left out.
    /// - Returns: Each file's node.
    private static func nodes(of facts: [FileFacts], resolvers: ImportResolvers) -> [String: String] {
        Dictionary(
            facts.compactMap { fact in resolvers.resolver(for: fact.path).map { (fact.path, $0.node(of: fact.path)) } }
        ) { first, _ in first }
    }

    /// Groups files by node.
    ///
    /// - Parameter nodeOfFile: Each file's node.
    /// - Returns: Each node's files, sorted by path.
    private static func files(of nodeOfFile: [String: String]) -> [String: [String]] {
        Dictionary(grouping: nodeOfFile.sorted { $0.key < $1.key }, by: \.value).mapValues { $0.map(\.key) }
    }

    /// Finds each importing file's first line with a project import.
    ///
    /// - Parameter edges: The resolved imports.
    /// - Returns: Each file's lowest import line.
    private static func firstLines(of edges: [ImportEdge]) -> [String: Int] {
        edges.reduce(into: [:]) { lines, edge in lines[edge.file] = min(lines[edge.file] ?? edge.line, edge.line) }
    }

    /// Resolves one file's imports into edges.
    ///
    /// - Parameters:
    ///   - fact: The file's facts.
    ///   - resolvers: The language resolvers.
    /// - Returns: An edge per import that resolves to a different node in the project.
    private static func edges(of fact: FileFacts, resolvers: ImportResolvers) -> [ImportEdge] {
        guard let resolver = resolvers.resolver(for: fact.path) else { return [] }
        let from = resolver.node(of: fact.path)
        return fact.module.imports.compactMap { item in
            guard let to = resolver.resolve(item.specifier, from: fact.path), to != from else { return nil }
            return ImportEdge(
                from: from, to: to, file: fact.path, line: item.line, specifier: item.specifier, names: item.names
            )
        }
    }
}
