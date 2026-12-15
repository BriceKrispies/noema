# Import and export commands of the sprite namespace (PXL part D)

Owner: PXL (part D). Requirements, acceptance criteria and tests of the formats these commands read and write:
`formats/png-gif.md` (REQ-PXL-620..630), `formats/other-formats.md` (REQ-PXL-640..649) and `formats/modern-formats.md`.
Shared types: `formats/types.md`.

This file defines the entry points that read and write sprite files: `cmd:sprite.import`, `qry:sprite.probe`,
`qry:sprite.encode` and `cmd:sprite.export_file`. What each format means is in the file named for it; this file holds
what the formats share: the dispatch by format, the staged blob, the project that owns an imported document and the
codes the entry points return.

## 1. Operations

The codes of §2 are the only errors the entry points return, plus the format codes of the other files of this part
(listed in `formats/index.md`).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.pxl_input_bytes_max` | `268435456` | bytes | `REQ-PXL-620` |
| `limit.pxl_encode_output_max` | `536870912` | bytes | `REQ-PXL-622` |

### type:SpriteCommand — Payload enum of the `sprite` namespace

- **Owner:** PXL

One variant per `cmd:sprite.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SpriteCommand {
    Import { format: FormatId, source: ContentHash, project: Id<Project>, options: ImportOptions },
    ExportFile { sprite: Id<Sprite>, options: ExportOptions },
    ImportSequence { project: Id<Project>, files: Vec<SequenceFile> },
    ReopenClosed { document: Option<Id<Document>> },
    Transfer { source_document: Id<Document>, source_sprite: Id<Sprite>, target_document: Id<Document>, target_sprite: Id<Sprite>, items: TransferItems, after_frame: Option<Id<Frame>>, above_layer: Option<Id<Layer>> },
    AssignProfile { document: Id<Document>, sprite: Id<Sprite>, profile: ColourProfile },
    ConvertProfile { document: Id<Document>, sprite: Id<Sprite>, target: ColourProfile },
    Create { document: Id<Document>, name: SpriteName, size: SpriteSize, colour_mode: ColorMode, pixel_ratio: PixelRatio, background: Option<PixelValue> },
    Delete { document: Id<Document>, sprite: Id<Sprite> },
    Duplicate { document: Id<Document>, sprite: Id<Sprite>, name: SpriteName },
    ResizeCanvas { document: Id<Document>, sprite: Id<Sprite>, placement: CanvasPlacement },
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, patch: SpritePatch },
}
```

### cmd:sprite.import — Create a document from staged bytes

- **Satisfies:** REQ-PXL-620, REQ-PXL-624
- **Gating:** REQ-PXL-620, REQ-PXL-621, REQ-PXL-624, REQ-PXL-625
- **Effects:** none
- **Limits:** limit.pxl_input_bytes_max
- **Payload:** `SpriteImportRequest { format: FormatId, source: ContentHash, project: Id<Project>, options: ImportOptions }`.
  `source` is a blob placed in the store by a boundary (`contracts.md` §5, PickFile result). `project`
  is the project that owns the new document (§3). `format` is the format the file pick selected with
  `qry:sprite.probe`; a format that cannot be imported (`formats/types.md` §1.1) is refused.
- **Result:** `SpriteImportResult { document: Id<Document>, report: ImportReport }`.
- **Errors:** `err:sprite.format_unsupported`, `err:sprite.format_limit_exceeded`, `err:sprite.format_png_invalid`, `err:sprite.format_gif_invalid`, `err:sprite.format_bmp_invalid`, `err:sprite.format_tga_invalid`, `err:sprite.format_ico_invalid`, `err:sprite.format_jpeg_invalid`, `err:sprite.format_pcx_invalid`, `err:sprite.format_fli_invalid`, `err:sprite.format_qoi_invalid`, `err:sprite.format_webp_invalid`, `err:sprite.format_invalid_field`, `err:sprite.corrupt_structure` (`structure/errors.md`), `err:sprite.import_source_missing`, `err:project.not_found`, `err:document.limit_exceeded` (PER).
- **Undo:** none. The command creates a document; closing it is a PER operation.
- **Surfaces:** `ui:menu.file.import_sprite` (the file pick, then `qry:sprite.probe` selects the format); MCP tool `sprite.import`; CLI `eidovra --batch <file>` (`classic/part-d.md` §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ blob_present(State, Source)` | `err:sprite.import_source_missing` | `REQ-PXL-620` |
| 2 | `\+ map.has(projects(session(State)), Project)` | `err:project.not_found` | `REQ-PXL-620` |
| 3 | `bytes_len(blob.bytes(State, Source)) > limit.pxl_input_bytes_max` | `err:sprite.format_limit_exceeded` | `REQ-PXL-620` |
| 4 | `\+ format_importable(Format)` | `err:sprite.format_unsupported` | `REQ-PXL-620` |
| 5 | `png_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_png_invalid` | `REQ-PXL-620` |
| 6 | `gif_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_gif_invalid` | `REQ-PXL-624` |
| 7 | `bmp_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_bmp_invalid` | `REQ-PXL-620` |
| 8 | `tga_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_tga_invalid` | `REQ-PXL-620` |
| 9 | `ico_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_ico_invalid` | `REQ-PXL-620` |
| 10 | `jpeg_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_jpeg_invalid` | `REQ-PXL-620` |
| 11 | `pcx_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_pcx_invalid` | `REQ-PXL-620` |
| 12 | `fli_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_fli_invalid` | `REQ-PXL-620` |
| 13 | `qoi_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_qoi_invalid` | `REQ-PXL-620` |
| 14 | `webp_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_webp_invalid` | `REQ-PXL-620` |
| 15 | `field_invalid(Format, blob.bytes(State, Source))` | `err:sprite.format_invalid_field` | `REQ-PXL-620` |
| 16 | `structure_invalid(Format, blob.bytes(State, Source))` | `err:sprite.corrupt_structure` | `INV-PXL-400` |
| 17 | `document_count_exceeded(State, Project)` | `err:document.limit_exceeded` | `REQ-PXL-620` |
| 18 | `true` | `ok(sprite.imported_state(State, Project, Format, blob.bytes(State, Source), Options), sprite.import_result(State, Project, Format, blob.bytes(State, Source), Options), [])` | `REQ-PXL-620`, `REQ-PXL-624` |

