# NSYN: the generic layer-1 syntax format (WG-6475)

Layer 1 of docs/VISION.md ("Three layers of representation") holds every source file as a lossless syntax
tree. `NSYN` is the one encoding for every grammar. It generalises and replaces the Rust-only RSYN format
of WG-6418, whose exporter and decoder were removed after the Rust migration (2026-12-07).

The exporter is `plugins/syntax/exporter` (`nsyn-export`, Rust). Each grammar is a `Plugin` entry in
`PLUGINS` (`src/main.rs`): its name, its languages and file extensions (the claim rule), its parser
function and its version. External grammar pins use `=` versions and are locked in `exporter/Cargo.lock`. The
grammars are read from the local cargo cache, so the exporter runs offline. The download and checksum
record of the grammars is `plugins/syntax/grammars.json` (WG-6540).

| plugin | languages | extensions | pin |
|---|---|---|---|
| `rust` | rust | rs | tree-sitter-rust 0.24.2 |
| `javascript` | javascript | js mjs cjs jsx | tree-sitter-javascript 0.25.0 |
| `typescript` | typescript | ts mts cts | tree-sitter-typescript 0.23.2, LANGUAGE_TYPESCRIPT |
| `tsx` | tsx | tsx | tree-sitter-typescript 0.23.2, LANGUAGE_TSX |
| `csharp` | c# | cs | tree-sitter-c-sharp 0.23.5 |
| `python` | python | py | tree-sitter-python 0.25.0 |
| `go` | go | go | tree-sitter-go 0.25.0 |
| `html` | html | html htm | tree-sitter-html 0.23.2 |
| `css` | css | css | tree-sitter-css 0.25.0 |
| `json` | json | json jsonc | tree-sitter-json 0.24.8 |
| `yaml` | yaml | yaml yml | tree-sitter-yaml 0.7.1 |
| `toml` | toml | toml | tree-sitter-toml-ng 0.7.0 |
| `markdown` | markdown | md markdown | tree-sitter-md 0.3.2 (block grammar) |
| `sql` | sql | sql | tree-sitter-sequel 0.3.13 |
| `bash` | shell | sh bash | tree-sitter-bash 0.25.1 |
| `c` | C | c h inc | tree-sitter-c 0.24.2 |
| `xml` | XML | xml svg csproj vbproj fsproj props targets config slnx nuspec resx | tree-sitter-xml 0.7.0 (LANGUAGE_XML) |
| `java` | Java | java | tree-sitter-java 0.23.5 |
| `powershell` | PowerShell | ps1 psm1 | tree-sitter-powershell 0.26.6 |
| `gfm-table` | GFM table | regions only | pulldown-cmark 0.12.2 + pipe cells 1 |
| `command-lines` | command lines | script batch trace transcript | command-lines 2 |
| `operator-terms` | Prolog operator clauses | noema and regions | operator-terms 2 |
| `utf8-lines` | Unicode text | regions only | utf8-lines 1 |

The external grammars use tree-sitter 0.25.2. Native region parsers in `exporter/src/embedded.rs` use ABI 1
and publish their kind tables through the same `kinds` command. Operator terms implement the fixed operator
table of [mechanical forms §2](../../projects/eidovra/spec/traceability/mechanical-forms.md). The tree records
associativity, calls, lists, quotes, module-relative atoms (`$name`, `$'name'`), terminators and layout.
It makes no claim about type checking, evidence
or the outcome of tests. UTF-8 text regions record individual lines and their line endings.

## Datalog query programs

The `.dl` reader stores native query terms, arithmetic, predicates, literal order, aggregate scopes,
sorting and limits as typed Noema values. The writer reconstitutes the evaluator input first, then
interleaves its token spellings with whitespace and comments. Both the native parser's program and
the source bytes must agree on readback. The checked fragment uses canonical literal spellings, rules
before queries, parenthesized aggregate bodies and implicit ascending order. The native prelude, base
relation reservations, variable safety and stratification checks apply. The `datalog.program` query
returns the checked rules, dependencies, strata and questions by source digest. Ingestion supplies
no database and does not run a query. The recovered program accepts the same base relations as
`Noema.Query.Datalog.evaluate`.

