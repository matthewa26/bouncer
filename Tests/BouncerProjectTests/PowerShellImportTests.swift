import XCTest
import Foundation
import BouncerCore
@testable import BouncerProject

final class PowerShellImportTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/repo")
    private let paths: Set<String> = [
        "scripts/Deploy.ps1", "scripts/lib/Common.ps1", "scripts/lib/Util.ps1", "lib/Env.ps1",
        "Modules/Tools/Tools.psm1", "Modules/Fake/Fake.psd1", "Modules/Fake/Fake.psm1"
    ]

    private func facts(_ path: String, _ imports: [String]) -> FileFacts {
        FileFacts(path: path, contentHash: "h", module: ModuleFacts(imports: imports.enumerated().map {
            ImportFact(specifier: $0.element, line: $0.offset + 1)
        }))
    }

    private func resolve(_ specifier: String, from path: String) -> String? {
        ImportResolvers(paths: paths, repoRoot: root).resolver(for: path)?.resolve(specifier, from: path)
    }

    func testResolvesScriptsAndModulesFromTheScriptFolderThenTheRoot() {
        XCTAssertEqual(resolve("./lib/Common.ps1", from: "scripts/Deploy.ps1"), "scripts/lib/Common.ps1")
        XCTAssertEqual(resolve("./Util", from: "scripts/lib/Common.ps1"), "scripts/lib/Util.ps1")
        XCTAssertEqual(resolve("lib/Env.ps1", from: "scripts/Deploy.ps1"), "lib/Env.ps1")
        XCTAssertEqual(resolve("./Modules/Tools", from: "scripts/Deploy.ps1"), "Modules/Tools/Tools.psm1")
        XCTAssertEqual(resolve("./Fake.psm1", from: "Modules/Fake/Fake.psd1"), "Modules/Fake/Fake.psm1")
        XCTAssertEqual(resolve("./Deploy.ps1", from: "scripts/Deploy.ps1"), nil)
        XCTAssertNil(resolve("./Missing.ps1", from: "scripts/Deploy.ps1"))
    }

    func testReportsADotSourceCycle() {
        let files = [
            facts("scripts/lib/Common.ps1", ["./Util.ps1"]),
            facts("scripts/lib/Util.ps1", ["./Common.ps1"]),
            facts("scripts/Deploy.ps1", ["./lib/Common.ps1", "./Modules/Tools"])
        ]
        let context = AnalysisContext(repoRoot: root, ruleSettings: [:])
        let cycles = ProjectRules().findings(for: files, targets: [], context: context)
            .filter { $0.ruleID == "import-cycle" }.map(\.message)
        let cycle = "scripts/lib/Common.ps1 → scripts/lib/Util.ps1 → scripts/lib/Common.ps1"
        XCTAssertEqual(cycles, ["Import cycle: \(cycle)."])
    }
}
