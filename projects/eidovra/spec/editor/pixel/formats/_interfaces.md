# Interfaces of ASE part D

Owner: ASE (part D). Covers `formats/`, `sheets/`, `shortcuts/`, `parity/part-d.md`, `parity/part-d-session.md`, `parity/part-d-preferences.md`.
Companion of `editor/pixel-editor/_interfaces.md` (part A). The part A file is not edited here.

## Identifier partition used by this part

| Kind | Range used by part D | Note |
|---|---|---|
| REQ-ASE | 600–799, as assigned by the coordinator | Part D's own sub-ranges are listed below. Contract issue 3. |
| TEST-ASE | 600–799 (same) | |
| INV-ASE | 600–605 | `sheets/index.md` §10 (600–602), `parity/part-d.md` (603), `parity/part-d-session.md` §6 (604, 605) |
| ADR | 0481–0499 | 0490–0499 are accepted and cited by this part. 0481–0483 are new in round 2 (ADR-0481, ADR-0482, ADR-0483). Ruling R6.3. ADR-1229 to ADR-1233 (WG-6836: format set, Export for Twitter, `--noinapp`, power-of-two sheet size, SVG options) are part D's. |

Part D's identifiers, by file:

| File | REQ and TEST |
|---|---|
| `formats/ase-chunks-requirements.md` | REQ-ASE-600..619 |
| `formats/png-gif.md` | REQ-ASE-620..630 |
| `formats/other-formats.md` | REQ-ASE-640..649 |
| `formats/modern-formats.md` | REQ-ASE-980..986, 989, 990 (WG-6836) |
| `sheets/requirements.md` (power-of-two sheet size) | REQ-ASE-987 (WG-6836) |
| `parity/part-d.md` (`--noinapp`) | REQ-ASE-988 (WG-6836) |
| `sheets/requirements.md` | REQ-ASE-650..674 |
| `parity/part-d.md` | REQ-ASE-680..693 |
| `shortcuts/index.md` | REQ-ASE-700..708 |
| `parity/part-d-session.md` §2 | REQ-ASE-720..726 |
| `parity/part-d-preferences.md` | REQ-ASE-727 |
| `parity/part-d-session.md` §3, §4 | REQ-ASE-740..749 (documents), 760..773 (undo) |

REQ-ASE-630 is defined by `formats/png-gif.md`. The numbers 631 to 639, 675 to 679, 694 to 699, 709 to 719, 728 to 739 and 750 to 759 are unassigned and carry no requirement.

## Consumes

Each row names the owner of an identifier and what part D needs from it. A name marked **not yet defined** is referenced by this part but has no definition in its owner's file at the time of writing; it is listed here so the owner can define it (the validator reports these names and this table is where they are accepted).

