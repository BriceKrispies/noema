# NSYN: the generic layer-1 syntax format (WG-6475)

Layer 1 of docs/VISION.md ("Three layers of representation") holds every source file as a lossless syntax
tree. `NSYN` is the one encoding for every grammar. It generalises the Rust-only RSYN format
(`plugins/rust/syntax/FORMAT.md`, WG-6418), which stays in place until the Rust migration (see "Status").

The exporter is `plugins/syntax/exporter` (`nsyn-export`, Rust). Each grammar is a `Plugin` entry in
`PLUGINS` (`src/main.rs`): its name, its languages and file extensions (the claim rule), its parser
function and its crate pin. All pins use `=` versions and are locked in `exporter/Cargo.lock`; the
grammars are read from the local cargo cache, so the exporter runs offline.

| plugin | languages | extensions | pin |
|---|---|---|---|
| `rust` | rust | rs | tree-sitter-rust 0.24.2 |
| `javascript` | javascript | js mjs cjs jsx | tree-sitter-javascript 0.25.0 |
| `typescript` | typescript | ts mts cts | tree-sitter-typescript 0.23.2, LANGUAGE_TYPESCRIPT |
| `tsx` | tsx | tsx | tree-sitter-typescript 0.23.2, LANGUAGE_TSX |
| `csharp` | c# | cs | tree-sitter-c-sharp 0.23.5 |
| `python` | python | py | tree-sitter-python 0.25.0 |
| `go` | go | go | tree-sitter-go 0.25.0 |

All use tree-sitter 0.25.2.

## Blob (one region)

```
blob    := "NSYN" version(=1) grammar(bytes) pin(bytes) abi kindCount base length item
grammar    tag of the plugin ("javascript", "csharp", ...), so a blob names its own grammar
pin        the crate and version the tree was produced by
abi        tree-sitter ABI of the grammar; kindCount its number of node kinds
base       absolute byte offset in the host file where the region starts (0 for a whole file)
length     region length in bytes; the root covers exactly [base, base + length)
item    := header body
header  := number   kind * 4 + form
body    := (form 0 token)    bytes
         | (form 1 branch)   count item^count
         | (form 2 gap)      bytes                -- bytes no child covers (whitespace, line-comment text)
         | (form 3 missing)  (nothing)            -- zero-width node the parser inserted
```

Numbers are unsigned LEB128 in shortest form; `bytes` is a length then the bytes. Items are pre-order. The
decoder accepts only the canonical encoding. Printing is concatenation of token and gap bytes, so a decoded
blob prints exactly `length` bytes. Kind codes are tree-sitter `kind_id` values of the pinned grammar; a
grammar's kind table is printed by its pin, not stored in the blob.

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

### Nested regions

A host language hands a byte range to a child plugin. Example: the `<script>` element of an HTML file. The
HTML plugin finds the element's text range `[lo, hi)` in its own tree and calls `export_region` for the
`javascript` plugin with that range. The child parses only that range (tree-sitter's included ranges, with
row and column points computed from the host file), and its blob carries `base = lo`. The host records the
child's blob as the body of its region node, so the host's layer-1 tree keeps the bytes between the regions
and the child's tree holds the region's bytes. Printing the host prints the host's gaps and regions in
order, and printing a child blob prints `length` bytes starting at `base`. A check on a region must compare
`decode(child).text` with `src[lo..hi]`; the `region` command does this.

The host-level node that carries a region (a form for "region of another grammar") is not part of this
step, because HTML is WG-6548. The current format encodes a region only as a standalone blob.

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

### Nested regions (proposal for the owner, not settled by VISION.md)

A host tree holds a `Region (plugin, tree, lo, hi)` node where another grammar's text sits (the `<script>` of an HTML
file): the claiming plugin, the object id of the embedded `syn.File`, and the host byte range. Printing the host
prints the embedded file's root through the link, and the embedded file's `base` must be `lo` and its length
`hi - lo`. A region no plugin claims stays inside the host's `Gap` or `Token`. The smallest alternative is to store the
region's bytes inline and link the tree separately; the node can be changed without touching the other types.

## Measured round trips

`noema-syntax print` reads every file back from the store and compares it with the original bytes and the stored SHA-256.

| Files | Files | From syntax trees | From exact bytes | Mismatch |
|---|---|---|---|---|
| Quarry corpus (`corpus/`, WG-6531) | 1031 | 844 (JavaScript 771, TypeScript 29, C# 20, Rust 15, Python 9) | 187, "bytes, not understood" | 0 |
| Rust workspace of the nyn compiler, through `noema-rust-graph` and `noema-rust-store` | 683 | 683 | 0 | 0 |
| nyn sources, through `noema-nyn-syntax` | 609 (+10 package files) | 609 | 0 | 0 |

`nsyn-export check` on local C# and Go files: 1923 clean, 7 refused (parse errors), 0 mismatch.

## Status

Done: the exporter, the plugin records, the Lean layer-1 model and tool, the Rust and nyn migration, the query tool.
Left to WG-6539: the census object kind and `noema census`/`ingest.status` over `Verdict.levelReason`.
