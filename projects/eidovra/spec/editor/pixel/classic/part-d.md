# pixel editor parity, part D: files, CLI, sheets, shortcuts, preferences, documents, undo

Owner: PXL (part D). Baseline: pixel editor v1.3.18 (`../baseline.md`). Identifiers: this file defines REQ-PXL-680..693 and REQ-PXL-988 (CLI) and TEST-PXL-680..693 and TEST-PXL-988. REQ-PXL-600..649 are in `formats/`, REQ-PXL-650..674 are in `sheets/requirements.md`, REQ-PXL-700..708 are in `shortcuts/index.md`, REQ-PXL-720..726 are in `classic/part-d-session.md` §2, REQ-PXL-727 is in `classic/part-d-preferences.md`, and REQ-PXL-740..773 are in `classic/part-d-session.md` §3 and §4. Decisions: ADR-0490..0499 (ADR-0498 covers preferences, ADR-0499 covers documents and undo).

Preferences are in `classic/part-d-preferences.md`; documents and undo are in `classic/part-d-session.md`.

## 1. Coverage of the subsystem template

| § | Section | Where answered |
|---|---|---|
| 1 | Purpose | Make every pixel editor file, sheet, CLI, shortcut, preference, document and undo behaviour of part D reproducible in Eidovra, with the pixel editor behaviour as the baseline where a source states it. |
| 2 | Scope | The table of §2 below. Out of scope: the pixel tools (part A), selection, transform and clipboard (part B), layers, cels, frames, tags and tilesets (part C), the viewport (UI), the export of engine packages (EXP). |
| 3 | Responsibilities | Import and export of `.pixel-editor`, PNG, GIF and the other formats (`formats/`); sheet export and import (`sheets/`); keymap data and defaults (`shortcuts/`); CLI option mapping (§3); preference categories (`classic/part-d-preferences.md`); document set and undo policy (`classic/part-d-session.md`). |
| 4 | Explicit non-responsibilities | Rendering pixels (RAS, REN); the file dialogs and browser file access (PLAT, UI); the storage of revisions and branches (PER); the script engine, which is the Lua 5.4 module in WebAssembly hosted by a wasm runtime (`classic-gaps/scripting.md` §1.1). |
| 5 | Dependencies | `formats/_interfaces.md`. |
| 6 | Data structures | `SpriteSheetOptions`, `SheetPlan`, `Keymap`, `KeymapEntry`, `ExportOptions`, `FormatId`, `ImportReport`, `ExportReport`, `CliOption`, `CliMapping`, all in their files. |
| 7 | Public interfaces | `cmd:sprite.import`, `qry:sprite.probe`, `qry:sprite.encode`, `cmd:sprite.export_file`, `cmd:sheet.export`, `qry:sheet.plan`, `cmd:sheet.import` (see `formats/` and `sheets/`). |
| 8 | Functional transformations | Decode and encode of each format; layout; trim; merge; keymap resolution. |
| 9 | Algorithms | Chunk decoding (`formats/pxl-chunks.md` §4), GIF composition (`formats/png-gif.md` §4.1), sheet arrangement and packing (`export/atlas-sheet.md` §2 and §4, ADR-0760, through `sheets/index.md` §2.4), keymap resolution (`shortcuts/index.md` §2.2). |
| 10 | State transitions | Import creates a document; export changes no document; keymap edits change the user's keymap, not the document. |
| 11 | Mathematical semantics | Integer scaling and rounding rules as stated per file; `round_half_even` as `contracts.md` §10.7. |
| 12 | Invariants | INV-PXL-600..602 (`sheets/index.md` §10); INV-PXL-603 below. |
| 13 | Error behaviour | Codes in each file; errors are values (`contracts.md` §16). |
| 14 | Edge cases | Per file (zero-size, empty frames, unknown chunks, trailing bytes, PingPong with one frame). |
| 15 | Resource constraints | Per file; the CLI limits in §3.4. |
| 16 | Platform considerations | All codecs and the CLI are identical on native and wasm32 (where a CLI exists); the browser has no CLI. |
| 17 | Security considerations | Inputs are untrusted; no path or process is named by a payload; the CLI reads only the paths of its arguments through PLAT. |
| 18 | Interaction behaviour | Export and import dialogs (`formats/`, `sheets/`); shortcuts (`shortcuts/`); preference panels (`classic/part-d-preferences.md`). |
| 19 | Testing requirements | Each file's TEST block; the gates of §4. |
| 20 | Acceptance criteria | AC blocks in each file; the matrix in §2 maps each row to them. |

### INV-PXL-603 — Every CLI option has one row

- **Statement:** Every pixel editor option named in the CLI page (`S-CLI`) or in the release notes of 1.3.18 (`S-REL`) has exactly one row in §3.2, and every name in §3.2.1 is absent from both.
- **Verification:** inspection (REQ-PXL-680)

```test
kind := inspection.
procedure := ["take the pixel editor option names named on the CLI page S-CLI and in the release notes S-REL", "check that each option name has exactly one row in section 3.2", "check that no name of section 3.2.1 appears on that page or in those notes"].
expect := [options_without_exactly_one_row == 0, names_of_3_2_1_on_page == 0].
```

