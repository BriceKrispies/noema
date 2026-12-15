# WG-7053 restatement batches (working file, delete before the final check)

Task-ID: WG-7053. This file names the product on purpose, so it is deleted with `rename-7053.md` before the last `git grep`.

State after the rename, the format removal and the Noema doc rewording: **415 files** still match `git grep -il -E "pixel-editor||"` (this file and `rename-7053.md` excluded), holding **1909 matching lines**. They are grouped below into **22 batches** of at most about 30 KB of *matching-line text* each (measured in bytes of the lines that contain the name; the files themselves are far larger, so an agent reads the matching lines with a little context, not the whole file). Six generated files are not batched, see section 3.

## 1. How to restate (guide)

Goal: the behaviour stays, the product name goes. Every sentence that gave a requirement by comparison to the reference editor now states what Eidovra does, in Eidovra's own words. Nothing that is a requirement, a number, a key chord, a limit, an id or a formal block changes meaning.

Rules:
1. Words to remove everywhere: the product name in any case or compound (`pixel editor`, `pixel-editor`, `the pixel editor's`, `pixel editor-compatible`, `.pixel-editor-extension`, `user.pixel-editor-brushes`), the company (``), the author handle (``), its web addresses (`pixel-editor.org`, `community.pixel-editor.org`, `blog.pixel-editor.org`, `github.com/pixel-editor/...`, `whatsnew.fyi/product/pixel-editor`), its source file names quoted as evidence (`drawing_state.cpp` and the like), and its version numbers (`v1.3.18`, `1.3.18.6`, `1.3.11-beta1`).
2. Use these neutral words: "the pixel editor" (the product Eidovra is), "classic editing" (the family of behaviours that follow established pixel-editor practice), "the reference behaviour" only where a comparison is the point of an owner decision. Never name another product. Keep Eidovra's own names (`editor/pixel/`, `classic/`, `classic-gaps/`, `REQ-PXL-...`).
3. A comparison with no content beyond the name is deleted ("as in pixel editor", "as pixel editor does"). A sentence that carried a rule keeps the rule, stated directly.
4. "Stated difference" notes that say how Eidovra differs from the product become plain statements of the Eidovra rule; the contrast half is dropped. If a sentence only exists to say "the product has no X", delete the sentence unless the absence is itself a requirement ("Eidovra has no X").
5. Evidence tables of sources (`S1..S17` rows in `baseline.md`, "Sources, fetched ..." paragraphs): remove the product's address and page title; keep the row (the claim it supports) with the source column reworded to "reference editor documentation (no address kept)" or, when the claim is Eidovra's own decision, "decision". Do not invent sources. Do not delete a source id that other files cite.
6. Do not touch ids (REQ-/AC-/TEST-/INV-/DEF-/ADR-), counts in `<!--n:...-->` markers, or `cmd:`/`qry:`/`err:`/`type:` names. If a heading or `term:` definition is reworded, the generated indexes pick it up when the lead regenerates them; do not edit generated files.
7. Files that quote spec text as evidence (`tools/prose_checks/*.json` fields `source_text`, `must_contain`, `check`; `docs/prose-pilot-*`; `docs/prose-audit/*.tsv`; `tools/eidovra-spec/*`) must carry the same restated wording as the spec line they quote, or the prose check that compares them fails. When you restate a spec sentence that a prose check quotes (`git grep -n "<first words of the sentence>" tools/prose_checks`), change the check text the same way.
8. Historical records (`spec/reviews/**`, `tools/eidovra-spec/ledger-*`, `docs/briefs/*`) keep their facts; only the name, company, handle and addresses are replaced by the neutral words.
9. After a batch: `git grep -n -i -E "pixel-editor||" -- <your files>` must print nothing, and `python -I tools/specval.py --check` (from `projects/eidovra`) must still say 0 errors. Do not run anything else.

## 2. Before and after (real text)


**Example 1: `baseline.md` title and product row**

Before: `# pixel editor parity baseline / | Product | pixel editor (animated sprite editor and pixel art tool) |`

After: `# Pixel editor classic baseline / | Product | the pixel editor (animated sprite editor and pixel art tool) |`

**Example 2: A source row (`baseline.md`, rule 5)**

Before: `| S3 | pixel editor docs: Ink | https://www.pixel-editor.org/docs/ink/ | Five inks: Simple (default), Alpha Compositing, Copy Alpha+Color, Lock Alpha, Shading | Fetched 2026-12-07 |`

After: `| S3 | Reference editor documentation: Ink (no address kept) | none | Five inks: Simple (default), Alpha Compositing, Copy Alpha+Color, Lock Alpha, Shading | Fetched 2026-12-07 |`

**Example 3: Comparison with no content (`ADR-1648`, rule 3)**

Before: `a. **Empty crossings show nothing.** Only real cels carry a mark (the 8-point dot); an empty crossing is the bare grid, as in pixel editor.`

After: `a. **Empty crossings show nothing.** Only real cels carry a mark (the 8-point dot); an empty crossing is the bare grid.`

**Example 4: A rule carried by the comparison (`ADR-1648`, rule 3)**

Before: `2. **(2) A new sprite starts with a transparent cel.** `cmd:sprite.create` without a background creates, besides the frame and the layer, one image cel at (Layer 1, frame 1) whose pixel buffer is the canvas size and holds no tile (every pixel the mode's empty value), as pixel editor does.`

After: `2. **(2) A new sprite starts with a transparent cel.** `cmd:sprite.create` without a background creates, besides the frame and the layer, one image cel at (Layer 1, frame 1) whose pixel buffer is the canvas size and holds no tile (every pixel the mode's empty value).`

**Example 5: An owner decision about a comparison (`ADR-1648`, rule 3)**

Before: `9. **Owner decisions after the fourth critic round (2026-12-14).** The owner saw the pixel editor's timeline next to the built one and decided:`

