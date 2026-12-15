# Incremental computation and the derived store

Owner: ARCH (framework and store); PERF (budget values, listed in `performance/budgets.md` §2). Subsystem index:
[index.md](index.md). Binding background: contracts §3 (derived layer), §6.3, §14. Decisions: ADR-0113
(spilled outputs), ADR-0117 (budget as a state input).

Derived data (generator outputs, renders, simulations, compiled exports, job outputs) is never
authored and never trusted as source. It is a pure function of its inputs, stored under the content
hash of the request. Invalidation is therefore implicit: a changed input has a different hash, so
it misses the cache; nothing has to be told that a dependency changed.

## 1. Keys and values

### type:DerivedKind

- **Owner:** ARCH

```rust
pub enum DerivedKind {
    JobOutput(JobKind),          // any job output, keyed by its cache_key
    Render,                      // REN canonical render output (kind owned by REN, listed here by name)
    Generator,                   // SYN generator output
    Export,                      // EXP compiled package
    Simulation,                  // PHY recorded run
    DepEdges,                    // PER, persistence/dependencies-cache-gc.md §4: the edge list of one document for `qry:dep.*` (WG-6849 scene request CR-PER-3)
    Thumbnail,                   // PER: the thumbnail of a catalog entry
    ResolvedPlacement,           // ENV: the resolved placement of a scene object (environments/composition.md)
    TileChunk,                   // ENV: the resolved tiles of one chunk of a tile layer (S17: resolved tiles are derived, never stored)
}
```

The list grows only by ARCH change. Each variant is an enumerated name; the owner of the variant's
bytes is the owner of the job or request (effects-jobs.md §3.2).

### type:DerivedValue

- **Owner:** ARCH

```rust
pub enum DerivedValue {
    Bytes(Arc<[u8]>),            // canonical encoding of the owner's output type, held in the store
    Spilled(ContentHash),        // bytes held by the boundary blob store under this hash (ADR-0113)
}
```

Values are immutable and shared by `Arc`. Decoding a value is a pure function of its bytes owned by
the output type's owner. `Arc<[u8]>` is an immutable shared buffer (ADR-0009), which is the only
`Arc` use in the state layers other than `DerivedEntry::value` itself. A `Spilled` value holds only its hash.

### 1.1 Keys

**The one cache-key formula.** `memo_key(kind, input) = blake3::hash(canonical(kind) || canonical(identity(input)))`
(plain hash, not derive-key mode, ADR-0103), where `||` is concatenation, `canonical(kind)` is the canonical encoding of
the `DerivedKind` value (a job output is `DerivedKind::JobOutput(job)`, so the `JobKind` is inside it), and
`identity(input)` is the value `Inline(bytes)` of the canonical bytes for `JobInput::Inline`, and `ByHash(h)` of the 32 bytes
of the hash for `JobInput::ByHash`, encoded canonically as a two-variant enum (variant index, then the length-prefixed bytes
or the 32 bytes). The result is the `cache_key` of a `JobRequest` (effects-jobs.md §3.1), the `JobRecord.cache_key` and the
`DerivedStore` key; no other formula exists. Vector `V-CACHE-KEY` (rulings-r1 R13.1): the file `vectors/cache-key.tsv`, written
by the command `conformance vectors cache-key`, holds one row for a `GeneratorEval` job with an `Inline` input of the 32 bytes
`00 01 .. 1f` and one row for a `Compile` job with a `ByHash` input whose hash bytes are 32 times `0xab`; each row gives the
canonical bytes and the 32-byte key as 64 lowercase hexadecimal digits (`<V-CACHE-KEY>`). Two requests with equal canonical encodings have equal
keys (state-model AC-ARCH-014.2). Two representations of one logical input (inline and by hash) may get
different keys; that causes a cache miss and never a wrong hit. `ContentHash` is owned by DATA (eidovra-base).

**`memo_key` as a definition (WG-6764).** The block restates the formula above. `memo.derived_kind(Kind)` is `canonical(kind)`: the `DerivedKind` is an enum, so its canonical encoding is the varint of its variant index in declaration order (`JobOutput` 0, `Render` 1, `Generator` 2, `Export` 3, `Simulation` 4; `data-model/serialization.md` §2 and §3) followed, for `JobOutput`, by the `JobKind` it holds, itself an enum of unit variants and so the varint of its index (`job.kind_index`, `effects-jobs.md` §3.2). `memo.identity(Input)` is `canonical(identity(input))` as the text states it: `Inline(bytes)` is the variant index 0 and then the length-prefixed bytes (`canon.bytes`), `ByHash(h)` is the variant index 1 and then the 32 bytes of the hash (`canon.hash`). `memo.key` is the plain `blake3::hash` of the concatenation (`std.hash.blake3`; not derive-key mode, ADR-0103), wrapped as a `ContentHash`.

```noema memo.key
def memo.derived_kind :: derived_kind -> array(u8).
memo.derived_kind(K) :=
    case(K, [ JobOutput(J) => array.concat(canon.varint(0), canon.varint(job.kind_index(J))),
              Render() => canon.varint(1), Generator() => canon.varint(2), Export() => canon.varint(3), Simulation() => canon.varint(4),
              DepEdges() => canon.varint(5), Thumbnail() => canon.varint(6), ResolvedPlacement() => canon.varint(7), TileChunk() => canon.varint(8) ]).

def memo.identity :: job_input -> array(u8).
memo.identity(I) := case(I, [ Inline(B) => array.concat(canon.varint(0), canon.bytes(B)), ByHash(H) => array.concat(canon.varint(1), canon.hash(H)) ]).

def memo.key :: derived_kind -> job_input -> content_hash.
memo.key(Kind, Input) := ContentHash(std.hash.blake3(array.concat(memo.derived_kind(Kind), memo.identity(Input)))).
```

**Worked examples of `V-CACHE-KEY` (WG-6764).** The two rows the text describes, with the bytes and the keys worked out by the independent Python encoder `tools/eidovra-spec/worked_bytes.py` (a BLAKE3 reference construction checked against the published vectors for the empty input, `abc`, 1024 and 1025 bytes, and derive-key), not by the blocks. `translate.py selftest` recomputes each row from the encoder and compares it with this table (the hexadecimal strings below are read from this file by the check).

| Row | Preimage of the key: `canonical(kind)` then `canonical(identity(input))` (hexadecimal) | Key (`memo_key`, hexadecimal) |
|---|---|---|
| `GeneratorEval`, `Inline` of the 32 bytes `00 01 .. 1f` | `0000` `00` `20` `000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f` (36 bytes) | `8dddbc375957566b854165062aa2455f8b2614248536cd1a9f78f6e7af148559` |
| `Compile`, `ByHash` of 32 times `ab` | `0003` `01` `abababababababababababababababababababababababababababababababab` (35 bytes) | `d71341a92d5e4acff69a35dc78c43bfc295aa96adfe39b23ba587645205f014a` |
| `canonical(JobOutput(SimRun))` | `0002` | (a prefix, no key) |
| `canon.varint` of 0, 127, 128, 300, 16384 | `00`, `7f`, `8001`, `ac02`, `808001` | (no key) |

