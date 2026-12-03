import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class CModuleFactsTests: XCTestCase {
    private func facts(_ contents: String, spec: TreeSitterLanguageSpec = .cpp, path: String = "/repo/src/a.cpp")
        throws -> ModuleFacts {
        let language: BouncerCore.Language = spec.coreLanguage
        let file = SourceFile(path: URL(fileURLWithPath: path), language: language, contents: contents)
        return try XCTUnwrap(try TreeSitterAnalyzer(spec: spec).moduleFacts(file: file))
    }

    func testRecordsQuotedAndSystemIncludes() throws {
        let contents = """
            #include "util/log.h"
            #include <stdio.h>
            #ifdef HAVE_THREADS
            #include "threads.h"
            #endif
            """
        let imports = try facts(contents, spec: .c, path: "/repo/src/a.c").imports
        XCTAssertEqual(imports.map(\.specifier), ["util/log.h", "<stdio.h>", "threads.h"])
        XCTAssertEqual(imports.map(\.line), [1, 2, 4])
    }

    func testRecordsClassesWithBasesFieldsAndMethods() throws {
        let contents = """
            namespace geo {
            class Shape {
            public:
                virtual ~Shape() = default;
                virtual double area() const = 0;
                void reset() {}
            protected:
                double width_, height_;
                Node *next_;
            };
            class Circle : public Shape, private ui::Drawable<Circle> {
            public:
                explicit Circle(double radius) : radius_(radius) {}
                double area() const override { throw std::logic_error("todo"); }
            private:
                double radius_;
            };
            struct Point { int x; int y; };
            }
            """
        let types = try facts(contents).structure.types
        XCTAssertEqual(types.map(\.name), ["Shape", "Circle", "Point"])
        XCTAssertEqual(types.map(\.kind), [.abstractClass, .class, .struct])
        XCTAssertEqual(types[1].supertypes, ["Shape", "Drawable"])
        XCTAssertEqual(types[0].fields, ["width_", "height_", "next_"])
        XCTAssertEqual(types[0].methods, ["destructor", "area", "reset"])
        XCTAssertEqual(types[0].empty, ["reset"])
        XCTAssertEqual(types[0].refused, ["area"])
        XCTAssertEqual(types[1].refused, ["area"])
    }

    func testRecordsFunctionsWithTheirOwnersAndSwitches() throws {
        let contents = """
            Circle::Circle(double r) {}
            void Circle::scale(double factor, int times) {}
            static int helper(int *values, size_t count) {
                switch (count) {
                case 1: return 1;
                case 2: return 2;
                default: return 0;
                }
            }
            """
        let structure = try facts(contents).structure
        XCTAssertEqual(structure.functions.map(\.name), ["Circle.init", "scale", "helper"])
        XCTAssertEqual(structure.functions.map(\.owner), ["Circle", "Circle", nil])
        XCTAssertEqual(structure.functions.map(\.parameters), [["r"], ["factor", "times"], ["values", "count"]])
        XCTAssertEqual(structure.switches.map(\.cases), [["1", "2"]])
    }
}