After: `9. **Owner decisions after the fourth critic round (2026-12-14).** The owner saw the reference timeline next to the built one and decided:`

**Example 6: A requirement title (`product-pixel-editing.md`)**

Before: `# Product requirements: pixel editor parity and non-destructive editing`

After: `# Product requirements: classic pixel editing and non-destructive editing`

**Example 7: A statement that names the baseline (`product-pixel-editing.md`)**

Before: `- **Statement:** The pixel editor feature-parity baseline is versioned, every option of the baseline is mapped to a requirement or refused with a stated reason, and the traceability matrix is exhaustive and free of unmapped rows.`

After: `- **Statement:** The classic-editing baseline is versioned, every option of the baseline is mapped to a requirement or refused with a stated reason, and the traceability matrix is exhaustive and free of unmapped rows.`

**Example 8: A parameterised rule with the product named as the source (`colour-management.md`, rule 4)**

Before: `- **A profile that is not evaluable** (source or target, section 3): Convert behaves as the pixel editor's does (its conversion object is empty): no pixel is changed and the target profile is set, so it equals Assign,`

After: `- **A profile that is not evaluable** (source or target, section 3): Convert changes no pixel and sets the target profile, so it equals Assign,`

**Example 9: A sentence about the product's own list (`colour-management.md`)**

Before: `The list of profiles pixel editor shows is what the operating system reports.`

After: `The list of profiles shown is what the operating system reports.`

**Example 10: An absent chord (`ui:` row, rule 4)**

Before: `| — (pixel editor names no chord) |`

After: `| — (no chord) |`

**Example 11: A product-named extension kind (`extensions.md`)**

Before: `### REQ-PXL-1039 — Every pixel editor extension kind is covered`

After: `### REQ-PXL-1039 — Every extension kind is covered`

**Example 12: A glossary source definition (`term:sprite`, rule 6; the glossary is regenerated)**

Before: `The pixel editor-compatible raster container of frames, layers and cels in one document.`

After: `The raster container of frames, layers and cels in one document.`

**Example 13: A gallery sentence (`gallery/index.html`)**

Before: `The menu bar was redesigned after comparing it with the pixel editor's.`

After: `The menu bar was redesigned after comparing it with common pixel editors' menus.`


## 3. Not batched

Generated files that carry the name only because a source file does; the lead regenerates them with `python -I tools/specval.py` after all batches (no hand edits):

- `spec/decisions/README.md` (12 lines)
- `spec/glossary.md` (1 lines)
- `spec/reviews/deficiency-summary.md` (3 lines)
- `spec/traceability/commands.md` (25 lines)
- `spec/traceability/registry.json` (310 lines)
- `spec/traceability/requirements-index.md` (8 lines)

`projects/eidovra/docs/rename-7053.md` and this file are deleted by the lead before the final check.

## 4. Batches

### Batch 01 (editor, 69 lines, 24207 bytes of matching text)

- `spec/editor/non-destructive/bake.md` (1 lines, 128 bytes)
- `spec/editor/non-destructive/fx-bake.md` (1 lines, 297 bytes)
- `spec/editor/non-destructive/pt-fonts.md` (1 lines, 180 bytes)
- `spec/editor/non-destructive/pt-refboard.md` (1 lines, 780 bytes)
- `spec/editor/pixel/baseline.md` (30 lines, 6481 bytes)
- `spec/editor/pixel/brushes.md` (2 lines, 267 bytes)
- `spec/editor/pixel/classic-gaps/action-modifiers.md` (24 lines, 11689 bytes)
- `spec/editor/pixel/classic-gaps/brush-cursor.md` (3 lines, 1377 bytes)
- `spec/editor/pixel/classic-gaps/brush-slots.md` (6 lines, 3008 bytes)

### Batch 02 (editor, 79 lines, 29513 bytes of matching text)

- `spec/editor/pixel/classic-gaps/colour-management.md` (15 lines, 8742 bytes)
- `spec/editor/pixel/classic-gaps/colour-ui.md` (11 lines, 2112 bytes)
- `spec/editor/pixel/classic-gaps/editor-options-gaps.md` (5 lines, 1313 bytes)
- `spec/editor/pixel/classic-gaps/extensions.md` (20 lines, 7928 bytes)
- `spec/editor/pixel/classic-gaps/file-commands.md` (8 lines, 3987 bytes)
- `spec/editor/pixel/classic-gaps/filters-indexed.md` (20 lines, 5431 bytes)

### Batch 03 (editor, 108 lines, 29952 bytes of matching text)

- `spec/editor/pixel/classic-gaps/frame-layer-tag-commands.md` (10 lines, 3534 bytes)
- `spec/editor/pixel/classic-gaps/index.md` (5 lines, 728 bytes)
- `spec/editor/pixel/classic-gaps/input-run-command.md` (15 lines, 5921 bytes)
- `spec/editor/pixel/classic-gaps/layer-merge.md` (3 lines, 499 bytes)
- `spec/editor/pixel/classic-gaps/menu-mnemonics.md` (3 lines, 1303 bytes)
- `spec/editor/pixel/classic-gaps/paste-reference.md` (10 lines, 2126 bytes)
- `spec/editor/pixel/classic-gaps/playback-modes.md` (7 lines, 2453 bytes)
- `spec/editor/pixel/classic-gaps/resize-rotate.md` (7 lines, 1853 bytes)
- `spec/editor/pixel/classic-gaps/scripting.md` (35 lines, 8833 bytes)
- `spec/editor/pixel/classic-gaps/sequence-cli.md` (2 lines, 386 bytes)
- `spec/editor/pixel/classic-gaps/session-help.md` (11 lines, 2316 bytes)

### Batch 04 (editor, 102 lines, 29922 bytes of matching text)

