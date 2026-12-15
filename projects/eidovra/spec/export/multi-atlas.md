# Atlas sets: multi-document packing with synchronized material-map atlases

Owner: EXP. Decisions: ADR-1477 (one placement solution drives every channel of a set). Requirements: REQ-EXP-170 to REQ-EXP-174.
Extends `atlas-sheet.md` (packing, trim §3.1, extrusion §3.2, padding §3.3). That file packs the inputs of one profile into one texture. This file adds sets that span documents and keep several channel textures (colour, normal, material index, depth) cell-for-cell identical.

## 1. Model

### type:AtlasSet

- **Owner:** EXP

```rust
/// Prefix `ats`. Stored in `Project::atlas_sets` (DATA request CR-EXP-2).
pub struct AtlasSet {
    pub id: Id<AtlasSet>,
    pub name: ExportName,
    pub inputs: Vec<SetInput>,             // 1..=4096 in order; order is significant for placement
    pub layout: AtlasLayout,               // atlas-sheet.md §1; padding, extrusion, trim, max_side, pot apply to every channel
    pub channels: Vec<SetChannel>,         // 1..=4, the first is the driver
    pub mode: SetMode,
}

pub struct SetInput {
    pub document: Id<Document>,            // the document that holds the source; may differ between inputs
    pub input: AtlasInput,                 // compile-pipeline.md §2
    pub name_prefix: SmolStr,              // at most 32 bytes; makes entry names unique across documents
}

pub enum SetChannel { Colour, Normal, MaterialIndex, Depth }

pub enum SetMode {
    /// One set: all inputs in one placement solution; one texture per channel.
    Single,
    /// Split into as many pages as needed (`max_side` per page); each page has one placement solution and one texture per channel.
    Paged { max_pages: u8 },               // 1..=64
}
```

The **driver channel** is the first of `channels`. Placement is computed once, from the driver's trimmed rectangles, with the packer of `atlas-sheet.md` §2; every other channel is rendered into **the same placements**. Placement therefore depends only on the driver's sizes, never on the content of other channels.

## 2. Synchronization rules

1. **Identical geometry.** For every entry, the slot rectangle, content rectangle, trim offset and source size are equal in every channel texture. Every channel texture has the same width and height.
2. **Trim is decided on the union.** With `trim = true` the content rectangle of an entry is the bounding box of pixels that are non-transparent in **any** channel (alpha above 0 in Colour or Normal, a non-zero index in MaterialIndex, a non-background depth in Depth), so no channel loses content the others keep. A channel shorter than the union is padded with that channel's background value (§3).
3. **Extrusion per channel.** Extrusion copies clamp-to-edge pixels for the Colour channel as in `atlas-sheet.md` §3.2. For index and depth data, interpolated or blended values are meaningless, so the extruded ring copies the nearest content value exactly (the same clamp rule, no filtering); the normal channel copies the nearest vector unchanged. No channel's extrusion invents a value that is not present in its own content.
4. **Padding.** Gutters are the background value of the channel (§3).
5. **Names and metadata.** One metadata file per set lists each entry once with the common rectangle and the file name of each channel texture. A channel absent for an entry (a source with no material data) is a loss item `material.channels_missing` (`loss-reports.md`) and the cell holds the background value.
6. **Source frames.** An input's frames map to entries as in `atlas-sheet.md` §1; names are `<name_prefix><title> <frame>`, unique across documents (`err:export.name_collision` otherwise).

## 3. Background values

| Channel | Format | Background |
|---|---|---|
| Colour | RGBA8 PNG | `(0, 0, 0, 0)` |
| Normal | RGBA8 PNG | `(128, 128, 255, 0)` (a flat normal, alpha 0 marks no data) |
| MaterialIndex | u16 little-endian per pixel | `0` (the "no material" index of raster-maps.md §7) |
| Depth | u32 little-endian per pixel | the maximum code `0xFFFF_FFFF` (the far plane) |

## 4. Commands and queries

### cmd:export.atlas_set_create — Create an atlas set

