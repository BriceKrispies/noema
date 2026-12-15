# EDIT: non-destructive editing, overrides, reconciliation, conflicts and bake

Owner: EDIT (area code `EDIT`, directory `editor/non-destructive/`, identifier range `REQ-EDIT-001..999`, ADR range
`ADR-0500..0549`). Namespaces `override`, `conflict`, `bake` (contracts §9.1). This index covers the 20 template sections of
`spec/README.md` in order. Focused documents hold the detail.

| File | Holds |
|---|---|
| `model.md` | Value types: `OverrideLayer`, `OverrideEntry`, `OverridePayload`, `EditSpace`, `EditAnchor`, payload types, `Conflict`, `ConflictKind`, `ConflictPreview`, `ConflictResolution`, `BakeRequest`, limits, compatibility table, hashes |
| `precedence.md` | `Tier`, application order, `effective_asset` composition algorithm, shadowing, pixel composition, `Dependency`, dependency table |
| `reconciliation.md` | `reconcile_document`, anchor resolution, candidate search, conflict creation and closure, state transitions, previews |
| `overrides-commands.md` | `override.*` commands and queries with Errors, Undo and Surfaces |
| `conflicts-commands.md` | `conflict.*` commands and queries |
| `bake.md` | `bake.*` commands, `BakeCommand`, `BakePlan`, exactness rule, shadowing, raster detach |
| `errors.md` | `EditError` and the `err:` codes of EDIT |
| `requirements-model.md` | REQ-EDIT-001..010 with ACs; INV-EDIT-001..011 |
| `requirements-behaviour.md` | REQ-EDIT-011..027 with ACs |
| `merge.md` | Branch merge of override content: DiffKey paths and the three-way rule (REQ-EDIT-027) |
| `tests.md` | TEST-EDIT-001..066 |
| `requirements-lifecycle.md` | Acceptance criteria added in round 7: host identity (AC-EDIT-001.5), regeneration trigger and id exhaustion (AC-EDIT-012.3, 012.4), unresolved Active entries and deletion of hosts and nodes (AC-EDIT-013.8, 013.9), bake refusals and detach (AC-EDIT-019.4, 020.7, 021.5), merge limits (AC-EDIT-027.4) |
| `worked-example.md` | Reference scenario 1 (creature synthesis), EDIT steps, values and branches |
| `_interfaces.md` | Consumes, Provides, contract issues, cross-area needs |

## 1. Purpose

Specify how a user's manual edits coexist with procedurally generated data in one document: where each edit is stored,
how it is anchored so that it survives regeneration, animation, deformation and art direction changes, how it is composed
with generated output, what happens when it cannot survive, and how derived data is materialized (bake) or raster content is
detached. The brief's section 9 is the source requirement; reference scenario 1 is the worked example.

## 2. Scope

In scope: override layers and their entries in all five edit spaces (pixel, surface, bone-local, object, world); the
precedence of tiers 0 to 4; composition of the effective tree; anchors and their identity rules; reconciliation after any
change of inputs; conflict detection, the conflict record, previews and resolutions; dependency tracking; bake of generated
data and of geometry and transform overrides; destructive raster editing; undo of every EDIT command; the `override`,
`conflict` and `bake` commands and queries.

Out of scope: the generator language and its semantic keys (SYN), the stored asset model (DATA), the mesh and surface
parameterization (GEO), raster arithmetic (RAS), the art direction model (ART), the canonical and GPU renderers (REN), the
skeleton and skinning (RIG), scenes (ENV), sprite and cel commands (PXL), persistence (PER), platform hosting (PLAT).

## 3. Responsibilities

- Define `OverrideLayer` and the five edit spaces, and the anchor of each entry (model.md §3 to §5).
- Define the payloads: geometry offsets, transform deltas, surface attribute regions, pixel edits (model.md §4).
- Define the precedence tiers and their application order (precedence.md §1, §2).
- Define `effective_asset` and pixel composition (precedence.md §3, §5).
- Define reconciliation, conflict creation and closure, and the "cannot be reconciled" outcome (reconciliation.md).
- Define conflict resolution and its undo (conflicts-commands.md).
- Define bake of generated nodes, instances and layers, and the destructive raster detach (bake.md).
- Define dependency tracking (precedence.md §7).
- Define the EDIT commands, queries, errors and limits.

## 4. Explicit non-responsibilities

- Generator evaluation, parameter validation and migration (SYN). EDIT consumes the outputs and the instance parameters.
- The stored tree, its validation and its references (DATA). EDIT writes stored nodes only through DATA's provenance rules during bake.
- Undo stacks, revisions and persistence (PER). EDIT's undo is the PER undo of its commands.
- Canonical and GPU rendering, render caching (REN). EDIT supplies tier 4 and the override hash.
- Scheduling of evaluation jobs (ARCH, SYN). EDIT reports `output_unavailable` and does not run jobs.
- Panel layouts, dialogs and gestures (UI). EDIT names the surfaces.
- Time budgets (PERF).

