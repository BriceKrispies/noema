# Derived content: sources, products, references, overrides, corrections, bakes

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §3 (state layers and the content-category table), §6.3, §10, §14. Related definitions this file composes and does not restate: [incremental-computation.md](incremental-computation.md) (`memo_key`, the derived store, eviction), [effects-jobs.md](effects-jobs.md) (jobs, cancellation), [state-model.md](state-model.md) (layers), `editor/non-destructive/` (override layers, anchors, reconciliation, conflicts, bake), `data-model/references.md` (reference fields and deletion policies), `animation/index.md` (the animation pipeline). Decisions: ADR-1500, ADR-1501, ADR-1502. Requirements REQ-ARCH-200 to REQ-ARCH-211; invariants INV-ARCH-020 to INV-ARCH-025.

This is the one place that says how the capabilities of the expansion brief (frame-by-frame, skeletal and procedural animation, non-destructive stacks, procedural graphs, 3D assistance, lighting and material maps, scenes, shared assets) fit together. Each of those areas defines its own data. This file defines what they all share: what is source and what is product, in what order products are computed, what invalidates them, how a reference or an override resolves, and what happens to hand-made pixels when the thing they were made over changes. Other areas reference the ids below; they do not define a second rule for the same question.

## 1. Content classes

### 1.1 Terms

- **Content class** (`term:content-class`): The role of one datum in the model; exactly one of the nine values of `ContentClass`. The class decides where the datum lives (project or derived layer), whether it is saved, and what a change to it invalidates.
- **Source** (`term:source`): A datum of class `Authored`, `Parameter`, `Correction` or `Stamp`. Sources live in the `project` layer, are saved, and are the only data an edit command writes.
- **Product** (`term:product`): A datum of class `Evaluated`, `Rendered` or `Cached`. A product is a pure function of sources and of other products, lives in the `derived` layer under its product key, is never saved as source and is always reproducible.
- **Correction** (`term:correction`): A manual edit made over a product (a pixel patch, a geometry offset, a transform delta, a surface attribute edit) and stored as source, anchored by identity to the thing it corrects. It is an EDIT override entry (`editor/non-destructive/model.md`).
- **Stage** (`term:eval-stage`): One step of the fixed evaluation order of section 3.
- **Product key** (`term:product-key`): The content hash that names a product, built from the stage, the host and the keys of the products and sources the product reads (section 4).

### type:ContentClass

- **Owner:** ARCH

```rust
pub enum ContentClass {
    Authored,    // drawn or typed by a user or by a command: cels, vertices, bones, keyframes, layer stacks, graphs, scenes
    Parameter,   // a value that drives a generator, a driver, an effect or a reference: parameters, seeds, overrides of a property
    Correction,  // a manual edit over a product, anchored by identity (EDIT override entry)
    Stamp,       // the record a bake leaves on authored data: what it was made from, and the pinned base it was made as
    Evaluated,   // a pure function of sources evaluated at a time: pose, effective parameters, resolved references, effective tree
    Rendered,    // pixels produced from evaluated data: canonical renders, 3D renders, lit and shaded images, composites
    Cached,      // a stored copy of a product kept for speed (disk pack, GPU texture, thumbnail)
    Reference,   // a link from one datum to another by id, with optional overrides (section 5)
    Export,      // a compiled package and its report (EXP)
}
```

The table says where each class lives and what the five areas that produce it write.

| Class | Layer | Saved | Identity | Written by | Example |
|---|---|---|---|---|---|
| `Authored` | `project` | yes | authored id | edit commands | A cel's pixels; a bone; a keyframe; a graph node; a scene object |
| `Parameter` | `project` | yes | authored id of the holder plus field path | edit commands | A graph parameter; an instance seed; a blend weight |
| `Correction` | `project` | yes | authored id (`OverrideEntryKey`) | `override.*` | A hand-painted fix over a generated frame |
| `Stamp` | `project` | yes | the id of the stamped datum | `bake.*` | The record that a cel was baked from a skeletal clip |
| `Reference` | `project` | yes | authored id of the holder plus field path | edit commands | A scene object that instantiates an asset |
| `Evaluated` | `derived` | no | product key | none (computed) | The pose of a rig at 0.25 s |
| `Rendered` | `derived` | no | product key | none (computed) | A shaded 8-direction sprite frame |
| `Cached` | `derived` or host disk | optional cache pack | content hash | none | A thumbnail |
| `Export` | `derived`, then a boundary file | the file only | export request hash | `export.*` | A sprite sheet and its atlas |

### 1.2 Rules

1. **One class per datum.** Every field of every stored type belongs to exactly one class. The class is declared at the field by the owner's `#[user_authored]` and related annotations (`data-model/annotations.md`); a field with no declared class is `Authored`.
2. **Sources are the whole truth.** Deleting the `derived` layer and every cache changes no source and no saved byte (INV-ARCH-020). Recomputation from sources gives byte-equal products (contracts §10).
3. **Products are never edited.** There is no command that writes a product. A user who paints on what appears to be a product is writing either to a source that the product reads (a pixel cel) or a `Correction` over it (section 6). The viewport tells the user which, before the first stroke (REQ-UI-2200).
4. **A pinned base is a source.** The pixels a bake produced are stored as a content-addressed object pinned in the project store (contracts §3, the pinned-reference rule) and referenced from the `BakeStamp`. They are project data, saved, and evicted never while referenced (section 7).

## 2. Authoritative and derived data, by capability

The brief's capabilities map onto the classes without exception. A capability that needs a new kind of stored datum declares its class in this table when it is added; the table is the review checkpoint.

| Capability | Authoritative (sources) | Derived (products) | Where corrections attach |
|---|---|---|---|
| Frame-by-frame animation | cels, frames, tags, links | composited frame | the cel itself (it is authored) |
| Skeletal animation | skeleton, skin weights, clips, curves, state machines | pose per time, deformed mesh, rendered frame | the rendered frame of a render binding (tier 4), or a bone-local or geometry entry |
| Procedural graph | graph, parameters, seed | generator output, intermediate node outputs | pixel entry on the render of the output, or surface and geometry entries |
| 3D-assisted art | 3D assets, materials, cameras, lights, render settings | pixel render per view and frame | pixel entry on the render binding |
| Non-destructive stack | layer stacks, effects, masks, presets, clone and link references | effective stack, composite | the layer a mask or effect belongs to (a mask is authored) |
| Lighting and material maps | material channels, light objects | lit image, derived maps (generated maps are products until baked) | channel pixels (authored) or a pixel entry on the lit render |
| Scenes | scene objects, instances, templates, per-instance overrides | scene render, flattened placement | an instance correction (section 6.4) |
| Shared assets | asset definitions, variants | resolved instance | a definition correction |
| Palettes and constraints | palettes, constraint profiles | validation report, constrained image | none (constraints reject or quantize, they are not corrections) |

## 3. Evaluation order

### type:EvalStage

- **Owner:** ARCH

```rust
pub enum EvalStage {
    Resolve,        // E0: references, variant chains, templates and links resolved to an effective definition
    Parameters,     // E1: effective parameters: defaults, drivers, animated parameter values, seeds
    Generate,       // E2: generator and procedural-graph evaluation (SYN)
    Animate,        // E3: the five-class animation pipeline at the requested time (ANI)
    Deform,         // E4: skeleton pose, skinning, mesh deformation (RIG, GEO)
    Compose3d,      // E5: 3D scene assembly, camera, 3D lighting inputs (REN)
    Shade,          // E6: material channels, lights, shadows, shading and outlines in pixel space (REN, ART)
    Stack,          // E7: the non-destructive layer stack: masks, adjustments, effects, transforms, clipping (EDIT, ASE)
    Constrain,      // E8: palette mapping, indexed quantization, dithering, retro-hardware constraints (RAS, ART)
    Correct,        // E9: Correction entries applied to the product of the stage they target (EDIT)
}
```

The order of the variants is the evaluation order. It is fixed; a capability places its work in a stage and never creates a new order (REQ-ARCH-202).

**Dataflow rules.**