- `spec/editor/pixel/classic-gaps/slice-ops.md` (4 lines, 877 bytes)
- `spec/editor/pixel/classic-gaps/stabilizer.md` (7 lines, 3195 bytes)
- `spec/editor/pixel/classic-gaps/tiled-drawing.md` (2 lines, 1217 bytes)
- `spec/editor/pixel/classic-gaps/timeline-marks.md` (5 lines, 1182 bytes)
- `spec/editor/pixel/classic-gaps/tool-options.md` (6 lines, 2363 bytes)
- `spec/editor/pixel/classic-gaps/transfer-profile.md` (7 lines, 1220 bytes)
- `spec/editor/pixel/classic-gaps/view-frame-mask-gaps.md` (11 lines, 5766 bytes)
- `spec/editor/pixel/classic-gaps/view.md` (10 lines, 2871 bytes)
- `spec/editor/pixel/classic-gaps/wheel-actions.md` (15 lines, 5785 bytes)
- `spec/editor/pixel/classic/part-a.md` (9 lines, 1029 bytes)
- `spec/editor/pixel/classic/part-b.md` (26 lines, 4417 bytes)

### Batch 05 (editor, 162 lines, 29506 bytes of matching text)

- `spec/editor/pixel/classic/part-c.md` (8 lines, 890 bytes)
- `spec/editor/pixel/classic/part-d-preferences.md` (10 lines, 2156 bytes)
- `spec/editor/pixel/classic/part-d-session.md` (13 lines, 1973 bytes)
- `spec/editor/pixel/classic/part-d.md` (22 lines, 3778 bytes)
- `spec/editor/pixel/color-image/adjustments.md` (6 lines, 696 bytes)
- `spec/editor/pixel/color-image/canvas-and-size.md` (15 lines, 2285 bytes)
- `spec/editor/pixel/color-image/convert-replace.md` (8 lines, 1007 bytes)
- `spec/editor/pixel/color-image/filters.md` (10 lines, 1149 bytes)
- `spec/editor/pixel/colour.md` (4 lines, 507 bytes)
- `spec/editor/pixel/formats/_interfaces.md` (1 lines, 73 bytes)
- `spec/editor/pixel/formats/modern-formats.md` (28 lines, 9123 bytes)
- `spec/editor/pixel/formats/other-formats.md` (15 lines, 2853 bytes)
- `spec/editor/pixel/formats/png-gif.md` (7 lines, 1411 bytes)
- `spec/editor/pixel/index.md` (6 lines, 554 bytes)
- `spec/editor/pixel/selection/_interfaces.md` (3 lines, 359 bytes)
- `spec/editor/pixel/selection/clipboard.md` (2 lines, 162 bytes)
- `spec/editor/pixel/selection/commands.md` (4 lines, 530 bytes)

### Batch 06 (editor, 102 lines, 18912 bytes of matching text)

- `spec/editor/pixel/selection/drop-and-modifiers.md` (13 lines, 5044 bytes)
- `spec/editor/pixel/selection/index.md` (4 lines, 452 bytes)
- `spec/editor/pixel/selection/modify-and-slots.md` (1 lines, 120 bytes)
- `spec/editor/pixel/selection/shapes-and-wand.md` (1 lines, 117 bytes)
- `spec/editor/pixel/selection/state.md` (1 lines, 81 bytes)
- `spec/editor/pixel/sheets/index.md` (6 lines, 2117 bytes)
- `spec/editor/pixel/shortcuts/index.md` (18 lines, 3922 bytes)
- `spec/editor/pixel/shortcuts/requirements.md` (2 lines, 212 bytes)
- `spec/editor/pixel/structure/_interfaces.md` (1 lines, 146 bytes)
- `spec/editor/pixel/structure/cels.md` (3 lines, 389 bytes)
- `spec/editor/pixel/structure/frames.md` (2 lines, 229 bytes)
- `spec/editor/pixel/structure/grid-guides.md` (3 lines, 417 bytes)
- `spec/editor/pixel/structure/index.md` (10 lines, 1262 bytes)
- `spec/editor/pixel/structure/layers.md` (2 lines, 206 bytes)
- `spec/editor/pixel/structure/slices.md` (1 lines, 117 bytes)
- `spec/editor/pixel/structure/sprite.md` (3 lines, 476 bytes)
- `spec/editor/pixel/structure/tags.md` (2 lines, 256 bytes)
- `spec/editor/pixel/structure/types.md` (3 lines, 326 bytes)
- `spec/editor/pixel/tilemaps/index.md` (1 lines, 94 bytes)
- `spec/editor/pixel/tilemaps/tilemap-edit.md` (1 lines, 116 bytes)
- `spec/editor/pixel/tilemaps/tilesets.md` (2 lines, 337 bytes)
- `spec/editor/pixel/timeline/behaviour.md` (1 lines, 117 bytes)
- `spec/editor/pixel/timeline/index.md` (10 lines, 910 bytes)
- `spec/editor/pixel/timeline/onion-skin.md` (1 lines, 120 bytes)
- `spec/editor/pixel/timeline/playback.md` (4 lines, 608 bytes)
- `spec/editor/pixel/transform/resampling.md` (3 lines, 351 bytes)
- `spec/editor/pixel/transform/transform.md` (3 lines, 370 bytes)

### Batch 07 (other-spec, 128 lines, 29859 bytes of matching text)

