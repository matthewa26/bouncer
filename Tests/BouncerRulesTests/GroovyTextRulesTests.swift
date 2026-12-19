import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

/// Checks the cross-language text rules fire on Groovy sources, Gradle build scripts, and Jenkinsfiles.
final class GroovyTextRulesTests: XCTestCase {
    private let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])

    private func lines(of ruleID: String, in contents: String, file path: String) -> [Int] {
        let url = URL(fileURLWithPath: "/repo/" + path)
        let file = SourceFile(path: url, language: Language.from(file: url), contents: contents)
        let rules = TextRules.make(profile: LanguageProfiles.profile(for: .groovy)).filter { $0.id == ruleID }
        return rules.flatMap { $0.evaluate(file: file, context: context) }.map(\.line)
    }

    func testFlagsPlainHTTPRepositoriesButNotHTTPSOrLocalOnes() {
        let script = """
            repositories {
                maven { url 'http://repo.acme-internal.net/releases' }
                maven { url "https://repo.acme-internal.net/releases" }
                maven { url 'http://localhost:8081/repository' }
            }
            """
        XCTAssertEqual(lines(of: "insecure-http-url", in: script, file: "build.gradle"), [2])
        XCTAssertEqual(lines(of: "insecure-http-url", in: script, file: "settings.gradle.kts"), [2])
        XCTAssertEqual(lines(of: "insecure-http-url", in: "sh 'curl http://ci.acme-internal.net/hook'\n",
                             file: "Jenkinsfile"), [1])
    }

    func testFlagsSecretLookingValuesButNotCredentialReferences() {
        let contents = """
            class Client {
                String apiKey = 'notARealKeyJustAPlaceholder'
                def password = "fake-password-for-tests"
                def token = credentials('deploy-token')
            }
            """
        XCTAssertEqual(lines(of: "secret-looking-pattern", in: contents, file: "src/main/groovy/Client.groovy"), [2, 3])
        let gradle = "publishing { repositories { maven { credentials { password = 'placeholderOnly1' } } } }\n"
        XCTAssertEqual(lines(of: "secret-looking-pattern", in: gradle, file: "build.gradle"), [1])
    }

    func testFlagsDownloadsPipedIntoAShellInAJenkinsfile() {
        let pipeline = "node {\n    sh 'curl -fsSL https://get.acme.test/install | bash'\n    sh 'make'\n}\n"
        XCTAssertEqual(lines(of: "pipe-to-shell", in: pipeline, file: "Jenkinsfile"), [2])
    }
}
