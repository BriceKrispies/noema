# File formats (PXL part D): index

Owner: PXL (part D). Covers the import and export of every file format Eidovra reads or writes for
sprites, and the codec boundary between the pure core and PLAT.

## Format set

| Format | Import | Export | File | Decision |
|---|---|---|---|---|
| `.pixel-editor`, `.pxl` (native pixel editor) | yes | yes | `pxl-chunks.md`, `pxl-chunks-requirements.md` | ADR-0490 |
| PNG (indexed, RGBA, grayscale) | yes | yes | `png-gif.md` §2, §3 | ADR-0492 |
| GIF | yes | yes | `png-gif.md` §4, §5 | ADR-0491, ADR-0492 |
| BMP | yes | yes | `other-formats.md` §3.1 | ADR-0493, ADR-0494 |
| TGA | yes | yes | `other-formats.md` §3.2 | ADR-0493 |
| ICO | yes | yes | `other-formats.md` §3.3 | ADR-0493 |
| JPEG | yes | yes (lossy) | `other-formats.md` §4.1 | ADR-0494 |
| PCX | yes | yes | `other-formats.md` §4.3 | ADR-0493, ADR-0492 |
| FLI, FLC | yes | yes (Indexed) | `other-formats.md` §5, `modern-formats.md` §5 | ADR-0493, ADR-1229 |
| SVG | no (pixel editor has none) | yes | `other-formats.md` §6, `modern-formats.md` §6 | ADR-0493, ADR-1233 |
| PNG and GIF sequences | yes (single image) | yes | `png-gif.md` §6 | ADR-0491 |
| Sprite sheet (PNG plus JSON) | yes | yes | `sheets/index.md`, `sheets/requirements.md` | ADR-0496 (import and editor rules); packing and metadata are EXP's (ADR-0757, ADR-0760) |
| QOI | yes | yes | `modern-formats.md` §2 | ADR-1229 |
| WebP | yes | yes | `modern-formats.md` §3 | ADR-1229 |
| CSS | no (pixel editor has none) | yes | `modern-formats.md` §4 | ADR-1229 |

## Shared types

`formats/types.md` is the single definition of `FormatId`, `ExportOptions`, `ImportOptions`,
`FrameSelection`, `LayerSelection`, `AnimationDirection`, `ScaleFactor`, `SplitMode`, `TrimMode`,
`PxlFormatWarning` (used by import and export), `DroppedOnExport`, `ImportReport`, `ExportReport`,
`DurationRounding`, `ProfileKind`, `ColourProfileRecord`, `ExternalRef` and `ExternalKind`. Every other
file of this part uses these names and does not redefine them.

## Commands and queries of this part

| Identifier | Kind | Purpose | Defined in |
|---|---|---|---|
| `cmd:sprite.import` | command | Create a document from staged bytes of any supported format | `pxl-chunks.md` §8.1 |
| `qry:sprite.probe` | query | Identify a format from its first bytes | `pxl-chunks.md` §8.2 |
| `qry:sprite.encode` | query | Encode a sprite into a supported format (pure); returns a blob hash | `pxl-chunks.md` §8.3, `png-gif.md` §5 |
| `cmd:sprite.export_file` | command | Encode a sprite and hand the bytes to `cmd:export.write` with a save location from a save dialog (PLAT) | `pxl-chunks.md` §8.4 |
| `cmd:sheet.export` | command | Sprite sheet image and data: builds `ExportTarget::Atlas`, then `cmd:export.compile` and `cmd:export.write` (EXP) | `sheets/index.md` §3 |
| `qry:sheet.plan` | query | Sprite sheet layout without rendering | `sheets/index.md` §3 |
| `cmd:sheet.import` | command | Create a sprite from a sheet image and data or grid | `sheets/index.md` §7 |

`qry:sprite.encode` returns the encoded bytes as a blob hash (`ContentHash`). Files leave the system only through
the export pipeline (`export/compile-pipeline.md`, REQ-EXP-001): `cmd:sprite.export_file` takes the save location
from `Effect::PickFile` and passes the encoded bytes to `cmd:export.write`, which emits
`Effect::WriteFiles(FileWriteRequest)` after the export capability check (ruling R2.6, PLAT). No part-D command
emits `Effect::Store` for file bytes. The export never changes the document content.
Encoding is pure, so the same sprite and options always produce the same bytes (REQ-PXL-610, REQ-PXL-622,
REQ-PXL-667, REQ-PXL-693).

## Codec boundary

Every codec in this part is pure: bytes in and a model out, or a model in and bytes out. Codecs
perform no I/O, read no clock and use no randomness. zlib and the image decoders are the pure-Rust
crates selected by PLAT (`platforms/technology-baseline.md`), used inside the core. Reading and
writing bytes to disk, and the browser's file access, are effects performed by PLAT and PER.

## Template coverage

This file answers the template sections that apply to the formats as a group. Purpose and scope:
§1 of `classic/part-d.md`. Responsibilities: the table above. Non-responsibilities: pixel compositing (RAS),
colour conversion (RAS), file dialogs (PLAT and UI), revision storage (PER). Dependencies: `_interfaces.md`.
Data structures and interfaces: `types.md`, and each file's command section. Errors: each file's error table.
Resource constraints: `pxl-chunks.md` §10 and `png-gif.md` §9. Platform: identical output on native and
wasm32, verified by REQ-PXL-610. Security: every header and length field is bounds-checked and no codec
opens a file (ADR-0490). Testing and acceptance: each file's requirement, AC and TEST blocks, indexed in
`classic/part-d.md` §4.

## Files

| File | Content |
|---|---|
| `types.md` | Shared types and the honour matrix of export options per format |
| `pxl-chunks.md` | Native `.pixel-editor` format: chunks, decode, encode, Eidovra-only data, round-trip, commands |
| `pxl-chunks-requirements.md` | Requirements, acceptance criteria and tests of `pxl-chunks.md` (REQ-PXL-600..619) |
| `png-gif.md` | PNG and GIF import and export, timing, sequences, scaling, pixel ratio (REQ-PXL-620..630) |
| `other-formats.md` | BMP, TGA, ICO, JPEG, PCX, FLI and FLC import, SVG (REQ-PXL-640..649) |
| `modern-formats.md` | QOI, WebP, CSS, FLI and FLC export, SVG options, Export for Twitter, export dialog fields (REQ-PXL-980..986, 989, 990) |
| `_interfaces.md` | Consumes, provides and contract issues of part D |
