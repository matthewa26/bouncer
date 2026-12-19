import Foundation
import SwiftTreeSitter
import BouncerCore

/// Groovy's own smells, found in one walk of a file's tree.
///
/// - `groovy-debug-print`: `println`, `print`, or `printf` (bare, or on `System.out` or `System.err`) outside test
///   code and scripts, where printing is the output: a `.gradle` or `.gsh` file, a `Jenkinsfile`, a file with no
///   class, interface, trait, or enum, or one declaring a `static main` (see `GroovyFileKind`).
/// - `groovy-eval`: `Eval.me`/`x`/`xy`/`xyz`, `GroovyShell`'s `evaluate`/`parse`/`run`, or `GroovyClassLoader`'s
///   `parseClass`, given code that isn't a plain string literal. The engine is a `new GroovyShell(…)` on the spot,
///   or a variable, field, or parameter declared with that type or created with `new` in the same file.
/// - `groovy-command-execution`: `.execute()` (no arguments, or environment and folder) on an interpolated GString,
///   a string built with `+`, a variable holding either, a variable named like a command (`cmd`, `command`), or a
///   list whose program isn't a literal or that runs a shell (`sh`, `bash`, `cmd`, …) with a non-literal argument.
///   A literal command, and a list with a literal program and variable arguments (no shell to inject into), are
///   fine.
/// - `jenkins-sh-interpolation`: an `sh`, `bat`, `powershell`, or `pwsh` step whose script (`sh "…"`, `sh("…")`,
///   or `sh(script: "…")`) interpolates `params`, or a variable an enclosing `withCredentials` binds.
struct GroovySmells: LanguageSmellExtractor {
    /// Lists a Groovy file's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        var calls: [GroovyCall] = []
        TreeWalk.forEach(tree.root) { node in
            if let call = GroovyCall(node, in: tree) { calls.append(call) }
        }
        let check = GroovySmellCheck(tree: tree)
        return calls.flatMap(check.findings(for:))
    }
}

/// What a Groovy file is for, which decides whether printing in it is a leftover.
struct GroovyFileKind {
    private static let testPath = #"(^|/)(src/[^/]*[tT]est[^/]*|tests?)/|(Spec|Test|Tests)\.groovy$"#
    private static let scriptExtensions: Set = ["gradle", "gsh"]
    /// A class, interface, trait, enum, or record declaration at the start of a line.
    private static let typeDeclaration = #"(?m)^[ \t]*(@\w+(\([^)\n]*\))?\s+)*((public|protected|private|abstract|"#
        + #"final|static|sealed)\s+)*(class|interface|trait|enum|record)\s+[A-Za-z_]"#
    private static let mainMethod = #"\bstatic\s+(void\s+|def\s+)?main\s*\("#

    /// Whether the file is test code, by its path.
    let isTestCode: Bool
    /// Whether the file is a script or program, whose prints are its output.
    let isScript: Bool

    /// Classifies one file by its path and text.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        let path = tree.file.relativePath(under: tree.context.repoRoot)
        isTestCode = path.range(of: Self.testPath, options: .regularExpression) != nil
        isScript = Self.isScript(tree.file)
    }

    /// Reports whether a file is a script by its name, or a program by declaring no type or a `static main`.
    ///
    /// - Parameter file: The file.
    /// - Returns: Whether printing is what it's for.
    private static func isScript(_ file: SourceFile) -> Bool {
        let name = file.path.lastPathComponent.lowercased()
        if scriptExtensions.contains(file.path.pathExtension.lowercased()) || name.hasPrefix("jenkinsfile") {
            return true
        }
        let text = file.contents
        return text.range(of: typeDeclaration, options: .regularExpression) == nil
            || text.range(of: mainMethod, options: .regularExpression) != nil
    }
}

/// The per-node checks behind `GroovySmells`.
struct GroovySmellCheck {
    private static let printNames: Set = ["println", "print", "printf"]
    private static let printStreams: Set = ["System.out", "System.err"]
    private static let evalMethods: Set = ["me", "x", "xy", "xyz"]
    /// The classes that compile a string into code, and their methods that do it.
    private static let engines: [String: Set<String>] = [
        "GroovyShell": ["evaluate", "parse", "run"], "GroovyClassLoader": ["parseClass"]
    ]

