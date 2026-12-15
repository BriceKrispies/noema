# Sprite structure (PXL part C): index

Owner: PXL (part C). This directory specifies the pixel editor-compatible structure of a sprite: its frames, layer tree,
cels, tags, slices, grid and guides and sprite-level commands. The timeline (`../timeline/`) and tilemaps (`../tilemaps/`)
are part C's other directories. The parity rows for part C are in `../classic/part-c.md`.

## Files

| File | Content |
|---|---|
| `types.md` | Rust types of the sprite model, ids, derived indexes, tile cells, user data, invariants INV-PXL-400 to INV-PXL-404, INV-PXL-407, INV-PXL-408, reference deletion rules and the closed rule names |
| `sprite.md` | `cmd:sprite.*`, `qry:sprite.info`, `qry:sprite.validate`, canvas placement (the single canvas-size command), authored pixel budget |
| `layers.md` | Layer tree, groups, background and reference layers, layer blend and opacity, the lock table |
| `frames.md` | Frame insert, delete, duplicate, move, reverse, duration |
| `cels.md` | Cel properties, z-index order, linked cels, create, delete, move and copy, tilemap cel rules |
| `tags.md` | Tag range, direction cycles, repeat, colour, listing |
| `slices.md` | Slice keys, nine-slice centre, pivot, resolution by frame |
| `grid-guides.md` | Grid, pixel grid, guides, snapping arithmetic |
| `errors.md` | Error codes of this directory |
| `pure-functions.md` | Pure state functions `sprite_add_raster_layer` and `sprite_write_cel` called by `cmd:bake.raster_detach` (EDIT), the `PxlError` enum, REQ-PXL-579 |
| `_interfaces.md` | Consumes, Provides and Contract issues |

## Template coverage

The twenty sections of `spec/README.md` are covered as follows. Each item names the file that holds the detail.

1. **Purpose.** Provide the pixel editor-compatible sprite model of contracts §3.1: frames, a layer tree, cels, tags, slices, tilesets, grid and guides, and the commands that change them.
2. **Scope.** Every sprite-structure operation of pixel editor v1.3.18 in `../classic/part-c.md`. Out of scope: timeline layout and interaction (UI, with its data rules in `../timeline/`), drawing (part A), selection and transforms (part B), file encoding (part D).
3. **Responsibilities.** Own `Sprite`, `Frame`, `Layer`, `LayerKind`, `Cel`, `Tag`, `Slice`, `Tilemap`, `Tileset` (with `TileCell`), `Grid`, `Guide` and `UserData`; their commands and queries; their invariants.
4. **Explicit non-responsibilities.** Pixel compositing (RAS, `raster/compositing.md`); colour conversion (RAS); blend formulas (RAS, `raster/blend-modes.md`); draw commands (part A); selection masks (part B); file bytes (part D); export layouts (EXP).
5. **Dependencies.** DATA (`Id`, `Document`, counters, `Timestamp`), REN (`FrameRange`, inclusive, `rendering/camera.md` §1), RAS (`PixelBuffer`, `Rgba8`, `BlendMode`, `CompositeParams`), ARCH (commands, errors, session), PER (history), UI (panels), MCP (tool generation). Listed in `_interfaces.md` Consumes.
6. **Data structures.** `types.md` §3 to §10, with Rust blocks.
7. **Public interfaces.** The command and query names of the files in the table above; every command has its payload, result, errors, undo and surfaces in its file.
8. **Functional transformations.** Frame insert and delete (`frames.md`), layer tree edits (`layers.md`), cel creation and linking (`cels.md` §4 and §5), canvas placement by anchor or insets (`sprite.md` §1), tile compaction (`../tilemaps/tilesets.md` §5.2), conversion to tilemap (`../tilemaps/tilemap-edit.md` §3).
9. **Algorithms.** Z-index composite order (`cels.md` §3), holder re-homing (`cels.md` §5.3), tag cycles (`tags.md` §2), slice resolution (`slices.md` §5.2), snapping (`grid-guides.md` §4.1), tile rotation (`../tilemaps/tilesets.md` §3.2).
10. **State transitions.** Every command changes the document in one history entry, or changes session state only (`timeline/playback.md`, `timeline/onion-skin.md`). Refused commands change nothing (contracts §4).
11. **Mathematical semantics.** Integer arithmetic for positions, sizes and indices; `i64` for intermediate bounds; `f64` only for snap coordinates, with round-half-even (contracts §10.7).
12. **Invariants.** INV-PXL-400 to INV-PXL-404, INV-PXL-407 and INV-PXL-408 in `types.md` §11; INV-PXL-405 and INV-PXL-406 in `../tilemaps/tilesets.md` §8.
13. **Error behaviour.** `errors.md`; every command's `Errors` field names its codes.
14. **Edge cases.** Single frame and single layer deletion (`frames.md` §3, `layers.md` §2), holder deletion (`cels.md` §5.3), tag splitting (`frames.md` §5), zero-size slice keys (`slices.md` §5.1), non-square diagonal tiles (`../tilemaps/tilesets.md` §3.3), two-frame ping-pong (`tags.md` §2).
15. **Resource constraints.** Layers 4096; frames 65535; cels 1,000,000; tags 1024; slices 4096; guides 1024; tilesets 256; tiles per tileset 65536; tile area per tileset 16,777,216 pixels; tilemap cells 16,777,216; sprite area 16,777,216 pixels; authored pixel total per sprite 67,108,864 pixels (REQ-PXL-499). Each file's Limits section states its table.
16. **Platform considerations.** All commands are platform-independent and deterministic (contracts §10). Browser and native differ only at the boundary (PLAT).
17. **Security considerations.** Payloads are untrusted agent input. Every numeric field is range-checked before use; text fields are bounded in bytes; no field names a path or a process. Commands need the capabilities of SEC (`_interfaces.md`).
18. **Interaction behaviour.** Summarised in `../timeline/behaviour.md`; the layout belongs to UI.
19. **Testing requirements.** Each file lists its TEST-PXL identifiers with `Verifies` fields. The structure invariants are tested over 10,000 generated sprites (TEST-PXL-400). Under ADR-0015 these property tests are agreement checks: the emitted Rust of this directory and Noema's reference machine run the same generated command sequences, and the results must be equal; the Rust-level test harness is a regression check of the emitted code. The acceptance criteria themselves do not change. File-format facts are compared with committed pixel editor fixtures (TEST-PXL-578, `../classic/part-c.md` §3).
20. **Acceptance criteria.** Each REQ in the files carries its AC blocks. The requirement index is generated into `traceability/requirements-index.md`.