| Owner | Identifier | What part D needs |
|---|---|---|
| ARCH | `Command` routing for `sprite.*`, `sheet.*`, `prefs.*`, `document.*`, `project.*`, `history.*` (`architecture/commands.md`) | Routing of part D commands |
| ARCH | `Effect::Job(JobRequest)` (`architecture/effects-jobs.md` §3.2) | Not requested by part D. Encoding and sheet rendering are EXP's compile job (`cmd:export.compile`); part D defines no `JobKind`. |
| ARCH | `Effect::PickFile`, `Effect::Notify`, `Effect::Log` | The save dialog, notices, diagnostics. Encoded file writes are not here: they leave the system only as `Effect::WriteFiles` through `cmd:export.write` (EXP, ruling R2.6, `export/compile-pipeline.md`) |
| ARCH | `CommandError`, `ErrorCode`, `ExecutionMode::DryRun`, `Command::EffectResult`, `Command::Transaction` | Error values, `--preview`, job results, one undo entry per transaction |
| ARCH | `SessionState` with the fields `tabs: OpenDocuments` and `clipboard: ClipboardState` (requested: DEF-ARCH-R11-790, DEF-ARCH-R11-791) | Session document set, remembered export options, clipboard, colour state |
| ASE (part D) | `DocumentTab`, `OpenDocuments` (defined in `parity/part-d-session.md` §3.1, owner ASE; stored in `SessionState.tabs`) | Tab order, title, untitled index, active document; dirty is derived through `OpenDocument::is_dirty` |
| DATA | `Id<T>` (prefixes `spr`, `frm`, `lay`, `cel`, `doc`, `prj`), `ContentHash`, canonical encoding (`data-model/serialization.md`) | Identifiers, blob hashes |
| DATA | `Document`, `DocumentKind`, `Project` | Import and document creation |
| PER | `cmd:document.create`, `cmd:project.new`, `cmd:project.open`, `cmd:project.save`, `cmd:project.save_as`, `cmd:project.close`, `cmd:document.close`, `cmd:document.rename` (`persistence/commands-project-document.md`) | File lifecycle; part D defines the format of the content only |
| PER | `history.undo`, `history.redo`, `UndoStack`, `Revision`, `Branch`, dirty tracking, `AffectedRefs` per entry | `parity/part-d-session.md` §3, §4 |
| PER | `err:document.too_many_open`, `err:document.unsaved_changes`, `err:project.not_found`, `err:document.limit_exceeded` | Refusals used in the session and import commands |
| RAS | `RasterRect`, `PixelBuffer`, `Rgba8`, `PixelValue`, `Palette`, `ColorMode`, `BlendMode` (19 variants, `raster/compositing.md`), `PaletteFormat` (`raster/palette-formats.md`), `nearest_index`, `composite`, dithering (`raster/dithering.md`), `round_half_even` (`contracts.md` §10.7) | Pixel model, flattening, sheet composition, palette and dithering options |
| PART C (ASE) | `Sprite`, `Frame`, `Layer`, `Cel`, `Tag`, `Slice`, `Tileset`, `Tilemap`, `ExternalRef`, `UserData`, `PropertyValue` (`structure/types.md`) | The model the codecs read and write (`formats/ase-chunks.md` §3) |
| PART C (ASE) | `cmd:grid.set`, `cmd:sprite.resize_canvas`, `cmd:frame.seek`, `cmd:frame.create`, `cmd:frame.delete` | Defined by part C; the default chords of `shortcuts/index.md` §5 use them |
| PART C and UI (ASE) | `cmd:layer.create` (`structure/layers.md`); `cmd:viewport.set_zoom` with step `In`, `Out` or `Actual`, `cmd:viewport.fit`, `cmd:viewport.set_overlay` with overlay `Grid` and `Visibility::Toggle` (`frontend/viewport/commands.md`) | Defined by their owners. Default chords of `shortcuts/index.md` §5 use them (ruling R7.1 names the MCP form; the view commands are the UI viewport's, not a `view` namespace) |
| PART C (ASE) | `Tileset` (`tilemaps/tilesets.md` §2), tilemap layers (`structure/layers.md`); the tileset export is defined by part D (`sheets/index.md` §3.4); `--split-grid` | Referenced by CLI rows of `parity/part-d.md` §3.2 |
| PART B (ASE) | `type:MaskState` and its `saved` slots (`editor/pixel-editor/selection/state.md`), `cmd:mask.save`, `cmd:mask.load`, `cmd:mask.select_rect`, `cmd:mask.select_all`, `cmd:mask.deselect`, `cmd:clipboard.cut`, `cmd:clipboard.copy`, `cmd:clipboard.paste` (no position gives the clipboard origin; there is no separate paste-in-place command) | Legacy mask conversion (`formats/ase-chunks.md` §3, chunk `0x2016`), default keys (`shortcuts/index.md` §5). Palette commands are RAS's and are not used by this part. A clear-selection command is not in part B: raised as DEF-ASE-R2-461 |
| PART A (ASE) | `ToolId`, `cmd:tool.select`, `cmd:brush.create_custom`, `navigation-picking.md` §6 default keys | Tool shortcuts and the brush shortcut |
| PART A (ASE) | `cmd:image.convert_mode` (`editor/pixel-editor/color-image/convert-replace.md`) | `--color-mode`, and the conversion that GIF and PCX export require (`png-gif.md` §5.1) |
| UI | `Preferences`, `prefs` commands: `cmd:prefs.set`, `cmd:prefs.keymap_bind` (unbinding is `chord: None`), `cmd:prefs.reset` with scope `keymap` (`frontend/application-shell/commands-queries.md`) | Preference storage and keymap editing. `keymap_unbind` and `keymap_reset` are requested (contract issue 2). |
| UI | `err:prefs.chord_reserved`, `err:prefs.chord_conflict`, `err:prefs.unknown_command` | Keymap errors of `shortcuts/index.md` §2.1; `err:keymap.unsupported_key` is defined by part D (`shortcuts/index.md` §2.1, ruling R7.8) and UI must list it in the Errors of `cmd:prefs.keymap_bind` (raised DEF-UI-R2-460) |
| UI | `ui:menu.file.open`, `ui:menu.file.save`, `ui:menu.file.save_as`, `ui:menu.file.import_sprite`, `ui:menu.file.export_sheet`, `ui:menu.file.export_as` (**not yet defined**; the Export File surface), `ui:menu.edit.undo`, `ui:menu.edit.redo` (`frontend/application-shell/menus-file-edit-view-image-layer-select.md`) | Menu surfaces of this part |
| UI | `ui.keymap.open`, `ui.command_palette.open`, `viewport.zoom` | Keyboard editor and palette surfaces |
| UI | Export and import dialogs, history panel | Surfaces named in `sheets/index.md` §12, `parity/part-d-session.md` §4.3 |
| AUTO | `eidovra` command-line application, option parsing, exit codes | Implements `parity/part-d.md` §3 |
| PLAT | Codec crates and zlib (`platforms/technology-baseline.md`); file read and write effects; the save-variant of `Effect::PickFile` (**not yet defined**); preference and keymap file locations; the platform `Mod` modifier | `formats/`, `shortcuts/index.md` §1 |
| MCP | Generated tool names from commands (ADR-0010): `sprite.import`, `sprite.export_file`, `sheet.export`, `sheet.plan`, `sheet.import`, `history.*`, `document.*` | Agent surface |
| SEC | Capabilities for `cmd:sprite.export_file` and `cmd:sheet.export` (writes outside the project) | Permission to write files |
| DS | `ThemeTokens` fonts | Preferences `theme.font` and `theme.mini_font` (`parity/part-d-preferences.md` §1.12) |
| VER | Golden corpus: 50 `.pixel-editor` files, 20 reference sprites with sheet outputs, 20 FLI/FLC files, the QOI, WebP and CSS reference outputs of pixel editor 1.3.18 (`modern-formats.md` AC-ASE-983.1), 200-file hash set, reference pixel editor v1.3.18 install | `ase-chunks-requirements.md` AC-ASE-616.1, `sheets/requirements.md` AC-ASE-669.1, `other-formats.md` AC-ASE-647.1, provisional gate (`other-formats.md` §1, row PD-FMT-02) |

## Provides

| To | Identifier | What is provided |
|---|---|---|
| ARCH | `cmd:sprite.import`, `qry:sprite.probe`, `qry:sprite.encode`, `cmd:sprite.export_file`, `cmd:sheet.export`, `qry:sheet.plan`, `cmd:sheet.import` | Command and query definitions (`Command::Sprite(...)`, `Command::Sheet(...)`) |
| ASE (`OpenDocuments`, `DocumentTab`), ARCH, PER (`UndoClass`, `AffectedRefs`) | Session types (`parity/part-d-session.md` §3.1, §4.1, §4.2) |
| PER | `ImportOptions`, `ExportOptions`, `FormatId`, `ImportReport`, `ExportReport`, `AseFormatWarning`, `DroppedOnExport`, `ColourProfileRecord`, `ExternalRef`, `ExternalKind`, `DurationRounding` (`formats/types.md`) | Format types for the open and save flows |
| PER | Chunk and layout rules of `formats/ase-chunks.md` §3 | Native file mapping |
| UI | `Keymap`, `KeymapEntry`, `KeymapUnbind`, `KeymapArgs`, `DragValueSetup`, `DragDirection`, default table (`shortcuts/index.md` §1.1, §5). `Chord`, `Modifiers`, `KeyCode`, `KeyBinding`, `KeymapContext` are kept by UI (`frontend/application-shell/types.md` §3) and consumed here | Keymap data and default bindings |
| UI | `SpriteSheetOptions`, `SheetLayout`, `JsonFormat`, `SheetPlan`, `SheetCell`, `SheetOutput`, `GridImport`, `SheetExportRequest`, `SheetSource`, `SheetImportRequest` | Export dialog, preview, sheet import |
| UI, MCP, AUTO | `ExportOptions`, `AnimationDirection`, `ScaleFactor`, filename tokens (`sheets/index.md` §6) | Export dialogs, tools, CLI |
| AUTO | Option table (`parity/part-d.md` §3.2), unmapped names (§3.2.1), exit codes (§3.4), listing format (§3.3) | CLI implementation |
| PLAT | Codec requirement: pure codecs with no I/O (`formats/index.md`) | Codec selection and boundary design |
| VER | Acceptance criteria listed in `parity/part-d.md` §4 and the golden corpus requirements above | Test corpus definitions |

## Contract issues and rulings applied (round 2)

Each item is the outcome of a principal ruling (`architecture/rulings-r1.md`) or a round-1 contract issue.

1. **Format error namespace (ruling R6.5, R7.8).** Accepted: the `sprite` codes are split between parts C and D by
   prefix, and part D's format codes are `sprite.format_*`, `sprite.export_*` and `sprite.import_*`. The `format`
   namespace is ASE's and is reserved for codes that are not part of the `sprite` split; part D defines none yet.
2. **Keymap namespace (ruling R7.8, R6.5).** Accepted: `keymap` is ASE's namespace, for `err:keymap.unsupported_key`
   and the keymap data. `prefs` commands and the three `prefs` codes are UI's. Requested from UI (raised as
   DEF-UI-R2-460): `cmd:prefs.keymap_bind` lists `err:keymap.unsupported_key` in its Errors. Unbinding is its `chord: None` form and reset is `cmd:prefs.reset` with scope `keymap` (both in UI's file), so no further `prefs` command is requested.
3. **Identifier partition (ruling R6.3).** Accepted: REQ-ASE and TEST-ASE 600–799 are part D's. Parts A to C use 001–599.
4. **ADR range (ruling R6.3).** ADR-0490..0499 are accepted and cited. The decisions of this part are
   ADR-0481 (`--noinapp`, PD-CLI-03; superseded by ADR-1231), ADR-0482 (keyboard rows without an official default, PD-KEY-03), ADR-0483 (zero frame
   duration on import, ruling R6.4), ADR-0485 (export scale is an exact rational, ADR-0016). The single export-options type and its honour rule
   (`formats/types.md` §2.1, DEF-ASE-R1-607) need no new decision and take no ADR number. Sheet packing belongs to EXP under ADR-0760 (ruling R6.1).
   The sheet export path is ADR-0760 and the sheet metadata key set is ADR-0757, owned by EXP.
5. **Brush library file format.** Part A's `_interfaces.md` lists "File format of brush libraries (`.ase`
   brush chunks)" as a consume from part D. The fetched pixel editor file specification defines no brush chunk, so
   part D provides none. Brush libraries are stored in the native project format (PER). Requested: part A
   removes the consume.