1. A stage reads only the outputs of earlier stages, sources, and the outputs of the same stage on other hosts that it references (section 5). A stage that would read a later stage is refused by the dependency check with `err:dep.cycle` (section 8).
2. **A correction is applied at the end of the stage it targets and before every later stage.** A `Correction` has a `target_stage`; the default of a pixel correction on a render binding is `Shade` output (the pixels of that view and frame after shading), which is the EDIT tier 4 rule (`editor/non-destructive/precedence.md` §1). Therefore `Stack` and `Constrain` consume corrected pixels: an outline effect traces a hand-fixed silhouette, and a palette remap recolours hand-painted pixels with everything else. A correction that targets `Constrain` output is applied in indexed form and is exact in the palette.
3. `Constrain` runs after `Stack` and before the final `Correct` of the document's composed image; both exist because a correction may target the constrained product of a layer (its exact indexed pixels) or the shaded product of a render (before the stack). The `target_stage` of a correction is one of `Shade`, `Stack`, `Constrain` (REQ-ARCH-206.5). No other target is accepted.
4. **Animation and time.** `Animate` and `Deform` are functions of a `TimeUs` (contracts §8). A render of frame `i` of a clip samples time `t(i)` by the clip's frame mapping; the product key includes `t(i)` and not `i` (section 6.2 uses this for correction identity).
5. **Frame-by-frame and advanced animation coexist.** An authored cel is a source read by `Stack` directly (E0 to E6 produce nothing for it). A timeline that mixes cels and skeletal clips evaluates, per frame and per layer, either the cel (authored) or the product of E3 to E6 for that layer's binding, whichever the layer's frame source selects (`animation/index.md`, ADR-1500). Per-frame choice of source is a `Parameter` on the layer, so a frame can switch from drawn to generated and back with no conversion.
6. **Determinism.** Every stage is a pure function (contracts §10). Randomness is drawn only from `Seed` streams keyed by the host's identity and the stage (`architecture/seeds.md`); a stage never reads a clock, a thread id or an unsorted collection.

## 4. Product keys, invalidation, dependency propagation, caching

### type:ProductKey

- **Owner:** ARCH

```rust
pub struct ProductKey {
    pub stage: EvalStage,
    pub host: ProductHost,            // what is being evaluated
    pub time: Option<TimeUs>,         // present for stages E3 to E9 of an animated host
    pub inputs: Vec<ContentHash>,     // keys of the products and hashes of the sources read, in the fixed order of the stage's input list
    pub evaluator: EvaluatorVersion,  // version of the stage's algorithm (a change invalidates every product of the stage)
    pub environment: NumericsProfile, // the numerics profile of contracts §10 (so a platform change never aliases a product)
}

pub enum ProductHost {
    Asset(Id<Asset>),
    Node(Id<Asset>, Id<Node>),
    Binding(Id<RenderBinding>),                // a rendered view of an asset
    Layer(Id<Sprite>, Id<Layer>),
    SceneObject(Id<Scene>, Id<SceneObject>),
    InstancePath(Vec<Id<SceneObject>>),        // an instance seen through its chain of containing scenes
}
```

`memo_key` of [incremental-computation.md](incremental-computation.md) §1.1 is applied to the canonical encoding of a `ProductKey`: the cache key of a product is `memo_key(kind, Inline(canonical(product_key)))`. No second formula exists.

**Invalidation is implicit.** A source or an upstream product that changes has a different hash, so every product that reads it has a different key and misses. Nothing is told that a dependency changed (incremental-computation.md, opening paragraph). The dependency graph of section 8 is derived from the same input lists and is used for explanation, impact reports, scheduling order and prefetch, never for correctness. A correctness bug of the form "stale product shown" is therefore a missing entry in a stage's input list, and the conformance check of REQ-ARCH-203 finds it by perturbing each source.

**Propagation rule.** The key of a product contains the keys of all inputs it reads, so a change propagates to exactly the products reachable from the changed datum along read edges, and to no others (REQ-ARCH-203). Two consequences the implementations must reproduce:

1. A change to a shared asset definition changes the key of every product that resolves it, in every document and scene of the open project, in the same transition (REQ-ARCH-204).
2. A change that does not affect a stage's output but is in its input list (a no-op edit) causes a recompute whose output hash equals the previous output hash; downstream stages are keyed by the input hashes of their sources and by the output hashes of the upstream product, so they hit. The input list of every downstream stage therefore holds the output hash of the upstream product, not its key (cut-off rule, ADR-1501).

**Caching tiers.** One product has up to three resident forms: the decoded value in the derived store (bounded by `limit.perf_derived_store_bytes`), a GPU resource owned by the renderer adapter (bounded by the GPU budget of `performance/memory.md`), and an optional entry in the host's disk cache pack (`persistence/dependencies-cache-gc.md` §4). Eviction in any tier never changes any result (REQ-PER-093).

**Staleness shown to the user.** While a product is being recomputed (a job is running), the last product of the same host and stage that is still resident is shown with a `Stale` marker; when none is resident the view shows a placeholder tile. A stale product is never used as an input to export, bake, validation or to a pixel correction anchor; those wait for the fresh product (REQ-ARCH-210).

## 5. References, inheritance and overrides

### 5.1 Reference kinds

### type:ReferenceKind

- **Owner:** ARCH

```rust
pub enum ReferenceKind {
    Instance,      // a scene object, nested scene or sprite placement that uses a shared asset definition; the definition is shared, not copied
    Clone,         // a layer that mirrors another layer of the same document; it has no pixels of its own
    Variant,       // an asset defined as a base asset plus a delta of property overrides and added or hidden children
    Template,      // a definition copied at instantiation, remembering its origin; later updates of the template are offered, never forced
    SmartEmbedded, // a smart object whose source is stored inside the holder
    SmartLinked,   // a smart object whose source is another document of the project or an external file watched by the host
    Library,       // a shared project library entry (palette, brush, material, effect preset, graph, clip, rig) used by name and id
}
```

| Kind | Edits to the source reach the holder | Holder may override | Holder may edit the source content | Copy semantics |
|---|---|---|---|---|
| `Instance` | at once, same transition | properties named in the asset's override schema; corrections of scope `Instance` | no; the holder opens the definition instead (the "Open source" action of the holder) | none: shared |
| `Clone` | at once | the properties of the clone layer (opacity, blend, offset, visibility, effects stack) | no pixels | none |
| `Variant` | at once, for every property the variant does not override | any property; children added or hidden | the variant's own delta only | none |
| `Template` | never automatically; `qry:dep.impact` lists holders whose origin is newer | everything: the holder is a full copy | yes | deep copy with id remap (`data-model/references.md` §3) |
| `SmartEmbedded` | none beyond edits made through it | transform, effects, mask of the holder | by opening the embedded source | the source moves with the holder |
| `SmartLinked` | at once, or at the next check for an external file | as `Instance` | by opening the source document | none: shared |
| `Library` | at once | none on the entry; a local copy is a `Template` | by opening the entry | none |

Every kind is stored as a reference field whose target, deletion policy and cardinality are in `data-model/references.md` §2 (REQ-DATA-020, 021). This file adds the resolution rules; it does not add reference fields.

### 5.2 Property resolution

The effective value of a property of a resolved holder is the value of the first layer, from the most specific, that sets it. The layers are, most specific first:

| Rank | Layer | Stored in |
|---|---|---|
| 1 | Correction entries on the holder's product | `Document::overrides` (EDIT) |
| 2 | Per-instance property overrides of the holder, outer instance before inner instance | the holder's `overrides` field (`Parameter`) |
| 3 | Animated and driven values (state machine, clip, procedural, physics, IK layers in the order of the animation pipeline) | `AnimationBinding` (ANI) |
| 4 | The holder's own definition values | the asset |
| 5 | Variant chain, nearest base first, ending at the root definition | `Variant` references |
| 6 | Defaults of the schema | the owner type |

