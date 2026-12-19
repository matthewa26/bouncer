import XCTest
import Foundation
import SwiftTreeSitter
import TreeSitterGroovy
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class GroovyModuleFactsTests: XCTestCase {
    private func facts(_ contents: String) throws -> ModuleFacts {
        let parser = Parser()
        try parser.setLanguage(SwiftTreeSitter.Language(language: tree_sitter_groovy()))
        let root = try XCTUnwrap(parser.parse(contents)?.rootNode)
        return GroovyModuleFacts().facts(root: root) { node in
            Range(node.range, in: contents).map { String(contents[$0]) }
        }
    }

    func testRecordsPlainStaticAliasedAndWildcardImports() throws {
        let contents = """
            package com.acme.billing

            import com.acme.core.Money
            import com.acme.core.Customer as Client
            import static com.acme.core.Rounding.halfUp
            import static com.acme.core.Limits.*
            import com.acme.ledger.*
            import java.time.*

            class Invoice {
                Money total
                Client client
                Ledger ledger = new Ledger()
                Instant issued
                String note
                def post() { ledger.add(halfUp(total)); new Invoice() }
            }
            """
        let imports = try facts(contents).imports
        XCTAssertEqual(imports.map(\.specifier), [
            "com.acme.core.Money", "com.acme.core.Customer", "static com.acme.core.Rounding.halfUp",
            "static com.acme.core.Limits.*", "com.acme.ledger.Instant", "com.acme.ledger.Ledger",
            "java.time.Instant", "java.time.Ledger"
        ])
        XCTAssertEqual(imports.prefix(4).map(\.names), [["Money"], ["Client"], ["halfUp"], ["*"]])
        XCTAssertEqual(imports.map(\.line), [3, 4, 5, 6, 7, 7, 8, 8])
    }

    func testExportsTopLevelTypesAndRecordsReferences() throws {
        let contents = """
            package com.acme.shapes

            import com.acme.geometry.Point

            interface Shape { double area() }
            abstract class Base implements Shape { Point origin }
            trait Named { String label() { "shape" } }
            enum Unit { CM, INCH }
            class Square extends Base implements Named {
                static class Corner {}
                double side
                double area() { side * side }
            }
            def helper(x) { "${x.size} $origin" }
            """
        let module = try facts(contents)
        XCTAssertEqual(module.exports.map(\.name), ["Shape", "Base", "Named", "Unit", "Square"])
        XCTAssertEqual(module.exports.map(\.line), [5, 6, 7, 8, 9])
        XCTAssertTrue(Set(module.references).isSuperset(of: ["Point", "side", "size", "origin", "x"]))
        XCTAssertFalse(module.references.contains("geometry"))
        XCTAssertTrue(module.imports.allSatisfy { $0.specifier == "com.acme.geometry.Point" })
    }

    func testReadsInheritanceFieldsAndMethods() throws {
        let contents = """
            @CompileStatic
            abstract class Document {
                abstract String title()
            }
            class Invoice extends Document<Line> implements Payable, Comparable<Invoice> {
                private String number
                static int created = 0
                def owner
                String title() { number }
                void close() {}
                void reopen() { throw new UnsupportedOperationException("closed") }
            }
            interface Payable extends Settled { void pay(BigDecimal amount) }
            trait Audited implements Tracked { void audit() {} }
            enum Status implements Labeled { OPEN, PAID
                String label() { name() }
            }
            """
        let types = try facts(contents).structure.types
        XCTAssertEqual(types.map(\.name), ["Document", "Invoice", "Payable", "Audited", "Status"])
        XCTAssertEqual(types.map(\.kind), [.abstractClass, .class, .interface, .other, .enum])
        XCTAssertEqual(types.map(\.supertypes), [[], ["Document", "Payable", "Comparable"], ["Settled"],
                                                 ["Tracked"], ["Labeled"]])
        XCTAssertEqual(types[0].methods, ["title"])
        XCTAssertEqual(types[1].fields, ["number:String", "owner"])
        XCTAssertEqual(types[1].methods, ["title", "close", "reopen"])
        XCTAssertEqual(types[1].empty, ["close"])
        XCTAssertEqual(types[1].refused, ["reopen"])
        XCTAssertEqual(types[3].methods, ["audit"])
    }

    func testRecordsFunctionsWithOwnersAndSwitches() throws {
        let contents = """
            class Router {
                String route(String path, int depth = 1) {
                    switch (this.mode) {
                        case 'fast': return path
                        default: return ''
                    }
                }
            }
            trait Greets { def greet(name) { "hi $name" } }
            def "adds two numbers"() { 1 + 1 }
            def script(def a) { a }
            """
        let structure = try facts(contents).structure
        let functions = structure.functions.map {
            "\($0.owner ?? "-").\($0.name)(\($0.parameters.joined(separator: ",")))->\($0.returns ?? "")"
        }
        XCTAssertEqual(functions, [
            "Router.route(path:String,depth:int)->String", "Greets.greet(name)->", "-.adds two numbers()->",
            "-.script(a)->"
        ])
        XCTAssertEqual(structure.switches.map(\.subject), ["mode"])
    }

    func testGradleScriptsAndPipelinesDeclareNothing() throws {
        let gradle = """
            plugins { id 'groovy' }
            dependencies {
                implementation "org.codehaus.groovy:groovy:3.0.0"
                testImplementation 'org.spockframework:spock-core:2.3'
            }
            tasks.register('hello') { doLast { println 'hello' } }
            """
        let pipeline = """
            pipeline {
                agent any
                stages { stage('Build') { steps { sh './gradlew build' } } }
            }
            """
        for contents in [gradle, pipeline] {
            let module = try facts(contents)
            XCTAssertEqual(module.imports, [])
            XCTAssertEqual(module.exports, [])
            XCTAssertEqual(module.structure.types, [])
        }
    }
}
