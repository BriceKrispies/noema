# The Rust semantic graph (WG-6446)

The Rust ingest of WG-6419 (syntax) and WG-6440 (MIR) stored one object per file (683) and one per module (5,417
bodies objects) plus one table object per crate (33). Calls, type uses and impls were table indices inside those
objects, so every question was a scan of everything. This note describes the store that replaces that grain with
one object per definition, edges that name their targets by key, and indexes that answer the common questions by
lookup. The code is `plugins/rust/graph` (pure: `RustGraph.*`; byte movement: `RustGraphMain.lean`, executable
`noema-rust-graph`). The exporters are unchanged.

## Objects

Every object is a value object of a `rust.g.*` type declared in `RustGraph/Model.lean`.

| id | what | one per |
|---|---|---|
| `rust.g.item:<key>` | the definition's own record and edges: a body (fn, assoc fn, closure, const, static, anon const), an ADT, an impl, a trait, a type alias; or a Stub for a def that has no record in the workspace (std, foreign) | def path |
| `rust.g.loc:<key>` | where a body or ADT sits in the source (file, line, column range) and the syntax item it was found in, with how | body or ADT |
| `rust.g.item:<owner key>::{promoted#<n>}` | a promoted body (NMRX v2): the MIR of a promoted constant of the owner, with its own tables and edges | promoted constant |
| `rust.g.callee:<key>` | a callee record (NMRX v2): the signature and flattened generics of a def the crate calls but has no body for; the same for every crate that calls it | callee def |
| `rust.g.in:<key>` | the edges that arrive at the def (derived index, below) | def that something points at |
| `rust.g.crate:<crate>` | the crate's header and its members in blob order, plus the crate's view of the defs it mentions | crate |
| `rust.g.syn:<file>#<path>` | one syntax item: a fn, struct, enum, union, impl, trait, const, static, type, mod, use, macro call or macro definition, with its leading attributes and doc comments; nested items are `Ref` nodes | item |
| `rust.g.synfile:<path>` | the file's tree down to the items: whitespace, comments and one `Ref` per item | file |
| `rust.g.synmir:<synkey>` | the MIR items that link to a syntax item, with how (reverse of `Loc`) | linked syntax item |
| `rust.g.synimpls:<trait base name>` | every `impl Trait for Type` of the source with that trait base name | trait name |
| `rust.kinds`, `rust.g.<Type>`, `rust.mir.<Type>` | the grammar's kind table and the type declarations | |

### Key scheme

The key of a MIR item is its **unique path**: the crate name plus rustc's def path with its disambiguators,
`nyn_source::paths::{impl#0}::display`, `core::option::{impl#0}::map`, `nyn_agent::cost::frames_json::{closure#4}::{closure#1}`.
It is never a table index. The key of a syntax item is its file and the chain of enclosing items,
`crates/nyn-source/src/paths.rs/impl_item:impl ModulePath/function_item:len`; a segment repeated under one parent
gets `#<n>`; `/` and `#` inside a name are escaped.

Consequences, all measured below:

* An item object holds its own record and edges. Its callees, types and defs are named inside it by key, never
  by position and never by content, so **an object's id and content do not depend on its callers**, and editing a
  function changes that function's item and nothing it calls or is called by.
* Each item is stored with its **own tables** (strings, spans, defs, types, consts, allocs numbered from the item's
  first use). Spans are relative to the item's first line; the absolute span is the separate `Loc` object, so
  moving a function up or down its file changes `Loc` and nothing else.
* The crate-global NMRX numbering is not stored. It is a function of the items and the crate's member order: tables
  are interned in the exporter's first-use order (bodies by unique path, then ADTs, impls, traits, aliases, foreign
  defs, then the crate strings; children before the def, a def's strings before its entry). `rebuild` replays it and
  the 33 crates come back byte for byte, so no layout object is needed.
