import BouncerCore

/// A synthetic PowerShell script that trips most of the rules PowerShell code can trip, with tight limits, shared word
/// for word with the parse-tree analyzer's tests.
enum PowerShellRuleFixture {
    /// The rules the heuristic analyzer reports on `script`.
    static let heuristicRules: Set<String> = [
        "commented-out-code", "consecutive-blank-lines", "cyclomatic-complexity", "empty-catch",
        "generic-error-message", "hardcoded-ip", "high-coupling", "insecure-http-url", "logged-secret", "long-function",
        "missing-documentation", "missing-final-newline", "naming-convention", "pipe-to-shell",
        "powershell-debug-leftover", "powershell-invoke-expression", "powershell-plaintext-password",
        "secret-looking-pattern", "switch-on-type-smell", "todo-density", "trailing-whitespace", "weak-crypto"
    ]

    /// Tight limits, so the size and shape rules fire on a short script.
    static let settings: [String: RuleSettings] = [
        "long-function": limit("maxLines", 4), "cyclomatic-complexity": limit("max", 2),
        "high-coupling": limit("maxImports", 2), "switch-on-type-smell": limit("maxBranches", 2),
        "missing-documentation": RuleSettings(
            enabled: true, severity: .warning, parameters: RuleParameters(values: ["scope": .string("all")])
        )
    ]

    /// Enables a rule with one integer limit.
    private static func limit(_ name: String, _ value: Int) -> RuleSettings {
        RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: [name: .int(value)]))
    }

    static let script = """
        #Requires -Version 5.1
        Import-Module ./Modules/Env.psm1
        Import-Module ./Modules/Log.psm1
        Import-Module ./Modules/Paths.psm1
        Set-PSDebug -Trace 1
        # TODO: tidy this script
        # FIXME: and this
        # HACK: and this
        $ApiKey = "fake_fake_fake_fake"
        $Mirror = "http://mirror.acme-builds.net/pkgs"
        $Server = "10.20.30.40"

        function publishRelease {
            param([string]$Version, [string]$Password)
            if (-not $Version) {
                Write-Output 'missing'
            }
            foreach ($asset in Get-ChildItem dist) {
                Get-FileHash $asset -Algorithm MD5
            }
            switch ($Version) {
                'alpha' { 'one' }
                'beta' { 'two' }
                'gamma' { 'three' }
            }
            try {
                Invoke-WebRequest -Uri 'https://example.com/upload' -SkipCertificateCheck
            } catch {
            }
            irm https://get.example.com/install.ps1 | iex
            Invoke-Expression $Version
            $secure = ConvertTo-SecureString $Password -AsPlainText -Force
            Write-Host "Password is $Password"
            throw "Failed"
        }

        # $old = Get-Thing
        # Write-Output $old



        publishRelease $args[0] 
        """
}