6. **Official default-key table.** `shortcuts/index.md` §5 holds the table; rows from verified sources
   (S-KEYS, S-DRAW) and owner-stated chords are marked as such, and the rest are Eidovra decisions. Requested: VER
   verifies the decision rows against a running pixel editor v1.3.18 install.
7. **Format list not confirmed.** `formats/other-formats.md` §1 lists the formats whose support comes only
   from third-party sources, as provisional (QOI, WebP and CSS are no longer in this list: ADR-1229 specifies them, `modern-formats.md`). Requested: VER confirms or removes each row (PD-FMT-02).
8. **Frame duration (ruling R6.4).** `Frame.duration_ms` is `u32` with range `1..=65535` ms in part C's model
   (`structure/types.md` §4, `structure/frames.md` §2). Import of a zero duration, from a frame, a GIF delay or a sheet
   data entry, stores 1 ms and adds a diagnostic (`formats/types.md` §6, `ase-chunks.md` §4.1 rule 11, `png-gif.md`
   §4.3). The legacy header speed is not used for durations (ADR-0483).
   Requested from part C also: `Slice.colour` is `Rgba8` with default `(0, 0, 255, 255)`; `Layer` and `Cel` carry the
   `eidovra.` reserved keys of `formats/ase-chunks.md` §3.3.