- `review.md` (22 lines, 4228 bytes)
- `spec/README.md` (2 lines, 172 bytes)
- `spec/animation/drivers.md` (1 lines, 105 bytes)
- `spec/animation/references.md` (2 lines, 179 bytes)
- `spec/architecture/contracts.md` (7 lines, 1057 bytes)
- `spec/architecture/rulings-r1.md` (3 lines, 633 bytes)
- `spec/architecture/runtime.md` (1 lines, 2294 bytes)
- `spec/automation/_interfaces.md` (3 lines, 614 bytes)
- `spec/automation/cli.md` (9 lines, 1153 bytes)
- `spec/automation/index.md` (4 lines, 417 bytes)
- `spec/automation/tests.md` (1 lines, 82 bytes)
- `spec/data-model/prefixes.md` (1 lines, 55 bytes)
- `spec/export/_interfaces.md` (1 lines, 113 bytes)
- `spec/export/atlas-sheet.md` (14 lines, 1464 bytes)
- `spec/export/compile-requirements.md` (2 lines, 177 bytes)
- `spec/export/index.md` (1 lines, 128 bytes)
- `spec/frontend/application-shell/arch-workspace-system.md` (3 lines, 1207 bytes)
- `spec/frontend/application-shell/command-palette.md` (1 lines, 128 bytes)
- `spec/frontend/application-shell/documents-and-fullscreen.md` (1 lines, 326 bytes)
- `spec/frontend/application-shell/focus-and-keyboard.md` (1 lines, 255 bytes)
- `spec/frontend/application-shell/menus-animation-physics-scene.md` (1 lines, 191 bytes)
- `spec/frontend/application-shell/menus-file-edit-view-image-layer-select.md` (1 lines, 406 bytes)
- `spec/frontend/application-shell/window-and-chrome.md` (1 lines, 130 bytes)
- `spec/frontend/design-system/chrome.md` (2 lines, 247 bytes)
- `spec/frontend/design-system/icons.md` (1 lines, 225 bytes)
- `spec/frontend/design-system/tokens.md` (2 lines, 1197 bytes)
- `spec/frontend/mockups/reference/pixel-edit-top-left.md` (2 lines, 185 bytes)
- `spec/frontend/mockups/x-export-compilation.svg` (1 lines, 57 bytes)
- `spec/frontend/panels/animation-timeline.md` (8 lines, 2153 bytes)
- `spec/frontend/panels/index.md` (1 lines, 74 bytes)
- `spec/frontend/panels/selection-properties.md` (1 lines, 351 bytes)
- `spec/frontend/viewport/manipulation.md` (1 lines, 65 bytes)
- `spec/frontend/viewport/state.md` (2 lines, 960 bytes)
- `spec/frontend/workspaces/cross-workspace-ui.md` (2 lines, 1018 bytes)
- `spec/frontend/workspaces/pixel-edit.md` (5 lines, 3265 bytes)
- `spec/frontend/workspaces/scene-composition.md` (1 lines, 366 bytes)
- `spec/frontend/workspaces/three-d.md` (1 lines, 191 bytes)
- `spec/implementation/dependency-graph.md` (11 lines, 1516 bytes)
- `spec/implementation/work-packages-2.md` (2 lines, 669 bytes)
- `spec/implementation/work-packages-3.md` (2 lines, 1806 bytes)

### Batch 08 (other-spec, 101 lines, 15238 bytes of matching text)

- `spec/mcp/_interfaces.md` (1 lines, 190 bytes)
- `spec/mcp/generic-tools.md` (1 lines, 108 bytes)
- `spec/mcp/hosting.md` (1 lines, 137 bytes)
- `spec/persistence/autosave-recovery.md` (1 lines, 125 bytes)
- `spec/persistence/commands-project-document.md` (1 lines, 118 bytes)
- `spec/persistence/external-changes.md` (1 lines, 320 bytes)
- `spec/persistence/history-undo.md` (1 lines, 125 bytes)
- `spec/platforms/technology-baseline.md` (1 lines, 187 bytes)
- `spec/raster/blend-modes.md` (10 lines, 961 bytes)
- `spec/raster/colour-modes.md` (4 lines, 381 bytes)
- `spec/raster/compositing.md` (3 lines, 325 bytes)
- `spec/raster/dithering.md` (2 lines, 279 bytes)
- `spec/raster/hardware-profiles.md` (1 lines, 136 bytes)
- `spec/raster/index.md` (4 lines, 410 bytes)
- `spec/raster/palette-formats.md` (7 lines, 1012 bytes)
- `spec/raster/palette-tools.md` (2 lines, 473 bytes)
- `spec/raster/palette.md` (3 lines, 299 bytes)
- `spec/raster/scaling-rotation.md` (2 lines, 270 bytes)
- `spec/raster/testing.md` (1 lines, 51 bytes)
- `spec/rendering/camera.md` (2 lines, 248 bytes)
- `spec/requirements/product-foundations.md` (1 lines, 592 bytes)
- `spec/requirements/product-pixel-editing.md` (9 lines, 1649 bytes)
- `spec/requirements/product.md` (1 lines, 169 bytes)
- `spec/requirements/source-brief.md` (5 lines, 321 bytes)
- `spec/requirements/tests-prd-features.md` (3 lines, 503 bytes)
- `spec/traceability/identifiers.md` (1 lines, 72 bytes)
- `spec/traceability/pixel-editor-cli.md` (4 lines, 435 bytes)
- `spec/traceability/pixel-editor-tools.md` (6 lines, 1004 bytes)
- `spec/traceability/pixel-editor.md` (18 lines, 3369 bytes)
- `spec/verification/e2e.md` (1 lines, 228 bytes)
- `spec/verification/tests-prd.md` (3 lines, 741 bytes)

### Batch 09 (docs, 93 lines, 23898 bytes of matching text)

- `docs/briefs/expansion-2026-12-12.md` (3 lines, 681 bytes)
- `docs/design/WG-6898-reference-gap.md` (1 lines, 229 bytes)
- `docs/design/behaviour-scenarios.md` (3 lines, 650 bytes)
- `docs/design/criterion-harness.md` (1 lines, 144 bytes)
- `docs/pixel-editor-coverage.md` (80 lines, 12616 bytes)
- `docs/platform-gap-analysis.md` (1 lines, 67 bytes)
- `gallery/index.html` (4 lines, 9511 bytes)

### Batch 10 (decisions, 110 lines, 29852 bytes of matching text)