Rank 3 versus rank 2: an instance override of a property that is also animated replaces the animated value only when the override is declared `Pinned` in its record; an unpinned override is an offset or a scale applied to the animated result, by the property's `CombineRule` declared in its schema (`Replace`, `Add`, `Multiply`). The declaration is part of the property schema, so the rule is the same for the GUI and for MCP (REQ-ARCH-205.2).

**Resolution is a pure function** `resolve(state, holder) -> EffectiveDefinition` of stage `Resolve`. It terminates: reference chains are bounded by 16 hops (the reference depth bound) and cycles are refused at command time (section 8).

### 5.3 Override records are never silently dropped

An override of a property addresses `(holder, property path)` or `(holder, instance path, property path)`. When the property path no longer exists in the definition (a parameter was removed from a graph, a bone was renamed, a child was deleted from a variant base), the override is **orphaned**, not removed:

1. It is excluded from resolution.
2. It stays in the holder, in state `Orphaned { reason, since_revision }`, and counts in `qry:dep.impact` and `qry:dep.overrides`.
3. It is repaired by the command `override.property_rebind` (rename or move to a new path) or deleted by `override.property_discard`, both explicit.
4. Saving a project saves orphaned overrides unchanged. A load never drops them.

(The commands in 3 are requested from the EDIT owner for the `Parameter` class; see the requests file. EDIT already owns the same lifecycle for geometry, surface and pixel entries.)

### 5.4 Shared-asset change propagation

Editing a shared definition (an `Instance` target, `Variant` base, `SmartLinked` source, `Library` entry) happens in one transition and one undo step. In that transition:

1. The definition changes.
2. Every holder's overrides are re-resolved. Orphaned overrides and unresolved corrections are listed in the transition's `DomainEvent` payload and in `qry:dep.impact` with the transition's revision (REQ-ARCH-204).
3. A scene that shows an isolated asset (the asset-isolation edit mode of the scene workspace) is only a view; leaving the mode changes no data.

An edit command run with `dry_run` returns the same impact list before it is executed (REQ-ARCH-209), so "report affected assets before execution" is one mechanism for every command, not one per workspace.

## 6. Manual corrections over generated output

This section answers the brief's question: what happens to hand-made pixels when the procedural, skeletal or 3D source changes.

**The rule (INV-ARCH-021).** A change to a source never removes, alters or hides a correction without an explicit command that names it. Every correction is in exactly one of four states after every transition: `Applied`, `Applied(Drifted)`, `Parked`, or `Deleted` by an explicit command. No transition moves a correction to `Deleted`.

### 6.1 Where a correction lives

A correction is an EDIT override entry in a layer attached to a host (`editor/non-destructive/model.md` §3). Its anchor never uses a pixel index into a product that can change size: it is a `(host, view, frame identity, region)` tuple, where **frame identity** is defined in 6.2.

| Edit space | Used for | Anchor survives |
|---|---|---|
| pixel (tier 4) | hand-painted pixels over a render | change of generator parameters, rig pose, light, palette; not a change of camera that moves the region off the frame |
| surface (tier 3) | colour or shading regions on a part's surface parameter space | any change that keeps the part's semantic key |
| geometry and transform (tier 2) | a pulled vertex field or a moved node | regeneration that keeps the semantic keys of the nodes |
| bone-local | an adjusted bone offset | any change that keeps the bone id |
| object, world | placement of a scene object | any change that keeps the object id |

### 6.2 Frame identity for animated hosts

A pixel correction over a generated animation is anchored to **source time, not to the frame number**:

```rust
pub struct FrameIdentity {
    pub clip: Id<Clip>,          // the animation (clip or state-machine output) the frame belongs to
    pub time: TimeUs,            // clip-local sampling time of the frame
    pub direction: Option<DirectionId>, // the sprite direction of a directional set
}
```

When the frame mapping of the host changes (frame rate, number of frames, retiming, looping range, direction set), each correction is re-anchored by this rule, which is total and deterministic:

1. The new frame whose sampling time equals `time` exactly receives the correction.
2. Otherwise, the new frame whose sampling time is nearest to `time` within half a new frame interval receives it; a tie goes to the earlier frame.
3. Otherwise the correction is `Parked` with kind `FrameRemoved`.
4. When two corrections of one layer map to one frame they are both applied, in ascending `OverrideEntryKey` order (EDIT precedence §2), and the second carries the `Drifted` flag.

### 6.3 What happens when the source changes

Let `P0` be the product the correction was made over (its pixel hash in the correction's region is recorded as the entry's `base_region_hash` when the correction is made) and `P1` the new product.

| # | Condition after the transition | Outcome | Visible |
|---|---|---|---|
| 1 | The anchor resolves and the region hash of `P1` equals `base_region_hash` | `Applied` | nothing |
| 2 | The anchor resolves and the region hash differs | `Applied(Drifted)`: the correction is applied over `P1`, pixel tier last word | a drift marker on the layer and the frame; the entry is listed by `qry:dep.overrides` with `drift = true`; `diag` warning `arch.correction_drifted` |
| 3 | The anchor does not resolve (node, bone, frame or view gone, region outside the frame) | `Parked`: the entry is kept intact, excluded from composition | a conflict record (`conflict.*`) with a preview of the correction over the nearest product; `diag` warning `arch.correction_parked` |
| 4 | The product is not yet available (job running) | the correction keeps its previous state, is composed over the stale product only for display | stale marker (section 4) |

Moving a drifted correction to `Applied` again is explicit: `override.accept_drift` (rebases `base_region_hash` to the new region, keeps the pixels) or `cmd:override.entry_remove` (EDIT; deletes the entry, one undo step). A parked correction is handled by the `conflict.*` commands (reattach to another anchor, bake into an authored layer, or delete). The batch form is a bulk operation over a target set (`architecture/bulk-operations.md`).

### 6.4 Correction scope

A correction is made either on the definition or on one instance:

| Scope | Anchor | Effect | When the instance later changes definition |
|---|---|---|---|
| `Definition` | `(asset, view, frame identity, region)` | every instance sees it | stays with the definition |
| `Instance` | `(instance path, view, frame identity, region)` | only this instance's product; applies after scene lighting (`Shade` of the instance product) | follows the instance; `Parked` when the instance's definition is replaced by a definition that lacks the anchor |

The user chooses the scope when starting a stroke over a generated product, and the choice is a visible setting in the tool options (REQ-UI-2201); the default is `Definition` when the asset is opened for editing and `Instance` when the product is edited through a scene. `override.scope_change` moves an entry between scopes and is undoable.

### 6.5 Baking and re-baking authored cels

A bake materializes a product as authored pixels. The cel gains a `BakeStamp`.

### type:BakeStamp

- **Owner:** ARCH

```rust
pub struct BakeStamp {
    pub source_key: ContentHash,      // product key hash of the product that was baked
    pub base: ContentHash,            // hash of the pinned object holding the baked pixels (the "base")
    pub identity: FrameIdentity,      // which source frame the cel came from, for frame mapping on re-bake
    pub baked_at: RevisionId,
}
```

The pinned base is project data (section 1.2 rule 4). A cel edited after the bake differs from its base; the difference is exactly the user's intent, and the stamp lets the system compute it.

**Re-bake of a stamped cel** (the command is `bake.rebake` requested from EDIT; the rule is fixed here). Let `base` be the pinned pixels, `user` the cel's current pixels, `new` the new product pixels, all of equal size (a change of size is case 5).

| # | Condition | Result |
|---|---|---|
| 1 | `user == base` (no manual edit) | the cel becomes `new`; the stamp is updated; the old base is unpinned when nothing else references it |
| 2 | `user != base`, policy `PreserveCorrections` (the default) | per pixel `p`: if `user[p] != base[p]` the result is `user[p]`; else `new[p]`. The old base is replaced by `new` as the new base, so the manual pixels are still a diff against the new base |
| 3 | `user != base`, policy `KeepCel` | the cel is unchanged and marked `StaleBake` (no data is touched); the new product is added as a hidden cel in the same frame for comparison |
| 4 | `user != base`, policy `Replace` | allowed only when the request carries `confirm_lose_manual: u32` equal to the count of differing pixels reported by the dry run; the previous cel and base are retained in the revision history as for any command |
| 5 | The size or the mapped frame differs | the manual pixels (`user[p] != base[p]`) are carried as a pixel correction entry in a parked state (section 6.3 row 3) on the new cel; the cel becomes `new` |