## Parser archives and grammar metadata

Repository ingestion interprets a flat, zero-based `.nsyn` archive as a parser result. The Lean reader
decodes the ordered tree into `syn.File`, reconstructs its source and requests a fresh export with the same
pinned grammar. The canonical encoding, emitted byte stream and diagnostic counts must all agree. Recovered
trees retain ERROR and MISSING nodes. Their archived data can be verified even when the source language
reader rejects the source. A successful archive check says nothing about running the source program.
Unregistered pins, unknown embedded languages and archives requiring separate region objects are refused.

Each line of a `.describe` file is a complete registered grammar manifest. Its languages, extension lists,
ABI and kind count have to agree with both the registered language table and the exporter. A `.kinds`
file must match exactly one exported grammar table. Each row stores a consecutive integer code, named flag
and symbol name. The writer reconstructs both formats from typed values and checks model readback.
`syntax.archive` takes `sha256` and returns the manifest list, kind rows, or tree summary with the source
digest and zero-based diagnostic node indices and byte ranges.

## C preprocessing tokens

For a C file with an ERROR or MISSING node, the repository reader can check a
different grammar, the sequence of physical C preprocessing tokens. On Windows
it checks the Lean toolchain's Clang 23.1.1 executable and four DLLs against
their content pins in `NoemaDist.ClangSyntax`. The worker runs only the raw
lexer in a private directory. It never follows includes, expands macros,
reads project compiler flags or runs the target.

`clang-c-raw` is an NSYN v1 root with ordered terminals. Its stored vocabulary
assigns codes in first-occurrence order. Each terminal retains the physical
spelling, including line splices, comments and whitespace. The reader checks
byte locations and escaped spellings, reconstructs the input and compares a
second lexical pass. It refuses unknown non-whitespace tokens, unsupported
spellings, input over 16 MiB or more than four million tokens. The receipt
keeps the original C parse error and claims lexical syntax only. A successful
token sequence cannot establish valid C declarations or executable meaning.

## Command lines

The `command-lines 2` grammar reads UTF-8 with LF or CRLF, including a final line without a terminator.
A nonblank line holds a hash comment or one command. Verbs and bare words start with an ASCII letter or
underscore and continue with letters, digits, underscores or hyphens. Spaces and tabs separate a verb from
its arguments. Arguments are separated by spaces, tabs or commas. An argument can be a value or `word=value`.
Values include bare words, signed decimal integers, decimals with a fraction or exponent, and the lexical
color forms `#RRGGBB` and `#RRGGBBAA`. Single and double quotes delimit strings. A backslash can escape a
quote, another backslash, `n`, `r` or `t`. Each quote, escape and separator has a source span.
Qualified fields retain the segments and punctuation of `a::b`, `a.b`, `dir/file`, `*.ext` and
`scheme://host/path`. A segment must follow every separator. An at sign can mark an unsigned integer,
and a standalone word can end in a colon. These forms leave lookup and dispatch to the interpreter.

At the beginning of a line after indentation, a standalone `#` introduces a comment. After command fields
the same marker starts a `hash_tail`, whose text is kept intact. This distinction lets an interpreter treat
that tail as part of a free-text argument or as a trailing comment. The host [input reader](../../runtime/noema-host-egui/src/script.rs)
and [drawing reader](../../projects/eidovra/tools/eidovra-icon/draw_icon.py) share this lexical structure
and differ in argument grouping and comment handling. Interpreters supply those rules and determine
verb validity, arity, numeric bounds and behavior. The grammar checks syntax only.

## Markdown document events