- **Satisfies:** REQ-EXP-170
- **Payload:** `{ project: Id<Project>, set: AtlasSetSpec }` (the type of §1 without `id`)
- **Result:** `Id<AtlasSet>`
- **Errors:** `err:project.not_found`, `err:export.set_invalid`, `err:document.not_found`, `err:export.source_not_found`, `err:export.name_invalid`, `err:export.name_taken`, `err:validate.id_exhausted`
- **Undo:** One step removes it.
- **Surfaces:** MCP tool `export_atlas_set_create`; CLI `eidovra export atlas-set-create`; UI: `ui:panel.scene_pipelines` Atlas sets tab.

### cmd:export.atlas_set_update — Replace an atlas set

- **Satisfies:** REQ-EXP-170
- **Payload:** `{ project, id: Id<AtlasSet>, set: AtlasSetSpec }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.set_not_found`, `err:export.set_invalid`, `err:document.not_found`, `err:export.source_not_found`, `err:export.name_invalid`, `err:export.name_taken`
- **Undo:** One step restores the previous set.
- **Surfaces:** MCP tool `export_atlas_set_update`; CLI `eidovra export atlas-set-update`; UI: `ui:panel.scene_pipelines` Atlas sets tab.

### cmd:export.atlas_set_delete — Delete an atlas set

- **Satisfies:** REQ-EXP-170
- **Payload:** `{ project, id }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:export.set_not_found`, `err:export.set_in_use`
- **Undo:** One step restores it.
- **Surfaces:** MCP tool `export_atlas_set_delete`; CLI `eidovra export atlas-set-delete`; UI: `ui:panel.scene_pipelines` Atlas sets tab context menu.

A set named by a `PackAtlasSet` stage is in use.

### qry:export.atlas_set_plan — Preview the packing

- **Satisfies:** REQ-EXP-171
- **Parameters:** `{ project, id: Id<AtlasSet> }`
- **Result:** `SetPlan { pages: Vec<PagePlan { width: u32, height: u32, placements: Vec<Placement>, occupancy: u32 }>, channels: Vec<SetChannel>, losses: LossReport }` with `occupancy` the used area in parts per thousand.
- **Errors:** `err:project.not_found`, `err:export.set_not_found`, `err:export.atlas_overflow`, `err:export.atlas_input_too_large`, `err:export.name_collision`

The plan runs trim and packing on the driver channel only (no encoding of other channels), and is the same placement the pack produces.

### qry:export.atlas_set_list — List atlas sets

- **Satisfies:** REQ-EXP-170
- **Parameters:** `{ project }`
- **Result:** `Vec<AtlasSetSummary { id, name, inputs: u32, channels: Vec<SetChannel>, mode }>` ordered by name then id.
- **Errors:** `err:project.not_found`

The pack itself is the `PackAtlasSet` stage of a pipeline (`pipelines.md`) or the compile of a profile target `ExportTarget::AtlasSet { set }` (appended variant, request CR-EXP-1), whose outputs are `{t}/page-{page:02}.{channel}.png` or `.bin` and `{t}.json`.

## 5. Requirements

### REQ-EXP-170 — Atlas sets are stored values
- **Statement:** Atlas sets are project content with validated structure, created, updated and deleted by commands with undo; a set in use cannot be deleted.
- **Priority:** must

#### AC-EXP-170.1 — Validation
- **Criterion:** `atlas_set_create` rejects 0 and 4,097 inputs, 0 and 5 channels, a repeated channel, `Paged` with 0 or 65 pages, a `name_prefix` over 32 bytes and an unknown document, with `err:export.set_invalid` (details `index`, `reason`) or `err:document.not_found`; each success is undone by one `history.undo`; deleting a set named by a pipeline returns `err:export.set_in_use`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(3), pipeline_with_pack_stage("s1")].
do := [create_with_inputs(0), create_with_inputs(4097), create_with_channels(0), create_with_channels(5), create_repeated_channel(), create_paged(0), create_paged(65), create_long_prefix(), create_unknown_document(), delete("s1")].
expect := [error_codes_1_to_8_all("export.set_invalid"), error_code(9) == "document.not_found", error_code(10) == "export.set_in_use"].
```

### REQ-EXP-171 — All channels share one placement
- **Statement:** For every set, every channel texture has the same size and every entry has the identical slot, content rectangle, trim offset and source size in every channel; the plan equals the pack.
- **Priority:** must

#### AC-EXP-171.1 — Channel alignment
- **Criterion:** For 2,000 generated sets of 1 to 200 inputs over 1 to 4 documents and 1 to 4 channels, every entry's `Placement` is equal across the channel textures, the texture sizes are equal, and the placements equal `qry:export.atlas_set_plan`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, atlas_set_case, holds(exp.placements_equal_across_channels(S)) & holds(exp.texture_sizes_equal(S)) & holds(exp.pack_placements(S) == exp.plan_placements(S))).
evidence := sampled(gen.AtlasSetCase, 2000).
```

