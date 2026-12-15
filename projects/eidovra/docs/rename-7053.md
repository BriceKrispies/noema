# WG-7053 rename inventory (working file, delete before the final check)

This file names the reference editor on purpose, because it is the map from old names to new ones. It is a
transient working record of WG-7053: delete it once the rewrite is gated, since the acceptance grep must find nothing.

Neutral vocabulary: the area is the "pixel editor"; the abbreviation `ASE` becomes `PXL` (same length, so
identifier widths and table layouts do not move); "parity" directories become "classic" ones. REQ, AC, TEST, INV and DEF
numbers do not change.

## 1. Path rename map

| Old | New | Count |
|---|---|---|
| `spec/editor/pixel-editor/` (whole tree) | `spec/editor/pixel/` | 98 files |
| `spec/editor/pixel-editor/parity/` | `spec/editor/pixel/classic/` | 6 |
| `spec/editor/pixel-editor/parity-gaps/` | `spec/editor/pixel/classic-gaps/` | 29 |
| `spec/requirements/product-pixel-editor-editing.md` | `spec/requirements/product-pixel-editing.md` | 1 |
| `spec/traceability/pixel-editor-parity.md` | `spec/traceability/pixel-editor.md` | 1 |
| `spec/traceability/pixel-editor-parity-tools.md` | `spec/traceability/pixel-editor-tools.md` | 1 |
| `spec/traceability/pixel-editor-parity-cli.md` | `spec/traceability/pixel-editor-cli.md` | 1 |
| `docs/pixel-editor-coverage.md` | `docs/pixel-editor-coverage.md` | 1 |
| `tools/eidovra-spec/translation/report-pixel-editor-structure.md` | `.../report-pixel-structure.md` | 1 |
| `tools/eidovra-e2e/scenarios/ase/` | `tools/eidovra-e2e/scenarios/pxl/` | 13 |
| `tools/fixtures/specval/**/spec/editor/pixel-editor/` | `.../spec/editor/pixel/` | about 300 |
| `spec/reviews/{deficiencies,resolutions,routing}/rN-ase-X.*` | `rN-pxl-X.*` | 90 |
| `spec/reviews/{resolutions,routing}/rN-parity.*` | `rN-classic.*` | 17 |
| area prefix in `tools/specval.py` `AREAS["ASE"] = "editor/pixel-editor/"` | `AREAS["PXL"] = "editor/pixel/"` | 1 |

Removed instead of renamed (section 3): `gallery/img/20-pixel-editor*.webp`, `scenarios/journey/journey-pixel-editor-file.yaml`,
`spec/editor/pixel-editor/formats/ase-chunks*.md`.

The script that applies the map (git-tracked text files only) applies one ordered list of substitutions to both paths and
contents, so a path and every reference to it stay in step:

1. `pixel-editor-parity-tools` / `-cli` / plain: `pixel-editor-tools` / `-cli` / `pixel-editor`
2. `product-pixel-editor-editing`, `pixel-editor-coverage`, `eidovra-pixel-editor`, `report-pixel-editor-structure`: `product-pixel-editing`, `pixel-editor-coverage`, `eidovra-pixel`, `report-pixel-structure`
3. `editor/pixel-editor`: `editor/pixel`
4. `parity-gaps`: `classic-gaps`; `parity/part-`: `classic/part-`; review labels `rN-parity`: `rN-classic`
5. the abbreviation as a whole token: `ASE`: `PXL`, `Ase`: `Pxl`, `ase`: `pxl` (a token is delimited by non-letters, so `BASE`, `CASE`, `PHASE`, `ViewEase` are untouched)

Prose words (the product name, "parity", "X's Y" possessives) are not touched by the script; Haiku restates them from
`restate-batches-7053.md`.

## 2. Id rename map (distinct ids, measured)

