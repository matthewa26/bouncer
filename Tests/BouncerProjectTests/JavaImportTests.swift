import XCTest
import Foundation
import BouncerCore
@testable import BouncerProject

final class JavaImportTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/repo")

    private func facts(_ path: String, _ imports: [String]) -> FileFacts {
        FileFacts(path: path, contentHash: "h", module: ModuleFacts(imports: imports.enumerated().map {
            ImportFact(specifier: $0.element, line: $0.offset + 1)
        }))
    }

    private func resolve(_ specifier: String, from path: String) -> String? {
        ImportResolvers(paths: paths, repoRoot: root).resolver(for: path)?.resolve(specifier, from: path)
    }

    /// Files placed by their folders under Maven and Gradle source roots, which aren't written to disk.
    private let paths: Set<String> = [
        "src/main/java/com/acme/billing/Invoice.java", "src/test/java/com/acme/billing/InvoiceTest.java",
        "billing/src/main/java/com/acme/tax/Rate.java", "src/main/groovy/com/acme/report/Report.groovy",
        "src/main/java/Main.java"
    ]

    func testResolvesJavaImportsToJavaAndGroovyFiles() {
        let from = "src/test/java/com/acme/billing/InvoiceTest.java"
        XCTAssertEqual(resolve("com.acme.billing.Invoice", from: from), "src/main/java/com/acme/billing/Invoice.java")
        XCTAssertEqual(resolve("com.acme.tax.Rate", from: from), "billing/src/main/java/com/acme/tax/Rate.java")
        XCTAssertEqual(resolve("static com.acme.billing.Invoice.create", from: from),
                       "src/main/java/com/acme/billing/Invoice.java")
        XCTAssertEqual(resolve("com.acme.report.Report", from: from), "src/main/groovy/com/acme/report/Report.groovy")
        XCTAssertEqual(resolve("com.acme.billing.InvoiceTest", from: "src/main/groovy/com/acme/report/Report.groovy"),
                       "src/test/java/com/acme/billing/InvoiceTest.java")
        for specifier in ["java.util.List", "org.junit.jupiter.api.Test", "static org.junit.Assert.*", "Main"] {
            XCTAssertNil(resolve(specifier, from: from), specifier)
        }
    }

    func testReportsAnImportCycleBetweenAJavaAndAGroovyClass() {
        let files = [
            facts("src/main/java/com/acme/billing/Invoice.java", ["com.acme.report.Report", "java.util.List"]),
            facts("src/main/groovy/com/acme/report/Report.groovy", ["com.acme.billing.Invoice"])
        ]
        let context = AnalysisContext(repoRoot: root, ruleSettings: [:])
        let found = ProjectRules().findings(for: files, targets: [], context: context)
            .filter { $0.ruleID == "import-cycle" }
        XCTAssertEqual(found.map(\.message), [
            "Import cycle: src/main/groovy/com/acme/report/Report.groovy → src/main/java/com/acme/billing/Invoice.java"
                + " → src/main/groovy/com/acme/report/Report.groovy."
        ])
    }
}
