# Loss reports: exporting richer documents to formats that cannot represent everything

Owner: EXP. Decisions: ADR-1473 (loss is a value computed before writing, never an after-the-fact log), ADR-1474 (refuse by default, report on consent; one policy for every target).
Requirements: REQ-EXP-150 to REQ-EXP-154. Generalises the `allow_drop` rule of ADR-0490 (`editor/pixel-editor/formats/ase-chunks.md` §6.1) from the pixel editor format to every export target.

## 1. Terms

- **Loss** (`term:export-loss`): A piece of authored data of the exported sources that the output cannot represent, so a reader of the output cannot recover it.
- **Loss category** (`term:loss-category`): A named kind of loss with a stable id, for example `scene.structure_flattened`, `ase.tile_layers`, `gif.partial_alpha`.
- **Loss policy** (`term:loss-policy`): The decision a request carries for what to do when a loss exists: refuse, or report and write.

## 2. Types

### type:LossPolicy

- **Owner:** EXP

```rust
pub enum LossPolicy {
    /// Default. If any loss exists, the compile fails with `err:export.would_lose_data`; nothing is produced.
    Refuse,
    /// Write the output and attach the report. Categories named in `accept` are accepted; a category not named is still refused.
    Report { accept: Vec<LossCategoryId> },
}
```

`ExportRequest` gains `loss: LossPolicy` (appended; request CR-EXP-1), default `Refuse`. `ExportProfile` gains `loss: LossPolicy` as the profile's stored default. The pixel editor-specific `allow_drop` of ASE is the `Report` policy with every `ase.` category accepted: ASE's `ExportReport.dropped` is this file's `LossReport` restricted to the `ase.` categories (request CR-ASE-1 asks ASE to take its categories from the table of §3).

### type:LossReport

- **Owner:** EXP

```rust
pub struct LossReport {
    pub items: Vec<LossItem>,          // ordered by (category, target, source id)
    pub counts: OrdMap<LossCategoryId, u64>,
    pub accepted: Vec<LossCategoryId>,
    pub digest: ContentHash,           // BLAKE3 of the canonical encoding of items
}

pub struct LossItem {
    pub category: LossCategoryId,
    pub target: u32,                   // index into profile.targets
    pub source: AnyId,                 // the entity whose data is lost
    pub path: SmolStr,                 // location inside the source (`layers/2/tilemap`)
    pub summary: SmolStr,              // one fixed sentence per category, no user-authored text
    pub weight: u64,                   // how much: cells, objects, bytes or pixels, per category
    pub remedy: Option<RemedyId>,      // a stored way to avoid the loss, if one exists (§4)
}
```

### type:LossCategoryId

- **Owner:** EXP

```rust
pub struct LossCategoryId(pub SmolStr);   // `<area>.<name>` of the closed table of section 3, for example `gif.partial_alpha`
```

Every compile result carries a `LossReport` (empty when there is no loss) inside the `ExportManifest` (appended field `loss`, request CR-EXP-1), and a package written with `Report` writes the report as `loss-report.json` next to the manifest (derived path, `compile-pipeline.md` §5). A reader that holds only the output can therefore see what is missing.

## 3. Categories

The table is the closed set. A target adds a category only through this table.