* Promoted bodies and callee records take part in the same replay: the exporter interns bodies, then promoted bodies (in body order), then callee records (by unique path), then ADTs, impls, traits, aliases and foreign defs, and `rebuild` follows that order. A callee record carries no readable path or foreign flag of its own, so it is identical in every crate that has it (3,410 defs, no differing record).
* The one thing that depends on the crate and not on the def is how a def is *named from that crate*: rustc prints
  `determinism::Fingerprint` inside `nyn_kernel` and `nyn_kernel::Fingerprint` from `nyn_source`, and the foreign
  flag is the crate's. That readable path and flag are kept in the crate object (`View`, only where they differ from
  the owner's), never in the def's item. A Stub holds only kind, class and crate.
* Positional disambiguators (`{impl#3}`, `{closure#2}`) are rustc's. Inserting an impl before another renumbers
  the later ones: the key scheme is stable under edits that do not add or remove definitions of that kind in the
  same scope. Names that rustc keeps stable (every fn, struct, enum, trait, const, static) never move.

## Edges

Derived from an item's record by `RustGraph/Edges.lean` and stored in the item (`rust.g.Edges`), so a query of one
item needs nothing else.

| edge | meaning |
|---|---|
| `calls` | (callee key, resolution, slot, sites): a call terminator's callee. Resolution 1 item, 2 virtual, 3 generic, 4 intrinsic, 5 shim. A virtual call is the **vtable-entry** edge: the callee is the trait method and the slot its place in the vtable (for a shim, the shim code) |
| `types` | every type-like def (struct, enum, union, trait, alias, foreign/associated/opaque type) the item's types, generics and constants mention |
| `refs` | every other def mentioned without a call: functions used as values, consts, statics, closures, constructors |
| `fields` | (ADT or closure, variant, field index, accesses): a field projection of a place whose type is that ADT; the target is the ADT |
| `ctors` | (ADT, variant, constructions): an aggregate of that ADT |
| `traits`, `selfTys` | an impl's trait, and the type-like defs of its self type |
| `implItems` | an impl's associated items, each with the trait item it implements (`None` for inherent) |
| `traitItems` | a trait's items |

### The reverse index

`rust.g.in:<key>` holds, for a def, the edges that point at it: callers (with resolution, slot, sites), type users,
other users, field accesses, constructions, impls of it (as a trait), impls for it (as a self type) and the impl
items that implement it. It is written from the items' edges by `RustGraph/Index.lean`, as separate objects, so an
item never depends on them; when an item's edges change only the `in` objects of the defs whose arriving set
changed change.

`callers-of`, `callees-of`, `users-of-type` and `impls-of-trait` are one object read each: `callers`
reads `in:<callee>`; `callees` reads `item:<fn>`; `users` reads `in:<type>`; `impls` reads `in:<trait>` (MIR level)
or `synimpls:<trait name>` (syntax level, the same answer as `noema-rust-store query impls`).

## Links between syntax and MIR

Every `Loc` carries the syntax item it was found in. The MIR export gives each body and ADT the span of its
definition; a body made by a macro or a derive has the span of the macro call or derive path. `link` takes the
syntax item that **starts at that span** (how 1, exact); otherwise the smallest syntax item whose extent
(leading attributes included) contains it (how 2: macro-expanded; how 3: a closure, inside its enclosing item).
`synmir:<synkey>` is the reverse. Columns are characters, lines 1-based.

Impls, traits and type aliases carry no span in the MIR export, so they have no `Loc`; they are reached from their
syntax through the impl's methods and through `synimpls`.

## Attaching WG-6441's translated definitions

A translated definition is keyed by the same unique path as the MIR item it was translated from. It attaches by
an ordinary reference to `rust.g.item:<key>` (the body object) and, through its `Loc`, to the syntax item. WG-6441's
promoted bodies and callee records are in the graph already (NMRX v2): `rust.g.item:<owner>::{promoted#n}` and
`rust.g.callee:<key>`, listed in the crate object's member order. A later FORMAT.md bump of the exporter is absorbed by
`Walk.ctorSpecs`, the table of which constructor arguments index which table, which is the only place the format's
shape is written down.

