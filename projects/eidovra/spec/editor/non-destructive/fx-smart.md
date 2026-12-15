# FX: clone layers and smart objects

Owner: EDIT. Identifiers: REQ-EDIT-140 to REQ-EDIT-142, TEST-EDIT-140 to TEST-EDIT-142, INV-EDIT-140 to INV-EDIT-142. Decisions: ADR-1355, ADR-1356. Command namespace `smart` (request to ARCH for `contracts.md` §9.1). The stack, mask and transform of these layers are those of `fx-model.md`, `fx-masks.md` and `fx-transform.md`; their conversion to pixels is `cmd:fx.bake` (`fx-bake.md`).

Reference behaviour (own terms): Photoshop smart objects (embedded and linked), Krita clone layers, Figma component instances.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.smart_clones_per_source_max` | `256` | clone layers of one source | `REQ-EDIT-140` |
| `limit.smart_nesting_max` | `8` | smart objects inside smart objects | `REQ-EDIT-141` |
| `limit.smart_link_locator_max` | `1024` | bytes of a link locator | `REQ-EDIT-142` |
| `limit.smart_link_bytes_max` | `67108864` | bytes of one linked file | `REQ-EDIT-142` |
| `limit.smart_instances_per_sprite_max` | `1024` | smart layers | `REQ-EDIT-141` |

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-EDIT-140 | Clone layers that stay synchronised with their source |
| Requirement | REQ-EDIT-141 | Embedded smart objects: shared content, instances, frame mapping |
| Requirement | REQ-EDIT-142 | Externally linked smart objects: link, refresh, relink, embed |
| Invariant | INV-EDIT-140 | The content reference graph is acyclic |
| Invariant | INV-EDIT-141 | Evaluation never reads a file |
| Invariant | INV-EDIT-142 | A broken reference never deletes data |
| Command | `cmd:smart.clone_create`, `cmd:smart.clone_set`, `cmd:smart.create`, `cmd:smart.duplicate`, `cmd:smart.set_frame_map`, `cmd:smart.link_create`, `cmd:smart.link_refresh`, `cmd:smart.link_relink`, `cmd:smart.embed` | §4 |
| Query | `qry:smart.status`, `qry:smart.usage` | §5 |

## 2. Data structures

### type:FxContent

- **Owner:** EDIT

The content of the layer kinds that have no cel pixels of their own (the field `FxLayerState.content`). The layer kind marks which variant is held: `Clone`, `Smart`, `Vector`, `Text`; a layer of kind `Adjustment` has `None` and no source (`fx-model.md` §3).

```rust
pub enum FxContent {
    Clone(CloneContent),
    Smart(SmartContent),
    Vector(VectorDoc),   // fx-vector.md §2
    Text(TextDoc),       // fx-vector.md §2
}
```

### type:CloneContent

- **Owner:** EDIT

```rust
pub struct CloneContent {
    pub source: Id<Layer>,          // a layer of the same sprite; never the layer itself and never a descendant of a group that holds the clone through a clone chain (INV-EDIT-140)
    pub include: CloneInclude,
    pub status: CloneStatus,        // derived, never stored: Live | Broken
}
pub enum CloneInclude {
    Source,           // the source layer's source pixels (cels, or its rendered content)
    SourceAndStack,   // after the source's transform, crop and stack, before its corrections and mask
    Evaluated,        // the source's final evaluated output (step 5 of fx-model.md §3, its mask included)
}
```

### type:SmartName

- **Owner:** EDIT

```rust
pub struct SmartName(pub SmolStr);   // 1..=64 Unicode scalar values, no control characters
```

### type:CloneStatus

- **Owner:** EDIT

```rust
pub enum CloneStatus { Live, Broken }   // derived, never stored: Live while the clone source resolves
```

### type:SmartContent

- **Owner:** EDIT

```rust
pub struct SmartContent {
    pub content: SmartRef,
    pub frame_map: FrameMap,
    pub name: Option<SmartName>,    // 1..=64 scalar values; the display name of the object
}
pub enum SmartRef {
    Embedded { sprite: Id<Sprite> },       // a sprite of the same document; any sprite can be content, it is edited in its own tab
    Linked(LinkRef),
}
pub struct LinkRef {
    pub locator: LinkLocator,
    pub hash: ContentHash,                 // BLAKE3-256 of the cached bytes
    pub cache: SmartCacheId,               // the object-store blob holding those bytes and their decoded flattened frames
    pub imported_at: Timestamp,            // metadata only
}
pub enum LinkLocator {
    ProjectRelative(SmolStr),              // a `/`-separated path under the project directory; no `..`, no absolute path, <= limit.smart_link_locator_max bytes
    Url(SmolStr),                          // https only; fetched by the host adapter under the network capability
}
pub struct SmartCacheId(pub ContentHash);
pub enum FrameMap {
    Fixed { frame: u32 },                                     // always this content frame
    Sync { offset: i32, rate_permille: u16, mode: LoopMode }, // content frame from the host frame index
    Time { offset_us: i64, rate_permille: u16, mode: LoopMode }, // content frame from the host time in microseconds and the content's frame durations
}
pub enum LoopMode { Loop, PingPong, Hold }
```

`SmartRef::Linked` content is a flattened picture sequence (a `.pixel-editor`, `.ase`, `.gif`, `.png` or sprite-sheet file imported by the ASE import functions of `editor/pixel-editor/formats/`): the cache holds the per-frame flattened `PixelBuffer`s, the frame durations and the palette, so evaluation reads only the cache (INV-EDIT-141).

## 3. Rules

### 3.1 Clones

1. A clone layer shows, at each frame, the stage of its source named by `include`, evaluated at the same frame. The clone's own transform, crop, stack, mask and clip apply after it, so a clone can be shifted, tinted, outlined or masked without touching the source.
2. Editing the source (its cels, vector or text content, stack, transform or mask, according to `include`) changes every clone on the next evaluation; the clone stores no pixels (`INV-EDIT-141`, `fx-model.md` INV-EDIT-101). Drawing on a clone with a draw tool targets its `corrections` cel, never the source (`fx-bake.md` §3); the user chooses "Edit source" to draw into the source layer instead.
3. A clone of a clone is allowed; the chain, with every other reference of this file, must be acyclic and at most `limit.smart_nesting_max` deep (`err:smart.cycle`, `err:smart.nesting_exceeded`).
4. `cmd:smart.clone_create` fails when the source already has `limit.smart_clones_per_source_max` clones (`err:smart.clone_limit`).
5. When the source layer is deleted, each clone becomes `Broken`: it keeps its `source` id, evaluates to nothing, and `qry:smart.status` reports it. No clone is deleted and no pixel is lost (INV-EDIT-142); undoing the deletion revives it. Re-pointing a broken clone is `cmd:smart.clone_set`; making a clone independent is `cmd:fx.bake` on the clone layer with `into: InPlace` (it becomes an Image layer with the evaluated pixels).
6. A clone is a layer of kind `Clone`; it is created at the placement given, above its source by default.

### 3.2 Embedded smart objects

1. The content sprite is any sprite of the same document (`Document.sprites`), found by id. The smart layer shows the flattened content frame selected by `frame_map` (the frame's visible layers composited with their own stacks, masks and clips; `raster/compositing.md` §8.5).
2. Many smart layers can share one content sprite (instances). Editing the content sprite changes every instance. Each instance has its own transform, crop, stack, mask, clip and frame map. `cmd:smart.duplicate` with `mode: Instance` creates another instance; `mode: Independent` first copies the content sprite (a new sprite id) and points the copy at it.
3. `cmd:smart.create` turns the given layers into a new content sprite (copying their layers, cels, stacks and masks with their relative order) and replaces them by one smart layer at the position of the topmost; the source layers are removed from the sprite (this is an edit, undone by one undo) unless `keep_source: true`.
4. **Frame mapping.** For `Fixed { frame }`, content frame `min(frame, n-1)`. For `Sync { offset, rate_permille, mode }` with host frame index `h` and `n` content frames: `k = floor((h + offset) * rate_permille / 1000)` using floor division on integers, then `Loop`: `k mod n`; `PingPong`: with `period = 2n - 2` (1 when `n = 1`), `r = k mod period` and the frame is `r` when `r < n` and `period - r` otherwise; `Hold`: `clamp(k, 0, n - 1)`. `Time` is the same with `h` replaced by the content frame index whose cumulative duration interval contains `((host_time_us + offset_us) * rate_permille / 1000)` modulo the content's total duration for `Loop`, mirrored for `PingPong`, clamped for `Hold`. `FrameMap` parameters are keyframeable (`FxParamTarget::SmartFrame`); independent looping of nested animations is this mapping, one per instance.
5. A content sprite that contains smart layers that reach this sprite again is refused (`err:smart.cycle`). Deleting a content sprite with instances leaves them `Broken` (INV-EDIT-142).
6. "Edit contents" is `cmd:document.activate` with the content sprite's id (UI opens it in its own tab); the instances update on the next evaluation after each content edit; the layer panel shows an instance badge.

### 3.3 Linked smart objects

1. `cmd:smart.link_create` receives the bytes of the file read by the boundary adapter (the UI, CLI, SDK or MCP host reads the file; the core never touches files, ADR-1356), decodes them with the ASE import functions, stores the bytes and the decoded frames in the object store under their BLAKE3-256 hash, and creates a smart layer whose `LinkRef.hash` is that hash. The same bytes imported twice share one cache entry.
2. `cmd:smart.link_refresh` takes the current bytes of the file; if the hash is equal nothing changes (`changed: false`); otherwise the cache and `hash` are replaced and every instance evaluates the new content on the next evaluation. The previous cache entry stays in the store until `cmd:project.compact`, so undo restores it.
3. A missing or unreadable file never blocks evaluation: the cache is used and `qry:smart.status` reports `Stale` (file hash differs), `Missing` or `Current`; an automatic refresh on file change is a host setting (`editor.smart_auto_refresh`, off by default) that issues `cmd:smart.link_refresh` itself.
4. `cmd:smart.link_relink` changes the locator and imports the new bytes; instances keep their transforms and stacks. `cmd:smart.embed` converts a linked object into an embedded one: a new content sprite is created from the cached frames (one Image layer per file layer where the file has layers, otherwise one layer), the link is dropped.
5. A locator that is absolute, that contains `..`, a backslash or a NUL, or whose scheme is not `https`, is `err:smart.locator_invalid` (SEC: no path outside the project is addressed; a user who wants a file elsewhere imports it). A file larger than `limit.smart_link_bytes_max` is `err:smart.link_too_large`. A file the ASE import cannot decode is `err:smart.link_undecodable` with the import's code in the details.
6. **Export.** Linked and embedded content is flattened on export; exports of the `.pixel-editor` format report the loss (the smart layer is exported as an Image layer with the evaluated cels) in the export report, never silently (`fx-bake.md` §4).

## 4. Commands

### cmd:smart.clone_create — Create a clone layer

- **Satisfies:** REQ-EDIT-140
- **Payload:** `SmartCloneCreate { document: Id<Document>, sprite: Id<Sprite>, source: Id<Layer>, placement: LayerPlacement, include: CloneInclude, name: LayerName }`
- **Result:** `LayerReceipt` of the new layer of kind `Clone`.
- **Errors:** err:layer.not_found, err:layer.invalid_placement, err:layer.limit_exceeded, err:smart.clone_limit, err:smart.cycle, err:smart.nesting_exceeded, err:validate.id_exhausted
- **Undo:** One entry; undo removes the layer.
- **Surfaces:** `ui:menu.layer.clone` and `ui:panel.fx_smart` "New clone"; MCP `smart_clone_create`; CLI `eidovra smart clone`.

### cmd:smart.clone_set — Re-point or retarget a clone

- **Satisfies:** REQ-EDIT-140
- **Payload:** `SmartCloneSet { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, source: Option<Id<Layer>>, include: Option<CloneInclude> }`
- **Result:** `LayerReceipt`.
- **Errors:** err:layer.not_found, err:smart.not_a_clone, err:smart.cycle, err:smart.nesting_exceeded, err:smart.clone_limit
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_smart` source and "Include" menus; MCP `smart_clone_set`; CLI `eidovra smart clone-set`.

