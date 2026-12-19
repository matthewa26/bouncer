import XCTest
import Foundation
import BouncerCore
import BouncerRules
@testable import BouncerTreeSitterAnalyzer

final class JavaSmellsTests: XCTestCase {
    private func lines(
        of ruleID: String, in contents: String, file name: String = "src/main/java/demo/Example.java"
    ) throws -> [Int] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: [:])
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/\(name)"), language: .java, contents: contents)
        return try TreeSitterAnalyzer(spec: .java).analyze(file: file, context: context)
            .filter { $0.ruleID == ruleID }.map(\.line)
    }

    // MARK: java-command-execution

    func testFlagsCommandsBuiltFromStrings() throws {
        let source = """
            class Runner {
                private final Runtime runtime = Runtime.getRuntime();

                void run(String dir, String name, String[] args) throws Exception {
                    Runtime.getRuntime().exec("ls " + dir);
                    runtime.exec(String.format("tar -xf %s", name));
                    String command = "rm -rf " + dir;
                    Runtime.getRuntime().exec(command);
                    new ProcessBuilder("sh", "-c", "grep " + name).start();
                    new ProcessBuilder(List.of("bash", "-c", name)).start();
                    Runtime.getRuntime().exec(new String[] { "cmd.exe", "/c", name });
                    Runtime.getRuntime().exec("ls -la");
                    new ProcessBuilder("git", "log", name).start();
                    new ProcessBuilder(args).start();
                    Runtime.getRuntime().exec("du " + "-sh");
                    executor.exec("ls " + dir);
                }
            }
            """
        XCTAssertEqual(try lines(of: "java-command-execution", in: source), [5, 6, 8, 9, 10, 11])
    }

    // MARK: java-xxe

    func testFlagsXMLFactoriesCreatedWithoutHardening() throws {
        let source = """
            class Parsers {
                Document parse(InputStream input) throws Exception {
                    DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
                    return factory.newDocumentBuilder().parse(input);
                }

                Document parseSafely(InputStream input) throws Exception {
                    DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
                    factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
                    return factory.newDocumentBuilder().parse(input);
                }

                void stream(Reader reader) throws Exception {
                    XMLInputFactory streams = XMLInputFactory.newFactory();
                    SAXParserFactory sax = javax.xml.parsers.SAXParserFactory.newInstance();
                    TransformerFactory transformers = TransformerFactory.newInstance();
                    transformers.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
                }

                void unrelated() {
                    Widget widget = WidgetFactory.newInstance();
                }
            }
            """
        XCTAssertEqual(try lines(of: "java-xxe", in: source), [3])
        let unsafe = source.replacingOccurrences(of: "transformers.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, \"\");",
                                                 with: "")
        XCTAssertEqual(try lines(of: "java-xxe", in: unsafe), [3, 14, 15, 16])
    }

    // MARK: java-print-stack-trace

    func testFlagsPrintStackTraceOutsideTests() throws {
        let source = """
            class Loader {
                void load() {
                    try {
                        read();
                    } catch (IOException e) {
                        e.printStackTrace();
                        e.printStackTrace(System.err);
                        e.printStackTrace(new PrintWriter(buffer));
                    }
                }
            }
            """
        XCTAssertEqual(try lines(of: "java-print-stack-trace", in: source), [6, 7])
        XCTAssertEqual(try lines(of: "java-print-stack-trace", in: source, file: "src/test/java/demo/LoaderTest.java"),
                       [])
        XCTAssertEqual(try lines(of: "java-print-stack-trace", in: source, file: "lib/LoaderIT.java"), [])
    }

    // MARK: Examples

    func testRuleExamplesTripOnlyBeforeTheFix() throws {
        let examples = try RuleExampleFixture.all()
        for ruleID in ["java-command-execution", "java-xxe", "java-print-stack-trace"] {
            let example = try XCTUnwrap(examples[ruleID], "No example for \(ruleID)")
            XCTAssertNotEqual(try lines(of: ruleID, in: example.before), [], "\(ruleID) before")
            XCTAssertEqual(try lines(of: ruleID, in: example.after), [], "\(ruleID) after")
        }
    }
}
