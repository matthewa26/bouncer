import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class PowerShellSmellsTests: XCTestCase {
    private func lines(of ruleID: String, in contents: String) throws -> [Int] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])
        let url = URL(fileURLWithPath: "/repo/scripts/Run.ps1")
        let file = SourceFile(path: url, language: .powershell, contents: contents)
        return try TreeSitterAnalyzer(spec: .powershell).analyze(file: file, context: context)
            .filter { $0.ruleID == ruleID }.map(\.line).sorted()
    }

    // MARK: powershell-command-injection

    func testFlagsACommandLineBuiltForAShell() throws {
        let source = """
            cmd /c "dir $Path"
            & pwsh -Command ('Get-Item ' + $Name)
            Start-Process cmd.exe -ArgumentList "/c del $Target"
            Start-Process -FilePath powershell -ArgumentList ('-c {0}' -f $Script)
            $block = [scriptblock]::Create("Remove-Item $Path")
            $ExecutionContext.InvokeCommand.ExpandString($Template)
            """
        XCTAssertEqual(try lines(of: "powershell-command-injection", in: source), [1, 2, 3, 4, 5, 6])
    }

    func testSkipsConstantAndSeparateArguments() throws {
        let source = """
            cmd /c 'dir C:\\fake'
            cmd /c "dir $PSScriptRoot"
            & git status $Path
            Start-Process notepad.exe -ArgumentList "$Path"
            Start-Process cmd.exe -ArgumentList '/c', 'dir'
            $block = [scriptblock]::Create('Get-Date')
            Invoke-Expression "Get-Item $Path"
            . "$PSScriptRoot/lib.ps1"
            Write-Output "Hello $Name"
            """
        XCTAssertEqual(try lines(of: "powershell-command-injection", in: source), [])
    }
}