The payload fields are `Format`, `Source` (the staged blob), `Project` and `Options`; `blob.bytes(State, Source)` is the blob read from the store, and `sprite.import_document(State, Project, Format, Source, Options)` is the id of the document the import creates (the `document` of `SpriteImportResult`). The rows run in this order: the blob and project checks first, then the input limit (checked before the memory it protects is allocated), then the format check, then the per-format codes of `png-gif.md` §2.4 and §4.5, `other-formats.md` §7 and `modern-formats.md` §8, then the document limit of the project (§3). Each per-format row applies only when `Format` is the format it names.

Outcome 18 creates the document in the project; that creation is recorded as one history entry of the import, which the transition appends (ADR-1171, decision D1).


### type:ProbeResult

- **Owner:** PXL

```rust
pub struct ProbeResult {
    pub format: Option<FormatId>,   // None when no supported format recognises the content
    pub width: u32,                 // 0 when format is None
    pub height: u32,
    pub frames: u32,
    pub depth: u16,                 // colour depth in bits; 0 when format is None
}
```

The result of `qry:sprite.probe` (below). `FormatId` is `formats/types.md` §1.

### type:SpriteQuery — Payload enum of the `sprite` namespace

- **Owner:** PXL

One variant per `qry:sprite.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SpriteQuery {
    Probe { bytes: ContentHash },
    Encode { sprite: Id<Sprite>, options: ExportOptions },
    Sequence { name: SmolStr, listing: Vec<SmolStr> },
    ClosedDocuments,
    Validate { sprite: Id<Sprite> },
    Info { sprite: Id<Sprite> },
}
```

### qry:sprite.probe — Identify a file format from its first bytes

- **Satisfies:** REQ-PXL-620
- **Gating:** REQ-PXL-620
- **Limits:** none
- **Parameters:** `{ bytes: ContentHash }`. Reads at most the first 128 bytes.
- **Result:** `ProbeResult { format: Option<FormatId>, width: u32, height: u32, frames: u32, depth: u16 }`. `format` is `None` when no supported format recognises the content. Width, height, frames and depth are 0 when `format` is `None`.
- **Errors:** `err:sprite.import_source_missing` when the blob is absent. Unknown content is not an error.