- `spec/decisions/ADR-0011.md` (4 lines, 673 bytes)
- `spec/decisions/ADR-0018.md` (2 lines, 1203 bytes)
- `spec/decisions/ADR-0134.md` (1 lines, 679 bytes)
- `spec/decisions/ADR-0352.md` (1 lines, 382 bytes)
- `spec/decisions/ADR-0353.md` (2 lines, 802 bytes)
- `spec/decisions/ADR-0354.md` (3 lines, 1324 bytes)
- `spec/decisions/ADR-0355.md` (2 lines, 876 bytes)
- `spec/decisions/ADR-0356.md` (2 lines, 713 bytes)
- `spec/decisions/ADR-0359.md` (2 lines, 741 bytes)
- `spec/decisions/ADR-0450.md` (1 lines, 101 bytes)
- `spec/decisions/ADR-0451.md` (2 lines, 217 bytes)
- `spec/decisions/ADR-0454.md` (2 lines, 227 bytes)
- `spec/decisions/ADR-0455.md` (3 lines, 336 bytes)
- `spec/decisions/ADR-0456.md` (1 lines, 117 bytes)
- `spec/decisions/ADR-0457.md` (1 lines, 400 bytes)
- `spec/decisions/ADR-0458.md` (1 lines, 297 bytes)
- `spec/decisions/ADR-0459.md` (1 lines, 236 bytes)
- `spec/decisions/ADR-0460.md` (1 lines, 217 bytes)
- `spec/decisions/ADR-0461.md` (2 lines, 437 bytes)
- `spec/decisions/ADR-0462.md` (1 lines, 220 bytes)
- `spec/decisions/ADR-0463.md` (1 lines, 250 bytes)
- `spec/decisions/ADR-0464.md` (1 lines, 341 bytes)
- `spec/decisions/ADR-0466.md` (1 lines, 143 bytes)
- `spec/decisions/ADR-0467.md` (2 lines, 151 bytes)
- `spec/decisions/ADR-0468.md` (3 lines, 275 bytes)
- `spec/decisions/ADR-0469.md` (3 lines, 320 bytes)
- `spec/decisions/ADR-0470.md` (2 lines, 226 bytes)
- `spec/decisions/ADR-0471.md` (1 lines, 108 bytes)
- `spec/decisions/ADR-0472.md` (1 lines, 114 bytes)
- `spec/decisions/ADR-0473.md` (2 lines, 234 bytes)
- `spec/decisions/ADR-0474.md` (2 lines, 244 bytes)
- `spec/decisions/ADR-0475.md` (1 lines, 121 bytes)
- `spec/decisions/ADR-0477.md` (1 lines, 117 bytes)
- `spec/decisions/ADR-0478.md` (3 lines, 384 bytes)
- `spec/decisions/ADR-0479.md` (1 lines, 125 bytes)
- `spec/decisions/ADR-0481.md` (1 lines, 357 bytes)
- `spec/decisions/ADR-0482.md` (2 lines, 607 bytes)
- `spec/decisions/ADR-0483.md` (1 lines, 324 bytes)
- `spec/decisions/ADR-0484.md` (1 lines, 471 bytes)
- `spec/decisions/ADR-0489.md` (2 lines, 1219 bytes)
- `spec/decisions/ADR-0492.md` (1 lines, 267 bytes)
- `spec/decisions/ADR-0493.md` (1 lines, 256 bytes)
- `spec/decisions/ADR-0494.md` (2 lines, 514 bytes)
- `spec/decisions/ADR-0495.md` (1 lines, 269 bytes)
- `spec/decisions/ADR-0496.md` (4 lines, 1122 bytes)
- `spec/decisions/ADR-0497.md` (1 lines, 210 bytes)
- `spec/decisions/ADR-0498.md` (1 lines, 149 bytes)
- `spec/decisions/ADR-0499.md` (1 lines, 297 bytes)
- `spec/decisions/ADR-0658.md` (2 lines, 548 bytes)
- `spec/decisions/ADR-0752.md` (1 lines, 122 bytes)
- `spec/decisions/ADR-0757.md` (5 lines, 542 bytes)
- `spec/decisions/ADR-0773.md` (3 lines, 386 bytes)
- `spec/decisions/ADR-0807.md` (3 lines, 786 bytes)
- `spec/decisions/ADR-0965.md` (1 lines, 339 bytes)
- `spec/decisions/ADR-0976.md` (2 lines, 522 bytes)
- `spec/decisions/ADR-1006.md` (1 lines, 357 bytes)
- `spec/decisions/ADR-1150.md` (2 lines, 1581 bytes)
- `spec/decisions/ADR-1151.md` (1 lines, 327 bytes)
- `spec/decisions/ADR-1152.md` (2 lines, 596 bytes)
- `spec/decisions/ADR-1153.md` (1 lines, 411 bytes)
- `spec/decisions/ADR-1154.md` (1 lines, 260 bytes)
- `spec/decisions/ADR-1155.md` (2 lines, 1673 bytes)
- `spec/decisions/ADR-1156.md` (2 lines, 673 bytes)
- `spec/decisions/ADR-1157.md` (1 lines, 370 bytes)
- `spec/decisions/ADR-1173.md` (1 lines, 946 bytes)

### Batch 11 (decisions, 74 lines, 29241 bytes of matching text)

