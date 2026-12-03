import XCTest
import SwiftTreeSitter
import CTreeSitterJava

/// Checks the vendored Java grammar loads into the tree-sitter runtime and parses modern Java without errors.
final class JavaGrammarSmokeTests: XCTestCase {
    func testParsesJava() throws {
        let parser = Parser()
        try parser.setLanguage(Language(language: tree_sitter_java()))
        let source = """
            package demo;

            import java.util.List;
            import static java.util.Objects.requireNonNull;

            /** Totals invoices. */
            public final class Ledger implements AutoCloseable {
                private final List<Integer> amounts;

                public Ledger(List<Integer> amounts) { this.amounts = requireNonNull(amounts); }

                public int total() {
                    return amounts.stream().mapToInt(Integer::intValue).sum();
                }

                public String label(Object value) {
                    return switch (value) {
                        case Integer i when i > 0 -> "positive";
                        case String s -> s;
                        default -> "other";
                    };
                }

                @Override public void close() { }
            }

            record Point(int x, int y) { }
            """
        let tree = try XCTUnwrap(parser.parse(source))
        XCTAssertFalse(try XCTUnwrap(tree.rootNode).hasError)
    }
}
