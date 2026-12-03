# Configuration

The `.bouncer` file format, how global and per-repo settings combine, and every top-level
section.

## Where settings live

Settings live in a plain JSON `.bouncer` file, in two possible locations:

- `~/.bouncer` for global defaults that apply everywhere.
- `<repo>/.bouncer` for settings specific to one repository.

When both exist, the repo's settings win over the global ones, field by field. If the repo
doesn't set a particular field, the global value (or the built-in default) still applies. The
one exception is `hooks`, which is additive rather than override-by-more-specific: a hook
declared globally and a hook declared in the repo both run.

## A complete example

```json
{
  "output": { "verbosity": "normal" },
  "coverage": {
    "enabled": true,
    "format": "auto",
    "reportPath": "coverage/lcov.info",
    "threshold": 80
  },
  "rules": {
    "long-function": { "severity": "warning", "params": { "maxLines": 40 } },
    "missing-documentation": { "params": { "scope": "public" } }
  },
  "customRules": [
    {
      "id": "no-print-statements",
      "type": "pattern",
      "pattern": "\\bprint\\(",
      "message": "Use a logger instead of print.",
      "severity": "warning"
    }
  ],
  "hooks": {
    "preCheck": ["swift test --enable-code-coverage"]
  },
  "exclude": ["Tests/**", "*.md"]
}
```

## Sections

### `output`

Controls console rendering. `verbosity` is one of `verbose`, `normal`, `quiet`, or `condensed`
(see ``OutputVerbosity``). It affects console output; `--format table` uses only `condensed`
(the summary line alone), and `--format json` and `--format html` always hold the complete
findings regardless of this setting, since machine consumers want completeness.

`saveRun` (default `true`) makes `review` save its result to `.bouncer-cache/last-run.json` at the
repo root, so the next `review` analyzes only the files whose contents changed since; see
<doc:GettingStarted>. Set it to `false` to turn saved runs off; `--no-save-run` does the same for
one run.

### `coverage`

Bouncer never runs your test suite. It only parses a coverage report that already exists on
disk. `format` is `"lcov"`, `"xccov"`, or `"auto"` (sniffed from the report path); LCOV works on
every platform, while `.xcresult`/xccov is macOS-only. `threshold` is the minimum acceptable
line coverage percentage. A below-threshold result becomes an ordinary finding with rule ID
`coverage-threshold`, so it flows through baseline filtering and severity thresholds like
everything else.

### `rules`

Every built-in rule can be enabled, disabled, re-severitied, and parameterized here, keyed by
its rule ID. See <doc:RuleCatalog> for the full list of IDs and their parameters.
A key Bouncer doesn't read in a rule entry or one of its `overrides`, such as `parameters` for
`params` or a typo like `severty`, is ignored, so the rule would run with its defaults. Loading the
file prints a warning to standard error naming the file, the rule, and the key, with the key it was
probably meant to be, and goes on: the file still loads.

An entry can also scope its rule by path, so one repo can hold its library code to a stricter
standard than its tests, examples, or docs:

```json
"rules": {
  "insecure-http-url": { "exclude": ["tests/**", "docs/**"] },
  "magic-number": { "include": ["src/**"] },
  "long-function": {
    "severity": "warning",
    "overrides": [
      { "paths": ["tests/**"], "severity": "info", "params": { "maxLines": 80 } },
      { "paths": ["tests/fixtures/**"], "enabled": false }
    ]
  }
}
```

- `include`: globs a file must match one of for the rule to run in it. Unset, the rule runs in
  every file.
- `exclude`: globs whose files the rule never runs in. Unlike the top-level `exclude`, the files
  are still analyzed by every other rule.
- `overrides`: a list of `{ "paths": [...], "enabled", "severity", "params" }`, each setting any
  of the three in the files its `paths` globs match. Every matching override applies in order,
  and `params` merge key by key over the rule's own, so the last matching override to set a
  field wins.

Globs are relative to the repo root and use the same syntax as the top-level `exclude`: `*`
matches within one directory, `**` across directories, and `?` one character. `include` and
`exclude` decide where the rule runs at all and are final, so no override switches it back on
outside them. Within them, an override can switch a rule that's off by default on, such as an
opt-in rule enabled only in `lib/**`.

Path settings work for every kind of rule. Per-file rules, including `customRules`, see the
settings of the file they're reading. Rules that look across files (project rules such as
`duplicate-code`, change rules such as `complexity-ratchet`, and `coverage-threshold`) run with
the whole-repo settings, switched on if an override switches them on anywhere, and each of
their findings is then kept, dropped, or re-graded by the file it's reported in. For
`duplicate-code`, that's the file holding the copy that's reported. Their `params` overrides
don't apply, since one finding can span several files.