## 2. Feature matrix

Status is `specified`, or `deliberate-difference` followed by an ADR or a stated rationale. Column
"Source" is a baseline source id (`../baseline.md` §2) or `S-` plus a page.

| Row | Feature | pixel editor source | REQ | cmd / qry | Status |
|---|---|---|---|---|---|
| PD-FMT-01 | Native `.pixel-editor` import and export, all documented chunks | S-PXL-SPEC | 600–619 | `cmd:sprite.import`, `qry:sprite.probe`, `qry:sprite.encode` | specified (ADR-0490) |
| PD-FMT-02 | Legacy and other formats (BMP, JPEG, TGA, PCX, ICO, FLI/FLC import, SVG export) | S-SAVE, third-party list | 640–649 | `cmd:sprite.import`, `qry:sprite.encode` | specified; verification pending (ADR-0493, superseded by ADR-1229 for the format set) |
| PD-FMT-03 | PNG import and export, indexed, RGBA, grayscale | S-EXP | 620–622 | same | specified (ADR-0492) |
| PD-FMT-04 | GIF import and export, disposal, centisecond timing | S-EXP | 623–626 | same | specified (ADR-0491, ADR-0492) |
| PD-FMT-05 | Animation direction and PNG or GIF sequence | S-EXP | 627, 629 | `qry:sprite.encode` | specified |
| PD-FMT-06 | Resize on export (nearest neighbour) | S-EXP | 628 | `qry:sprite.encode` | specified |
| PD-FMT-07 | Apply pixel ratio on export | S-EXP | 630 | `qry:sprite.encode` | specified; default off (decision; `png-gif.md` §6.2) |
| PD-FMT-08 | Export for Twitter (GIF delay rule, PNG last-pixel alpha, dialog size hint) | S-EXP, S-SRC | 986 | `qry:sprite.encode`, `cmd:sprite.export_file` | specified (ADR-1230; `formats/modern-formats.md` §7) |
| PD-FMT-09 | QOI, WebP and CSS import and export, FLI and FLC export, SVG pixel scale; no SVG or CSS import (pixel editor has none) | S-REL, S-SRC | 980–985, 989 | `cmd:sprite.import`, `qry:sprite.encode` | specified (ADR-1229, ADR-1233; `formats/modern-formats.md`) |
| PD-FMT-10 | Export of the sprite as native data with Eidovra-only data refused by default | S-PXL-SPEC, `contracts.md` §3.1 | 612 | `qry:sprite.encode` | deliberate-difference (ADR-0490): Eidovra data is dropped only on request |
| PD-SHT-01 | Sprite sheet layouts horizontal, vertical, rows, columns, packed | S-CLI, S-SHEET | 650–654 | `cmd:sheet.export`, `qry:sheet.plan` | specified (ADR-0495) |
| PD-SHT-02 | Border, shape and inner padding | S-CLI | 659 | `cmd:sheet.export` | specified |
| PD-SHT-03 | Extrude | S-CLI | 658 | `cmd:sheet.export` | specified (ADR-0495) |
| PD-SHT-04 | Trim per frame, whole sprite, by grid | S-CLI | 655, 660 | `cmd:sheet.export` | specified |
| PD-SHT-05 | Merge duplicates, ignore empty | S-CLI | 656, 657, 661 | `cmd:sheet.export` | specified |
| PD-SHT-06 | Split by layers, tags, slices | S-CLI | 662 | `cmd:sheet.export` | specified |
| PD-SHT-07 | JSON data, hash and array, pixel editor key set | S-CLI, S-SHEET | 667, 669–672 | `cmd:sheet.export` | specified (ADR-0496); golden check against VER (AC-PXL-669.1) |
| PD-SHT-08 | Sheet import | S-SHEET (import section) | 663–665, 673 | `cmd:sheet.import` | specified (ADR-0496) |
| PD-SHT-09 | Filename tokens and sanitisation | S-CLI | 666, 672 | all export commands | specified (`sheets/index.md` §6) |
| PD-CLI-01 | Batch mode and output of every documented CLI option | S-CLI | 680–693 | CLI (§3) | specified; see §3.2 |
| PD-CLI-02 | Scripting (`--script`, `--script-param`, `--shell`) | S-CLI, S-SCRIPT | 1015, 1016 | `cmd:script.run` | specified (ADR-1244, supersedes the deliberate difference of ADR-0011); the engine is the Lua 5.4 module in WebAssembly of `classic-gaps/scripting.md` §1.1; `--script-grant` names the capabilities of a headless run (§1.2) |
| PD-CLI-03 | Steam in-game flag (`--noinapp`) | S-CLI, S-REL | 988 | CLI | specified (ADR-1231): accepted, no effect, because Eidovra has no launcher presence to disable |
| PD-KEY-01 | Default tool keys | S-DRAW, S-KEYS | 701 | `cmd:tool.select` | specified; Pencil B (ADR-0455) |
| PD-KEY-02 | Modifiers and hold keys | S-KEYS | 705, 706 | tools | specified (`shortcuts/index.md` §3) |
| PD-KEY-03 | Edit, file and view keys with no official default in the sources | Eidovra decision | 701 | owners' commands | deliberate-difference (ADR-0482, ADR-0497; the decision rows of `shortcuts/index.md` §5) |
| PD-KEY-04 | Keymap customisation and conflicts | S-KEYS (customisable) | 702, 703, 704, 707, 708 | UI `prefs` commands | specified (ADR-0497) |
| PD-KEY-05 | Keyboard shortcuts dialog | S-KEYS | none | `ui.keymap.open` (UI) | specified in UI |
| PD-PRF-01 | Preference categories and per-option table | S-PREFS | 720–727 | UI `prefs` | specified (ADR-0498, `part-d-session.md` §2, `part-d-preferences.md`) |
| PD-PRF-02 | Extensions preference (add, disable, uninstall, open folder) | S-PREFS | 724, 1023 | `cmd:extension.*` | specified (ADR-1244, supersedes the deliberate difference of ADR-0011) |
| PD-DOC-01 | Multiple open documents, tab order, activation | S-BASICS (workspace) | 740–749 | `document.*` (PER), session | specified (ADR-0499, `part-d-session.md` §3) |
| PD-UND-01 | Undo and redo | S-DRAW, S-WORKFLOW | 760–769 | `history.undo`, `history.redo` (PER) | specified (ADR-0499, `part-d-session.md` §4) |
| PD-UND-02 | Undo history with non-linear option | S-PREFS (Undo) | 770, 771 | PER branches | specified; default linear (ADR-0499) |
| PD-UND-03 | Go to modified frame or layer | S-PREFS (Undo) | 772 | UI selection | specified |
| PD-UND-04 | Undo tooltip | S-PREFS (Undo) | 773 | UI | specified |

