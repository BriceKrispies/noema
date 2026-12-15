# EDIT errors

Owner: EDIT. Namespaces `override`, `conflict`, `bake` (contracts §9.1). Contract basis: contracts §16 (errors are values; one typed
enum maps one-to-one onto the `err:` codes) and ARCH `commands.md` §4 (`CommandError`; detail keys are fixed per code by the table
below). Errors of other owners that EDIT returns unchanged (`err:validate.*`, `err:project.not_found`, `err:document.not_found`,
`err:asset.not_found`, `err:node.not_found`, `err:geometry.*`, `err:artdir.*`) keep their owner's definition.

## 1. Typed enum

### type:EditError — EDIT's error values

- **Owner:** EDIT

```rust
/// One variant per `err:` code of §2. `From<EditError> for CommandError` sets `code`, `message`, `path` and `details`
/// (ARCH commands.md §4). `code()` is exhaustive.
#[derive(Clone, Debug, PartialEq)]
pub enum EditError {
    // override.*
    OverrideLayerNotFound { layer: Id<OverrideLayer> },
    OverrideEntryNotFound { layer: Id<OverrideLayer>, entry: OverrideEntryKey },
    OverrideTargetNotFound { host: OverrideHost },
    OverrideLimitExceeded { limit: EditLimit, value: u64, max: u64 },
    OverrideAnchorIncompatible { payload: &'static str, space: EditSpace },
    OverrideAnchorUnresolved { anchor: EditAnchor },
    OverrideRequiresMesh { node: Id<Node> },
    OverrideSurfaceInvalid { reason: SurfaceIssue },
    OverrideTransformInvalid { reason: TransformIssue },
    OverrideRadiusOutOfRange { radius_m: f64 },
    OverrideDeltaOutOfRange { component: u8, value: f64 },
    OverrideOutputUnavailable { instance: Id<GeneratorInstance> },
    OverridePixelModeMismatch,
    OverridePixelOutsideView { x: i32, y: i32 },
    OverridePixelViewMismatch { binding: Id<RenderBinding>, frame: u32 },
    OverridePixelEntryParked { kind: ConflictKind },
    OverrideFrameOutOfRange { binding: Id<RenderBinding>, frame: u32, first: u32, last: u32 },
    OverrideHostMismatch { layer: Id<OverrideLayer>, host: OverrideHost },
    OverridePaletteRemapInvalid { index: u32 },
    // conflict.*
    ConflictNotFound { conflict: Id<Conflict> },
    ConflictCandidateInvalid { kind: ConflictKind },
    ConflictNotBakeable { kind: ConflictKind },
    // bake.*
    BakeNotGenerated { node: Id<Node> },
    BakeNothingToBake,
    BakeOpenConflicts { layer: Id<OverrideLayer>, count: u32 },
    BakeUnsupportedPayload { entry: OverrideEntryKey, payload: &'static str },
    BakeHashMismatch { before: ContentHash, after: ContentHash },
    BakeLimitExceeded { limit: EditLimit, value: u64, max: u64 },
    BakeLayerDisabled { layer: Id<OverrideLayer> },
    BakeSharedNode { node: Id<Node> },
    BakeParkedEntries { frame: u32, count: u32 },
    BakeConfirmationRequired { expected: u32, actual: u32 },
    BakeNoStamp { cel: Id<Cel> },
    OverrideInvalidTargetStage { stage: EvalStage },
    OverrideNotDrifted { entry: OverrideEntryKey },
    OverridePropertyNotOrphaned { path: SmolStr },
    OverridePropertyPathInvalid { path: SmolStr },
}
```

### type:EditLimit — Limit named in a limit error

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EditLimit { Layers, Entries, DocumentEntries, GeometryPerNode, SurfacePerNode, PixelPerLayer, PixelTiles, Nodes, ViewPixels }
```

### type:SurfaceIssue — Reason of a surface validation error

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SurfaceIssue { UOutOfRange, VOutOfRange, RegionEmpty, RegionOutsideUnit, RegionTooNarrow, NonFinite, ShadingBiasOutOfRange, NoSurface, CentreNotCovered }
```

### type:TransformIssue — Reason of a transform validation error

