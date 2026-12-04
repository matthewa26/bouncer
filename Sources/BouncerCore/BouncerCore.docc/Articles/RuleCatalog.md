# Rule Catalog

Every built-in rule, what it checks, its default severity, and its parameters.
Each rule also has a fix cost, `mechanical` (a local fix) or `refactor` (the code has to be
restructured), which decides where an agent's work order puts its findings; `explain_rule` shows
it (see <doc:Agents>). <doc:RuleCatalog#Why-each-rule-matters> says why each rule's findings are
worth fixing.

## Where each rule runs

Swift, TypeScript (`.ts`, `.mts`, `.cts`, and `.tsx` via the TSX grammar), JavaScript
(`.js`, `.mjs`, `.cjs`, `.jsx`), Python, Go, Rust, PHP (`.php`, `.phtml`), Groovy (`.groovy`, `.gradle`, `.gvy`, `.gy`, `.gsh`, and `Jenkinsfile`s),
Java, bash (`.sh`, `.bash`, and scripts with no extension whose `#!` line runs `sh`, `bash`, `dash`,
or `ksh`), zsh (`.zsh`, or a `zsh` `#!` line), PowerShell (`.ps1` scripts, `.psm1` modules, and `.psd1` manifests), SQL (`.sql`), Objective-C (`.m`, `.mm`, and Objective-C `.h` headers), C (`.c` and C `.h` headers), and C++ (`.cpp`, `.cc`,
`.cxx`, `.hpp`, `.hh`, and C++ `.h` headers) get most of these rules computed exactly from a real
parse tree. In Gradle scripts and Jenkinsfiles, the closures passed to calls are configuration rather than code, so
`long-closure` skips them, as it skips Spock blocks. A file in any other language, and a file one of those
grammars mostly can't read, gets the same checks computed heuristically instead, from
indentation and regular expressions rather than a real grammar. The rule IDs, defaults, and
config keys are identical either way; only the precision of the check differs. `missing-documentation`'s
`scope` parameter is the one exception worth calling out: heuristic languages can't reliably
determine a declaration's access level, so the heuristic version always behaves as `scope: all`,
regardless of what's configured.

A `.h` header is Objective-C when any line starts with `@interface`, `@protocol`, `@class`,
`@import`, `#import`, `NS_ASSUME_NONNULL_BEGIN`, or `@property`; C++ when any line starts with `namespace`,
`template`, `class`, `using namespace`, or an access section (`public:`); and C otherwise. Objective-C++
(`.mm`) parses with the Objective-C grammar; when more than one declaration in five fails to parse
(each method of an `@implementation` counts as one declaration), as it does wherever C++ namespaces,
templates, or `::` appear, the file gets the heuristic checks instead, though its imports still
come from the parse tree.

zsh has no maintained grammar, so it parses with the bash grammar. zsh that is also valid bash (`setopt`,
`typeset`, `[[ ]]` tests, `${0:A:h}`) parses cleanly and gets the parse-tree checks; a zsh file with any parse
error, as zsh-only syntax such as `${(j:,:)array}`, a glob qualifier like `*.txt(N)`, or `$+commands[git]` causes,
gets the heuristic checks instead, since the grammar's recovery from one such construct can swallow the rest of the
file. Its `source` edges still come from the parse tree.

SQL (`.sql`) parses with one grammar for every dialect it reads: PostgreSQL, MySQL and MariaDB, SQLite, and
plain T-SQL. Before parsing, psql meta-commands (`\i`, `\set`), SQLite dot-commands (`.read`), MySQL `DELIMITER`
lines, T-SQL's `GO`, dbt's Jinja tags, and PostgreSQL's anonymous `DO $$ … $$` blocks are read as comments, `;`, or
blanks, so the statements around them parse. When more than half of a file's statements still fail to parse
(routine and trigger definitions aside), as in T-SQL procedure scripts split by `GO`, MySQL procedures behind
`DELIMITER //`, BigQuery, or SQLite triggers with `BEGIN … END` bodies, the file gets the heuristic checks instead,
though its `\i` and `.read` edges still come from the file.

## Code smells

