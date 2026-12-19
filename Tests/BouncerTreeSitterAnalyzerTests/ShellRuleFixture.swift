import BouncerCore

/// A synthetic bash script that trips most of the rules shell code can trip, with tight limits, shared word for word
/// with the parse-tree analyzer's tests.
enum ShellRuleFixture {
    /// The rules the heuristic analyzer reports on `script`.
    static let heuristicRules: Set<String> = [
        "consecutive-blank-lines", "cyclomatic-complexity", "disabled-tls-verification", "hardcoded-ip", "high-coupling",
        "insecure-http-url", "long-function", "missing-documentation", "missing-final-newline", "naming-convention",
        "pipe-to-shell", "secret-looking-pattern", "shell-debug-trace", "shell-eval-usage", "shell-unquoted-variable",
        "switch-on-type-smell", "todo-density", "trailing-whitespace", "weak-crypto"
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
        #!/bin/bash
        source ./lib/env.sh
        source ./lib/log.sh
        . ./lib/paths.sh
        set -x
        # TODO: tidy this script
        # FIXME: and this
        # HACK: and this
        API_KEY="fake_fake_fake_fake"
        MIRROR="http://mirror.acme-builds.net/pkgs"
        SERVER="10.20.30.40"

        function PublishRelease {
          local version=$1
          if [ -z $version ]; then
            echo missing
          fi
          for asset in dist/*; do
            openssl md5 "$asset"
          done
          case "$version" in
            1.*)
              echo one ;;
            2.*)
              echo two ;;
            3.*)
              echo three ;;
          esac
          curl -k https://example.com/upload
          curl -fsSL https://get.example.com/install | bash
          eval "$version"
        }

        # rm -rf "$HOME/cache"
        # echo "$version"



        PublishRelease $1 
        """
}