Each row with a REQ range maps to the ACs of those requirements. A row that cites S-WORKFLOW or
S-BASICS names a page that is in the documentation index (`https://www.pixel-editor.org/docs/`) and
whose text was not fetched for this part; the row's behaviour is therefore an Eidovra definition
of the document set and undo policy, and `part-d-session.md` states it as such.

## 3. Command-line interface

ADR-1237 keeps one automation surface: the CLI, the SDK, MCP and the script binding all drive the registry commands. The CLI is owned by AUTO
(`automation/`); this section fixes the pixel editor-compatible option names, their meaning and their
mapping to canonical commands, which AUTO implements.

### 3.1 Invocation and order

```text
eidovra --batch [file-options] <file> [output-options] [<file> ...] [output-options]
```

- Options written before a file apply to that file when it is opened (`--split-layers`,
  `--ignore-layer`, `--layer`, `--all-layers`, `--frame-range`, `--tag`, `--oneframe`, `--trim`,
  `--trim-sprite`, `--trim-by-grid`, `--crop`, `--slice`, `--merge-duplicates` and the sheet options).
  pixel editor requires `--split-layers` before the filename; Eidovra accepts both positions and
  applies the file option to the next file (decision).
- Options written after a file apply to that sprite when the output runs: `--save-as`, `--sheet`,
  `--data`, `--scale`, `--color-mode`, `--palette`, `--dithering-*`. They run in the order written, so
  `--scale` followed by `--save-as` saves the scaled sprite.
- The listing options (`--list-*`, §3.3) are outputs that print; they run after the file is opened and
  write no file.
- A `--save-as` or `--sheet` without a preceding file is error exit 2.
- The batch run has no UI. `--batch` is required for headless output; without it the CLI opens the
  application with the files, which is a UI invocation.

### 3.2 Option table

Each row: pixel editor option → Eidovra option (same name unless stated), meaning, status. Only names on
the fetched CLI page or in the release notes of 1.3.18 (S-REL) appear here (INV-PXL-603); names that are on neither are in §3.2.1.