The query is pure and changes no state. Format detection looks at magic values only (§4).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ blob_present(State, Bytes)` | `err:sprite.import_source_missing` | `REQ-PXL-620` |
| 2 | `true` | `ok(sprite.probe_result(Bytes))` | `REQ-PXL-620` |

The parameter is `Bytes` (a `ContentHash`). Row 2 is taken for every content, so unknown content is not an error: it gives `format` `None` and zero width, height, frames and depth (ProbeResult).


### qry:sprite.encode — Encode a sprite into a format

- **Satisfies:** REQ-PXL-622, REQ-PXL-626
- **Gating:** REQ-PXL-622, REQ-PXL-626, REQ-PXL-628
- **Limits:** limit.pxl_encode_output_max
- **Parameters:** `{ sprite: Id<Sprite>, options: ExportOptions }` (`formats/types.md` §2); the format is `options.format` (`png-gif.md` §5, `other-formats.md`, `modern-formats.md`).
- **Result:** `EncodeResult { bytes: ContentHash, report: ExportReport }`. The bytes are stored as a blob by the caller.
- **Errors:** `err:sprite.not_found`, `err:sprite.format_limit_exceeded` (output above 512 MiB), `err:sprite.export_duration_range`, `err:sprite.export_option_unsupported`, `err:sprite.export_frame_range`, `err:sprite.export_layer_not_found`.

The query is pure. The same sprite and options always produce the same bytes (REQ-PXL-622).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-PXL-622` |
| 2 | `encoded_output_bytes(State, Sprite, Options) > limit.pxl_encode_output_max` | `err:sprite.format_limit_exceeded` | `REQ-PXL-628` |
| 3 | `duration_out_of_range(State, Sprite, Options)` | `err:sprite.export_duration_range` | `REQ-PXL-622` |
| 4 | `option_unsupported(Options, format(Options))` | `err:sprite.export_option_unsupported` | `REQ-PXL-622` |
| 5 | `frame_selection_invalid(State, Sprite, Options)` | `err:sprite.export_frame_range` | `REQ-PXL-622` |
| 6 | `layer_selection_not_unique(State, Sprite, Options)` | `err:sprite.export_layer_not_found` | `REQ-PXL-622` |
| 7 | `true` | `ok(sprite.encode_result(State, Sprite, Options))` | `REQ-PXL-622`, `REQ-PXL-626` |

The parameters are `Sprite` and `Options`. The rows follow the order of the `Errors` field. The encoder runs no check after a refusal and writes no bytes. `frame_selection_invalid` and `layer_selection_not_unique` are the selection rules of `formats/types.md` section 3, and `option_unsupported` the rule of section 2.1 of that file, as the detail of the code names. Row 2 is checked while writing, so the output bound applies to the encoded size (§2).




### cmd:sprite.export_file — Encode and write a file