## 5. Dependencies

Depends on: DATA (identity, stored tree, provenance, bindings, canonical encoding), SYN (instances, outputs, semantic keys),
GEO (meshes, surface parameters, transforms), RAS (pixel buffers, masks, palette index maps), ART (ramps, materials, palette),
REN (views, frames, renders), RIG (bones, deformation), ENV (scene objects), PXL (sprites, layers, cels), ARCH (commands,
transitions, the post-transition hook), PER (undo). Full list with what each provides: `_interfaces.md`.

## 6. Data structures

| Concept | Definition |
|---|---|
| Layer and host | `OverrideLayer`, `OverrideLayerName`, `OverrideHost` (model.md §3) |
| Entry and state | `OverrideEntry`, `EntryState`, `AnchorRecord` (model.md §3) |
| Payloads | `OverridePayload`, `GeometryOffset`, `Falloff`, `TransformDelta`, `SurfaceRect`, `SurfaceAttr`, `SurfaceRegionEdit`, `PixelEdit`, `PixelMode` (model.md §4) |
| Spaces and anchors | `EditSpace`, `EditAnchor` (model.md §5) |
| Conflicts | `Conflict`, `ConflictKind`, `ConflictPreview`, `ConflictResolution` (model.md §7) |
| Bakes | `BakeRequest`, `BakeCommand`, `BakePlan`, `BakeRefusal`, `DetachedFrame` (model.md §8, bake.md) |
| Composition | `Tier`, `Dependency`, `FrameKey`, `EffectiveInput`, `EffectiveAsset`, `EffectiveNode` (precedence.md) |
| Reconciliation | `ReconcileInput`, `ReconcileOutcome`, `ViewState`, `Resolution` (reconciliation.md) |
| Commands and queries | `OverrideCommand`, `OverrideEntryInput`, `PixelPatch`, `EditReceipt`, `OverrideQuery`, `ConflictCommand`, `ConflictQuery`, `BakeCommand` |
| Errors | `EditError`, `EditLimit`, `SurfaceIssue`, `TransformIssue` (errors.md) |

## 7. Public interfaces

Commands (17): `cmd:override.layer_create`, `cmd:override.layer_rename`, `cmd:override.layer_set_enabled`,
`cmd:override.layer_delete`, `cmd:override.entry_add`, `cmd:override.entry_set`, `cmd:override.entry_remove`,
`cmd:override.pixel_paint`, `cmd:conflict.keep`, `cmd:conflict.reanchor`, `cmd:conflict.discard`, `cmd:conflict.bake`,
`cmd:conflict.reconcile`, `cmd:bake.node`, `cmd:bake.instance`, `cmd:bake.layer`, `cmd:bake.raster_detach`.

Queries (9): `qry:override.layer_list`, `qry:override.layer_get`, `qry:override.effective_trace`,
`qry:override.dependencies`, `qry:override.effective_hash`, `qry:conflict.list`, `qry:conflict.get`, `qry:conflict.preview`,
`qry:bake.plan`.

Rust surface (pure functions): `effective_asset`, `effective_asset_with_forced`, `base_tree`, `reconcile_document`, `edit_reconcile` (the post-transition step `edit.reconcile`), `remap_pixel_payloads`, `shaded_band`, `view_hash`, `override_hash`, `layer_hash`,
`EditAnchor::space`, `OverridePayload::tier`, `OverridePayload::compatible_anchor`.

Every command and query has MCP and CLI names (overrides-commands.md §4, conflicts-commands.md §4, bake.md, REQ-EDIT-025). Each
`Surfaces` field names the UI surface; UI owns the `ui:` identifiers.

## 8. Functional transformations

1. `effective_asset`: stored tree, then shadowing, then tier 2 geometry and transform, then tier 3 surface maps (precedence.md §3).
2. Pixel composition: derived render with tiers 0 to 3, then the Active pixel entries of the binding frame as tier 4, applied once by REN so that the canonical render holds tiers 0 to 4 (precedence.md §5).
3. `reconcile_document`: anchor resolution, candidate search, conflict upsert and closure (reconciliation.md §1 to §4).
4. `bake.node` and `bake.instance`: generated closure copied to stored nodes with `Baked` provenance (bake.md §2).
5. `bake.layer`: geometry and transform entries replayed on stored nodes in precedence order (bake.md §4).
6. `bake.raster_detach`: composed pixels written to a plain PXL cel and the binding frame detached (bake.md §6).

## 9. Algorithms