The in-memory `serve` command accepts `markdown-document N\n` followed by N bytes of UTF-8 Markdown.
Its reply uses the ordinary `ok N\n` or `error N\n` framing. Success requires a checked Markdown NSYN
tree including its embedded syntax. The worker parses both the source and the NSYN writer output with
pulldown-cmark 0.12.2 in CommonMark mode with tables enabled. It checks balanced containers, UTF-8 span
boundaries and equality of the complete event streams.

The reply body is a UTF-8 JSON array. Each event has the form `[kind, start, end, content, extra]`.
Offsets are byte positions in the source, with the end excluded. Source ranges may overlap. Escapes
and entities can change the length of the decoded text.

Containers use `start:NAME` and `end:NAME`. Both payload fields on end events are empty. The start
events use the following fields.

| NAME | content | extra |
|---|---|---|
| `paragraph`, `block_quote`, `html_block`, `item`, `emphasis`, `strong` | empty | empty |
| `heading` | level in decimal | empty |
| `list` | initial number in decimal for an ordered list, otherwise empty | empty |
| `code_block` | fence info string, empty for an indented block | `fenced` or `indented` |
| `link`, `image` | destination after reference resolution, including `mailto:` for email autolinks | title |
| `table` | comma-separated column alignments from `none`, `left`, `center`, `right` | empty |
| `table_head`, `table_row`, `table_cell` | empty | empty |

Link labels and image descriptions are child events. A table head holds cells directly. The leaf kinds
`text`, `code`, `html` and `inline_html` carry their payload in `content`. The kinds `soft_break`,
`hard_break` and `rule` have empty payloads. The document describes Markdown structure and text.
It executes neither embedded code nor HTML and makes no claim about their behavior.

The document query reports each embedded region with its source span and agreement result. Data regions
use the same independent JSON, TOML, YAML and UTF-8 decoders and exact writers as standalone documents. Their
source digest and format can be supplied to `data.read`. Comments and attribute-free `br`, `hr` and `wbr`
tokens have separate typed records. Unresolved HTML, programs and unmatched regions keep the document
below shared meaning. A table recovered by the block parser must be a complete GFM table in its own
right and in the full document. Its concrete syntax retains even the extra cells the reader omits.

## Blob (one region)

```
blob    := "NSYN" version(=1 or 2) grammar(bytes) pin(bytes) abi kindCount base length item
grammar    tag of the plugin ("javascript", "csharp", ...), so a blob names its own grammar
pin        the parser and version the tree was produced by
abi        grammar ABI; kindCount its number of node kinds
base       absolute byte offset in the host file where the region starts (0 for a whole file)
length     region length in bytes; the root covers exactly [base, base + length)
item    := header body
header  := number   kind * 2^w + form       (w = 2 in version 1, w = 3 in version 2)
body    := (form 0 token)    bytes
         | (form 1 branch)   count item^count
         | (form 2 gap)      bytes                -- bytes no child covers (whitespace, line-comment text)
         | (form 3 missing)  (nothing)            -- zero-width node the parser inserted
         | (form 4 region)   plugin(bytes) lo hi map(bytes) child(bytes)   -- version 2 only, see "Nested regions"
```

Numbers are unsigned LEB128 in shortest form; `bytes` is a length then the bytes. Items are pre-order. The
decoder accepts only the canonical encoding. Printing is concatenation of token and gap bytes, so a decoded
blob prints exactly `length` bytes. Kind codes are tree-sitter `kind_id` values of the pinned grammar; a
grammar's kind table is printed by its pin, not stored in the blob.

A blob is version 1 unless it holds a region, then version 2 (the header width is 3 bits, so the form 4 fits).
Version 1 blobs, including every stored Rust, nyn and JavaScript blob, keep their bytes.

Bundles (`NSYB`, `nsyn-export bundle`) hold `path(bytes) blob(bytes)` entries sorted by path bytes. The
exporter picks each file's grammar by its extension through `claim`.

## Plugin contract

