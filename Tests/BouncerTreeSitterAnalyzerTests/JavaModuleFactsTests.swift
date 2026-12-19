import XCTest
import Foundation
import SwiftTreeSitter
import CTreeSitterJava
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class JavaModuleFactsTests: XCTestCase {
    private func facts(_ contents: String) throws -> ModuleFacts {
        let parser = Parser()
        try parser.setLanguage(SwiftTreeSitter.Language(language: tree_sitter_java()))
        let root = try XCTUnwrap(parser.parse(contents)?.rootNode)
        return JavaModuleFacts().facts(root: root) { node in
            Range(node.range, in: contents).map { String(contents[$0]) }
        }
    }

    func testRecordsClassStaticAndWildcardImports() throws {
        let contents = """
            package com.acme.billing;

            import com.acme.core.Money;
            import static com.acme.core.Rounding.halfUp;
            import static com.acme.core.Limits.*;
            import com.acme.ledger.*;

            class Invoice {
                private Money total;
                private Ledger ledger = new Ledger();
                private Instant issued;

                void post() { ledger.add(halfUp(total)); }
            }
            """
        let imports = try facts(contents).imports
        XCTAssertEqual(imports.map(\.specifier), [
            "com.acme.core.Money", "static com.acme.core.Rounding.halfUp", "static com.acme.core.Limits.*",
            "com.acme.ledger.Instant", "com.acme.ledger.Ledger"
        ])
        XCTAssertEqual(imports.prefix(3).map(\.names), [["Money"], ["halfUp"], ["*"]])
        XCTAssertEqual(imports.map(\.line), [3, 4, 5, 6, 6])
    }

    func testExportsTopLevelTypesAndRecordsReferences() throws {
        let contents = """
            package com.acme.shapes;

            import com.acme.geometry.Point;

            public interface Shape { double area(); }
            abstract class Base implements Shape { Point origin; }
            enum Unit { CM, INCH }
            record Size(double width, double height) { }
            @interface Measured { }
            """
        let module = try facts(contents)
        XCTAssertEqual(module.exports.map(\.name), ["Shape", "Base", "Unit", "Size", "Measured"])
        XCTAssertEqual(module.exports.map(\.line), [5, 6, 7, 8, 9])
        XCTAssertTrue(Set(module.references).isSuperset(of: ["Point", "origin", "width"]))
        XCTAssertFalse(module.references.contains("geometry"))
    }

    func testReadsInheritanceFieldsAndMethods() throws {
        let contents = """
            public abstract class Document {
                abstract String title();
            }
            class Invoice extends Document implements Payable, Comparable<Invoice> {
                private String number;
                private static int created = 0;
                List<Line> lines, extras;
                String title() { return number; }
                void close() { }
                void reopen() { throw new UnsupportedOperationException("closed"); }
                Invoice(String number) { this.number = number; }
            }
            interface Payable extends Settled, Tracked { void pay(BigDecimal amount); }
            enum Status implements Labeled {
                OPEN, PAID;
                String label() { return name(); }
            }
            """
        let types = try facts(contents).structure.types
        XCTAssertEqual(types.map(\.name), ["Document", "Invoice", "Payable", "Status"])
        XCTAssertEqual(types.map(\.kind), [.abstractClass, .class, .interface, .enum])
        XCTAssertEqual(types.map(\.supertypes), [[], ["Document", "Payable", "Comparable"], ["Settled", "Tracked"],
                                                 ["Labeled"]])
        XCTAssertEqual(types[0].methods, ["title"])
        XCTAssertEqual(types[1].fields, ["number:String", "lines:List<Line>", "extras:List<Line>"])
        XCTAssertEqual(types[1].methods, ["title", "close", "reopen"])
        XCTAssertEqual(types[1].empty, ["close"])
        XCTAssertEqual(types[1].refused, ["reopen"])
        XCTAssertEqual(types[3].methods, ["label"])
    }

    func testRecordsFunctionsWithOwnersAndSwitches() throws {
        let contents = """
            class Router {
                Router(Config config) { }
                String route(String path, int depth) {
                    switch (this.mode) {
                        case FAST: return path;
                        default: return "";
                    }
                }
            }
            """
        let structure = try facts(contents).structure
        let functions = structure.functions.map {
            "\($0.owner ?? "-").\($0.name)(\($0.parameters.joined(separator: ",")))->\($0.returns ?? "")"
        }
        XCTAssertEqual(functions, ["Router.Router.init(config:Config)->", "Router.route(path:String,depth:int)->String"])
        XCTAssertEqual(structure.switches.map(\.subject), ["mode"])
    }
}
