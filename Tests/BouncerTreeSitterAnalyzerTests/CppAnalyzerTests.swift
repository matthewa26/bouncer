import XCTest
import Foundation
import BouncerCore
@testable import BouncerTreeSitterAnalyzer

final class CppAnalyzerTests: XCTestCase {
    private func findings(
        _ contents: String, file name: String = "src/widget.cpp", settings: [String: RuleSettings] = [:]
    ) throws -> [Finding] {
        let context = AnalysisContext(repoRoot: URL(fileURLWithPath: "/repo"), ruleSettings: settings)
        let url = URL(fileURLWithPath: "/repo/\(name)")
        let file = SourceFile(path: url, language: .cpp, contents: contents)
        return try TreeSitterAnalyzer(spec: .cpp).analyze(file: file, context: context)
    }

    private func messages(
        of ruleID: String, in contents: String, file: String = "src/widget.cpp",
        settings: [String: RuleSettings] = [:]
    ) throws -> [String] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.message)
    }

    private func lines(
        of ruleID: String, in contents: String, file: String = "src/widget.cpp",
        settings: [String: RuleSettings] = [:]
    ) throws -> [Int] {
        try findings(contents, file: file, settings: settings).filter { $0.ruleID == ruleID }.map(\.line)
    }

    private func setting(_ ruleID: String, _ values: [String: RuleParameterValue] = [:]) -> [String: RuleSettings] {
        [ruleID: RuleSettings(enabled: true, severity: .warning, parameters: RuleParameters(values: values))]
    }

    private func measuredNames(_ contents: String) throws -> [String] {
        let file = SourceFile(path: URL(fileURLWithPath: "/repo/a.cpp"), language: .cpp, contents: contents)
        return try XCTUnwrap(TreeSitterAnalyzer(spec: .cpp).measureFunctions(file: file)).map { $0.name ?? "" }
    }

    private let widget = """
        #include "widget.hpp"
        #include <vector>

        namespace ui {

        /// A resizable widget.
        class Widget : public Base {
        public:
            Widget(int size) : size_(size) {}
            ~Widget() {}
            Widget& operator=(const Widget& other) { return *this; }
            int size() const { return size_; }
            template <typename T> void store(T value) {}
            static int count();
        protected:
            void layout() {}
        private:
            void grow() { size_++; }
            int size_;
        };

        void Widget::resize(int n, bool animated) {
            auto step = [&](int value) {
                if (value > n) { return value * 3; }
                return value;
            };
            for (const auto& item : items_) {
                if (animated && item > 0) { step(item); }
            }
            try {
                apply();
            } catch (const std::exception& error) {
            }
        }

        }  // namespace ui
        """

    // MARK: Functions

    func testNamesMethodsConstructorsDestructorsOperatorsAndOutOfLineDefinitions() throws {
        XCTAssertEqual(try measuredNames(widget), [
            "constructor", "destructor", "operator=", "size", "store", "layout", "grow", "resize", ""
        ])
        XCTAssertEqual(try measuredNames("Widget::Widget() {}\nui::Box<T>::~Box() {}\nvoid ui::Box<T>::fill() {}\n"),
                       ["constructor", "destructor", "fill"])
    }

    func testMeasuresParametersBranchesAndFlagsOfAnOutOfLineMethod() throws {
        XCTAssertEqual(try messages(of: "boolean-parameter", in: widget),
                       ["Function \"resize\" has 1 boolean flag parameter(s), over the 0 limit."])
        // lambda's if (1 + 1 nesting) + range for (1) + nested if (2) + && (1) + catch (1) = 7
        XCTAssertEqual(try messages(of: "cognitive-complexity", in: widget,
                                    settings: setting("cognitive-complexity", ["max": .int(1)])),
                       ["Function \"resize\" has cognitive complexity 7, over the 1 limit."])
        // 1 + lambda's if + for + if + && + catch = 6
        XCTAssertEqual(try messages(of: "cyclomatic-complexity", in: widget,
                                    settings: setting("cyclomatic-complexity", ["max": .int(2)])),
                       ["Function \"resize\" has complexity 6, over the 2 limit."])
    }

    func testFlagsLongLambdasAsClosures() throws {
        XCTAssertEqual(try lines(of: "long-closure", in: widget, settings: setting("long-closure", ["maxLines": .int(2)])),
                       [23])
    }

    func testFlagsEmptyCatchMagicNumbersAndElseAfterReturn() throws {
        XCTAssertEqual(try lines(of: "empty-catch", in: widget), [32])
        XCTAssertEqual(try lines(of: "magic-number", in: widget), [24])
        let contents = """
            /// Picks.
            int pick(int code) {
              if (code < 0) {
                throw std::invalid_argument("negative");
              } else {
                return code;
              }
            }
            """
        XCTAssertEqual(try lines(of: "else-after-return", in: contents), [5])
    }

    func testTakesVisibilityFromAccessSectionsAndStructDefaults() throws {
        XCTAssertEqual(try messages(of: "missing-documentation", in: widget), [
            "Function \"constructor\" has no doc comment above its declaration.",
            "Function \"destructor\" has no doc comment above its declaration.",
            "Function \"operator=\" has no doc comment above its declaration.",
            "Function \"size\" has no doc comment above its declaration.",
            "Function \"store\" has no doc comment above its declaration."
        ])
        let contents = """
            struct Point { int norm() const { return 0; } };
            class Hidden { int secret() { return 0; } };
            namespace { int helper() { return 0; } }
            static int file_local() { return 0; }
            /** Documented. */
            int documented() { return 0; }
            """
        XCTAssertEqual(try lines(of: "missing-documentation", in: contents), [1])
    }

    func testAcceptsPascalCaseSnakeCaseAndOperatorNames() throws {
        let contents = """
            class string_view {};
            class HttpClient {};
            int ComputeTotal() { return 0; }
            bool operator==(const A& a, const A& b) { return true; }
            class badName {};
            """
        XCTAssertEqual(try messages(of: "naming-convention", in: contents),
                       ["type \"badName\" doesn't match the expected naming convention."])
    }

    // MARK: Types

    func testMeasuresClassesAndStructsButNotNamespaces() throws {
        let contents = """
            namespace geo {
            class Shape {
                int width_;
            };
            struct Point {
                int x;
            };
            }
            """
        let limit = setting("large-type", ["maxLines": .int(1)])
        XCTAssertEqual(try messages(of: "large-type", in: contents, settings: limit), [
            "Type \"Shape\" has 3 logical lines, over the 1-line limit.",
            "Type \"Point\" has 3 logical lines, over the 1-line limit."
        ])
    }

    func testFlagsGodClassesIncohesiveClassesAndDataClasses() throws {
        let contents = """
            #include "a.h"
            #include "b.h"

            class Holder {
            public:
                void read_name() { log(name_); }
                void write_name() { name_ = ""; }
                void read_size() { log(this->size_); }
                void write_size() { size_ = 0; }
            private:
                std::string name_;
                int size_;
            };

            class Record {
                int id_;
                std::string label_;
                void describe();
            };

            class Plain {
                int id_;
                std::string label_;
            };

            struct Pair {
                int first;
                int second;
            };
            """
        let god = setting("god-class", ["maxMembers": .int(5), "maxImportsForGodClass": .int(1)])
        XCTAssertEqual(try messages(of: "god-class", in: contents, settings: god),
                       ["Type \"Holder\" has 6 members in a file with 2 imports."])
        let cohesion = setting("lack-of-cohesion", ["maxGroups": .int(1)])
        XCTAssertEqual(try lines(of: "lack-of-cohesion", in: contents, settings: cohesion), [4])
        XCTAssertEqual(try lines(of: "data-class", in: contents, settings: setting("data-class")), [21])
    }

    func testFlagsLongSwitches() throws {
        let contents = """
            /// Names a code.
            const char* name(int code) {
                switch (code) {
                    case 1: return "one";
                    case 2: return "two";
                    default: return "many";
                }
            }
            """
        XCTAssertEqual(try messages(of: "switch-on-type-smell", in: contents,
                                    settings: setting("switch-on-type-smell", ["maxBranches": .int(2)])),
                       ["Switch has 3 branches, over the 2-branch limit."])
    }

    // MARK: Tests

    func testFlagsGoogleTestAndCatch2TestsWithoutAssertions() throws {
        let contents = """
            TEST(WidgetTest, Grows) {
                EXPECT_EQ(Widget(2).size(), 2);
            }

            TEST_F(WidgetFixture, Runs) {
                widget.run();
            }

            TEST_CASE("widgets grow", "[widget]") {
                REQUIRE(Widget(2).size() == 2);
            }

            TEST_CASE("widgets run", "[widget]") {
                Widget(2).run();
            }
            """
        XCTAssertEqual(try lines(of: "test-without-assertions", in: contents, file: "tests/widget_test.cpp"), [5, 13])
        XCTAssertEqual(try lines(of: "missing-documentation", in: contents), [])
    }

    // MARK: Rules that ran before parsing

    func testKeepsTheTextAndPatternRules() throws {
        let contents = """
            #include <iostream>
            using namespace std;

            /// Makes a widget.
            Widget* make() {
                std::cout << "DEBUG made" << std::endl;
                return new Widget();
            }
            """
        let ruleIDs = try findings(contents).map(\.ruleID)
        for ruleID in ["cpp-debug-print", "cpp-raw-new-delete", "cpp-using-namespace-std"] {
            XCTAssertTrue(ruleIDs.contains(ruleID), ruleID)
        }
    }

    func testFlagsShellCommandsAndFormatStringsInCPlusPlus() throws {
        let contents = """
            /// Runs.
            void run(const std::string& command) {
                std::system(command.c_str());
                std::printf(command.c_str());
            }
            """
        XCTAssertEqual(try lines(of: "c-command-injection", in: contents), [3])
        XCTAssertEqual(try lines(of: "c-format-string", in: contents), [4])
    }
}