## Round trips

* MIR: every crate is decoded, localized into items, stored, read back and rebuilt into an NMRX blob, which equals
  the exporter's bytes (`noema-rust-graph verify --blobs DIR`, 33 of 33).
* Syntax: the 683 files are printed back from `synfile` and `syn` objects and equal the source (`noema-rust-graph
  print --base DIR`, 683 of 683; the same check runs when each file is cut, before it is stored).
* The edges and the in-objects are recomputed from the stored records and equal the stored ones (`verify --deep`).

## Numbers

Measured on the 33 crates and 683 files of the rho workspace.

**Objects** (head revision of the full store, NMRX v2 blobs): 198,135, against 6,133 before (683 syntax files, 5,417 MIR module
objects, 33 crate tables).

| class | objects |
|---|---|
| `item`: bodies | 44,248 (def kinds: fn 5,640; assoc fn 13,090; closure 19,202; const 2,768 and assoc const 2,133; static 9; ctor 124; anon const 1,282) |
| `item`: ADTs / impls / traits / aliases | 1,394 / 9,593 / 12 / 137 |
| `item`: promoted bodies | 3,682 |
| `callee` records | 3,410 |
| `item`: stubs (defs without a record) | 1,344 |
| `loc` | 45,642 |
| `in` | 44,979 |
| `crate` | 33 |
| `syn` (syntax items) | 24,293 (fn 12,910; const 4,290; use 3,468; impl 1,384; struct 1,155; mod 655; enum 193; type 135; macro call 44; fn signature 37; trait 12; macro definition 6; static 4) |
| `synfile` | 683 |
| `synmir` | 18,521 |
| `synimpls` | 21 |
| kinds and type declarations | 143 |

The store is 409.6 MB of objects (database file 531.8 MB); the old two stores were 112,221,544 and
64,587,248 object bytes.

**Edges** stored in the items: 103,886 distinct calls carrying 129,144 call sites; 201,387 type uses; 70,574 other
references; 53,719 field-access targets; 9,859 constructions; 8,230 trait impls; 9,593 self types; 15,217 impl-item
to trait-item links; 43 trait items.