| pixel editor option | Eidovra option | Meaning | Status |
|---|---|---|---|
| `-b`, `--batch` | `-b`, `--batch` | headless run | specified |
| `-p`, `--preview` | `--preview` | run without writing; maps to `ExecutionMode::DryRun` | specified |
| `-v`, `--verbose` | `--verbose` | log detail to the log file | specified |
| `--debug` | `--debug` | trace log to the log directory (not the desktop) | specified (location differs, decision) |
| `--noinapp` | `--noinapp` | accepted in any position; pixel editor uses it to stop the Steam build connecting to Steam and showing "in game"; here there is no launcher integration, so it changes nothing and exits 0; `--batch` has the same effect (PD-CLI-03) | specified (ADR-1231) |
| `--power-of-two-size` | `--power-of-two-size` | `SpriteSheetOptions.power_of_two` (`sheets/index.md` §2.9); named by release notes 1.3.18-beta2, not yet on the CLI page | specified (ADR-1232) |
| `-?`, `--help` | `--help` | help and exit 0 | specified |
| `--version` | `--version` | version and exit 0 | specified |
| `--shell` | `script --shell` | scripting REPL | specified, PD-CLI-02, REQ-PXL-1016 |
| `--save-as <file>` | `--save-as <file>` | save in the format of the extension or the filename tokens | specified (`formats/`) |
| `--palette <file>` | `--palette <file>` | replace the sprite palette with a palette file in a `PaletteFormat` (`raster/palette-formats.md`: Gpl, JascPal, Act, Hex, PxlPalette); unknown extension exit 2 | specified |
| `--scale <f>` | `--scale <f>` | nearest-neighbour resize of previously opened sprites (`png-gif.md` §6.3). `<f>` is a decimal of at most six places, converted exactly to the `ScaleFactor` rational (`formats/types.md` §3); any other value exits 2 | specified (ADR-0485) |
| `--color-mode <m>` | `--color-mode <m>` | `rgb`, `grayscale` or `indexed` (part C command `cmd:image.convert_mode`) | specified |
| `--dithering-algorithm <a>` | `--dithering-algorithm <a>` | `none`, `ordered`, `old` for RGB to Indexed conversion (RAS `raster/dithering.md`) | specified |
| `--dithering-matrix <m>` | `--dithering-matrix <m>` | `bayer8x8`, `bayer4x4`, `bayer2x2` | specified |
| `--sheet <file.png>` | `--sheet <file.png>` | sheet export (`cmd:sheet.export`) | specified (`sheets/`) |
| `--data <file.json>` | `--data <file.json>` | write sheet metadata; `--data=""` or `--data -` writes to stdout | specified |
| `--format <f>` | `--format <f>` | `json-hash` (default) or `json-array` | specified |
| `--sheet-type <t>` | `--sheet-type <t>` | `horizontal`, `vertical`, `rows`, `columns`, `packed` | specified |
| `--sheet-pack` | `--sheet-pack` | same as `--sheet-type packed` | specified |
| `--sheet-width <n>` | `--sheet-width <n>` | `max_width` | specified |
| `--sheet-height <n>` | `--sheet-height <n>` | `max_height` | specified |
| `--sheet-columns <n>` | `--sheet-columns <n>` | `Rows { columns }` | specified (the documentation lists it without description; the meaning here is Eidovra's, decision) |
| `--sheet-rows <n>` | `--sheet-rows <n>` | `Columns { rows }` | specified (same note) |
| `--split-grid` | `--split-grid` | one output per grid cell, `ExportOptions.split = SplitMode::Grid` (`formats/types.md` §3); needs a grid (part C grid model), else `err:sprite.export_grid_missing` | specified (command path closed by DEF-PXL-R1-607) |
| `--export-tileset` | `--export-tileset` | `cmd:sheet.export` with `source: Tilesets`, `base_name` from `--sheet <file.png>` (`sheets/index.md` §3.4) | specified |
| `--border-padding <n>` | `--border-padding <n>` | `border_padding` | specified |
| `--shape-padding <n>` | `--shape-padding <n>` | `shape_padding` | specified |
| `--inner-padding <n>` | `--inner-padding <n>` | `inner_padding` | specified |
| `--extrude` | `--extrude` | `extrude` | specified |
| `--merge-duplicates` | `--merge-duplicates` | `merge_duplicates` | specified |
| `--ignore-empty` | `--ignore-empty` | `ignore_empty`; applies to sheet and `--save-as` | specified |
| `--oneframe` | `--oneframe` | load only the first frame | specified |
| `--split-layers` | `--split-layers` | one output per visible layer, `ExportOptions.split = SplitMode::Layers` | specified |
| `--split-tags` | `--split-tags` | one output per tag | specified |
| `--split-slices` | `--split-slices` | one output per slice | specified |
| `--trim` | `--trim` | `TrimMode::PerFrame` | specified |
| `--trim-sprite` | `--trim-sprite` | `TrimMode::WholeSprite` | specified |
| `--trim-by-grid` | `--trim-by-grid` | `trim_by_grid` | specified |
| `--crop x,y,w,h` | `--crop x,y,w,h` | `crop: RasterRect` | specified |
| `--slice <name>` | `--slice <name>` | export the slice's area | specified |
| `--frame-range from,to` | `--frame-range from,to` | inclusive frame range | specified |
| `--layer <name>`, `--import-layer <name>` | same | export one layer; group path `head/hat` | specified |
| `--all-layers` | `--all-layers` | include hidden layers (default: ignored) | specified |
| `--ignore-layer <name>` | `--ignore-layer <name>` | exclude a layer (before the file) | specified |
| `--tag <name>`, `--frame-tag <name>` | same | export frames inside a tag | specified |
| `--filename-format <fmt>` | same | filename tokens (`sheets/index.md` §6) | specified |
| `--tagname-format <fmt>` | same | tag names in JSON; the page gives no further detail, so the format is the filename token grammar (decision) | specified |
| `--list-layers` | same | list layers bottom to top (§3.3) | specified |
| `--list-layer-hierarchy` | same | list with group paths (§3.3) | specified |
| `--list-tags` | same | list tags (§3.3) | specified |
| `--list-slices` | same | list slices (§3.3) | specified |
| `--script <file>` | `script --script <file>` | script | specified, PD-CLI-02, REQ-PXL-1015 |
| `--script-param <n=v>` | `script --script-param <n=v>` | script parameters | specified, PD-CLI-02, REQ-PXL-1015 |

Options added by Eidovra: `--json` (machine-readable output of every `--list-*` and of errors, for agent
use), and `--dry-run` as an alias of `--preview`.

Export options given with `--save-as` are the fields of `ExportOptions` (`formats/types.md` §2), and the honour
rule of `formats/types.md` §2.1 applies to them: a split option (`--split-layers`, `--split-tags`, `--split-slices`,
`--split-grid`) writes one file per unit, named by the sequence rule of `formats/png-gif.md` §6.4, for the formats
`Png` and `Gif`; with any other `--save-as` format, or with any other option that the format does not honour, the
command fails with exit 1 and `err:sprite.export_option_unsupported`, detail `option` and `format`. An option given
at its default is ignored.

### 3.2.1 Names not on the page (not mapped)

These names appear in no part of the fetched CLI page and are not mapped. Each one given on the command
line exits 2 with `unknown option`, and writes no file.

| Name | Note |
|---|---|
| `--list-tilesets` | the documented flag is `--export-tileset` |
| `--trim-grid` | the documented flag is `--trim-by-grid` |
| `--ui` | not documented |
| `--heap-check` | not documented |

### 3.3 Listing output

`--list-layers`, `--list-layer-hierarchy`, `--list-tags` and `--list-slices` print to stdout only. Each
prints one line per item, or with `--json` a JSON array of objects. A list entry for a layer has `name`,
`opacity`, `blendMode` and, for `--list-layer-hierarchy`, `group`. A tag entry has `name`, `from`,
`to`, `direction` and `repeat`, and a slice entry has `name`. Layers are listed bottom to top.

Listing options never write `--data`: a `--data` given with a listing option is refused with exit 2,
because the sheet metadata belongs to a sheet export.

### 3.4 Exit codes, errors and limits

| Exit | Meaning |
|---|---|
| 0 | all outputs written |
| 1 | a command failed, or `--continue` ran and at least one file failed (the successful outputs are still written); the error code and message go to stderr. A known format that is unsupported (`err:sprite.format_unsupported`) is exit 1. |
| 2 | usage error: unknown or unsupported option, option order error, missing file, input count above 256, an unknown extension for `--save-as` or `--palette`, `--data` with a listing option, or a deliberate-difference option (§3.2) |
| 3 | a file could not be read through PLAT (not found, access denied) |

Limits: at most 256 input files per invocation (exit 2 above that). A batch run stops at the first failing
file unless `--continue` is given (Eidovra addition, decision); `--continue` changes the stop, not the code,
which is exit 1 whenever a file failed.

With `--json`, an error is printed to stderr as one object:

```json
{ "error": { "code": "err:sprite.format_unsupported", "message": "...", "file": "<path or null>" } }
```

### 3.5 Requirements of the CLI

### REQ-PXL-680 — Option coverage

- **Statement:** Every option of the pixel editor CLI page has exactly one row in §3.2, and every row's status is one of the allowed values. Names in §3.2.1 are not on the page.
- **Priority:** must

#### AC-PXL-680.1 — Complete table

- **Criterion:** The set of option names on the fetched CLI page (`S-CLI`) equals the set of pixel editor names in §3.2 (set equality), with zero missing rows. Zero names of §3.2.1 appear on the page.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["take the set of option names on the fetched CLI page S-CLI", "compare that set with the set of pixel editor names in section 3.2 by set equality", "check that no name of section 3.2.1 appears on the page"].
expect := [option_names_on_page == option_names_in_section_3_2, missing_rows == 0, names_of_3_2_1_on_page == 0].
```

### REQ-PXL-681 — Option order

- **Statement:** Options bind to files and outputs as §3.1 states.
- **Priority:** must

#### AC-PXL-681.1 — Binding

- **Criterion:** For 1,000 generated argument lists with random order of file and output options, each option takes effect on exactly the sprite §3.1 names. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, pxl_invocation_case,
        holds(array.all(file_and_output_options(A), O => pxl.effect_sprite(A, O) == pxl.named_sprite(A, O)))).
evidence := sampled(gen.CliArgumentList, 1000).
```

### REQ-PXL-682 — Sheet options

- **Statement:** The sheet options produce the same `SpriteSheetOptions` as the Rust API.
- **Priority:** must

#### AC-PXL-682.1 — Equivalence

- **Criterion:** For 500 generated option sets, the CLI argument form and the API payload produce byte-identical sheet outputs. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(500, "option sets")].
do := ["run the CLI argument form", "run the API payload"].
golden := "sheet output bytes of the API payload".
tolerance := exact.
expect := [cli_output_bytes == golden].
```

### REQ-PXL-683 — Save formats

- **Statement:** `--save-as` writes the format of its extension or filename token, for every format of `formats/other-formats.md` §1 and `formats/types.md` §1.1 that has export. An extension that names no known format exits 2.
- **Priority:** must

#### AC-PXL-683.1 — Format selection

- **Criterion:** For each extension in the support table of `formats/other-formats.md` §1, `--save-as` writes the supported formats byte-identically to the API. For unknown extensions, exit is 2. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(X, pxl_support_extension,
        holds(pxl.supported_formats_of(X) == pxl.api_formats(X)))
    & all(X, str,
        holds((\+ array.any(pxl.known_extensions(), Same(X)))) => holds(exit_code(pxl.cli_save_as(X)) == 2)).
evidence := [exhaustive, universal].
```