- `spec/decisions/ADR-1181.md` (5 lines, 1831 bytes)
- `spec/decisions/ADR-1182.md` (2 lines, 883 bytes)
- `spec/decisions/ADR-1183.md` (1 lines, 368 bytes)
- `spec/decisions/ADR-1184.md` (2 lines, 762 bytes)
- `spec/decisions/ADR-1189.md` (2 lines, 1504 bytes)
- `spec/decisions/ADR-1190.md` (1 lines, 488 bytes)
- `spec/decisions/ADR-1191.md` (1 lines, 405 bytes)
- `spec/decisions/ADR-1192.md` (1 lines, 352 bytes)
- `spec/decisions/ADR-1193.md` (2 lines, 1426 bytes)
- `spec/decisions/ADR-1194.md` (2 lines, 1175 bytes)
- `spec/decisions/ADR-1197.md` (2 lines, 720 bytes)
- `spec/decisions/ADR-1198.md` (3 lines, 703 bytes)
- `spec/decisions/ADR-1199.md` (1 lines, 423 bytes)
- `spec/decisions/ADR-1200.md` (1 lines, 489 bytes)
- `spec/decisions/ADR-1201.md` (1 lines, 639 bytes)
- `spec/decisions/ADR-1202.md` (2 lines, 757 bytes)
- `spec/decisions/ADR-1205.md` (2 lines, 762 bytes)
- `spec/decisions/ADR-1206.md` (2 lines, 853 bytes)
- `spec/decisions/ADR-1207.md` (1 lines, 416 bytes)
- `spec/decisions/ADR-1208.md` (1 lines, 480 bytes)
- `spec/decisions/ADR-1209.md` (5 lines, 1272 bytes)
- `spec/decisions/ADR-1210.md` (2 lines, 603 bytes)
- `spec/decisions/ADR-1211.md` (3 lines, 1253 bytes)
- `spec/decisions/ADR-1215.md` (3 lines, 755 bytes)
- `spec/decisions/ADR-1216.md` (1 lines, 539 bytes)
- `spec/decisions/ADR-1223.md` (1 lines, 582 bytes)
- `spec/decisions/ADR-1225.md` (1 lines, 283 bytes)
- `spec/decisions/ADR-1229.md` (5 lines, 1279 bytes)
- `spec/decisions/ADR-1230.md` (2 lines, 591 bytes)
- `spec/decisions/ADR-1231.md` (1 lines, 343 bytes)
- `spec/decisions/ADR-1232.md` (2 lines, 905 bytes)
- `spec/decisions/ADR-1233.md` (2 lines, 541 bytes)
- `spec/decisions/ADR-1237.md` (4 lines, 1815 bytes)
- `spec/decisions/ADR-1238.md` (1 lines, 429 bytes)
- `spec/decisions/ADR-1239.md` (2 lines, 920 bytes)
- `spec/decisions/ADR-1240.md` (2 lines, 1080 bytes)
- `spec/decisions/ADR-1242.md` (2 lines, 615 bytes)

### Batch 12 (decisions, 65 lines, 26486 bytes of matching text)

- `spec/decisions/ADR-1245.md` (3 lines, 1829 bytes)
- `spec/decisions/ADR-1246.md` (2 lines, 833 bytes)
- `spec/decisions/ADR-1247.md` (3 lines, 1016 bytes)
- `spec/decisions/ADR-1248.md` (3 lines, 2146 bytes)
- `spec/decisions/ADR-1249.md` (3 lines, 708 bytes)
- `spec/decisions/ADR-1250.md` (2 lines, 499 bytes)
- `spec/decisions/ADR-1251.md` (3 lines, 1003 bytes)
- `spec/decisions/ADR-1252.md` (3 lines, 577 bytes)
- `spec/decisions/ADR-1253.md` (3 lines, 478 bytes)
- `spec/decisions/ADR-1254.md` (2 lines, 466 bytes)
- `spec/decisions/ADR-1260.md` (3 lines, 1062 bytes)
- `spec/decisions/ADR-1261.md` (3 lines, 860 bytes)
- `spec/decisions/ADR-1262.md` (3 lines, 907 bytes)
- `spec/decisions/ADR-1263.md` (2 lines, 595 bytes)
- `spec/decisions/ADR-1270.md` (2 lines, 801 bytes)
- `spec/decisions/ADR-1271.md` (1 lines, 395 bytes)
- `spec/decisions/ADR-1353.md` (1 lines, 213 bytes)
- `spec/decisions/ADR-1367.md` (1 lines, 191 bytes)
- `spec/decisions/ADR-1504.md` (1 lines, 349 bytes)
- `spec/decisions/ADR-1563.md` (1 lines, 316 bytes)
- `spec/decisions/ADR-1643.md` (5 lines, 2286 bytes)
- `spec/decisions/ADR-1647.md` (2 lines, 1958 bytes)
- `spec/decisions/ADR-1648.md` (13 lines, 6998 bytes)

### Batch 13 (tools, 51 lines, 11691 bytes of matching text)

- `spec/editor/pixel/tools/fill-gradient-effects.md` (5 lines, 697 bytes)
- `spec/editor/pixel/tools/ink-modes.md` (2 lines, 232 bytes)
- `spec/editor/pixel/tools/navigation-picking.md` (7 lines, 1428 bytes)
- `spec/editor/pixel/tools/pencil-eraser-spray.md` (1 lines, 111 bytes)
- `spec/editor/pixel/tools/shapes.md` (4 lines, 967 bytes)
- `spec/editor/pixel/tools/stroke-model.md` (1 lines, 438 bytes)
- `spec/editor/pixel/tools/symmetry-dynamics.md` (11 lines, 1883 bytes)
- `spec/editor/pixel/tools/text-tool.md` (8 lines, 2173 bytes)
- `tools/e2e_inventory.py` (2 lines, 231 bytes)
- `tools/eidovra-spec/formalise-guide.md` (5 lines, 615 bytes)
- `tools/eidovra-spec/ledger-WG-6698.md` (3 lines, 1497 bytes)
- `tools/eidovra-spec/ledger-WG-6701.md` (1 lines, 782 bytes)
- `tools/eidovra-spec/ledger-WG-6789-fw2.md` (1 lines, 637 bytes)

### Batch 14 (tools, 107 lines, 22757 bytes of matching text)

