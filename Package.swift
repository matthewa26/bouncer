// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bouncer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "bouncer", targets: ["BouncerCLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-syntax", from: "604.0.0"),
        .package(url: "https://github.com/apple/swift-docc-plugin", from: "1.3.0"),
        // Upstream removed its 0.25.0 tag and versions this package as 0.x (0.10.0 contains the commit 0.25.0 named).
        .package(url: "https://github.com/tree-sitter/swift-tree-sitter", from: "0.10.0"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-go", from: "0.25.0"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-c", exact: "0.24.2"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-bash", exact: "0.25.1"),
        // C++'s last release still depends on ChimeHQ's SwiftTreeSitter, so it's pinned to a later commit that doesn't.
        .package(
            url: "https://github.com/tree-sitter/tree-sitter-cpp", revision: "c009222808634c1014f82438d4883753516a2c24"
        ),
        // SQL's generated parser is only published on its gh-pages branch, so it's pinned to a commit there.
        .package(
            url: "https://github.com/DerekStride/tree-sitter-sql", revision: "2d088525f3f986108d969dab526a0d7129281e24"
        ),
        // The Groovy grammar has no releases, so it's pinned to a commit.
        .package(
            url: "https://github.com/murtaza64/tree-sitter-groovy", revision: "2a6ddd558b6aa39c5b77d8db9fe9baf817486b2c"
        ),
        .package(url: "https://github.com/tuist/XcodeProj", from: "9.17.8")
    ],
    targets: [
        .target(name: "BouncerCore"),
        .target(name: "BouncerRules", dependencies: ["BouncerCore"]),
        .target(
            name: "BouncerSwiftAnalyzer",
            dependencies: [
                "BouncerCore",
                "BouncerRules",
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax")
            ]
        ),
        .target(name: "BouncerHeuristicAnalyzer", dependencies: ["BouncerCore", "BouncerRules"]),
        .target(
            name: "CTreeSitterPython",
            cSettings: [.headerSearchPath(".")]
        ),
        .target(
            name: "CTreeSitterTypeScript",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("typescript/src")]
        ),
        .target(
            name: "CTreeSitterTSX",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("tsx/src")]
        ),
        .target(
            name: "CTreeSitterJavaScript",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "CTreeSitterObjC",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "CTreeSitterRust",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "CTreeSitterPowerShell",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "CTreeSitterJava",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "CTreeSitterPHP",
            exclude: ["LICENSE", "NOTICE.md"],
            cSettings: [.headerSearchPath("php/src")]
        ),
        .target(
            name: "BouncerTreeSitterAnalyzer",
            dependencies: [
                "BouncerCore",
                "BouncerRules",
                "CTreeSitterPython",
                "CTreeSitterTypeScript",
                "CTreeSitterTSX",
                "CTreeSitterJavaScript",
                "CTreeSitterObjC",
                "CTreeSitterRust",
                "CTreeSitterPHP",
                "CTreeSitterJava",
                "CTreeSitterPowerShell",
                .product(name: "SwiftTreeSitter", package: "swift-tree-sitter"),
                .product(name: "TreeSitterGo", package: "tree-sitter-go"),
                .product(name: "TreeSitterGroovy", package: "tree-sitter-groovy"),
                .product(name: "TreeSitterC", package: "tree-sitter-c"),
                .product(name: "TreeSitterCPP", package: "tree-sitter-cpp"),
                .product(name: "TreeSitterBash", package: "tree-sitter-bash"),
                .product(name: "TreeSitterSql", package: "tree-sitter-sql")
            ]
        ),
        .target(name: "BouncerCoverage", dependencies: ["BouncerCore"]),
        .target(name: "BouncerProject", dependencies: ["BouncerCore", "BouncerGit"]),
        .target(name: "BouncerReporting", dependencies: ["BouncerCore"]),
        .target(name: "BouncerGit", dependencies: ["BouncerCore"]),
        .target(name: "BouncerConfig", dependencies: ["BouncerCore", "BouncerRules"]),
        .target(name: "BouncerUpdateCheck", dependencies: ["BouncerCore"]),
        .target(name: "BouncerHooks", dependencies: ["BouncerCore"]),
        .target(name: "BouncerMCP"),
        .target(
            name: "BouncerXcode",
            dependencies: [
                "BouncerCore",
                // Xcode projects only exist on macOS, so Linux and Windows builds don't carry the library.
                .product(name: "XcodeProj", package: "XcodeProj", condition: .when(platforms: [.macOS]))
            ]
        ),
        .executableTarget(
            name: "BouncerCLI",
            dependencies: [
                "BouncerCore",
                "BouncerRules",
                "BouncerSwiftAnalyzer",
                "BouncerHeuristicAnalyzer",
                "BouncerTreeSitterAnalyzer",
                "BouncerCoverage",
                "BouncerReporting",
                "BouncerGit",
                "BouncerConfig",
                "BouncerUpdateCheck",
                "BouncerHooks",
                "BouncerProject",
                "BouncerXcode",
                "BouncerMCP",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .testTarget(name: "BouncerCoreTests", dependencies: ["BouncerCore"]),
        .testTarget(name: "BouncerRulesTests", dependencies: ["BouncerRules"]),
        .testTarget(name: "BouncerHeuristicAnalyzerTests", dependencies: ["BouncerHeuristicAnalyzer"]),
        .testTarget(name: "BouncerTreeSitterAnalyzerTests", dependencies: ["BouncerTreeSitterAnalyzer"]),
        .testTarget(name: "BouncerSwiftAnalyzerTests", dependencies: ["BouncerSwiftAnalyzer"]),
        .testTarget(name: "BouncerCoverageTests", dependencies: ["BouncerCoverage"]),
        .testTarget(name: "BouncerConfigTests", dependencies: ["BouncerConfig"]),
        .testTarget(name: "BouncerReportingTests", dependencies: ["BouncerReporting"]),
        .testTarget(name: "BouncerGitTests", dependencies: ["BouncerGit"]),
        .testTarget(name: "BouncerHooksTests", dependencies: ["BouncerHooks"]),
        .testTarget(
            name: "BouncerProjectTests",
            dependencies: ["BouncerProject", "BouncerSwiftAnalyzer", "BouncerHeuristicAnalyzer", "BouncerConfig"]
        ),
        .testTarget(name: "BouncerUpdateCheckTests", dependencies: ["BouncerUpdateCheck"]),
        .testTarget(name: "BouncerXcodeTests", dependencies: ["BouncerXcode"]),
        .testTarget(name: "BouncerMCPTests", dependencies: ["BouncerMCP"]),
        // Runs the built `bouncer` executable end to end; depending on its target makes `swift test` build it first.
        .testTarget(name: "BouncerCLITests", dependencies: ["BouncerCLI", "BouncerCore"])
    ]
)
