import XCTest
@testable import BouncerCore

final class LanguageTests: XCTestCase {
    func testMapsObjectiveCAndObjectiveCPlusPlusExtensions() {
        XCTAssertEqual(Language.from(fileExtension: "m"), .objc)
        XCTAssertEqual(Language.from(fileExtension: "MM"), .objc)
        XCTAssertEqual(Language.from(fileExtension: "h"), .c)
    }

    func testSniffsObjectiveCHeadersByTheirDirectives() {
        let markers = [
            "@interface Foo : NSObject\n@end\n", "@protocol Doer\n@end\n", "@class Foo;\n", "@import Foundation;\n",
            "#import <Foundation/Foundation.h>\n", "NS_ASSUME_NONNULL_BEGIN\nNS_ASSUME_NONNULL_END\n",
            "  @property (nonatomic) int count;\n"
        ]
        for header in markers {
            XCTAssertEqual(Language.from(fileExtension: "h", contents: header), .objc, header)
        }
    }

    func testKeepsPlainCHeadersAsC() {
        let header = "#ifndef FOO_H\n#define FOO_H\n#include <stdio.h>\n// @interface in a comment\nint foo(void);\n#endif\n"
        XCTAssertEqual(Language.from(fileExtension: "h", contents: header), .c)
    }

    func testOnlySniffsHeaders() {
        XCTAssertEqual(Language.from(fileExtension: "c", contents: "#import <x.h>\n"), .c)
        XCTAssertEqual(Language.from(fileExtension: "swift", contents: "@interface\n"), .swift)
    }

    func testGroovyCoversGradleScriptsAndJenkinsPipelines() {
        for fileExtension in ["groovy", "gradle", "GVY", "gy", "gsh"] {
            XCTAssertEqual(Language.from(fileExtension: fileExtension), .groovy, fileExtension)
        }
        XCTAssertEqual(Language.from(file: URL(fileURLWithPath: "/repo/ci/Jenkinsfile")), .groovy)
        XCTAssertEqual(Language.from(file: URL(fileURLWithPath: "/repo/Jenkinsfile"), contents: "pipeline {}\n"), .groovy)
        XCTAssertEqual(Language.from(file: URL(fileURLWithPath: "/repo/Makefile")), .other(""))
    }

    func testSniffsCPlusPlusHeaders() {
        let markers = [
            "namespace geo {\n}\n", "template <typename T>\nT twice(T x);\n", "class Widget {\npublic:\n};\n",
            "struct Point {\n  private:\n  int x;\n};\n", "using namespace std;\n"
        ]
        for header in markers {
            XCTAssertEqual(Language.from(fileExtension: "h", contents: header), .cpp, header)
        }
        XCTAssertEqual(Language.from(fileExtension: "h", contents: "@interface Foo\n@end\nclass Bar;\n"), .objc)
        XCTAssertEqual(Language.from(fileExtension: "h", contents: "struct point { int x; };\nint classify(int);\n"), .c)
    }
}
