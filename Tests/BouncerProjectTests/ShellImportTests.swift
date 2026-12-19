import XCTest
import Foundation
import BouncerCore
@testable import BouncerProject

final class ShellImportTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/repo")
    private let paths: Set<String> = [
        "scripts/deploy.sh", "scripts/lib/common.sh", "scripts/lib/util.bash", "lib/env.sh", "shared/paths.sh",
        "zsh/prompt.zsh"
    ]

    private func facts(_ path: String, _ imports: [String]) -> FileFacts {
        FileFacts(path: path, contentHash: "h", module: ModuleFacts(imports: imports.enumerated().map {
            ImportFact(specifier: $0.element, line: $0.offset + 1)
        }))
    }

    private func resolve(_ specifier: String, from path: String) -> String? {
        ImportResolvers(paths: paths, repoRoot: root).resolver(for: path)?.resolve(specifier, from: path)
    }

    private func findings(_ files: [FileFacts], rule: String, settings: [String: RuleSettings] = [:]) -> [Finding] {
        let context = AnalysisContext(repoRoot: root, ruleSettings: settings)
        return ProjectRules().findings(for: files, targets: [], context: context).filter { $0.ruleID == rule }
    }

    func testResolvesFromTheScriptFolderThenTheRepositoryRoot() {
        XCTAssertEqual(resolve("./lib/common.sh", from: "scripts/deploy.sh"), "scripts/lib/common.sh")
        XCTAssertEqual(resolve("./util.bash", from: "scripts/lib/common.sh"), "scripts/lib/util.bash")
        XCTAssertEqual(resolve("./../../shared/paths.sh", from: "scripts/lib/common.sh"), "shared/paths.sh")
        XCTAssertEqual(resolve("lib/env.sh", from: "scripts/deploy.sh"), "lib/env.sh")
        XCTAssertEqual(resolve("zsh/prompt.zsh", from: "zsh/prompt.zsh"), nil)
        XCTAssertNil(resolve("./missing.sh", from: "scripts/deploy.sh"))
        XCTAssertNil(resolve("../../../outside.sh", from: "scripts/deploy.sh"))
    }

    func testReportsASourceCycleAndFanOut() {
        let files = [
            facts("scripts/lib/common.sh", ["./util.bash", "../../lib/env.sh"]),
            facts("scripts/lib/util.bash", ["./common.sh"]),
            facts("scripts/deploy.sh", ["./lib/common.sh", "./lib/util.bash", "lib/env.sh", "./missing.sh"]),
            facts("lib/env.sh", [])
        ]
        XCTAssertEqual(findings(files, rule: "import-cycle").map(\.message), [
            "Import cycle: scripts/lib/common.sh → scripts/lib/util.bash → scripts/lib/common.sh."
        ])
        let limit = ["high-fan-out": RuleSettings(enabled: true, severity: .warning,
                                                  parameters: RuleParameters(values: ["maxDependencies": .int(2)]))]
        XCTAssertEqual(findings(files, rule: "high-fan-out", settings: limit).map(\.message),
                       ["scripts/deploy.sh depends on 3 project modules, over the 2 limit."])
    }
}