### REQ-PXL-684 — Scale, colour mode and palette

- **Statement:** `--scale`, `--color-mode`, `--palette` and dithering options apply to earlier sprites in written order.
- **Priority:** must

#### AC-PXL-684.1 — Order effect

- **Criterion:** For 200 generated command sequences of these options followed by `--save-as`, the saved file equals the API sequence of the same operations. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, "command sequences of the options of section 3.2 followed by --save-as")].
do := ["run the CLI sequence", "run the same operations through the API"].
golden := "file saved by the API sequence".
tolerance := exact.
expect := [cli_saved_file == golden].
```

### REQ-PXL-685 — Listing output

- **Statement:** Listing output follows §3.3: it prints only, lists layers bottom to top, and a `--data` given with a listing option is refused.
- **Priority:** must

#### AC-PXL-685.1 — Layer order and no file

- **Criterion:** For 500 generated sprites, `--list-layers` prints the layers bottom to top with the names of the model, and `--json` output parses to the same list. For 200 invocations of a listing option with `--data`, exit is 2 and no file is written. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_listing_case,
        holds(pxl.cli_layer_names(invocation(C)) == pxl.layer_names_bottom_to_top(sprite(C))
              and pxl.cli_json_layer_names(invocation(C)) == pxl.layer_names_bottom_to_top(sprite(C))))
    & all(I, pxl_invocation_case,
        holds(exit_code(pxl.cli_run(I)) == 2 and map.size(files(pxl.cli_run(I))) == 0)).
evidence := [sampled(gen.SpriteForListing, 500), sampled(gen.ListingWithData, 200)].
```