### cmd:smart.create — Convert layers into an embedded smart object

- **Satisfies:** REQ-EDIT-141
- **Payload:** `SmartCreate { document: Id<Document>, sprite: Id<Sprite>, layers: Vec<Id<Layer>>, name: SpriteName, keep_source: bool }`
- **Result:** `SmartReceipt { layer: Id<Layer>, content: Id<Sprite> }`.
- **Errors:** err:layer.not_found, err:smart.empty_selection, err:smart.instance_limit, err:layer.limit_exceeded, err:sprite.invalid_size, err:validate.id_exhausted
- **Undo:** One entry (restores the layers and removes the sprite and the smart layer).
- **Surfaces:** `ui:menu.layer.convert_to_smart_object`, `ui:panel.fx_smart` "Convert to smart object"; MCP `smart_create`; CLI `eidovra smart create`.

### cmd:smart.duplicate — Duplicate a smart object

- **Satisfies:** REQ-EDIT-141
- **Payload:** `SmartDuplicate { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, mode: DuplicateMode }`; `DuplicateMode` is `Instance` or `Independent`.
- **Result:** `SmartReceipt`.
- **Errors:** err:layer.not_found, err:smart.not_smart, err:smart.instance_limit, err:smart.cycle, err:validate.id_exhausted
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_smart` "New instance", "Make independent copy"; MCP `smart_duplicate`; CLI `eidovra smart duplicate`.

### cmd:smart.set_frame_map — Set the frame mapping of an instance

- **Satisfies:** REQ-EDIT-141
- **Payload:** `SmartSetFrameMap { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame_map: FrameMap }`
- **Result:** `SmartReceipt`.
- **Errors:** err:layer.not_found, err:smart.not_smart, err:fx.invalid_param
- **Undo:** One entry (drags coalesce).
- **Surfaces:** `ui:panel.fx_smart` frame mapping controls; MCP `smart_set_frame_map`; CLI `eidovra smart frame-map`.

### cmd:smart.link_create — Create a linked smart object

- **Satisfies:** REQ-EDIT-142
- **Payload:** `SmartLinkCreate { document: Id<Document>, sprite: Id<Sprite>, locator: LinkLocator, bytes: Vec<u8>, placement: LayerPlacement, name: LayerName }`
- **Result:** `SmartReceipt` (`content` is the id of the smart cache, shown as `None` for the sprite).
- **Errors:** err:layer.invalid_placement, err:layer.limit_exceeded, err:smart.locator_invalid, err:smart.link_too_large, err:smart.link_undecodable, err:smart.instance_limit, err:validate.id_exhausted
- **Undo:** One entry.
- **Surfaces:** `ui:menu.file.place_linked`, `ui:panel.fx_smart` "Place linked file"; MCP `smart_link_create`; CLI `eidovra smart link`.

### cmd:smart.link_refresh — Re-read a linked file

- **Satisfies:** REQ-EDIT-142
- **Payload:** `SmartLinkRefresh { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, bytes: Vec<u8> }`
- **Result:** `LinkReceipt { changed: bool, hash: ContentHash }`.
- **Errors:** err:layer.not_found, err:smart.not_linked, err:smart.link_too_large, err:smart.link_undecodable
- **Undo:** One entry (none when `changed` is false: the command then records no history entry).
- **Surfaces:** `ui:panel.fx_smart` "Refresh"; MCP `smart_link_refresh`; CLI `eidovra smart refresh`.

### cmd:smart.link_relink — Point a link at another file

- **Satisfies:** REQ-EDIT-142
- **Payload:** `SmartLinkRelink { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, locator: LinkLocator, bytes: Vec<u8> }`
- **Result:** `LinkReceipt`.
- **Errors:** err:layer.not_found, err:smart.not_linked, err:smart.locator_invalid, err:smart.link_too_large, err:smart.link_undecodable
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_smart` "Relink"; MCP `smart_link_relink`; CLI `eidovra smart relink`.