The result of case 2 counts **contested pixels**, those where `user[p] != base[p]` and `new[p] != base[p]` (the user and the source both changed it). They are reported by the dry run and by the result, and listed by `qry:dep.overrides`. The user's pixel wins there, because the pixel tier is the last word (section 3 rule 2). Re-bake never touches a cel that has no stamp: an unstamped cel is plain authored art.

Cases 2 and 4 keep the old cel and base in history, so one undo restores both (section 9).

### 6.6 Destroying a correction

The only operations that remove correction content are: `cmd:override.entry_remove` and its siblings (EDIT), `conflict` resolution `Discard`, the `Replace` policy of 6.5 case 4, `cmd:bake.raster_detach` followed by editing the detached raster (the detached pixels are authored; the entries are removed in the same transaction, as EDIT specifies), and deletion of the host. Each is an explicit command, its dry run reports the count of entries and pixels it removes, and each is one undo step (REQ-ARCH-206.4). A project-wide batch of these is refused unless its dry run was shown in the same session and its `expected_impact_hash` equals the current one (REQ-ARCH-209.3).

### 6.7 The destructive-command guard (one rule for every owner; review WG-6849)

Section 6.6 lists commands by name, and every slice then added its own destructive commands with its own guard (a boolean `destructive`, a `confirm` count, nothing at all). The rule is therefore stated once, as a property of a command and not as a list. **A command is destructive when its effect can remove or overwrite authored content that it was not asked to name individually**: a correction or override entry, manual pixels of a stamped or generated cel, hand-painted weights, animation keys, hand-drawn layers of a channel or material group, the holders removed by a cascade, or an asset another document references. A destructive command:

1. is refused with `err:destructive.confirm_mismatch` (details `expected`, `actual`) unless its payload carries `confirm_lose: u32` equal to the count its dry run reports for the same state (the `confirm_lose_manual` of 6.5 case 4 is this field for the `Replace` policy, and `bake.rebake` keeps its `err:bake.confirmation_required`); a boolean flag alone never suffices, and a dry run is never refused for a missing count;
2. reports in its dry run and its result the counts by kind and the entity ids removed or overwritten, in ascending id order;
3. is one undo step that restores them;
4. carries a `Guard` field that names this section, and is a row of the table below.

The table is the classification: a command is destructive if and only if it is a row, and the registry lint of `tools/specval_checks.py` (REQ-ARCH-209) refuses a spec in which a row's command lacks `confirm_lose` in its `Payload`, `err:destructive.confirm_mismatch` in its `Errors` or a `Guard` field naming section 6.7, in which a command carries `confirm_lose` or a boolean `destructive` or `confirm` without being a row, or in which a row names no command. A command that matches the definition and is not a row is added to the table by the change that introduces it. Section 6.6 lists the operations that remove correction content; each is a row here.

| Command | The guard applies when | Authored content removed or overwritten |
|---|---|---|
| `cmd:bake.rebake` | policy `Replace` (`confirm_lose_manual`, 6.5 case 4) | manual pixels of a stamped cel |
| `cmd:bake.raster_detach` | always | the binding frame's pixel entries and layer stack |
| `cmd:fx.bake` | `into` is `InPlace` or `scope` is `IntoBelow` | the layer's effect stack and cels |
| `cmd:fx.mask_apply` | always | the mask and the layer's cel alpha |
| `cmd:fx.transform_commit` | always | the cel buffers replaced by the committed transform |
| `cmd:fx.crop_commit` | always | the tiles outside the crop |
| `cmd:fx.correction_clear` | always | correction entries in the frames and rectangle |
| `cmd:fx.correction_resolve` | resolution `Discard` | correction entries of the drifted tiles |
| `cmd:anim.correction_transfer` | `on_conflict` is `Replace` or `Merge` | the Active entries of the destination frames |
| `cmd:generator.bake_unlink` | `delete_orphans` is true | the orphaned cels of the link |
| `cmd:channel.generate` | policy `Replace` | hand-drawn layers of the channel |
| `cmd:channel.remove` | always | the channel's layers and pixels |
| `cmd:skin.auto_weights` | always | hand-painted weights |
| `cmd:skin.mirror_weights` | always | weights on the destination side |
| `cmd:bone.remove` | always | the bone's weights and the IK chains and contacts that name it |
| `cmd:clip.remove_channel` | always | the channel's keys |
| `cmd:scene.overrides_prune` | always | the pruned override entries |
| `cmd:scatter.rule_delete` | always | the rule and the member overrides it holds |
| `cmd:terrain.delete` | always | the terrain, its fields and hand-painted edits |
| `cmd:tilelayer.delete` | always | the layer and every chunk |
| `cmd:dep.repair` | an entry has action `RemoveHolder` | the holder and the content it holds (the plan hash covers the held content) |
| `cmd:export.sync_resolve` | decision `Overwrite` | the external edit of the exported file |
| `cmd:model.reimport` | assigned materials or animations that the new file lacks | the assignments by name that no longer exist |
| `cmd:refboard.board_delete` | always | the board and its items |

## 7. Baking in general

| Bake | Source product | Result datum | Stamp | Owner of the command |
|---|---|---|---|---|
| Procedural to layer, sprite, tileset, frames | `Generate` output | cels, tiles, frames | yes | SYN and EDIT |
| Skeletal or interpolated animation to frames | `Animate` through `Shade` per frame | cels in a frame-by-frame layer | yes, per cel, with `FrameIdentity` | ANI and EDIT |
| 3D render to layers and sheets | `Compose3d` through `Shade` per view and frame | cels, sprite sheets | yes | REN and EDIT |
| Lighting and shadows to pixel art | `Shade` | cels | yes | REN |
| Generated material maps to channels | `Generate` or `Shade` | channel pixels | yes | ART |
| Non-destructive stack to raster | `Stack` | cel or layer | no (flattening is explicit and detaches, `bake.raster_detach`) | EDIT |
| Procedural geometry to authored geometry | `Generate` | nodes | provenance (DATA) | EDIT |

Rules common to all: a bake runs as a job when its estimated cost exceeds 4 000 000 output pixels (the inline bake bound) and reports `progress`; it is atomic (one transaction, one revision); it never reads a stale product; it validates the destination against the constraints of the receiving sprite (palette, indexed mode, size) and refuses with a named error rather than silently clamping colours; and when the receiving sprite cannot represent the product exactly (palette too small, indexed mode) the report lists the loss (count of pixels changed and the colour mapping used) before anything is written (REQ-ARCH-207).

## 8. Dependency graph

The dependency graph is a **derived** value: a function of the state, never stored.

### type:DepEdgeKind

- **Owner:** ARCH

```rust
pub enum DepEdgeKind {
    Reads,       // a stage of host A reads a source or product of host B
    Resolves,    // a reference (section 5) from A to B
    Overrides,   // a Correction or property override on A over a product of B
    Stamps,      // a BakeStamp on A names the product of B it was made from
    Drives,      // a driver, parameter binding or expression on A reads a value of B
    Uses,        // a scene object, tile or layer placement of an asset
    Exports,     // an export profile entry names an asset
}
```

`dep.edges(state)` returns the set of `(from, DepEdgeKind, to)` triples. It is built from the declared input lists of the stages and from the reference table of `data-model/references.md` §2; no other code adds edges (REQ-ARCH-209). `dep.reverse(state, X)` returns the edges whose `to` is `X`.

**Acyclicity.** The graph restricted to `Reads`, `Resolves`, `Drives` and `Uses` is acyclic (INV-ARCH-022). A command whose result would close a cycle is refused with `err:dep.cycle` (details: `path`, the ordered ids of the cycle) and changes nothing. A scene that contains itself, a variant whose base chain returns to it, a clone of a layer that is a clone of the first, and a driver loop are all cycles.