### REQ-EXP-172 — Trim on the union and per-channel extrusion
- **Statement:** The trimmed rectangle is the union bounding box over channels; each channel extrudes by copying its own nearest content value; gutters hold the channel's background; no channel invents a value.
- **Priority:** must

#### AC-EXP-172.1 — Union trim, extrusion and gutters
- **Criterion:** For 2,000 generated entries with content in different regions per channel, the content rectangle equals the union bounding box, every extruded pixel of every channel equals its clamp-to-edge source pixel exactly, every gutter pixel equals the background of §3, and the set of distinct values of the MaterialIndex and Depth textures is a subset of the source values plus the background.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, atlas_entry_case, holds(exp.content_rect(E) == exp.union_bounding_box(E)) & holds(exp.extruded_pixels_equal_clamp_source(E)) & holds(exp.gutters_equal_background(E)) & holds(exp.index_depth_values_subset(E))).
evidence := sampled(gen.AtlasEntryCase, 2000).
```

### REQ-EXP-173 — Packing is deterministic and order-defined
- **Statement:** Equal sets give equal bytes on native and wasm32; placement depends only on the driver's trimmed sizes and the input order; documents do not influence placement beyond the sizes.
- **Priority:** must

#### AC-EXP-173.1 — Byte determinism
- **Criterion:** For 500 generated sets, the textures and metadata are byte-identical on native and wasm32 and across 3 runs, and changing a non-driver channel's content without changing the union trim changes no placement.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, atlas_set_case, holds(exp.set_bytes(S) == exp.set_bytes_other_platform(S)) & holds(exp.placements_unchanged_by_non_driver_content(S))).
evidence := sampled(gen.AtlasSetCase, 500).
```

### REQ-EXP-174 — Paging and overflow
- **Statement:** A `Paged` set fills pages in order up to `max_pages`; a `Single` set that does not fit and a `Paged` set that exceeds `max_pages` fail with `err:export.atlas_overflow`; an input larger than a page fails with `err:export.atlas_input_too_large`.
- **Priority:** must

#### AC-EXP-174.1 — Page outcomes
- **Criterion:** A fixture of 300 inputs that needs exactly 3 pages at `max_side` 1024 packs into 3 pages in `Paged { max_pages: 4 }`, fails with `err:export.atlas_overflow` in `Single` and in `Paged { max_pages: 2 }`, and an input of side 2048 fails with `err:export.atlas_input_too_large`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("atlas_set_300_inputs"), max_side(1024)].
do := [pack_paged(4), pack_single(), pack_paged(2), pack_with_oversize_input()].
expect := [pages(1) == 3, error_code(2) == "export.atlas_overflow", error_code(3) == "export.atlas_overflow", error_code(4) == "export.atlas_input_too_large"].
```

## 6. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:export.set_not_found` | No atlas set with the id. | `id` |
| `err:export.set_invalid` | A structure rule of §1 failed. | `index`, `reason` |
| `err:export.set_in_use` | A pipeline stage names the set. | `holders` |

## 7. Tests

### TEST-EXP-170 — Atlas set suite
- **Verifies:** AC-EXP-170.1, AC-EXP-174.1
- **Method:** integration tests of validation, undo, paging and overflow.

### TEST-EXP-171 — Channel synchronization suite
- **Verifies:** AC-EXP-171.1, AC-EXP-172.1, AC-EXP-173.1
- **Method:** property tests of alignment, union trim, extrusion, gutters and determinism.

## Terms (WG-6849)

- **Atlas set** (`term:atlas-set`): A project record of several atlas pages and channel images that share one layout and are packed together (`AtlasSet`).