| Category id | Target kinds | Lost data | Weight |
|---|---|---|---|
| `ase.eidovra_only` | `.pixel-editor` sprite export | the Eidovra-only categories of ADR-0490 | one per category present |
| `ase.tile_layers` | `.pixel-editor` | environment tile layers of a scene (sprite tilemaps map to Tilemap chunks and are not lost) | cells |
| `png.layers_flattened` | `Png`, `Atlas` | layers, blend modes and layer effects flattened into one image | layers |
| `png.animation_dropped` | `Png` | frames beyond the selection | frames |
| `gif.partial_alpha` | `Gif` | partial transparency (GIF has 1-bit transparency) | pixels |
| `gif.palette_reduced` | `Gif` | colours above 256 per frame | colours |
| `scene.structure_flattened` | `SceneImage`, `SceneSequence`, `SceneSheet` | nested scenes, groups, overlays, instance identity (only pixels remain) | objects |
| `scene.timeline_baked` | scene sequence and sheet | tracks and markers become frames | tracks |
| `scene.tile_rules_resolved` | scene image, `.pixel-editor`, runtime package without tile data | terrain intent and rules become resolved tiles | cells |
| `scene.collision_dropped` | image targets | colliders and sensors | colliders |
| `scene.custom_properties` | image targets, atlas | custom properties of objects and scenes | properties |
| `scene.camera_dropped` | targets that cannot carry a camera | cameras and the active camera | cameras |
| `runtime.unsupported_collider` | `RuntimePackage` | collider kinds with no ERF encoding | colliders |
| `runtime.generated_unsupported` | `RuntimePackage` | generated bodies with no ERF representation | parts |
| `material.channels_missing` | atlas sets | a channel the set asked for that a source lacks | entries |
| `anim.channel_unsupported` | `RuntimePackage`, skeletal and atlas formats | channels of the targets `LayerTransform`, `EffectParameter`, `SlotAttachment`, `ConstraintInfluence`, `LightingParameter` and `SceneObject` that the format cannot carry | channels |
| `anim.constraint_unsupported` | skeletal formats | bone constraints of RIG kinds (physics constraints keep `err:export.constraint_unsupported`) | constraints |
| `anim.sprite_mesh_dropped` | formats without 2D meshes | sprite meshes: vertices, triangles and weights | meshes |
| `anim.equipment_flattened` | formats without slots | slots, attachments and skin sets (equipment) | slots |
| `anim.markers_audio_dropped` | formats without markers or audio | timeline markers and audio placements | items |
| `anim.instances_flattened` | any clip target | clip instances, flattened into their channels | instances |
| `anim.timelapse_palette` | timelapse GIF | palette quantisation of the recording frames (REQ-ANI-143) | colours |
| `fx.state_flattened` | `Png`, `LayeredPng`, `Gif`, `Apng`, `Atlas`, `.pixel-editor` (unless the owner picks the extension chunk, edit question Q2) | effects, masks, clones, smart objects, vector and text layers and colour cycles flattened to evaluated pixels (`qry:fx.export_loss`) | layers |
| `derived.corrections_flattened` | any raster target | corrections over generated or baked output flattened into the evaluated pixels (`architecture/derived-content.md` §6) | pixels |
| `derived.unbaked_rendered` | any raster target | products not baked, rendered at export time | products |
| `derived.stamps_dropped` | any target | `BakeStamp` records and pinned bases | stamps |
| `view.read_only_opaque` | any target of a view-mode project | opaque unknown items (`persistence/evolution.md` §2) | items |

An existing hard error of EXP (`err:export.collider_unsupported`, `err:export.generated_unsupported`, `err:sprite.export_would_drop_data`) remains the result under `Refuse`, so the existing codes keep their meaning; under a `Report` policy that accepts the category the compile continues and the item is in the report. No category ever changes the bytes of anything the output does represent: loss is omission, never alteration.

## 4. Remedies

A remedy is a stored suggestion the interface can offer: `FlattenFirst`, `UseRuntimePackage` (a target that keeps the structure), `ExportSceneData` (the scene data of `scene-export.md`), `ReducePalette`. A remedy names a command and a payload that would remove the loss; the interface offers it and never applies it itself.

## 5. Preview and commands

### qry:export.loss_preview — Compute the loss without compiling

- **Satisfies:** REQ-EXP-151
- **Parameters:** `{ profile: Id<ExportProfile>, policy: Option<LossPolicy> }` (`None` means the profile's own)
- **Result:** `{ report: LossReport, would_refuse: Vec<LossCategoryId> }`
- **Errors:** `err:export.profile_not_found`, `err:export.source_not_found`

The preview runs the same detection function as compile (`detect_loss(sources, targets) -> Vec<LossItem>`, pure) and does not encode. `would_refuse` is the categories present and not accepted.

### cmd:export.loss_policy_set — Store a profile's loss policy

- **Satisfies:** REQ-EXP-152
- **Payload:** `{ profile: Id<ExportProfile>, policy: LossPolicy }`
- **Result:** `()`
- **Errors:** `err:export.profile_not_found`, `err:export.loss_category_unknown`
- **Undo:** One step restores the previous policy.
- **Surfaces:** MCP tool `export_loss_policy_set`; CLI `eidovra export loss-policy`; UI: `ui:panel.scene_loss_report` policy list.

The one-field form makes a loss acceptance a small, reviewable change: an agent proposing to accept a category does so on its branch and the human sees the one-line diff.

## 6. Behaviour at compile

1. Detect: `detect_loss` over the resolved sources and targets (pure, deterministic).
2. Decide: items whose category is not accepted (all of them under `Refuse`) make the compile fail with `err:export.would_lose_data` (details `categories`, `count`, `first`), producing no package and no write.
3. Otherwise compile as before, attach the report, and add the diagnostic `loss_accepted` (severity Warning) per accepted category.
4. The report digest is part of the package digest (`compile-pipeline.md` §6.2), so two exports that differ only in accepted loss differ in digest.

## 7. Requirements

### REQ-EXP-150 — Loss is detected before writing and never silent
- **Statement:** Every export that omits authored data of its sources either fails with `err:export.would_lose_data` or carries a `LossReport` listing every omission with its category, source and weight; no export drops data without one of the two.
- **Priority:** must

#### AC-EXP-150.1 — Reference loss set
- **Criterion:** For 3,000 generated sources and targets of every kind in the table of §3, the items of the `LossReport` equal the reference set of authored data absent from the output, with no unlisted omission and no listed item that is present in the output.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, export_loss_case, holds(exp.loss_items(E) == exp.reference_omitted_data(E)) & holds(exp.unlisted_omissions(E) == [])).
evidence := sampled(gen.ExportLossCase, 3000).
```

#### AC-EXP-150.2 — Refuse by default
- **Criterion:** A compile of a scene with nested scenes to a `SceneImage` target with the default policy returns `err:export.would_lose_data` naming `scene.structure_flattened`, produces no package and writes no file; with `Report` accepting that category the package is produced with the report and one `loss_accepted` diagnostic.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_nested_scenes, profile_scene_image_target].
do := [compile_default_policy(), compile_report_accepting("scene.structure_flattened")].
expect := [error_code(1) == "export.would_lose_data", categories(1) == ["scene.structure_flattened"], files_written == 0, package_exists(2), report_count(2, "scene.structure_flattened") > 0, diagnostics_named(2, "loss_accepted") == 1].
```