Each plugin provides four entry points (the Rust exporter exposes them as functions and as CLI commands):

- **claim**: `claim(path) -> Option<Plugin>`, by extension. CLI: `nsyn-export claim <path>`. WG-6539's census
  calls this for every file. A claimed file that fails to parse is refused by name (below), never dropped.
- **parse**: `export_region(plugin, src, lo, hi) -> blob`. Parses the bytes `[lo, hi)` of `src` and returns an
  NSYN blob whose root covers exactly that range, with offsets absolute in the host file. `export` is the
  whole-file case `0..len`.
- **manifest**: the `Plugin` record (name, languages, extensions, crate pin, parser function) in `PLUGINS`.
- **describe**: `nsyn-export describe` prints each plugin's manifest as one JSON line: grammar pin, ABI, node
  kind count, and the languages with their extensions.

## Nested regions (WG-6540)

A host tree holds a region where another grammar's text sits. The host plugin decides where its regions are
(the sites below); the child plugin parses the region's text, and the host keeps the bytes around it.

**The sites.** An unknown site (a script of a type no plugin knows, an entity the decoding table does not have, an
escape it does not decode, a code block of an unknown language) is not a region: its bytes stay in the host and the
exporter lists it as `UNKNOWN`.

| host | site | child | decoding |
|---|---|---|---|
| `html` | `<script>` content, by `type`: none, `text/javascript`, `application/javascript`, `module`, `text/ecmascript`, `application/ecmascript` | javascript | none (raw text) |
| `html` | `<script>` content, `application/json`, `application/ld+json`, `importmap` | json | none |
| `html` | `<style>` content, no type or `text/css` | css | none |
| `html` | `style=""` attribute | css, wrapped as `a{` ... `}` (synthetic, no host bytes) | entities |
| `html` | `on*=""` attribute | javascript | entities |
| `javascript`, `typescript`, `tsx` | template literal tagged `html` or `css` (its content, between the backticks) | html or css | cooked template escapes; each `${...}` is the placeholder `x` |
| `markdown` | fenced code block, by its info string language (`js`, `ts`, `tsx`, `html`, `css`, `json`, `yaml`, `toml`, `sql`, `sh`, `bash`, `md`, `rs`, `py`, `go`, `cs`, `c`, `xml`, `svg` and their names) | the plugin of that language | none |
| `markdown` | `noema`, `formal` or `test` operator clauses | operator-terms | none |
| `markdown` | `text`, `txt` or `plaintext` | utf8-lines | none |
| `markdown` | `java` or `powershell` (`pwsh`, `ps1`) | corresponding grammar | none |
| `powershell` | literal `Add-Type -TypeDefinition` here-string | C# | here-string boundaries, no interpolation |

Repository ingestion refuses a host with an unknown site. XML flags scripts, styles, foreign objects,
event handlers and embedded or escaped resource URIs as unknown until the child decoding map is available.

Every region node of the host (and of a child) replaces the host's syntax children inside it with one region item;
the children outside it are kept, so the host tree still prints its own bytes around the region.

**Decoding maps.** A region's text may differ from the host bytes: an HTML attribute value is entity-decoded before
the embedded language sees it, a template literal is cooked, a substitution is a placeholder. The region therefore
carries a decoding map: a sequence of segments, `plain n` (n bytes the host and the child share) and `esc d host`
(`host` bytes of the host shown to the child as `d` bytes; `host` is empty for a synthetic wrapper). The map covers
the child's text exactly and its host bytes exactly the region. Printing a region prints its child's text, then
maps it back to the host bytes: an entity prints as the entity's own bytes, a substitution as its `${...}` bytes.
The map encoding is `count` then `0 n` or `1 d bytes` per segment, length-prefixed in the body.