### cmd:smart.embed — Convert a linked object into an embedded one

- **Satisfies:** REQ-EDIT-142
- **Payload:** `SmartEmbed { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, name: SpriteName }`
- **Result:** `SmartReceipt`.
- **Errors:** err:layer.not_found, err:smart.not_linked, err:validate.id_exhausted
- **Undo:** One entry.
- **Surfaces:** `ui:panel.fx_smart` "Embed"; MCP `smart_embed`; CLI `eidovra smart embed`.

## 5. Queries

### qry:smart.status — Status of a clone or a smart object

- **Satisfies:** REQ-EDIT-140, REQ-EDIT-142
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer> }`
- **Result:** `SmartStatus { kind: SmartStatusKind, broken: bool, link: Option<LinkStatus>, instances: u32, frame: Option<u32> }`; `LinkStatus` is `Current`, `Stale` or `Missing`; `frame` is the content frame at the active frame.
- **Errors:** err:layer.not_found, err:smart.not_smart

### qry:smart.usage — Instances and clones of a source

- **Satisfies:** REQ-EDIT-140, REQ-EDIT-141
- **Parameters:** `{ document: Id<Document>, sprite: Option<Id<Sprite>>, layer: Option<Id<Layer>> }`; either a content sprite (all its instances) or a source layer (all its clones).
- **Result:** `Vec<UsageRow { layer: Id<Layer>, sprite: Id<Sprite>, kind: SmartStatusKind }>` ordered by sprite id then layer id.
- **Errors:** err:document.not_found, err:layer.not_found

## 6. Requirements

### REQ-EDIT-140 — Clone layers
- **Statement:** A clone layer follows §3.1: it shows its source's stage at the same frame, stores no pixels, updates with the source, has its own transform, stack, mask and clip, refuses cycles, survives source deletion as `Broken`, and becomes independent only through an explicit bake.
- **Priority:** must

#### AC-EDIT-140.1 — Synchronised with the source
- **Criterion:** For 300 random sprites with a clone of each `CloneInclude`, after each of 20 random edits of the source's cels, stack or mask the clone's evaluation equals the source stage of its `include` passed through the clone's own state, and the clone's stored size is independent of the source's pixel count.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, edit.smart_clone_case,
        holds(smart.clone_hash(S) == smart.reference_clone_hash(S)) & holds(smart.clone_stored_bytes(S) =< smart.clone_bytes_bound())).
evidence := sampled(gen.SmartCloneCase, 300).
```