### 1.2 Memo framework

The memo framework is three pure functions. They are the only way a handler asks for a derived value.

```rust
pub fn memo_key(kind: &DerivedKind, input: &JobInput) -> ContentHash;      // §1.1

pub enum MemoDecision {
    Hit(ContentHash),                    // the store holds the key and the entry verifies (§3); the caller calls store_touch
    Miss(JobRequest),                    // the caller emits Effect::Job(request)
    Corrupt(ContentHash, JobRequest),    // the store holds the key but the entry fails verification (§3): handled as a Miss after discarding
}

/// Returns Hit when `store` holds the key of (kind, input) and `verify_entry` accepts it, Corrupt when the key is present and
/// `verify_entry` rejects it, else Miss with the job request to issue.
pub fn memo_lookup(store: &DerivedStore, job: JobKind, input: JobInput, requested_by: CommandId,
                   show_progress: bool, base: Option<BaseRevision>) -> MemoDecision;
```

The key is `memo_key(&DerivedKind::JobOutput(job), &input)`: `memo_lookup` always maps its `JobKind` argument to the
variant `DerivedKind::JobOutput(job)` (§1.1). A `Miss` and a `Corrupt` carry
`JobRequest { kind: job, input, cache_key: <that key>, requested_by, show_progress, base }`, with the last two
fields copied from the arguments, so the request is complete (effects-jobs.md §3.1). The other `DerivedKind`
variants are used only by `memo_key` callers that already hold the key.

`memo_lookup` does not change `store`. A `Hit` is followed by `store_touch` in the same transition
(§3). A `Miss` is followed by the job, whose result is inserted by `cmd:effect.result` (effects-jobs.md §4). A `Corrupt` is
followed by `store_discard` and the diagnostic of §3, and then by the job of its request, exactly as a `Miss`.

## 2. Insertion

`store_insert(store, key, entry, pinned) -> (DerivedStore, InsertOutcome)` is pure, where `InsertOutcome` is `Inserted`, `AlreadyPresent` or `Refused` (step 2 or step 4):

1. If `key` is present, return the store unchanged with `AlreadyPresent` (INV-ARCH-004: an entry is never replaced).
2. If `entry.bytes > policy.max_bytes`, return the store unchanged with `Refused`. The output is not cached. The job is
   still `Done`, and `cmd:effect.result` delivers the `JobResult` once to the owner handler of the job's kind
   (effects-jobs.md §4, step 4, delivery rule) in the same transition. This is the only case (with step 4) where a `Done`
   job has no cached value, and PERF budgets must avoid it for normal workloads. The next request for the same key is a
   `Miss` and runs the job again; that is the cost of an output larger than the budget.
3. Otherwise insert `entry` (outcome `Inserted`) with `last_used_epoch = store.epoch`, and add `entry.bytes` to `total_bytes`.
4. Apply §4 eviction until `total_bytes <= policy.max_bytes`. If only pinned entries remain above the budget,
   the insertion is undone and the function returns the store unchanged with `Refused`.

`store_insert` is total. A `Refused` outcome is not an error: the handler keeps the job `Done` and does not cache
its output.

A `JobOutput` arriving through `cmd:effect.result` (effects-jobs.md §4) is inserted with this
function, under the job's `cache_key`.

## 3. Lookup

`store_get(store, key) -> Option<&DerivedEntry>` is pure and does not change the store. It returns the entry that is stored under
`key` without judging it; the verified lookup of every handler is `memo_lookup` (§1.2), which applies `verify_entry`.

### 3.1 Verified lookup (ADR-0871, DEF-ARCH-R3-540)

```rust
pub fn verify_entry(entry: &DerivedEntry) -> bool;
// DerivedValue::Bytes(b)   => blake3::hash(b) == entry.output_hash
// DerivedValue::Spilled(h) => h == entry.output_hash   (the boundary blob adapter re-hashes the bytes it resolves, REQ-ARCH-065)
pub fn store_discard(store: &DerivedStore, key: &ContentHash) -> DerivedStore;
// removes the entry and subtracts its `bytes` from `total_bytes`; absent key: the store unchanged
```

Every use of a stored output goes through `verify_entry`. A `false` result is a **miss**, never an error: the handler calls
`store_discard`, appends one `DiagRecord` (level `Warn`, source `store`, `details` holding `code = "store.derived_corrupt"` and
`key`), and issues the job of the `Corrupt` decision. The result of the recomputation equals the original output because the key
determines it. The discarded entry never changes a head, a revision or a document value. The writer sets `output_hash` once, when
it builds the entry for `store_insert`, and `store_insert` rejects (`Refused`) no entry for a hash reason: the hash is a field of
the value, not a precondition. Recording a
use is a separate pure step: `store_touch(store, key) -> DerivedStore` sets `last_used_epoch` to
`store.epoch` and is called by the transition that consumed the value. The store's `epoch` mirrors
`session.epoch` (state-model §3): the copy `derived.epoch := session.epoch` is step 6 of transition.md §2, after the increment, so every store operation inside a transition sees the epoch of the previous transition and use recency is part of the replayable state.

## 4. Eviction policy

### type:EvictionPolicy

- **Owner:** ARCH (rule and interface); PERF (values)

```rust
pub struct EvictionPolicy {
    pub max_bytes: u64,                 // total budget; set by the boundary profile (ADR-0117)
    pub strategy: EvictionStrategy,
}

pub enum EvictionStrategy {
    LeastRecentlyUsed,                  // the only strategy at this revision (§4.1)
}
```

A new strategy is a new variant and therefore an ADR. PERF may choose the value of `max_bytes` and the
strategy of a profile; it may not add behaviour outside this enum.

### 4.1 The algorithm

`evict(store, policy, pinned) -> (DerivedStore, Vec<ContentHash>)` where `pinned: OrdSet<ContentHash>` is
the set of keys named by the `input_ref` of every `JobRecord` with status `Queued` or `Running`
(state-model §2), computed from the session by the caller:

1. While `store.total_bytes > policy.max_bytes`: among the unpinned entries select the one minimising the key
   `(e.last_used_epoch, e.key)` in `OrdMap`/`OrdSet` order; remove it, subtract `e.bytes`, and append its key to
   the returned list.