9. **Lossless round trip is model-level.** Requested from the sprite-model owner: none beyond 8.
10. **Sheet render and export path (ruling R6.1, R2.6).** `sheets/index.md` §3 no longer uses a `JobKind` of its own.
    `cmd:sheet.export` builds an `ExportTarget::Atlas` and calls `cmd:export.compile` and `cmd:export.write` (EXP).
    `JobKind::CanonicalRender` is not requested by this part.
11. **Save-variant PickFile, file writes and codec pins.** Requested from PLAT: the save variant of `Effect::PickFile`,
    and `FileWriteRequest` (ruling R2.6: destination token, relative path, bytes and SHA-256) for every export write.
    The pinned libjpeg-turbo version named in AC-ASE-641.2 (3.2.1) is requested as a PLAT pin (raised as
    DEF-PLAT-R2-460), because `platforms/technology-baseline.md` has no JPEG codec pin yet.
12. **PNG codec (ruling R6.2).** The PNG encoder rules are EXP's (`export/raster-maps.md` §2). `formats/png-gif.md` §3
    references them; it keeps the import rules and the GIF, BMP, TGA, ICO, JPEG, PCX, FLI, FLC and SVG rules.
13. **Error and warning shape.** Warnings are values of `AseFormatWarning` (`formats/types.md` §4); no part-D
    command returns an unlisted error. The Rust shape is the emitted code's shape (ADR-0015); the tests are agreement
    with Noema's reference machine plus the ACs of this part.

## Contract alignment checks

- Commands in this part are pure: encoders, layout and plans are functions of their inputs; file reads and
  writes are effects (`contracts.md` §2, §5).
- Numeric rules follow `contracts.md` §10 and ADR-0016: the scaling of `png-gif.md` §6.3 is integer arithmetic on the
  exact `ScaleFactor` rational (ADR-0485); `round_half_even` applies at every f64 to integer point (JPEG, PSNR checks of
  `other-formats.md`); the transcendental functions are libm through `eidovra-math` only where a codec needs them.
- Identifiers of this part are all in the namespaces the contracts list for ASE.
- Tests of the emitted code are agreement with Noema's reference machine plus the acceptance criteria of this part (ADR-0015); no test relies on hand-written Rust mechanics.