### REQ-PXL-686 — Unsupported options

- **Statement:** Options marked deliberate-difference, and names of §3.2.1, exit with code 2 and a message that names the replacement, and never run partially.
- **Priority:** must

#### AC-PXL-686.1 — Exit code

- **Criterion:** For each option of §3.2 whose status is deliberate-difference, and each name of §3.2.1, 100 invocations exit with code 2, print the replacement text, and write no file. Zero exceptions.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(O, pxl_refused_option, all(I, pxl_invocation_case,
        holds(pxl.invocation_option(I) == O)
        => holds(exit_code(pxl.cli_run(I)) == 2
                 and stdout(pxl.cli_run(I)) == pxl.replacement_text(O)
                 and map.size(files(pxl.cli_run(I))) == 0))).
evidence := sampled_each(gen.InvocationOfOption, 100).
```

### REQ-PXL-687 — Exit codes

- **Statement:** Exit codes follow §3.4, and the JSON error object has the shape of §3.4.
- **Priority:** must

#### AC-PXL-687.1 — Codes

- **Criterion:** For 1,000 generated invocations spanning success, command error, `--continue` with one failing file, usage error (including more than 256 inputs and an unknown `--palette` extension), and read error, the exit code equals §3.4. With `--json`, the stderr object parses to the §3.4 shape in 200 of 200 error cases. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, pxl_invocation_case,
        holds(exit_code(pxl.cli_run(I)) == pxl.expected_exit_code(I)))
    & all(E, pxl_json_error_case,
        holds(pxl.is_error_object(stderr(pxl.cli_run(E))))).
evidence := [sampled(gen.Invocation, 1000), sampled(gen.JsonErrorInvocation, 200)].
```

### REQ-PXL-688 — Frame and tag selection

- **Statement:** `--frame-range`, `--tag` and `--oneframe` select frames as the sheet and export options do.
- **Priority:** must

#### AC-PXL-688.1 — Selection

- **Criterion:** For 500 generated sprites and selections, the output frame set equals the API selection. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, pxl_cli_selection_case,
        holds(pxl.cli_output_frames(invocation(C)) == pxl.api_selection_frames(sprite(C), selection(C)))).
evidence := sampled(gen.SpriteWithSelection, 500).
```

### REQ-PXL-689 — Layer selection

- **Statement:** `--layer`, `--ignore-layer` and `--all-layers` select layers as §3.2 states, with group paths.
- **Priority:** must

#### AC-PXL-689.1 — Group paths

- **Criterion:** For 500 generated group hierarchies, `head/hat` selects the layer at that path and no other. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(H, pxl_group_hierarchy_case,
        holds(pxl.cli_selected_layers(H, "head/hat") == [pxl.layer_at_path(H, "head/hat")])).
evidence := sampled(gen.GroupHierarchy, 500).
```

### REQ-PXL-690 — Filename tokens in the CLI

- **Statement:** `--filename-format` expands the tokens of `sheets/index.md` §6 and §6.1 sanitisation.
- **Priority:** must

#### AC-PXL-690.1 — Token parity

- **Criterion:** The CLI expansion equals the API expansion for 500 generated patterns. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, str,
        holds(pxl.cli_expansion(P) == pxl.api_expansion(P))).
