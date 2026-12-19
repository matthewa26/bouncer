import Foundation

/// Finds versions in a Maven `pom.xml` that don't pin one release.
///
/// Every `<version>` of a `<dependency>`, `<plugin>`, `<extension>`, or `<parent>` is read, in `<dependencies>`,
/// `<dependencyManagement>`, and `<build>` alike. A version range (`[1.0,2.0)`, `[1.0,)`) or `LATEST`/`RELEASE`
/// resolves to whatever is newest when the build runs, and Maven has no lockfile to pin it. A `-SNAPSHOT` is flagged
/// only when the project builds a release: its own `<version>`, or else its parent's, isn't a snapshot. A version
/// written as a `${property}` is checked as the value the same pom's `<properties>` give it; one from a property the
/// pom doesn't set (a parent's, or one passed with `-D`) isn't judged, and neither is a dependency with no version,
/// which a parent or an imported BOM manages. Comments (`<!-- … -->`) are skipped.
enum MavenPins {
    /// Lists the pom's unpinned versions.
    ///
    /// - Parameter contents: The pom's text.
    /// - Returns: The problems.
    static func problems(in contents: String) -> [PinProblem] {
        let document = MavenDocument(contents)
        let judge = MavenJudge(properties: document.properties, isRelease: document.isRelease)
        return document.versions.compactMap(judge.problem)
    }
}

/// One `<version>` a pom pins something with.
struct MavenVersion: Equatable {
    /// What it versions, as the finding names it: `Dependency`, `Plugin`, `Extension`, or `Parent`.
    let kind: String
    /// The `groupId:artifactId` it versions, or just the artifact without a group.
    let name: String
    /// The version as written.
    let version: String
    /// The `<version>` tag's 1-indexed line.
    let line: Int
}

/// The parts of a pom the pin check reads: its properties, its own and its parent's version, and every versioned
/// dependency, plugin, extension, and parent.
struct MavenDocument {
    /// The elements whose `<version>` pins an artifact, mapped to how a finding names them.
    private static let owners = ["dependency": "Dependency", "plugin": "Plugin", "extension": "Extension",
                                 "parent": "Parent"]
    private static let version = "version"
    private static let coordinates: Set = ["groupId", "artifactId", version]
    private static let tag = try? NSRegularExpression(pattern: #"<(/?)([A-Za-z_][\w.:-]*)[^>]*?(/?)>"#)
    private static let comment = try? NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#)
    private static let projectPath = ["project"]
    private static let snapshot = "-SNAPSHOT"

    /// The `<properties>` the pom sets, by name.
    private(set) var properties: [String: String] = [:]
    /// The versioned artifacts, in order.
    private(set) var versions: [MavenVersion] = []
    private var projectVersion: String?
    private var parentVersion: String?
    /// The open elements, outermost first, each with the line and offset its content starts at.
    private var open: [(name: String, line: Int, start: Int)] = []
    /// The coordinates read so far for each open dependency, plugin, extension, or parent.
    private var pending: [[String: (value: String, line: Int)]] = []

    /// Reads a pom.
    ///
    /// - Parameter contents: The pom's text.
    init(_ contents: String) {
        let text = Self.withoutComments(contents) as NSString
        let lines = MavenLines(text)
        for match in Self.tag?.matches(in: text as String, range: NSRange(location: 0, length: text.length)) ?? [] {
            visit(match, in: text, lines: lines)
        }
    }

    /// Whether the project builds a release: its own version, or else its parent's, is set and isn't a snapshot.
    var isRelease: Bool {
        guard let version = projectVersion ?? parentVersion else { return false }
        return !version.hasSuffix(Self.snapshot) && !version.contains("$")
    }

    /// Blanks out comments, keeping their line breaks so lines still count right.
    ///
    /// - Parameter contents: The pom's text.
    /// - Returns: The text with each comment's other characters turned to spaces.
    private static func withoutComments(_ contents: String) -> String {
        var text = contents
        let ranges = comment?.matches(in: contents, range: NSRange(contents.startIndex..., in: contents)) ?? []
        for match in ranges.reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            let blanked: [Character] = text[range].map { $0 == "\n" ? "\n" : " " }
            text.replaceSubrange(range, with: String(blanked))
        }
        return text
    }

    /// Handles one tag: opens an element, or closes one and records what it held.
    ///
    /// - Parameters:
    ///   - match: The tag's match, with its closing slash, name, and self-closing slash captured.
    ///   - text: The pom's text.
    ///   - lines: Finds an offset's line.
    private mutating func visit(_ match: NSTextCheckingResult, in text: NSString, lines: MavenLines) {
        let name = text.substring(with: match.range(at: 2))
        guard match.range(at: 3).length == 0 else { return }
        guard match.range(at: 1).length > 0 else {
            return openElement(name, line: lines.line(at: match.range.location), start: match.range.upperBound)
        }
        guard let element = open.popLast(), element.name == name else { return }
        let value = text.substring(with: NSRange(location: element.start, length: match.range.location - element.start))
        close(name, value: value.trimmingCharacters(in: .whitespacesAndNewlines), line: element.line)
    }