These run on every language.

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `file-length` | A file's logical line count (blank and comment-only lines excluded) | warning | `maxLines` (500) |
| `long-function` | A function's logical line count | warning | `maxLines` (40) |
| `deep-nesting` | A line's indentation depth | warning | `maxDepth` (16), `indentWidth` (4) |
| `long-lines` | A line's character count | warning | `maxLength` (120); `ignorePatterns`: regexes exempting a line with a match anywhere, such as `[" https://"]` (none) |
| `todo-density` | TODO/FIXME/HACK marker density across a file | warning | `maxPerHundredLines` (5) |
| `duplicate-block` | A repeated block of lines within the same file, reported once per copied region | warning | `windowSize` (6) |
| `commented-out-code` | A stretch of non-doc comment lines that reads as code, reported at its first line | warning | `minLines` (2) |
| `redundant-comment` | A one-line comment that only restates the statement below it; off unless configured | warning | none |
| `trailing-whitespace` | A line ending in a space or tab | warning | none |
| `secret-looking-pattern` | A line matching a small set of credential-shaped patterns (OWASP A04:2025) | warning | none |
| `inconsistent-indent` | A block indented by a different number of spaces than the file's other blocks, reported once per file (not Go or SQL); with `width`, each code line indented by spaces that aren't a multiple of it, aligned continuation lines (and in C, a statement's lines before its `;` or brace) and lines inside a block comment aside | warning | `width`: the indentation unit every line's leading spaces must be a multiple of (none: compare blocks with each other) |
| `hardcoded-ip` | An IPv4 address in a string literal, except loopback, `0.x`, link-local, multicast and netmasks, documentation ranges, versions, and test files (OWASP A02:2025) | warning | `allow`: address prefixes to accept (none) |
| `duplicate-import` (Swift, TS/JS, Python, Go) | A module imported twice in one file | warning | none |
| `unsorted-imports` (Swift, TS/JS, Python) | An import out of alphabetical order within its group; off unless configured | warning | none |
| `generic-error-message` | An error built with a message of only generic words (`"Something went wrong"`, `"failed"`, `"invalid input"`), outside tests | warning | none |
| `resource-leak` (Go, Python, Java, Swift, TS/JS, C/C++, PowerShell) | A file or stream opened into a local that the rest of its block never closes, returns, defers, or stores | warning | none |
| `test-sleep` | A real sleep in a test file (`sleep`, `Thread.sleep`, `Task.sleep`, `time.Sleep`, `setTimeout` with a delay, `asyncio.sleep`) | warning | none |
| `test-network-call` | A test calling a real network service (`URLSession.shared`, or `fetch`/`requests`/`http.Get`/`axios` with a non-local URL) | warning | none |
| `test-real-clock` | A test reading the real clock (`Date()`, `Date.now`, `time.Now()`, `datetime.now()`); off unless configured | warning | none |
| `missing-file-header` | A file that doesn't open with a header comment, or whose header doesn't match `pattern`, or, with `spdx`, has no `SPDX-License-Identifier:` line near its top (with `spdx` and no `pattern`, that line is all it needs, so a header may open with an include guard), unless `REUSE.toml` `[[annotations]]` or `.reuse/dep5` `Files:` stanzas at the repo root license it; off unless configured | warning | `pattern`: a regex the header must contain (none); `spdx`: require the SPDX line (`false`); `spdxLines`: how many lines from the top to look in (30) |
| `abbreviation` | A declared name using a known abbreviation (`usrMgr`, `btnCnt`), less each language's idioms; off unless configured | warning | `allow`, `deny`: words, as `word` or `word=expansion` |
| `forbidden-import` (Swift, TS/JS, Python, Go, Java, C/C++) | An import that `deny` forbids for the file's path, or that `allow` leaves out; does nothing until configured | warning | `deny`, `allow`: `"<glob>=<module>,<module>"` entries (a bare module list applies everywhere) |
| `banned-function` | A call to a function `functions` bans, named as a whole identifier followed by `(`, outside comments and strings, not as a member (`.f(`, `->f(`, `::f(`) and not where it's declared or defined; the message names the replacement when one is given; does nothing until configured | warning | `functions`: an object mapping each banned name to its replacement (`""` for none), or a list of names; `languages`: language names or file extensions to check (all); `allowInMacros`: skip calls in a `#define`, the wrapper a project bans a function in favour of (`false`) |
| `ticket-reference` | A ticket ID from an issue tracker that a `patterns` entry matches, such as a Jira key, anywhere in a file, comments and strings included, each distinct ID once per line; does nothing until configured | warning | `patterns`: regular expressions for the ticket formats to flag, such as `["\\b(?:PAY\|OPS)-[0-9]+\\b"]` (none) |
| `path-traversal` | Request input (`req.params`, `request.args`, `r.URL.Query()`, …) reaching a path join or file call, on the same line or through a variable assigned within 10 lines (OWASP A01:2025) | warning | none |
| `logged-secret` | A log or print call that writes a password, secret, API or private key, auth token, SSN, or card number (OWASP A09:2025) | warning | none |
| `empty-catch` (C++, C#/Kotlin/Dart files, and PowerShell files the grammar can't read) | A `catch` block with nothing but whitespace inside; the parse-tree version covers Swift, TS/JS, Python, Go, PHP, Groovy, Java, and PowerShell (OWASP A10:2025) | warning | none |
| `null-collection-return` (Swift, TS, Python, Java) | A function declared to return an optional or nullable collection (`-> [T]?`, `T[] \| null`, `Optional[List[T]]`, a Java `List`/`Map`/array) whose own body returns `nil`/`null`/`None` and never an empty one, unless its doc comment says what the null means; off unless configured | warning | none |
| `shared-mutable-state` (Swift, Go; TS/JS and Python through `languages`) | A Swift global or `static var` outside an actor or global actor, a Go package-level `var` written by a function, a TS/JS module-level `let` reassigned in a file with async code, or a Python `global` in a threaded or asyncio file, with no lock, queue, or atomic in the file | warning | `languages` (`["swift", "go"]`) |
| `missing-final-newline` | A non-empty file that doesn't end with a newline | warning | none |
| `crlf-line-endings` | A file using Windows (CRLF) line endings, reported once per file; a `.bat` or `.cmd` batch file isn't checked | warning | none |
| `mixed-indentation` | A file indenting some lines with tabs and others with spaces; a makefile's tab-indented recipe lines don't count | warning | none |
| `consecutive-blank-lines` | A run of blank lines longer than the limit | warning | `maxBlankLines` (2) |
| `weak-crypto` | MD5, SHA-1, DES, or ECB mode; DES and ECB only as cipher names (`DES`, `MODE_ECB`, `des-ede3`, `aes-128-ecb`), so the word "des" in prose isn't one (OWASP A04:2025) | warning | none |
| `disabled-tls-verification` | `rejectUnauthorized: false`, `NODE_TLS_REJECT_UNAUTHORIZED=0`, `verify=False`, `InsecureSkipVerify: true`, `curl -k` (OWASP A04:2025) | warning | none |
| `insecure-http-url` | A plain `http://` URL, except localhost, `.local`/`.test`/`.example`/`.invalid` hosts, the reserved `example.com`, `example.org`, and `example.net`, `host.docker.internal`, single-label hosts such as a Docker service (`http://wordpress`, `http://ollama:11434`), DTDs, and XML namespaces, including any `xmlns` declaration (OWASP A02:2025) | warning | none |
| `sql-string-building` | SQL built by concatenation or interpolation (`"SELECT … " + x`, `${x}`, `\(x)`, f-strings) (OWASP A05:2025) | warning | none |
| `unpinned-dependency` | A `package.json`, `Cargo.toml`, `Package.swift`, `composer.json`, or Gradle build script (`*.gradle`, `*.gradle.kts`) dependency without a reproducible version: `*`/`latest`/an unbounded `>=` range, a Composer development branch (`dev-main`, `2.x-dev`) not pinned with `#<commit>`, a git source without a commit, a tarball URL, a Cargo `git` dependency without `rev`, a SwiftPM `branch:`, a Gradle dynamic version (`+`, `1.+`, `latest.release`, `latest.integration`) or range (`[1.0,2.0)`), or a `-SNAPSHOT` in a Gradle release build (OWASP A03:2025) | warning | none |
| `pipe-to-shell` | A download piped straight into a shell or interpreter (`curl … \| sh`, `bash <(curl …)`, `irm … \| iex`) in scripts, Dockerfiles, Makefiles, YAML, Jenkinsfiles, and Groovy and Gradle files; not Markdown (OWASP A03:2025) | warning | none |
| `unpinned-ci-action` | A GitHub Actions `uses:` not pinned to a 40-character commit SHA, in `.github/workflows/*.yml` and `action.yml`; off unless configured (OWASP A03:2025) | info | none |

`unpinned-dependency` reads each manifest when it's checked: `package.json` with `JSONSerialization`
(`dependencies`, `devDependencies`, and `optionalDependencies`; peers are left to the host), and
`Cargo.toml` and `Package.swift` line by line. Ordinary ranges such as `^1.2.3` are fine, since the
lockfile pins them. A Cargo `tag` is accepted, as the conventional pin for an unreleased crate whose
commit `Cargo.lock` records; `branch` or no ref is flagged. Cargo dotted keys (`foo.git = …`) and
multi-line inline tables aren't read. Gradle build scripts, Groovy (`build.gradle`, `*.gradle`) and
Kotlin (`*.gradle.kts`), are read line by line: the string notation (`implementation 'g:a:1.+'`,
`implementation("g:a:1.+")`, also inside `platform(…)`) and the map notation (`group: 'g', name: 'a',
version: '1.+'`, or Kotlin's `name = "a", version = "1.+"`) under any configuration (`implementation`, `api`,
`compileOnly`, `runtimeOnly`, `classpath`, `kapt`, `ksp`, `annotationProcessor`, and prefixed forms such as
`testImplementation`). A script that turns on `dependencyLocking` has its dynamic versions pinned by the
lockfile, so they aren't flagged. A `-SNAPSHOT` is flagged only when the script sets its own release
`version` (not a snapshot); a version set in `gradle.properties` isn't read. A dependency with no version
(managed by a platform or BOM) or one from a variable (`$kotlinVersion`) isn't judged, and a version catalog
(`libs.versions.toml`) isn't read. A Maven `pom.xml` is read as XML: every `<version>` of a dependency, plugin,
extension, or parent, which is flagged when it's a range (`[1.0,2.0)`) or `LATEST`/`RELEASE`, or a `-SNAPSHOT`
when the project's own version (or else its parent's) is a release. A `${property}` the pom's `<properties>` set
is checked as its value; one the pom doesn't set is skipped, as is a version a parent or BOM manages.
`pipe-to-shell` skips comment lines and fetches without a concrete
source (`curl <url> | sh` in help text); silence a deliberate one with
`# bouncer:disable-line pipe-to-shell`. `review` walks the workflows and actions inside `.github`
for `pipe-to-shell` and `unpinned-ci-action` only, so their YAML gets no other findings; a workflow
`check` is given directly gets every rule.

`secret-looking-pattern` is a narrow check for obvious mistakes, not a secrets-scanner
replacement; use a dedicated tool such as gitleaks or trufflehog for real secret-scanning
coverage. `duplicate-block` is intra-file only and requires an exact match; it's a deliberately
cheap approximation of clone detection, not a real one.

## Security rules (OWASP Top 10:2025)

These run on TypeScript/JavaScript, Python, Go, Java, Swift, Objective-C, and PHP, as each row says,
and skip test files. Each is tagged with its OWASP Top 10:2025 category in `--format json` and the
HTML report; <doc:Security> maps every security rule to its category, and the bundled `owasp`
profile turns them all on as errors. They favor precision over recall: each looks for the insecure
value written out, so a setting built elsewhere or passed through a variable is missed.

| Rule ID | Category | Languages | Checks | Default severity |
|---|---|---|---|---|
| `ssrf` | A01:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | Request input leading the URL of an outbound request (`fetch`, `axios`, `requests.get`, `urlopen`, `http.Get`, `http.NewRequest`, `new URL(…).openConnection()`, `URLSession` tasks, `NSURL URLWithString:` in a file using `NSURLSession`); a literal host prefix or a nearby allowlist check clears it | warning |
| `open-redirect` | A01:2025 | TS/JS, Python, Go, Java, Swift | Request input leading a redirect (`res.redirect`, `location.href =`, Flask/Django `redirect`, `HttpResponseRedirect`, `http.Redirect`, `sendRedirect`, `"redirect:" +`, Vapor `redirect(to:)`); a literal path prefix, `is_safe_url`, `url_has_allowed_host_and_scheme`, or a `startsWith("/")` check clears it | warning |
| `cors-credentials-any-origin` | A01:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | Any-origin CORS (the patterns of `permissive-cors`, plus `origin: true` and Vapor `.originBased`) in a file that also enables credentials (`credentials: true`, `supports_credentials=True`, `AllowCredentials: true`, `Access-Control-Allow-Credentials: true`, …) | warning |
| `debug-mode-enabled` | A02:2025 | Python, TS/JS, PHP | `app.run(debug=True)`, `app.debug = True`, `app.config["DEBUG"] = True`, `DEBUG = True` in a Django `settings*.py` or `settings/` module, Express `app.set("env", "development")`, PHP `ini_set('display_errors', '1')` (or `On`, `true`, `stdout`, `stderr`) | warning |
| `permissive-cors` | A02:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | `Access-Control-Allow-Origin: *`, `cors()` with no options, `origin: "*"`, `CORS(app)`, `CORS_ALLOW_ALL_ORIGINS = True`, `allow_origins=["*"]`, Go `AllowedOrigins: []string{"*"}`/`AllowAllOrigins`, a bare `@CrossOrigin`, `allowedOrigins("*")`, Vapor `allowedOrigin: .all`; files that enable credentials get `cors-credentials-any-origin` instead | warning |
| `insecure-cookie` | A02:2025 | TS/JS, Python, Go, Java, Swift | A cookie set with `secure: false`/`httpOnly: false`, `set_cookie(…, secure=False)`, `SESSION_COOKIE_SECURE = False`, Go `http.Cookie{Secure: false}`, `cookie.setSecure(false)`, Vapor `isSecure: false`; the flag must sit within 8 lines of a cookie | warning |
| `xml-external-entities` | A02:2025 | TS/JS, Python, Java, Swift, Objective-C | An XML parser with external entities on: libxmljs `noent: true`, lxml `resolve_entities=True`, `IS_SUPPORTING_EXTERNAL_ENTITIES, true`, `setExpandEntityReferences(true)`, the external-entity features set to `true` or `disallow-doctype-decl` to `false`, `shouldResolveExternalEntities = true`/`YES` | warning |
| `hardcoded-iv` | A04:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | A variable named for an IV, nonce, or salt assigned a literal (`iv = b"…"`, `const iv = Buffer.from("…")`, `let iv: [UInt8] = [0x00, …]`, `nonce := []byte("…")`, `byte[] iv = { … }`, `char iv[16] = { 0x01, … }`), or a literal or zero buffer passed as one (`createCipheriv(…, Buffer.alloc(16))`, `new IvParameterSpec("…".getBytes())`, `new IvParameterSpec(new byte[16])`, `AES.new(key, mode, b"…")`) | warning |
| `short-crypto-key` | A04:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | RSA or DSA keys of 512–1536 bits (`modulusLength: 1024`, `key_size=1024`, `rsa.GenerateKey(rand.Reader, 1024)`, `KeyPairGenerator.initialize(1024)`, `kSecAttrKeySizeInBits: 1024`), and curves of 192 bits or fewer (`secp192r1`, `prime192v1`, `P-192`, `SECP192R1`) | warning |
| `objc-shell-injection` | A05:2025 | Objective-C | `system`/`popen` with a `stringWithFormat:` or appended command, or a shell `NSTask` given `-c` and a `stringWithFormat:` command | warning |
| `template-injection` | A05:2025 | Python, TS/JS, Go | Request input, or a string built on the spot, compiled as a template: `render_template_string`, `jinja2.Template`, `from_string`, `ejs.render`, `pug.render`/`compile`, `Handlebars.compile`, `_.template`, `template.New(…).Parse`, `template.HTML` | warning |
| `nosql-injection` | A05:2025 | TS/JS, Python, Go, Java | `$where` built by concatenation, interpolation, or formatting, and `req.body`/`req.query`/`request.json` handed straight to a MongoDB query (`find({ email: req.body.email })`), in files that mention Mongo; `String(…)`/`str(…)` casts and `express-mongo-sanitize` clear it | warning |
| `jwt-verification-disabled` | A07:2025 | Python, TS/JS, Go, Java | `jwt.decode(…, verify=False)`, `"verify_signature": False`, `"verify_exp": False`, the `none` algorithm allowed, `ignoreExpiration: true`, Go `jwt.SigningMethodNone`/`UnsafeAllowNoneSignatureType`, JJWT `parseClaimsJwt`/`parseUnsecuredClaims`/`unsecured()` | warning |
| `timing-unsafe-comparison` | A07:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | A password, secret, HMAC, signature, API key, or token compared with `==`/`===`/`!=` against its expected, stored, provided, computed, or environment value, in a file about authentication or crypto | warning |
| `unsafe-deserialization` | A08:2025 | Java, TS/JS, Swift, Objective-C, PHP | `new ObjectInputStream(…)` in a file calling `readObject` without an `ObjectInputFilter`, `XMLDecoder`, Jackson `enableDefaultTyping`, `node-serialize` `unserialize`, `NSKeyedUnarchiver.unarchiveObject(with:)`/`unarchiveTopLevelObjectWithData`, `NSUnarchiver`, `requiresSecureCoding = false`, PHP `unserialize` of a variable or superglobal without `allowed_classes` set to `false` or a class list; Python is `python-unsafe-deserialization` | warning |
| `unlogged-security-failure` | A09:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | A `catch`/`except`/`if err != nil` handler on a verify, authenticate, authorize, login, signature, permission, password, JWT, or token call that neither logs, rethrows, returns, responds, nor passes the error on | warning |
| `fail-open` | A10:2025 | TS/JS, Python, Go, Java, Swift, Objective-C | A handler on the same kind of security check that lets the request through: `return true`/`True`/`YES`, `next()` with no error, `return { valid: true }`, `return .allow`, or `authorized = true` | warning |

`unlogged-security-failure` is a proxy, not a proof: a handler counts as dealing with the
failure when it logs, reports, prints, throws, returns anything, `continue`s or `break`s, sends a
response, calls `next(err)`, `done`, a completion, or an error handler, writes to stderr, or stores
the error, and an empty handler is left to `empty-catch`. A Swift `catch … where` and handlers for
not-found errors, `KeyError`, or `IndexError` are skipped as expected misses. The code a `catch` or
`except` guards is read from the nearest `try` within 40 lines; an error branch or promise `.catch`
guards the three lines above it.

## Code quality

These six come from the design-pattern and code-quality catalog taught in OSU CSE 3902.

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `cyclomatic-complexity` | A function's branch count (an approximation of McCabe complexity) | warning | `max` (10) |
| `naming-convention` | A declaration's name against its language's expected pattern; a function held in an object literal's key isn't checked, since keys often follow an outside contract such as a route or API field | warning | none (patterns are built in per language), except PowerShell's `approvedVerbs` (false) |
| `high-coupling` | A file's import/using/require count, as a coupling proxy | warning | `maxImports` (15) |
| `switch-on-type-smell` | A switch/match statement's branch count | warning | `maxBranches` (6) |
| `missing-documentation` | Whether a declaration has a doc comment | warning | `scope` (`public`), see below |
| `god-class` (Swift, TypeScript, JavaScript, Python) | A type's member count combined with its file's import count | warning | `maxMembers` (20), `maxImportsForGodClass` (10), `formula` (`members`; `lanza-marinescu` uses `minWMC` (47), `minATFD` (6), `minTCC` (0.33)) |

`god-class` only applies where the language has classes with a real member list Bouncer can
count; Go, for instance, has no equivalent. With `formula: "lanza-marinescu"` it uses the
Lanza–Marinescu detection strategy instead: weighted methods (WMC) of at least `minWMC`, access
to foreign data (ATFD) of at least `minATFD`, and tight class cohesion below `minTCC`.
`high-coupling` counts import statements as a coupling proxy; the project rules
(`hub-module`, `unstable-dependency`) and `coupling-between-objects` measure coupling between
files and types.

## Function shape and single-location smells

These run on every parsed language: Swift, TypeScript (including TSX), JavaScript (including
JSX), Python, Go, and Objective-C, wherever the language has the construct. Go has no classes, ternaries, or
`catch`, so `lack-of-cohesion`, `nested-ternary`, and `empty-catch` don't apply to it; in Python,
an `except` that only `pass`es counts as empty, and methods take `self`, which isn't counted as a
parameter. The heuristic languages don't get these rules.

In Objective-C, a method is named by its selector (`configureWithName:size:`) and its parameters
are its selector arguments; a `(BOOL)`/`bool` argument is a flag. Blocks (`^{ … }`) count as
closures, as arrow functions do in TS/JS. `@try`/`@catch`/`@throw` are the `try`, `catch`, and
`throw` the rules read. `@interface`, `@implementation`, categories (named `Widget(Extras)`), and
`@protocol` are the types: methods, properties, and instance variables are their members, `+` class
methods are left out of LCOM4, and `self.x` is the field access cohesion reads (direct `_x` instance
variable access isn't). `naming-convention` expects camelCase selectors, any C function name, and an
uppercase type name, so `NS`/`ABC`-style prefixes pass. The design-smell facts (coupling, feature
envy, temporary field) and the doc-completeness rules aren't mapped for Objective-C, and neither are
`global-mutable-state`, `large-type`, and `file-name-mismatch`.

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `long-parameter-list` | A function's declared parameter count | warning | `maxParameters` (5) |
| `boolean-parameter` | Boolean flag parameters (typed `Bool`/`boolean`, or defaulting to `true`/`false`); initializers are exempt | warning | `maxBooleanParameters` (0) |
| `lack-of-cohesion` | LCOM4 by default; `variant` picks `lcom1`/`lcom2` (method pairs sharing no field), `lcom3` (field-sharing groups, ignoring calls), or `lcom-hs` (Henderson-Sellers, 0–1) | warning | `maxGroups` (2), `variant` (`lcom4`), `maxPairs` (20), `maxScore` (0.9) |
| `type-check-chain` | Runtime type checks per function (`instanceof`, `is`, `as?`, `isinstance`, Go type assertions) | warning | `maxTypeChecks` (2) |
| `too-many-methods` | A class's method count, excluding initializers | warning | `maxMethods` (20) |
| `too-many-fields` | A class's stored property count | warning | `maxFields` (15) |
| `data-class` | A class with two or more fields and no methods (not structs) | warning | none |
| `too-many-types` | Classes and structs declared in one file | warning | `maxTypes` (5) |
| `else-after-return` | An `else` after a branch that always returns, throws, breaks, or continues | warning | none |
| `global-mutable-state` | A stored top-level or `static var`, a top-level `let`/`var` in TS/JS, Python's `global`, a Go package `var` | warning | none |
| `long-message-chain` | A chain of calls such as `a.b().c().d()` (Law of Demeter) | warning | `maxCalls` (5) |
| `test-without-assertions` | A test (`test…`/`@Test` in Swift, `it`/`test` callbacks in TS/JS, `test_` in Python, `Test…` in Go, Pester `It` blocks in PowerShell) that never asserts | warning | none |
| `short-identifier` | A variable or parameter name shorter than the minimum, except `i`, `j`, `k`, `x`, `y`, `z`, `e`, `n`, `t`, `_`, `id`, `ok` | warning | `minLength` (2) |
| `negated-boolean-name` | A name like `isNotReady` or `notFound` | warning | none |
| `hungarian-notation` | A name with a type prefix, such as `strName`, `bIsOpen`, `arrItems`, `m_value` | warning | none |
| `duplicated-string-literal` | The same plain string literal repeated in a file | warning | `minOccurrences` (3), `minLength` (5) |
| `too-many-returns` | A function's `return` count, excluding nested functions and closures | warning | `maxReturns` (4) |
| `cognitive-complexity` | SonarSource-style cognitive complexity, which penalizes nesting | warning | `max` (15) |
| `nesting-depth` | How deeply `if`/loop/`switch`/`catch` structures nest in a function | warning | `maxDepth` (4) |
| `nested-ternary` | A ternary inside another ternary | warning | none |
| `empty-catch` | A `catch` with no statements and no explanatory comment (OWASP A10:2025) | warning | none |
| `unreachable-code` | The first statement after `return`/`throw`/`break`/`continue` in a block | warning | none |
| `magic-number` | A numeric literal other than 0, 1, or 2 that nothing names | warning | none |
| `force-unwrap` (Swift) | A force unwrap, `x!` | warning | none |
| `force-try` (Swift) | `try!` | warning | none |
| `force-cast` (Swift) | `as!` | warning | none |
| `implicitly-unwrapped-optional` (Swift) | An implicitly unwrapped optional type, `T!` | warning | none |
| `non-null-assertion` (TypeScript) | A non-null assertion, `x!` | warning | none |
| `explicit-any` (TypeScript) | An explicit `any` type | warning | none |
| `unused-private-symbol` | A file-private declaration nothing else in its file uses: Swift `private`/`fileprivate` functions, properties, and types; unexported top-level TS/JS functions, classes, and variables in modules; `_`-prefixed Python module-level functions and classes | warning | none |
| `unused-import` (TS/JS, Python) | An import binding the file never uses | warning | none |
| `unused-parameter` | A parameter its function never uses; TS/JS only flags parameters after the last used one; off unless configured | warning | none |
| `large-type` | Logical lines in one class, struct, enum, actor, protocol, or interface (Go: struct and interface types) | warning | `maxLines` (400) |
| `long-closure` | Logical lines in a closure, lambda, or anonymous function, reporting only the outermost | warning | `maxLines` (20) |
| `long-boolean-expression` | Operands in one `&&`/`\|\|` (`and`/`or`) chain, counted through parentheses and negation; `==`/`__eq__`/`equals` implementations are exempt | warning | `maxOperands` (4) |
| `too-many-locals` | Distinct local variables declared in a function, excluding nested functions and closures (a TS/JS destructuring pattern counts once) | warning | `maxLocals` (10) |
| `too-many-generic-parameters` (Swift, TS/JS, Go) | Generic parameters on one type or function | warning | `maxParameters` (4) |
| `long-identifier` | A variable, property, parameter, function, or type name longer than the maximum; test functions are exempt | warning | `maxLength` (50) |
| `boolean-name-prefix` (Swift, TS/JS, Python) | A boolean variable or property whose name doesn't read as a yes/no question; off unless configured | warning | `prefixes` (is, has, should, can, will, did, was, and more), `includeParameters` (false) |
| `type-in-name` | A name whose last word restates its declared or literal type, such as `userList: [User]` or `idSet = Set<Int>()` | warning | `suffixes` (List, Array, Dict, Dictionary, Map, Set, Bool, Boolean, Int, Integer, Double, Float) |
| `file-name-mismatch` (Swift, TS/JS) | A file whose only visible top-level type is named differently from the file | warning | none |
| `npath-complexity` | NPath: acyclic execution paths through a function, saturating at 1,000,000,000; off unless configured | warning | `max` (200) |
| `maintainability-index` | Visual Studio's 0–100 maintainability index, 100 × (171 − 5.2 ln(Halstead volume) − 0.23 × cyclomatic complexity − 16.2 ln(logical lines)) / 171 | warning | `minIndex` (20) |
| `halstead-complexity` | Halstead volume, difficulty, and effort of a function body, one finding when any is over; off unless configured | warning | `maxVolume` (1000), `maxDifficulty` (30), `maxEffort` (30000) |
| `arrow-code` | A pyramid of `if`s without `else`, each the last statement of its block, that guard clauses could flatten | warning | `maxDepth` (2) |
| `too-many-loop-jumps` | The most `break`/`continue` statements leaving or restarting one loop | warning | `maxJumps` (3) |
| `recursion-without-base-case` | A function that calls itself with no branch, loop, early exit, or short circuit in its body | warning | none |
| `weighted-methods` | WMC: the sum of a class's methods' and initializers' cyclomatic complexities; test suites are skipped | warning | `max` (50) |
| `class-cohesion` | TCC/LCC (Bieman–Kang) over a class's methods that use fields; off unless configured | warning | `minTCC` (0.33), `minLCC` (0), `minMethods` (4) |
| `lazy-class` | A type with no fields, one branch-free method, and nothing else; off unless configured | warning | none |
| `middle-man` | A type where at least `minDelegations` methods, and more than half, only call a field's same-named method | warning | `minDelegations` (3) |
| `law-of-demeter` | A member chain reaching more than `maxReach` steps past its first object; off unless configured | warning | `maxReach` (2) |
| `coupling-between-objects` | CBO: distinct other type names a class's annotations, heritage, constructor calls, and uppercase member-access bases name, minus its own, nested, generic, and built-in types; off unless configured | warning | `max` (10) |
| `response-for-class` | RFC: a class's methods plus the distinct methods they call, told apart by name; off unless configured | warning | `max` (50) |
| `feature-envy` | An instance method reading at least `minAccesses` data members (properties, `getX()`) of one parameter or local, more than twice its own members; off unless configured | warning | `minAccesses` (5) |
| `temporary-field` | A private, mutable field declared without a value that one method alone uses, first assigning it unconditionally at the top of its body and then reading it | warning | none |
| `command-query-separation` | An instance method that changes its own fields and returns a computed value; off unless configured | warning | none |
| `tell-dont-ask` | An `if` that reads another object's state and whose body sets that same state (`if a.balance >= x { a.balance -= x }`); off unless configured | warning | none |
| `primitive-obsession` (Swift, TS, Python, Go) | A function with at least `minParameters` required string/number parameters, or a parameter or field whose name ends in an ID/money/date/URL word but is typed as a plain string or number; off unless configured | warning | `minParameters` (4), `words` (id, uuid, amount, price, currency, date, timestamp, email, url, phone, and more) |
| `incomplete-documentation` | A structured doc comment (Swift `- Parameter`/`- Returns`/`- Throws`, JSDoc `@param`/`@returns`/`@throws`, Python Google/NumPy/reST) that leaves out a parameter, the return value, or what's thrown | warning | `requireReturns` (true), `requireThrows` (true) |
| `stale-documentation` | A structured doc comment describing a parameter the signature doesn't have | warning | none |
| `oversized-test` | A test in a test file (path mentions `test`/`spec`) longer than `maxLines` logical lines or with more than `maxAssertions` assertions | warning | `maxLines` (50), `maxAssertions` (15) |

`npath-complexity` multiplies statements in sequence; an `if` adds its branches plus one per
`&&`/`||` and one when there's no `else`, a loop or `guard` adds one for skipping, a `switch`
sums its cases (plus one without a default, except Swift's exhaustive switches), a `try` sums
its handlers, and closures and nested functions count as one path. Halstead treats identifiers,
literals, and `self`/`true`/`nil`-style keywords as operands and every other token as an
operator (closing brackets aren't counted). `recursion-without-base-case` looks for a direct
self-call (`f(…)`, `self.f(…)`, or `this.f(…)` with the same argument labels) in a body with
no `if`, `guard`, `switch`, loop, `catch`, `throw`, ternary, `&&`, `||`, or `??`; overloaded
names and initializers are skipped, and mutual recursion isn't detected. `law-of-demeter`
counts the first field after `self`/`this` as a friend and skips chains that start from a type,
literal, or imported module, that include a pipeline, string, or builder step (`map`, `then`,
`trim`, `with…`, `set…`), or that never call a method. `lazy-class` skips public, inheriting,
conforming, attributed, generic, extended, and test types; `middle-man` skips types extended in
the same file. The doc rules only judge doc comments that already use the structured style, so
a one-line summary isn't "incomplete"; a return value is expected for a Swift non-`Void` return
type or a JS/Python function that returns a value, and a throw for a Swift `throws` function
that throws or calls `try`, or a JS/Python `throw`/`raise` outside any `try`. Go has no
parameter-doc convention, so the doc rules skip it, and the class rules don't apply to Go.

The class and function design rules (`coupling-between-objects` through `primitive-obsession`)
are syntactic approximations without type information, and every one skips test files. ATFD
and `feature-envy` count another object's data as the properties and `getX()` getters a method
reads (not writes, other calls, library accessors like `count`, or values copied as is into a
constructor call), keyed by the object's name. `feature-envy` also skips fields, settings bags
(`options`, `config`, `context`), initializers, static methods, and methods named for reading
another object (`==`, `hash`, `encode`, `visit…`, `from…`, `to…`, `make…`, `render…`).
`temporary-field` needs `private`, `#x`, or a `_x` name, and skips types extended in the same
file and, for fields only created by assignment, classes with a superclass or whose
`self.x`/`this.x` is used elsewhere in the file. `command-query-separation` skips methods
returning `self`/`this` or only constants, `@discardableResult`, `mutating`, and `override`
methods, lazy caches whose changed fields are checked in an `if`/`guard` (or `hasattr`) first,
and names like `pop`, `next`, `take`, `advance`, and `increment`. `tell-dont-ask` ignores the
enclosing function's own locals (a Go receiver counts as self) and matches `getX`/`setX`/`isX`
to `x`. `primitive-obsession` reads explicit annotations only, leaves defaulted parameters and
initializers out of its count, and needs a qualifier for `id` (`userId`, not `id`). Go has no
classes, so only `tell-dont-ask` and `primitive-obsession` apply to it.

`cognitive-complexity` follows SonarSource's scheme: each `if`, loop, `switch`, `catch`, and
ternary adds one plus its nesting level; `else` and `else if` add one; each run of mixed
`&&`/`||`/`??` adds one; and closures and nested functions deepen nesting without scoring.
Recursion and labeled jumps aren't counted.

`magic-number` treats a number as named, and doesn't flag it, when it's the value of a
`let`/`var`/`const` (including arithmetic, as in `let secondsPerHour = 60 * 60`), a default
argument, an enum raw value, an object property or dictionary entry, a Swift labeled argument
such as `timeout: 30`, or a `case` label. A number passed straight into an unlabeled call, such
as `setTimeout(run, 3000)`, is flagged.

`lack-of-cohesion` connects two methods when they use a common field or method, or one calls
the other, counting both `self.x`/`this.x` and Swift's implicit-`self` references. Initializers
and `static` methods are left out. A value of 1 means every method is connected; 2 or more means
the type holds that many independent responsibilities that could be split apart.

The naming and duplicated-string rules, and class field counts, run on Swift, TypeScript, and
JavaScript; the other rules in this table also run on Python and Go where the language has the
construct. `duplicated-string-literal` will also flag the repeated target names in a Swift
`Package.swift`; raise `minOccurrences` or exclude the manifest if that's noise for you.

`empty-catch` accepts a comment inside the braces as a deliberate "nothing to do here".

The dead-code rules (`unused-private-symbol`, `unused-import`, `unused-parameter`) match by name
within one file: a same-named use anywhere outside the declaration counts, and a declaration's use
of itself (recursion) doesn't. They skip what something outside the code may call: in Swift,
overrides, `@objc` and Interface Builder hooks, property wrappers, stored class properties, and
every member of a type that declares a conformance or superclass in the file; in TS/JS, top-level
names in scripts (files with no imports or exports) and `.d.ts` files; in Python, `__init__.py`
imports, `from __future__`, star imports, `# noqa` imports, and names in `__all__`. JSX, type
positions, re-exports, and Python string annotations count as uses. Go is left out: a package
spans files, and the compiler already rejects unused imports. `unused-parameter` also skips
`_`-prefixed names, stub bodies (empty, or only a `throw`/`fatalError`/`pass`/`raise`), methods of
subclasses and conforming types, Python `self`/`cls`/`*args`/`**kwargs`, protocol dunders, pytest
tests and fixtures, and TypeScript constructor parameter properties.

`long-closure` skips named function expressions (`long-function` measures them), Swift
`= { … }()` initializers and result-builder bodies passed to a type (`VStack { … }`), test-suite
blocks (`describe`, `it`, Go's `t.Run`), and JavaScript immediately invoked functions.
`boolean-name-prefix` accepts a name whose first word is one of `prefixes` or a third-person verb
(`startsWith…`), or that has an `is`/`has`/`was` word later (`tokenIsMissing`); `ALL_CAPS`
constants and `ok` are exempt, and Go is skipped, since `ok` and `found` are idiomatic there.
`type-in-name` leaves `String`/`Str` out of its default suffixes, since names like
`lineNumberString` usually mean the string form of a non-string value. `file-name-mismatch` only
applies when a file holds exactly one visible top-level type and nothing else visible but that
type's own extensions (in TS/JS, only `export`ed declarations count). It compares names ignoring
case, `-`, `_`, and `.`, so `user-service.ts` and `user.service.ts` match `UserService`; it
ignores a `Test`/`Tests` suffix and a TS `I` interface prefix, accepts either side of
`Type+Extension.swift` and a type whose name contains the file's, and skips `main`, `index`,
`package`, `mod`, `.d.ts`, `.test.`, `.spec.`, and `.stories.` files. Python and Go have no
file-per-type convention, so it doesn't apply to them.

### `missing-documentation`'s `scope` parameter

Three values: `"public"` (the default), `"internal"`, or `"all"`. On Swift, TypeScript,
JavaScript, Python, and Go, this is checked against the declaration's real access level:
Swift's `public`/`open` versus `internal` versus `private`/`fileprivate`; TypeScript and
JavaScript's `export` (an exported function, or any class member, is public; an unexported
top-level function or `protected` member is internal; a `private` or `#name` member is
private); Python's leading-underscore convention (no underscore is public, one is internal,
two is private); Go's exported-by-capitalization convention (uppercase first letter is
public, lowercase is internal, since Go has no true private). In Objective-C, a C function is
public unless it's `static` (private); a method is internal, since its header declares (and
usually documents) the public contract, or private if its selector starts with `_`. Header
method declarations have no body, so they aren't checked; a `///` or `/** */` comment directly
above a method or function documents it.

TypeScript and JavaScript count only a `/** */` JSDoc comment as documentation, directly above
the declaration or the `export`/`const` that wraps it. Anonymous inline callbacks are never
flagged, since there's nothing to name in a doc comment; they still count toward
`long-function` and `cyclomatic-complexity`. Functions exported through a separate
`export { name }` list are treated as internal. Java reads its access modifiers: `public` is public,
`protected` and package-private (no modifier) are internal, and `private` is private; an interface's members are
public, and an anonymous class's are private. A Javadoc `/** */` comment documents a declaration from directly above
its annotations. Every other language always behaves as `scope: all`, since a heuristic pass over the
text can't determine access level reliably enough to filter on it.

## Per-language extras

A handful of languages get one or two additional pattern-based checks for a specific, common
mistake in that language, layered on top of the shared rules above:

| Language | Rule ID | Checks |
|---|---|---|
| bash/zsh | `shell-unquoted-variable` | An unquoted `$variable` expansion between spaces; from the parse tree, also one an `rm`, `mv`, `cp`, `chmod`, or `chown` takes as part of a word (`rm -rf $dir/build`) |
| bash/zsh | `shell-eval-usage` | `eval` usage (OWASP A05:2025) |
| bash/zsh | `shell-debug-trace` | `set -x` tracing left on |
| bash/zsh | `shell-unchecked-cd` | A `cd` or `pushd` whose failure nothing checks (no `|| exit`, `&&`, or `if`), in a script without `set -e` |
| Python | `python-bare-except` | A bare `except:` clause (OWASP A10:2025) |
| Python | `python-mutable-default-arg` | A mutable (`[]`/`{}`) default argument |
| Python | `python-debug-print` | A `print(...)` statement, except in a program: a file with a top-level `if __name__ == "__main__":` guard or a `python` shebang, whose prints are its output |
| Python | `python-eval-exec` | `eval(...)`/`exec(...)` (OWASP A05:2025) |
| Python | `python-unsafe-deserialization` | `pickle`/`marshal`/`cPickle`/`dill` loads, `pickle.Unpickler`, `jsonpickle.decode`, `yaml.unsafe_load`, or `yaml.load` without `SafeLoader` (OWASP A08:2025) |
| Python | `python-shell-injection` | `subprocess` with `shell=True`, or `os.system` (OWASP A05:2025) |
| Python | `skipped-test` | `@skip`/`@unittest.skip`/`pytest.mark.skip` |
| TypeScript/JavaScript | `js-console-log` | `console.log`/`debugger` left in |
| TypeScript/JavaScript | `js-loose-equality` | `==`/`!=` instead of `===`/`!==` |
| TypeScript/JavaScript | `ts-ignore-without-reason` | `@ts-ignore`/`@ts-nocheck`/`@ts-expect-error` with no explanation |
| TypeScript/JavaScript | `ts-double-cast` | `as unknown as T` |
| TypeScript/JavaScript | `js-var` | `var` instead of `let`/`const` |
| TypeScript/JavaScript | `js-eval` | `eval(...)` or `new Function(...)` (OWASP A05:2025) |
| TypeScript/JavaScript | `js-raw-html` | `innerHTML`/`outerHTML` assignment, `insertAdjacentHTML`, `dangerouslySetInnerHTML` (OWASP A05:2025) |
| TypeScript/JavaScript | `js-shell-injection` | `exec`/`execSync` with a template string containing `${…}` (OWASP A05:2025) |
| TypeScript/JavaScript | `skipped-test` | `it/test/describe.skip` or `.only`, `xit`/`xdescribe`, `fit`/`fdescribe` |
| TypeScript | `ts-prefer-union-type` | A plain `enum` whose members are all string literals or all implicitly numbered, not merged with a `namespace` or iterated; use a string-literal union; off unless configured |
| Swift | `swift-fatal-error` | `fatalError(...)`; `libraryOnly: true` limits it, and `swift-precondition`, to library code |
| Swift | `swift-precondition` | `precondition`/`preconditionFailure`; off unless configured |
| Swift | `fire-and-forget-task` | `Task { }`/`Task.detached { }` started as a statement with no cancellation check; off unless configured |
| Swift | `swift-unchecked-sendable` | `@unchecked Sendable` or `nonisolated(unsafe)` |
| Swift | `swift-debug-print` | A `print`/`debugPrint`/`dump`/`NSLog` statement |
| Swift | `swift-discarded-try` | A `try?` whose result is thrown away (OWASP A10:2025) |
| Swift | `swift-main-sync` | `DispatchQueue.main.sync`, which deadlocks on the main thread |
| Swift | `swift-semaphore-wait` | Blocking `semaphore.wait()` |
| Swift | `skipped-test` | `XCTSkip` or a `.disabled(...)` trait |
| Objective-C | `objc-debug-log` | An `NSLog(...)` call, which writes to the system log in release builds |
| Objective-C | `c-gets-usage`, `c-unsafe-string-function`, `c-debug-print` | The C checks, since Objective-C is a superset of C (OWASP A05:2025 for `c-gets-usage` and `c-unsafe-string-function`) |
| Objective-C | `skipped-test` | `XCTSkip`/`XCTSkipIf`/`XCTSkipUnless` |
| C | `c-gets-usage` | `gets(...)`, which can't bound its input (OWASP A05:2025) |
| C | `c-unsafe-string-function` | `strcpy`/`strcat`/`sprintf` (OWASP A05:2025) |
| PowerShell | `powershell-invoke-expression` | `Invoke-Expression`/`iex` usage (OWASP A05:2025) |
| PowerShell | `powershell-plaintext-password` | `-AsPlainText` password conversion (OWASP A07:2025) |
| PowerShell | `powershell-command-injection` | A command line built from strings (`"…$x…"`, `+`, `-f`) handed to `cmd`, `powershell`, `pwsh`, `bash`, or `sh`, directly, with `&`, or through `Start-Process`, or a non-constant string given to `[scriptblock]::Create` or `$ExecutionContext.InvokeCommand.ExpandString` (OWASP A05:2025) |
| PowerShell | `skipped-test` | A Pester `It`, `Describe`, or `Context` with `-Skip` or `-Pending`, or `Set-ItResult -Skipped` |
| C++ | `cpp-raw-new-delete` | Raw `new`/`delete` instead of a smart pointer |
| C++ | `cpp-using-namespace-std` | File-scope `using namespace std;` |
| C, C++ | `c-command-injection` | `system`/`popen` (or `std::system`, `_popen`) given a command that isn't a string literal (OWASP A05:2025) |
| C, C++ | `c-format-string` | A `printf`-family call (`printf`, `fprintf`, `dprintf`, `sprintf`, `snprintf`, `syslog`) whose format is its last argument and isn't a string literal, as in `printf(message)` (OWASP A05:2025) |
| Java | `java-generic-exception-catch` | Catching `Exception`/`Throwable` broadly (OWASP A10:2025) |
| Java | `java-print-stack-trace` | `.printStackTrace()` (or to `System.out`/`System.err`) instead of a logger, outside test code |
| Java | `java-system-out` | `System.out`/`System.err` printing |
| Java | `java-command-execution` | `Runtime.exec(…)` or `new ProcessBuilder(…)` given a command concatenated or formatted from strings, or a shell (`sh -c`, `cmd /c`) given anything but literals (OWASP A05:2025) |
| Java | `java-xxe` | A `DocumentBuilderFactory`, `SAXParserFactory`, `XMLInputFactory`, `TransformerFactory`, or `SchemaFactory` created in a method that never turns off DTDs or external entities (OWASP A02:2025) |
| Java | `skipped-test` | `@Disabled`/`@Ignore` |
| Go | `go-discarded-return-value` | A return value discarded with `_ =`, from a function, package, or method call such as `_ = os.Remove(path)` |
| Go | `go-panic-usage` | `panic()` usage |
| Go | `go-debug-print` | A `fmt.Print`/`Println`/`Printf` statement |
| Go | `go-shell-injection` | `exec.Command("sh", "-c", …)` (OWASP A05:2025) |
| Go | `skipped-test` | `t.Skip`/`t.Skipf`/`t.SkipNow` |
| SQL | `sql-select-star` | `SELECT *` instead of named columns, in a query, a view, or a routine body, written on one line or several; `t.*`, `COUNT(*)`, and `EXISTS (SELECT * …)` aren't flagged |
| SQL | `sql-missing-where` | `UPDATE`/`DELETE` with no `WHERE` clause, read whole across lines and comments, behind a `WITH`, and with `UPDATE … FROM … WHERE` or `WHERE CURRENT OF` counted as filtered (OWASP A05:2025) |
| SQL | `sql-broad-grant` | `GRANT ALL [PRIVILEGES]`, or a `GRANT` to `PUBLIC` (OWASP A01:2025) |
| SQL | `sql-string-building` | Dynamic SQL run from a string built by concatenation: PL/pgSQL `EXECUTE 'DELETE FROM ' \|\| t`, a `format('%s')` query, T-SQL `EXEC(@sql)` or `sp_executesql @sql` after `SET @sql = '…' + @x`, MySQL `PREPARE … FROM` a `CONCAT(…)` |
| SQL | `sql-nested-subquery` | A subquery nested more than `max` (3) levels deep; off unless configured |
| Swift | `swift-shell-injection` | A `Process` running a shell with `-c` and an interpolated command string (OWASP A05:2025) |
| TypeScript/JavaScript | `insecure-random` | `Math.random()` feeding a token, ID, secret, password, nonce, salt, or session value (OWASP A04:2025) |
| Python | `insecure-random` | The `random` module feeding a token, ID, secret, or password (OWASP A04:2025) |
| Go | `insecure-random` | `math/rand` feeding a token, ID, or secret (OWASP A04:2025) |
| Go | `go-unwrapped-error` | `if err != nil { return err }` with no wrapping context; off unless configured |
| Go | `go-unmanaged-goroutine` | `go` in a function with no context, WaitGroup, errgroup, or channel |
| C | `c-debug-print` | `printf`/`fprintf(stderr, …)` of a `DEBUG`/`DBG`/`XXX`/`debug:`/`"here"` message |
| C++ | `cpp-debug-print` | The same, plus `std::cout`/`cerr`/`clog <<` a debug marker |
| PowerShell | `powershell-debug-leftover` | `Set-PSDebug -Trace`, `$DebugPreference = 'Continue'`, `Wait-Debugger`, `Set-PSBreakpoint`, `Write-Host "DEBUG…"` |
| Rust | `rust-unwrap` | `.unwrap()` or `.expect(…)` outside test code (OWASP A10:2025) |
| Rust | `rust-unsafe-without-safety-comment` | An `unsafe` block, `unsafe fn`, or `unsafe impl` with no `// SAFETY:` comment (or `# Safety` doc section on an `unsafe fn`) |
| Rust | `rust-todo-macro` | `todo!()` or `unimplemented!()`, test code included |
| Rust | `rust-debug-print` | `dbg!` anywhere; `println!`/`print!`/`eprintln!`/`eprint!` outside tests and programs |
| Rust | `rust-panic` | `panic!` outside tests and programs |
| Rust | `rust-shell-injection` | `Command::new("sh")` (or `bash`, `cmd`, …) given `-c`/`/C` and a command built with `format!` or `+` (OWASP A05:2025) |
| Rust | `disabled-tls-verification` | `.danger_accept_invalid_certs(true)`/`.danger_accept_invalid_hostnames(true)`, or rustls's `dangerous().set_certificate_verifier(…)` |
| Rust | `sql-string-building` | `format!("SELECT …{}…")` and the other SQL verbs |
| Rust | `skipped-test` | `#[ignore]` |
| PHP | `php-debug-output` | `var_dump`, `print_r`, `dd`, or `dump` left in |
| PHP | `php-eval` | `eval` or `create_function` (OWASP A05:2025) |
| PHP | `php-error-suppression` | The `@` error-suppression operator, except the race-safe `!@mkdir($dir) && !is_dir($dir)` idiom (OWASP A10:2025) |
| PHP | `php-extract` | `extract()` on a superglobal (`$_GET`, `$_POST`, `$_REQUEST`, …), which lets a request overwrite local variables (OWASP A08:2025) |
| PHP | `php-loose-comparison` | `==`/`!=` on a hash, token, or password value; use `hash_equals` or `===` (OWASP A07:2025) |
| PHP | `php-shell-injection` | `exec`, `shell_exec`, `system`, `passthru`, `proc_open`, or `popen` whose first argument holds a variable or superglobal, or a backtick command holding a `$`; a call whose line uses `escapeshellarg` is skipped (OWASP A05:2025) |
| PHP | `php-weak-password-hash` | `md5`/`sha1` (or `hash('md5'/'sha1', …)`) on a password or passwd value, or assigned to one; use `password_hash` (OWASP A04:2025) |
| PHP | `sql-string-building` | A double-quoted `SELECT … FROM`/`INSERT INTO`/`UPDATE … SET`/`DELETE FROM` string interpolating `$x` or `{$x}`, one concatenated with `. $x`, or `mysqli_query`/`pg_query`/`->query(`/`->exec(` given such a string or a superglobal (OWASP A05:2025) |
| PHP | `path-traversal` | `include`/`require`(`_once`) of a path holding a variable or superglobal (OWASP A01:2025) |
| PHP | `disabled-tls-verification` | `CURLOPT_SSL_VERIFYPEER`/`CURLOPT_SSL_VERIFYHOST` set to `false` or `0` (in `curl_setopt` or an options array), or `'verify'`/`'verify_peer'`/`'verify_peer_name'`/`'verify_host' => false` (OWASP A04:2025) |
| Groovy | `groovy-debug-print` | `println`, `print`, or `printf` (bare, or on `System.out`/`System.err`) left in application code; not in tests or scripts |
| Groovy | `groovy-eval` | `Eval.me`/`x`/`xy`/`xyz`, `GroovyShell` `evaluate`/`parse`/`run`, or `GroovyClassLoader.parseClass` given code that isn't a plain string literal (OWASP A05:2025) |
| Groovy | `groovy-command-execution` | `.execute()` on an interpolated GString, a concatenated string, a variable holding one or named like a command (`cmd`), or a list whose program isn't a literal or that runs a shell with a non-literal argument (OWASP A05:2025) |
| Groovy | `jenkins-sh-interpolation` | An `sh`, `bat`, `powershell`, or `pwsh` step whose double-quoted script interpolates `params.*`, or a variable an enclosing `withCredentials` binds; use single quotes and let the shell expand it (OWASP A05:2025) |

Most of these are declarative pattern rules, the same mechanism `customRules` in your own
`.bouncer` file uses; see <doc:Configuration>. Adding one for a language that doesn't have it
yet is a data change, not new code. `swift-fatal-error`, `swift-precondition`,
`swift-shell-injection`, `insecure-random`, `fire-and-forget-task`, `go-unwrapped-error`,
`go-unmanaged-goroutine`, `ts-prefer-union-type`, `null-collection-return`, and
`shared-mutable-state` are small text rules instead, because they need more context than one
line. `shared-mutable-state` trusts any lock, queue, `Mutex`, `Atomic`, `sync.`, or `Lock(`
anywhere in the file, and skips `main.swift`, package manifests, `init`/`main`, test files, and
isolated or computed declarations; JavaScript can't race on memory, but state written across an
`await` interleaves between concurrent calls, which is why TS/JS is available through
`languages`. `null-collection-return` reads only explicit `return` statements outside closures
and nested functions.

`swift-fatal-error` and `swift-precondition` take `libraryOnly`: when true, test files and
executable code are skipped. A file is executable when it is `main.swift` or declares `@main`,
when a directory between it and its target root holds `main.swift` or an `@main` file, or when
`Package.swift` declares an `executableTarget` with the target's name. `resource-leak` follows
the variable to the end of its block; returning, yielding, deferring, `with`/`using`, storing it
in a field or struct literal, appending it, or wrapping it in `new` counts as handing it off, and
Java try-with-resources headers are skipped. `go-unmanaged-goroutine` treats any mention of
`ctx`, `context.`, `WaitGroup`, `errgroup`, `chan`, `<-`, `select`, `close(`, `done`, `quit`,
`stop`, or `shutdown` in the enclosing function, or in the goroutine's own block, as
coordination. `test-sleep`, `test-network-call`, and `test-real-clock` run only on test paths;
fake timers or frozen time turn off the `setTimeout` and clock checks, and an intercepting HTTP
mock (nock, msw, fetch-mock, responses, requests_mock, respx, httpretty, vcr, URLProtocol, gock,
httpmock) turns off the network check. `generic-error-message` needs a plain literal of at most
five words, all generic. `path-traversal` is approximate: it follows request input only on the
same line or through an assignment within the 10 lines above, and `basename`,
`filepath.Base`, `secure_filename`, `lastPathComponent`, `safe_join`, `parseInt`, `int(`,
`Atoi`, and `sanitize…` clear it. Its request sources include Java's `request.getParameter(` and
Vapor's `req.parameters.get(`, and `ssrf`, `open-redirect`, and `template-injection` follow the same
sources. `logged-secret` reads identifiers and interpolations, never
words inside strings; names ending in a describing word (`passwordField`, `tokenCount`),
presence or length checks, and lines that redact or mask are skipped. `forbidden-import`
matches a module, anything under it (`lodash/fp`, `UIKit.UIView`), or a trailing-`*` prefix.

Rust (`.rs`) is parsed with tree-sitter too, and gets the shared parse-tree rules: `function_item`s (free, in an
`impl`, or a trait's default method) are functions, with `self` not counted as a parameter and a `bool` one a
flag; closures are nested functions; `if`, `match` (each `match_arm` is a branch, for `switch-on-type-smell`
and cyclomatic complexity), `loop`, `while`, and `for` are the control flow, with `&&`/`||` runs scored as
elsewhere. The `?` operator isn't a decision point: like Swift's `try`, it propagates an error without a path
the reader has to follow. Structs, enums, unions, and traits are the types, and an `impl` block's members count
toward the same-named type in the same file (an `impl` for a type declared elsewhere isn't merged); LCOM4 and the
design-smell facts aren't mapped, since a type's methods and fields live in separate blocks. Visibility is the
`pub` modifier (bare `pub` is public, `pub(crate)`/`pub(super)`/`pub(in …)` internal, none private, and a trait's
methods take the trait's); a `///` or `/** */` comment above the item's attributes, a `#[doc = …]` attribute, or a
`//!` comment opening its body documents it. `naming-convention` expects snake_case functions and CamelCase types,
with raw identifiers (`r#type`) allowed. Rust has no ternary or `catch`, so `nested-ternary` and `empty-catch`
don't apply, and `global-mutable-state` isn't mapped (`static mut` can't be told from `static` by node type).
A test is a function with a `#[test]`-style attribute (`#[test]`, `#[tokio::test]`, `#[rstest]`, …); its
assertions are the `assert!`/`assert_eq!`/`assert_ne!`/`debug_assert*!` macros, or `#[should_panic]`, but not
`.unwrap()`. Numbers named by `let`, `const`, `static`, a struct field, an enum discriminant, a `match` pattern,
an array length, or a macro argument aren't magic.

The Rust checks treat as test code a `#[test]`-style function, anything under `#[cfg(test)]`, a file opening
with `#![cfg(test)]`, and any file under the package's `tests/`, `benches/`, or `examples/`, under a `tests`
module folder (`src/tests/…`), or named `tests.rs`. A program, where `println!` and `panic!` are expected, is a
build script, any `main.rs`, anything under `src/bin/` or `examples/`, a file declaring `fn main`, or any source
file of a package with a `src/main.rs` and no `src/lib.rs`; the package is the nearest folder above the file with
a `Cargo.toml`. `dbg!` is always flagged. Arguments to another macro (`vec![x.unwrap()]`) aren't parsed, so
they aren't checked, and a shell command built into a variable before `.arg(cmd)` isn't followed. The
cross-language text rules (`secret-looking-pattern`, `weak-crypto`, `insecure-http-url`, `hardcoded-ip`, and the rest)
apply to Rust as written.

Rust's project graph has one node per file. A crate's modules live under its root file's folder (`src/lib.rs`,
`src/main.rs`, `src/bin/*.rs`, `tests/*.rs`, `build.rs`, …), with module `a::b` in `a/b.rs` or `a/b/mod.rs`. A
crate root's `mod name;` is an edge to `name.rs` or `name/mod.rs` beside it; a nested module's `mod` declarations
aren't edges, since they only place children in the tree and would make any `use` of an item in `a/mod.rs` reach
every module under `a`. A `use` path (lists expanded, aliases and globs dropped) is an edge to the deepest module
file it names, starting from `crate::`, `self::`, `super::`, a child module, or another crate: a workspace member's
library when the root `Cargo.toml`'s `[workspace] members` (globs included) lists it, keyed by its `[lib] name` or
package name, and otherwise an external crate. A `use` of an item in the importer's own ancestor module (`use
crate::Error`, `use super::*`) isn't an edge. `Cargo.toml` is read line by line: section headers, string values,
and string arrays over one or several lines, with `#` comments. `#[path = "…"]` modules and macro-generated
modules aren't followed, and `unused-export` isn't mapped for Rust, since a library's `pub` items are its API.
`duplicate-code` tokenizes Rust with `"` as its only quote, so a lifetime (`'a`) doesn't open a string.

PHP (`.php`, `.phtml`) is parsed with tree-sitter too, and gets the shared parse-tree rules, with `empty-catch`
from the parse tree rather than the text rule. The PHP checks treat files under `tests/` and files named
`*Test.php` (PHPUnit and Pest) as test code, and `assert*` calls and Pest's `expect()` as assertions. The PHP
pattern rows above are line patterns: they skip comment lines (`//`, `#` but not a `#[…]` attribute, `/*`, and a
docblock's `*`), and they read only the line, so a query or command built across several lines, or into a
variable before the call, isn't followed. `php-shell-injection` reads a call's first argument, so `exec`'s output
variable doesn't count, and trusts any `escapeshellarg` on the line, even if another argument goes unquoted.
`path-traversal`'s PHP row flags any include whose path holds a variable, request input or not; an autoloader that
includes a computed class file can say so with `// bouncer:disable-line path-traversal -- reason`.
`weak-crypto` skips a line `php-weak-password-hash` reports, so a hashed password is reported once, with the
password-specific fix, and MD5 or SHA-1 used for anything else (a cache key, the WebSocket handshake) stays a
`weak-crypto` finding. Heuristic PHP, when a file falls back from the parse tree, reads `function` declarations,
`switch` and `match`, and top-level `use` lines, and expects camelCase functions and methods (a magic method's
`__` allowed) and PascalCase classes, interfaces, traits, and enums.

PHP's project graph has one node per file. A `use` of a namespaced name (aliased and grouped ones included) is an
edge to the file the repository-root `composer.json`'s PSR-4 `autoload` or `autoload-dev` maps it to, by the longest
matching prefix, when that file is in the project; a `use function` or `use const` links to its namespace's file only
when one exists. An `include`/`require` of a string literal resolves against the requiring file's folder (`__DIR__`
included) or else the repository root; computed paths aren't followed. So `import-cycle` and `high-fan-out` cover PHP.
Vendor namespaces, `psr-0`, `classmap`, and `files` autoload entries add no edges, and a missing or malformed
`composer.json` means no `use` edges. `unused-export` isn't mapped for PHP, since a class in the same namespace needs no
`use`.

The Groovy checks read the parse tree. `groovy-debug-print` treats as test code files under `src/test/` (or any
`src/…Test…/` folder) or a `test/` or `tests/` folder, and files named `*Spec.groovy`, `*Test.groovy`, or
`*Tests.groovy`; and as scripts, whose prints are their output, `.gradle` and `.gsh` files, `Jenkinsfile`s, files
that declare no class, interface, trait, enum, or record, and files declaring a `static main`. A `print` called on
anything but `System.out` or `System.err` is someone else's method and isn't flagged. `groovy-eval` takes `Eval`'s
last argument as the code and an engine method's first; it knows a `GroovyShell` or `GroovyClassLoader` created on
the spot (`new GroovyShell().evaluate(code)`), or a variable, field, or parameter of that type or created with `new`
in the same file. `groovy-command-execution` checks `.execute()` with no arguments or with an environment and folder,
so JDBC's `statement.execute(sql)` and an executor's `execute(task)` aren't read; it follows a variable to what the
file assigns it (two steps deep), and when the file never assigns it, judges it by a name ending in `cmd`, `command`,
or `commandLine`. A list with a literal program and variable arguments (`['git', 'log', ref].execute()`) passes them
without a shell, so it's the fix rather than a finding, unless the program is a shell. `jenkins-sh-interpolation`
reads a step's first argument or its `script:` argument, and the `…Variable:` names (`variable`,
`usernameVariable`, `passwordVariable`, …) of every `withCredentials` around it; a single-quoted script has no
interpolation, so it's never flagged. A step interpolating `params` is an injection; a step interpolating a
credential also leaks it into the process list and build log, and both are reported under OWASP A05:2025.

The Java checks read the parse tree. Methods, constructors (measured as `constructor`), a record's compact
constructor, and lambdas are functions; an anonymous class's methods are measured too, though the class isn't a type
of its own. A `switch`'s `default` isn't a branch, and a pattern case's `when` guard is one. Tests are methods
annotated `@Test` (JUnit 4 and 5, TestNG), `@ParameterizedTest`, `@RepeatedTest`, `@TestFactory`, or
`@TestTemplate` in test code: files under `src/test/` (or any `src/…Test…/` folder) or a `test/` or `tests/`
folder, and files named `*Test.java`, `*Tests.java`, or `*IT.java`. `java-print-stack-trace` skips that test code.
`java-command-execution` follows a variable to what its method assigns it (two steps deep); a `Runtime` is
`Runtime.getRuntime()` or a field, variable, or parameter of that type. `java-xxe` accepts any setting in the same
method that turns off DTDs, external entities, or external access (`disallow-doctype-decl`, the
`external-general-entities` features, `ACCESS_EXTERNAL_DTD`, `SUPPORT_DTD`, `IS_SUPPORTING_EXTERNAL_ENTITIES`,
`FEATURE_SECURE_PROCESSING`). The project pass links Java and Groovy imports both ways through package and class
names under `src/<source set>/java` and `src/<source set>/groovy` roots at any depth, so Maven and Gradle modules
count. `unused-private-symbol` skips annotated members and the members serialization calls by name.

C and C++ are parsed with tree-sitter too, and get the shared parse-tree rules. A C function, and in C++ a method
defined in its class or out of line (`void Widget::resize(int n)`, measured as `resize`), a template's function, an
operator (`operator==`), a constructor, and a destructor (measured as `constructor` and `destructor`) are functions,
named through their nested declarators; C++ lambdas are nested functions, for `long-closure`. Structs, unions, and
enums with a body are types (an anonymous one takes its `typedef`'s name), and in C++ classes too; a namespace isn't
one, and only a class is a class for `data-class`, `god-class`, and `lack-of-cohesion`, where a method reaches a
field as `this->x` or by its bare name. `if`/`else`, the loops (C++'s range `for` included), each `case`, the
ternary, C++'s `catch`, and `&&`/`||` are the branches, and C++'s `empty-catch` comes from the parse tree rather
than the text rule. A `/** */` or `///` comment directly above (or above its `template <…>`) documents a
declaration. A C function is public unless `static`; a C++ member takes its class's `public:`, `protected:`
(internal), or `private:` section, with a `class`'s members private and a `struct`'s public until one is written,
a method defined out of line is internal (its class declares, and documents, it), and a function in an anonymous
namespace or declared by a test macro is private. `naming-convention` accepts any identifier for C functions and
types and C++ functions (operators included), and PascalCase or snake_case C++ types. Tests are GoogleTest's
`TEST`, `TEST_F`, `TEST_P`, and `TYPED_TEST` functions, and the block after a Catch2 or doctest `TEST_CASE` or
`SCENARIO`, asserting with `EXPECT_…`, `ASSERT_…`, `REQUIRE…`, or `CHECK…`; in C, `test…` functions under a
`test/` or `tests/` folder or in a `test_*.c` or `*_test.c` file, asserting with Unity's, CMocka's, Check's, or
CUnit's macros or `assert`. Numbers named by a declaration, an assignment, a `case` label, an enumerator, an
initializer, an array size, a bit-field width, or a C++ default argument or template argument aren't magic.

C leans on the preprocessor, and the grammar reads code it can't expand as best it can. A definition with no
function declarator, or with a macro call glued to its declarator (`DECLARE(a) DECLARE(b) int f(void) { … }`), isn't
measured as a function, and a lone macro name before a declaration (`API_EXPORT int f(void)`) doesn't break it. When
more than a third of a file's declarations fail to parse otherwise (an `#if` block, include guard, namespace, or
`extern "C"` is opened to the declarations inside it, and a macro call standing alone isn't one), the file gets the
heuristic checks instead, though its includes still come from the parse tree. `c-command-injection` and
`c-format-string` read the parse tree: a string literal, an all-caps macro, or a translation lookup (`_("…")`,
`gettext`) is constant text, `system(NULL)` only asks whether a shell exists, and a format followed by its own
arguments, or any `v…printf`, is a wrapper passing its format along, so none of those is flagged.

C and C++ project graphs have one node per header and source pair (`list.h` beside `list.c`), as Objective-C's do.
A quoted `#include` resolves beside the including file, then under an `include/` or `src/` folder or at the top of
each folder above it up to the repository root, then to the one file in the project with that path suffix; an
angle-bracket `#include <…>` is the system's or a package's. So `import-cycle` and `high-fan-out` cover C and C++,
and the inheritance rules read each C++ class's base classes. `duplicate-code` reads C++'s raw strings
(`R"(…)"`) as one literal.

The shell checks read the parse tree. `shell-unchecked-cd` counts a `cd` as checked when it's the left side of `&&` or
`||` (`cd "$dir" || exit`, `cd build && make`) or an `if`, `elif`, `while`, or `until` condition (`if ! cd "$dir"`),
looked through `!` and redirections; a bare `cd` (home) isn't flagged, and a script that runs `set -e` (alone or as
`set -euo pipefail`), `set -o errexit`, `setopt err_exit`, or `-e` on its `#!` line has every `cd` checked for it.
`shell-unquoted-variable` runs as a text pattern on every shell line; the parse tree adds unquoted expansions (`$x`,
`${x}`, `$1`, `$@`, but not `$#`, `$?`, or `${#x}`) that `rm`, `mv`, `cp`, `chmod`, or `chown` (directly or after
`sudo`) takes as an argument or inside one, on lines the pattern doesn't already flag. zsh doesn't split or glob an
expansion unless told to, so the parse-tree part skips `.zsh` files. Magic numbers in shell code are the ones a test
compares or a C-style `for` bounds (`[[ $tries -gt 5 ]]`, `(( n > 99 ))`); a command's arguments (`exit 3`,
`sleep 30`), assignments, redirections, `case` patterns, `for` lists, and `${x:0:8}` slices name theirs.

PowerShell's functions are `function` and `filter` definitions, advanced ones with `[CmdletBinding()]` and a
`param()` block included, and class methods and constructors (a constructor is measured as `new`); a script block is
an anonymous closure, so a short `ForEach-Object { … }` or `Where-Object { … }` block is nothing while a long one is a
`long-closure`, and Pester's `Describe`, `Context`, `It`, and setup blocks aren't measured as closures at all. `class`
and `enum` are the types. `if` and `elseif`, each `switch` clause but `default`, the loops, `catch`, `trap`, `-and`
and `-or`, and PowerShell 7's `&&` and `||` are the branches; `return`, `throw`, `exit`, `break`, and `continue`
make what follows unreachable, and `empty-catch` comes from the parse tree. Locals are the variables a function
assigns, `$script:`, `$global:`, `$env:`, and `$this.` targets aside. Comment-based help (`<# .SYNOPSIS … #>`) above a
function, with at most one blank line between, or inside its body, or any comment directly above, documents it.
`naming-convention` expects a `Verb-Noun` function (`Get-Item`) and PascalCase methods and types; with its
`approvedVerbs` parameter on, a function whose verb isn't on PowerShell's approved list (`Get-Verb`) is flagged too.
Tests are the `It` blocks in a `*.Tests.ps1` file, asserting with `Should` or `Assert-MockCalled`. Magic numbers are
the ones a condition compares (`if ($tries -gt 5)`) or a `for` bounds; a command's arguments (`Start-Sleep -Seconds
30`), method arguments, assignments, parameter defaults, attribute arguments, hashtable entries, `switch` clauses,
output values, and `return` or `exit` codes name theirs. A `.psd1` manifest is a hashtable, so it parses cleanly
and trips nothing but the text rules, such as secrets. The grammar doesn't know PowerShell 7's `?:` ternary and
breaks only the statement around one; when more than one statement in four (counting each statement in a function's,
script block's, or class's body) fails to parse, the file gets the heuristic checks instead, with the text
`empty-catch`. `powershell-command-injection` reads the parse tree: a string interpolating only `$PSScriptRoot`,
`$PSHOME`, or `$PSCommandPath`, separate arguments, and a program that isn't a shell aren't flagged, and
`Invoke-Expression` is left to `powershell-invoke-expression`. Dot-sourcing (`. ./lib.ps1`, `. $PSScriptRoot/lib.ps1`)
and `Import-Module` of a literal or `$PSScriptRoot`-relative path are import edges, resolved from the script's folder
and then the repository root, a module folder to its own `.psm1` or `.psd1`; `duplicate-code` reads `#` and `<# #>`
comments, backtick escapes, and `@"…"@` and `@'…'@` here-strings.


SQL's functions are its routines: `CREATE [OR REPLACE] FUNCTION` and `CREATE PROCEDURE`, named by the last part of
their name (`dbo.archive` is `archive`), with their declared arguments as parameters. A trigger isn't one, since
the grammar reads no body for it, and a table isn't a class. Branches are each `CASE` arm's `WHEN` and each `AND`
and `OR`, though not `BETWEEN … AND`. The grammar reads SQL, not the procedural code routine bodies are often
written in, so a PL/pgSQL, MySQL, or T-SQL body it can't read has its branches counted from its text instead: `IF`,
`ELSIF`, `WHEN`, `WHILE`, `REPEAT`, `FOR … IN`, `AND`, and `OR`, outside comments and strings. A body written as a
`'…'` string is measured for size, but its branches aren't counted. A `--` or `/* */` comment on the line just above
a `CREATE` documents it, any routine name passes `naming-convention`, and numbers are data, so `magic-number` doesn't
run. `sql-missing-where` and `sql-select-star` read the parse tree, and their text patterns still run on the lines
of any statement the grammar couldn't read. `sql-string-building` follows a variable holding the query to what's
assigned to it in the same routine; values passed with `USING` or `sp_executesql` parameters, and names quoted with
`quote_ident`, `format('%I')`, or `QUOTENAME`, are safe. psql's `\i`, `\include`, `\ir`, and `\include_relative`, and
SQLite's `.read`, of a literal path are import edges, resolved from the script's folder and then the repository
root, so `import-cycle` and `high-fan-out` cover SQL scripts, and `duplicate-code` reads SQL's `''` escapes,
`"quoted"` and `` `quoted` `` names, `$tag$ … $tag$` strings, and keywords in any case.

## C style

These enforce a strict C house style, such as a C89 code base's. Each is off unless configured, so a project turns
on the ones its guidelines ask for (a per-path setting can limit them to some folders). They run on C files and,
except `c-cpp-comment`, on C++ files too.

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `c-cpp-comment` | A `//` comment in a C file; off unless configured | warning | `standard` (`c89`: every one; `c99`: only one a trailing backslash continues onto the next line) |
| `c-else-placement` | An `else` (or `else if`) on the wrong line for its `if` block's `}`; off unless configured | warning | `style` (`same-line`, `} else`; or `new-line`, `else` below the `}`) |
| `c-call-paren-spacing` | A space between a function's name and its `(` in a call, as in `run (x)`, or a declaration; and the space after `if`, `while`, `for`, `switch`; off unless configured | warning | `declarations` (true), `keywordParenSpace` (`any`; or `none`, `if(x)`; or `one`, `if (x)`), `keywords` (`if`, `while`, `for`, `switch`; `sizeof` may be added) |
| `c-explicit-null-comparison` | `x == NULL`, `x != NULL`, or `NULL == x` as a condition, rather than `if(!x)` or `if(x)`; off unless configured | warning | `nullNames` (`NULL`, `nullptr`); `statements`: the conditions checked (`if`, `while`, `do`, `for`, `ternary`) |
| `c-assignment-in-condition` | An assignment (`=`, `+=`, …) inside an `if`, `while`, `do … while`, or `for` condition; off unless configured | warning | `allowParenthesized` (true: `while((c = getc(f)) != EOF)` is allowed); `statements`: the conditions checked (`if`, `while`, `do`, `for`) |
| `c-one-statement-per-line` | Two statements on one line, an unbraced body on its `if`, `else`, loop, or `do` line (`if(x) return;`), or a statement on its block's `{` line; off unless configured | warning | `allowSameLineBody` (false) |
| `c-operator-spacing` | A binary or assignment operator, or a declaration's `=`, without a space or line break on each side, as in `a=b+1`; off unless configured | warning | `ignoredOperators` (none) |
| `c-cast-spacing` | A space after a cast's `)`, as in `(int) x`; off unless configured | warning | `space` (`none`; or `one`, exactly one space) |
| `c-parenthesized-return` | A `return` whose whole value is in parentheses, as in `return (x);`; off unless configured | warning | `allowExpressions` (false: with true, only a lone name or literal in parentheses is flagged, not `return (a == b);`) |
| `c-sizeof-parens` | `sizeof` of an expression without parentheses, as in `sizeof x` or `sizeof *p`; off unless configured | warning | none |
| `c-typedef-struct` | A `typedef` naming a struct type, as in `typedef struct node node_t;`, where a style writes `struct node`; off unless configured | warning | `namedOnly` (false: an anonymous struct's typedef is flagged too) |
| `c-os-ifdef` | An `#ifdef`, `#ifndef`, `#if`, or `#elif` testing an operating system, compiler, or CPU macro (`_WIN32`, `__APPLE__`, `__linux__`, `_MSC_VER`, …) rather than a feature macro (`HAVE_…`); off unless configured | warning | `macros` (the built-in list; `X*` matches a prefix), `extraMacros` (none), `allowedPrefixes` (none) |
| `c-banned-format-specifier` | A listed conversion in a `printf`- or `scanf`-family format, such as `%n`; off unless configured | warning | `specifiers` (`%n`), `functions` (the `printf` and `scanf` families and `syslog`) |

The C style rules read the parse tree, and the text between its nodes where the tree drops what they judge
(whitespace and line breaks); a file that falls back to the heuristic checks isn't style-checked, and neither is
code the parser misread: a node holding, beside, or inside a parse error, one after a declaration the parser had
to invent a `;` for (as behind an unknown macro such as `UNITTEST`), or an expression statement outside any
function (as `CURL_EXTERN CURLcode run(CURL *curl);` reads to the grammar). Only C code is
read, so a macro's body (`#define`) isn't checked, while code inside `#if` blocks is. `c-else-placement` skips an
`if` whose body has no braces, and an `else` with a comment between it and the `}`. `c-call-paren-spacing` skips a
callee or declarator in parentheses (`(*handler) (x)`), and a keyword not followed by `(` (`sizeof x`,
`if constexpr`). `c-explicit-null-comparison` flags only a comparison whose value is tested: an `if`, `while`,
`do`, `for`, or `?:` condition, or a parenthesized, negated, `&&`, or `||` part of one, so `return p != NULL;`
isn't. `c-assignment-in-condition` skips a `for` loop's initializer and update. `c-one-statement-per-line`
skips an `else if` and an empty `;` body (`while(*p++);`). `c-operator-spacing` leaves unary operators, `->` and
`.`, a declarator's `*`, and `#include` paths alone, and checks `#if` conditions. `c-operator-spacing` also skips a parenthesized lone name right
against `-`, `+`, `*`, or `&` (`(DWORD)-1`), likely a cast the parser misread. `c-cast-spacing` skips a cast
to a bare type name of a value starting with `-`, `+`, `*`, or `&` (`(len) - 1`), which may be a misread
subtraction, and a cast followed by a line break. `c-sizeof-parens` skips C++'s `sizeof...(T)`. `c-typedef-struct` skips a typedef of a pointer or
function type built on a struct (`typedef struct node *node_ptr;`). `c-os-ifdef` reports each directive once, at
its first listed macro, and never flags one starting with an `allowedPrefixes` entry, so `macros: ["_*", "__*"]`
with `allowedPrefixes: ["__cplusplus", "__STDC"]` flags every reserved macro but those.
`c-banned-format-specifier` reads a call's first string-literal argument, so a project's own wrapper
(`log_info(ctx, "%zu", n)`) is read once `functions` names it; an entry with a length modifier (`%zu`) matches
exactly, and one without (`%n`) matches any modifier (`%hn`).

## Project rules

These look across files, using each file's imports and exports. `bouncer review` runs them;
`bouncer check` runs them only with `project.inCheck` set (see <doc:Configuration>).

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `import-cycle` | A cycle of imports, reported once at an import inside it with the full path | warning | none |
| `layer-violation` | A file in a lower layer importing a higher one (a later `layers` entry importing an earlier one, such as domain code importing UI) | warning | `layers`: path globs, top layer first (none, so off) |
| `unused-export` | A TS/JS named export nothing in the project imports; Next.js App Router convention files (`page`, `layout`, `route`, and the rest under `app/`), `middleware`, and `instrumentation` count as entry points | warning | `entryPoints`: globs whose exports are used externally |
| `high-fan-out` | A file, Swift target, or Go package depending on too many others in the project | warning | `maxDependencies` (15) |
| `hub-module` | A file, target, or package too much of the project depends on | warning | `maxDependents` (30) |
| `unstable-dependency` | A stable module importing a less stable one (Stable Dependencies Principle) | warning | `minDifference` (30, a percentage) |
| `missing-test-file` | A source file with no conventionally named test file; off unless configured | warning | none |
| `unused-public-symbol` | A Swift `public`/`open` declaration no other target uses; off unless configured | warning | `publicTargets`, `ignoreNames` |
| `duplicate-code` | A block of code copied into another file, exactly, with renamed identifiers or changed literals, or with small edits (reported as a near-duplicate) | warning | `minTokens` (50), `minLines` (6), `ignoreLiterals` (true), `maxGap` (40), `minSimilarity` (80), `ignore` (none) |
| `hotspot` | A file that changes often and is complex: commits over `sinceDays` days × total cyclomatic complexity; the top `top` are reported at their most complex function | warning | `sinceDays` (180), `minCommits` (5), `minComplexity` (30), `top` (5), `ignore` (none) |
| `change-coupling` | Two files that keep changing in the same commits although neither imports the other | warning | `sinceDays` (180), `minShared` (5), `minRatio` (0.5), `maxFilesPerCommit` (30) |
| `single-author-file` | A file nearly all of whose recent commits are by one author (bus factor 1); off unless configured | warning | `sinceDays` (365), `minCommits` (5), `minShare` (0.9) |
| `divergent-change` | A file whose commits change alongside several unrelated groups of modules; off unless configured | warning | `sinceDays` (365), `minReasons` (3), `minCommitsPerReason` (3), `maxFilesPerCommit` (30), `maxModulesPerCommit` (3) |
| `shotgun-surgery` | A file whose typical commit also changes many files across many modules; off unless configured | warning | `sinceDays` (180), `minCommits` (5), `minFiles` (6), `minModules` (3), `maxFilesPerCommit` (30) |
| `deep-inheritance` | A class more than `maxDepth` project classes deep (DIT) | warning | `maxDepth` (4) |
| `many-subclasses` | A class with more direct subclasses than allowed (NOC); off unless configured | warning | `maxChildren` (10) |
| `refused-bequest` | A subclass overriding inherited methods only to throw, trap, or do nothing | warning | none |
| `parallel-inheritance` | Two hierarchies whose subtypes pair up by name (`CircleShape`/`CircleRenderer`) | warning | `minPairs` (3), `minShare` (0.75) |
| `main-sequence-distance` | A module far from the main sequence, `abs(A + I − 1)`; off unless configured | warning | `minTypes` (5), `maxDistance` (0.7) |
| `data-clump` | The same 3+ parameters or fields (name and type) in several functions and types across files | warning | `minMembers` (3), `minOccurrences` (4), `maxMembers` (12) |
| `repeated-switch` | The same `switch` subject with shared cases in several files | warning | `minOccurrences` (3), `minFiles` (3), `minSharedCases` (2), `ignoreSubjects` (none) |
| `single-implementation-interface` | A protocol or interface with one implementation and no test double; off unless configured | warning | `includePublic` (false) |
| `liskov-substitution` | A concrete type implementing a protocol, interface, or abstract-class requirement only to throw or trap, or an override adding a precondition on its arguments the parent lacks | warning | none |
| `interface-segregation` | A protocol, interface, or abstract class a conformer implements mostly as empty or throwing stubs | warning | `minRequirements` (5), `minStubs` (3), `minShare` (0.5) |
| `single-override-subclass` | A subclass adding no fields that overrides exactly one parent method; off unless configured | warning | none |
| `inappropriate-intimacy` | Two types in different files each reading the other's fields | warning | `minFields` (2) |
| `dependency-inversion` | A type constructing and keeping an implementation of a project abstraction, or a service, instead of taking it in its initializer; off unless configured | warning | none |
| `alternative-interfaces` | Two unrelated types with matching method signatures under different names; off unless configured | warning | `minMatches` (3), `minShare` (0.5), `maxSharers` (4) |
| `unused-dependency` | A SwiftPM, `package.json`, or `go.mod` dependency no code imports | warning | `ignore` (none) |
| `inconsistent-terminology` | A module mixing synonym verbs (`fetchX`, `getY`, `loadZ`); off unless configured | warning | `groups`, `ignoreNames` |
| `missing-readme` | A SwiftPM target, `package.json` package, or Go module without a README; off unless configured | warning | `includeTests` (false) |
| `missing-lockfile` | A `package.json` with dependencies and no npm, pnpm, Yarn, or Bun lockfile at or above it; a binary crate's or workspace's `Cargo.toml` without `Cargo.lock`; the root `Package.swift` with remote dependencies and no `Package.resolved` (only with `swiftPackages`); a `composer.json` with requirements and no `composer.lock`, reported at line 1 (OWASP A03:2025) | warning | `swiftPackages` (false) |

`layer-violation` reads `layers` as an ordered list: a file in one layer may import its own layer
or any later one, never an earlier one, and files matching no layer are unconstrained. For
example, `["src/ui/**", "src/domain/**", "src/infra/**"]` lets the UI use the domain and the
domain use infrastructure, but not the reverse.

Objective-C's graph has one node per header-and-implementation pair (`Foo.h` beside `Foo.m` or
`Foo.mm`, shown as `Foo`), so `A.m` importing `B.h` while `B.m` imports `A.h` is a cycle. A
quoted `#import`/`#include` resolves beside the importing file, then to the one project file with
that path suffix (none, or several, is unresolved); `#import <Kit/Button.h>` and `@import Kit;`
resolve only to a project `Kit/` folder holding that header (or `Kit/Kit.h`), and anything else is
a system or package module. `#import "App-Swift.h"` is an edge to Swift module `App` (the same node
as Swift target `App`, or a node of its own when no folder is named for the module), and a
`*-Bridging-Header.h` belongs to the Swift target whose folder holds it, so its imports are edges
from that Swift module. Macros and `#if` branches aren't evaluated, so a conditional import counts
whether or not it's compiled, and the usual mixed-target arrangement (Objective-C importing
`App-Swift.h` while the bridging header imports that Objective-C) shows up as an `import-cycle`.

`unused-export` skips default exports, which frameworks load by convention (pages, stories,
configs), and entry points: `index` files, `.d.ts` files, tests, stories, `*.config.*` files, and
anything matching `entryPoints`. A namespace import or `export *` counts every export as used.

`unstable-dependency` uses Robert Martin's instability, `outgoing / (incoming + outgoing)`: 0 for
code everything depends on, 1 for code nothing depends on. It flags an import whose target is
more unstable than its source by more than `minDifference` percentage points, since changes to
volatile code then ripple into the stable code that depends on it.

`unused-public-symbol` infers usage by name, since Swift imports name a module rather than
symbols: a public declaration counts as used if any file in another target (test targets
included) refers to it, or declares the same name, which is how a protocol requirement's
implementation elsewhere shows up. Overrides, operators, `@objc` declarations, protocol
requirements, and `@main` types are skipped, and so are `body`, `description`,
`debugDescription`, `hash`, `encode`, and `id` plus anything in `ignoreNames`. List library
targets whose public API is meant for other packages in `publicTargets`. Because it matches by
name, two symbols sharing a name hide each other, and a value used without naming its type can
look unused; treat its findings as candidates to make `internal`.

Matching by symbol instead is possible but not built. It would read the index store the Swift
compiler writes during `swift build`, through `IndexStoreDB`, and match each declaration's
unique symbol ID (USR) to its references and protocol conformances. The cost: the rule would
need a fresh build, so it couldn't run in `check`, and Bouncer would take on a dependency that
tracks the Swift toolchain version. It can be built if there's demand.

`commented-out-code` scores each comment line on code shapes (a trailing `;`, `{`, or `}`,
assignments, calls, keywords) against prose shapes (mostly plain words, English function words,
a sentence-ending period). A stretch needs `minLines` code-like lines, or one unambiguous line
such as `// let total = compute(items)`. It skips doc comments, license headers, Python
docstrings, examples (fenced, indented under prose, or after a line ending in `:` or `e.g.`),
URLs, task markers, tool directives (`swiftlint:`, `eslint-disable`, `@ts-`, `noqa`, `go:`), and
Go cgo preambles, and it doesn't run on unrecognized languages. `redundant-comment` flags a lone
line comment of two or more content words that all appear in the next statement's identifiers,
keywords, or the verbs its operators imply, such as `// increment counter` above `counter += 1`.

`inconsistent-indent` measures each block's first line against the line that opens it (`{`,
Python's `:`, a shell `then`/`do`/`else`), skipping blocks opened on continuation lines or inside
an open bracket, comments, multi-line strings, and tab-indented lines (those are
`mixed-indentation`'s). The most common step is the file's width; it reports the first block that
differs, once per file, only when that width covers at least two blocks and more than the others
combined. With `width` set (such as `2`), it checks every code line instead, reporting each one whose
leading spaces aren't a multiple of `width`; lines inside an open parenthesis or bracket, and lines
continuing the one above (after a trailing comma, operator, or ternary `:`, or starting with a
closing bracket or operator), are alignment and are skipped, so arguments aligned under an opening
parenthesis never count. `hardcoded-ip` only looks inside quoted strings on code lines and skips test, fixture,
and mock files. It still flags private ranges (`10.x`, `172.16–31.x`, `192.168.x`), which are
deployment details too; list prefixes such as `"10."` in `allow` to accept them. IPv6 isn't
checked. `insecure-random` needs the random value to be assigned to a token-, ID-, or
secret-like name, built with `.toString(36)`, or produced in a function with such a name; Python
needs `import random`, and Go a `math/rand` import without `crypto/rand`.
`swift-shell-injection` follows only an interpolated string literal right after `"-c"`, with a
shell named in the same argument list or as the nearest `executableURL`/`launchPath`; a command
built into a variable first isn't followed. `duplicate-import` ignores Swift imports in different
`#if` branches, Python imports that aren't at module level, and TypeScript type-only or
namespace imports next to value imports. `unsorted-imports` compares runs of import lines with no
blank line or comment between them, ignoring case and Swift attributes; TypeScript and JavaScript
sort packages before `@/`/`~` aliases, then `../`, then `./`, and side-effect imports stay put;
Python accepts isort's default or a plain order by module. Go isn't checked, since gofmt sorts
imports.

`missing-test-file` looks for `foo.test.ts`/`foo.spec.ts`, `test_foo.py`/`foo_test.py`,
`foo_test.go`, or `FooTests.swift`/`FooTest.swift` anywhere in the project. It's off by default;
turn it on by listing it under `rules`.

`duplicate-code` tokenizes each Swift, TypeScript/JavaScript, Python, Go, and Objective-C file without
whitespace or comments, normalizing identifiers (by consistent renaming, so a copy with renamed
variables still matches) and literals, and fingerprints it with k-gram winnowing; fingerprints
are cached in `.bouncer-cache/facts.json`. Copies of at least `minTokens` tokens and `minLines`
code lines are grouped into clone classes, and each copy is reported once, naming the first copy
(by path, then line) and, for three or more, how many copies there are. Copies within one file
are left to `duplicate-block`. Set `ignoreLiterals` to `false` to require literal values to
match, and list generated or vendored paths in `ignore` (or `exclude`). Copies split by an
inserted, deleted, or changed line (Type-3 clones) are joined into one near-duplicate, reported
as `Nearly duplicates … (N tokens, ~X% identical)`: runs between the same two files join when
they follow within `maxGap` tokens in both files, one piece is at least 31 tokens, and an
estimated `minSimilarity` percent of the span is identical. Set `maxGap` to 0 to report only
exact and renamed copies.

`hotspot`, `change-coupling`, and `single-author-file` read the repository's history with one
`git log` call per run. They count the window back from `HEAD`'s commit date rather than today,
skip merge commits, follow renames to each file's current path, and tell authors apart by email
as `.mailmap` maps it. Outside a git repository they do nothing. `hotspot` measures the
`10 × top` most-changed code files with the same analyzers as `cyclomatic-complexity`, and skips
generated files (a header saying `DO NOT EDIT`, `@generated`, or `Code generated by`).
`change-coupling` scores a pair as shared commits over the average of the two files' commit
counts and ignores commits touching more than `maxFilesPerCommit` files. It only pairs files in
the dependency graph that aren't in the same Swift target or Go package and aren't joined by an
import either way, since that coupling is already visible. `single-author-file` stays quiet when
the window has fewer than two authors. `divergent-change` approximates a commit's reason by the
other modules it touches (Swift targets, Go packages, or folders; test, generated, and non-code
files and the file's own module left out): commits sharing a module or joined by an import are
one reason, commits touching more than `maxModulesPerCommit` other modules are ignored, and
manifests (`Package.swift`, `setup.py`, `__init__.py`) aren't reported. `shotgun-surgery` uses
the median commit, counting only hand-written, non-test code files, and reports files changed in
exactly the same commits once. Both are off by default because how a team slices commits
decides what they find.

The structure rules (`deep-inheritance` through `inconsistent-terminology`) read the types,
functions, and `switch` statements each analyzer caches in `.bouncer-cache/facts.json`.
Supertypes resolve by bare name within the same language, preferring the same module, so
classes outside the project (`NSObject`, `React.Component`) don't count toward depth. Test
files, DocC catalogs, and files with a generated-code header aren't judged. `refused-bequest`
counts a method whose body is empty or only throws (`throw`, `fatalError`,
`preconditionFailure`, `raise NotImplementedError`) when a project ancestor implements it for
real; a Swift `override` of a class outside the project counts only if it throws or traps.
`parallel-inheritance` strips each subtype's name to a stem (without the parent's name, or the
subtypes' common words) and reports two hierarchies sharing at least `minPairs` stems covering
`minShare` of the smaller one; a deliberate per-language or per-platform family of types
trips it by design, so turn it off where that's the architecture. `main-sequence-distance`
measures Swift targets, Go packages, and TS/JS/Python folders, with abstractness as the share
of protocols, interfaces, and abstract classes and instability as `unstable-dependency`'s.
`data-clump` counts an initializer with its type and same-named functions once, skips numbered
names (`spec1, spec2, spec3`), and skips a clump a type already holds unless `minOccurrences`
functions still pass it loose. `repeated-switch` compares subjects without whitespace, wrapping
parentheses, or a leading `self.`/`this.`, and requires shared case labels.
`single-implementation-interface` skips protocols a test file implements or mentions, Swift
`public` protocols (unless `includePublic`), interfaces that only declare properties, and
`Any…`/`…Protocol` names; Go interfaces are implicit and never count as implemented. Unused
parameters are `unused-parameter`'s. `inconsistent-terminology`'s default groups are
fetch/get/load/retrieve/read, create/make/build, delete/remove/destroy, and update/modify;
functions named only the verb and framework-dictated names (`buildBlock`, `makeIterator`) don't
count.

`liskov-substitution` judges concrete types without project subclasses (not `Abstract…` or
`Base…`); a Swift `throw` counts as a refusal only when the error says unsupported or
unimplemented, and a narrowed precondition is a first statement (`precondition`,
`guard … else { fatalError() }`, `if (…) throw`, `if …: raise`) that tests a parameter, on a
method whose nearest project parent implements it without one. A refusal of a method a project
class implements, or of any Swift `override`, is `refused-bequest`'s, and a conformer that stubs
most of a protocol is `interface-segregation`'s. `inappropriate-intimacy` reads only members on
values whose type is written or constructed, and counts stored fields (not Swift `public` ones)
or `_names` in TS/JS and Python. `dependency-inversion` counts constructions kept in a property,
and exempts injected types (default arguments count), error types, abstractions with no named
methods, and composition roots by name or supertype (`…Factory`, `…Builder`, `…App`).
`alternative-interfaces` compares methods whose every parameter has a written type, so shape
stands in for purpose. `single-override-subclass` covers the subclass half of composition over
inheritance; deep hierarchies are `deep-inheritance`'s.

`unused-dependency` reads manifests as text. For SwiftPM, a `.package` is used if its identity
appears quoted elsewhere in the manifest (plugin packages are skipped), and a
`.product(name:package:)` in a target is reported if none of the target's files import it. For
`package.json` it checks `dependencies` only, exempting `@types/` packages, peer dependencies,
runtime helpers (`tslib`, `@babel/runtime`, `regenerator-runtime`, `core-js`), tools the
`scripts` run, and packages named elsewhere in the manifest; a workspace root's dependencies
count as used by every workspace. For `go.mod` it checks direct requirements. Python isn't
checked, since distribution names differ from import names. `missing-readme` accepts any
`README*` file, and a DocC catalog in a Swift target.

Imports are resolved per language. TypeScript and JavaScript resolve relative specifiers (trying
each TS/JS extension, `index` files, and `.js` written for a `.ts` file); `baseUrl` and `paths`
aliases from each file's nearest `tsconfig.json`, following relative `extends` chains; and the
repo's own workspace packages, found from every `package.json` above a source file. A workspace
package import such as `@acme/ui` or `@acme/ui/button` resolves through `exports`, `source`,
`module`, or `main`, mapping build output like `dist/index.js` back to `src/`, and falling back to
`src/index`. Third-party packages are external. Swift resolves
`import X` to the SwiftPM target in `Sources/X` or `Tests/X`. Python resolves dotted and relative
imports to `.py` files or packages at the root or under `src/`. Go resolves imports under the
`go.mod` module path to package directories.

## Change rules

`bouncer check` runs these over the change being checked, whether or not `project.inCheck` is set.

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `oversized-change` | A staged change too big to review well, reported once at its largest changed file | warning | `maxChangedLines` (400), `maxFiles` (30), `ignore` (none) |
| `complexity-ratchet` | A function already over the complexity or length limit on the base branch that got worse | warning | `base` (see below), `maxComplexity` (`cyclomatic-complexity`'s `max`), `maxLines` (`long-function`'s `maxLines`) |
| `public-api-growth` | Public symbols a change adds (Swift `public`/`open`, TS/JS exports, Go capitalized names); off unless configured | warning | `base` (as `complexity-ratchet`), `ignore` (none) |

`oversized-change` only applies to staged files (not `--files` or `--stdin`). It counts added
plus deleted lines from `git diff --cached`, so a pure rename counts 0, and leaves out lockfiles
(the ones listed under `exclude` in <doc:Configuration>), `*.snap` files, `exclude`, and `ignore`.
`complexity-ratchet` compares each checked file with its version at the merge base of `HEAD` and
`base`, by default the first of `origin/main`, `main`, `origin/master`, and `master` that exists;
with none, it does nothing. Functions are matched by name, and a function is reported only if it
was already over a limit at the base and grew. New, renamed, and unnamed functions, names
declared a different number of times in the two versions, and functions that merely cross a
limit are left to `cyclomatic-complexity` and `long-function`.

`public-api-growth` aligns each checked file's public symbols with its version at the same merge
base, by name in line order, and reports those left over; a new file gets one finding listing
its symbols. Conformance members (`encode`, `hash`, `description`, `debugDescription`, `body`,
`id`) and test files are skipped. Turn it on for library repos that review API growth.

## Commit messages

`bouncer commit-msg` runs these on a commit message, never on source files: the message file a git `commit-msg`
hook is handed, standard input, or every message in a `--range` of commits (see <doc:GettingStarted>). Only
`commit-blank-line` runs until configured, since commit conventions differ between projects; turn on the ones a
project follows, and set their severity to `error` so the hook blocks the commit.

| Rule ID | Checks | Default severity | Parameters |
|---|---|---|---|
| `commit-subject-format` | A subject that doesn't match the project's pattern, such as `^[a-z0-9][a-z0-9_./+-]*: [a-z]` for `area: description`; off unless configured | warning | `pattern` (none), `hint` (none): the format in words, shown instead of the pattern |
| `commit-subject-length` | A subject over a character limit; off unless configured | warning | `maxLength` (72) |
| `commit-subject-period` | A subject ending in a period (an ellipsis is fine); off unless configured | warning | none |
| `commit-imperative-mood` | A description starting with a past-tense, `-ing`, or third-person verb (`added`, `fixing`, `changes`) instead of the imperative (`add`, `fix`, `change`), after any `area:` or `type(scope):` prefix; off unless configured | warning | `allow` (none): words never to flag |
| `commit-blank-line` | A second line that isn't blank, so the subject runs into the body | warning | none |
| `commit-body-wrap` | A body line over a character limit, apart from trailers, lines with a URL, indented or `>`-quoted lines, and single words; off unless configured | warning | `maxLength` (72) |
| `commit-trailers` | Trailers not written `Key: value` or `Key #N`, trailer keys not in `allowed`, and any body line starting with a `forbidden` key, such as `Signed-off-by`; off unless configured | warning | `allowed` (any key), `forbidden` (none) |
| `commit-email` | An email address anywhere in the message, unless it or its domain is in `allow`; off unless configured | warning | `allow` (none): addresses and domains, such as `users.noreply.github.com` |

The message is read the way git cleans it up before committing: comment lines (starting with `core.commentChar`,
`#` by default) and everything below the `# ------------------------ >8 ------------------------` scissors line
are left out, and so are leading and trailing blank lines; line numbers still count them. Merge and revert
commits, whose subjects git writes, skip the subject rules (`commit-subject-format`, `commit-subject-length`,
`commit-subject-period`, and `commit-imperative-mood`). `fixup!`, `squash!`, and `amend!` commits skip every
rule, since a rebase folds them into the commit they name.

The trailers are the body's last paragraph, below a blank line, when every line in it starts with a key: a word
of letters, digits, and hyphens followed by a colon (`Reviewed-by: …`) or by ` #` (`Fixes #123`); an indented line
continues the trailer above it. Keys are compared without regard to case. `commit-imperative-mood` judges only the
description's first word: the `-s`, `-ed`, and `-ing` forms of common commit verbs, irregular past tenses such as
`wrote` and `made`, and any other word ending in `-ed` or `-ing` apart from a few such as `embed`, `speed`, and
`string`. Anything it isn't sure of passes; add a word it misjudges to `allow`.

```json
{
  "rules": {
    "commit-subject-format": {
      "severity": "error",
      "params": { "pattern": "^[a-z0-9][a-z0-9_./+-]*: [a-z]", "hint": "area: short description, lower-case" }
    },
    "commit-subject-length": { "severity": "error", "params": { "maxLength": 72 } },
    "commit-subject-period": { "severity": "error" },
    "commit-imperative-mood": { "severity": "error" },
    "commit-blank-line": { "severity": "error" },
    "commit-body-wrap": { "severity": "error", "params": { "maxLength": 72 } },
    "commit-trailers": { "severity": "error", "params": { "forbidden": ["Signed-off-by"] } },
    "commit-email": { "severity": "error", "params": { "allow": ["users.noreply.github.com"] } }
  }
}
```

## Why each rule matters

Why a finding is worth fixing: the harm each rule guards against, and who pays for it. The HTML report
shows this when you point at a finding, and `explain_rule` prints it first.

| Rule | Why it matters |
|---|---|
| `abbreviation` | Shortened names like `usrMgr` make every reader decode them, and people shorten the same word differently, so searches miss and one concept ends up spelled several ways across the code. |
| `alternative-interfaces` | Two types that do the same job under different method names can't stand in for each other or share callers, so code gets written twice and a fix to one is easily missed in the other. |
| `arrow-code` | Each nested `if` pushes the real work further right and makes the reader hold every condition at once; returning early on the failure cases keeps the main path flat and easy to follow. |
| `boolean-name-prefix` | A boolean named `loaded` or `admin` can be mistaken for a value or an object; `isLoaded` or `isAdmin` reads as a yes-or-no question, so conditions like `if isAdmin` explain themselves. |
| `boolean-parameter` | A call like `save(true, false)` tells the reader nothing about what the flags do, and a flag usually means the function does two jobs that would be clearer as two functions or an enum. |
| `c-command-injection` | `system` and `popen` hand their whole command to a shell, so a file name or argument with a quote, `;`, or `$(…)` in it becomes shell syntax and runs whatever command its author wrote. |
| `c-debug-print` | Debug prints left in C code clutter the program's real output, can leak internal values to users or logs, and show the code was committed in the middle of an investigation. |
| `c-format-string` | `printf` reads its first text as instructions, so a `%s` or `%x` in text that came from outside reads the stack and a `%n` writes to memory, turning a log line into a way to leak secrets or take over the program. |
| `c-cpp-comment` | A C89 compiler rejects line comments, so one slipped into portable C breaks the build on the oldest platform a project supports, and a line comment ending in a backslash silently swallows the next line of code. |
| `c-else-placement` | When every if and else is laid out the same way, readers find the branches at a glance and diffs that touch one branch stay small; a mix of layouts makes each block look subtly different. |
| `c-call-paren-spacing` | Consistent spacing lets a reader, and a plain text search for a name followed by its parenthesis, tell calls from keywords and find every call to a function. |
| `c-explicit-null-comparison` | A style that tests pointers as truth values reads the same everywhere; mixing it with explicit comparisons makes readers stop to check whether the two forms mean something different. |
| `c-assignment-in-condition` | An assignment inside a condition is easily misread as a comparison, and a typo of one equals sign for two compiles silently; assigning first and testing after makes the intent plain. |
| `c-one-statement-per-line` | Two statements on a line hide the second from readers skimming the left edge, and a body on its if line is easy to miss when another statement is added below it without braces. |
| `c-operator-spacing` | Spaces around binary operators make each operand stand out, so precedence mistakes and typos are easier to spot, and the code reads the same whoever wrote it. |
| `c-cast-spacing` | A cast glued to its value reads as one unit, which shows exactly what is converted; a space makes it look like the cast applies to more of the expression than it does. |
| `c-parenthesized-return` | Return is a statement, not a function call, so parentheses around the whole value add noise and make readers look for a grouping that is not there. |
| `c-sizeof-parens` | Writing sizeof with parentheses every time reads the same for types and expressions, and avoids precedence surprises when the operand grows into a longer expression. |
| `c-typedef-struct` | A typedef hides that a name is a struct, so readers cannot tell whether a value is copied whole or what it holds, and it adds a second name for one type to keep in sync. |
| `c-os-ifdef` | Code that tests the operating system or compiler assumes what each platform supports and breaks on the next one; testing a feature macro set by the build checks the real capability. |
| `c-banned-format-specifier` | Some format conversions are unsupported by older C libraries or a project's own formatter, and print garbage or crash there; %n writes to memory and is a common exploit vector. |
| `c-gets-usage` | `gets` can't know how big its buffer is, so any longer line overwrites nearby memory; an attacker who controls the input can crash the program or take over what it runs. |
| `c-unsafe-string-function` | `strcpy`, `strcat` and `sprintf` write until the source ends, not until the buffer is full, so oversized input overflows memory that an attacker can use to crash the program or run their own code. |
| `change-coupling` | Two files that keep changing together without referencing each other hide a dependency: someone editing one won't know to update the other, and the mismatch surfaces later as a bug. |
| `class-cohesion` | When a class's methods share few fields, it's really several classes in one: each change risks the unrelated parts, and the class is harder to name, test and reuse. |
| `cognitive-complexity` | Nested branches, loops and mixed and/or conditions make a reader track many conditions at once, which slows reviews and is where missed cases and off-by-one bugs tend to hide. |
| `command-query-separation` | A method that both changes state and returns a value can't be called just to look at something, so a harmless-looking read has side effects, and calling it twice may not give the same answer. |
| `commented-out-code` | Commented-out code rots: it isn't compiled or tested, readers can't tell whether it still matters, and version control already keeps the old version if anyone needs it back. |
| `commit-blank-line` | Git and the tools around it treat the first line as the title and everything after the first blank line as the body; without that blank line, one-line logs, patches, and web views run the body into the title. |
| `commit-body-wrap` | Git doesn't wrap commit messages, so long lines in the body overflow or wrap raggedly in a terminal, in emailed patches, and in side-by-side views, where the indented log leaves about 72 columns. |
| `commit-email` | Every address in a commit message is published with the history and can't be taken back once pushed, so a reporter's private address ends up harvested by spammers or exposed without their consent. |
| `commit-imperative-mood` | Subjects written as commands read as what applying the commit does, matching the messages git writes itself; mixing in added, fixes, and fixing makes the log uneven and harder to scan. |
| `commit-subject-format` | A shared subject format, such as naming the area first, lets readers scan the log for the part of the project they care about, and lets scripts group changes for release notes. |
| `commit-subject-length` | Long subjects get cut off in one-line logs, web views, and patch emails, so the part that says what the commit does may never be seen; the detail belongs in the body. |
| `commit-subject-period` | A subject is a title, and titles don't end in a period; leaving it off saves a character in a short line and keeps the log consistent. |
| `commit-trailers` | Tools read trailers such as Reviewed-by and Fixes to credit people and close issues, so a misspelled or unexpected key is silently ignored, and a trailer the project doesn't use adds noise or claims it hasn't agreed to. |
| `complexity-ratchet` | A function that was already over the limit got worse in this change; every addition makes it costlier to untangle later, so stopping the growth now is the cheapest time to fix it. |
| `consecutive-blank-lines` | Runs of blank lines waste vertical space, so less code fits on screen at once, and they cause noisy whitespace-only diffs when someone else's editor tidies them up. |
| `cors-credentials-any-origin` | Accepting any origin while also allowing credentials lets any website a logged-in user visits call your API with their cookies and read the answers, exposing their data and their account. |
| `coupling-between-objects` | A class that names many other types can break whenever any of them changes, needs all of them set up to test, and can't be reused without dragging them along. |
| `cpp-debug-print` | Debug prints to `std::cout` or `stderr` left in C++ code clutter the program's real output, can leak internal values into logs, and show the code was committed mid-investigation. |
| `cpp-raw-new-delete` | Pairing `new` and `delete` by hand leaks memory whenever an exception or early return skips the `delete`, and invites double frees; smart pointers release memory automatically. |
| `cpp-using-namespace-std` | `using namespace std` at file scope pulls hundreds of names into scope, so your own names can collide with standard ones and a library update can silently change which function a call picks. |
| `crlf-line-endings` | Windows line endings in a repository others edit with LF make whole files look changed in diffs, break shell scripts with stray carriage returns, and cause merge conflicts that aren't real. |
| `cyclomatic-complexity` | Every branch is another path a reader must trace and a test must cover; functions with many paths are hard to understand fully and tend to carry more bugs than simpler ones. |
| `data-class` | A class that only holds fields leaves its behavior scattered across the code that uses it, so the same logic is rewritten in several places and its rules can't be enforced in one spot. |
| `data-clump` | The same group of parameters passed around together is a missing type: every signature repeats it, values are easily passed in the wrong order, and adding one field means editing them all. |
| `debug-mode-enabled` | Debug mode in production shows stack traces, settings and sometimes an interactive console to anyone who triggers an error, giving an attacker a map of your system or a way to run code on it. |
| `deep-inheritance` | Deep class hierarchies spread one object's behavior across many files, so understanding or changing a class means reading all its ancestors, and a change near the top can break classes far below. |
| `deep-nesting` | Deeply indented lines make readers keep many enclosing blocks in mind and push logic toward the right edge, so the code is slow to read and easy to change in the wrong block. |
| `dependency-inversion` | A type that builds its own services instead of receiving them can't be tested with a fake or reconfigured without editing it, and it ties high-level logic to one concrete implementation. |
| `disabled-tls-verification` | Turning off certificate checks means the program will talk to anyone claiming to be the server, so an attacker on the network can read and change the traffic, including passwords and tokens. |
| `divergent-change` | A file that changes for several unrelated reasons mixes responsibilities, so unrelated features collide in it, conflict in merges, and a fix for one can break another. |
| `duplicate-block` | Copied blocks within one file have to be kept in sync by hand: a bug fixed in one copy stays in the others, and readers waste time checking whether the copies really differ. |
| `duplicate-code` | Code copied between files means every fix has to be found and repeated in each copy; the copies drift apart over time, and the one nobody remembers keeps the bug. |
| `duplicate-import` | Importing the same module twice is noise that makes readers wonder whether the lines differ, and it usually comes from a careless merge that may have left other problems behind. |
| `duplicated-string-literal` | The same string typed in several places has to be changed everywhere at once; one typo or missed copy causes a bug that a single named constant would have prevented. |
| `else-after-return` | When the `if` branch always leaves, the `else` only adds a level of nesting; dropping it keeps the main path at the left margin and makes the early exit obvious to the reader. |
| `empty-catch` | An empty `catch` swallows the error, so failures vanish: the program carries on in a broken state and nobody gets the log line that would explain what went wrong. |
| `explicit-any` | `any` switches off type checking for that value and everything it flows into, so typos and wrong shapes reach runtime instead of being caught by the compiler, and editors lose autocomplete. |
| `fail-open` | When a security check fails and its handler lets the request through anyway, an attacker who can make the check error, for example with malformed input, gets in without valid credentials. |
| `feature-envy` | A method that mostly works with another object's data lives in the wrong place: that object's rules leak out, and changing its fields breaks code in a class that shouldn't care. |
| `file-length` | Very long files mix many concerns, take longer to navigate and review, and attract merge conflicts because many people edit them at once; splitting by responsibility keeps each part findable. |
| `file-name-mismatch` | When a file's name doesn't match the type inside it, people looking for the type by file name can't find it, and the mismatch often means the file was renamed or repurposed halfway. |
| `fire-and-forget-task` | A `Task` started and never kept can't be cancelled, so it keeps running after its screen or owner is gone, can update state late or race with newer work, and its errors are lost. |
| `forbidden-import` | The team decided this module shouldn't be used here, for layering, licensing or a replacement library; importing it anyway erodes that boundary one file at a time until it can't be enforced. |
| `banned-function` | A project that wraps or forbids a function, such as an unbounded string call or a raw allocator it routes through its own, has decided every call should go elsewhere; each direct call bypasses that decision and its checks. |
| `force-cast` | `as!` crashes at runtime whenever the value isn't the expected type, turning an unexpected server response or a refactor elsewhere into a crash in users' hands instead of a handled case. |
| `force-try` | `try!` turns any thrown error into a crash, so a missing file, bad input or network hiccup takes the whole app down instead of being reported and handled. |
| `force-unwrap` | `x!` crashes whenever the value is `nil`, and the reason it supposedly can't be is rarely written down, so a later change or unexpected input becomes a crash in users' hands. |
| `generic-error-message` | A message like "Something went wrong" tells neither the user nor the developer reading the logs what failed or what to do, so every report of it starts a slow investigation from scratch. |
| `global-mutable-state` | A global variable can be changed from anywhere, so a bug in one place shows up somewhere unrelated, tests leak state into each other, and concurrent code can race on it. |
| `go-debug-print` | `fmt.Println` left in Go code writes unstructured output that bypasses log levels and destinations, cluttering production output and possibly exposing internal values. |
| `go-discarded-return-value` | Assigning a call's result to `_` often throws away an `error`, so a failed write, close or parse goes unnoticed and the program carries on with bad or missing data. |
| `go-panic-usage` | A `panic` crashes the whole program unless something recovers it, so one bad request or input can take down a server; returning an `error` lets callers decide how to handle it. |
| `go-shell-injection` | Handing a command to `sh -c` lets shell syntax inside any inserted value run as commands, so an attacker who controls that value can run whatever they like on the machine. |
| `go-unmanaged-goroutine` | A goroutine with no context, WaitGroup or channel can't be stopped or waited for, so it can leak, outlive the request that started it, or be cut off mid-work at shutdown. |
| `go-unwrapped-error` | Returning `err` as is loses where it happened, so the final log says only "file not found" with no hint of which call or file; wrapping it with context makes failures traceable. |
| `god-class` | A class with too many members and dependencies becomes the place everything goes, so nearly every change touches it, it's hard to test, and unrelated features break each other. |
| `groovy-command-execution` | A command built into a string is split by `execute()` or run by a shell, so a value with spaces or shell syntax in it changes which program runs and with what, letting whoever controls it run their own commands. |
| `groovy-debug-print` | `println` left in Groovy code writes unstructured output that bypasses logging levels and appenders, cluttering production output and possibly exposing internal values. |
| `groovy-eval` | `Eval`, `GroovyShell` and `GroovyClassLoader` compile a string into code with the application's full permissions, so if any part of it comes from outside, an attacker can run their own code. |
| `halstead-complexity` | A function packed with many distinct operators and operands holds a lot of detail in little space, so it's dense to read, slow to review and easy to misunderstand when changing it. |
| `hardcoded-ip` | A literal IP address ties the code to one network layout, breaks when servers move, and shows internal infrastructure to anyone who reads the code; it belongs in configuration. |
| `hardcoded-iv` | A fixed IV, nonce or salt makes encryption predictable: identical inputs give identical output, and with some modes a reused nonce lets an attacker recover the plaintext or forge messages. |
| `high-coupling` | A file with many imports depends on many parts of the system, so changes elsewhere break it often, and understanding or testing it means understanding all of them first. |
| `high-fan-out` | A module that depends on many others breaks whenever any of them changes and is hard to test in isolation; it's often doing several jobs that would be clearer apart. |
| `hotspot` | Complex code that also changes often is where bugs and slow reviews concentrate; simplifying these few files pays off far more than cleaning up complex code that nobody touches. |
| `hub-module` | When much of the project depends on one module, any change to it can break many callers and forces wide rebuilds and reviews, so it becomes the riskiest and slowest code to change. |
| `hungarian-notation` | Type prefixes like `strName` repeat what the type system already knows and go stale when the type changes, leaving names that actively mislead the reader. |
| `implicitly-unwrapped-optional` | A `T!` value crashes when read while `nil`, with no `!` at the use site to warn the reader, so the danger hides in a declaration far from where the crash happens. |
| `import-cycle` | Modules that import each other can't be understood, tested or reused separately, their initialization order becomes fragile, and the cycle tends to grow until the project is one knot. |
| `inappropriate-intimacy` | Two types that read each other's fields are tangled together, so neither can change its internals without breaking the other, and the boundary between them stops meaning anything. |
| `incomplete-documentation` | A doc comment that skips a parameter, return value or thrown error leaves callers guessing at exactly the part they need, and suggests the rest of the comment may be out of date too. |
| `inconsistent-indent` | A block indented by a different width than the rest of the file makes nesting harder to judge at a glance, and the mixed styles invite reformatting churn in later diffs. |
| `inconsistent-terminology` | Using `fetch`, `get` and `load` for the same idea makes readers wonder whether they differ, and makes the right function harder to find by search or autocomplete. |
| `insecure-cookie` | A cookie without `Secure` can travel over plain HTTP and be read on the network, and without `HttpOnly` any injected script can steal it; either way an attacker can take over the user's session. |
| `insecure-http-url` | Plain `http://` traffic can be read and changed by anyone on the network path, so an attacker on shared Wi-Fi can steal what's sent or swap in a malicious response. |
| `insecure-random` | `Math.random`, Python's `random` and Go's `math/rand` are predictable, so an attacker who sees a few outputs can guess the next token, ID or reset link and take over accounts. |
| `interface-segregation` | When implementers stub out most of an interface, it's too broad: each one must carry methods it can't support, and callers can't tell which methods actually work. |
| `java-command-execution` | A command built into a string is split by `Runtime.exec` or run by a shell, so a value with spaces or shell syntax in it changes which program runs and with what, letting whoever controls it run their own commands. |
| `java-generic-exception-catch` | Catching `Exception` or `Throwable` also catches bugs you never planned for, such as null pointers or out-of-memory errors, and hides them behind handling meant for something else. |
| `java-print-stack-trace` | `printStackTrace` writes straight to stderr, bypassing your logger's levels, format and destinations, so the trace is often lost in production or shown where users can see it. |
| `java-system-out` | `System.out` printing bypasses the logging framework, so the output can't be filtered, routed or turned off in production, and debug text ends up where nobody monitors it. |
| `java-xxe` | Java's XML parsers resolve DTDs and external entities by default, so a document can make the parser read local files, reach internal hosts, or exhaust memory, unless the factory turns those features off. |
| `jenkins-sh-interpolation` | Groovy fills a double-quoted script in before the shell sees it, so a build parameter's quotes and semicolons become shell syntax, and a credential lands in the process list and build log instead of staying masked in the environment. |
| `js-console-log` | A leftover `console.log` clutters browser and server output and can show internal data to anyone who opens dev tools, and a leftover `debugger` pauses the page whenever tools are open. |
| `js-eval` | `eval` and `new Function` run a string as code, so if any part of it comes from user input, an attacker can run their own JavaScript with your page's or server's privileges. |
| `js-loose-equality` | `==` converts types before comparing, so `0 == ""` and `null == undefined` are both true; surprising matches like these let wrong values slip through checks that `===` would catch. |
| `js-raw-html` | Writing untrusted text through `innerHTML` or `dangerouslySetInnerHTML` lets an attacker inject script that runs as your users, stealing their sessions or acting for them (cross-site scripting). |
| `js-shell-injection` | Building a shell command with `${…}` lets shell characters in that value run as extra commands, so an attacker who controls it can run anything on the machine. |
| `js-var` | `var` is function-scoped and hoisted, so a variable leaks out of its block and can be read before it's set; `let` and `const` catch those mistakes and show whether it changes. |
| `jwt-verification-disabled` | Skipping a JWT's signature or expiry check, or allowing the `none` algorithm, means anyone can forge or replay a token and be accepted as any user, an admin included. |
| `lack-of-cohesion` | A class whose methods split into groups that share no data is several classes in one; a change to one group risks the others, and the class is harder to name, test and reuse. |
| `large-type` | A very long type collects too many responsibilities, takes a long time to read, and attracts merge conflicts because many unrelated changes land in the same place. |
| `law-of-demeter` | Reaching through `a.b.c.d` ties your code to the inner structure of objects several steps away, so a change deep inside any of them breaks code that shouldn't know it exists. |
| `layer-violation` | When a lower layer imports a higher one, such as domain code importing UI, core logic starts depending on details it should not know about and can no longer be tested or reused alone. |
| `lazy-class` | A class that does almost nothing adds a name, a file and a layer of indirection readers have to step through without earning its keep; folding it into its caller simplifies the code. |
| `liskov-substitution` | When a subtype refuses an inherited operation or demands more of its inputs, code written against the parent breaks when handed that subtype, which defeats the point of the abstraction. |
| `logged-secret` | Logs are copied to files, dashboards and outside services and kept for a long time, so a password or token written there can be read by many people and reused by an attacker. |
| `long-boolean-expression` | A condition with many and/or parts is hard to read correctly and easy to get wrong in precedence or negation; naming the parts as variables makes the intent checkable. |
| `long-closure` | A long anonymous closure hides a real unit of work without a name, makes the surrounding call hard to follow, and can't be tested on its own; a named function fixes all three. |
| `long-function` | Long functions do several jobs at once, so readers must hold more in their head, tests can't target one behavior, and a change to one part risks breaking another. |
| `long-identifier` | Very long names wrap lines and bury the word that matters, making code harder to scan; they often try to carry context the surrounding type or function should provide. |
| `long-lines` | Long lines force horizontal scrolling and wrap badly in side-by-side diffs and review tools, so reviewers skim past changes at the end of the line. |
| `long-message-chain` | A chain like `a.b().c().d()` depends on the shape of every object along the way, so a change at any step breaks the caller, and a failure in the middle is hard to pin down. |
| `long-parameter-list` | Many parameters make calls hard to read and easy to get wrong, since arguments of the same type can be swapped without any error; they often signal a missing type or a function doing too much. |
| `magic-number` | A bare number like `86400` hides what it means and has to be updated everywhere it appears; a named constant explains itself and changes in one place. |
| `main-sequence-distance` | A module that's concrete yet depended on by many is painful to change, while one that's abstract yet unused is indirection nobody needs; both make the architecture harder to evolve. |
| `maintainability-index` | A low index combines size, branching and dense code into one warning sign: the function is likely hard to understand and costly to change without breaking something. |
| `many-subclasses` | A class with many direct subclasses makes every change to it ripple into all of them, and often means variation that could be data has been modeled as a type for each case. |
| `middle-man` | A type whose methods only pass calls on to another object adds a layer readers must step through for no benefit; callers could use the real object directly. |
| `missing-documentation` | Without a doc comment, callers have to read the implementation to learn what a declaration does, what it expects and how it fails, and editors have nothing to show on hover. |
| `missing-file-header` | Where a project requires a license or ownership header, a file without one leaves its terms unclear to anyone who copies or audits it, and tools that rely on the header skip it. |
| `missing-final-newline` | Without a final newline, the next edit to the last line shows up as two changed lines, `cat` and other tools glue the next output onto it, and some parsers mishandle the last line. |
| `missing-lockfile` | Without a lockfile, each install can resolve different dependency versions, so builds aren't reproducible and a broken or compromised new release can slip into the project with no code change. |
| `missing-readme` | A package without a README gives newcomers no starting point, so they can't tell what it does, how to use it or who owns it without reading the code. |
| `missing-test-file` | A source file with no matching test file is likely untested, so regressions in it go unnoticed until users find them, and refactoring it is a gamble. |
| `mixed-indentation` | Tabs and spaces render at different widths in different editors, so code aligned for one person looks broken to another, and in Python mixing them can be a hard error. |
| `naming-convention` | Names that break the language's conventions make code look foreign and slow to read, since a name's case usually tells the reader what it is, such as a type versus a variable. |
| `negated-boolean-name` | Names like `isNotReady` lead to double negatives such as `!isNotReady`, which readers easily misread; a positive name like `isReady` keeps every condition simple. |
| `nested-ternary` | A ternary inside another packs several branches into one expression that's hard to read and easy to get wrong; an `if` or `switch` makes each case visible. |
| `nesting-depth` | Each nested `if`, loop or `switch` adds a condition the reader must keep in mind; deep nesting makes it hard to tell which conditions apply to a line, and bugs hide there. |
| `non-null-assertion` | `x!` tells TypeScript to trust that a value isn't `null` or `undefined` without checking, so when it is, the code fails at runtime far from the real cause. |
| `nosql-injection` | Passing request data straight into a MongoDB query lets an attacker send an operator like `$ne` instead of a value, slipping past a login check or reading other users' records. |
| `npath-complexity` | The function has so many distinct paths through it that no test suite can cover them, so some combinations of conditions will run for the first time in front of users. |
| `null-collection-return` | Returning `nil` or `null` instead of an empty collection makes every caller check before looping, and the caller that forgets crashes; an empty collection needs no special case. |
| `objc-debug-log` | `NSLog` writes to the system log even in release builds, slowing the app and exposing whatever it prints to anyone who can read the device's logs. |
| `objc-shell-injection` | Building a shell command with `stringWithFormat:` lets shell characters in the inserted value run as extra commands, so an attacker who controls it can run anything with your app's rights. |
| `open-redirect` | Redirecting to a URL taken from the request lets an attacker craft a link on your trusted domain that lands users on a phishing site, making the scam look legitimate. |
| `oversized-change` | A very large change is hard to review properly, so reviewers skim and bugs slip through; it's also harder to revert and more likely to conflict with everyone else's work. |
| `oversized-test` | A test that's very long or checks many things fails for many reasons, so a red result doesn't say what broke, and it's hard to see which behavior it protects. |
| `parallel-inheritance` | When every new subclass in one hierarchy needs a matching subclass in another, each feature has to be added in two places, and forgetting one leaves the pair inconsistent. |
| `path-traversal` | Using request input in a file path lets an attacker send `../` to read or overwrite files outside the intended folder, such as configuration or keys, or with PHP `include`, run code they choose. |
| `permissive-cors` | Allowing every origin lets any website call your API from a visitor's browser and read the answers, exposing data meant only for your own front end, especially on internal networks. |
| `php-debug-output` | `var_dump`, `print_r` or `dd` left in PHP code prints internal data straight into the page, breaking the response and showing attackers how the application works inside. |
| `php-error-suppression` | The `@` operator hides errors and warnings completely, so a failed file read or database call carries on silently and the bug surfaces later with no log to explain it. |
| `php-eval` | `eval` and `create_function` run a string as PHP code, so if any part of it comes from user input, an attacker can run their own code on your server. |
| `php-extract` | `extract` on request data turns every request parameter into a local variable, so an attacker can overwrite variables like `$isAdmin` or a file path just by adding a parameter. |
| `php-loose-comparison` | PHP's `==` converts types, so two different hashes that both look like `0e…` numbers compare equal, letting an attacker pass a token or password check without the right value. |
| `php-shell-injection` | Passing a variable into `exec`, `system` or backticks lets shell characters in it run as extra commands, so an attacker who controls the value can run anything on the server. |
| `php-weak-password-hash` | MD5 and SHA-1 are so fast that a stolen password table can be cracked by trying billions of guesses a second; `password_hash` uses a slow, salted algorithm made for this. |
| `pipe-to-shell` | Piping a download straight into a shell runs whatever the server sends, unseen; if the site, its CDN or the connection is compromised, the attacker's script runs with your privileges. |
| `powershell-command-injection` | A command line built by pasting values into a string is parsed again by the shell that runs it, so a value holding a quote, `;`, or `$( )` ends the intended command and starts one of the attacker's. |
| `powershell-debug-leftover` | Leftover tracing, breakpoints or debug output in a PowerShell script stall unattended runs, flood logs, and can print variables, secrets included, that were only meant for debugging. |
| `powershell-invoke-expression` | `Invoke-Expression` runs a string as code, so if any part of it comes from input, a file or a download, an attacker can run their own commands with the script's rights. |
| `powershell-plaintext-password` | Converting a password with `-AsPlainText` usually means it sits in the script, a variable or the history in readable form, where anyone with access to the file or session can take it. |
| `primitive-obsession` | Plain strings and numbers for IDs, money or dates let values with different meanings be mixed up with no compiler error, such as a user ID passed where an order ID belongs. |
| `public-api-growth` | Every public symbol is a promise to callers that's hard to take back without a breaking release; reviewing growth keeps internal details from becoming API by accident. |
| `python-bare-except` | A bare `except:` catches everything, including `KeyboardInterrupt` and `SystemExit`, so real bugs get swallowed and the program can't even be stopped cleanly. |
| `python-debug-print` | `print` left in code writes unstructured output that bypasses logging levels and handlers, cluttering production output and possibly exposing internal values. |
| `python-eval-exec` | `eval` and `exec` run a string as Python code, so if any part of it comes from user input, an attacker can run their own code with your program's privileges. |
| `python-mutable-default-arg` | A `[]` or `{}` default is created once and shared by every call, so items added in one call show up in the next, causing bugs that look random. |
| `python-shell-injection` | `shell=True` and `os.system` pass the command through a shell, so shell characters in any inserted value run as extra commands that an attacker who controls the value can choose. |
| `python-unsafe-deserialization` | `pickle` and unsafe YAML loading can build any object and run code while loading, so an attacker who controls the data can run their own code on your machine. |
| `recursion-without-base-case` | A function that always calls itself has no way to stop, so it recurses until the stack overflows and the program crashes the first time it's called. |
| `redundant-comment` | A comment that repeats the code costs reading time without adding information, and it goes stale when the code changes, leaving a comment that contradicts it. |
| `refused-bequest` | A subclass that overrides inherited methods only to throw or do nothing doesn't really share its parent's behavior, so code expecting the parent fails when handed the subclass. |
| `repeated-switch` | The same `switch` in several files means adding a case requires finding and editing every copy; missing one causes inconsistent behavior that's easy to overlook. |
| `resource-leak` | A file or stream that's never closed holds an operating-system handle until the process ends; under load the program runs out of handles, and buffered writes may never reach the disk. |
| `response-for-class` | A class whose methods call many other methods has a large surface of behavior to understand and test, and a change in any of those callees can break it. |
| `rust-debug-print` | `dbg!` anywhere, or a stray `println!` in library code, writes to the terminal of whoever runs it, cluttering their output and bypassing their logging setup. |
| `rust-panic` | `panic!` in library code crashes the caller's program instead of letting it handle the problem; returning a `Result` lets the caller decide what a failure means. |
| `rust-shell-injection` | Running a shell with `-c` and a command built by `format!` lets shell characters in the inserted value run as extra commands, so an attacker who controls it can run anything. |
| `rust-todo-macro` | `todo!()` and `unimplemented!()` compile fine but panic when reached, so unfinished code can ship and crash at runtime, in tests or in production. |
| `rust-unsafe-without-safety-comment` | An `unsafe` block skips the compiler's memory-safety checks; without a `SAFETY:` comment, reviewers can't verify why it's sound, and later edits can break its hidden assumptions. |
| `rust-unwrap` | `.unwrap()` and `.expect()` panic when the value is `None` or an error, so unexpected input crashes the program instead of being handled or reported. |
| `secret-looking-pattern` | A secret committed to source is visible to everyone with repository access and stays in history forever; an attacker who finds it can use the key until it's rotated. |
| `shared-mutable-state` | State changed from several threads or async tasks without a lock can be read half-updated or overwritten, causing intermittent bugs that are very hard to reproduce. |
| `shell-debug-trace` | `set -x` prints every command with its variables expanded, so secrets and tokens land in CI logs and terminals, and the trace buries the messages that matter. |
| `shell-eval-usage` | `eval` re-parses its arguments as shell code, so any variable inside it that holds outside input, such as a filename or argument, becomes commands an attacker can choose. |
| `shell-unchecked-cd` | A `cd` that fails leaves the script in the folder it was in, so the commands after it, such as `rm -rf *` or a build, run against the wrong files. |
| `shell-unquoted-variable` | An unquoted `$var` is split on spaces and expanded as a wildcard, so a filename with a space or `*` becomes several arguments, and a command like `rm $dir/*` can delete the wrong files. |
| `short-crypto-key` | RSA or DSA keys under 2048 bits and curves of 192 bits or fewer are within reach of today's computing power, letting an attacker decrypt data or forge signatures. |
| `short-identifier` | One-letter names force readers to work out what each variable holds from the surrounding code, which slows reading and makes mix-ups easy. |
| `shotgun-surgery` | When a typical change to one file also needs edits across many others, every feature costs more, and forgetting one of the scattered edits causes a bug. |
| `single-author-file` | A file only one person has worked on depends on that person's memory; if they leave or are away, nobody else can safely change or review it. |
| `single-implementation-interface` | An interface with one implementation and no test fake adds a layer readers must jump through, and a second place to edit for every change, without providing any flexibility yet. |
| `single-override-subclass` | A subclass that only overrides one method uses inheritance where a parameter or closure would do, tying it to every detail of its parent class. |
| `skipped-test` | A skipped test silently stops protecting its feature, and skips tend to stay forever; a focused `.only` or `fit` is worse, skipping every other test while CI stays green. |
| `sql-broad-grant` | Granting every privilege, or granting to every role, hands accounts far more than they need, so one leaked password or injected query can read, change, or drop data well beyond its job. |
| `sql-missing-where` | An `UPDATE` or `DELETE` without a `WHERE` changes or removes every row in the table; that's almost never intended, and once it runs against production only a backup can undo it. |
| `sql-nested-subquery` | Subqueries nested several levels deep have to be read inside out, which hides what the query returns and makes a wrong join or filter easy to miss; named steps read top to bottom. |
| `sql-select-star` | `SELECT *` fetches columns you don't need and silently changes what code receives when columns are added, removed or reordered, breaking callers that rely on position or shape. |
| `sql-string-building` | Gluing values into SQL text lets an attacker who controls the input run their own SQL, reading or deleting data; parameterized queries keep the data apart from the command. |
| `ssrf` | Letting request input choose where the server sends a request means an attacker can make your server call internal services or cloud metadata endpoints that only it can reach. |
| `stale-documentation` | A doc comment describing a parameter that no longer exists misleads every reader and shows the docs weren't updated with the code, so the rest of it can't be trusted either. |
| `swift-debug-print` | `print`, `dump` and `NSLog` left in Swift code run in release builds, slowing the app, cluttering logs, and exposing whatever they print to anyone reading the device logs. |
| `swift-discarded-try` | A `try?` whose result is thrown away silently drops the error, so a failed save or network call looks like success and nobody learns it happened. |
| `swift-fatal-error` | `fatalError` crashes the app, so any input or state you didn't expect ends the program for users instead of being reported or recovered from. |
| `swift-main-sync` | `DispatchQueue.main.sync` called on the main thread waits on itself forever and freezes the app; from a background thread it can deadlock with work the main thread is waiting on. |
| `swift-precondition` | A failed `precondition` crashes the app in release builds too, so a check that could have reported a bad argument instead ends the program for the user. |
| `swift-semaphore-wait` | Blocking on a semaphore stalls its thread: on the main thread it freezes the UI, and inside Swift concurrency it can starve the shared thread pool and deadlock. |
| `swift-shell-injection` | Running a shell with `-c` and an interpolated command lets shell characters in the inserted value run as extra commands, so an attacker who controls it can run anything. |
| `swift-unchecked-sendable` | `@unchecked Sendable` and `nonisolated(unsafe)` turn off the compiler's data-race checks, so if the type isn't really thread-safe, races go unnoticed until they corrupt data in production. |
| `switch-on-type-smell` | A `switch` with many branches on a kind or type must be updated every time a case is added, and such switches tend to be copied around; polymorphism keeps each case in one place. |
| `tell-dont-ask` | Checking another object's state and then changing it from outside spreads that object's rules across its callers, where they can be applied inconsistently or skipped. |
| `template-injection` | Compiling a template from request input lets an attacker write template code, which in many engines can read server data or run commands on the server. |
| `temporary-field` | A field that's only set and used within one method makes the object's state confusing, since it's empty the rest of the time; it belongs in a local variable or parameter. |
| `test-network-call` | A test that calls a real network service fails when that service is slow, down or changed, and may send real requests; mocking the call makes it fast and repeatable. |
| `test-real-clock` | A test that reads the real clock behaves differently at different times, so it can fail at midnight, at month end or in another time zone with no code change. |
| `test-sleep` | Sleeping in a test makes the suite slow, and the delay is a guess: too short and it fails at random on a busy machine, too long and every run wastes the time. |
| `test-without-assertions` | A test that never asserts passes as long as nothing throws, so it gives false confidence and keeps passing even after the behavior it's named for breaks. |
| `ticket-reference` | A ticket ID says where a decision was discussed, not what the code needs: the reason is lost when the tracker moves or the ticket is closed, and in shared or open source code it exposes an internal system. The commit message is the place to link the ticket. |
| `timing-unsafe-comparison` | Comparing secrets with `==` stops at the first wrong character, so an attacker who measures response times can guess a token or signature one character at a time. |
| `todo-density` | Many TODO and FIXME markers in one file show known problems piling up; they make it hard to tell which are urgent and signal code nobody has had time to finish. |
| `too-many-fields` | A class with many fields usually holds several concepts at once, which makes its state hard to keep consistent and the class hard to construct in tests. |
| `too-many-generic-parameters` | Many generic parameters make a signature hard to read and its compiler errors hard to decode, and every caller has to understand how all of them relate. |
| `too-many-locals` | Many local variables mean the reader must track a lot of state at once, and usually signal a function doing several steps that would read better as separate functions. |
| `too-many-loop-jumps` | Many `break` and `continue` statements make it hard to see when a loop runs, skips or stops, so changing the loop safely means tracing every exit. |
| `too-many-methods` | A class with many methods usually has several responsibilities, so it's hard to learn, unrelated changes collide in it, and its tests grow large. |
| `too-many-returns` | Many exit points make it hard to see what a function returns in each case, and easy to skip cleanup or logging on one path when the function changes. |
| `too-many-types` | Many types in one file make each hard to find by name and turn the file into a merge-conflict magnet; one main type per file keeps navigation simple. |
| `trailing-whitespace` | Trailing spaces are invisible but show up as changes when an editor strips them, adding noise to reviews and causing needless merge conflicts. |
| `ts-double-cast` | `as unknown as T` forces TypeScript to accept any value as any type, so a real type mismatch compiles cleanly and then fails at runtime, often far from the cast that hid it. |
| `ts-ignore-without-reason` | Silencing a type error without a reason hides it from everyone else, and later readers can't tell whether the comment is safe to remove or masks a real bug. |
| `ts-prefer-union-type` | A string-literal union does this enum's job with no runtime object, accepts plain strings such as JSON values, and narrows cleanly, so the `enum` adds code and indirection for nothing. |
| `type-check-chain` | Repeated `instanceof` or `is` checks spread type-specific behavior across callers, so adding a new type means finding every chain; polymorphism keeps it in one place. |
| `type-in-name` | A name like `userList` repeats the type and turns wrong when the type changes to a set, while saying nothing about which users it holds or what they're for. |
| `unlogged-security-failure` | When a failed login or signature check is handled without logging, attacks such as password guessing leave no trace, so nobody notices them or can investigate later. |
| `unpinned-ci-action` | An Action referenced by tag or branch can be changed by its owner, or by an attacker who takes over its repository, and your workflow will run the new code with access to your secrets. |
| `unpinned-dependency` | A dependency without a reproducible version can change under you on the next install, pulling in breaking changes or a compromised release without any change to your code. |
| `unreachable-code` | Code after a `return`, `throw` or `break` never runs, so it misleads readers into thinking it does, and it often points to a mistake in the control flow above it. |
| `unsafe-deserialization` | Deserializing untrusted data with a format that can build any object lets an attacker craft input that runs code or rewrites program state while it's being loaded. |
| `unsorted-imports` | Unsorted imports make it harder to see at a glance what a file uses and cause merge conflicts when two people add imports at the same spot. |
| `unstable-dependency` | When stable code that many modules rely on imports volatile code, every change to the volatile part ripples into all of them, so the stable part stops being stable. |
| `unused-dependency` | A dependency nothing imports is still installed, built and shipped, slowing builds and widening the attack surface, and its security alerts waste reviewers' time. |
| `unused-export` | An export nobody imports is dead code that still has to be read, maintained and kept compiling, and it hides which parts of the module are its real API. |
| `unused-import` | An unused import suggests the file depends on a module it doesn't, can slow builds or load code at runtime for nothing, and is usually a leftover from removed code. |
| `unused-parameter` | A parameter the function ignores misleads callers into thinking it matters and makes them compute it for nothing; it often means the function lost a behavior it used to have. |
| `unused-private-symbol` | A private declaration nothing uses is dead code: readers spend time understanding it, it must keep compiling, and nobody notices when it's wrong. |
| `unused-public-symbol` | A public declaration no other module uses enlarges the API you have to keep stable; making it internal leaves you free to change it later. |
| `weak-crypto` | MD5 and SHA-1 collisions can be forged, DES can be brute-forced, and ECB mode reveals patterns in the data, so attackers can fake hashes or learn what encrypted data says. |
| `weighted-methods` | A class whose methods add up to a lot of branching logic is hard to understand and test as a whole, and is often doing the work of several classes. |
| `xml-external-entities` | An XML parser that resolves external entities lets an attacker's crafted document read files on your server, make it call internal URLs, or exhaust its memory. |

## Coverage

A below-threshold coverage result becomes a finding with rule ID `coverage-threshold`, so it
respects the same baseline and severity-threshold rules as everything else. See
<doc:Configuration> for how to configure the report path and threshold.