- `tools/eidovra-spec/ledger-WG-6836.md` (96 lines, 20158 bytes)
- `tools/eidovra-spec/ledger-WG-6849-arch.md` (1 lines, 118 bytes)
- `tools/eidovra-spec/ledger-WG-6849-edit.md` (1 lines, 400 bytes)
- `tools/eidovra-spec/ledger-WG-6849-gen.md` (1 lines, 427 bytes)
- `tools/eidovra-spec/ledger-WG-6849-int.md` (1 lines, 192 bytes)
- `tools/eidovra-spec/ledger-WG-6849-scene.md` (2 lines, 786 bytes)
- `tools/eidovra-spec/ledger-WG-6859.md` (4 lines, 378 bytes)
- `tools/eidovra-spec/requests-WG-6849-edit.md` (1 lines, 298 bytes)

### Batch 15 (tools, 29 lines, 9837 bytes of matching text)

- `tools/eidovra-spec/research-WG-6867.md` (29 lines, 9837 bytes)

### Batch 16 (reviews, 154 lines, 29495 bytes of matching text)

- `docs/reviews/wg-7037-tabs/review.md` (3 lines, 444 bytes)
- `spec/reviews/deficiencies/r1-exp.yaml` (6 lines, 1208 bytes)
- `spec/reviews/deficiencies/r1-pxl-a.yaml` (5 lines, 950 bytes)
- `spec/reviews/deficiencies/r1-pxl-c.yaml` (5 lines, 1038 bytes)
- `spec/reviews/deficiencies/r1-pxl-d.yaml` (7 lines, 1434 bytes)
- `spec/reviews/deficiencies/r1-ras.yaml` (7 lines, 1439 bytes)
- `spec/reviews/deficiencies/r2-integration.yaml` (9 lines, 1705 bytes)
- `spec/reviews/deficiencies/r3-integration.yaml` (34 lines, 5109 bytes)
- `spec/reviews/deficiencies/r4-integration.yaml` (12 lines, 2209 bytes)
- `spec/reviews/deficiencies/r5-integration.yaml` (3 lines, 637 bytes)
- `spec/reviews/deficiencies/r6-integration.yaml` (4 lines, 803 bytes)
- `spec/reviews/deficiencies/r7-integration.yaml` (22 lines, 4279 bytes)
- `spec/reviews/deficiencies/r8-integration.yaml` (2 lines, 387 bytes)
- `spec/reviews/deficiencies/r9-integration.yaml` (2 lines, 405 bytes)
- `spec/reviews/resolutions/r10-plat.yaml` (1 lines, 337 bytes)
- `spec/reviews/resolutions/r11-plat.yaml` (1 lines, 375 bytes)
- `spec/reviews/resolutions/r11-pxl-cd.yaml` (1 lines, 129 bytes)
- `spec/reviews/resolutions/r2-exp.yaml` (1 lines, 350 bytes)
- `spec/reviews/resolutions/r2-pxl-d.yaml` (2 lines, 635 bytes)
- `spec/reviews/resolutions/r2-ui-workspaces.yaml` (1 lines, 995 bytes)
- `spec/reviews/resolutions/r3-classic.yaml` (22 lines, 2664 bytes)
- `spec/reviews/resolutions/r3-impl.yaml` (1 lines, 601 bytes)
- `spec/reviews/resolutions/r3-prd.yaml` (2 lines, 727 bytes)
- `spec/reviews/resolutions/r3-pxl-b.yaml` (1 lines, 635 bytes)

### Batch 17 (reviews, 68 lines, 29473 bytes of matching text)

- `spec/reviews/resolutions/r3-pxl-d.yaml` (4 lines, 779 bytes)
- `spec/reviews/resolutions/r4-classic.yaml` (4 lines, 796 bytes)
- `spec/reviews/resolutions/r4-exp.yaml` (3 lines, 1350 bytes)
- `spec/reviews/resolutions/r4-pxl-a.yaml` (1 lines, 706 bytes)
- `spec/reviews/resolutions/r4-pxl-b.yaml` (1 lines, 615 bytes)
- `spec/reviews/resolutions/r4-pxl-d.yaml` (8 lines, 1616 bytes)
- `spec/reviews/resolutions/r5-classic.yaml` (1 lines, 127 bytes)
- `spec/reviews/resolutions/r5-exp.yaml` (1 lines, 498 bytes)
- `spec/reviews/resolutions/r5-per.yaml` (1 lines, 500 bytes)
- `spec/reviews/resolutions/r5-pxl-b.yaml` (1 lines, 261 bytes)
- `spec/reviews/resolutions/r5-pxl-d.yaml` (3 lines, 1004 bytes)
- `spec/reviews/resolutions/r5-ui-panels.yaml` (1 lines, 128 bytes)
- `spec/reviews/resolutions/r6-arch-runtime.yaml` (2 lines, 615 bytes)
- `spec/reviews/resolutions/r6-pxl-b.yaml` (3 lines, 2269 bytes)
- `spec/reviews/resolutions/r6-pxl-c.yaml` (2 lines, 678 bytes)
- `spec/reviews/resolutions/r7-classic.yaml` (7 lines, 2827 bytes)
- `spec/reviews/resolutions/r7-exp.yaml` (1 lines, 329 bytes)
- `spec/reviews/resolutions/r7-impl.yaml` (1 lines, 1256 bytes)
- `spec/reviews/resolutions/r7-plat.yaml` (2 lines, 277 bytes)
- `spec/reviews/resolutions/r7-pxl-ab.yaml` (2 lines, 659 bytes)
- `spec/reviews/resolutions/r7-pxl-cd.yaml` (2 lines, 666 bytes)
- `spec/reviews/resolutions/r7-ui-shell.yaml` (1 lines, 503 bytes)
- `spec/reviews/resolutions/r7-ver.yaml` (3 lines, 1387 bytes)
- `spec/reviews/resolutions/r8-exp.yaml` (1 lines, 460 bytes)
- `spec/reviews/resolutions/r8-pxl-a.yaml` (2 lines, 666 bytes)
- `spec/reviews/resolutions/r8-pxl-d.yaml` (2 lines, 731 bytes)
- `spec/reviews/resolutions/r9-pxl-d.yaml` (2 lines, 579 bytes)
- `spec/reviews/routing/r10-classic.txt` (1 lines, 3196 bytes)
- `spec/reviews/routing/r10-plat.txt` (1 lines, 655 bytes)
- `spec/reviews/routing/r10-pxl-a.txt` (3 lines, 3105 bytes)
- `spec/reviews/routing/r2-ds.txt` (1 lines, 235 bytes)