#### AC-EDIT-140.2 — Cycles, limit and source deletion
- **Criterion:** Pointing a clone at itself or at a clone of itself through 1 to 7 links is `err:smart.cycle`; the 257th clone of one source is `err:smart.clone_limit`; deleting the source makes each clone `Broken` with its `source` unchanged and no pixel and no layer lost, and undoing the deletion makes them `Live`; baking a clone in place gives an Image layer whose cels equal the clone's evaluation.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(smart.self_clone_code() == Err("smart.cycle")) & holds(smart.clone_limit_code() == Err("smart.clone_limit"))
        & holds(smart.delete_source_marks_broken()) & holds(smart.undo_revives()) & holds(smart.bake_in_place_equals_evaluation()).
evidence := [concrete, concrete, concrete, concrete, concrete].
```

### REQ-EDIT-141 — Embedded smart objects
- **Statement:** An embedded smart object follows §3.2: one content sprite is shared by instances, each instance has its own transform, stack, mask and frame mapping, the frame mapping is the function of §3.2 rule 4, and content edits reach every instance.
- **Priority:** must

#### AC-EDIT-141.1 — Frame mapping function
- **Criterion:** For 1,000 random `FrameMap` values, content lengths 1 to 64 and host frame indices 0 to 10,000, the content frame equals the reference of §3.2 rule 4 for `Fixed`, `Sync` (`Loop`, `PingPong`, `Hold`) and `Time`, is always below the content length, and for `Loop` is periodic with the content length when `rate_permille` is 1000 and `offset` is 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, edit.smart_frame_map_case,
        holds(smart.content_frame(M) == smart.reference_content_frame(M)) & holds(smart.content_frame(M) < content_len(M))).
evidence := sampled(gen.SmartFrameMapCase, 1000).
```