**Bounds.** Chain depth is at most the reference depth bound of 16 hops; the number of edges is at most `limit.arch_dep_edges_max` (2 000 000); beyond it a command that adds an edge fails with `err:dep.too_large`.

### type:ImpactReport

- **Owner:** ARCH

```rust
pub struct ImpactReport {
    pub subject: Vec<ObjectRef>,             // the ids the operation names
    pub affected: Vec<AffectedItem>,         // reachable along reverse edges, ordered by (depth, id)
    pub orphaned_overrides: u32,
    pub corrections: CorrectionImpact,       // counts by outcome of section 6.3 predicted for the operation
    pub destructive: DestructiveCount,       // entries and pixels the operation would remove (section 6.6)
    pub expected_impact_hash: ContentHash,   // hash of this report; echoed back to authorize a destructive batch
    pub blocked: Vec<AffectedItem>,          // every `Refused` item, with its reference row in `via`'s detail (persistence/dependency-graph.md §2)
    pub truncated: bool,                     // true when `affected` was cut at the limit
}

pub struct AffectedItem {
    pub object: ObjectRef,
    pub document: Id<Document>,
    pub depth: u32,
    pub via: DepEdgeKind,
    pub effect: AffectEffect,                // Recompute, Orphan, Park, Drift, Remove
}

pub enum AffectEffect { Recompute, Orphan, Park, Drift, Remove, Refused, Cleared, Retargeted }  // Refused: a `Reject` row blocks a delete; Cleared: a `Nullify` row clears; Retargeted: a `Replace` rewrites (persistence/dependency-graph.md §2)

pub struct CorrectionImpact { pub applied: u32, pub drifted: u32, pub parked: u32, pub removed: u32 }
pub struct DestructiveCount { pub entries: u32, pub pixels: u64 }
```

### qry:dep.impact — Predict what a change affects

- **Satisfies:** REQ-ARCH-209
- **Gating:** REQ-ARCH-209
- **Limits:** limit.arch_impact_items_max, limit.arch_dep_edges_max
- **Parameters:** `{ change: ImpactChange, limit: u32 }` where `ImpactChange` is `Objects(Vec<ObjectRef>)` (what changes if these change), `Command(CommandJson)` (what that command would affect, by the dry run of its transition) or `Operation { targets: Vec<ObjectRef>, kind: ImpactKind }` with `ImpactKind` one of `Edit`, `Rename`, `Move`, `Delete`, `Replace(ObjectRef)` (the project operations of `persistence/project-operations.md`). `limit` is in `1..=100000`, else `err:dep.invalid_limit`.
- **Result:** `ImpactReport`.
- **Errors:** `err:dep.invalid_limit` (details: `limit`), `err:dep.unknown_target` (details: `object`), `err:dep.cycle` (details: `path`), `err:dep.too_large` (details: `limit`, `observed`).
- **Surfaces:** UI: the impact dialog of every project-wide operation and the `ui:panel.dependencies` (REQ-UI-2202); MCP: `dep_impact`; CLI: `eidovra dep impact`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit < 1 or Limit > limit.arch_impact_items_max` | `err:dep.invalid_limit` | `REQ-ARCH-209` |
| 2 | `\+ dep.change_known(State, Change)` | `err:dep.unknown_target` | `REQ-ARCH-209` |
| 3 | `dep.closes_cycle(State, Change)` | `err:dep.cycle` | `AC-ARCH-209.1` |
| 4 | `dep.edge_count_after(State, Change) > limit.arch_dep_edges_max` | `err:dep.too_large` | `REQ-ARCH-209` |
| 5 | `true` | `ok(dep.impact_report(State, Change, Limit))` | `AC-ARCH-209.2` |

`dep.impact_report` lists up to `Limit` affected items by `(depth, id)` and sets `truncated` when more are affected. For a `Command` change that `transition` would refuse for any other reason, `dep.change_known` is false only when an object is unknown; every other refusal of that command is returned unchanged by the dry run of the command (`mcp/generic-tools.md` §4), not by this query.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_impact_items_max` | `100000` | affected items per report | `REQ-ARCH-209` |
| `limit.arch_dep_edges_max` | `2000000` | edges | `REQ-ARCH-209` |
### qry:dep.graph — Edges around an object

- **Satisfies:** REQ-ARCH-209
- **Parameters:** `{ root: ObjectRef, direction: DepDirection, kinds: Vec<DepEdgeKind>, depth: u32, limit: u32, classes: DepClasses, after: Option<DepCursor> }` (`classes` is `Hard`, `Soft` or `All`, default `All`, and selects by the deletion policy of a reference-row edge, `persistence/dependency-graph.md` §1; `after` is the page cursor); `DepDirection` is `Forward` (what the root reads), `Reverse` (what reads the root). `depth` in `1..=32`, `limit` in `1..=100000`.
- **Result:** the edges within `depth` hops in `(depth, from, to)` order, with `next: Option<DepCursor>` and `truncated_documents` (documents that could not be read); an edge of a reference row carries its `RefRow`, field path and deletion policy (`DepEdge`, `persistence/dependency-graph.md` §1).
- **Errors:** `err:dep.invalid_limit`, `err:dep.unknown_target`.
- **Surfaces:** UI: `ui:panel.dependencies`, the "Used by" and "Uses" sections of the asset inspector; MCP: `dep_graph`; CLI: `eidovra dep graph`.

### qry:dep.explain — Why a product is what it is

- **Satisfies:** REQ-ARCH-203
- **Parameters:** `{ host: ProductHost, stage: EvalStage, time: Option<TimeUs> }`.
- **Result:** the `ProductKey` of that product, its status (`Resident`, `Stale`, `Computing { job }`, `Absent`), the list of inputs with their own status, and for pixel hosts the correction entries that apply with their state (section 6.3).
- **Errors:** `err:dep.unknown_target`.
- **Surfaces:** UI: "Why is this stale" in the product's context menu and `ui:panel.dependencies`; MCP: `dep_explain`.

### qry:dep.product — Read one product (intermediate result)

- **Satisfies:** REQ-ARCH-211
- **Parameters:** `{ host: ProductHost, stage: EvalStage, time: Option<TimeUs>, region: Option<Rect>, wait: bool }`.
- **Result:** the product (`Pixels`, `Mesh`, `Pose`, `Parameters`, `Tree`, `Report`) in its owner's canonical JSON, its key and its status. With `wait = false`, an absent or computing product returns its status and no value; with `wait = true` a job request is issued as an effect (the transaction form of the read) and the call returns when the job finishes or its timeout elapses. The per-node outputs of a procedural graph are the products of host `Node` at stage `Generate` (the debugging view of the graph workspace reads this query).
- **Errors:** `err:dep.unknown_target`, `err:dep.product_unavailable` (details: `reason`).
- **Surfaces:** UI: every "inspect intermediate" affordance (graph node preview, channel view, stage inspector `ui:panel.stage_inspector`); MCP: `dep_product`.

### qry:dep.overrides — Overrides and corrections of an object

- **Satisfies:** REQ-ARCH-205
- **Parameters:** `{ holder: ObjectRef, states: Vec<OverrideStateFilter>, limit: u32 }`.
- **Result:** the property overrides (section 5.3) and correction entries (section 6.3) of the holder, each with its state, drift flag and scope.
- **Errors:** `err:dep.unknown_target`, `err:dep.invalid_limit`.
- **Surfaces:** UI: `ui:panel.overrides` (inside the properties inspector) and the layer badges; MCP: `dep_overrides`.

The namespace `dep` is added to ARCH in contracts §9.1 by this change (ADR-1500).

### Errors

