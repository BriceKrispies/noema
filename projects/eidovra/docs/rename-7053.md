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

## 3. File-format material removed (final list)

Each line: KIND, id or item, file it lived in, reason. Lines starting OWNER-QUESTION need an owner decision.

### Lead
FILE spec/editor/pixel/formats/pxl-chunks.md: native chunk format spec (sections 1-7, 9-10); generic import/export commands moved to formats/commands.md
FILE spec/editor/pixel/formats/pxl-chunks-requirements.md: REQ-PXL-600..619 (20 REQ), their ACs and TEST-PXL-600..619 (20 TEST), Pxl*Case types
FILE spec/decisions/ADR-0490.md: native format decision
TEXT allow_drop option, err:sprite.export_would_drop_data, pxl.* loss categories, CR-PXL-1, export decision rows, reserved file-only keys

### Helper A1
REQ REQ-VER-024 spec/verification/test-data.md comparison harness: pixel editor 1.3.18 recorded fixtures
AC AC-VER-024.1 spec/verification/test-data.md blend fixtures recorded from the product
AC AC-VER-024.2 spec/verification/test-data.md opacity-order fixtures recorded from the product
AC AC-VER-024.3 spec/verification/test-data.md palette chunk fixtures recorded from the product
TEST TEST-VER-070 spec/verification/tests.md verified only AC-VER-024.1..3
AC AC-VER-021.16 spec/verification/property-catalogue.md native pixel editor format round trip and fuzz_pxl_decode
FUZZ fuzz_pxl_decode spec/verification/fuzzing.md, spec/security/untrusted-input.md native format decoder fuzz target
INPUT U2 spec/security/untrusted-input.md untrusted input row for .pxl/.pixel-editor files (decode_pxl); id U2 left unused
E2E-JOURNEY pixel-editor-file spec/verification/e2e.md journey row for .pixel-editor write and read (file tools/eidovra-e2e/scenarios/journey/journey-pixel-editor-file.yaml still exists, belongs to tools)
LIMIT CHUNKS_PER_FRAME_MAX spec/security/resource-limits.md native format chunk limit
LIMIT per-cel decode bound spec/security/resource-limits.md native format cel decode bound
ERROR-MAPPING err:sprite.format_zlib spec/security/resource-limits.md mapping row for native cel zlib refusal
TYPE PaletteFormat::PxlPalette spec/raster/palette-formats.md, spec/export/raster-maps.md palette container .pxl-palette removed from enum
SECTION palette-formats.md 8.5 PxlPalette spec/raster/palette-formats.md container layout; section number 8.5 left unused (8.6 kept so references stay valid)
FN palette.pxl_entry_size spec/raster/palette-formats.md only used by the PxlPalette size criterion
MEDIATYPE MediaType::PxlPalette spec/export/compile-pipeline.md palette container media type
AC AC-RAS-035.2 spec/raster/blend-modes.md NOT removed: restated against the section 3 formulas (worked values + exhaustive); was recorded fixtures
AC AC-RAS-035.3 spec/raster/blend-modes.md NOT removed: restated as worked example (a=2, cel 65, layer 130 gives 1 vs 0); was recorded fixtures
TEST TEST-RAS-036 spec/raster/testing.md NOT removed: retitled, method exhaustive plus worked example
AC AC-EXP-023.1 spec/export/atlas-sheet.md pixel editor fixture conformance (comparison harness)
FIXTURES reference-consumer 4.5 spec/export/reference-consumer.md pixel editor sheet fixtures (conformance/pixel-editor/)
SECTION Verification gap spec/export/_interfaces.md paragraph naming AC-EXP-023.1 as regression against pinned pixel editor
TEST TEST-EXP-022 spec/export/atlas-sheet.md NOT removed: retitled, verifies AC-EXP-023.2 only (round trip)
REQ REQ-PER-193 spec/persistence/evolution.md pixel editor round trip unchanged
AC AC-PER-193.1 spec/persistence/evolution.md corpus regression against the product
TEST TEST-PER-193 spec/persistence/evolution.md verified only AC-PER-193.1
TEXT evolution.md item 6 spec/persistence/evolution.md pixel editor compatibility paragraph citing ADR-0490 (INV-PER-022 kept)
REFS REQ-PXL-600..619 TEST-PXL-600..619 spec/implementation/work-packages-2.md WP-25 requirement and gate lists
REFS REQ-PXL-578 REQ-PXL-725 TEST-PXL-578 TEST-PXL-725 spec/implementation/work-packages-2.md WP-27 lists named ids that no longer exist
REFS REQ-VER-024 TEST-VER-070 spec/implementation/work-packages-3.md, spec/implementation/dependency-graph.md WP-48 lists and history sentence
REFS REQ-PER-193 TEST-PER-193 spec/implementation/work-packages-4.md WP-60 lists
REFS REQ-PXL-600 spec/requirements/product-pixel-editing.md Realised-by of REQ-PRD-039 (REQ-PRD-039 and AC-PRD-039.1 restated to PNG/GIF/other formats; fixture pixel-editor_format_files dropped)
REPOINT REQ-PXL-610 spec/reference-scenarios/SCN-04-traditional-pixel-art-2.md, SCN-06-cross-platform-2.md re-pointed to REQ-PXL-622 (PNG export, AC-PXL-622.1 deterministic bytes)
REPOINT REQ-PXL-611 REQ-PXL-612 REQ-PXL-614 spec/reference-scenarios/SCN-06-cross-platform-2.md step 9 row: removed, REQ-PXL-622 covers the PNG export
ERROR-REF err:sprite.export_would_drop_data spec/reference-scenarios/SCN-06-cross-platform.md step 9 recovery text removed; request JSON options allow_drop and cel_content removed
REFS AC-PXL-601.4 spec/data-model/serialization.md LayerFlags round trip clause about importing and exporting .pixel-editor; file-bit notes of the LayerFlags table reworded
TEXT miniz_oxide eidovra-pixel dependency spec/architecture/crate-graph.md, spec/architecture/enforcement-lints.md, spec/platforms/technology-baseline.md only existed for native cel zlib codec
TEXT animation references 3.1 spec/animation/references.md, spec/animation/drivers.md Tags chunk citation replaced by pixel editor docs and Eidovra rule (ADR-0661)
TEXT SmartRef::Linked .pixel-editor/.pxl sources spec/editor/non-destructive/fx-smart.md and frontend/panels/edit-fx-smart.md example path
OWNER-QUESTION: spec/architecture/crate-graph.md, enforcement-lints.md, platforms/technology-baseline.md: I removed eidovra-pixel as a direct dependent of miniz_oxide because its only stated reason was the native-format zlib cel c
OWNER-QUESTION: tools/eidovra-e2e/scenarios/journey/journey-pixel-editor-file.yaml and capability cap:journey.pixel-editor-file: the journey (export as .pixel-editor, relaunch, import) still exists in tools (not my scope) while its row in ver
OWNER-QUESTION: spec/animation/references.md 3.1: tag repeat semantics and the fourth (ping-pong reverse) direction were "verified" from the Tags chunk spec; now stated as Eidovra's rule (ADR-0661) with the pixel editor docs page as t
OWNER-QUESTION: spec/export/loss-reports.md lines 74, 88, 187 (lead's file) still name .pixel-editor as an export target (tile_rules_resolved, fx.state_flattened, REQ-EXP-153 "the pixel editor path is unchanged"); spec/export/compile-pipe
OWNER-QUESTION: spec/security/untrusted-input.md: input id U2 and spec/raster/palette-formats.md section 8.5 are left as numbering gaps rather than renumbered.

### Helper A2
SENTENCE ADR-0146 item 12 (.pixel-editor zero duration, pxl-chunks rule 11) spec/decisions/ADR-0146.md depended on removed format; GIF rule kept
SENTENCE ADR-0355 `.pxl-palette` format and pixel editor chunk-layout fixture note; title shortened spec/decisions/ADR-0355.md palette container removed
SENTENCE ADR-0483 .pixel-editor zero-duration decision, REQ-PXL-614, AC-PXL-614.1, pxl-chunks refs spec/decisions/ADR-0483.md format removed
SENTENCE ADR-0498 pixel-editor_format.cel_content preference and cel-type values; title shortened spec/decisions/ADR-0498.md CelContentFormat removed
SENTENCE ADR-1153 REQ-PXL-609 citation spec/decisions/ADR-1153.md requirement deleted
SENTENCE ADR-1155 formats/pxl-chunks.md gamma sentence spec/decisions/ADR-1155.md format removed
SENTENCE ADR-1156 decision (2) cel zlib codec route for eidovra-pixel via miniz_oxide, DEF-PXL-R7-872, pxl-chunks refs; title shortened spec/decisions/ADR-1156.md codec only served the removed format (crate-graph/deny.toml miniz_o
SENTENCE ADR-1248 .pixel-editor files, 0x2007 chunk, pxl-chunks.md, REQ-PXL-609 citations spec/decisions/ADR-1248.md format removed
SENTENCE ADR-1272 .pixel-editor user property sentence and pxl-chunks.md citation spec/decisions/ADR-1272.md format removed
SENTENCE ADR-1474 ADR-0490 and allow_drop special case spec/decisions/ADR-1474.md ADR-0490 deleted
SENTENCE ADR-0493 `.pixel-editor` named as official format spec/decisions/ADR-0493.md format removed
ROW pixel-editor.md File rows (Open/Save .pixel-editor, REQ-PXL-600/619/683 re-pointed to 620/622, ADR-0490), REQ-PXL-609 cite spec/traceability/pixel-editor.md format removed
SENTENCE pixel-editor-tools.md ICC handling in formats/pxl-chunks.md spec/traceability/pixel-editor-tools.md format removed
CAPABILITY cap:journey.pixel-editor-file tools/e2e_inventory.py journey of deleted format
SCENARIO journey-pixel-editor-file.yaml tools/eidovra-e2e/scenarios/journey/ journey of deleted format
DECODER pixel-editor (DECODERS set; no code in e2e.py) tools/e2e_inventory.py format removed
FORMATFILE pxl-chunks.md, pxl-chunks-requirements.md in FORMAT_FILES_NOT_FORMATS/JOURNEY_FORMAT_FILES (commands.md added to FORMAT_FILES_NOT_FORMATS) tools/e2e_inventory.py files deleted
GALLERY entry 20-pixel-editor (+ gallery/img/20-pixel-editor.webp, 20-pixel-editor-t.webp) gallery/index.html product screenshots
IMAGE review-images/timeline-current-vs-proposed.png and its two references in review.md review.md product screenshots
ROW docs/pixel-editor-coverage.md F01 (native .pixel-editor/.pxl all chunks), F11 (uncompressed .pixel-editor); counts 51->49, 55->53, 239->237, 247->245; P18 Pxl palette format, M71 pxl-chunks cite docs/pixel-editor-coverage.md format re
NOTE spec/decisions/README.md is generated: titles of ADR-0355, ADR-0498, ADR-1156 changed, regenerate it
OWNER-QUESTION: REQ-PXL-609 (stored colour-profile, none/sRGB/gamma) was deleted with the format requirements; I removed its citations in ADR-1153/1248 and pixel-editor.md. Colour profile behaviour is covered by classic-gaps/colou

### Helper A3
REQ REQ-PXL-578 spec/editor/pixel/classic/part-c.md pixel editor-produced .pxl fixture comparison (committed product files)
AC AC-PXL-578.1..578.5 spec/editor/pixel/classic/part-c.md part of REQ-PXL-578
TEST TEST-PXL-578 spec/editor/pixel/classic/part-c.md verified only deleted ACs
REQ REQ-PXL-725 spec/editor/pixel/classic/part-d-session.md cel content format option (pixel-editor_format.cel_content) removed
AC AC-PXL-725.1 spec/editor/pixel/classic/part-d-session.md part of REQ-PXL-725
TEST TEST-PXL-725 spec/editor/pixel/classic/part-d-session.md verified only AC-PXL-725.1
TYPE type:PxlExportCelCase spec/editor/pixel/classic/part-d-session.md only used by AC-PXL-725.1
PREF pixel-editor_format.cel_content spec/editor/pixel/classic/part-d-preferences.md,part-d-session.md option removed (group kept empty)
AC AC-PXL-930.2 spec/editor/pixel/classic-gaps/file-commands.md native-format copy round trip
AC AC-PXL-1054.3 spec/editor/pixel/classic-gaps/colour-management.md native-file 0x2007 profile chunk round trip
AC AC-PXL-1080.2 spec/editor/pixel/classic-gaps/playback-modes.md recorded pixel editor playback sequences (product comparison corpus); REQ-PXL-1080 keeps AC-PXL-1080.1 against the reference machine
OWNER-QUESTION: REQ-PXL-720..726 range text (classic/part-d.md line 3, classic/part-d-session.md) now skips REQ-PXL-725; ranges left as is, lead may reword. The preference group pixel-editor_format kept as an empty group (REQ-PXL-720 
OWNER-QUESTION: outside my scope still referencing removed ids (lead): traceability/pixel-editor*.md (REQ-PXL-578, AC-PXL-578.x, REQ-PXL-725), implementation/work-packages-2.md (REQ/TEST-PXL-578), requirements/product-pixel-editin
