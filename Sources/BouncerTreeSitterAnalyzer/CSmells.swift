import SwiftTreeSitter
import BouncerCore

/// C's and C++'s own smells, found in one walk of a file's tree.
///
/// - `c-command-injection`: `system(…)` or `popen(…)` (or `std::system`, `_popen`) given a command that isn't a
///   string literal, so whatever builds the command decides what the shell runs. `system(NULL)`, which only asks
///   whether a shell exists, and an all-caps macro, which names a constant, aren't flagged.
/// - `c-format-string`: a `printf`-family call (`printf`, `fprintf`, `dprintf`, `sprintf`, `snprintf`, `syslog`)
///   whose format is the last argument and isn't a string literal, as in `printf(message)`: a `%n` or `%s` in the
///   text reads or writes memory. A format followed by its own arguments is a wrapper passing its format along, and
///   a macro or a translation lookup (`_("…")`, `gettext("…")`) holds a literal, so those aren't flagged.
///
/// The opt-in style rules (`CStyleSmells`) run in the same pass.
struct CSmells: LanguageSmellExtractor {
    /// The commands that run a string through the shell, mapped to the argument holding it.
    private static let shellCalls: [String: Int] = ["system": 0, "popen": 0, "_popen": 0, "std::system": 0]
    /// The `printf` family, mapped to the argument holding the format.
    private static let formatCalls: [String: Int] = [
        "printf": 0, "std::printf": 0, "fprintf": 1, "std::fprintf": 1, "dprintf": 1, "sprintf": 1,
        "std::sprintf": 1, "snprintf": 2, "std::snprintf": 2, "syslog": 1
    ]
    /// Arguments that are literals, or as good as one.
    private static let literalTypes: Set<String> = ["string_literal", "concatenated_string", "raw_string_literal"]
    /// Calls that look up a translated literal.
    private static let translationCalls: Set<String> = ["_", "gettext", "dgettext", "N_", "tr"]
    /// The arguments that only ask whether a shell exists.
    private static let nullArguments: Set<String> = ["NULL", "nullptr", "0"]

    /// Lists a C or C++ file's smells.
    ///
    /// - Parameter tree: The parsed file.
    /// - Returns: One finding per smell whose rule is enabled.
    func findings(in tree: SmellTree) -> [Finding] {
        var findings: [Finding] = []
        TreeWalk.forEach(tree.root) { node in
            guard node.nodeType == CNode.callExpression, let finding = finding(at: node, tree: tree) else { return }
            findings.append(finding)
        }
        return findings + CStyleSmells.findings(in: tree)
    }

    /// Checks one call for a command built at runtime or a format that isn't a literal.
    ///
    /// - Parameters:
    ///   - call: A call expression.
    ///   - tree: The parsed file.
    /// - Returns: Its finding, or `nil`.
    private func finding(at call: Node, tree: SmellTree) -> Finding? {
        guard let callee = call.child(byFieldName: "function").flatMap(tree.text(of:)),
              let arguments = call.child(byFieldName: "arguments").map(TreeWalk.namedChildren) else { return nil }
        if runsBuiltCommand(callee, arguments: arguments, tree: tree) {
            return tree.finding("c-command-injection", at: call, callee + "() runs a command built at runtime "
                + "through the shell; run the program directly (execv) with an argument array.")
        }
        guard usesBuiltFormat(callee, arguments: arguments, tree: tree) else { return nil }
        return tree.finding("c-format-string", at: call, callee + "() uses text that isn't a literal as its "
            + "format, so a % in it reads or writes memory; pass it as an argument: \"%s\".")
    }

    /// Reports whether a call hands the shell a command that isn't constant, other than `system(NULL)`.
    ///
    /// - Parameters:
    ///   - callee: The called function.
    ///   - arguments: The call's arguments.
    ///   - tree: The parsed file.
    /// - Returns: Whether it runs a command built at runtime.
    private func runsBuiltCommand(_ callee: String, arguments: [Node], tree: SmellTree) -> Bool {
        guard let index = Self.shellCalls[callee], let command = arguments.dropFirst(index).first else { return false }
        return !isConstant(command, tree: tree) && !Self.nullArguments.contains(tree.text(of: command) ?? "")
    }

    /// Reports whether a `printf`-family call's last argument is its format, and that format isn't constant.
    ///
    /// - Parameters:
    ///   - callee: The called function.
    ///   - arguments: The call's arguments.
    ///   - tree: The parsed file.
    /// - Returns: Whether it formats text built at runtime.
    private func usesBuiltFormat(_ callee: String, arguments: [Node], tree: SmellTree) -> Bool {
        guard let index = Self.formatCalls[callee], arguments.count == index + 1, let format = arguments.last else {
            return false
        }
        return !isConstant(format, tree: tree)
    }

    /// Reports whether an argument holds a constant: a string literal, an all-caps macro, or a translation lookup.
    ///
    /// - Parameters:
    ///   - argument: The argument.
    ///   - tree: The parsed file.
    /// - Returns: Whether it's constant text.
    private func isConstant(_ argument: Node, tree: SmellTree) -> Bool {
        let type = argument.nodeType ?? ""
        if Self.literalTypes.contains(type) { return true }
        if type == "identifier", let name = tree.text(of: argument) {
            return name.contains { $0.isLetter } && !name.contains { $0.isLowercase }
        }
        guard type == CNode.callExpression,
              let callee = argument.child(byFieldName: "function").flatMap(tree.text(of:)) else { return false }
        return Self.translationCalls.contains(callee)
    }
}