**Queries** on the full store, each a lookup of one object (times are the query alone; opening the database and
reading the head revision's object ids is 3.9 to 5.0 s, reported separately, against minutes for `noema
--db` which re-validates every revision):

| query | answer | time |
|---|---|---|
| callers of `alloc::vec::{impl#9}::deref` | 2,612 bodies, 4,019 call sites | 112 ms |
| callees of `nyn_agent::envelope::{impl#2}::of` | 24 | 6 ms |
| users of `alloc::string::String` | 6,590 | 32 ms |
| users of `nyn_kernel::identity::FileId` | 1,392 | 9 ms |
| impls of `core::clone::Clone` | 1,143 | 12 ms |
| impls of `core::fmt::Debug` | 1,090 | 18 ms |
| field accesses of `FileId` / constructions | 7 / 3 | 19 ms / 13 ms |
| link of a body, syntax item to MIR items | 1 | 2 ms |

**Agreement with the scans.** `callers`: 12 callee keys (std and workspace, 0 to 2,612 callers) give exactly the
same caller keys and call-site counts as `noema-rust-mir query callers` over the old store, line for line. `impls`:
for all 21 trait names that have impls (66 impls), the (trait, type) pairs equal those of `noema-rust-store query
impls`, and 18 other common trait names give no impls in either.

**Link coverage.** All 45,642 bodies and ADTs with a source span link to a syntax item: 19,145 exact (17,751
functions and 1,394 ADTs), 7,295 contained (functions made by a macro or derive, mapped to the item holding the
macro call or derive attribute), 19,202 closures (contained in their enclosing item), 0 unlinked. 18,521 of the
24,293 syntax items have a MIR item.

**Round trips.** `verify`: 33 of 33 crates rebuilt from the stored items are byte-identical to the exporter's blobs
(31,869,186 bytes of NMRX v2, with promoted bodies and callee records). `print`: 683 of 683 files printed from the stored syntax objects are byte-identical to the
sources (13,280,829 bytes). `verify --deep`: the edges of all 59,066 items and all 44,979 in-objects equal what is
derived again from the stored records.

**Stability.** `nyn_source::paths::ModulePath::len` was changed in a copy of rho (`self.segments.len()` to
`self.segments.iter().count()`, same line), the whole workspace was exported again (`cargo check --workspace`) and
the sources bundled again. Of 33 blobs only `nyn_source`'s differs. Of 198,062 objects, 11 change and none is added
or removed: the item of `len`, its syntax item, the syntax file object (it records the file's length), the
`nyn_source` crate object (the crate's view of the defs it mentions gains the defs the new body mentions),
and the seven `in` objects of the defs whose callers changed (`Vec::len`, `Vec::deref`, `Deref::deref`,
`slice::iter`, `slice::Iter`, `Iterator::count`, `slice::Iter::count`). No other item, no other `loc`, no `synmir`
changed; a caller of `len` is untouched.

**Build, and where `txn.commit` spends its time.** The cut, the items and the in-index take about 27 s without a
store (`build --dry`). Committing them takes 3,227 s in `txn.commit` (159 transactions of up to 1,500 objects,
432 MB of requests), against 16 s and 6 s for the old stores (3 and 15 transactions). Measured on the full store
(`build` prints the breakdown; `profile` times the pipeline on a snapshot of N objects):

* Persisting to SQLite is 2.3 % of it (74 s): reading and inserting the objects 28 s, building the delta 23 s, the
  revision's entry edits (a diff of the whole snapshot) 12 s, meta and commit 9 s. It does not grow with the store.
* The other 97.7 % (3,153 s) is the pure commit pipeline of the server, and it grows with the snapshot: a
  transaction of 1,500 objects took 1.6 to 6.9 s with 9,115 objects in the store and 95 to 103 s with 185,520 (two runs; the machine was not idle).
  Timed on a snapshot of 198,135 objects with a 1,500-put transaction, one `Txn.commit` takes 153 s: `applyOps`
  23.7 s (a sorted-list insert per put, evaluated more than once), `problems` 59.8 s, `analyse` 17.1 s,
  `obligations` 8.9 s, content ids of the result 3.1 s, `diff` 0.7 s. The same transaction on 20,000, 60,000 and
  120,000 objects: 16.7, 51.6 and 75.3 s; the cost per transaction is linear in the snapshot's size for a fixed
  batch, so a build is quadratic in the number of objects. Cause: `Snapshot` is a sorted `List`, so every `get?`,
  `insert` and `erase` is O(n), and the validation stages repeat them per op and per call.
* `noema --db` (`loadStore`) replays and validates every revision: 8 min 10 s for a 32,782-object store.

## Limits

* Syntax grain is the item. Items nested in a function body (a local fn or struct) stay inside the enclosing item;
  the finer grain (statements, expressions) is not cut.
* `impl Trait for Type` blocks inside function bodies are not in `synimpls`, since they are not cut; none exist in
  this workspace (the index agrees with the scan).
* Readable (display) paths of std defs are in the crate views, not in an index, so the graph's queries take unique
  paths (`core::option::{impl#0}::map`); a readable path is resolved by a scan of the workspace items' records.
* Impls, traits and aliases are not linked to syntax by span (the MIR export has none for them).
* Opening a store with `noema --db` replays and validates every revision, which takes minutes at this size; the
  graph tools read the head revision's id list and fetch objects by content id, checking each against its content
  id, and report that open separately from the lookup.
