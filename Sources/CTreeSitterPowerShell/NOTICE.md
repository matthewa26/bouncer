# Vendored from tree-sitter-powershell

This directory's grammar sources are vendored unmodified from
[airbus-cert/tree-sitter-powershell](https://github.com/airbus-cert/tree-sitter-powershell)
(commit 65ea6919e816a7ac142acec7ee72757f89db8439; the project has no releases), MIT licensed (see `LICENSE`):
`src/{parser,scanner}.c`, its `src/tree_sitter/*.h`, and `include/powershell.h` (from upstream's `bindings/swift`).

They are vendored rather than consumed as an SPM dependency because upstream's `Package.swift` only compiles
`scanner.c` when it exists relative to the current directory, which isn't the package's own directory when it's built
as a dependency, so the external scanner is left out and the link fails.
