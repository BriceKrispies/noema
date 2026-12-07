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

## Measured round trips (exporter level, in Rust)

`nsyn-export check` encodes each file, decodes the blob, and compares the printed bytes with the source.

| Files (local disk, offline) | Clean | Refused parse-error | Mismatch |
|---|---|---|---|
| JavaScript, Exegra at its HEAD 9d9f567, clean working tree (tracked `.js`) | 491 | 2 | 0 |
| TypeScript and TSX, Exegra (tracked `.ts`, `.tsx`) | 27 | 0 | 0 |
| Python, Exegra (`.py`) and local `.py` files | 2633 | 3 | 0 |
| C# and Go, local files | 1923 | 7 | 0 |

The JavaScript count above is the Exegra tracked set; the two refusals are `src/core/composition.js` and
`tools/spec-manifest.js`. Counts are as measured by `check`.

## Status

Done here: the exporter, the plugin records, `describe`, `claim`, `check`, `region`, bundles. Not done
(tracked in WG-6475): the Lean layer-1 object model (`Noema`-side decode, encode and print for NSYN, through the
store), the migration of the Rust RSYN and nyn syntax objects, the query tool across languages, the Lean
plugin wrappers, the WG-6531 Quarry corpus round trip, and the audit.
