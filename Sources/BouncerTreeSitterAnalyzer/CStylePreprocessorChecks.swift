import Foundation
import SwiftTreeSitter
import BouncerCore

/// `c-os-ifdef`: an `#ifdef`, `#ifndef`, `#if`, or `#elif` that tests an operating system, compiler, or CPU macro,
/// as in `#ifdef _WIN32` or `#if defined(__APPLE__) && _MSC_VER > 1900`, where a project tests a feature macro
/// (`HAVE_POLL`) that its build configuration sets.
///
/// `macros` lists the macros to flag (`PlatformMacros.defaults` unless set); an entry ending in `*` is a prefix,
/// as in `__MINGW*`. `extraMacros` adds to the list instead of replacing it. A macro starting with one of
/// `allowedPrefixes` (none by default) is never flagged, so `macros: ["_*", "__*"]` with `allowedPrefixes:
/// ["__STDC", "__cplusplus"]` flags every reserved macro but those. One finding per directive, at its first match.
struct PlatformConditionCheck: CStyleCheck {
    /// The directives that test a single macro by name.
    private static let namedTests: Set<String> = ["preproc_ifdef", "preproc_elifdef"]
    /// The node types the check reads.
    let nodeTypes: Set<String> = namedTests.union(["preproc_if", "preproc_elif"])
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The macros to flag.
    private let macros: PlatformMacros

    /// The rule the check enforces.
    static let ruleID = "c-os-ifdef"

    /// Reads the macro lists.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        macros = PlatformMacros(parameters: rule.parameters)
    }

    /// Flags a directive that tests a platform macro.
    ///
    /// - Parameter node: An `#if`, `#ifdef`, `#elif`, or `#elifdef` directive.
    /// - Returns: Its finding, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let name = testedNames(in: node).first(where: macros.matches) else { return nil }
        return rule.finding(at: node, "This tests the platform macro " + name + "; test a feature macro "
            + macros.featureHint + " instead.")
    }

    /// Lists the macro names a directive tests.
    ///
    /// - Parameter node: The directive.
    /// - Returns: The names, in order.
    private func testedNames(in node: Node) -> [String] {
        if Self.namedTests.contains(node.nodeType ?? "") {
            return node.child(byFieldName: "name").map { [rule.text(of: $0)] } ?? []
        }
        guard let condition = node.child(byFieldName: "condition") else { return [] }
        var names: [String] = []
        TreeWalk.forEach(condition) { if $0.nodeType == "identifier" { names.append(rule.text(of: $0)) } }
        return names
    }
}

/// The operating system, compiler, and CPU macros `c-os-ifdef` flags, as configured.
struct PlatformMacros {
    /// The macros flagged unless `macros` is set: operating systems, compilers, and CPUs.
    static let defaults = [
        "_WIN32", "_WIN64", "WIN32", "__WIN32__", "__CYGWIN__", "__MINGW32__", "__MINGW64__", "__APPLE__", "__MACH__",
        "__linux__", "__linux", "linux", "__unix__", "__unix", "unix", "__FreeBSD__", "__NetBSD__", "__OpenBSD__",
        "__DragonFly__", "__sun", "__sun__", "__hpux", "_AIX", "__ANDROID__", "__HAIKU__", "__QNX__", "__VMS",
        "__EMSCRIPTEN__", "MSDOS", "__DJGPP__", "__amigaos__", "_MSC_VER", "__GNUC__", "__clang__", "__INTEL_COMPILER",
        "__SUNPRO_C", "__BORLANDC__", "__WATCOMC__", "__TINYC__", "__i386__", "__x86_64__", "_M_IX86", "_M_X64",
        "__arm__", "__aarch64__", "_M_ARM64"
    ]
    /// The exact names flagged.
    private let names: Set<String>
    /// The prefixes flagged, from entries ending in `*`.
    private let prefixes: [String]
    /// The prefixes never flagged.
    private let allowedPrefixes: [String]

    /// Reads the configured lists.
    ///
    /// - Parameter parameters: The rule's parameters.
    init(parameters: RuleParameters) {
        let entries = parameters.stringList("macros", default: Self.defaults)
            + parameters.stringList("extraMacros", default: [])
        names = Set(entries.filter { !$0.hasSuffix("*") })
        prefixes = entries.filter { $0.hasSuffix("*") }.map { String($0.dropLast()) }
        allowedPrefixes = parameters.stringList("allowedPrefixes", default: [])
    }

    /// The feature macro the message suggests: the first allowed prefix, or `HAVE_…`.
    var featureHint: String {
        "(" + (allowedPrefixes.first ?? "HAVE_") + "…)"
    }