#### AC-EDIT-141.2 — Shared content, independent instances
- **Criterion:** For 200 random documents with 2 to 6 instances of one content sprite, a content edit changes every instance's evaluation (each equals the reference of its own state over the new content) and no instance's own state; `mode: Independent` copies the content so that a later edit of the original does not change the copy; `smart.create` followed by one undo restores the exact layer tree and cels.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, edit.smart_instance_case,
        holds(smart.instances_follow_content(D)) & holds(smart.independent_copy_unchanged(D)) & holds(smart.create_undo_restores(D))).
evidence := sampled(gen.SmartInstanceCase, 200).
```

#### AC-EDIT-141.3 — Nesting and content cycles
- **Criterion:** A content sprite that contains an instance of itself, directly or through 1 to 7 further sprites, is `err:smart.cycle`; a ninth level of nesting is `err:smart.nesting_exceeded`; deleting a content sprite leaves its instances `Broken` and evaluating to nothing, without error.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(smart.content_cycle_code() == Err("smart.cycle")) & holds(smart.nesting_code() == Err("smart.nesting_exceeded")) & holds(smart.delete_content_marks_broken()).
evidence := [concrete, concrete, concrete].
```

### REQ-EDIT-142 — Linked smart objects
- **Statement:** A linked smart object follows §3.3: content is cached by hash, evaluation never reads a file, a refresh changes the cache only when the hash differs, relink and embed keep the instance state, and unsafe locators and oversized or undecodable files are refused.
- **Priority:** must

#### AC-EDIT-142.1 — Hash-addressed cache and idempotent refresh
- **Criterion:** For 200 random files, `smart.link_create` stores the bytes under their BLAKE3-256 hash; `smart.link_refresh` with the same bytes returns `changed: false` and adds no history entry; with different bytes returns `changed: true`, and undo restores the previous hash and frames exactly; evaluating after the file is deleted equals the evaluation before.
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, edit.smart_link_case,
        holds(smart.cache_key(F) == blake3(bytes(F))) & holds(smart.refresh_same_changed(F) == false) & holds(smart.refresh_same_entries(F) == 0)
        & holds(smart.refresh_undo_restores(F)) & holds(smart.eval_without_file_hash(F) == smart.eval_with_file_hash(F))).