| Family | Old | New | Distinct ids |
|---|---|---|---|
| requirements | `REQ-ASE-nnn` | `REQ-PXL-nnn` | 541 |
| criteria | `AC-ASE-nnn.m` | `AC-PXL-nnn.m` | 1488 |
| tests | `TEST-ASE-nnn` | `TEST-PXL-nnn` | 555 |
| invariants | `INV-ASE-nnn` | `INV-PXL-nnn` | 33 |
| deficiencies | `DEF-ASE-Rn-nnn` | `DEF-PXL-Rn-nnn` | 376 |
| owner text | `Owner: ASE`, `ASE (part A)` | `PXL` | about 4700 mentions |
| e2e capabilities | `cap:ase.part-a.*`, `cap:ase.part-c.*`, `cap:ase.part-d-*`, `cap:ase.gap.*` | `cap:pxl.*` | 19 |
| e2e area flag | `--area ase` | `--area pxl` | 1 |
| types | `type:AseError`, `type:Ase<X>Case`, `AseBaseCase`, ... | `type:Pxl...` | about 40 |
| harness types | `ase_command_case`, `ase_stroke_case`, ... (about 60 shapes) | `pxl_*_case` | |
| harness functions | `ase.before`, `ase.create_fixture`, `ase.cel_at`, ... (about 120 names) | `pxl.*` | |
| review labels | `conv-rN-ase-a`, `confirm-`, `fixer-`, `verify-`, `final-`, `integ-`, `review-`, `fix-` | `...-pxl-a` | |
| parity review labels | `conv-rN-parity`, `confirm-rN-parity` | `...-classic` | |
| Lean and Noema docs | `eid.spec.REQ-ASE-400`, `eid.spec.ac-ase-498.1`, `AC-ASE-497.2` | `...PXL...` | 11 files outside `projects/eidovra` |
| Noema plugin test token | `REQ-ASE-99999` in `plugins/noema-lang/NlSource/Writer.lean` | `REQ-PXL-99999` | 1 |
| ADR ids | `ADR-nnnn` (numeric, no name in the id) | unchanged | 0 |
| term ids | no `term:` id contains the name | unchanged | 0 |
| python identifiers | none carries the name except `AREAS["ASE"]`, `DECODERS` (`"pixel-editor"`, removed in section 3) and the strings of `specval_fixtures.py` | `PXL`, `editor/pixel/...` | |

Identifiers that carry the file format and are removed, not renamed (section 3): `limit.ase_input_bytes_max`,
`limit.ase_canvas_pixels_max`, `limit.ase_chunks_per_frame_max`, `limit.ase_cel_pixels_max`,
`limit.ase_decoded_bytes_max`, `limit.ase_encode_output_max`, `fuzz_ase_decode`, `decode_ase`, `encode_ase`,
`palette.ase_entry_size`, `exp.ase_*`, `prefs.pixel-editor_format.cel_content`, `type:AseHeader`, `type:AseFormatWarning`,
`type:AsePalette`, `cap:journey.pixel-editor-file`, `read_pixel-editor_format`, `write_pixel-editor_format`.

## 3. File-format material to remove (plan; the final list is in the commit that removes it)

- `spec/editor/pixel-editor/formats/ase-chunks.md` and `ase-chunks-requirements.md`: REQ 600..619, their AC and TEST. The
  shared commands defined in `ase-chunks.md` section 8 (`cmd:sprite.import`, `qry:sprite.probe`, `qry:sprite.encode`,
  `cmd:sprite.export_file`, `SpriteCommand`, `SpriteQuery`, `ProbeResult`, the import and export errors, section 8.5)
  serve PNG, GIF and the other formats and are moved to a new `formats/commands.md`, minus the native-format parts.
- The format row in `formats/index.md`, `FormatId::Ase` and `AseFormatWarning` in `formats/types.md`, the source `S-ASE-SPEC`.
- `.ase-palette` (the palette-chunk container, `AsePalette`) in `raster/palette-formats.md`, ADR-0355, `export/raster-maps.md`,
  `export/compile-pipeline.md`, `verification/fuzzing.md`.
- Brush-library `.ase` brush chunks (`_interfaces.md` of parts A, C, D).
- `.ase` limits and decoders in `security/resource-limits.md`, `security/untrusted-input.md` (U2), `verification/test-data.md`,
  `verification/property-catalogue.md`.
- `scenarios/journey/journey-pixel-editor-file.yaml`, the `pixel-editor` entry of `DECODERS` in `tools/e2e_inventory.py` and the
  decoder in `tools/eidovra-e2e/e2e.py`, `cap:journey.pixel-editor-file`, its `known-gaps` entry.
- Comparison harness against the product: conformance vectors `pixel-editor-1.3.18/` (blend and ink tuples, `.ase` sample files).
- Screenshots: `gallery/img/20-pixel-editor.webp`, `20-pixel-editor-t.webp` and the gallery entry; `review-images/timeline-current-vs-proposed.png`
  (Eidovra mockup whose caption text names the product and cannot be edited in place).
  Kept: `spec/frontend/mockups/reference/pixel-edit-top-left.png` (a mockup of another, invented application).
