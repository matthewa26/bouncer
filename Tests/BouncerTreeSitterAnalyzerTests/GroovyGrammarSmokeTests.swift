import XCTest
import SwiftTreeSitter
import TreeSitterGroovy

/// Checks the pinned Groovy grammar loads into the tree-sitter runtime and parses Groovy and Gradle without errors.
final class GroovyGrammarSmokeTests: XCTestCase {
    func testParsesGroovyAndGradle() throws {
        let parser = Parser()
        try parser.setLanguage(Language(language: tree_sitter_groovy()))
        let source = """
            package demo
            import groovy.transform.CompileStatic

            /** Greets. */
            @CompileStatic
            class Greeter {
                String name
                def greet(int times) {
                    times.times { i -> println "Hi ${name} ${i}" }
                    try { risky() } catch (Exception e) { }
                    return name?.size() ?: 0
                }
            }
            dependencies {
                implementation 'org.slf4j:slf4j-api:2.0.9'
            }
            """
        let tree = try XCTUnwrap(parser.parse(source))
        let root = try XCTUnwrap(tree.rootNode)
        XCTAssertFalse(root.hasError)
    }
}
