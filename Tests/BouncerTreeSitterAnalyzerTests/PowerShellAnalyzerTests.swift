import XCTest
import Foundation
import BouncerCore
import BouncerRules
@testable import BouncerTreeSitterAnalyzer

final class PowerShellAnalyzerTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "scripts/Deploy.ps1", settings: [String: RuleSettings] = [:]
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/\(name)"), language: .powershell, contents: contents)
        let analyzer = TreeSitterAnalyzer(spec: .powershell, fallback: FallbackMarker())
        return try analyzer.analyze(file: file, context: context)
    }

    private func messages(
        of ruleID: String, in contents: String, file: String = "scripts/Deploy.ps1",
        settings: [String: RuleSettings] = [:]
    ) throws -> [String] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func lines(
        of ruleID: String, in contents: String, file: String = "scripts/Deploy.ps1",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private let publish = """
        <#
        .SYNOPSIS
        Publishes a fake build to a fake host.
        #>
        function Publish-Build {
            [CmdletBinding()]
            param(
                [Parameter(Mandatory)]
                [string]$HostName,
                [int]$Retries = 3
            )
            foreach ($target in $Targets) {
                while ($HostName -and $Retries -gt 0) {
                    $Retries--
                }
            }
            if ($HostName -eq 'prod') {
                'prod'
            } elseif ($HostName -eq 'test' -or $HostName -eq 'qa') {
                'test'
            } else {
                'other'
            }
            switch ($HostName) {
                'a' { 'one' }
                default { 'none' }
            }
            try { Get-Item $HostName } catch { Write-Warning $_ }
        }
        """

    // MARK: Language and dispatch

    func testMapsScriptsModulesAndManifestsToPowerShell() {
        XCTAssertEqual(Language.from(fileExtension: "ps1"), .powershell)
        XCTAssertEqual(Language.from(fileExtension: "psm1"), .powershell)
        XCTAssertEqual(Language.from(fileExtension: "psd1"), .powershell)
    }

    func testReadsAModuleManifestWithoutFindings() throws {
        let manifest = """
            @{
                RootModule = 'Fake.psm1'
                ModuleVersion = '1.2.3'
                GUID = '00000000-0000-0000-0000-000000000000'
                PowerShellVersion = '5.1'
                FunctionsToExport = @('Get-Fake', 'Set-Fake')
                PrivateData = @{ PSData = @{ Tags = @('fake'); MaxRetries = 42 } }
            }

            """
        XCTAssertEqual(try findings(manifest, file: "Modules/Fake/Fake.psd1").map(\.ruleID), [])
    }

    // MARK: Function shape

    func testMeasuresAnAdvancedFunction() throws {
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: publish,
                                    settings: setting("cyclomatic-complexity", ["max": .int(3)])),
                       ["Function \"Publish-Build\" has complexity 9, over the 3 limit."])
        XCTAssertEqual(try messages(of: "nesting-depth", in: publish,
                                    settings: setting("nesting-depth", ["maxDepth": .int(1)])),
                       ["Function \"Publish-Build\" has control flow nested 2 deep, over the 1 limit."])
        let long = setting("long-function", ["maxLines": .int(5)])
        XCTAssertEqual(try lines(of: "long-function", in: publish, settings: long), [5])
        XCTAssertEqual(try messages(of: "long-parameter-list", in: publish,
                                    settings: setting("long-parameter-list", ["maxParameters": .int(1)])).count, 1)
    }

    func testMeasuresFiltersMethodsAndConstructors() throws {
        let source = """
            # Keeps odd numbers.
            filter Select-Odd { if ($_ % 2) { $_ } }
            # A fake counter.
            class Counter {
                # The count.
                [int]$Count
                # Starts at a value.
                Counter([int]$start) { if ($start -lt 0) { throw 'negative' } }
                # Adds one.
                [void] Bump() { if ($this.Count -lt 0) { $this.Count = 0 } }
            }
            """
        let limit = setting("cyclomatic-complexity", ["max": .int(1)])
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: source, settings: limit), [
            "Function \"Select-Odd\" has complexity 2, over the 1 limit.",
            "Function \"new\" has complexity 2, over the 1 limit.",
            "Function \"Bump\" has complexity 2, over the 1 limit."
        ])
    }

    func testCountsTrapAndPipelineChainsAsBranches() throws {
        let source = "# Runs.\nfunction Invoke-Step {\n    trap { continue }\n    Get-A && Get-B || Get-C\n}\n"
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: source,
                                    settings: setting("cyclomatic-complexity", ["max": .int(1)])),
                       ["Function \"Invoke-Step\" has complexity 4, over the 1 limit."])
    }

    func testCountsAssignedVariablesAsLocals() throws {
        let source = """
            # Sums.
            function Get-Sum {
                $a = 1; [int]$b = 2; $a = 3
                $script:total = 0; $env:FAKE = 'x'; $this.x = 1; $c = 4
            }
            """
        let limit = setting("too-many-locals", ["maxLocals": .int(2)])
        XCTAssertEqual(try messages(of: "too-many-locals", in: source, settings: limit),
                       ["Function \"Get-Sum\" has 3 local variables, over the 2 limit."])
    }

    func testFlagsALongScriptBlockButNotAShortPipelineBlock() throws {
        let body = (1...8).map { "    Write-Output \($0)" }.joined(separator: "\n")
        let source = "$items | ForEach-Object { $_ * 2 } | Where-Object { $_ }\n$items | ForEach-Object {\n\(body)\n}\n"
        let limit = setting("long-closure", ["maxLines": .int(5)])
        XCTAssertEqual(try lines(of: "long-closure", in: source, settings: limit), [2])
    }

    // MARK: Control flow

    func testFlagsUnreachableCodeAndElseAfterReturn() throws {
        let source = """
            # Checks.
            function Test-Thing {
                param($Value)
                if (-not $Value) {
                    return $false
                } else {
                    Write-Output 'set'
                }
                throw 'done'
                Write-Output 'never'
            }
            """
        XCTAssertEqual(try lines(of: "else-after-return", in: source), [6])
        XCTAssertEqual(try lines(of: "unreachable-code", in: source), [10])
    }

    func testFlagsAnEmptyCatchFromTheTree() throws {
        let source = """
            try { Get-Item a } catch { }
            try { Get-Item b } catch [System.IO.IOException] {
            }
            try { Get-Item c } catch {
                # A missing file is fine here.
            }
            try { Get-Item d } catch { Write-Warning $_ }
            $text = 'catch { }'
            """
        XCTAssertEqual(try lines(of: "empty-catch", in: source), [1, 2])
    }

    // MARK: Numbers

    func testFlagsOnlyComparedNumbersAsMagic() throws {
        let source = """
            Start-Sleep -Seconds 30
            $limit = 50
            $s.Substring(0, 8)
            function Set-N { param([ValidateRange(1, 10)][int]$N = 5) }
            $table = @{ Port = 8080 }
            exit 3
            switch ($code) { 404 { 'missing' } default { 9 } }
            if ($tries -gt 5) { 'many' }
            for ($i = 0; $i -lt 10; $i++) { $i }
            """
        XCTAssertEqual(try lines(of: "magic-number", in: source), [8, 9])
    }

    // MARK: Documentation and naming

    func testReadsCommentBasedHelpAboveOrInside() throws {
        let source = """
            <#
            .SYNOPSIS
            Gets a fake item.
            #>

            function Get-One { 1 }

            function Get-Two {
                <#
                .SYNOPSIS
                Gets two.
                #>
                2
            }
            # Gets three.
            function Get-Three { 3 }

            <# Just a note. #>

            function Get-Four { 4 }
            function Get-Five { 5 }
            """
        XCTAssertEqual(try lines(of: "missing-documentation", in: source), [20, 21])
    }

    func testHoldsFunctionsToVerbNoun() throws {
        let source = """
            # Fake.
            function DoStuff { }
            # Fake.
            function get_thing { }
            # Fake.
            function Fetch-Thing { }
            # Fake.
            function Get-Thing { }
            # Fake.
            class Box {
                # Fake.
                [void] Open() { }
            }
            """
        XCTAssertEqual(try lines(of: "naming-convention", in: source).sorted(), [2, 4])
        let verbs = setting("naming-convention", ["approvedVerbs": .bool(true)])
        XCTAssertEqual(try messages(of: "naming-convention", in: source, settings: verbs).last,
                       "function \"Fetch-Thing\" uses \"Fetch\", which isn't an approved PowerShell verb "
                           + "(see Get-Verb).")
    }

    // MARK: Pester

    func testReadsPesterTests() throws {
        let source = """
            Describe 'Fake' {
                BeforeAll { $fake = 1 }
                It 'asserts' { $fake | Should -Be 1 }
                It 'mocks' { Assert-MockCalled Get-Fake }
                It 'does nothing' { $fake = 2 }
                It 'waits' -Skip { $fake | Should -Be 3 }
            }
            """
        let file = "tests/Fake.Tests.ps1"
        XCTAssertEqual(try lines(of: "test-without-assertions", in: source, file: file), [5])
        XCTAssertEqual(try lines(of: "skipped-test", in: source, file: file), [6])
        let long = setting("long-closure", ["maxLines": .int(2)])
        XCTAssertEqual(try lines(of: "long-closure", in: source, file: file, settings: long), [])
        XCTAssertEqual(try lines(of: "test-without-assertions", in: source, file: "scripts/Fake.ps1"), [])
    }

    // MARK: Class rules

    func testAppliesTheClassRules() throws {
        let source = """
            # Fake settings.
            class Settings {
                # Fake.
                [string]$Name
                # Fake.
                [int]$Size
                # Fake.
                [string] GetName() { return $this.Name }
                # Fake.
                [int] GetSize() { return $this.Size }
            }
            """
        let cohesion = setting("lack-of-cohesion", ["maxGroups": .int(1)])
        XCTAssertEqual(try lines(of: "lack-of-cohesion", in: source, settings: cohesion), [2])
        XCTAssertEqual(try lines(of: "large-type", in: source, settings: setting("large-type", ["maxLines": .int(3)])),
                       [2])
    }

    // MARK: Fallback

    func testKeepsAFileWithAFewBrokenStatementsOnTheTree() throws {
        let source = """
            # Fake.
            function Get-A { $x = $y ? 'yes' : 'no'; $x }
            # Fake.
            function Get-B { 'b' }
            # Fake.
            function Get-C { 'c' }
            # Fake.
            function Get-D { 'd' }
            # Fake.
            function Get-E { 'e' }
            """
        XCTAssertFalse(try findings(source).contains { $0.ruleID == "fallback" })
    }

    func testFallsBackWhenMoreThanAQuarterOfTheStatementsBreak() throws {
        let source = """
            $a = $y ? 'one' : 'two'
            $b = $z ? 'two' : 'one'
            $c = $w ? 'three' : 'four'
            Write-Output 'fine'
            """
        XCTAssertEqual(try findings(source).map(\.ruleID), ["fallback"])
    }
}