2. If no unpinned entry remains and `total_bytes` is still above the budget, stop. The caller then refuses the
   insertion (§2 step 4).
3. Eviction never fails. Pinned entries are never removed, so an active job's `ByHash` input is always present
   (effects-jobs.md §3.1).

Complexity: O(k log n) for k evicted entries and n entries, using a secondary `OrdSet` ordered by
`(last_used_epoch, key)` that the store keeps; it is rebuilt from `entries` when deserialized and is not
persisted.

### 4.2 Budgets

| Profile | `max_bytes` | Source |
|---|---|---|
| Native | 1 GiB (1 073 741 824) | `DERIVED_BUDGET_NATIVE`, `eidovra-base::budgets` (ADR-1055) |
| Browser | 256 MiB (268 435 456) | `DERIVED_BUDGET_BROWSER`, `eidovra-base::budgets` (ADR-1055) |

The boundary profile puts the value into `EvictionPolicy.max_bytes` when the runtime is created. The core does
not select a budget by target (ADR-0117).

The native profile, restated: 1 GiB with the one strategy of section 4. The browser profile would be 256 MiB (268,435,456); the desktop application starts with the native one.

```noema eviction_policy.native
def eviction_policy.native :: eviction_policy.
eviction_policy.native := EvictionPolicy(1073741824, LeastRecentlyUsed()).
```


## 5. Incremental regeneration

Because keys are content hashes, regenerating after an edit recomputes only the requests whose keys
changed. The decision whether a request is cached is a pure lookup (`memo_lookup`); no dependency graph is
stored. A generator that wants partial reuse splits its output into sub-requests with their own keys (SYN
decides the split, and the key rule above makes reuse automatic). Structural equality of a sub-result is
equality of its canonical bytes (contracts §3).

## 5.1 The canvas composites (WG-6837, ADR-1089)

The viewport shows the composite of the active frame of the active sprite (`frontend/viewport/state.md` section 10). The
composite is derived state held in `DerivedStore.composites` (`state-model.md` section 3.1), not recomputed by the view:
`app.view` reads the pixels of the composite and composes nothing. The functions of this section keep it.

- **Reference.** `composite.full(S, Fr)` is the full recomposition: for every pixel, the layers of `root_layers` folded from
  transparent with the flatten rule of RAS (`raster/compositing.md` section 8.5), each image layer's cel found by scanning
  the cels for its (layer, frame). It is the definition of what the composite holds and is used only by the criteria of
  REQ-PERF-067; no definition reachable from `app.view` calls it.
- **Composition.** `composite.pixel` is the same fold with the cel found through `composite.cel_index(S)`, the
  `CelIndex.by_crossing` of the sprite (ASE `structure/types.md` section 7.1): one pass over the cels in id order that keeps
  the first cel of each (layer, frame), which is the cel the scan finds. The lookup per pixel and layer is then a key
  lookup. The two differ only in the lookup `composite.flat` is given: `None()` scans, `Some(Index)` looks up.
- **Layer kinds.** The composite folds the cels of Image layers and the children of Group layers. A Tilemap layer and the layers
  of the non-destructive kinds (Adjustment, Clone, Smart, Vector, Text) add nothing to it: their evaluation is the modifier
  stack of `editor/non-destructive/fx-model.md` section 3, outside the canvas composite of this section; a Mask layer is in no
  flatten (`editor/pixel-editor/structure/types.md`). Each of them leaves the backdrop `Bk` unchanged here.
