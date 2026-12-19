# Vendored from tree-sitter-java

This directory's grammar sources are vendored unmodified from
[tree-sitter/tree-sitter-java](https://github.com/tree-sitter/tree-sitter-java) v0.23.5
(commit 94703d5a6bed02b98e438d7cad1136c01a60ba2c), MIT licensed (see `LICENSE`): `src/parser.c`, its
`src/tree_sitter/*.h`, and `include/java.h` (from upstream's `bindings/swift`). The grammar has no external scanner.

They are vendored rather than consumed as an SPM dependency for the same reason as the other
`CTreeSitter*` targets (see `CTreeSitterPython/NOTICE.md`).
