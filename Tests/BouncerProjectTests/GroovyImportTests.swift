import XCTest
import Foundation
import BouncerCore
@testable import BouncerProject

final class GroovyImportTests: XCTestCase {
    private var root = URL(fileURLWithPath: "/repo")

    override func tearDownWithError() throws {
        if root.path != "/repo" { try FileManager.default.removeItem(at: root) }
    }

    private func facts(_ path: String, _ imports: [String]) -> FileFacts {
        FileFacts(path: path, contentHash: "h", module: ModuleFacts(imports: imports.enumerated().map {
            ImportFact(specifier: $0.element, line: $0.offset + 1)
        }))
    }

    private func resolve(_ specifier: String, from path: String, paths: Set<String>) -> String? {
        ImportResolvers(paths: paths, repoRoot: root).resolver(for: path)?.resolve(specifier, from: path)
    }

    private func findings(_ files: [FileFacts], rule: String, settings: [String: RuleSettings] = [:]) -> [Finding] {
        let context = AnalysisContext(repoRoot: root, ruleSettings: settings)
        return ProjectRules().findings(for: files, targets: [], context: context).filter { $0.ruleID == rule }
    }

    /// Writes files into a fresh temporary repository.
    private func makeRepo(_ files: [String: String]) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("groovy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, text) in files {
            let url = root.appendingPathComponent(path)
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Files placed by their folders under conventional source roots, which aren't written to disk.
    private let conventional: Set<String> = [
        "src/main/groovy/com/acme/billing/Invoice.groovy", "src/main/groovy/com/acme/billing/Ledger.groovy",
        "src/test/groovy/com/acme/billing/InvoiceSpec.groovy", "billing/src/main/groovy/com/acme/tax/Rate.groovy",
        "core/src/integrationTest/java/com/acme/core/Clock.groovy", "src/main/groovy/Script.groovy",
        "scripts/Tool.groovy", "build.gradle", "src/main/java/com/acme/legacy/Account.java"
    ]

    func testResolvesImportsUnderConventionalSourceRoots() {
        let from = "src/test/groovy/com/acme/billing/InvoiceSpec.groovy"
        XCTAssertEqual(resolve("com.acme.billing.Invoice", from: from, paths: conventional),
                       "src/main/groovy/com/acme/billing/Invoice.groovy")
        XCTAssertEqual(resolve("com.acme.tax.Rate", from: from, paths: conventional),
                       "billing/src/main/groovy/com/acme/tax/Rate.groovy")
        XCTAssertEqual(resolve("com.acme.core.Clock", from: from, paths: conventional),
                       "core/src/integrationTest/java/com/acme/core/Clock.groovy")
        XCTAssertEqual(resolve("com.acme.billing.InvoiceSpec", from: "build.gradle", paths: conventional),
                       "src/test/groovy/com/acme/billing/InvoiceSpec.groovy")
        XCTAssertNil(resolve("Script", from: from, paths: conventional))
        XCTAssertNil(resolve("scripts.Tool", from: from, paths: conventional))
    }

    func testResolvesNestedClassesAndStaticImportsToTheOuterClassFile() {
        let from = "src/test/groovy/com/acme/billing/InvoiceSpec.groovy"
        let invoice = "src/main/groovy/com/acme/billing/Invoice.groovy"
        XCTAssertEqual(resolve("com.acme.billing.Invoice.Line", from: from, paths: conventional), invoice)
        XCTAssertEqual(resolve("static com.acme.billing.Invoice.create", from: from, paths: conventional), invoice)
        XCTAssertEqual(resolve("static com.acme.billing.Invoice.*", from: from, paths: conventional), invoice)
        XCTAssertNil(resolve("com.acme.billing.Missing", from: from, paths: conventional))
        XCTAssertNil(resolve("static com.acme.billing.Missing.create", from: from, paths: conventional))
    }

    func testLeavesExternalImportsUnresolvedButLinksJavaClasses() {
        let from = "src/main/groovy/com/acme/billing/Invoice.groovy"
        XCTAssertEqual(resolve("com.acme.legacy.Account", from: from, paths: conventional),
                       "src/main/java/com/acme/legacy/Account.java")
        for specifier in [
            "groovy.transform.CompileStatic", "java.time.Instant", "spock.lang.Specification",
            "org.apache.commons.lang3.StringUtils", "static java.lang.Math.max"
        ] {
            XCTAssertNil(resolve(specifier, from: from, paths: conventional), specifier)
        }
        XCTAssertNil(ImportResolvers(paths: ["Jenkinsfile"], repoRoot: root).resolver(for: "Jenkinsfile"))
    }

    func testPrefersThePackageDeclaredInTheFile() throws {
        try makeRepo([
            "lib/Money.groovy": "#!/usr/bin/env groovy\n/*\n * Money.\n */\n// note\n@Field\npackage com.acme.core;\n",
            "src/main/groovy/com/acme/old/Moved.groovy": "package com.acme.moved\n\nclass Moved {}\n",
            "src/main/groovy/com/acme/plain/Bare.groovy": "class Bare {}\n"
        ])
        let paths: Set<String> = [
            "lib/Money.groovy", "src/main/groovy/com/acme/old/Moved.groovy",
            "src/main/groovy/com/acme/plain/Bare.groovy"
        ]
        let from = "src/main/groovy/com/acme/plain/Bare.groovy"
        XCTAssertEqual(resolve("com.acme.core.Money", from: from, paths: paths), "lib/Money.groovy")
        XCTAssertEqual(resolve("com.acme.moved.Moved", from: from, paths: paths),
                       "src/main/groovy/com/acme/old/Moved.groovy")
        XCTAssertNil(resolve("com.acme.old.Moved", from: from, paths: paths))
        XCTAssertEqual(resolve("com.acme.plain.Bare", from: "lib/Money.groovy", paths: paths),
                       "src/main/groovy/com/acme/plain/Bare.groovy")
    }

    func testReadsPackageStatements() {
        XCTAssertEqual(GroovyImportSyntax.package(in: "/** Docs. */\npackage a.b.c\n"), "a.b.c")
        XCTAssertEqual(GroovyImportSyntax.package(in: "\n  package   x_1.y ;\nclass Z {}"), "x_1.y")
        XCTAssertNil(GroovyImportSyntax.package(in: "import a.B\npackage c.d\n"))
        XCTAssertNil(GroovyImportSyntax.package(in: "/* package a.b\n*/\nclass Q {}"))
        XCTAssertNil(GroovyImportSyntax.package(in: "packaged = true\n"))
    }

    func testReportsAnImportCycleBetweenTwoClasses() {
        let files = [
            facts("src/main/groovy/com/acme/billing/Invoice.groovy", [
                "com.acme.billing.Ledger.Entry", "groovy.transform.CompileStatic"
            ]),
            facts("src/main/groovy/com/acme/billing/Ledger.groovy", ["static com.acme.billing.Invoice.create"]),
            facts("src/test/groovy/com/acme/billing/InvoiceSpec.groovy", ["com.acme.billing.Invoice"])
        ]
        XCTAssertEqual(findings(files, rule: "import-cycle").map(\.message), [
            "Import cycle: src/main/groovy/com/acme/billing/Invoice.groovy → "
                + "src/main/groovy/com/acme/billing/Ledger.groovy → src/main/groovy/com/acme/billing/Invoice.groovy."
        ])
    }

    func testCountsFanOutOverClassImportsAndExpandedWildcards() {
        let files = [
            facts("src/test/groovy/com/acme/billing/InvoiceSpec.groovy", [
                "com.acme.billing.Invoice", "com.acme.billing.Ledger", "com.acme.tax.Rate", "com.acme.tax.Missing",
                "spock.lang.Specification"
            ]),
            facts("src/main/groovy/com/acme/billing/Invoice.groovy", []),
            facts("src/main/groovy/com/acme/billing/Ledger.groovy", []),
            facts("billing/src/main/groovy/com/acme/tax/Rate.groovy", [])
        ]
        let limit = ["high-fan-out": RuleSettings(enabled: true, severity: .warning,
                                                  parameters: RuleParameters(values: ["maxDependencies": .int(2)]))]
        XCTAssertEqual(findings(files, rule: "high-fan-out", settings: limit).map(\.message),
                       ["src/test/groovy/com/acme/billing/InvoiceSpec.groovy depends on 3 project modules, "
                            + "over the 2 limit."])
    }
}