## Decisions

Recorded in `decisions/`: ADR-0457 (tree and derived indexes), ADR-0458 (z-index order), ADR-0459 (linked cels), ADR-0460 (background),
ADR-0461 (reference layers), ADR-0462 (frame, duration and drag decisions), ADR-0463 (tag cycles; its repeat rule is superseded by ADR-0488),
ADR-0464 (tile encoding and tile modes), ADR-0465 (slice keys, grid and snapping), ADR-0466 (session state of view and playback), ADR-0488 (sprite-tag
playback follows the ANI clip sequence). Decisions of this directory without an ADR (lock scope, background colour, creation and link flags, tag names,
no-op writes, the pixel budget per sprite) are stated in the file that owns the command, marked "decision of this file". ADR-0474 and ADR-0475 belong to
part B (selection) and are not cited here.

## Execution

Every command of this directory runs inside `transition` (contracts §4). Its pure work is bounded by a named constant, so it runs inline under
rulings-r1 R2.8 (ADR-0471, ADR-1063, contracts §14) and is not a job: the cel and sprite limits (`cels.md` §11, `sprite.md` REQ-PXL-498 and REQ-PXL-499,
`tilesets.md` §8) bound every loop. Flattening for a preview is a query of the timeline (`timeline/playback.md` §10), and sheet and file output belong to EXP
and part D as jobs or effects.

## References

Verified on 2026-12-07 unless stated.

- pixel editor file format specification, layer flags, layer types, blend codes, cel types and z-index note, tag directions and repeat,
  slice flags, tileset flags and tile masks: https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (fetched).
- pixel editor Layers documentation: https://www.pixel-editor.org/docs/layers/ (fetched; the move, copy and group pages it links were not readable).
- pixel editor Timeline documentation: https://www.pixel-editor.org/docs/timeline/ (fetched; linked pages not readable).
- pixel editor Tags documentation: https://www.pixel-editor.org/docs/tags/ (fetched).
- pixel editor Slices documentation: https://www.pixel-editor.org/docs/slices/ (fetched).
- pixel editor Cels documentation: https://www.pixel-editor.org/docs/cels/ (returned HTTP 404 on 2026-12-07; not used).
- pixel editor Onion Skinning documentation: https://www.pixel-editor.org/docs/onion-skinning/ (fetched).
- pixel editor Tilemap documentation: https://www.pixel-editor.org/docs/tilemap/ (fetched).