| Code | When | Details |
|---|---|---|
| `err:dep.cycle` | a command would close a cycle in the graph | `path` |
| `err:destructive.confirm_mismatch` | a destructive command (section 6.7) carries no `confirm_lose`, or one that differs from the dry-run count | `expected`, `actual` |
| `err:dep.too_large` | a command would exceed `limit.arch_dep_edges_max` or the reference depth | `limit`, `observed` |
| `err:dep.unknown_target` | an object is not in the open project | `object` |
| `err:dep.invalid_limit` | a limit or depth is outside its range | `field` |
| `err:dep.product_unavailable` | a product cannot be produced (inputs missing, job failed, cancelled) | `reason` |
| `err:dep.plan_stale` | the missing-reference set or the plan of `cmd:dep.repair` changed since it was previewed | `expected`, `actual` |
| `err:dep.repair_invalid` | a repair entry names a reference, row or action the row does not allow | `index`, `reason` |
| `err:dep.impact_changed` | a destructive batch carried an `expected_impact_hash` that no longer matches | `expected`, `actual` |

## 9. Undo, serialization and cancellation

**Undo.** One command, one revision (contracts §15); one `txn.apply`, one revision. Products are not in revisions. Undo restores sources, and products recompute or hit the cache because their keys are functions of the restored sources (INV-ARCH-023). Undoing a bake restores the cel, its previous stamp and its previous pinned base in one step. Undoing a correction restores the entry, its state and its anchor. A recompute, a drift marker and a stale marker are never undo steps. Because a correction's state is recomputed from the sources by reconciliation (EDIT REQ-EDIT-012), undo of a source change returns every correction to its previous state with no further record.

**Serialization.** Saved: `Authored`, `Parameter`, `Correction`, `Stamp`, `Reference` data, orphaned overrides, parked corrections, and the pinned bases that stamps reference. Not saved as source: every product. A project file written by this version loads in later versions by the migration rules of `persistence/migration.md`; an unknown field of a class `Authored`, `Parameter`, `Correction` or `Stamp` is retained and written back unchanged (REQ-ARCH-201). Loading never evaluates a product: opening a document schedules evaluation after the first frame is drawn.

**Cancellation and publication.** A product job that is cancelled leaves the previous product in place and publishes nothing (effects-jobs.md, cancellation). A product becomes visible only when complete; no partially computed product reaches a viewport or an export (REQ-ARCH-210). A job whose input product key is no longer current when it finishes stores its output under its own (old) key and the result is ignored for display; storing is harmless, because keys are content-addressed.

## 10. Worked example: one character through the 12 steps

`reference-scenarios/SCN-07-character-workflow.md` (SCN-07) walks the brief's character workflow against these rules, step by step, with the command or query of each step.

## 11. Requirements

### REQ-ARCH-200 — Every stored datum has exactly one content class
- **Statement:** Each field of every stored type declares one `ContentClass` (default `Authored`), and a field of class `Evaluated`, `Rendered`, `Cached` or `Export` is never part of the canonical encoding of the `project` layer.
- **Priority:** must