- **Owner:** EDIT

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransformIssue { QuaternionNotUnit, ScaleTooSmall, ScaleTooLarge, ScaleNotPositive, NonFinite }
```

The `reason` detail of `err:override.transform_invalid` is the snake_case name of the variant: `quaternion_not_unit`,
`scale_too_small`, `scale_too_large`, `scale_not_positive`, `non_finite`.

The `reason` detail of `err:override.surface_invalid` is the snake_case name of the `SurfaceIssue` variant (`u_out_of_range`, `v_out_of_range`, `region_empty`, `region_outside_unit`, `region_too_narrow`, `non_finite`, `shading_bias_out_of_range`, `no_surface`, `centre_not_covered`).

`EditLimit` values map to the `limit` detail of §2 by their names in snake case.

## 2. Codes

| Code | Raised by | Condition | Details |
|---|---|---|---|
| `err:override.layer_not_found` | `override.*`, `conflict.list`, `bake.layer` | the layer is not in `Document::overrides` | `layer` |
| `err:override.entry_not_found` | `override.entry_*`, `override.dependencies` | the layer has no entry with this key | `layer`, `entry` |
| `err:override.target_not_found` | `layer_create`, `entry_add`, `entry_set`, `pixel_paint`, `bake.raster_detach` | the host or binding is absent from the document or project, including a layer whose host was deleted (the only code for an absent binding) | `host` |
| `err:override.host_mismatch` | `entry_add`, `entry_set`, `pixel_paint` | the anchor names an asset (Bone), binding (Pixel) or scene object (World) other than the host of the layer (model.md §6.2, ADR-0519) | `layer`, `host` |
| `err:override.host_in_use` | none | Withdrawn: asset deletion no longer checks layers, because deleting a host leaves an orphan layer whose entries are parked (ADR-0519, superseding ADR-0514 §4). | (none) |
| `err:override.palette_remap_invalid` | `remap_pixel_payloads`, called inside the transaction of each RAS `cmd:palette.*` command that returns a `PaletteIndexMap` (`add`, `remove`, `move`, `resize`, `sort`, `import`; `raster/palette.md` section 8.4, `_interfaces.md` RAS-2). ART commands never call it (ART-1). | the index map is not total over the sprite's palette size | `index` |
| `err:override.limit_exceeded` | all `override.*` writes | a limit of model.md §6.1 would be exceeded | `limit`, `value`, `max` |
| `err:override.anchor_incompatible` | `entry_add`, `entry_set`, `layer_create` | payload, space and host pairing not in model.md §6.2, or the payload kind changed | `payload`, `space` |
| `err:override.anchor_unresolved` | `entry_add`, `entry_set` (Active entries only), and the guard of `effective_asset` (precedence.md §3.1) | the anchor does not resolve in the `BaseTree` of the host asset, which for an Object or Surface node also means that the node does not belong to the host (model.md §6.2) | `anchor` |
| `err:override.requires_mesh` | `entry_add`, `entry_set` | a Geometry payload on a node without `Geometry::Mesh` | `node` |
| `err:override.surface_invalid` | `entry_add`, `entry_set` | rectangle or coordinate invalid (AC-EDIT-008.2, 008.3), the part has no surface, or, for a Geometry payload, the centre of the anchor cannot be evaluated: `mesh_surface_point` on the tier-0 mesh of the node fails although the part exists, because `(u, v)` is covered by no triangle of the part (`reason` = `centre_not_covered`, AC-EDIT-006.5, DEF-EDIT-R11-300) | `reason` |
| `err:override.transform_invalid` | `entry_add`, `entry_set` | quaternion norm, scale range or non-finite component (AC-EDIT-007.2) | `reason` |
| `err:override.radius_out_of_range` | `entry_add`, `entry_set` | radius not in `(0, GEOMETRY_RADIUS_MAX_M]` | `radius_m` |
| `err:override.delta_out_of_range` | `entry_add`, `entry_set` | a delta component outside `[-DELTA_MAX_M, DELTA_MAX_M]` | `component`, `value` |
| `err:override.output_unavailable` | `entry_add`, `qry:override.effective_trace` and `qry:override.effective_hash`, `bake.*`, `conflict.bake` | the generator output of the instance is not in the derived store; the caller requests the evaluation job first | `instance` |
| `err:override.pixel_mode_mismatch` | `pixel_paint`, `conflict.keep` | patch colour mode differs from the sprite mode, or a `Clear` patch has pixels; for `conflict.keep` on `ViewChanged`, the sprite mode differs from the payload mode | (none) |
| `err:override.pixel_outside_view` | `pixel_paint`, `conflict.keep` | a covered pixel lies outside the view raster | `x`, `y` |
| `err:override.pixel_view_mismatch` | `pixel_paint` | the pixel entry for this binding frame is parked with `ViewChanged` (painted for another view) | `binding`, `frame` |
| `err:override.pixel_entry_parked` | `pixel_paint` | the pixel entry for this binding frame is parked with a kind other than `ViewChanged` | `kind` |
| `err:override.frame_out_of_range` | `pixel_paint`, `bake.raster_detach` | `frame` is outside the inclusive `RenderBinding::frame_range` of the binding, that is `frame < first` or `frame > last` (model.md §6.2, one definition of pixel frame validity, DEF-EDIT-R11-302) | `binding`, `frame`, `first`, `last` |
| `err:conflict.not_found` | `conflict.*`, `qry:conflict.get`, `qry:conflict.preview` | the conflict is not in `Document::conflicts` (resolved conflicts are removed) | `conflict` |
| `err:conflict.candidate_invalid` | `conflict.reanchor` | the candidate is not in the conflict's candidates, no longer resolves, or the kind does not offer re-anchoring (model.md §7.1) | `kind` |
| `err:conflict.not_bakeable` | `conflict.bake` | the kind and payload are not bakeable (model.md §7.1) | `kind` |
| `err:bake.not_generated` | `bake.node` | the node is stored, already `Baked`, or not in the effective tree | `node` |
| `err:bake.nothing_to_bake` | `bake.instance`, `bake.layer` | the instance produces no unstored generated node, or the layer has no entries | (none) |
| `err:bake.open_conflicts` | `bake.layer` | the layer has at least one conflict other than `SurfaceStretched` | `layer`, `count` |
| `err:bake.unsupported_payload` | `bake.layer` | an entry is a Surface or Pixel payload, or a Transform payload whose anchor is BoneLocal or World (ADR-0515) | `entry`, `payload` |
| `err:bake.layer_disabled` | `bake.layer` | the layer is disabled | `layer` |
| `err:bake.shared_node` | `bake.layer`, `conflict.bake` | another layer has a Geometry or Transform entry on a node the bake touches | `node` |
| `err:bake.parked_entries` | `bake.raster_detach` | a Pixel entry of the frame is Parked | `frame`, `count` |
| `err:bake.hash_mismatch` | all `bake.*` | `EffectiveHash` or the composed pixels changed by the bake (INV-EDIT-009) | `before`, `after` |
| `err:bake.limit_exceeded` | `bake.*`, `conflict.bake` | a bake would exceed `nodes` or `view_pixels` | `limit`, `value`, `max` |
| `err:bake.confirmation_required` | `bake.rebake` | policy `Replace` without `confirm_lose_manual` equal to the contested pixel count of the dry run (architecture/derived-content.md §6.5 case 4) | `expected`, `actual` |
| `err:bake.no_stamp` | `bake.rebake` | the cel has no `BakeStamp` (an authored cel is not re-baked) | `cel` |
| `err:override.invalid_target_stage` | `override.entry_add`, `override.scope_change` | a correction names a `target_stage` outside `Shade`, `Stack`, `Constrain` (derived-content.md §3) | `stage` |
| `err:override.not_drifted` | `override.accept_drift` | the entry is not in state `Applied(Drifted)` | `entry` |
| `err:override.property_not_orphaned` | `override.property_rebind`, `override.property_discard` | the property override is not `Orphaned` | `path` |
| `err:override.property_path_invalid` | `override.property_rebind` | the new path does not exist on the holder's definition or has another value kind | `path` |

Codes that are defined by other owners and returned by EDIT: `err:validate.project_not_open`, `err:project.not_found`,
`err:document.not_found`, `err:validate.invalid_name`, `err:validate.id_exhausted` (DATA, PER), `err:asset.not_found`,
`err:node.not_found` (DATA), `err:node.generated_readonly` (DATA, when a stored-tree command is applied to a generated node),
`err:generator.instance_not_found` (SYN, `bake.instance` with an instance that is not in the document; details as SYN defines them),
and the codes of ASE's pure functions that `bake.raster_detach` calls (`bake.md` §6, ADR-0520). `err:validate.id_exhausted` is also
returned by the post-transition step `edit.reconcile` when a conflict id cannot be allocated (reconciliation.md §1).

## 3. Rules

1. A command that returns any code of §2 leaves the document unchanged (contracts §4, AC-EDIT-023.2).
2. Details keys are exactly those in the table, in that spelling. A code with `(none)` has no details.
3. Errors are returned for reachable inputs only. An internal inconsistency found after a successful check (for example, a
   reanchor that does not resolve afterwards) is refused with the code that describes the consequence of the failed
   precondition (`err:conflict.candidate_invalid`), and it is a bug under INV-EDIT-005.
4. `err:override.output_unavailable` is not a failure of the document: the caller evaluates the instance (SYN) and retries.