### Batch 18 (reviews, 59 lines, 29593 bytes of matching text)

- `spec/reviews/routing/r2-exp.txt` (2 lines, 1156 bytes)
- `spec/reviews/routing/r2-pxl-a.txt` (3 lines, 1357 bytes)
- `spec/reviews/routing/r2-pxl-b.txt` (2 lines, 398 bytes)
- `spec/reviews/routing/r2-pxl-c.txt` (2 lines, 398 bytes)
- `spec/reviews/routing/r2-pxl-d.txt` (5 lines, 3444 bytes)
- `spec/reviews/routing/r2-ren.txt` (1 lines, 235 bytes)
- `spec/reviews/routing/r2-ui-panels.txt` (1 lines, 235 bytes)
- `spec/reviews/routing/r2-ui-shell.txt` (1 lines, 235 bytes)
- `spec/reviews/routing/r2-ui-viewport.txt` (1 lines, 235 bytes)
- `spec/reviews/routing/r2-ui-workspaces.txt` (1 lines, 235 bytes)
- `spec/reviews/routing/r3-exp.txt` (2 lines, 1969 bytes)
- `spec/reviews/routing/r3-pxl-d.txt` (3 lines, 3772 bytes)
- `spec/reviews/routing/r3-ui-workspaces.txt` (1 lines, 790 bytes)
- `spec/reviews/routing/r4-classic.txt` (16 lines, 4181 bytes)
- `spec/reviews/routing/r4-exp.txt` (3 lines, 2830 bytes)
- `spec/reviews/routing/r4-pxl-a.txt` (1 lines, 867 bytes)
- `spec/reviews/routing/r4-pxl-d.txt` (6 lines, 4383 bytes)
- `spec/reviews/routing/r4-ui-workspaces.txt` (1 lines, 1082 bytes)
- `spec/reviews/routing/r5-classic.txt` (7 lines, 1791 bytes)

### Batch 19 (reviews, 28 lines, 28013 bytes of matching text)

- `spec/reviews/routing/r5-exp.txt` (2 lines, 2829 bytes)
- `spec/reviews/routing/r5-per.txt` (1 lines, 791 bytes)
- `spec/reviews/routing/r5-pxl-a.txt` (1 lines, 1275 bytes)
- `spec/reviews/routing/r5-pxl-b.txt` (2 lines, 1696 bytes)
- `spec/reviews/routing/r5-pxl-d.txt` (5 lines, 3469 bytes)
- `spec/reviews/routing/r5-ui-workspaces.txt` (1 lines, 1395 bytes)
- `spec/reviews/routing/r6-arch-runtime.txt` (1 lines, 988 bytes)
- `spec/reviews/routing/r6-classic.txt` (3 lines, 1521 bytes)
- `spec/reviews/routing/r6-exp.txt` (1 lines, 1817 bytes)
- `spec/reviews/routing/r6-pxl-b.txt` (1 lines, 1143 bytes)
- `spec/reviews/routing/r6-pxl-d.txt` (3 lines, 2442 bytes)
- `spec/reviews/routing/r7-exp.txt` (1 lines, 2217 bytes)
- `spec/reviews/routing/r7-pxl-a.txt` (1 lines, 409 bytes)
- `spec/reviews/routing/r7-pxl-b.txt` (1 lines, 2087 bytes)
- `spec/reviews/routing/r7-pxl-d.txt` (1 lines, 756 bytes)
- `spec/reviews/routing/r8-classic.txt` (2 lines, 2615 bytes)
- `spec/reviews/routing/r8-data.txt` (1 lines, 563 bytes)

### Batch 20 (reviews, 12 lines, 12063 bytes of matching text)

- `spec/reviews/routing/r8-exp.txt` (1 lines, 2446 bytes)
- `spec/reviews/routing/r8-pxl-a.txt` (2 lines, 1249 bytes)
- `spec/reviews/routing/r8-pxl-d.txt` (2 lines, 1045 bytes)
- `spec/reviews/routing/r9-arch-graph.txt` (1 lines, 548 bytes)
- `spec/reviews/routing/r9-classic.txt` (1 lines, 2299 bytes)
- `spec/reviews/routing/r9-pxl-a.txt` (4 lines, 3611 bytes)
- `spec/reviews/routing/r9-pxl-d.txt` (1 lines, 865 bytes)

### Batch 21 (derived, 133 lines, 57750 bytes of matching text)

- `docs/prose-audit/free-claims.tsv` (133 lines, 57750 bytes)

### Batch 22 (derived, 75 lines, 27762 bytes of matching text)

- `docs/prose-audit/merged.tsv` (23 lines, 3279 bytes)
- `docs/prose-audit/pilot-claims.tsv` (14 lines, 6146 bytes)
- `docs/prose-pilot-claims.jsonl` (15 lines, 14014 bytes)
- `docs/prose-pilot-map/C1.jsonl` (2 lines, 706 bytes)
- `docs/prose-pilot-map/C2.jsonl` (2 lines, 564 bytes)
- `docs/prose-pilot-map/C3.jsonl` (1 lines, 369 bytes)
- `docs/prose-pilot-unchecked.md` (3 lines, 793 bytes)
- `tools/prose_checks/C1.json` (8 lines, 962 bytes)
- `tools/prose_checks/C2.json` (5 lines, 624 bytes)
- `tools/prose_checks/C3.json` (2 lines, 305 bytes)
