import XCTest
import Foundation
import SwiftTreeSitter
import CTreeSitterPowerShell
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class PowerShellModuleFactsTests: XCTestCase {
    private func specifiers(_ contents: String) throws -> [String] {
        let parser = Parser()
        try parser.setLanguage(SwiftTreeSitter.Language(language: tree_sitter_powershell()))
        let root = try XCTUnwrap(parser.parse(contents)?.rootNode)
        return PowerShellModuleFacts().facts(root: root) { node in
            Range(node.range, in: contents).map { String(contents[$0]) }
        }.imports.map(\.specifier)
    }

    func testRecordsDotSourcedScriptsRelativeToTheScriptFolder() throws {
        let contents = """
            . ./lib/Env.ps1
            . .\\lib\\Log.ps1
            . $PSScriptRoot/Common.ps1
            . "$PSScriptRoot\\shared\\Paths.ps1"
            . (Join-Path $PSScriptRoot 'Util.ps1')
            . ../tools/Fake.ps1
            . $HOME/profile.ps1
            . C:\\fake\\Abs.ps1
            & ./NotDotSourced.ps1
            """
        XCTAssertEqual(try specifiers(contents), [
            "./lib/Env.ps1", "./lib/Log.ps1", "./Common.ps1", "./shared/Paths.ps1", "./Util.ps1", "../tools/Fake.ps1"
        ])
    }

    func testRecordsModulesImportedByPathButNotByName() throws {
        let contents = """
            Import-Module ./Modules/Fake.psm1
            Import-Module -Name "$PSScriptRoot/Modules/Other" -Force
            ipmo .\\Tools\\Tools.psd1
            Import-Module Pester
            Import-Module -Name PSScriptAnalyzer -MinimumVersion 1.0
            Import-Module $modulePath
            """
        XCTAssertEqual(try specifiers(contents), ["./Modules/Fake.psm1", "./Modules/Other", "./Tools/Tools.psd1"])
    }
}