    private let tree: SmellTree
    private let kind: GroovyFileKind
    private let bindings: GroovyBindings
    private let commands: GroovyCommandCheck
    private let pipeline: JenkinsShellCheck

    /// Prepares the checks for one file.
    ///
    /// - Parameter tree: The parsed file.
    init(tree: SmellTree) {
        self.tree = tree
        kind = GroovyFileKind(tree: tree)
        bindings = GroovyBindings(tree: tree)
        commands = GroovyCommandCheck(tree: tree, bindings: bindings)
        pipeline = JenkinsShellCheck(tree: tree)
    }

    /// Checks one call for each smell a call can have.
    ///
    /// - Parameter call: The call.
    /// - Returns: Its findings; usually none.
    func findings(for call: GroovyCall) -> [Finding] {
        [debugPrint(call), evaluation(call), commands.finding(call), pipeline.finding(call)].compactMap { $0 }
    }

    /// Flags a print left in application code.
    ///
    /// - Parameter call: A call.
    /// - Returns: Its finding, or `nil`.
    private func debugPrint(_ call: GroovyCall) -> Finding? {
        guard Self.printNames.contains(call.name), !kind.isTestCode, !kind.isScript else { return nil }
        if let receiver = call.receiver, !Self.printStreams.contains(tree.text(of: receiver) ?? "") { return nil }
        return tree.finding("groovy-debug-print", at: call.node,
                            "Remove " + call.name + " debug output, or log it with a logger instead.")
    }

    /// Flags code compiled from a string that isn't a literal.
    ///
    /// - Parameter call: A call.
    /// - Returns: Its finding, or `nil`.
    private func evaluation(_ call: GroovyCall) -> Finding? {
        guard let (code, api) = evaluatedCode(call), !GroovyStrings.isPlain(code) else { return nil }
        return tree.finding("groovy-eval", at: call.node,
                            api + " runs a string as Groovy code, so whoever controls the string runs code here; "
                                + "call the code directly, or compile it under a SecureASTCustomizer sandbox.")
    }

    /// Finds the code argument of a call that compiles a string: `Eval`'s last argument, or an engine method's first.
    ///
    /// - Parameter call: A call.
    /// - Returns: The code and the API's name, or `nil` for any other call.
    private func evaluatedCode(_ call: GroovyCall) -> (code: Node, api: String)? {
        guard let receiver = call.receiver, let written = tree.text(of: receiver) else { return nil }
        if Self.evalMethods.contains(call.name), written.split(separator: ".").last == "Eval" {
            return call.arguments.last.map { ($0, "Eval." + call.name) }
        }
        guard let engine = engine(of: receiver), Self.engines[engine]?.contains(call.name) == true else { return nil }
        return call.arguments.first.map { ($0, engine + "." + call.name) }
    }

    /// Names the engine class an expression is: a `new GroovyShell(…)`, or a variable declared or created as one.
    ///
    /// - Parameter receiver: What a method is called on.
    /// - Returns: The class's name, or `nil` if it isn't an engine.
    private func engine(of receiver: Node) -> String? {
        if receiver.nodeType == GroovyNode.functionCall { return createdEngine(receiver) }
        guard receiver.nodeType == GroovyNode.identifier, let name = tree.text(of: receiver) else { return nil }
        let written = (bindings.types(of: name) + bindings.values(of: name)).compactMap(tree.text)
        return Self.engines.keys.sorted().first { engine in
            written.contains { $0 == engine || $0.contains(engine + "(") }
        }
    }

    /// Names the engine class a constructor call creates, as in `new GroovyShell(binding)`.
    ///
    /// - Parameter call: A call, such as `GroovyShell(binding)` under a `new`.
    /// - Returns: The class's name, or `nil` if it isn't an engine.
    private func createdEngine(_ call: Node) -> String? {
        let created = call.child(byFieldName: "function").flatMap(tree.text)
        return created.flatMap { Self.engines[$0] == nil ? nil : $0 }
    }
}