- **Satisfies:** REQ-PXL-622, REQ-PXL-626
- **Gating:** REQ-PXL-622, REQ-PXL-626, REQ-PXL-628
- **Limits:** limit.pxl_encode_output_max
- **Payload:** `SpriteExportFileRequest { sprite: Id<Sprite>, options: ExportOptions }`.
- **Result:** `SpriteExportFileResult { report: ExportReport }`.
- **Effects:** eff:PickFile, eff:WriteFiles. `Effect::PickFile` with a save request asks PLAT for a destination token (PLAT names the save variant, `formats/_interfaces.md` contract issue 11). The encoded bytes, with their SHA-256, are then written by `Effect::WriteFiles(FileWriteRequest)` (ruling R2.6; `contracts.md` §5). The command never names a path (`contracts.md` §2 rule 5). The capability `export.write` gates the write (SEC).
- **Errors:** `err:sprite.not_found`, `err:sprite.format_limit_exceeded`, `err:sprite.export_duration_range`, `err:sprite.export_option_unsupported`, `err:sprite.export_frame_range`, `err:sprite.export_layer_not_found` (every code of `qry:sprite.encode`).
- **Undo:** none. The document is not changed.
- **Surfaces:** `ui:menu.file.export_as`, `ui:menu.file.save_copy_as` (Save copy as: this command leaves the document, its location and its dirty state unchanged, `classic-gaps/file-commands.md` §2); MCP tool `sprite.export_file`; CLI `--save-as <file>` (`classic/part-d.md` §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-PXL-622` |
| 2 | `encoded_output_bytes(State, Sprite, Options) > limit.pxl_encode_output_max` | `err:sprite.format_limit_exceeded` | `REQ-PXL-628` |
| 3 | `duration_out_of_range(State, Sprite, Options)` | `err:sprite.export_duration_range` | `REQ-PXL-622` |
| 4 | `option_unsupported(Options, format(Options))` | `err:sprite.export_option_unsupported` | `REQ-PXL-622` |
| 5 | `frame_selection_invalid(State, Sprite, Options)` | `err:sprite.export_frame_range` | `REQ-PXL-622` |
| 6 | `layer_selection_not_unique(State, Sprite, Options)` | `err:sprite.export_layer_not_found` | `REQ-PXL-622` |
| 7 | `true` | `ok(State, sprite.export_file_result(State, Sprite, Options), [PickFile(sprite.save_request(Sprite, Options)), WriteFiles(sprite.file_write(State, Sprite, Options))])` | `REQ-PXL-622`, `REQ-PXL-626` |

A successful export also replaces the document's remembered export (`LastExport`, `classic-gaps/file-commands.md` §3), which Repeat Last Export runs again. The payload fields are `Sprite` and `Options`. The rows are those of `qry:sprite.encode` (the same codes, the same guards), so a refused export changes no state and emits no effect. Row 7 is the only successful row: the bytes are encoded, a destination token is asked of PLAT (`eff:PickFile`) and the bytes are written (`eff:WriteFiles`). The command never names a path.

## 2. Resource constraints

Each limit is checked before the memory it protects is allocated. Every limit is a named constant, so the decode and
encode work bounded by them is pure work of bounded size that may run inside `transition` under ADR-1063 and ADR-0471;
a request beyond a limit is refused before any decoding or encoding starts.

| Limit | Value | Enforced at |
|---|---|---|
| Maximum input bytes | 268,435,456 (256 MiB) | `cmd:sprite.import` row 3 |
| Maximum encoder output | 536,870,912 bytes (512 MiB), checked while writing | `qry:sprite.encode` row 2 |

## 3. Project of an imported document

A document created by `cmd:sprite.import` belongs to the project named in the request. The UI and the
CLI always supply one. The UI supplies the session's scratch project, which PER creates with
`cmd:project.new` when the session starts and which holds every untitled document of the session. The
CLI creates one project per invocation. A document is therefore never without a project
(`persistence/commands-project-document.md` `cmd:document.create`).

## 4. Platform, security and interaction notes

- Platform: identical on native and wasm32 (`contracts.md` §10). The wasm build runs the decoders on a
  worker (ADR-0005); no file is read on the main thread.
- Security: every length field is bounds-checked before a read; no field names a path, a process or a
  URL. Blob contents are untrusted and fully validated before any model value is built.
- Format detection by magic only. The export dialog shows the format chosen by the user, and the
  extension never decides the import format (`ui:menu.file.import_sprite`).

## 5. Errors of these operations

| Code | When |
|---|---|
| `err:sprite.format_unsupported` | the format has no import (Svg, Css), or the content matches no importable format |
| `err:sprite.format_limit_exceeded` | the input is above `limit.pxl_input_bytes_max` or the encoded output is above `limit.pxl_encode_output_max` |
| `err:sprite.format_invalid_field` | a field of the file is outside its valid range (the value rules are in the file of each format) |
| `err:sprite.export_duration_range` | a frame or GIF delay above 65,535 ms (`formats/types.md` §5) |
| `err:sprite.export_option_unsupported` | an option at a non-default value that the output does not honour (`formats/types.md` §2.1); detail `option` and `format` |
| `err:sprite.export_frame_range` | a frame selection that is empty, reversed, out of range, or names an unknown tag (`formats/types.md` §3) |
| `err:sprite.export_layer_not_found` | a layer selection that matches no layer or matches two (`formats/types.md` §3) |
| `err:sprite.import_source_missing` | the staged content hash names no blob in the store |
