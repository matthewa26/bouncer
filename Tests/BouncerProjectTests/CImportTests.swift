import XCTest
import Foundation
import BouncerCore
@testable import BouncerProject

final class CImportTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/repo")

    private func facts(_ path: String, _ includes: [String]) -> FileFacts {
        FileFacts(path: path, contentHash: "h", module: ModuleFacts(imports: includes.enumerated().map {
            ImportFact(specifier: $0.element, line: $0.offset + 1)
        }))
    }

    private func resolve(_ specifier: String, from path: String, paths: Set<String>) -> String? {
        ImportResolvers(paths: paths, repoRoot: root).resolver(for: path)?.resolve(specifier, from: path)
    }

    private func findings(_ files: [FileFacts], rule: String) -> [Finding] {
        let context = AnalysisContext(repoRoot: root, ruleSettings: [:])
        return ProjectRules().findings(for: files, targets: [], context: context).filter { $0.ruleID == rule }
    }

    func testResolvesQuotedIncludesBesideTheFileThenUnderIncludeRootsAndTheRepoRoot() {
        let paths: Set<String> = [
            "src/list.c", "src/list.h", "include/demo/node.h", "src/util/log.hpp", "config.h",
            "lib/core/include/core/api.h", "lib/core/src/api.cpp"
        ]
        XCTAssertEqual(resolve("list.h", from: "src/list.c", paths: paths), "src/list")
        XCTAssertEqual(resolve("demo/node.h", from: "src/list.c", paths: paths), "include/demo/node")
        XCTAssertEqual(resolve("util/log.hpp", from: "src/list.c", paths: paths), "src/util/log")
        XCTAssertEqual(resolve("config.h", from: "src/list.c", paths: paths), "config")
        XCTAssertEqual(resolve("core/api.h", from: "lib/core/src/api.cpp", paths: paths), "lib/core/include/core/api")
        XCTAssertEqual(resolve("../include/demo/node.h", from: "src/list.c", paths: paths), "include/demo/node")
        XCTAssertNil(resolve("missing.h", from: "src/list.c", paths: paths))
    }

    func testTreatsAngleBracketIncludesAsTheSystems() {
        let paths: Set<String> = ["src/a.cpp", "include/vector", "sys/types.h"]
        XCTAssertNil(resolve("<vector>", from: "src/a.cpp", paths: paths))
        XCTAssertNil(resolve("<sys/types.h>", from: "src/a.cpp", paths: paths))
    }

    func testKeepsObjectiveCHeaderImportsWorking() {
        let paths: Set<String> = ["App/A.h", "App/A.m", "Kit/Kit.h", "Kit/Button.h"]
        XCTAssertEqual(resolve("<Kit/Button.h>", from: "App/A.h", paths: paths), "Kit/Button")
        XCTAssertEqual(resolve("@import Kit", from: "App/A.h", paths: paths), "Kit/Kit")
        XCTAssertEqual(resolve("App-Swift.h", from: "App/A.h", paths: paths), "swift:App")
    }

    func testGroupsCAndCPlusPlusFilesIntoOneTypeFamily() {
        let families = Set(["a.c", "b.h", "c.hpp", "d.cc", "e.cpp"].map(ProjectUnits.family(of:)))
        XCTAssertEqual(families, ["c"])
        XCTAssertEqual(ProjectUnits.family(of: "f.m"), "m")
    }

    func testReportsACycleBetweenHeadersThatIncludeEachOther() {
        let files = [
            facts("include/a.h", ["b.h"]), facts("include/b.h", ["a.h"]), facts("src/a.c", ["a.h", "<stdio.h>"])
        ]
        XCTAssertEqual(findings(files, rule: "import-cycle").map(\.message),
                       ["Import cycle: include/a → include/b → include/a."])
    }
}