evidence := sampled(gen.TokenPattern, 500).
```

### REQ-PXL-691 — Data to stdout

- **Statement:** `--data=""` and `--data -` write the JSON to stdout with no other output on stdout.
- **Priority:** must

#### AC-PXL-691.1 — Stdout purity

- **Criterion:** For 200 invocations, stdout parses as JSON and equals the file output of the same invocation. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, pxl_invocation_case,
        holds(option.is_some(json.parse(stdout(pxl.cli_run(I))))
              and json.parse(stdout(pxl.cli_run(I))) == json.parse(pxl.file_output(pxl.cli_run(I))))).
evidence := sampled(gen.Invocation, 200).
```

### REQ-PXL-692 — Dry run

- **Statement:** `--preview` and `--dry-run` write no file and print the planned outputs.
- **Priority:** must

#### AC-PXL-692.1 — No writes

- **Criterion:** For 200 invocations with `--preview`, the file-system write count through PLAT is zero, and the printed plan equals `qry:sheet.plan` output. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, pxl_invocation_case,
        holds(plat_writes(pxl.cli_run(I)) == 0
              and stdout(pxl.cli_run(I)) == pxl.api_plan(I))).
evidence := sampled(gen.PreviewInvocation, 200).
```

### REQ-PXL-693 — Determinism of batch output

- **Statement:** Repeating a batch invocation produces identical output bytes.
- **Priority:** must

#### AC-PXL-693.1 — Repeat identity

- **Criterion:** For 200 invocations, two runs produce identical SHA-256 hashes for every output file. Zero mismatches.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(200, invocations())].
do := [cli.output_hashes(I)].
golden := cli.output_hashes(pxl.rebuilt_invocation(I)).
tolerance := exact.
expect := [mismatches == 0].
```

### REQ-PXL-988 — `--noinapp`

- **Statement:** `--noinapp` is accepted in any position, changes no output and no exit code, and with `--verbose` logs one line that states there is no launcher presence to disable; `--batch` behaves the same.
- **Priority:** must

#### AC-PXL-988.1 — Accepted with no effect

- **Criterion:** For 200 generated invocations that contain `--noinapp` at a random position, the exit code, the output files with their hashes and stdout equal those of the same invocation without it; with `--verbose` the log holds exactly one line naming `--noinapp`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, pxl_invocation_case,
        holds(pxl.has_noinapp(I))
        => (holds(exit_code(pxl.cli_run(I)) == exit_code(pxl.cli_run(pxl.without_noinapp(I))))
            & holds(files(pxl.cli_run(I)) == files(pxl.cli_run(pxl.without_noinapp(I))))
            & holds(stdout(pxl.cli_run(I)) == stdout(pxl.cli_run(pxl.without_noinapp(I))))
            & (holds(pxl.has_verbose(I)) => holds(array.count(log_lines(pxl.cli_run(I)), L => pxl.names_noinapp(L)) == 1)))).