| Name | Where | Summary |
|---|---|---|
| Composition | precedence.md §3.2 | Steps 1 to 5 with fixed iteration order |
| Geometry offset | precedence.md §3.2 step 2; model.md §4 (GeometryOffset) | Smooth or linear falloff over the distance to the surface centre |
| Transform composition | precedence.md §3.2 step 3; REQ-EDIT-007 | `D = T R S`, right-multiplied (object), left-multiplied (world) |
| Surface containment | precedence.md §3.2 step 4 | Half-open rectangle, last writer wins |
| Pixel overlay | precedence.md §5 | Per-pixel replacement under coverage, exact integer work |
| Anchor resolution | reconciliation.md §2 | Identity rules per anchor kind and payload |
| Candidate search | reconciliation.md §3 | Same instance and semantic key; sort by ordinal distance, ordinal, id; at most 8 |
| Reconciliation | reconciliation.md §4 | Per entry: resolve, park or activate, upsert or close the conflict |
| Bake exactness | bake.md §2.3 | Effective hash before equals effective hash after, else refuse |
| Pixel merge | overrides-commands.md (`pixel_paint`) | Union of coverage, per-pixel last value |
| Branch merge | merge.md §2 | Layers by id, entries by replica-scoped key; differences on both sides are conflicts |

## 10. State transitions

Entry state: `Active` and `Parked` (reconciliation.md §5). Conflict state: created, updated (kind change resets `acknowledged`),
acknowledged (`conflict.keep`), closed (entry resolves, or resolving command). Layer state: enabled or disabled (flag only).
Document state changes only through the commands listed in §7 and the post-transition reconciliation.

## 11. Mathematical semantics

- Falloff: `w(t) = 1 - (3t^2 - 2t^3)` (smooth) or `1 - t` (linear), `t = d / r`, zero for `d >= r`.
- Transform delta: `D = T(t) R(q) S(s)`; composition as GEO's `Transform`.
- Distance: Euclidean in object space, `sqrt` of a sum of squares (contracts §10 rule 2).
- Surface containment and extents: as in GEO `SurfaceParam` (extent in metres per unit parameter).
- Hashes: BLAKE3-256 of canonical encodings (model.md §9.1).
- Stretch ratio: `extent_new / extent_recorded` per axis; stretch when outside `[0.5, 2.0]`.

Every operation uses only `+ - * /`, comparisons and `sqrt` (contracts §10 rules 2 and 3); no transcendental function is used
in EDIT.

## 12. Invariants

INV-EDIT-001 to INV-EDIT-011 (requirements-model.md): host consistency (orphan layers are valid), key monotonicity per replica, one pixel entry per binding frame,
no data deletion by reconciliation (the palette remap excepted by name), entry and conflict coupling, one conflict per entry,
idempotent reconciliation, composition as a function of inputs, bake preserves its baseline, overrides never write the stored
tree, and the surface anchor and payload corner agree.

## 13. Error behaviour

Every failure is a value (`EditError`, errors.md) with the code listed there. A refused command changes nothing. Reconciliation
never fails: an unresolved entry is a conflict, not an error. `err:override.output_unavailable` is a retryable condition after
the evaluation job. Limit errors carry `limit`, `value` and `max`.

## 14. Edge cases

precedence.md §8 (composition), reconciliation.md §8 (reconciliation), bake.md §9 (bakes), overrides-commands.md (entry and pixel
commands), worked-example.md §6 to §7 (removed joint, moved segment).

## 15. Resource constraints

model.md §6.1 lists every limit with its value, its enforcement point and its error. Key values: 256 layers per document, 4,096
entries per layer, 16,384 entries per document, 256 geometry offsets per node, 1,024 surface regions per node, 1,024 pixel
entries per layer, 4,096 tiles per pixel edit, no separate conflict limit (conflicts never exceed entries, ADR-0518), 8 candidates per conflict, view limit of 2048 x 2048
pixels for a detach (bake.md §6.3). Composition cost is bounded by these limits and by the mesh limits of GEO (vertex count).

## 16. Platform considerations

Composition, reconciliation, bakes and detached pixels are pure and use only the operations of contracts §10, so they produce
identical values on native x86-64, native aarch64 and wasm32 (REQ-EDIT-005, REQ-EDIT-026). The browser build runs the same
functions in the same wasm module through the worker pool (ADR-0005). EDIT has no platform API, no file access and no clock.

## 17. Security considerations

- EDIT adds no capability. Commands that change a document require the document write capability that SEC defines; commands
  that only query require read access (SEC owns the names).
- Agents (MCP) can create and bake overrides. Every `bake.*` command is undoable (REQ-EDIT-022), and `bake.raster_detach`
  refuses to run unless its `confirm_lose` equals the dry-run count (ADR-0506; AC-EDIT-021.1; derived-content.md section 6.7).