- **Group nesting without recursion (WG-6877).** The layer tree is flattened once per composite by `composite.events(S)` (once per `composite.built`, `composite.recomposed` and `composite.full`, never per pixel: WG-6874 measured the per-pixel walk at most of a step's time), a loop with an explicit stack (`composite.events_go`, a tail call, so a loop in the build) that stops when the stack is empty, after as many steps as the tree has events and at most `2 * limit.layer_count_max` (a tree has at most `limit.layer_count_max` layers, `layers.md`, and each is visited and, for a group, left once): `(1, L)` enters the group `L`, `(0, L)` is a leaf layer, `(2, L)` leaves the group, in depth-first order, bottom first. `composite.flat` folds the events over a stack of backdrops, one per open group: a leaf composites onto the top, an entry pushes a transparent backdrop, a leave pops it and composites it onto the backdrop below with the group's opacity and blend (`ras.group_step`). The result is the value of the former recursion on the tree (`composite.leaf_over`, removed), without a depth bound; a layer id the sprite does not hold changes nothing.
- **Marks.** A write of a sprite marks the 64 x 64 tiles (`TileCoord`, `raster/pixel-buffer.md`; ADR-1057) of its composite
  that the write can change (`composite.mark`, `composite.mark_all`); a mark outside the sprite is clipped away, and a mark
  of a sprite with no composite does nothing. `composite.cel_rect` is the rectangle a cel can paint: its position and the
  size of its image (of its link target for a linked cel), the whole sprite for a cel with no image, nothing for an absent
  cel. A pixel outside the rectangles of every changed cel keeps its value, because a cel with a transparent pixel there
  leaves the backdrop as it is: `ras.composite_pixel` returns the canonical backdrop and the backdrop of the fold is
  canonical at every step.
- **Refresh.** `composite.refresh(State)` builds the composites anew from the open documents (`documents` of the session):
  for each document whose active selection names a sprite of it and a frame of that sprite, the entry is kept when it is
  for the same branch, frame and size and has no marked tile; it is recomposed in its marked tiles only, every other
  pixel copied, when it has marked tiles; and it is built in full otherwise. An entry of a document that is closed or whose
  selection names no sprite or frame is dropped. The refresh runs in step 5d of `transition` (`transition.md` section 2)
  and at the end of `app.step` (`runtime.md` section 2.2), so the composite read by every `app.view` is current.
- **Revision and damage.** `composite_revision` counts the composites made: a recomposed or built entry takes the next
  value, so a revision names one set of pixels for the life of the process and is never 0. A recomposed entry's `damage`
  is the bounding box of its marked tiles when its previous revision is the counter's value before it, that is when it is
  the revision just before; otherwise, and for a built entry, the damage is the whole sprite. These are the `revision` and
  `damage` of `std.ui.Canvas` (Noema `std.ui`, WG-6837): a host that holds revision `r - 1` uploads only the damage.
- **Cost.** A step that marks tiles recomposes `4096` pixels per marked tile (fewer at the sprite's edge) times the
  layers, plus one pass over the cels for the index; a step that marks nothing costs one entry lookup per open document.
  The view costs no composition at all. Building a composite (a sprite or frame newly shown, a branch switch, any
  unmarked project write) costs the full recomposition once.

```noema composite
def composite.pack :: rgba8 -> u32.
composite.pack(P) := r(P) + g(P) * 256 + b(P) * 65536 + a(P) * 16777216.

def composite.cel_buffer :: sprite -> cel -> option(pixel_buffer).
composite.cel_buffer(S, C) :=
    case(content(C),
         [ Image(Buf) => Some(Buf)
         , Linked(T) => case(map.find(cels(S), T),
                             [ None() => None()
                             , Some(C2) => case(content(C2), [ Image(Buf2) => Some(Buf2), _ => None() ]) ])
         , Tilemap(_) => None() ]).

def composite.cel_rgba :: sprite -> cel -> int -> int -> rgba8.
composite.cel_rgba(S, C, BX, BY) :=
    case(composite.cel_buffer(S, C),
         [ None() => Rgba8(0, 0, 0, 0)
         , Some(Buf) => colour.buffer_rgba(Buf, BX, BY, palette(S), colour_mode(S)) ]).

def composite.cel_is :: id(layer) -> id(frame) -> cel -> bool.
composite.cel_is(L, Fr, C) := layer(C) == L and frame(C) == Fr.

def composite.first_cel :: array(cel) -> option(cel).
composite.first_cel(Cs) := ( array.len(Cs) == 0 -> None() ; Some(array.at(Cs, 0)) ).

def composite.scan_cel_at :: sprite -> id(layer) -> id(frame) -> option(cel).
composite.scan_cel_at(S, L, Fr) := composite.first_cel(array.filter(composite.cel_is(L, Fr), map.values(cels(S)))).

def composite.index_step :: map((id(layer), id(frame)), id(cel)) -> cel -> map((id(layer), id(frame)), id(cel)).
composite.index_step(M, C) := ( map.has(M, (layer(C), frame(C))) -> M ; map.insert(M, (layer(C), frame(C)), id(C)) ).

def composite.cel_index :: sprite -> map((id(layer), id(frame)), id(cel)).
composite.cel_index(S) := array.fold(composite.index_step, map.empty(), map.values(cels(S))).

def composite.indexed_cel_at :: sprite -> map((id(layer), id(frame)), id(cel)) -> id(layer) -> id(frame) -> option(cel).
composite.indexed_cel_at(S, Ix, L, Fr) :=
    case(map.find(Ix, (L, Fr)), [ None() => None(), Some(Id) => map.find(cels(S), Id) ]).

def composite.lookup :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(layer) -> id(frame) -> option(cel).
composite.lookup(S, OIx, L, Fr) :=
    case(OIx, [ None() => composite.scan_cel_at(S, L, Fr), Some(Ix) => composite.indexed_cel_at(S, Ix, L, Fr) ]).

def composite.leaf_over :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(frame) -> int -> int -> rgba8 -> id(layer) -> rgba8.
composite.leaf_over(S, Look, Fr, X, Y, Bk, L) :=
    case(map.find(layers(S), L),
         [ None() => Bk
         , Some(Lay) => case(kind(Lay),
                             [ Image() => case(composite.lookup(S, Look, L, Fr),
                                               [ None() => Bk
                                               , Some(C) => ras.flatten_step(Bk, visible(flags(Lay)),
                                                                             composite.cel_rgba(S, C, X - x(position(C)), Y - y(position(C))),
                                                                             opacity(C), opacity(Lay), blend(Lay)) ])
                             , _ => Bk ]) ]).

def composite.group_over :: sprite -> rgba8 -> rgba8 -> id(layer) -> rgba8.
composite.group_over(S, Outer, Inner, L) :=
    case(map.find(layers(S), L),
         [ None() => Outer
         , Some(Lay) => ras.group_step(Outer, visible(flags(Lay)), Inner, opacity(Lay), blend(Lay)) ]).

def composite.over_step :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(frame) -> int -> int -> array(rgba8) -> (int, id(layer)) -> array(rgba8).
composite.over_step(S, Look, Fr, X, Y, Stk, Ev) :=
    N is array.len(Stk),
    case(Ev,
         [ Mk(Kind, L) =>
             ( Kind == 1 -> array.concat(Stk, [Rgba8(0, 0, 0, 0)])
             ; Kind == 2 -> ( N >= 2
                              -> array.concat(array.tabulate(N - 2, K, array.at(Stk, K)),
                                              [composite.group_over(S, array.at(Stk, N - 2), array.at(Stk, N - 1), L)])
                              ; Stk )
             ; ( N >= 1
                 -> array.concat(array.tabulate(N - 1, K, array.at(Stk, K)),
                                 [composite.leaf_over(S, Look, Fr, X, Y, array.at(Stk, N - 1), L)])
                 ; Stk ) ) ]).

def composite.no_events :: array((int, id(layer))).
composite.no_events := array.empty().

def composite.visits :: array(id(layer)) -> array((int, id(layer))).
composite.visits(Ids) := array.tabulate(array.len(Ids), K, (0, array.at(Ids, array.len(Ids) - 1 - K))).

def composite.events_step :: sprite -> (array((int, id(layer))), array((int, id(layer)))) -> int -> (array((int, id(layer))), array((int, id(layer)))).
composite.events_step(S, St, _) :=
    Stack is fst(St),
    Out is snd(St),
    N is array.len(Stack),
    ( N == 0 -> St
    ; case(array.at(Stack, N - 1),
           [ Mk(Kind, L) =>
               ( Kind == 1 -> (array.tabulate(N - 1, K, array.at(Stack, K)), array.concat(Out, [(2, L)]))
               ; case(map.find(layers(S), L),
                      [ None() => (array.tabulate(N - 1, K, array.at(Stack, K)), Out)
                      , Some(Lay) => case(kind(Lay),
                                          [ Group() => (array.concat(array.concat(array.tabulate(N - 1, K, array.at(Stack, K)), [(1, L)]),
                                                                     composite.visits(children(Lay))),
                                                        array.concat(Out, [(1, L)]))
                                          , _ => (array.tabulate(N - 1, K, array.at(Stack, K)), array.concat(Out, [(0, L)])) ]) ]) ) ]) ).

def composite.events_go :: sprite -> (array((int, id(layer))), array((int, id(layer)))) -> array((int, id(layer))).
composite.events_go(S, St) :=
    ( array.len(fst(St)) == 0 -> snd(St) ; composite.events_go(S, composite.events_step(S, St, 0)) ).

def composite.events :: sprite -> array((int, id(layer))).
composite.events(S) := composite.events_go(S, (composite.visits(root_layers(S)), composite.no_events)).

def composite.flat_events :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> array((int, id(layer))) -> id(frame) -> int -> int -> rgba8.
composite.flat_events(S, Look, Evs, Fr, X, Y) :=
    Stk is array.fold(composite.over_step(S, Look, Fr, X, Y), [Rgba8(0, 0, 0, 0)], Evs),
    array.at(Stk, array.len(Stk) - 1).

def composite.flat :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(frame) -> int -> int -> rgba8.
composite.flat(S, Look, Fr, X, Y) := composite.flat_events(S, Look, composite.events(S), Fr, X, Y).

def composite.pixel_with :: sprite -> option(map((id(layer), id(frame)), id(cel))) -> id(frame) -> int -> int -> u32.
composite.pixel_with(S, Look, Fr, X, Y) :=
    composite.pack(composite.flat(S, Look, Fr, X, Y)).

def composite.full :: sprite -> id(frame) -> array(u32).
composite.full(S, Fr) :=
    Evs is composite.events(S),
    array.tabulate(width(size(S)) * height(size(S)), I,
                   composite.pack(composite.flat_events(S, None(), Evs, Fr, I rem width(size(S)), I / width(size(S))))).

def composite.pixel_events :: sprite -> map((id(layer), id(frame)), id(cel)) -> array((int, id(layer))) -> id(frame) -> int -> int -> u32.
composite.pixel_events(S, Ix, Evs, Fr, X, Y) := composite.pack(composite.flat_events(S, Some(Ix), Evs, Fr, X, Y)).

def composite.pixel :: sprite -> map((id(layer), id(frame)), id(cel)) -> id(frame) -> int -> int -> u32.
composite.pixel(S, Ix, Fr, X, Y) := composite.pixel_with(S, Some(Ix), Fr, X, Y).

def composite.rx :: raster_rect -> int.
composite.rx(R) := case(R, [ RasterRect(X, _, _, _) => X ]).

def composite.ry :: raster_rect -> int.
composite.ry(R) := case(R, [ RasterRect(_, Y, _, _) => Y ]).

def composite.rw :: raster_rect -> int.
composite.rw(R) := case(R, [ RasterRect(_, _, W, _) => W ]).

def composite.rh :: raster_rect -> int.
composite.rh(R) := case(R, [ RasterRect(_, _, _, H) => H ]).

def composite.no_rect :: raster_rect.
composite.no_rect := RasterRect(0, 0, 0, 0).

def composite.size_rect :: sprite_size -> raster_rect.
composite.size_rect(Size) := RasterRect(0, 0, width(Size), height(Size)).

def composite.rect_empty :: raster_rect -> bool.
composite.rect_empty(R) := composite.rw(R) == 0 or composite.rh(R) == 0.

def composite.rect_union :: raster_rect -> raster_rect -> raster_rect.
composite.rect_union(A, B) :=
    ( composite.rect_empty(A) -> B
    ; composite.rect_empty(B) -> A
    ; composite.rect_span(min(composite.rx(A), composite.rx(B)), min(composite.ry(A), composite.ry(B)),
                          max(composite.rx(A) + composite.rw(A), composite.rx(B) + composite.rw(B)),
                          max(composite.ry(A) + composite.rh(A), composite.ry(B) + composite.rh(B))) ).

def composite.rect_span :: int -> int -> int -> int -> raster_rect.
composite.rect_span(X0, Y0, X1, Y1) := RasterRect(X0, Y0, X1 - X0, Y1 - Y0).

def composite.tiles_in :: int -> int -> int -> int -> array(tile_coord).
composite.tiles_in(X0, Y0, X1, Y1) :=
    Tx is ras.tile_x(X0),
    Ty is ras.tile_y(Y0),
    Nx is ras.tile_x(X1 - 1) - Tx + 1,
    Ny is ras.tile_y(Y1 - 1) - Ty + 1,
    array.tabulate(Nx * Ny, I, TileCoord(Tx + I rem Nx, Ty + I / Nx)).

def composite.add_tile :: set(tile_coord) -> tile_coord -> set(tile_coord).
composite.add_tile(T, C) := set.insert(T, C).

def composite.dirty_box :: set(tile_coord) -> int -> int -> int -> int -> set(tile_coord).
composite.dirty_box(T, X0, Y0, X1, Y1) :=
    ( X0 >= X1 or Y0 >= Y1 -> T ; array.fold(composite.add_tile, T, composite.tiles_in(X0, Y0, X1, Y1)) ).

def composite.dirty_in :: set(tile_coord) -> sprite_size -> raster_rect -> set(tile_coord).
composite.dirty_in(T, Size, R) :=
    ( composite.rect_empty(R) -> T
    ; composite.dirty_box(T, max(0, composite.rx(R)), max(0, composite.ry(R)),
                          min(width(Size), composite.rx(R) + composite.rw(R)), min(height(Size), composite.ry(R) + composite.rh(R))) ).

def composite.with_dirty :: sprite_composite -> set(tile_coord) -> sprite_composite.
composite.with_dirty(E, T) := SpriteComposite(branch(E), frame(E), size(E), pixels(E), T, revision(E), damage(E)).

def composite.marked :: raster_rect -> sprite_composite -> sprite_composite.
composite.marked(R, E) := composite.with_dirty(E, composite.dirty_in(dirty(E), size(E), R)).

def composite.marked_all :: sprite_composite -> sprite_composite.
composite.marked_all(E) := composite.marked(composite.size_rect(size(E)), E).

def composite.mark :: derived_store -> id(document) -> id(sprite) -> raster_rect -> derived_store.
composite.mark(Dv, D, Sp, R) :=
    K is CompositeKey(D, Sp),
    case(map.find(composites(Dv), K),
         [ None() => Dv
         , Some(E) => derived_store.with_composites(Dv, map.insert(composites(Dv), K, composite.marked(R, E)), composite_revision(Dv)) ]).

def composite.mark_all :: derived_store -> id(document) -> id(sprite) -> derived_store.
composite.mark_all(Dv, D, Sp) :=
    K is CompositeKey(D, Sp),
    case(map.find(composites(Dv), K),
         [ None() => Dv
         , Some(E) => derived_store.with_composites(Dv, map.insert(composites(Dv), K, composite.marked_all(E)), composite_revision(Dv)) ]).

def composite.dropped :: derived_store -> derived_store.
composite.dropped(Dv) := derived_store.with_composites(Dv, map.empty(), composite_revision(Dv)).

def composite.links_to :: id(cel) -> cel -> bool.
composite.links_to(T, C) := case(content(C), [ Linked(X) => X == T, _ => false ]).

def composite.cel_linked :: sprite -> id(cel) -> bool.
composite.cel_linked(S, T) := array.len(array.filter(composite.links_to(T), map.values(cels(S)))) > 0.

def composite.image_rect :: sprite -> cel -> cel_content -> raster_rect.
composite.image_rect(S, C, K) :=
    case(K, [ Image(B) => RasterRect(x(position(C)), y(position(C)), width(B), height(B))
            , _ => composite.size_rect(size(S)) ]).

def composite.content_rect :: sprite -> cel -> raster_rect.
composite.content_rect(S, C) :=
    case(content(C),
         [ Image(_) => composite.image_rect(S, C, content(C))
         , Linked(T) => case(map.find(cels(S), T), [ Some(C2) => composite.image_rect(S, C, content(C2)), None() => composite.size_rect(size(S)) ])
         , Tilemap(_) => composite.size_rect(size(S)) ]).

def composite.cel_rect :: sprite -> id(cel) -> raster_rect.
composite.cel_rect(S, Id) :=
    case(map.find(cels(S), Id), [ Some(C) => composite.content_rect(S, C), None() => composite.no_rect ]).

def composite.tile_rect :: sprite_size -> set(tile_coord) -> raster_rect.
composite.tile_rect(Size, T) :=
    Cs is set.elements(T),
    X0 is 64 * array.fold(composite.min_tx, tx(array.at(Cs, 0)), Cs),
    Y0 is 64 * array.fold(composite.min_ty, ty(array.at(Cs, 0)), Cs),
    X1 is min(width(Size), 64 * array.fold(composite.max_tx, tx(array.at(Cs, 0)), Cs) + 64),
    Y1 is min(height(Size), 64 * array.fold(composite.max_ty, ty(array.at(Cs, 0)), Cs) + 64),
    composite.rect_span(X0, Y0, X1, Y1).

def composite.min_tx :: int -> tile_coord -> int.
composite.min_tx(A, C) := min(A, tx(C)).

def composite.min_ty :: int -> tile_coord -> int.
composite.min_ty(A, C) := min(A, ty(C)).

def composite.max_tx :: int -> tile_coord -> int.
composite.max_tx(A, C) := max(A, tx(C)).

def composite.max_ty :: int -> tile_coord -> int.
composite.max_ty(A, C) := max(A, ty(C)).

def composite.built :: id(branch) -> sprite -> id(frame) -> u64 -> sprite_composite.
composite.built(B, S, Fr, Rev) :=
    Ix is composite.cel_index(S),
    Evs is composite.events(S),
    SpriteComposite(B, Fr, size(S),
                    array.tabulate(width(size(S)) * height(size(S)), I,
                                   composite.pixel_events(S, Ix, Evs, Fr, I rem width(size(S)), I / width(size(S)))),
                    set.empty(), Rev, composite.size_rect(size(S))).

def composite.repixel :: sprite -> map((id(layer), id(frame)), id(cel)) -> array((int, id(layer))) -> sprite_composite -> int -> u32.
composite.repixel(S, Ix, Evs, E, I) :=
    X is I rem width(size(S)),
    Y is I / width(size(S)),
    ( set.has(dirty(E), TileCoord(ras.tile_x(X), ras.tile_y(Y))) -> composite.pixel_events(S, Ix, Evs, frame(E), X, Y) ; array.at(pixels(E), I) ).

def composite.recomposed :: sprite_composite -> sprite -> u64 -> sprite_composite.
composite.recomposed(E, S, G) :=
    Ix is composite.cel_index(S),
    Evs is composite.events(S),
    SpriteComposite(branch(E), frame(E), size(E),
                    array.tabulate(width(size(S)) * height(size(S)), I, composite.repixel(S, Ix, Evs, E, I)),
                    set.empty(), G + 1,
                    ( revision(E) == G -> composite.tile_rect(size(E), dirty(E)) ; composite.size_rect(size(E)) )).

def composite.reusable :: sprite_composite -> id(branch) -> sprite -> id(frame) -> bool.
composite.reusable(E, B, S, Fr) := branch(E) == B and frame(E) == Fr and size(E) == size(S).

def composite.with_frame :: sprite -> option(id(frame)) -> option((sprite, id(frame))).
composite.with_frame(S, OF) :=
    case(OF, [ None() => None(), Some(F) => ( map.has(frames(S), F) -> Some((S, F)) ; None() ) ]).

def composite.target_in :: option(document) -> active_selection -> option((sprite, id(frame))).
composite.target_in(OD, A) :=
    case(OD, [ None() => None()
             , Some(Doc) => case(sprite(A),
                                 [ None() => None()
                                 , Some(Sp) => case(map.find(sprites(Doc), Sp), [ None() => None(), Some(X) => composite.with_frame(X, frame(A)) ]) ]) ]).

def composite.target :: app_state -> id(document) -> option((sprite, id(frame))).
composite.target(State, D) :=
    case(open_document.lookup(State, D),
         [ None() => None()
         , Some(Od) => case(map.find(active(session(State)), D),
                            [ None() => None()
                            , Some(A) => composite.target_in(view.branch_document(State, D, branch(Od)), A) ]) ]).

def composite.put :: map(composite_key, sprite_composite) -> (map(composite_key, sprite_composite), u64) -> id(document) -> id(branch) -> sprite -> id(frame) -> (map(composite_key, sprite_composite), u64).
composite.put(Old, Acc, D, B, S, Fr) :=
    K is CompositeKey(D, id(S)),
    G is snd(Acc),
    case(map.find(Old, K),
         [ None() => (map.insert(fst(Acc), K, composite.built(B, S, Fr, G + 1)), G + 1)
         , Some(E) => ( composite.reusable(E, B, S, Fr)
                        -> ( set.size(dirty(E)) == 0
                             -> (map.insert(fst(Acc), K, E), G)
                             ; (map.insert(fst(Acc), K, composite.recomposed(E, S, G)), G + 1) )
                        ; (map.insert(fst(Acc), K, composite.built(B, S, Fr, G + 1)), G + 1) ) ]).

def composite.refresh_step :: app_state -> map(composite_key, sprite_composite) -> (map(composite_key, sprite_composite), u64) -> id(document) -> (map(composite_key, sprite_composite), u64).
composite.refresh_step(State, Old, Acc, D) :=
    case(composite.target(State, D),
         [ None() => Acc
         , Some(T) => case(open_document.lookup(State, D),
                           [ None() => Acc
                           , Some(Od) => composite.put(Old, Acc, D, branch(Od), fst(T), snd(T)) ]) ]).

def composite.refresh :: app_state -> app_state.
composite.refresh(State) :=
    Dv is derived(State),
    Acc is array.fold(composite.refresh_step(State, composites(Dv)), (map.empty(), composite_revision(Dv)), map.keys(documents(session(State)))),
    app_state.with_derived(State, derived_store.with_composites(Dv, fst(Acc), snd(Acc))).

def composite.shown :: derived_store -> id(document) -> sprite -> option(id(frame)) -> option(sprite_composite).
composite.shown(Dv, D, S, OF) :=
    K is CompositeKey(D, id(S)),
    case(OF, [ None() => None()
             , Some(Fr) => case(map.find(composites(Dv), K),
                                [ None() => None()
                                , Some(E) => ( frame(E) == Fr and size(E) == size(S) -> Some(E) ; None() ) ]) ]).
```

The criteria of REQ-PERF-067 read two more definitions. `composite.consistent(State)` holds when the composites are
exactly those `composite.refresh` would keep, each with no marked tile and with the pixels of `composite.full`.
`composite.damage_holds(Before, After)` holds when every composite of `After` whose revision is also in `Before` has the same
key and pixels there, and every composite of `After` whose revision minus one is a composite of `Before` of the same size
has that composite's pixels outside its damage (a host holds a canvas by its id, not by its document, so the rule is
stated for any key; a composite built anew has the whole sprite as its damage and meets it trivially).

```noema composite.criteria
def composite.entry_ok :: app_state -> id(document) -> bool.
composite.entry_ok(State, D) :=
    case(composite.target(State, D),
         [ None() => true
         , Some(T) => composite.entry_is(composites(derived(State)), CompositeKey(D, id(fst(T))),
                                         branch(map.get(documents(session(State)), D)), fst(T), snd(T)) ]).

def composite.entry_is :: map(composite_key, sprite_composite) -> composite_key -> id(branch) -> sprite -> id(frame) -> bool.
composite.entry_is(M, K, B, S, Fr) :=
    map.has(M, K) and composite.reusable(map.get(M, K), B, S, Fr)
    and set.size(dirty(map.get(M, K))) == 0 and pixels(map.get(M, K)) == composite.full(S, Fr).

def composite.wanted :: app_state -> int -> id(document) -> int.
composite.wanted(State, N, D) := case(composite.target(State, D), [ None() => N, Some(_) => N + 1 ]).

def composite.consistent :: app_state -> bool.
composite.consistent(State) :=
    Ds is map.keys(documents(session(State))),
    array.len(array.filter(composite.entry_ok(State), Ds)) == array.len(Ds)
    and map.size(composites(derived(State))) == array.fold(composite.wanted(State), 0, Ds).

def composite.outside_same :: sprite_composite -> sprite_composite -> int -> bool.
composite.outside_same(E1, E2, I) :=
    X is I rem width(size(E2)),
    Y is I / width(size(E2)),
    ( X >= composite.rx(damage(E2)) and X < composite.rx(damage(E2)) + composite.rw(damage(E2))
      and Y >= composite.ry(damage(E2)) and Y < composite.ry(damage(E2)) + composite.rh(damage(E2)) )
    or array.at(pixels(E1), I) == array.at(pixels(E2), I).

def composite.pair_ok :: map(composite_key, sprite_composite) -> composite_key -> sprite_composite -> composite_key -> bool.
composite.pair_ok(Before, K2, E2, K1) :=
    E1 is map.get(Before, K1),
    ( revision(E1) == revision(E2) -> K1 == K2 and pixels(E1) == pixels(E2)
    ; revision(E1) + 1 == revision(E2) and size(E1) == size(E2)
      -> array.len(array.filter(composite.outside_same(E1, E2), array.tabulate(array.len(pixels(E2)), I, I))) == array.len(pixels(E2))
    ; true ).

def composite.after_ok :: map(composite_key, sprite_composite) -> map(composite_key, sprite_composite) -> composite_key -> bool.
composite.after_ok(Before, After, K2) :=
    Ks is map.keys(Before),
    array.len(array.filter(composite.pair_ok(Before, K2, map.get(After, K2)), Ks)) == array.len(Ks).

def composite.damage_holds :: app_state -> app_state -> bool.
composite.damage_holds(Before, After) :=
    Ks is map.keys(composites(derived(After))),
    array.len(array.filter(composite.after_ok(composites(derived(Before)), composites(derived(After))), Ks)) == array.len(Ks).
```

## 6. Requirements

### REQ-ARCH-090 — Derived entries are immutable and content keyed
- **Statement:** A `DerivedEntry` is never modified after insertion, and its key is the content hash of its request.
- **Priority:** must

#### AC-ARCH-090.1 — Re-insertion is a no-op
- **Criterion:** Inserting the same key twice leaves `store` equal (canonical hash) to a single insertion. 10 000 random inputs, zero differences.
- **Verification:** property (TEST-ARCH-090)
- **Class:** exact

```formal
statement := all(C, derived_insert_case,
        holds(store.canonical_hash(store.after_insert(store.after_insert(store(C), key(C), entry(C), pinned(C)), key(C), entry(C), pinned(C)))
              == store.canonical_hash(store.after_insert(store(C), key(C), entry(C), pinned(C))))).
evidence := sampled(gen.DerivedInsertCase, 10000).
```

### REQ-ARCH-091 — Budget holds after every transition
- **Statement:** After every transition `derived.total_bytes <= policy.max_bytes`, and no active job's input is evicted.
- **Priority:** must

#### AC-ARCH-091.1 — Budget invariant under random use
- **Criterion:** Over the property sequences of TEST-ARCH-012, zero transitions leave `total_bytes > max_bytes` unless the insertion was refused under §2 step 4, which is counted and must equal the number of pinned-only overflows in the run.
- **Verification:** property (TEST-ARCH-091)
- **Class:** exact

```formal
statement := all(R, command_sequence,
        holds(store.unexcused_overflows(R) == 0
              and store.step4_refusal_count(R) == store.pinned_overflow_count(R))).
evidence := sampled(gen.CommandSequence(20), 10000).
```

#### AC-ARCH-091.3 — An output above the budget is delivered once
- **Criterion:** A `Compile` job with `policy.max_bytes = 4 096` returns a spilled output of 8 192 bytes: `store_insert` returns `Refused`, `derived` is byte-identical to its value before the result, the job is `Done`, the owner handler of `Compile` receives the `JobResult` (`content_hash`, `len = 8 192`) exactly once, and a repeated `cmd:effect.result` for the same id returns `err:effect.unknown_effect` and delivers nothing. 100 of 100 cases.
- **Verification:** unit (TEST-ARCH-091)
- **Class:** exact

```formal
statement := all(C, compile_overbudget_case,
        holds(policy.max_bytes(state(C)) == 4096 and array.len(spilled_output(C)) == 8192)
        => holds(store_insert(state(C), spilled_output(C)) == Refused()
                 and derived(arch.state_after_result(C)) == derived(state(C))
                 and job.status(arch.state_after_result(C), job_id(C)) == Done()
                 and arch.owner_deliveries(C, job_id(C)) == [JobResult(content_hash(spilled_output(C)), 8192)]
                 and cmd:effect.result(arch.state_after_result(C), arch.repeat_of(C)) == Err("effect.unknown_effect")
                 and arch.deliveries_after_repeat(C) == 0)).
evidence := sampled(gen.CompileOverbudgetCase, 100).
```

#### AC-ARCH-091.2 — Pinned inputs survive eviction
- **Criterion:** With a `Queued` job whose `ByHash` input is the oldest entry in a full store, inserting a new entry evicts other entries and never the pinned one; a store whose only entries are pinned refuses the insertion. 1000 random cases, zero violations.
- **Verification:** property (TEST-ARCH-091)
- **Class:** exact

```formal
statement := all(C, store_pinned_case,
            holds(arch.pinned_input_is_oldest_in_full_store(C))
            => holds(store.contains(store.after_insert(store(C), key(C), entry(C), pinned(C)), arch.pinned_key(C))))
        & all(C, store_all_pinned_case,
            holds(store.all_entries_pinned(store(C)) and store.total_bytes(store(C)) + bytes(entry(C)) > store.max_bytes(store(C)))
            => holds(store.insert_outcome(store(C), key(C), entry(C), pinned(C)) == Refused())).
evidence := [sampled(gen.StorePinnedCase, 1000), sampled(gen.StoreAllPinnedCase, 1000)].
```

### REQ-ARCH-092 — Eviction is deterministic
- **Statement:** Given equal stores and policies, `evict` removes the same entries in the same order on every platform.
- **Priority:** must

#### AC-ARCH-092.1 — Same victims
- **Criterion:** For 1000 random stores with forced eviction, the removed key sequence is identical across native and wasm runs of the same corpus. Zero differences.
- **Verification:** conformance (TEST-ARCH-092)
- **Class:** exact

```test
kind := conformance.
given := [generated(1000, forced_eviction_store), native_build, wasm32_build].
reference := native_build.
tolerance := exact.
expect := [differing_cases == 0, removed_key_sequence_native == removed_key_sequence_wasm32].
```

### REQ-ARCH-093 — Incremental regeneration is by key
- **Statement:** A request whose canonical input is unchanged is served from the store (`memo_lookup` returns `Hit`); a changed input is recomputed. No dependency bookkeeping exists.
- **Priority:** must

#### AC-ARCH-093.2 — One cache-key formula and its vectors
- **Criterion:** For the two rows of the vector `V-CACHE-KEY` (§1.1), `memo_key` equals the key of the file `vectors/cache-key.tsv`, `memo_lookup` puts the same bytes into `JobRequest.cache_key`, and the `JobRecord.cache_key` inserted by transition.md §2.3 step 2a equals it. Two of two rows, native and wasm32, zero differences.
- **Verification:** conformance (TEST-ARCH-138)
- **Class:** exact

```test
kind := conformance.
given := [vector_rows("V-CACHE-KEY", 2), native_build, wasm32_build].
reference := vector_file("vectors/cache-key.tsv").
tolerance := exact.
expect := [memo_key_matches_file_rows == 2, lookup_cache_key_rows == 2, transition_record_key_rows == 2, differing_rows == 0].
```

#### AC-ARCH-093.1 — Unchanged input is a hit
- **Criterion:** Running the same generator request twice performs zero job steps on the second run (counted by the job pool). Zero exceptions over 100 requests.
- **Verification:** integration (TEST-ARCH-093)
- **Class:** exact

```test
kind := integration.
given := [generated(100, generator_request)].
do := [run(request), run(request)].
expect := [second_run_job_steps == 0, exceptions == 0].
```

### REQ-ARCH-127 — A lookup verifies the output hash and a mismatch is a miss
- **Statement:** Every `DerivedEntry` carries `output_hash`, the plain `blake3::hash` of its output, set by the writer; every lookup verifies it, and a mismatch is a miss that is recorded as the diagnostic `store.derived_corrupt` and is never an error and never a change of a head, revision or document value.
- **Priority:** must

#### AC-ARCH-127.1 — A seeded corruption is detected and recomputed
- **Criterion:** For 1000 derived entries in which one byte of one stored output is flipped while the key and `output_hash` are unchanged, `memo_lookup` returns `Corrupt`, the entry is absent after `store_discard`, `total_bytes` equals the sum of the remaining entries, exactly one `DiagRecord` with `code = "store.derived_corrupt"` and the corrupted key is appended, the recomputed output equals the original byte for byte, and the canonical hash of `project` is unchanged. Zero violations.
- **Verification:** property (TEST-ARCH-137)
- **Class:** exact

```formal
statement := all(C, derived_corruption_case,
        holds(memo.is_corrupt(C)
              and (\+ store.contains(store.discard(store(C), key(C)), key(C)))
              and store.total_bytes(store.discard(store(C), key(C))) == store.entry_bytes_sum(store.discard(store(C), key(C)))
              and array.length(diag.with_code(diag.appended(C), "store.derived_corrupt")) == 1
              and diag.corrupt_key(C) == key(C)
              and memo.recomputed_output(C) == memo.original_output(C)
              and project_scope.hash(project_after_lookup(C)) == project_scope.hash(project(C)))).
evidence := sampled(gen.CorruptedDerivedEntry, 1000).
```

#### AC-ARCH-127.2 — Unmodified entries verify
- **Criterion:** For 10 000 random entries built by the writer, `verify_entry` returns true and `memo_lookup` returns `Hit`; for entries whose `output_hash` field alone is changed, `verify_entry` returns false. Zero exceptions.
- **Verification:** property (TEST-ARCH-137)
- **Class:** exact

```formal
statement := all(E, derived_entry,
        holds(verify_entry(E) == true and memo.lookup_is_hit(E)
              and verify_entry(derived_entry.with_output_hash_changed(E)) == false)).
evidence := sampled(gen.WrittenDerivedEntry, 10000).
```

## 7. Invariants

The store invariants are INV-ARCH-004 (entries immutable) and INV-ARCH-005 (`total_bytes` is the sum of
entry sizes), both defined in [state-model.md](state-model.md) §6.

## 8. Platform, security, testing

- Platform: the store is pure data and identical across targets for identical states. The budget is part of the
  state (ADR-0117), so the same state, with the same policy, gives the same result on every target. Each profile
  of §4.2 sets its own value.
- Security: keys are hashes of canonical bytes; they never contain a file path or secret. A cache file (PER) is never trusted without re-hashing its content.
- Testing: TEST-ARCH-090 to TEST-ARCH-093 and TEST-ARCH-137 in [tests.md](tests.md).

## 9. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-090 to REQ-ARCH-093 and REQ-ARCH-127 in §6.

## 10. References

- BLAKE3 specification: https://github.com/BLAKE3-team/BLAKE3 (the plain `blake3::hash` of keys; derive-key mode is not used here).