    /// Opens an element, and starts collecting coordinates for a dependency, plugin, extension, or parent.
    ///
    /// - Parameters:
    ///   - name: The element's name.
    ///   - line: The line its opening tag is on.
    ///   - start: The offset its content starts at.
    private mutating func openElement(_ name: String, line: Int, start: Int) {
        open.append((name, line, start))
        if Self.owners[name] != nil { pending.append([:]) }
    }

    /// Records a closed element: a property, the project's or parent's version, an artifact's coordinate, or a
    /// whole versioned artifact.
    ///
    /// - Parameters:
    ///   - name: The element's name.
    ///   - value: Its text content, trimmed.
    ///   - line: The line its opening tag is on.
    private mutating func close(_ name: String, value: String, line: Int) {
        let parents = open.map(\.name)
        if parents == Self.projectPath + ["properties"] { properties[name] = value }
        if name == Self.version, parents == Self.projectPath { projectVersion = value }
        if name == Self.version, parents == Self.projectPath + ["parent"] { parentVersion = value }
        if Self.coordinates.contains(name), let owner = parents.last, Self.owners[owner] != nil, !pending.isEmpty {
            pending[pending.count - 1][name] = (value, line)
        }
        if let kind = Self.owners[name], let coordinates = pending.popLast() { addVersion(kind, coordinates) }
    }

    /// Records an artifact that has a version.
    ///
    /// - Parameters:
    ///   - kind: How a finding names it.
    ///   - coordinates: Its `groupId`, `artifactId`, and `version`, with their lines.
    private mutating func addVersion(_ kind: String, _ coordinates: [String: (value: String, line: Int)]) {
        guard let version = coordinates[Self.version], let artifact
 = coordinates["artifactId"]?.value else { return }
        let name = coordinates["groupId"].map { $0.value + ":" + artifact } ?? artifact
        versions.append(MavenVersion(kind: kind, name: name, version: version.value, line: version.line))
    }
}

/// Finds the line an offset into a text is on.
struct MavenLines {
    /// The offset each line after the first starts at.
    private let starts: [Int]

    /// Indexes a text's line breaks.
    ///
    /// - Parameter text: The text.
    init(_ text: NSString) {
        var starts: [Int] = []
        for offset in 0..<text.length where text.character(at: offset) == UInt16(UInt8(ascii: "\n")) {
            starts.append(offset + 1)
        }
        self.starts = starts
    }

    /// Finds an offset's line.
    ///
    /// - Parameter offset: A UTF-16 offset into the text.
    /// - Returns: Its 1-indexed line.
    func line(at offset: Int) -> Int {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return low + 1
    }
}

/// Judges a pom's versions against its properties and whether it builds a release.
struct MavenJudge {
    private static let property = TextMatching.regex(#"^\$\{([^}]+)\}$"#)
    private static let newest: Set = ["LATEST", "RELEASE"]
    private static let snapshot = "-SNAPSHOT"

    /// The pom's `<properties>`.
    let properties: [String: String]
    /// Whether the project builds a release, where a snapshot dependency is a problem.
    let isRelease: Bool

    /// Explains why one version isn't reproducible.
    ///
    /// - Parameter entry: A versioned artifact.
    /// - Returns: The problem, or `nil` for a pinned version or one from a property the pom doesn't set.
    func problem(_ entry: MavenVersion) -> PinProblem? {
        guard let version = resolved(entry.version), let reason = reason(for: version) else { return nil }
        let shown = version == entry.version ? "\"\(version)\"" : "\"\(version)\" (from \(entry.version))"
        return PinProblem(line: entry.line, message: "\(entry.kind) \"\(entry.name)\" is \(shown), which \(reason)")
    }

    /// Resolves a version written as one `${property}` the pom sets.
    ///
    /// - Parameter version: The version as written.
    /// - Returns: The version, or `nil` if it depends on a property the pom doesn't set.
    private func resolved(_ version: String) -> String? {
        guard version.contains("${") else { return version }
        guard let name = TextMatching.captures(Self.property, Substring(version)).first?[1],
              let value = properties[name], !value.contains("${") else { return nil }
        return value
    }

    /// Explains why a version isn't reproducible.
    ///
    /// - Parameter version: The resolved version.
    /// - Returns: The explanation, or `nil` for a pinned one.
    private func reason(for version: String) -> String? {
        if Self.newest.contains(version) || Self.isRange(version) {
            return "resolves to whatever is newest when the build runs; declare an exact version."
        }
        guard isRelease, version.hasSuffix(Self.snapshot) else { return nil }
        return "is a snapshot that changes under the same version, in a release build; depend on a release."
    }

    /// Reports whether a version is a range, such as `[1.0,2.0)` or `[1.0,)`; `[1.0]` pins one version.
    ///
    /// - Parameter version: The version.
    /// - Returns: Whether Maven picks the version at build time.
    private static func isRange(_ version: String) -> Bool {
        version.first.map { "[(".contains($0) } == true && version.contains(",")
    }
}