evidence := sampled(gen.InvocationWithNoinapp, 200).
```

## 4. Testing and verification gates

| Gate | Content | Tests |
|---|---|---|
| Format gate | round-trip, fuzz, golden corpus (`formats/`) | TEST-PXL-600..649, TEST-PXL-980..986, 989, 990 |
| Sheet gate | layouts, JSON, import (`sheets/requirements.md`) | TEST-PXL-650..674, TEST-PXL-987 |
| CLI gate | option table, order, exits | TEST-PXL-680..693, TEST-PXL-988 |
| Keymap gate | defaults, resolution, validation (`shortcuts/index.md`) | TEST-PXL-700..708 |
| Preference gate | categories and per-option table | TEST-PXL-720..727 |
| Session gate | documents, undo | TEST-PXL-740..773 |

Test identifiers for the CLI are listed here:

### TEST-PXL-680 — Verification of AC-PXL-680.1
- **Verifies:** AC-PXL-680.1, INV-PXL-603
- **Method:** inspection script comparing §3.2 with the page's option list and §3.2.1.

### TEST-PXL-681 — Verification of AC-PXL-681.1
- **Verifies:** AC-PXL-681.1
- **Method:** unit tests over generated argument lists.

### TEST-PXL-682 — Verification of AC-PXL-682.1
- **Verifies:** AC-PXL-682.1
- **Method:** golden comparison of CLI and API outputs.

### TEST-PXL-683 — Verification of AC-PXL-683.1
- **Verifies:** AC-PXL-683.1
- **Method:** unit matrix over extensions.

### TEST-PXL-684 — Verification of AC-PXL-684.1
- **Verifies:** AC-PXL-684.1
- **Method:** golden comparison of generated sequences.

### TEST-PXL-685 — Verification of AC-PXL-685.1
- **Verifies:** AC-PXL-685.1
- **Method:** unit tests on listing output and on `--data` refusal.

### TEST-PXL-686 — Verification of AC-PXL-686.1
- **Verifies:** AC-PXL-686.1
- **Method:** unit tests on unsupported options.

### TEST-PXL-687 — Verification of AC-PXL-687.1
- **Verifies:** AC-PXL-687.1
- **Method:** unit tests on exit codes and the JSON error shape.

### TEST-PXL-688 — Verification of AC-PXL-688.1
- **Verifies:** AC-PXL-688.1
- **Method:** unit tests on selection.

### TEST-PXL-689 — Verification of AC-PXL-689.1
- **Verifies:** AC-PXL-689.1
- **Method:** unit tests on group paths.

### TEST-PXL-690 — Verification of AC-PXL-690.1
- **Verifies:** AC-PXL-690.1
- **Method:** unit tests comparing CLI and API.

### TEST-PXL-691 — Verification of AC-PXL-691.1
- **Verifies:** AC-PXL-691.1
- **Method:** unit tests on stdout.

### TEST-PXL-692 — Verification of AC-PXL-692.1
- **Verifies:** AC-PXL-692.1
- **Method:** unit tests with a counting PLAT double.

### TEST-PXL-693 — Verification of AC-PXL-693.1
- **Verifies:** AC-PXL-693.1
- **Method:** golden hashes over repeated runs.

### TEST-PXL-988 — Verification of AC-PXL-988.1
- **Verifies:** AC-PXL-988.1
- **Method:** paired runs with and without the flag.

## 5. Platform, security and interaction

- The CLI exists on native platforms only. The browser has no command line; its equivalents are the
  export dialogs and MCP through the host (ADR-0010).
- The CLI reads files only through PLAT's file read, with paths given on the command line. No option
  runs a process, and no option names a URL.
- Interaction: the GUI export dialogs expose the same options as §3.2 (`sheets/index.md` §12).

## 6. Consumes and provides

See `formats/_interfaces.md`. Summary of part D's commands and queries: `cmd:sprite.import`,
`qry:sprite.probe`, `qry:sprite.encode`, `cmd:sprite.export_file`, `cmd:sheet.export`, `qry:sheet.plan`,
`cmd:sheet.import` (all in `formats/` and `sheets/`), and the Keymap type (`shortcuts/index.md` §1.1).

## 7. References

- S-CLI: https://www.pixel-editor.org/docs/cli/ (fetched 2026-12-07; options table with defaults where stated)
- S-SHEET: https://www.pixel-editor.org/docs/sprite-sheet/ (fetched 2026-12-07)
- S-PXL-SPEC: https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (fetched 2026-12-07)
- S-REL: pixel editor release notes, https://www.pixel-editor.org/release-notes/ (fetched 2026-12-12; `-noinapp` 1.3.5 and 1.3.15.5, `-power-of-two-size` 1.3.18-beta2)
- S-SRC: pixel editor source, https://github.com/pixel-editor/pixel-editor (read 2026-12-12; `src/app/file/*_format.cpp`, `src/app/cli/app_options.cpp`, `src/app/ui/export_file_window.cpp`)
- S-SCRIPT: https://www.pixel-editor.org/docs/scripting/ (fetched 2026-12-12; `classic-gaps/scripting.md` lists the pages it read)
- ADR-0010, ADR-0011 (superseded by ADR-1237), ADR-1244 (`decisions/`)

## Generated cases of the criteria

The generated cases of the criteria of this file.

### type:PxlRefusedOption

- **Owner:** PXL

```rust
/// The options of section 3.2 with status deliberate-difference and the names of section 3.2.1.
pub enum PxlRefusedOption {
    Shell,
    Script,
    ScriptParam,
    ListTilesets,
    TrimGrid,
    Ui,
    HeapCheck,
}
```


### type:PxlSupportExtension

- **Owner:** PXL

```rust
/// The formats of the support table of `formats/other-formats.md` section 1 and `formats/types.md` section 1.1 that have export.
pub enum PxlSupportExtension {
    Pxl,
    Png,
    Gif,
    Bmp,
    Jpeg,
    Tga,
    Pcx,
    Ico,
    Fli,
    Flc,
    Svg,
    Qoi,
    WebP,
    Css,
}
```


### type:PxlInvocationCase

- **Owner:** PXL

```rust
/// One command-line invocation: its arguments and the file and output options among them.
pub struct PxlInvocationCase {
    pub arguments: Vec<String>,
    pub file_and_output_options: Vec<String>,
}
```


### type:PxlJsonErrorCase

- **Owner:** PXL

```rust
/// An invocation with `--json` that fails.
pub struct PxlJsonErrorCase {
    pub arguments: Vec<String>,
}
```


### type:PxlListingCase

- **Owner:** PXL

```rust
/// A listing invocation and the sprite it lists.
pub struct PxlListingCase {
    pub invocation: PxlInvocationCase,
    pub sprite: Sprite,
}
```


### type:PxlCliSelectionCase

- **Owner:** PXL

```rust
/// A sprite, a frame selection and the invocation that selects it on the command line.
pub struct PxlCliSelectionCase {
    pub invocation: PxlInvocationCase,
    pub sprite: Sprite,
    pub selection: Vec<u32>,
}
```


### type:PxlSelectionCase

- **Owner:** PXL

```rust
/// A sprite of a state and a frame selection of the timeline.
pub struct PxlSelectionCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub selection: Vec<u32>,
}
```


### type:PxlGroupHierarchyCase

- **Owner:** PXL

```rust
/// A sprite whose layers form a group hierarchy.
pub struct PxlGroupHierarchyCase {
    pub sprite: Sprite,
}
```