Escape kinds with fixtures (`plugins/syntax/fixtures/regions`, expected results in `expected-check.txt`):
named entities (`&quot;`, `&amp;`), decimal and hexadecimal references (`&#39;`, `&#x27;`), the style wrapper, JavaScript
template escapes (`\\`, `` \` ``, `\$`, `\n`, `A`, `\x41`) and substitutions, a nested Markdown case, an unknown
entity and an unknown script type.

**The child's blob.** Its blob is parsed by the child plugin: over the host bytes with absolute offsets when the region
is plain (its `base` is `lo`), or over the decoded text when it is not (its `base` is 0 and its `length` the decoded
length). Regions nest: a child's own regions are in its blob the same way.

**Refusals.** A child whose tree has ERROR or MISSING nodes makes the host file a parse-error refusal (exact bytes,
named by the child), as a file of its own would be. A region the decoding map cannot give (see the unknown sites) is
listed, not refused.

**The Lean side.** `Noema.Layer1.Model` holds a region as the node `Region (plugin tree lo hi map)`: `tree` is the
object id of the child's `syn.File` (`regionId`, the content id of the child's blob), `map` the encoded decoding map.
Printing the host goes through the link and maps back (`printNode`). `Noema.Layer1.Regions.regionObjects` gives the
child objects of a parsed file, and the commit stores them beside the file. `Noema.Layer1.Nsyn` decodes, encodes and
prints version 2 blobs; `print` gives the empty text for a tree that cannot be printed, which never equals a
non-empty file, so such a tree is not trusted.

**Status of the design.** Whether a host node is a region, and this node and map shape, are a proposal that
`docs/VISION.md` does not settle. The shape is kept in one place per layer (the exporter's `Seg` and `Plan`, the
NSYN region body, `Model.Region`), so changing it touches those only.

## Refusals

- A file whose tree has `ERROR` or `MISSING` nodes still prints its exact bytes. The exporter reports it as
  `REFUSED parse-error` in `check`; the census (WG-6539) takes that refusal. The tree is not trusted.
- A file whose printed tree differs from its bytes is a `mismatch` and fails the check (exit 1). None occur in
  the measured sets below.
- A file no plugin claims is stored as exact bytes marked not understood (the core's rule; the census lists it).

## Layer-1 model in the store

The Lean side is `Noema.Layer1` (`Noema/Layer1/*.lean`, core, audited): NSYN decode, encode and print; the `syn.*`
value-object types (nodes, items, files, kind tables, source provenance, raw bytes, project configuration, census);
the plugin manifest with `claim` by extension and `describe`; `classify`, which turns one file and what its plugin
exported into a trusted `syn.File` or exact bytes with a named refusal. `SyntaxLang.*` (`plugins/syntax/SyntaxLang`)
holds one manifest per plugin; `noema-syntax` (`plugins/syntax/SyntaxMain.lean`) commits, prints, counts and queries.
Rust (`noema-rust-graph`, `noema-rust-store`) and nyn (`noema-nyn-syntax`) hold their files and items in the same
types; `noema-syntax query files|items` lists both.

- trivia: `Gap` nodes and comment tokens (kinds named by the grammar's table); directives and attributes are items
  or nodes of the language's own kinds.
- project configuration: `syn.Config` (kind, source, exact bytes) for Cargo.toml, build.nyn, nyn.package, package.json,
  csproj and similar, until a plugin parses them.
- provenance: the ingest's source object (`SemObject.source`: repository, commit, path, mode, git blob id, SHA-256, exact bytes), named by repository, mode, blob id and path; its canonical encoding round trip is `Noema.Canon.rt_sourceDecl` (WG-6539)
  (`Source.ofData_toData`); a source whose bytes are unchanged keeps its object.

## Measured round trips

`noema-syntax print` reads every file back from the store and compares it with the original bytes and the stored SHA-256.

| Files | Files | From syntax trees | From exact bytes | Mismatch |
|---|---|---|---|---|
| Quarry corpus (`corpus/`, WG-6531), all 1031 tracked files, WG-6540 | 1031 | 998 | 33 | 0 |
| Rust workspace of the nyn compiler, through `noema-rust-graph` and `noema-rust-store` | 683 | 683 | 0 | 0 |
| nyn sources, through `noema-nyn-syntax` | 609 (+10 package files) | 609 | 0 | 0 |
| Region fixtures (`plugins/syntax/fixtures/regions`, WG-6540) | 8 | 7 | 1 | 0 |

The Quarry's 998 trees by language: JavaScript 771, JSON 129, TypeScript 29, C# 20, Rust 15, Python 9, HTML 5, TOML 5,
Markdown 4, Bash 4, SQL 4, CSS 1, YAML 2. Its 33 exact-byte files: 6 named refusals (SQL 2 `parse-error`, Bash 1, CSS 3: `styles/base.css` has the
deliberate IE hacks `*zoom` and `_height`, `styles/layers.css` the `layer(...)` forms and `styles/widgets.css` a
`@container` query, which tree-sitter-css 0.25.0 does not parse), and 27 files no plugin claims or a configuration file
(`cargo-lock`, `make`, `msbuild-project`, `msbuild-solution`, and unclaimed data files).
The Quarry's regions: 8 in `web/index.html`, 3 in `web/admin.html`, 2 in `web/tool.html`, 4 in
`server/templates/dashboard.html`, 3 in `server/templates/tool.html`; the `<script type="text/x-template">` of `web/index.html`
is listed `UNKNOWN`.

`nsyn-export check` on local C# and Go files: 1923 clean, 7 refused (parse errors), 0 mismatch.

## SQL: schema from sqlite's dump, statements from the tree (WG-6552)

Two different sources, kept apart on purpose.

- **Schema meaning (layer 2, `plugins/sql/SqlDialect`).** The schema of a corpus SQL file is what the pinned sqlite3
  3.44.4 CLI makes of it: its `sqlite_schema` rows, `pragma_table_info`, `pragma_foreign_key_list`, `pragma_index_list`
  and `pragma_index_info`, and the seeded rows, all written by `plugins/sql/oracle/oracle.sh`. Noema decodes that dump
  (`Dump`), checks it (`Schema`), and recomputes the loader's rows (`Loader`). So the schema equality Noema checks is
  equality with sqlite's own dump: it shows that the codec, the consistency checks and the loader's model agree with
  sqlite, not that Noema parses SQL independently. That independent check is the statement-to-table links below, which
  come from this layer-1 tree.
- **Clock (an input, not a masked column).** The corpus SQL calls `strftime(..., 'now')` in the audit default and the
  cancellation trigger. The oracle runs on a copy of the corpus in which each `'now'` literal is replaced by the recorded
  clock, and that clock is written to `plugins/sql/oracle/expected/clock.txt`. The loader's timestamps are that clock.
- **Statement links (layer 1 to layer 2, WG-6552).** `plugins/sql/layer1/trees/*.nsyn` are the NSYN trees (`nsyn-export
  region --grammar sql`, pin tree-sitter-sequel 0.3.13), the kind table is `sql.kinds`. `SqlDialect.Links` links each
  top-level `statement` to the tables and columns it defines, writes or reads. A top-level node that is not a statement
  (ERROR) is refused by name.
  **Decision (owner, 2026-12-07): layer-1 links are trusted per statement.** A top-level statement whose own subtree has
  no ERROR or MISSING node is linked; a statement that has one is refused by name. The file's bytes stay exact in every
  case, and the file-level refusal of the grammar rule above does not apply to links, so the clean statements of
  `schema.sql` are linked.
- **Grammar refusals.** `tree-sitter-sequel` 0.3.13 does not parse `PRAGMA` or `CREATE TRIGGER`: `schema.sql` (7 ERROR
  nodes) and `0004_audit_and_refund_trigger.sql` (3 ERROR nodes) are refused by name (`REFUSED parse-error`, exact
  bytes), as above. Their ERROR statements are refused by name in the links; their clean statements are linked.

## Config and XML formats: decoders checked against pinned references (WG-6552)

`plugins/data/DataFormats` decodes JSON, TOML, YAML, INI, the XML subset of MSBuild project files and Visual Studio
solution files to one value tree (`Value`: null, bool, num, str, arr, obj with keys). `noemadata dump FORMAT FILE` prints
it as the canonical dump (one line per node, `PATH|KIND[PAYLOAD]`, keys and strings as hex of their UTF-8 text, numbers
as their source text); `noemadata printback FORMAT FILE` checks the print-back.

- **References.** Python 3.10.6 under `python -I`, run through the sandbox launcher with the pinned packages staged into
  the sandboxed zip: `json`, `tomli` 2.2.1 (TOML), `PyYAML` 6.0.3 (YAML), `configparser` (INI, interpolation off),
  `xml.etree.ElementTree` (XML, expat). The `.sln` reference is Microsoft's own parser, `Microsoft.Build.Construction.
  SolutionFile` of the pinned .NET SDK 10.0.204, run through the sandboxed toolchain (`plugins/data/oracle/reference/sln`);
  its captured dump is the reference. `plugins/data/oracle/check.sh FORMAT FILE...` requires the decoder's dump to equal
  the reference dump byte for byte, the reference to equal the committed dump in `plugins/data/oracle/expected/`, and the
  print-back to be `ok`. The committed dumps cover 129 JSON, 5 TOML, 2 YAML, 1 INI, 5 XML and 1 solution file.
- **JSON.** RFC 8259 text, one document. Refused: a duplicate object key, a lone surrogate escape, a raw control character
  in a string, a number outside the grammar, a byte-order mark. Print-back is the lexer's tokens concatenated.
- **TOML.** A subset: bare, quoted and dotted keys, `[table]` and `[[array]]`, basic and literal strings, decimal integers
  (canonical: `+7` is `7`, `-0` is `0`), booleans, single-line arrays and inline tables. Refused by name: multi-line
  strings, floats, dates, underscores, hex, and duplicate keys or tables.
- **YAML.** A block subset with YAML 1.1 scalar resolution (booleans, null, integers). Refused: flow collections, folded
  scalars, multi-line quoted scalars, floats, timestamps, `0x`/`0o`/`0b` and octal integers, tabs, document end markers,
  duplicate explicit keys.
- **INI.** `configparser`'s subset: `#`/`;` comments, `[section]`, `key = value` and `key : value` at column 0, indented
  continuation lines. Keys keep their case, a deliberate deviation from `configparser`, which lowercases them. Refused:
  the DEFAULT section, an option before a section, an indented header, a header with text after `]`, duplicate sections
  and options, a byte-order mark. INI print-back is line classification (every line is classified and the lines rejoin to
  the input), so it holds by construction, not by a lexer.
- **XML (MSBuild).** Elements, attributes, comments, processing instructions and the predefined entities and character
  references, in the ElementTree model (`tag`, `attrib`, `text`, `children`, `tail`). Refused by name: CDATA, DOCTYPE,
  unknown entities, namespaces and prefixed names, mismatched tags, duplicate attributes. Print-back is the lexer's tokens
  concatenated.
- **Solution files (`.sln`).** Header, `Project` blocks (type GUIDs named by the decoder: `{9A19103F-...}` is
  `KnownToBeMSBuildFormat`), `Global` sections `SolutionConfigurationPlatforms`, `ProjectConfigurationPlatforms` and
  `SolutionProperties`. The model is the one Microsoft's parser exposes: projects in file order (name, path, GUID, type,
  parent) and configurations (full name, configuration, platform). Refused by name: `ProjectSection`, nested projects, other
  global sections, unknown type GUIDs, malformed lines. The `ProjectConfigurationPlatforms` and `SolutionProperties`
  sections are checked for line shape only, because the reference does not expose them. Print-back is line-level, as for INI.

## SQL strings in Rust and C#: resolved by sqlite (WG-6552)

The SQL strings of the corpus's Rust and C# files are resolved by the pinned sqlite3 CLI (3.44.4, `corpus/CONTRACT.md`),
not by the tree-sitter SQL grammar. The input is not rewritten: a numbered placeholder such as `?1` is what sqlite
compiles. `plugins/sql/resolve.sh` writes `plugins/sql/expected/resolve.txt` (one line per literal: language, file, byte
range, first keyword, status, the sqlite_schema objects, the columns read, the columns written, the tree-sitter ERROR
count) and `plugins/sql/expected/resolve-statements.txt` (the statement text each line was resolved from).

- **Text (layer 1).** Every `string_literal`, `verbatim_string_literal` and `raw_string_literal` of the file, from
  `nsyn-export tree` (the pinned tree-sitter grammars). Its bytes are cut by the node's span and unwrapped as the language
  reads it: the quotes or the `r#"..."#` or triple-quote delimiters removed, a Rust line continuation removed, the ends
  trimmed. A literal whose text starts with SELECT, INSERT, UPDATE or DELETE is an SQL string.
- **Database.** `sqlite3 out/sql-resolve/schema.db ".read db/schema.sql"`, the corpus's final layout.
- **Catalogue.** `sqlite3 -readonly schema.db ".read catalogue.sql"` lists the sqlite_schema rows with their root pages
  (`R`), the names and types (`N`), and the columns of every table (`C`, `pragma_table_info`) and index (`X`,
  `pragma_index_info`).
- **Reads (sqlite's program).** For each literal, the probe script is `.explain off`, `.headers on`, `.mode list`,
  `.separator "<tab>"`, then `EXPLAIN <statement>;`, run as `sqlite3 -readonly -bail schema.db ".read probe.sql"`.
  `OpenRead` and `OpenWrite` name the objects sqlite opens (by root page, through the catalogue); `Column p1 p2` reads
  column p2 of the object of cursor p1 (by the catalogue's column index). A view is expanded by sqlite, so the objects
  reported are its base tables and indexes; triggers a statement fires are opened by sqlite too, so they appear.
- **Writes.** The INSERT column list and the UPDATE SET fields are not `Column` reads. The tree-sitter tree names them,
  and each is probed: `EXPLAIN SELECT "table"."column" FROM "table";`. sqlite accepts or refuses the column.
- **Controls.** Before any literal is resolved, the probe must refuse `SELECT "tools"."no_such_column" FROM "tools"` and
  accept `SELECT "tools"."retired" FROM "tools"`; otherwise the script stops. A probe that is not qualified is unsound:
  sqlite reads an unresolved double-quoted name as a string literal, so `SELECT "no_such_column" FROM "tools"` compiles.
  That is why every column in a probe is table-qualified.
- **Refusals (by name).** A format template (`{name}` in the text, built at run time) is refused without a sqlite call.
  A statement sqlite refuses (its message is recorded) and a statement that opens no object are refused.
- **Not used.** The authorizer callback (`sqlite3_set_authorizer`) is not available from the CLI, so the opcode program is
  the source of the object and column list. The tree-sitter ERROR count (the `?N` placeholders) is recorded as a grammar
  note; it does not refuse a statement, since sqlite compiles it.
- **The earlier tree-only check.** `plugins/sql/rust-links.sh` (WG-6552, `expected/rust-links.txt`) refuses a statement
  whose tree has an ERROR node. It is kept as the record of that decision and is superseded by `resolve.sh`.

## Status

Done: the exporter, the plugin records, the Lean layer-1 model and tool, the Rust and nyn migration, the query tool,
the eight web, data and shell plugins and the regions (WG-6540).
Left to WG-6539: the census object kind and `noema census`/`ingest.status` over `Verdict.levelReason`; the census's
listing of regions held as bytes (the exporter lists them in `check` output today).