#### AC-ARCH-200.1 — Product classes are absent from the project encoding
- **Criterion:** For every stored type of `project`, a static check over the annotated field list finds zero fields of class `Evaluated`, `Rendered`, `Cached` or `Export`, and the canonical encoding of 100 sampled documents contains none of the hashes of their products.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(T, stored_type, holds(\+ array.any(["Evaluated", "Rendered", "Cached", "Export"], Same(arch.field_class_names(T))))).
evidence := static("the content class of every stored field, listed by the annotation extraction of data-model/annotations.md").
```

### REQ-ARCH-201 — Deleting all products changes no saved byte
- **Statement:** Clearing the `derived` layer and the host cache pack, then saving, writes a project equal byte for byte to the one written before clearing, and an unknown field of a source class survives a load and save unchanged.
- **Priority:** must

#### AC-ARCH-201.1 — Clear-and-save equality
- **Criterion:** On each of the 12 golden documents of `verification/`, evaluating every stage of every view, saving, clearing `derived`, evaluating again and saving gives two byte-equal project files; and re-saving a file whose source objects carry one added unknown field keeps that field.
- **Verification:** integration (TEST-ARCH-200)
- **Class:** exact

```test
kind := integration.
given := [golden_documents(12), unknown_field_added_to_sources].
do := [evaluate_all_stages, save_project, clear_derived_layer, evaluate_all_stages, save_project, resave_with_unknown_field].
expect := [saved_files_byte_equal == true, unknown_field_preserved == true, product_bytes_in_saved_file == 0].
```

### REQ-ARCH-202 — Stages evaluate in one fixed order, each a pure function
- **Statement:** Evaluation follows `EvalStage` order `Resolve`, `Parameters`, `Generate`, `Animate`, `Deform`, `Compose3d`, `Shade`, `Stack`, `Constrain`, `Correct`; a stage reads only sources, earlier stages and the declared references; two evaluations of the same sources give byte-equal products.
- **Priority:** must

#### AC-ARCH-202.1 — Order and purity
- **Criterion:** An instrumented evaluation of a document that uses a generator, a skeletal clip, a 3D render, a layer stack and a correction records the stage sequence per product and finds each product's inputs in earlier stages only; running it twice on two platforms gives equal product hashes.
- **Verification:** integration (TEST-ARCH-201)
- **Class:** exact

```test
kind := integration.
given := [mixed_pipeline_document, platforms(["native", "wasm"])].
do := [evaluate_with_stage_trace_twice_per_platform].
expect := [every_input_stage_index_less_than_product_stage_index == true, product_hashes_equal_across_runs_and_platforms == true].
```

### REQ-ARCH-203 — A product key names all its inputs, so a changed input misses and nothing else does
- **Statement:** The `ProductKey` of every product lists every source hash and upstream output hash its stage reads; changing any one of them changes the key, and changing a datum outside the list leaves the key equal; downstream stages key on upstream output hashes (cut-off).
- **Priority:** must

#### AC-ARCH-203.1 — Perturbation finds every dependency
- **Criterion:** For each stage input of the 12 golden documents, perturbing that input by one unit changes exactly the products that `qry:dep.impact` predicts for it; perturbing a datum not in any list changes none; and a perturbation whose upstream output is byte-equal recomputes the stage once and leaves every downstream key unchanged.
- **Verification:** property (TEST-ARCH-202)
- **Class:** exact

```formal
statement := all(C, perturbation_case, holds(arch.changed_product_keys(C) == arch.predicted_product_keys(C))).
evidence := sampled(gen.PerturbationCase, 2000).
```

### REQ-ARCH-204 — A change to a shared definition reaches every holder in one transition
- **Statement:** A command that edits an asset definition, variant base, smart-linked source or library entry re-resolves all holders in all documents of the open project in the same transition and returns the affected holders in its impact list; undo restores them in one step.
- **Priority:** must

#### AC-ARCH-204.1 — Propagation and undo
- **Criterion:** In a project of 3 documents with 40 instances of one asset, recolouring the asset changes the product key of all 40 instance products in the same revision, `qry:dep.impact` for the command listed all 40 before execution, and one undo restores the 40 keys.
- **Verification:** integration (TEST-ARCH-203)
- **Class:** exact

```test
kind := integration.
given := [project(3, 40)].
do := [dry_run_recolour_asset, execute_recolour_asset, read_instance_product_keys, undo_once, read_instance_product_keys].
expect := [dry_run_affected_count == 40, changed_keys_after_execute == 40, revision_count_delta == 1, keys_after_undo_equal_keys_before == true].
```

### REQ-ARCH-205 — Property resolution follows one ranked order and orphaned overrides are kept
- **Statement:** The effective value of a property is that of the first layer of the ranked list of section 5.2 that sets it, with the `CombineRule` of its schema deciding whether an unpinned instance override replaces, adds or multiplies the animated value; an override whose path is gone is `Orphaned`, saved unchanged, and removed only by an explicit command.
- **Priority:** must

#### AC-ARCH-205.1 — Ranking
- **Criterion:** For a property set at ranks 1, 2, 3, 4 and 5 in turn (each combination of the 5 layers, 31 cases), the resolved value equals the value of the lowest-numbered rank that sets it, with the `Replace`, `Add` and `Multiply` rules checked on an animated property with a pinned and an unpinned override.
- **Verification:** exhaustive (TEST-ARCH-204)
- **Class:** exact

```formal
statement := all(Cfg, rank_combination, holds(arch.resolved_value(Cfg) == arch.first_set_rank_value(Cfg))).
evidence := exhaustive.
```

#### AC-ARCH-205.2 — Orphans survive
- **Criterion:** Removing a parameter from a graph that has 3 instance overrides leaves the 3 overrides saved and reloaded as `Orphaned`, listed by `qry:dep.overrides`, and resolution ignores them; `override_property_rebind` to the renamed parameter returns them to `Applied`.
- **Verification:** integration (TEST-ARCH-205)
- **Class:** exact

```test
kind := integration.
given := [graph_with_parameter, instances(3), instance_overrides(3)].
do := [remove_parameter, save_and_reload, query_overrides, rebind_to_renamed_parameter, query_overrides].
expect := [orphaned_after_remove == 3, orphaned_after_reload == 3, resolved_ignores_orphans == true, applied_after_rebind == 3].
```

### REQ-ARCH-206 — Corrections over generated output are never destroyed by a source change
- **Statement:** After any transition each correction is `Applied`, `Applied(Drifted)` or `Parked` as the table of section 6.3 decides, never deleted; frame identity is source time with the mapping of section 6.2; scope is `Definition` or `Instance`; only the explicit operations of section 6.6 remove correction content, each reporting counts and each one undo step; the `target_stage` of a correction is `Shade`, `Stack` or `Constrain`.
- **Priority:** must

#### AC-ARCH-206.1 — No silent loss under source change
- **Criterion:** For 500 random sequences of 1 to 20 source edits (generator parameter, seed, rig pose, clip retiming, camera, light, palette reorder, node deletion) over a document holding 30 corrections, after every transition the number of correction entries in states `Applied`, `Drifted` and `Parked` plus the number removed by explicit commands in the sequence equals 30; zero entries disappear otherwise.
- **Verification:** property (TEST-ARCH-206)
- **Class:** exact

```formal
statement := all(Q, correction_edit_sequence, all(I, u64, (holds(I < array.len(steps(Q))) => holds(arch.correction_count_after(Q, I) + arch.explicitly_removed_count_after(Q, I) == 30)))).
evidence := sampled(gen.CorrectionEditSequence(30), 500).
```

#### AC-ARCH-206.2 — Retiming keeps corrections on their source time
- **Criterion:** A clip of 12 frames at 12 fps with a correction on frame 5 (time 0.41667 s) retimed to 24 fps with 24 frames puts the correction on new frame 10 exactly; retimed to 8 fps with 8 frames puts it on frame 3 (time 0.375 s, within half an interval of 0.0625 s); a retime that removes the time range parks it with kind `FrameRemoved`.
- **Verification:** unit (TEST-ARCH-207)
- **Class:** exact

```formal
statement := holds(arch.reanchor_frame(12, 5, 24, 24) == Some(10)) & holds(arch.reanchor_frame(12, 5, 8, 8) == Some(3)) & holds(arch.reanchor_frame(12, 5, 12, 4) == None()).
evidence := [concrete, concrete, concrete].
```

#### AC-ARCH-206.3 — Drift and parking are visible and queryable
- **Criterion:** Changing a generator parameter that alters the correction's region marks the entry `drifted = true` in `qry:dep.overrides` and emits `arch.correction_drifted` once per transition; deleting the anchored node parks the entry and creates one conflict record per parked entry; in both cases the pixel data of the entry is byte-equal to before.
- **Verification:** integration (TEST-ARCH-208)
- **Class:** exact

```test
kind := integration.
given := [generated_sprite, pixel_correction_on_part].
do := [change_parameter_altering_region, query_overrides, delete_anchored_node, query_overrides, list_conflicts].
expect := [drifted_after_parameter == true, diagnostic_count == 1, parked_after_delete == true, conflict_count == 1, entry_pixels_byte_equal == true].
```

#### AC-ARCH-206.4 — Destruction is explicit and counted
- **Criterion:** `dry_run` of each of the operations of section 6.6 returns `destructive.entries` and `destructive.pixels` equal to the number of entries and pixels the executed operation removes, and each executed operation adds exactly one revision.
- **Verification:** integration (TEST-ARCH-209)
- **Class:** exact

```test
kind := integration.
given := [document_with_corrections(30)].
do := [dry_run_then_execute_each_destructive_operation].
expect := [dry_run_counts_equal_executed_counts == true, revisions_added_per_operation == 1].
```

#### AC-ARCH-206.5 — Target stages
- **Criterion:** A correction created with `target_stage` outside `Shade`, `Stack`, `Constrain` is refused with the refusal `override.invalid_target_stage`; an outline effect applied to a layer whose product has a correction traces the corrected silhouette, and a palette remap recolours the corrected pixels.
- **Verification:** integration (TEST-ARCH-210)
- **Class:** exact

```test
kind := integration.
given := [sprite_with_correction_on_silhouette, outline_effect, palette_remap].
do := [create_correction_with_each_stage, render_with_outline, apply_palette_remap].
expect := [invalid_stage_error_count == 7, outline_follows_correction == true, remap_changes_corrected_pixels == true].
```

### REQ-ARCH-207 — Re-baking preserves manual edits of stamped cels and reports contested pixels
- **Statement:** A re-bake of a stamped cel follows the five cases of section 6.5; manual pixels (differing from the pinned base) win over the new product; contested pixels are counted before and after; `Replace` needs the confirmed count; a bake that cannot represent the product exactly reports the loss before writing.
- **Priority:** must

#### AC-ARCH-207.1 — Three-way merge
- **Criterion:** For 1000 random triples (`base`, `user`, `new`) of 32 by 32 indexed cels, the policy `PreserveCorrections` returns `user[p]` where `user[p] != base[p]` and `new[p]` elsewhere, the reported contested count equals the count of `p` with `user[p] != base[p]` and `new[p] != base[p]`, and the new base equals `new`.
- **Verification:** property (TEST-ARCH-211)
- **Class:** exact

```formal
statement := all(T, rebake_triple, holds(arch.rebake_preserve(T) == arch.pixelwise_merge(T)) & holds(arch.contested_count(T) == arch.contested_pixels(T))).
evidence := sampled(gen.RebakeTriple(32, 32), 1000).
```

#### AC-ARCH-207.2 — Policies and undo
- **Criterion:** Case 1 replaces without confirmation; case 3 leaves the cel byte-equal and adds a hidden comparison cel; case 4 without `confirm_lose_manual` equal to the dry-run count is refused with the refusal `bake.confirmation_required`; one undo after any executed case restores the previous cel, stamp and base.
- **Verification:** integration (TEST-ARCH-212)
- **Class:** exact

```test
kind := integration.
given := [stamped_cel_pristine, stamped_cel_edited].
do := [rebake_each_policy, undo_each].
expect := [pristine_replaced == true, keepcel_unchanged == true, replace_without_confirm_refused == true, undo_restores_cel_stamp_base == true].
```

### REQ-ARCH-208 — Undo restores sources and products follow
- **Statement:** Undo and redo restore sources, corrections, stamps and pinned bases of the undone command and nothing in the derived layer; after undo every product key equals its key before the command.
- **Priority:** must

#### AC-ARCH-208.1 — Key equality after undo
- **Criterion:** For 300 random command sequences over the golden documents, after undoing the last command the set of product keys of all evaluated products equals the set before it was applied; the derived store may differ only by entries.
- **Verification:** property (TEST-ARCH-213)
- **Class:** exact

```formal
statement := all(Q, command_sequence_from_initial, holds(arch.product_keys_after_undo(Q) == arch.product_keys_before_last(Q))).
evidence := sampled(gen.CommandSequenceFromInitial(20), 300).
```

### REQ-ARCH-209 — Every destructive or project-wide command reports its impact before it runs
- **Statement:** The dependency graph is derived from the stage input lists and the reference table and holds no cycle in its `Reads`, `Resolves`, `Drives` and `Uses` edges; `qry:dep.impact` and the `dry_run` of any command return the same `ImpactReport` the execution realizes; a destructive batch needs the `expected_impact_hash` of its dry run.
- **Priority:** must

#### AC-ARCH-209.1 — Cycle refusal
- **Criterion:** Each of the 6 cycle constructions (scene in itself, variant base loop, clone of clone loop, driver loop, smart-link loop, template-origin self reference) is refused with `err:dep.cycle` and leaves the state byte-equal.
- **Verification:** unit (TEST-ARCH-214)
- **Class:** exact

```formal
statement := all(K, cycle_construction, holds(arch.error_code(arch.apply_construction(K)) == Err("dep.cycle")) & holds(arch.state_unchanged(K))).
evidence := exhaustive.
```

#### AC-ARCH-209.2 — Impact equals reality
- **Criterion:** For 200 random commands that edit shared assets, `affected` of the dry run equals the set of objects whose product key or override state changed in the executed transition.
- **Verification:** property (TEST-ARCH-215)
- **Class:** exact

```formal
statement := all(C, shared_edit_case, holds(arch.dry_run_affected(C) == arch.changed_objects(C))).
evidence := sampled(gen.SharedEditCase, 200).
```

#### AC-ARCH-209.3 — Destructive batch authorization
- **Criterion:** A project-wide discard of corrections with an `expected_impact_hash` that differs from the current impact hash is refused with `err:dep.impact_changed` and changes nothing; with the matching hash it executes as one revision.
- **Verification:** integration (TEST-ARCH-216)
- **Class:** exact

```test
kind := integration.
given := [project_with_corrections(100)].
do := [dry_run_discard, edit_one_asset, execute_discard_with_old_hash, dry_run_discard, execute_discard_with_new_hash].
expect := [first_execute_error == "dep.impact_changed", state_unchanged_after_refusal == true, second_execute_revisions == 1].
```

### REQ-ARCH-210 — Products publish atomically and stale products are marked and never trusted
- **Statement:** A product is visible only when complete; while recomputing, the last resident product of the same host and stage is shown marked `Stale`; export, bake, validation and correction anchoring use only fresh products; a cancelled job publishes nothing.
- **Priority:** must

#### AC-ARCH-210.1 — Stale and cancelled
- **Criterion:** During a 200 ms recomputation the viewport shows the previous product with the `Stale` marker in 100% of sampled frames; an export started in that window waits for the fresh product; cancelling the job leaves the previous product and no partial pixels, verified by hash.
- **Verification:** integration (TEST-ARCH-217)
- **Class:** exact

```test
kind := integration.
given := [rendered_view, slow_recompute(200)].
do := [edit_source, sample_viewport_frames, start_export, cancel_job].
expect := [stale_marker_in_all_samples == true, export_waited_for_fresh == true, published_hash_equals_previous_after_cancel == true].
```

### REQ-ARCH-211 — Any stage product of any host can be inspected through one query
- **Statement:** `qry:dep.product` returns the product, its key and status for any `ProductHost` and `EvalStage`, with a region restriction; the per-node outputs of a procedural graph, the pose at a time, the shaded image before the stack and the constrained image are all reachable through it.
- **Priority:** must

#### AC-ARCH-211.1 — Inspect every stage
- **Criterion:** For each of the 10 stages of a mixed document, `qry:dep.product` with `wait = true` returns a product whose hash equals the hash recorded by the evaluation trace of the same stage; with `region` the result is the byte-equal crop.
- **Verification:** mcp-contract (TEST-ARCH-218)
- **Class:** exact

```test
kind := mcp_contract.
given := [mixed_pipeline_document].
do := [dep_product_each_stage_wait, dep_product_region_crop].
expect := [product_hash_equals_trace_hash_for_10_stages == true, region_equals_crop == true].
```

## 12. Invariants

### INV-ARCH-020 — Products are not sources
- **Statement:** No saved byte depends on a product; clearing `derived` changes no saved byte.
- **Verification:** integration (TEST-ARCH-200)

### INV-ARCH-021 — Corrections are never removed by a source change
- **Statement:** A transition not carrying an explicit destructive command leaves the count of correction entries unchanged.
- **Verification:** property (TEST-ARCH-206)

### INV-ARCH-022 — The read graph is acyclic
- **Statement:** The graph of `Reads`, `Resolves`, `Drives` and `Uses` edges has no cycle after any transition.
- **Verification:** property (TEST-ARCH-214)

### INV-ARCH-023 — Product keys are functions of sources
- **Statement:** Two states with equal sources have equal product keys for every host, stage and time.
- **Verification:** property (TEST-ARCH-213)

### INV-ARCH-024 — Stamps always have a pinned base
- **Statement:** Every `BakeStamp` of the project names a base object present in the project store, and a base referenced by any stamp is never garbage collected.
- **Verification:** integration (TEST-ARCH-212)

### INV-ARCH-025 — Overrides are never dropped by a definition change
- **Statement:** The number of property overrides (applied plus orphaned) of a holder is unchanged by any edit of its definition. Deleting the holder is not an edit of its definition: it is destructive (section 6.7), and the overrides it removes are counted in the dry run and in `confirm_lose`.
- **Verification:** property (TEST-ARCH-204)

## 13. Tests

### TEST-ARCH-200 — Clear and save
- **Verifies:** AC-ARCH-200.1, AC-ARCH-201.1, INV-ARCH-020
- **Method:** integration

### TEST-ARCH-201 — Stage order and cross-platform equality
- **Verifies:** AC-ARCH-202.1
- **Method:** integration

### TEST-ARCH-202 — Perturbation property
- **Verifies:** AC-ARCH-203.1
- **Method:** property

### TEST-ARCH-203 — Shared definition propagation
- **Verifies:** AC-ARCH-204.1
- **Method:** integration

### TEST-ARCH-204 — Resolution ranking
- **Verifies:** AC-ARCH-205.1, INV-ARCH-025
- **Method:** exhaustive

### TEST-ARCH-205 — Orphaned overrides
- **Verifies:** AC-ARCH-205.2
- **Method:** integration

### TEST-ARCH-206 — Corrections survive source edits
- **Verifies:** AC-ARCH-206.1, INV-ARCH-021
- **Method:** property

### TEST-ARCH-207 — Frame re-anchoring
- **Verifies:** AC-ARCH-206.2
- **Method:** unit

### TEST-ARCH-208 — Drift and parking
- **Verifies:** AC-ARCH-206.3
- **Method:** integration

### TEST-ARCH-209 — Explicit destruction
- **Verifies:** AC-ARCH-206.4
- **Method:** integration

### TEST-ARCH-210 — Target stages
- **Verifies:** AC-ARCH-206.5
- **Method:** integration

### TEST-ARCH-211 — Re-bake merge
- **Verifies:** AC-ARCH-207.1
- **Method:** property

### TEST-ARCH-212 — Re-bake policies, undo and pinned bases
- **Verifies:** AC-ARCH-207.2, INV-ARCH-024
- **Method:** integration

### TEST-ARCH-213 — Undo and product keys
- **Verifies:** AC-ARCH-208.1, INV-ARCH-023
- **Method:** property

### TEST-ARCH-214 — Cycles
- **Verifies:** AC-ARCH-209.1, INV-ARCH-022
- **Method:** unit

### TEST-ARCH-215 — Impact equals reality
- **Verifies:** AC-ARCH-209.2
- **Method:** property

### TEST-ARCH-216 — Destructive batch authorization
- **Verifies:** AC-ARCH-209.3
- **Method:** integration

### TEST-ARCH-217 — Stale and cancelled
- **Verifies:** AC-ARCH-210.1
- **Method:** integration

### TEST-ARCH-218 — Inspect every stage
- **Verifies:** AC-ARCH-211.1
- **Method:** mcp-contract

## Terms (WG-6849)

- **Bake stamp** (`term:bake-stamp`): The record on a baked cel of the product key, the pinned base and the frame identity it was made from (`BakeStamp`).
- **Pinned base** (`term:pinned-base`): The content-addressed object holding the pixels a bake produced, kept while any stamp references it.
- **Impact report** (`term:impact-report`): The result of `qry:dep.impact`: the affected objects, orphaned overrides, correction outcomes and destructive counts of a change, with the hash that authorises a destructive batch.