### REQ-EXP-151 — Preview equals the compile
- **Statement:** `qry:export.loss_preview` returns exactly the report that compile attaches or the categories compile refuses.
- **Priority:** must

#### AC-EXP-151.1 — Preview equals compile
- **Criterion:** For 2,000 generated profiles and policies, the preview's items equal the compiled package's `LossReport.items` when compile succeeds, and `would_refuse` equals the `categories` of the error when it fails.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, export_loss_case, holds(exp.preview_items(E) == exp.compiled_items(E)) & holds(exp.preview_refused(E) == exp.error_categories(E))).
evidence := sampled(gen.ExportLossCase, 2000).
```

### REQ-EXP-152 — Acceptance is explicit and per category
- **Statement:** A policy accepts named categories only; an unaccepted category present refuses the export; unknown category ids are rejected; storing a policy is one undoable step.
- **Priority:** must

#### AC-EXP-152.1 — Per-category acceptance
- **Criterion:** With two categories present and only one accepted, compile refuses naming the other; `cmd:export.loss_policy_set` with an unknown id returns `err:export.loss_category_unknown`; undo restores the previous policy.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [profile_with_two_loss_categories].
do := [compile_accepting_one(), loss_policy_set(["no.such"]), loss_policy_set(["gif.partial_alpha"]), undo()].
expect := [error_categories(1) == ["gif.palette_reduced"], error_code(2) == "export.loss_category_unknown", policy_after(3) == accept("gif.partial_alpha"), policy_after(4) == default_policy].
```

### REQ-EXP-153 — Omission only, and the pixel editor path is unchanged
- **Statement:** Loss omits data and never alters represented data; the pixel editor `allow_drop` behaviour of ADR-0490 is the `ase.*` categories of this table with identical bytes and errors.
- **Priority:** must

#### AC-EXP-153.1 — Represented data identical
- **Criterion:** For 1,000 generated documents, the bytes of every output with `Report` accepting all categories equal the bytes of the same output from the sources with the lossy data removed beforehand, and the `.pixel-editor` output with all `ase.*` accepted equals the output of ADR-0490's `allow_drop = true`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, export_loss_case, holds(exp.output_bytes(E) == exp.output_bytes_of_stripped_sources(E)) & holds(exp.ase_output_bytes(E) == exp.ase_allow_drop_bytes(E))).
evidence := sampled(gen.ExportLossCase, 1000).
```

### REQ-EXP-154 — Loss travels with the output
- **Statement:** A written package with accepted loss contains `loss-report.json`, the manifest names the report digest, and the report is identical on native and wasm32.
- **Priority:** must

#### AC-EXP-154.1 — Report file and digest
- **Criterion:** A package compiled with accepted loss contains `loss-report.json` whose digest equals the manifest's `loss.digest`, and the digest is equal on native and wasm32.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [profile_with_accepted_loss].
forward := [compile_and_write()].
backward := [read_loss_report_file(), recompute_digest()].
expect := [digest_equal_manifest, digest_equal_on_wasm32].
```

## 8. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:export.would_lose_data` | The export would omit authored data in categories the policy does not accept. | `categories`, `count`, `first` |
| `err:export.loss_category_unknown` | A category id is not in the table of §3. | `id` |

## 9. Tests

### TEST-EXP-150 — Loss detection suite
- **Verifies:** AC-EXP-150.1, AC-EXP-150.2, AC-EXP-151.1, AC-EXP-153.1
- **Method:** property tests against a reference detector; integration test of the default refusal.

### TEST-EXP-152 — Policy suite
- **Verifies:** AC-EXP-152.1, AC-EXP-154.1
- **Method:** integration test of acceptance, unknown ids and undo; round-trip of the report file.
