# The native seed syntax: a corpus as one standalone Noema text (WG-6663)

Status: built as an experiment. `SyntaxLang.Seed` (pure format) plus `noema-syntax seed-export` /
`seed-compile` (`plugins/syntax/SyntaxMain.lean`) implement it; derivation and blind compilation
of the Quarry corpus are measured below. No kernel change.

## The claim being tested

Ingest a codebase entirely, derive a native Noema representation from the ingested objects, and
let a separate session — given **only that representation** (no store, no original corpus) —
compile it back to the same codebase byte for byte. This is VISION's lossless seed ("Seeds", owner
decision 2026-12-07) written as native syntax: the smallest description from which Noema rebuilds
the whole. What the seed syntax adds to the binary store export (`NoemaShell.Store.exportFile`)
is that it is *text in the language's own term vocabulary* — inspectable, diffable, editable, and
the surface over which Tier-1/Tier-2 rules (`docs/design/multi-level-ir.md`) can later operate.

## Format (version 1)

One clause per line, `%` comments, Prolog-derivative terms. Byte payloads are hex strings, so a
seed is plain ASCII regardless of corpus contents.

```
repository("quarry").
commit("4b972365a8ec962eb8e163eb5bbc2311b0501f5e").
object("syn.region:...", fd("html", "...", 1, 41, 212, 96, "source:...", "", branch(...))).
file("crates/fees/src/lib.rs", "100644", "<sha256 of exact bytes>", "syntax",
     syn(fd("rust", "tree-sitter-rust 0.24.2", 1, 96, 0, 812, "source:...", "",
            branch(0, [tok(3, "707562"), gap("20"), ...])))).
file("Cargo.lock", "100644", "<sha256>", "bytes", cfg("cargo-lock", "source:...", "<hex>")).
file("web/wasm/quarry_fees.wasm", "100644", "<sha256>", "bytes", raw("<hex>")).
```

- `file(path, mode, sha256, level, payload)` per census entry, in census order. `level` is the
  layer-1 level the ingest reached (`syntax` / `bytes`).
- Payloads mirror the three layer-1 forms: `syn(fd(...))` for a `syn.File`, `cfg(kind, source,
  hex)` for a `syn.Config`, `raw(hex)` for a `syn.Raw`.
- Terms: `tok(kind, hex)`, `gap(hex)`, `missing(kind)`, `branch(kind, [kids])`, `ref(id)`,
  `region(plugin, treeId, lo, hi, mapHex)` for `syn.Node`; `fd(...)` for `syn.File`; `id_(...)`
  for `syn.Item`. Parsing builds the layer-1 values themselves (`tokenD`, `branchD`, `fileD`,
  `itemD` from `Noema.Layer1`), so there is no parallel AST.
- `object(id, term)` clauses expand every support object reachable from a file tree — `Ref` item
  objects and `Region` child files — once each. A compiler needs no store: the seed's own clauses
  are its object map.
- Strings are quoted with `\"`, `\\`, `\n`, `\r`, `\t`, `\xHH` escapes (ids, paths, names only;
  all byte content travels as hex).

Compiling (`SyntaxLang.Seed.compileFiles`) prints each `syn.File` through the layer-1 printer,
hex-decodes `raw`/`cfg` payloads, checks path safety (`Noema.Ingest.safePath`), duplicate paths
and the recorded SHA-256 of every printed file, and refuses the **whole** seed on the first
mismatch. The shell command writes only after the pure compile has verified everything: a corrupt
seed writes nothing.

## Derivation, measured on Quarry (`corpus/`)

| Step | Command / fact | Result |
|---|---|---|
| Fresh ingest | `bash scripts/quarry-layer1.sh out/seed-derivation/layer1` | 1031 files, 5,361,204 bytes; 998 bundled syntax trees, 6 grammar refusals, 27 config/raw forms |
| Store vs originals | `noema-syntax print --repo quarry --base corpus` | 1031 identical (998 from trees, 33 from exact bytes), 0 mismatches |
| Derivation | `noema-syntax seed-export --db <store> --repo quarry --out quarry.nmseed` | 1031 file clauses, 27 support objects, 29,082,232 bytes |
| Determinism | derive twice | identical bytes; SHA-256 `EF1E3BF057D090C3790C48059236A7EAE76435786A79740F1EB0DA4CD0B33DDA` both times |
| Blind compile | `noema-syntax seed-compile --in quarry.nmseed --out <fresh dir>`, run from an unrelated working directory, no `--db`, no `--base` | 1031 files, 5,361,204 bytes |
| Independent check | SHA-256 of every rebuilt file vs `corpus/`, plus file-set comparison | 0 mismatches, 0 extra, 0 missing |
| Corruption | flip one hex digit in a copy (`4d`→`0d` in the first token) | refused: `'CONTRACT.md' does not hash to its recorded SHA-256 (refusing the whole seed)`, exit 1, output directory never created |

Size accounting, measured: corpus 5,361,204 bytes; NSYN binary bundle 8,965,604; seed text
29,082,232 (the text syntax costs its readability: hex doubles byte payloads and every node pays
its term overhead); SQLite store file 41,779,200. The binary export stays the compact transport;
the seed is the native-syntax form.

## What this proves, and what it does not

Proven: the native seed syntax is a **complete standalone carrier** of a codebase at the lossless
layer — derivation from ingested objects, deterministic, blind-compilable, corruption-refusing.
Every tracked Quarry file is represented, including the 33 the syntax grammars do not claim
(6 parse refusals, binary-ish and config files), which ride as exact bytes with their refusal
level recorded in the clause.

Not proven, and not claimed:

- **Meaning reconstruction.** Seed v1 carries layer 1 only. Layer-2 constructs/links and layer-3
  definitions are not in the seed yet, and layer-3 coverage of Quarry is partial with named
  refusals in the dialect plugins. Byte-exactness does not depend on them; query/change at the
  meaning level will, which is why the clause family is the extension point (below).
- **Canonical derivation.** A seed derived from layer 2/3 alone cannot reproduce comments,
  layout, or observable positions — that information is not there (VISION: canonical only where
  proven equivalent, with a position map). The lossless seed retains the trees *by design*; the
  canonical seed is a separate, opt-in derivation per language.
- **File modes** beyond the recorded string: all 1031 Quarry files are mode `100644`; the
  compiler records mode in the clause but seed expansion does not apply modes.
  Repository checkout has a separate mode policy (WG-7196).

## Where the layers go next (dependency order)

1. **Clause families for layers 2 and 3**, same term discipline: `construct(...)`, `link(...)`,
   `up(...)` for `l2.link`/`l2.up`, and kernel definitions rendered from `Expr`/`Ty` — each parsed
   back into the existing layer-1/layer-2/kernel values, no new AST. The seed then carries the
   whole snapshot's linked layers, and derivation from a full store (e.g. `scripts/quarry-store.sh`
   output) becomes possible. The kernel-definition family (all 17 object kinds, derived from the Lean inductives)
   is built: `docs/design/noema-lang-tier0.md` (WG-6693), `noema-lang`.
2. **Tier-1 relations over the seed's own objects** (the `node`/`child`/`resolves`/`encloses`
   relations of `docs/design/extractors-as-rules.md`) so questions are asked of the seed text
   itself, and Tier-2 rewrites that edit seed terms and recompile — the edit loop of
   `multi-level-ir.md` with the seed as its cheapest first target.
3. **Promotion decision**: the format lives in the syntax plugin for the experiment. Whether
   `SyntaxLang.Seed` moves into core (`Noema.Native.Seed`) waits until the layer-2/3 clause
   families settle its final shape.