- Input is validated before any state change: non-finite values, out-of-range coordinates, unknown ids and limits are refused
  (REQ-EDIT-023, REQ-EDIT-024). Canonical decoding limits of DATA apply to every payload.
- No anchor or payload contains file paths, URLs or code; pixel payloads are bounded by tile limits.

## 18. Interaction behaviour

- The viewport and the surface editor create entries (`entry_add`) from the current tool; the inspector edits values (`entry_set`).
- The pixel editor's draw target can be an override layer (PXL-2); each stroke is one `pixel_paint`.
- The conflicts panel lists conflicts (`conflict_list`), shows previews (`conflict_preview`), and offers keep, reanchor (candidate
  list with thumbnails), discard (confirmation) and bake (only for bakeable kinds, model.md §7.1).
- A dry run of any EDIT command shows the same receipt and preview as its execution (REQ-EDIT-012).
- "Detach to raster" asks for confirmation and states that the frame stops being procedural (bake.md §6).
- The author sees the composed result; the trace query (`override_effective_trace`) explains the winning tier of each attribute.

## 19. Testing requirements

tests.md: TEST-EDIT-001 to TEST-EDIT-066, covering every AC and INV of the requirements files, plus the reference scenario
(TEST-EDIT-042 to TEST-EDIT-046). Each test's method equals the method of every criterion it verifies. Core tests are agreement
tests against Noema's reference machine (ADR-0015). Methods: exhaustive, property, unit, round-trip, numerical, integration,
golden-image, replay, fuzz, conformance, mcp-contract and static-analysis as stated per test.

## 20. Acceptance criteria

REQ-EDIT-001 to REQ-EDIT-027 and their ACs, in `requirements-model.md` and `requirements-behaviour.md`. Each AC names its
verification method and class (exact, approximate or subjective). EDIT has no subjective acceptance criteria; visual judgement
of overrides is delegated to the rendering rubrics of REN and ART.

## Terms

- **Override layer** (`term:override-layer`): A named, host-bound set of manual edits stored in `Document::overrides`; it never changes the stored tree.
- **Edit anchor** (`term:edit-anchor`): The identity to which an entry is attached: a node id, a surface coordinate, a bone, a scene object or a binding frame. It never stores a position.
- **Parked entry** (`term:parked-entry`): An entry whose anchor could not be reconciled. It is preserved, not applied, and has exactly one conflict.
- **Conflict** (`term:conflict`): The record of an unresolved reconciliation outcome, with its kind, candidates, preview and last good effect.
- **Bake** (`term:bake`): The materialization of generated or overridden geometry into authored data, with exactness and reversibility.
- **Shadowing** (`term:shadowing`): A stored node that has the derived id of a generated node replaces the generator output for that id.

## Decisions

ADR-0500 to ADR-0520 in `spec/decisions/`. ADR-0500 to ADR-0508: storage, precedence and parameter tier, anchors,
reconciliation, colour, bake, destructive raster, geometry fields, pixel view identity. ADR-0509 entry identity per replica;
ADR-0510 centres on the tier-0 mesh and rest-pose offsets; ADR-0511 stretch baseline and keep; ADR-0512 pixel identity,
colour mode payloads and palette remap; ADR-0513 Affine3 transforms, negative scale refused (its bake clause is superseded by
ADR-0515); ADR-0514 conflict.bake baseline, bake refusals and asset deletion rule; ADR-0515 transform bakes as NodeTransform;
ADR-0516 the palette remap caller; ADR-0517 raw-value resolution of Mesh-bodied surfaces; ADR-0518 reconciliation against the base tree, trigger on job completion, id allocation and no conflict limit; ADR-0519 deletion of hosts and anchored nodes parks entries, and host identity; ADR-0520 raster detach as one command over PXL pure functions.

## References

- `architecture/contracts.md` §§3, 4, 6, 7, 9, 10, 11, 12, 16 (binding for EDIT).
- `data-model/` (identity, asset-node, components, references, limits, serialization).
- `synthesis/instances-and-versioning.md`, `synthesis/semantics/seeds-and-keys.md`.
- `geometry/surface.md`, `geometry/mesh3.md`, `geometry/component.md`.
- `raster/pixel-buffer.md` and the RAS palette and mask files.
- `rendering/camera.md`, `rendering/pipeline.md`, `rendering/projection.md`, `rendering/art-direction/propagation.md`.
- BLAKE3 hash function (content hashes; ADR-0006, ADR-0103). Rust edition 2024 (ADR-0001). No external fact beyond these
  was looked up for this document; the numerical constants are chosen here and stated in model.md §6.1.