    /// Reports whether a macro is one to flag.
    ///
    /// - Parameter name: The macro's name.
    /// - Returns: Whether it's listed, or starts with a listed prefix, and isn't allowed.
    func matches(_ name: String) -> Bool {
        guard !allowedPrefixes.contains(where: name.hasPrefix) else { return false }
        return names.contains(name) || prefixes.contains(where: name.hasPrefix)
    }
}

/// `c-banned-format-specifier`: a conversion listed in `specifiers` inside the format of a `printf`- or
/// `scanf`-family call, as in `printf("%zu", n)` where a project's own formatter or an old C library doesn't support
/// it.
///
/// `specifiers` defaults to `["%n"]`, which writes through a pointer. An entry with a length modifier (`%zu`)
/// matches exactly; one without (`%n`) matches the conversion with any modifier (`%hn`, `%ln`). The format is the
/// call's first string-literal argument, so a wrapper such as `log_info(ctx, "%zu", n)` is read too once its name is
/// in `functions`; a format split around a macro (`"%" PRIu64`) is read piece by piece.
struct FormatSpecifierCheck: CStyleCheck {
    /// The calls whose format is read unless `functions` is set.
    private static let defaultFunctions = [
        "printf", "fprintf", "sprintf", "snprintf", "dprintf", "asprintf", "vprintf", "vfprintf", "vsprintf",
        "vsnprintf", "vdprintf", "vasprintf", "syslog", "scanf", "fscanf", "sscanf"
    ]
    /// The node types the check reads.
    let nodeTypes: Set<String> = [CNode.callExpression]
    /// The rule, as configured, with the file.
    let rule: CStyleRule
    /// The calls whose format is read.
    private let functions: Set<String>
    /// The banned conversions.
    private let banned: [String]

    /// The rule the check enforces.
    static let ruleID = "c-banned-format-specifier"

    /// Reads the calls and conversions to check.
    ///
    /// - Parameter rule: The rule, as configured, with the file.
    init(rule: CStyleRule) {
        self.rule = rule
        functions = Set(rule.parameters.stringList("functions", default: Self.defaultFunctions))
        banned = rule.parameters.stringList("specifiers", default: ["%n"])
    }

    /// Flags a call whose format uses a banned conversion.
    ///
    /// - Parameter node: A call.
    /// - Returns: Its finding, at the first banned conversion, or `nil`.
    func finding(at node: Node) -> Finding? {
        guard let callee = node.child(byFieldName: "function").map(rule.text(of:)), functions.contains(callee),
              let format = formatPieces(of: node) else { return nil }
        let used = format.flatMap(FormatConversions.list(in:))
        guard let match = used.first(where: isBanned) else { return nil }
        return rule.finding(at: node, callee + "() uses the banned format conversion " + match + ".")
    }

    /// Reads the string pieces of a call's first string-literal argument.
    ///
    /// - Parameter call: A call.
    /// - Returns: Each literal's text, or `nil` when no argument is a string literal.
    private func formatPieces(of call: Node) -> [String]? {
        let arguments = call.child(byFieldName: "arguments").map(TreeWalk.namedChildren) ?? []
        guard let format = arguments.first(where: { ["string_literal", "concatenated_string"].contains($0.nodeType) })
        else { return nil }
        guard format.nodeType == "concatenated_string" else { return [rule.text(of: format)] }
        return TreeWalk.namedChildren(format).filter { $0.nodeType == "string_literal" }.map(rule.text(of:))
    }

    /// Reports whether a conversion is banned.
    ///
    /// - Parameter conversion: A conversion as written, such as `%zu`, without flags, width, or precision.
    /// - Returns: Whether an entry matches it exactly, or matches its conversion letter.
    private func isBanned(_ conversion: String) -> Bool {
        banned.contains { $0 == conversion || ($0.count == 2 && $0.last == conversion.last) }
    }
}

/// Reads the conversions in a `printf` or `scanf` format.
enum FormatConversions {
    /// One conversion: `%`, flags, width, precision, then the length modifier and conversion letter it captures.
    private static let pattern = try? NSRegularExpression(
        pattern: #"%[-+ #0']*(?:\*|[0-9]+)?(?:\.(?:\*|[0-9]+)?)?((?:hh|h|ll|l|j|z|t|L|q|I64|I32|I)?[A-Za-z%])"#
    )

    /// Lists a format's conversions, each as `%` with its length modifier and letter; `%%` isn't one.
    ///
    /// - Parameter format: A string literal's text.
    /// - Returns: The conversions, in order, such as `["%zu", "%s"]`.
    static func list(in format: String) -> [String] {
        let text = format as NSString
        let matches = pattern?.matches(in: format, range: NSRange(location: 0, length: text.length)) ?? []
        return matches.map { "%" + text.substring(with: $0.range(at: 1)) }.filter { $0 != "%%" }
    }
}
