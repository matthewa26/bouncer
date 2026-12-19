import XCTest
import Foundation
import BouncerCore
@testable import BouncerRules

final class HygieneAndPatternRulesTests: XCTestCase {
    private let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])

    private func ids(_ contents: String, _ language: Language, path: String = "/repo/a") -> [String] {
        let file = SourceFile(path: URL(fileURLWithPath: path), language: language, contents: contents)
        return TextRules.make(profile: LanguageProfiles.profile(for: language))
            .flatMap { $0.evaluate(file: file, context: context) }.map(\.ruleID)
    }

    func testFlagsAMissingFinalNewlineButNotAnEmptyFile() {
        XCTAssertTrue(ids("let a = 1", .swift).contains("missing-final-newline"))
        XCTAssertFalse(ids("let a = 1\n", .swift).contains("missing-final-newline"))
        XCTAssertFalse(ids("", .swift).contains("missing-final-newline"))
        XCTAssertFalse(ids("let a = 1\r\n", .swift).contains("missing-final-newline"))
        XCTAssertTrue(ids("let a = 1\r\nlet b = 2", .swift).contains("missing-final-newline"))
    }

    func testFlagsCrlfOncePerFile() {
        XCTAssertEqual(ids("a\r\nb\r\n", .swift).filter { $0 == "crlf-line-endings" }.count, 1)
    }

    func testFlagsMixedIndentationButNotConsistentTabs() {
        XCTAssertTrue(ids("a\n\tb\n    c\n", .swift).contains("mixed-indentation"))
        XCTAssertFalse(ids("package main\n\tb\n\tc\n", .go).contains("mixed-indentation"))
    }

    func testABatchFileMayUseCrlf() {
        XCTAssertFalse(ids("@echo off\r\nexit /b 0\r\n", .other("bat"), path: "/repo/build.bat")
            .contains("crlf-line-endings"))
        XCTAssertTrue(ids("echo off\r\n", .bash, path: "/repo/build.sh").contains("crlf-line-endings"))
    }

    func testAMakefilesTabIndentedRecipesDontCountAsMixedIndentation() {
        let makefile = "all: tool\n\tcc -o tool main.c \\\n\t  util.c\nifdef DEBUG\n  CFLAGS += -g\nendif\n"
        XCTAssertFalse(ids(makefile, .other("am"), path: "/repo/lib/Makefile.am").contains("mixed-indentation"))
        XCTAssertTrue(ids(makefile, .other("txt"), path: "/repo/lib/notes.txt").contains("mixed-indentation"))
    }

    func testLongLinesSkipsALineAnIgnorePatternMatches() {
        let code = "/* see https://example.com/a/very/long/link/to/the/spec */\nint widget_count_total;\n"
        let found = RuleTestSupport.findings(code, .c, rule: "long-lines", path: "/repo/a.c", enabling: true,
                                             parameters: ["maxLength": .int(20)]).map(\.line)
        XCTAssertEqual(found, [1, 2])
        let ignoring = RuleTestSupport.findings(
            code, .c, rule: "long-lines", path: "/repo/a.c", enabling: true,
            parameters: ["maxLength": .int(20), "ignorePatterns": .stringList([" https://", "("])]
        )
        XCTAssertEqual(ignoring.map(\.line), [2])
    }

    func testACodeOnlyPatternRuleSkipsCommentsAndStrings() throws {
        let code = "/* writes to stderr */\nputs(\"stderr\");\nFILE *out = stderr;\n"
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/a.c"), language: .c, contents: code)
        let spec = PatternRuleSpec(id: "no-stderr", pattern: "\\bstderr\\b", message: "m")
        let codeOnly = PatternRuleSpec(id: "no-stderr", pattern: "\\bstderr\\b", message: "m", codeOnly: true)
        let every = try XCTUnwrap(PatternRule(spec: spec)).evaluate(file: file, context: context)
        XCTAssertEqual(every.map(\.line), [1, 2, 3])
        let inCode = try XCTUnwrap(PatternRule(spec: codeOnly)).evaluate(file: file, context: context)
        XCTAssertEqual(inCode.map(\.line), [3])
    }

    func testFlagsEachRunOfTooManyBlankLines() {
        let found = ids("a\n\n\n\nb\n\n\nc\n", .swift).filter { $0 == "consecutive-blank-lines" }
        XCTAssertEqual(found.count, 1)
    }

    func testFlagsWeakCryptoDisabledTlsHttpAndSqlBuildingInAnyLanguage() {
        let contents = """
            const h = crypto.createHash("md5");
            const agent = new https.Agent({ rejectUnauthorized: false });
            fetch("http://api.vendor.io/users");
            db.query("SELECT * FROM users WHERE id = " + id);
            """
        let found = Set(ids(contents + "\n", .typescript))
        XCTAssertTrue(found.isSuperset(of: ["weak-crypto", "disabled-tls-verification", "insecure-http-url", "sql-string-building"]))
    }

    func testAllowsLocalHttpAndXmlNamespaces() {
        let contents = "a = \"http://localhost:3000\"\nb = \"http://www.w3.org/2000/svg\"\nc = \"http://dev.test/x\"\n"
        XCTAssertFalse(ids(contents, .typescript).contains("insecure-http-url"))
    }

    func testAllowsSingleLabelHostsDTDsAndNamespaceDeclarations() {
        let allowed = [
            "url = \"http://wordpress\"", "url = \"http://ollama:11434/api\"", "a = 'http://nextjs/health'",
            "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">",
            "<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">",
            "<urlset xmlns:image=\"http://www.google.com/schemas/sitemap-image/1.1\">",
            "\"example\": \"<urlset xmlns=\\\"http://www.sitemaps.org/schemas/sitemap/0.9\\\">\"",
            "proxy_pass http://wordpress;", "http://host.docker.internal:8000", "http://api.example.com/x",
            "`http://<any-host>:5174/api`", "ENDPOINT=\"http://queue.invalid/run\"", "HOST=\"${HOST#http://}\""
        ]
        for line in allowed {
            XCTAssertFalse(ids(line + "\n", .typescript).contains("insecure-http-url"), line)
        }
        XCTAssertTrue(ids("fetch(\"http://api.vendor.io/x\")\n", .typescript).contains("insecure-http-url"))
        XCTAssertTrue(ids("<a href=\"http://vendor.io/a.dtd.html\">\n", .typescript).contains("insecure-http-url"))
    }

    func testWeakCryptoReadsDESAndECBOnlyAsCipherNames() {
        let prose = "\"description\": \"Beschreibung des Projekts\"\nconst title = \"La liste des ECBs\";\n"
        XCTAssertFalse(ids(prose, .typescript).contains("weak-crypto"))
        let ciphers = ["Cipher.getInstance(\"DES\");", "createCipheriv('des-ede3', key, iv);",
                       "openssl_encrypt($d, 'aes-128-ecb', $k);", "AES.new(key, AES.MODE_ECB)"]
        for line in ciphers {
            XCTAssertTrue(ids(line + "\n", .typescript).contains("weak-crypto"), line)
        }
    }

    func testFlagsPythonEvalPickleAndShellTrue() {
        let contents = "eval(x)\npickle.loads(b)\nyaml.load(s)\nyaml.load(s, Loader=yaml.SafeLoader)\nsubprocess.run(c, shell=True)\n"
        let found = ids(contents, .python)
        XCTAssertEqual(found.filter { $0 == "python-unsafe-deserialization" }.count, 2)
        XCTAssertTrue(found.contains("python-eval-exec"))
        XCTAssertTrue(found.contains("python-shell-injection"))
    }

    func testFlagsSkippedAndFocusedTestsAcrossLanguages() {
        XCTAssertTrue(ids("it.only(\"x\", () => {});\n", .typescript).contains("skipped-test"))
        XCTAssertTrue(ids("@pytest.mark.skip\n", .python).contains("skipped-test"))
        XCTAssertTrue(ids("\tt.Skip(\"later\")\n", .go).contains("skipped-test"))
        XCTAssertTrue(ids("@Disabled\n", .java).contains("skipped-test"))
        XCTAssertTrue(ids("throw XCTSkip(\"x\")\n", .swift).contains("skipped-test"))
    }

    func testFlagsSwiftDeadlockPatternsAndShellTracing() {
        let swift = ids("DispatchQueue.main.sync { }\nsemaphore.wait()\n", .swift)
        XCTAssertTrue(swift.contains("swift-main-sync") && swift.contains("swift-semaphore-wait"))
        XCTAssertTrue(ids("set -eux\n", .bash).contains("shell-debug-trace"))
    }

    func testFlagsShellCommandsBuiltFromVariables() {
        XCTAssertTrue(ids("execSync(`rm -rf ${dir}`);\n", .javascript).contains("js-shell-injection"))
        XCTAssertTrue(ids("exec.Command(\"sh\", \"-c\", cmd)\n", .go).contains("go-shell-injection"))
    }
}