When config layers merge (a profile, `~/.bouncer`, then the repo's `.bouncer`), a higher
layer's `include` or `exclude` replaces a lower layer's, and its `overrides` are appended after
the lower layer's, so they win wherever both match. A repo can therefore re-grade a path a
profile already overrides, or clear a profile's `exclude` with `"exclude": []`. Changing any
of these settings changes the saved run's key, so the next `review` analyzes every file again.

### `customRules`

Declares your own pattern-based checks without writing Swift. Each entry needs an `id`, a
`type` (only `"pattern"` is supported currently), a `pattern` (a regular expression), and a
`message`. `severity` defaults to `warning`. With `"codeOnly": true`, the pattern reads each line's
code alone, with strings' contents and comments blanked, so a name mentioned in a comment doesn't match.
A custom rule's ID can also be keyed under `rules`, to re-grade it or scope it by path like any built-in rule.

### `suppressionComments`

Honours another tool's suppression comments as if they were Bouncer's own (see
<doc:Configuration#Suppressing-findings-in-code>), so a codebase that already silences a check inline
needn't say it twice. Each entry describes one tool:

- `pattern`: a regular expression matching one directive. Its `rule` named group holds the tool's
  check names (several, separated by commas or spaces, are fine); without one, a directive covers
  every check in `rules`. Its `scope` named group says how far the directive reaches.
- `scope`: the reach of a directive whose `scope` group is missing or empty: `line` (the default,
  the comment's own line), `next-line` (the next line that isn't blank), a number `n` (the comment's
  line and the `n` lines after it), `all` (to the next `enable` match naming the check, or the end
  of the file), or `file`.
- `enable`: a regular expression matching a directive that switches a check back on, ending an
  `all` scope, with an optional `rule` group.
- `rules`: the tool's check names, each mapped to the Bouncer rule ID, or list of IDs, it stands
  for. A check it doesn't map is ignored.

curl's `checksrc` takes `/* !checksrc! disable BANNEDFUNC 1 */` for the next line and
`/* !checksrc! disable LONGLINE all */` … `/* !checksrc! enable LONGLINE */` for a stretch:

```json
"suppressionComments": [
  {
    "pattern": "!checksrc! disable (?<rule>[A-Z]+)(?: (?<scope>[0-9]+|all))?",
    "enable": "!checksrc! enable (?<rule>[A-Z]+)",
    "scope": "1",
    "rules": {
      "BANNEDFUNC": "banned-function", "LONGLINE": "long-lines", "TYPEDEFSTRUCT": "c-typedef-struct",
      "ASSIGNWITHINCONDITION": "c-assignment-in-condition", "EQUALSNULL": "c-explicit-null-comparison"
    }
  }
]
```

clang-tidy's `// NOLINT(check)` and flake8's `# noqa: E501` cover their own line, so they need only
a `pattern` and `rules`: `"NOLINT\\((?<rule>[^)]*)\\)"` and `"# noqa: (?<rule>[A-Z0-9, ]+)"`. For
`// NOLINTNEXTLINE(check)`, add an entry with `"scope": "next-line"`. Only checksrc counts warnings
rather than lines for `disable X 1`; Bouncer reads the number as lines. A pattern that doesn't
compile stops the run with an error. Comments these entries describe apply wherever Bouncer's own
do, so a finding they silence never reaches the baseline.

### `hooks`

Shell commands to run around a check. The motivating case is regenerating a coverage report
right before Bouncer reads it, so `coverage.threshold` is never evaluated against stale data.
See <doc:Hooks> for the full trust model, since a repo-committed `.bouncer` declaring hooks is
a real trust boundary and Bouncer gates it accordingly.

### `exclude`

Glob patterns, relative to the repo root, excluded from every check. Bouncer already skips a
handful of conventionally-noisy directories (`.git`, `node_modules`, `.build`, and similar) on
its own, along with the AWS CDK's synthesized output (`cdk.out`, `cdktf.out`). It also skips license and
notice files anywhere in the tree: `LICENSE`, `LICENCE`, `COPYING`, `NOTICE`, and `UNLICENSE`, in any
case, alone or with an extension or suffix (`LICENSE.md`, `COPYING.txt`, `LICENSE-MIT`), since they're
legal text rather than code. And it skips dependency lockfiles, which are generated: `package-lock.json`,
`npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, `composer.lock`,
`Gemfile.lock`, `poetry.lock`, `Pipfile.lock`, `uv.lock`, `Cargo.lock`, `go.sum`, `Package.resolved`,
`packages.lock.json`, `pubspec.lock`, `mise.lock`, `flake.lock`, Terraform and OpenTofu's
`.terraform.lock.hcl`, and the CDK's `cdk.context.json`. `exclude` is for anything else you want left
alone, such as vendored code or other generated files. To keep only some rules out of some paths, use a
rule entry's own `exclude` or `include` instead (see `rules` above).

### `project`

```json
{ "project": { "inCheck": false } }
```

Project rules look across files rather than within one, such as `import-cycle` (see
<doc:RuleCatalog>). `bouncer review` always runs them, indexing the directory it reviews.
`bouncer check` skips them by default to keep pre-commit hooks fast; set `inCheck` to `true` to
have `check` index the whole repo (honoring `exclude`) and report project findings in the staged
files, such as a new import cycle that passes through one.

Each file's imports and exports are cached in `.bouncer-cache/facts.json` at the repo root,
keyed by the file's content, so unchanged files aren't re-parsed. Add `.bouncer-cache/` to your
`.gitignore`; deleting it is always safe.

### `agent`

```json
{ "agent": { "refresh": "next-scan", "workOrder": "quick-fixes-first" } }
```

How Bouncer behaves when a coding agent drives it through `bouncer mcp` (see <doc:Agents>).
`refresh` decides when the server notices files that changed on disk while the agent works:

- `"next-scan"` (the default): results stay as they were until the agent scans again, or until
  `verify` re-checks the files it edited.
- `"immediate"`: before every answer, the server re-checks any file that changed. Always current,
  but slower on large repos.

`bouncer configure` asks about it, recommending `"immediate"` for repos under 5,000 analyzable
files and `"next-scan"` above that.

`workOrder` decides what the server recommends an agent fix first. Each rule has a fix cost,
`mechanical` (a local fix, such as a force unwrap or a missing doc comment) or `refactor` (the code
has to be restructured, such as a long function or duplicated code):

- `"quick-fixes-first"` (the default): every mechanical finding before any refactor; within each,
  errors before warnings before info.
- `"severity-first"`: errors before warnings before info, whatever the effort; within each
  severity, mechanical before refactor.

`bouncer configure` asks about it right after `refresh`, recommending `"quick-fixes-first"`.

### `jobs`

```json
{ "jobs": 4 }
```

How many files to analyze at once. Without it, Bouncer uses one thread per active processor
core. The per-file pass, a saved run's re-checks, and the project pass's parsing of files outside
the target set all spread across that many threads; the project rules themselves, and every
other step, run in turn. Results don't depend on it: the report is the same, in the same order,
at any setting, and changing it never discards a saved run. Set `1` to analyze one file at a
time, such as on a shared CI machine. It must be at least `1`. The `--jobs`/`-j` flag on
`check`, `review`, and `baseline update` overrides it for one run; `bouncer mcp`, which takes no
flags, reads it from here.

### `profile`

Selects a profile, a named preset applied as the base layer beneath everything else. It can be
`"kirby"` (bundled; see <doc:KirbyMode>) or one of your own. A repo's `profile` wins over the
global one, and `--profile` wins over both. See <doc:Profiles>.

## Suppressing findings in code

A `.bouncer` file turns a rule off everywhere. To silence one rule in one place instead, put a
`bouncer:` comment in the file. It works in any comment style (`//`, `#`, `--`, `/* */`,
`<!-- -->`, `;`), so the same syntax covers every language Bouncer reads:

```swift
protocol ImportResolver { // bouncer:disable-line parallel-inheritance -- one per language, by design

// bouncer:disable-next-line magic-number
let retries = 7

// bouncer:disable long-function, cyclomatic-complexity
func generatedParser() { … }
// bouncer:enable long-function, cyclomatic-complexity
```

```python
# bouncer:disable-file duplicate-code -- generated from the schema
```

- `bouncer:disable-line <rules>` covers the line the comment is on.
- `bouncer:disable-next-line <rules>` covers the next line that isn't blank or another directive,
  so several can be stacked above one line.
- `bouncer:disable <rules>` covers every line until a `bouncer:enable` that names the rule, or
  the end of the file. Each rule is re-enabled separately.
- `bouncer:disable-file <rules>` covers the whole file.

List rules by ID, separated by commas or spaces; there's no blanket "disable everything", so
every suppression says what it silences. Anything after ` -- ` is a free-text reason, ignored by
Bouncer but useful to the next reader. Suppressions apply to every kind of finding, per-file,
project, and change rules alike, as long as it lands in the file holding the comment; a project
finding reported in another file is suppressed there. A suppressed finding never reaches the
baseline, so `baseline update` doesn't record it.

## Command-line overrides

Most settings can also be set per-invocation with a flag, which takes precedence over both
config layers for that one run: `--severity-threshold`, `--format` (`console`, `table`, `json`, or
`html`; see <doc:GettingStarted>), `--output`, `--verbosity`,
`--profile`, `--progress`, `--verbose`, `--jobs`, and (on `review`) `--coverage-report`/`--coverage-format`
and `--full`/`--from-last-run`/`--no-save-run`. Run `bouncer check --help`
or `bouncer review --help` for the complete flag list.