evidence := sampled(gen.SmartLinkCase, 200).
```

#### AC-EDIT-142.2 — Locators and files are validated
- **Criterion:** Each of 30 unsafe locators (absolute POSIX and Windows paths, `..` segments, backslashes, NUL, `http:` and `file:` URLs, over 1024 bytes) is `err:smart.locator_invalid`; a file of `limit.smart_link_bytes_max` plus 1 bytes is `err:smart.link_too_large`; 100 random non-image byte strings are `err:smart.link_undecodable`; none changes any state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, edit.smart_locator_case,
        holds(smart.link_create_code(L) == smart.expected_refusal_code(L)) & holds(smart.state_unchanged(L))).
evidence := sampled(gen.SmartLocatorCase, 130).
```

#### AC-EDIT-142.3 — Relink and embed keep the instance state
- **Criterion:** After `smart.link_relink` and after `smart.embed`, the layer's transform, stack, mask, clip and frame map are equal to those before, and after `smart.embed` the evaluation equals the evaluation before for every frame.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, edit.smart_link_case,
        holds(smart.state_equal_after_relink(C)) & holds(smart.state_equal_after_embed(C)) & holds(smart.eval_equal_after_embed(C))).
evidence := sampled(gen.SmartLinkCase, 200).
```

### INV-EDIT-140 — The content reference graph is acyclic
- **Statement:** The graph whose edges are clone sources, embedded content sprites, mask sources and per-effect mask sources has no cycle and no path longer than `limit.smart_nesting_max` in any stored state.
- **Verification:** property

### INV-EDIT-141 — Evaluation never reads a file
- **Statement:** `fx.evaluate` and every render read only document and object-store data; no evaluation performs file or network access.
- **Verification:** static-analysis

### INV-EDIT-142 — A broken reference never deletes data
- **Statement:** Deleting a source layer, a content sprite or a linked file leaves every clone and smart layer and its state in the document; only `cmd:layer.delete` of the layer itself removes it.
- **Verification:** property

## Tests

### TEST-EDIT-140 — Clones
- **Verifies:** AC-EDIT-140.1, AC-EDIT-140.2, INV-EDIT-140, INV-EDIT-142
- **Method:** property and unit tests.

### TEST-EDIT-141 — Embedded smart objects
- **Verifies:** AC-EDIT-141.1, AC-EDIT-141.2, AC-EDIT-141.3
- **Method:** property and unit tests against an independent frame-map reference.

### TEST-EDIT-142 — Linked smart objects
- **Verifies:** AC-EDIT-142.1, AC-EDIT-142.2, AC-EDIT-142.3, INV-EDIT-141
- **Method:** property tests with a fake file store; a static search for file access in the evaluation crates.

## Terms

- **Clone layer** (`term:clone-layer`): A layer that shows a stage of another layer of the same sprite and stores no pixels.
- **Smart object** (`term:smart-object`): A layer whose content is a whole sprite, embedded in the document or linked to a file by hash, shown through its own transform and stack.

## Generated cases of the criteria

### type:EditSmartCloneCase

- **Owner:** EDIT

```rust
pub struct EditSmartCloneCase { pub sprite: Id<Sprite>, pub source: Id<Layer>, pub include: CloneInclude, pub edits: Vec<FxCommand> }
```

### type:EditSmartFrameMapCase

- **Owner:** EDIT

```rust
pub struct EditSmartFrameMapCase { pub map: FrameMap, pub content_len: u32, pub host_frame: u32, pub host_time_us: i64 }
```

### type:EditSmartInstanceCase

- **Owner:** EDIT

```rust
pub struct EditSmartInstanceCase { pub document: Id<Document>, pub content: Id<Sprite>, pub instances: Vec<Id<Layer>> }
```

### type:EditSmartLinkCase

- **Owner:** EDIT

```rust
pub struct EditSmartLinkCase { pub bytes: Vec<u8>, pub other_bytes: Vec<u8>, pub locator: LinkLocator }
```

### type:EditSmartLocatorCase

- **Owner:** EDIT

```rust
pub struct EditSmartLocatorCase { pub locator: LinkLocator, pub bytes_len: u64 }
```
