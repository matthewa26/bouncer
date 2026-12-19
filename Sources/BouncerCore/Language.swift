import Foundation

/// A source language Bouncer can analyze.
///
/// Swift, Python, Go, TypeScript, JavaScript, Objective-C, Rust, PHP, Groovy, bash, and zsh are analyzed
/// through a real syntax tree (zsh falls back to heuristics where the bash grammar can't read it). Every other
/// case is analyzed heuristically, and `.other` exists so a file in an unrecognized language is still given a
/// best-effort pass instead of being skipped outright.
public enum Language: Hashable, Sendable {
    case swift
    case python
    case zsh
    case bash
    /// PowerShell scripts, modules, and module manifests and other data files (`.ps1`, `.psm1`, `.psd1`).
    case powershell
    case typescript
    case javascript
    case cpp
    case java
    case go
    case sql
    case c
    /// Objective-C and Objective-C++ (`.m`, `.mm`, and `.h` headers that use Objective-C syntax).
    case objc
    /// Rust (`.rs`).
    case rust
    /// PHP, including PHP mixed with HTML (`.php`, `.phtml`).
    case php
    /// Groovy, including Gradle build scripts and Jenkins pipelines (`.groovy`, `.gradle`, `.gvy`, `.gy`, `.gsh`,
    /// and files named `Jenkinsfile`).
    case groovy
    case other(String)
}

extension Language {
    /// The language each recognized file extension maps to.
    private static let byExtension: [String: Language] = [
        "swift": .swift, "py": .python, "zsh": .zsh, "sh": .bash, "bash": .bash,
        "ps1": .powershell, "psm1": .powershell, "psd1": .powershell,
        "ts": .typescript, "tsx": .typescript, "mts": .typescript, "cts": .typescript,
        "js": .javascript, "jsx": .javascript, "mjs": .javascript, "cjs": .javascript,
        "cpp": .cpp, "cc": .cpp, "cxx": .cpp, "hpp": .cpp, "hh": .cpp,
        "java": .java, "go": .go, "sql": .sql, "c": .c, "h": .c, "m": .objc, "mm": .objc,
        "rs": .rust, "php": .php, "phtml": .php,
        "groovy": .groovy, "gradle": .groovy, "gvy": .groovy, "gy": .groovy, "gsh": .groovy
    ]

    /// Files with no telling extension that are written in a language, by name: a Jenkins pipeline is Groovy.
    private static let byFileName: [String: Language] = ["jenkinsfile": .groovy]

    /// Line openings that only Objective-C uses, which make a `.h` header Objective-C rather than C.
    private static let objcHeaderMarkers = [
        "@interface", "@protocol", "@class", "@import", "#import", "NS_ASSUME_NONNULL_BEGIN", "@property"
    ]

    /// Line openings that only C++ uses, which make a `.h` header that isn't Objective-C C++ rather than C.
    private static let cppHeaderMarkers = [
        "namespace ", "template <", "template<", "class ", "public:", "private:", "protected:", "using namespace "
    ]

    /// Maps a file extension (without the leading dot) to the language that owns it.
    ///
    /// - Parameter fileExtension: The file's extension, case-insensitive.
    /// - Returns: The matching `Language`, or `.other` with the extension preserved.
    public static func from(fileExtension: String) -> Language {
        byExtension[fileExtension.lowercased()] ?? .other(fileExtension)
    }

    /// Maps a file to its language by its name or extension, without reading it.
    ///
    /// - Parameter url: The file.
    /// - Returns: The file's language, as `from(fileExtension:)` maps its extension when its name isn't known.
    public static func from(file url: URL) -> Language {
        byFileName[url.lastPathComponent.lowercased()] ?? from(fileExtension: url.pathExtension)
    }

    /// Maps a file to its language by its name or extension, reading its contents where the extension is ambiguous.
    ///
    /// - Parameters:
    ///   - url: The file.
    ///   - contents: The file's text.
    /// - Returns: The file's language, as `from(fileExtension:contents:)` maps it when its name isn't known, or for a
    ///   file with no extension whose `#!` line runs a shell, that shell (see `shebangShell(_:)`).
    public static func from(file url: URL, contents: String) -> Language {
        if let language = byFileName[url.lastPathComponent.lowercased()] { return language }
        guard url.pathExtension.isEmpty, let shell = shebangShell(contents) else {
            return from(fileExtension: url.pathExtension, contents: contents)
        }
        return shell
    }

    /// A `#!` line that runs a shell, directly (`#!/bin/bash`) or through `env` (`#!/usr/bin/env zsh`), capturing
    /// the shell's name.
    private static let shebang = #"\A#![ \t]*(?:\S*/)?(?:env[ \t]+(?:-\S*[ \t]+)*)?"#
        + #"(?:\S*/)?(sh|bash|dash|ksh|zsh)(?=\s|\z)"#

    /// Reads the shell a script's `#!` line runs: zsh is zsh, and `sh`, `bash`, `dash`, and `ksh` read as bash.
    ///
    /// - Parameter contents: The file's text.
    /// - Returns: The shell's language, or `nil` if the file doesn't start with a shell's `#!` line.
    static func shebangShell(_ contents: String) -> Language? {
        let head = String(contents.prefix { $0 != "\n" })
        guard let match = head.range(of: shebang, options: .regularExpression) else { return nil }
        return head[match].hasSuffix("zsh") ? .zsh : .bash
    }

    /// Maps a file to its language by extension, reading its contents where the extension is ambiguous.
    ///
    /// A `.h` header is shared by C, C++, and Objective-C, so one that opens a line with an Objective-C
    /// directive (`@interface`, `#import`, `NS_ASSUME_NONNULL_BEGIN`, …) is Objective-C, one that opens a line with
    /// a C++ declaration (`namespace`, `template`, `class`, an access section) is C++, and any other is C.
    /// Every other extension maps exactly as `from(fileExtension:)` maps it.
    ///
    /// - Parameters:
    ///   - fileExtension: The file's extension, case-insensitive.
    ///   - contents: The file's text.
    /// - Returns: The file's language.
    public static func from(fileExtension: String, contents: String) -> Language {
        let language = from(fileExtension: fileExtension)
        guard language == .c, fileExtension.lowercased() == "h" else { return language }
        if isObjectiveCHeader(contents) { return .objc }
        return opensLine(of: contents, withAnyOf: cppHeaderMarkers) ? .cpp : .c
    }

    /// Reports whether a header's text uses Objective-C: a line that starts with one of its directives.
    ///
    /// - Parameter contents: The header's text.
    /// - Returns: Whether any line opens with an Objective-C marker.
    static func isObjectiveCHeader(_ contents: String) -> Bool {
        contents.split(whereSeparator: \.isNewline).contains { line in
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            return objcHeaderMarkers.contains { trimmed.hasPrefix($0) }
        }
    }
}

extension Language {
    /// Reports whether any line of a text, less its indentation, starts with one of some markers.
    ///
    /// - Parameters:
    ///   - contents: The text.
    ///   - markers: The openings to look for.
    /// - Returns: Whether a line opens with one.
    static func opensLine(of contents: String, withAnyOf markers: [String]) -> Bool {
        contents.split(whereSeparator: \.isNewline).contains { line in
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            return markers.contains { trimmed.hasPrefix($0) }
        }
    }
}
