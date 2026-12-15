# File-format shared types (PXL part D)

Owner: PXL (part D). This file is the single definition of every type that more than one file of
`formats/` and `sheets/` uses: the format identifier, import and export options, the selections
they contain, the warning enum, the reports, and the file-level records that have no field in the
part C model. Other files refer to these types by name and never redefine them.

## 1. Format identifier

### type:FormatId

- **Owner:** PXL

```rust
/// Every file format named in this part. Import and export support is given in §2.1 and in
/// `formats/index.md`; a request outside that support returns err:sprite.format_unsupported.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum FormatId {
    Pxl,    // native pixel editor file (.pixel-editor, .pxl), pxl-chunks.md
    Png,    // png-gif.md §2, §3
    Gif,    // png-gif.md §4, §5
    Bmp,    // other-formats.md §3.1
    Tga,    // other-formats.md §3.2
    Ico,    // other-formats.md §3.3
    Jpeg,   // other-formats.md §4.1
    Pcx,    // other-formats.md §4.3
    Fli,    // other-formats.md §5 import; modern-formats.md §5 export
    Flc,    // other-formats.md §5 import; modern-formats.md §5 export
    Svg,    // other-formats.md §6, export only (pixel editor has no SVG import)
    Qoi,    // modern-formats.md §2, import and export (ADR-1229)
    WebP,   // modern-formats.md §3, import and export (ADR-1229)
    Css,    // modern-formats.md §4, export only (ADR-1229)
}

impl FormatId {
    /// The format of a file extension (case-insensitive, without the dot). None for any other
    /// extension; the CLI maps None to exit code 2 (classic/part-d.md §3.4).
    pub fn from_extension(ext: &str) -> Option<FormatId>;
}
```

`from_extension` maps `pixel-editor` and `pxl` to `Pxl`, `png` to `Png`, `gif` to `Gif`, `bmp`, `tga`,
`ico`, `jpg` and `jpeg` to `Jpeg`, `pcx`, `fli`, `flc`, `svg`, `qoi`, `webp` and `css`. It never
inspects content: the import decision is taken from the magic values (`qry:sprite.probe`).

### 1.1 Operation support

| Format | Import | Export | Warnings and notes |
|---|---|---|---|
| `Pxl` | yes | yes | `pxl-chunks.md` |
| `Png` | yes | yes | `png-gif.md` |
| `Gif` | yes | yes | `png-gif.md` §4, §5; export needs an Indexed sprite |
| `Bmp`, `Tga`, `Ico` | yes | yes | `other-formats.md` §3 |
| `Jpeg`, `Pcx` | yes | yes | `other-formats.md` §4; PCX export needs an Indexed sprite |
| `Fli`, `Flc` | yes | yes (Indexed sprites) | `other-formats.md` §5; `modern-formats.md` §5 |
| `Svg` | no | yes | `other-formats.md` §6; `modern-formats.md` §6. Import returns `err:sprite.format_unsupported` |
| `Qoi` | yes | yes | `modern-formats.md` §2 |
| `WebP` | yes | yes | `modern-formats.md` §3 |
| `Css` | no | yes | `modern-formats.md` §4. Import returns `err:sprite.format_unsupported` |

## 2. Options

### type:ImportOptions

- **Owner:** PXL

```rust
pub struct ImportOptions {
    pub first_frame_only: bool,     // CLI --oneframe; default false. Only frame 1 is decoded.
}
```

With `first_frame_only`, the decoder still parses every frame header (to validate the container)
and decodes only the cels of frame 1. `ImportReport.frames` counts all frames in the file.

### type:ExportOptions

- **Owner:** PXL

The one export-options type. It is used by `qry:sprite.encode` (`pxl-chunks.md` §8), by the image
and sequence rules (`png-gif.md` §5, §6), by the other formats (`other-formats.md` §3 to §6), and by
the CLI `--save-as` path (`classic/part-d.md` §3). The sprite sheet has its own type,
`SpriteSheetOptions` (`sheets/index.md` §2.1), which shares the selection types of §3 below.

```rust
pub struct ExportOptions {
    pub format: FormatId,
    pub allow_drop: bool,                       // Pxl only. Default false (ADR-0490).
    pub cel_content: CelContentFormat,          // Pxl only. Default Compressed (§5).
    pub frames: FrameSelection,                 // every raster output. Default All.
    pub layers: LayerSelection,                 // every raster output. Default Visible.
    pub direction: AnimationDirection,          // sequences and Gif. Default Forward.
    pub scale: Option<ScaleFactor>,             // every raster output. None = 1 (exact rational, §3).
    pub apply_pixel_ratio: bool,                // raster outputs. Default false (REQ-PXL-630).
    pub filename_pattern: SmolStr,              // sequences, split outputs and sheet entries. Default "{title}" (see below); png-gif.md §6.4.
    pub split: SplitMode,                       // one output per unit (§3, §2.1). Default None.
    pub crop: Option<RasterRect>,               // raster outputs, applied before trim. Default None.
    pub trim: TrimMode,                         // raster outputs. Default None.
    pub trim_by_grid: bool,                     // raster outputs; needs a grid. Default false.
    pub ignore_empty: bool,                     // raster outputs. Default false.
    pub merge_duplicates: bool,                 // raster outputs. Default false.
    pub loop_count: Option<u16>,                // Gif only; None uses the sprite property gif.loop.
    pub quality: u8,                            // Jpeg only, 1..=100. Default 90 (ADR-0494).
    pub background: Rgba8,                      // formats without alpha. Default (255, 255, 255, 255).
    pub pixel_scale: u32,                       // Svg and Css only, 1..=10000. Default 1 (modern-formats.md §4, §6).
    pub css_gutter: u32,                        // Css only, 0..=10000. Default 0.
    pub css_with_variables: bool,               // Css only. Default false.
    pub css_generate_html: bool,                // Css only. Default false.
    pub webp: WebpOptions,                      // WebP only. Default WebpOptions::default() (§2.2).
    pub for_twitter: bool,                      // Png and Gif only. Default false (modern-formats.md §7, ADR-1230).
}
```

Validation (returns the code in brackets):

- `scale`: `num / den` in `(0, 16]` with `1 <= den <= 1,000,000` [`err:sprite.export_scale_range`]; the output
  size limit of `png-gif.md` §6.3 applies after scaling [`err:sprite.export_size_limit`].
- `quality`: `1..=100` [`err:sprite.export_quality_range`].
- `background.a`: must be 255 [`err:sprite.export_background_alpha`]; a value below 255 is refused
  because the flattened result would keep alpha (`other-formats.md` §4.2).
- `filename_pattern` after expansion must produce unique names [`err:sprite.export_name_conflict`].
- `pixel_scale` in `1..=10000` and `css_gutter` in `0..=10000` [`err:sprite.export_pixel_scale_range`, detail `option`].
- `webp.compression` in `0..=9` and `webp.quality` in `0..=100` [`err:sprite.export_webp_range`, detail `option`].

Defaults. `format` is the only field with no default: a request without it is refused. Every other field takes the
default written in its field comment above when the request omits it.

The one default of `filename_pattern` is `{title}` (the document title, `sheets/index.md` §6), for sequences, split
outputs and the frame entries of a sprite sheet alike (`SpriteSheetOptions.filename_pattern` has the same default).
A sequence, a split output or a sheet whose pattern contains none of the tokens that output kind needs (`{frame}` for
a sequence and for sheet entries; `{layer}`, `{tag}`, `{slice}` or `{cell}` for the matching split) gets the missing
token appended after one space, so the default gives `{title} {frame}` for a sequence and for every entry of a sheet,
and `{title}` for a single-file image (`png-gif.md` §6.4,
`sheets/index.md` §4.4 and §6.2). Entries are therefore unique under the default, and `err:sheet.filename_conflict`
is raised only by a user pattern that repeats a name.

Errors of the export option validation:

| Code | When |
|---|---|
| `err:sprite.export_scale_range` | `scale` is outside `(0, 16]` or its denominator is outside `1..=1,000,000` |
| see `err:sprite.export_size_limit` | the scaled output exceeds 268,435,456 pixels (`png-gif.md` §6.3) |
| `err:sprite.export_grid_missing` | `split` is `Grid` or `trim_by_grid` is true and the sprite has no grid |
| `err:sprite.export_quality_range` | `quality` is outside `1..=100` |
| `err:sprite.export_name_conflict` | the expanded `filename_pattern` gives two equal file names |
| `err:sprite.export_duration_range` | a frame or GIF delay above 65,535 ms (GIF also a delay below 1 ms, `png-gif.md` §5.4) |
| see `err:sprite.export_pixel_scale_range` | `pixel_scale` outside `1..=10000` or `css_gutter` above 10,000 (`modern-formats.md` §8) |
| see `err:sprite.export_webp_range` | `webp.compression` above 9 or `webp.quality` above 100 (`modern-formats.md` §8) |

### 2.1 Which outputs honour each option

An option that an output does not honour is an error when its value differs from the default
(`err:sprite.export_option_unsupported`, detail `option` = field name, `format` = the output). An
option at its default is ignored silently. This removes silent loss of a requested option.

| Option | Pxl | Png, Gif (single image) | Png, Gif sequence | Bmp, Tga, Ico, Jpeg, Pcx (single image) | Svg | Sheet |
|---|---|---|---|---|---|---|
| `allow_drop` | honoured | refused unless default | refused unless default | refused unless default | refused unless default | refused unless default |
| `cel_content` | honoured | refused unless default | refused unless default | refused unless default | refused unless default | refused unless default |
| `frames` | refused unless All | honoured (one frame) | honoured | honoured (one frame) | honoured (one frame) | honoured |
| `layers` | refused unless Visible | honoured | honoured | honoured | honoured | honoured |
| `direction` | refused unless Forward | honoured (Gif) | honoured | refused unless Forward | refused unless Forward | refused unless Forward |
| `scale` | refused unless None | honoured | honoured | honoured | refused unless None | refused unless None (`SpriteSheetOptions` has no scale field; `sheets/index.md` §4.2) |
| `apply_pixel_ratio` | refused unless false | honoured | honoured | honoured | refused unless false | refused unless false |
| `filename_pattern` | refused unless default | refused unless default when `split` is None; honoured for split outputs (one name per unit, `png-gif.md` §6.4) | honoured | refused unless default | refused unless default | honoured (`sheets/index.md` §6.2) |
| `split` | refused unless None | honoured (one file per unit, named by `png-gif.md` §6.4) | honoured (one file per unit; `Layers` is `--split-layers`, `Grid` is `--split-grid`) | refused unless None | refused unless None | honoured (`sheets/index.md` §2.8) |
| `crop`, `trim`, `trim_by_grid`, `ignore_empty`, `merge_duplicates` | refused unless default | honoured | honoured | honoured | refused unless default | honoured |
| `loop_count` | refused unless None | Gif only | Gif only | refused unless None | refused unless None | refused unless None |
| `quality` | refused unless 90 | refused unless 90 | refused unless 90 | Jpeg only | refused unless 90 | refused unless 90 |
| `background` | refused unless white | used only when the output has no alpha (Bmp, Jpeg, Pcx, Ico with alpha not used) | same | same | not used | same |

Notes: "not used" and "refused unless default" are one rule: a non-default value of an option the output does
not use is `err:sprite.export_option_unsupported`. Naming of a split Png or Gif uses the same expansion as a
sequence (`png-gif.md` §6.4), so the split case has one naming rule. "honoured (one frame)" means a multi-frame selection uses the sequence rule
(`png-gif.md` §6.4), so the output becomes a sequence. Bmp, Tga and Ico keep alpha for RGBA sprites,
so `background` applies to them only to Indexed sprites written as RGB (`other-formats.md` §3.1).

### 2.2 Options added by WG-6836

The six fields added to `ExportOptions` above, and the format-specific type of WebP.

#### type:WebpOptions

- **Owner:** PXL

```rust
/// WebP export options (modern-formats.md §3.2). The defaults are the pixel editor's (webp_options.h).
pub struct WebpOptions {
    pub kind: WebpKind,                 // Default Simple.
    pub loop_forever: bool,             // Default true: loop count 0. False: loop count 1.
    pub compression: u8,                // 0..=9, Lossless only. Default 6.
    pub image_hint: WebpImageHint,      // Lossless only. Default Default.
    pub quality: u8,                    // 0..=100, Lossy only. Default 100.
    pub preset: WebpPreset,             // Lossy only. Default Default.
}
pub enum WebpKind { Simple, Lossless, Lossy }
pub enum WebpImageHint { Default, Picture, Photo, Graph }
pub enum WebpPreset { Default, Picture, Photo, Drawing, Icon, Text }
```

The values of `compression`, `image_hint`, `quality` and `preset` that the chosen `kind` does not use must be at their defaults; otherwise the export fails with `err:sprite.export_option_unsupported` (detail `option`). `Simple` always encodes with compression 6 and hint `Default`.

#### Honour rule for the added options

The columns of §2.1 are extended without new columns: `Qoi` follows the column of `Bmp, Tga, Ico, Jpeg, Pcx` (single image, sequence rule for several frames); `WebP` follows the column of `Png, Gif (single image)` with `direction` honoured, `loop_count` refused unless None (the loop is `webp.loop_forever`) and the split rule of a single container (refused unless None); `Fli` and `Flc` follow the same column as `WebP` without `webp`; `Css` follows the column of `Svg`. For the added fields: `pixel_scale` is honoured by `Svg` and `Css`; `css_gutter`, `css_with_variables` and `css_generate_html` by `Css`; `webp` by `WebP`; `for_twitter` by `Png` and `Gif`. Everywhere else a non-default value is `err:sprite.export_option_unsupported` (AC-PXL-989.1).

### type:CelContentFormat

- **Owner:** PXL

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum CelContentFormat {
    #[default]
    Compressed,   // every image cel is written as cel type 2 (zlib). ADR-0498
    Raw,          // every image cel is written as cel type 0
}
```

The encoder reads this field and reads no preference (`contracts.md` §2 rule 6). The preference
`pixel-editor_format.cel_content` is copied into the field by the caller (`classic/part-d-preferences.md`
§2.2).

## 3. Selections

### type:FrameSelection

- **Owner:** PXL

```rust
pub enum FrameSelection {
    All,                          // every frame in frame order
    Range { from: u32, to: u32 }, // inclusive, zero-based frame indices of the sprite
    Tag(SmolStr),                 // the frames of the named tag, inclusive range of that tag
    Selected(Vec<u32>),           // these frames in the order given; duplicates refused
}
```

Validation: `Range` with `from > to` or `to >= frame count` returns
`err:sprite.export_frame_range`. An unknown tag name returns `err:sprite.export_frame_range` with
detail `tag`. `Selected` with a duplicate or an out-of-range index returns the same code.

### type:LayerSelection

- **Owner:** PXL

```rust
pub enum LayerSelection {
    Visible,                      // layers with flags.visible (default)
    All,                          // every layer, including hidden ones (CLI --all-layers)
    Named(SmolStr),               // one layer by name or by group path "head/hat" (CLI --layer)
    Group(Vec<SmolStr>),          // several layer paths, composited in stacking order
}
```

A `Named` or `Group` path that matches no layer returns `err:sprite.export_layer_not_found`. Names
are not unique (`structure/types.md` §5.1); a name that matches two layers is refused with the same
code and detail `ambiguous = true`, so the caller uses the group path.

### type:AnimationDirection

- **Owner:** PXL

```rust
pub enum AnimationDirection { Forward, Backward, PingPong }
```

`Backward` and `PingPong` order rules are in `png-gif.md` §6.1.

### type:ScaleFactor

- **Owner:** PXL

```rust
/// Export scale as an exact rational, reduced by gcd. Value num / den, 0 < num / den <= 16.
pub struct ScaleFactor { pub num: u32, pub den: u32 }   // 1 <= den <= 1,000,000; gcd(num, den) == 1
```

The CLI takes a decimal and converts it exactly to `num / den` when it has at most six decimal places
(`classic/part-d.md` §3.2); any other value is refused with exit code 2. The arithmetic of `png-gif.md` §6.3 is
integer arithmetic on this value (ADR-0016, ADR-0485).

### type:SplitMode

- **Owner:** PXL

```rust
pub enum SplitMode { None, Layers, Tags, Slices, Grid }
```

`SplitMode` names the unit of one output file or one sheet (`sheets/index.md` §2.8). `Grid` is one output per
grid cell of the sprite's grid (`structure/grid-guides.md`, `cmd:grid.set`); a sprite without a grid returns
`err:sprite.export_grid_missing`. The CLI option `--split-layers` is `SplitMode::Layers` and `--split-grid` is
`SplitMode::Grid`, which closes the command path of both options (DEF-PXL-R1-607). Each split unit's name fills its
own token: `{layer}`, `{tag}`, `{slice}`, or `{cell}` for a grid cell (`sheets/index.md` §6, column and row of the
cell, zero-based, for example `2-1`).

### type:TrimMode

- **Owner:** PXL

```rust
pub enum TrimMode { None, PerFrame, WholeSprite }
```

`TrimMode` semantics are in `sheets/index.md` §2.6. The split and trim types are used by the sheet and by
the single-image rules; they are defined here once and not in `sheets/`.

## 4. Reports and warnings

### type:PxlFormatWarning

- **Owner:** PXL

One warning enum for import and export. Warnings never make an operation fail; a failure is a
`CommandError`. Every variant is produced by a rule of this part, and each rule has an AC that
checks the warning (`pxl-chunks-requirements.md` REQ-PXL-615, REQ-PXL-619; `png-gif.md` REQ-PXL-621,
REQ-PXL-623, REQ-PXL-625; `other-formats.md` REQ-PXL-642; `sheets/requirements.md` REQ-PXL-666).

```rust
pub enum PxlFormatWarning {
    // container and chunks (pxl-chunks.md §3, §4, §6.4)
    TrailingBytes(u64),                    // bytes after the declared size or the last frame
    UnknownChunk(u16),                     // chunk kind outside pxl-chunks.md §2
    UnknownFlagBits { chunk: u16, bits: u32 }, // known chunk with flag bits this part does not define; the bits are ignored
    MaskConverted(SmolStr),                // deprecated 0x2016 mask chunk became a part B mask
    ExternalUnresolved(u32),               // external file entry (id) not opened
    NoPalette,                             // indexed sprite without a palette chunk
    UnknownBlendMode(u16),                 // blend value above 18, read as Normal
    UnknownProperty(SmolStr),              // user property key outside the reserved namespace on an Eidovra-keyed object
    UnsupportedPropertyType(u16),          // user property of a type code with no PropertyValue (pxl-chunks.md §3.3)
    LayerNameDefaulted(u32),               // empty layer name replaced by "Layer N" (N = 1-based file order)
    LayerNameTruncated(u32),               // layer name longer than 128 bytes, cut at a character boundary
    LayerNameControlReplaced(u32),         // control characters replaced by U+FFFD
    IccProfileDropped,                     // ICC bytes of a source that has no place for them dropped (WebP ICCP chunk, modern-formats.md §3.1)
    IccProfileInvalid,                     // ICC bytes of a file fail the validity rules of classic-gaps/colour-management.md §3; the profile is dropped
    ProfileNotEvaluable,                   // a convert to or from a profile without a matrix and curve model; no pixel changed (colour-management.md §4)
    NoneProfileGammaDropped,               // type 0 colour profile chunk with gamma flag 1: the gamma is not stored (pxl-chunks.md §3, row 0x2007)
    TilesetTileZeroCleared(u32),           // tileset tile 0 had pixels; it is the empty tile (tileset id)
    ColourMapAlphaIgnored,                 // TGA colour-map alpha not used (other-formats.md §3.2)
    // PNG and GIF (png-gif.md §2, §4)
    PaletteAlphaExpanded,                  // PNG tRNS with partial alpha, or several alpha-0 entries, expanded to RGBA
    PaletteExpandedNoFreeIndex,            // PNG uses all 256 indices and has no tRNS: expanded to RGBA (png-gif.md §2.2)
    PngGammaIgnored,                       // gAMA without sRGB or iCCP
    ApngIgnored,                           // animation chunks; first image only
    GifColoursExpanded,                    // more than 255 colours, decoded as RGBA
    GifZeroDelay(u32),                     // frame delay 0 cs stored as 1 ms (frame index; ruling R6.4)
    GifDelayClamped(u32),                  // frame delay above 6,553 cs stored as 65,535 ms (frame index; png-gif.md §4.3)
    GifNoGraphicControl(u32),              // image descriptor without GCE (frame index); decoded with disposal 0
    GifDisposalUnknown(u32),               // disposal method 4 to 7 (frame index); treated as 0
    FliColoursExpanded,                    // FLI or FLC union of colours above 255: decoded as RGBA (other-formats.md §5)
    WebpDelayClamped(u32),                 // WebP frame duration above 65,535 ms stored as 65,535 (frame index; modern-formats.md §3.1)
    FrameDurationRaised(u32),              // a frame whose effective duration is 0 ms (.pixel-editor, FLI or FLC, sheet data) stored as 1 ms (frame index; ruling R6.4)
    // export (pxl-chunks.md §6.1, png-gif.md §5.3, sheets/index.md §6)
    FlcDurationQuantised(u32),             // FLC export: the frame's duration is not a multiple of the header speed (frame index; modern-formats.md §5)
    BackgroundIndexAdded(u8),              // Bmp export: flattening colour appended to the palette at this index
    SheetConstraintIgnored,                // sheet layout does not use max_width or max_height (sheets/index.md §2.3)
    UnknownToken(SmolStr),                 // filename token kept literally (sheets/index.md §6)
}
```

### type:DroppedOnExport

- **Owner:** PXL

```rust
pub enum DroppedOnExport {
    OtherSprites,        // document holds sprites other than the exported one
    Assets,              // Document.assets
    Generators,          // Document.generators
    Scenes,              // Document.scenes
    Clips,               // Document.clips
    Overrides,           // Document.overrides
    Conflicts,           // Document.conflicts
    ArtDirection,        // Document.art_direction
    ExportProfiles,      // Document.export_profiles
}
```

The variant names follow the fields of `contracts.md` §3.1 (`type:Document`).

### type:ImportReport

- **Owner:** PXL

```rust
pub struct ImportReport {
    pub format: FormatId,
    pub frames: u32,                          // frames in the file
    pub cels_decoded: u32,
    pub chunks_skipped: u32,                  // unknown or ignored chunk kinds
    pub warnings: Vec<PxlFormatWarning>,      // in the order the decoder met them
    pub webp_kind: Option<WebpKind>,          // WebP only: the kind of the file (modern-formats.md §3.1)
}
```

### type:ExportReport

- **Owner:** PXL

```rust
pub struct ExportReport {
    pub format: FormatId,
    pub encoder: u32,                         // encoder version of pxl-chunks.md §5.5 (PXL constant)
    pub dropped: Vec<DroppedOnExport>,        // set equality with the categories present (REQ-PXL-612)
    pub warnings: Vec<PxlFormatWarning>,
    pub duration_roundings: Vec<DurationRounding>, // Gif only, png-gif.md §5.3
    pub outputs: u32,                         // files produced (sequence or split count)
}

```

`ExportReport.dropped` is the list of categories present in the document, in the enum order, with
no duplicates. It is filled whether or not `allow_drop` is set; with `allow_drop` false the command
fails instead of returning the report (`pxl-chunks.md` §6.1).

## 5. File-level records without a model field

These types describe data of the file that the part C model has no field for. They are read and
written by `pxl-chunks.md` §3.3, which stores each one as a reserved user-data property. They are
not part of `AppState`.

### type:ColourProfileRecord

- **Owner:** PXL

```rust
pub enum ProfileKind { None, Srgb, Icc }

pub struct ColourProfileRecord {
    pub kind: ProfileKind,
    pub gamma: Option<f64>,                   // fixed gamma of the chunk, converted exactly (fixed / 65536)
}
```

Mapping from the record to `ColourProfile` (`classic-gaps/transfer-profile.md` §4), the only conversion, applied by the decoder:

| `kind` | `gamma` | `ColourProfile` | Warning |
|---|---|---|---|
| `None` | `None` | `None` | none |
| `None` | `Some(g)` | `None` | `NoneProfileGammaDropped` |
| `Srgb` | `None` | `Srgb { gamma: None }` | none |
| `Srgb` | `Some(g)` | `Srgb { gamma: Some(round_half_even(g * 65536)) }` | none |
| `Icc` | any | `Icc { bytes }` (`classic-gaps/colour-management.md` §2), when the bytes are valid; otherwise `None` | `IccProfileInvalid` (bytes fail `cm.parse`) |

The encoder maps `None` to kind `None` with no gamma, and `Srgb { gamma }` to kind `Srgb` with `gamma / 65536`. The record is never held on the sprite: the sprite holds the reserved keys of `pxl-chunks.md` §3.3.

### type:ExternalRef

- **Owner:** PXL

```rust
pub struct ExternalRef {
    pub id: u32,                              // entry id of chunk 0x2008, referenced by tilesets
    pub kind: ExternalKind,
    pub name: SmolStr,                        // extension name or file name; never opened (pxl-chunks.md §6.3)
}
```

### type:ExternalKind

- **Owner:** PXL

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExternalKind {
    Palette,                                  // 0: external palette
    Tileset,                                  // 1: external tileset
    PropertiesNamespace,                      // 2: extension name for properties
    TileManagementNamespace,                  // 3: extension name for tile management
}
```

The kind codes are those of the pixel editor file specification (S-PXL-SPEC, entry types 0 to 3). A
code outside 0 to 3 is `err:sprite.format_invalid_field`.

## 6. Frame durations

Frame durations are `u32` milliseconds in the model (`contracts.md` §7.1; ruling R6.4), in the range
`1..=65535`. The part C model field `Frame.duration_ms` has the same type and range (`structure/types.md` §4,
`structure/frames.md` §2). A zero duration is never stored:

- On import, a frame whose stored duration is zero is stored as 1 ms and `FrameDurationRaised(frame)` is recorded,
  whatever the legacy header speed is (`pxl-chunks.md` §4.1 rule 11).
- On GIF import, a delay of 0 centiseconds is stored as 1 ms and `GifZeroDelay(frame)` is recorded
  (`png-gif.md` §4.3).
- On sheet data import, a duration of 0 is stored as 1 ms and `FrameDurationRaised(frame)` is recorded
  (`sheets/index.md` §7.2).
- On FLI and FLC import, a frame whose effective duration is 0 ms is stored as 1 ms and `FrameDurationRaised(frame)`
  is recorded; a computed FLI duration above 65,535 ms is refused (`other-formats.md` §5).
- On export, every frame has `1..=65535` ms, so no zero delay is written. Values above 65,535 ms are
  `err:sprite.export_duration_range`.

The rules are in `pxl-chunks.md` §4.1 and §5.2 and the GIF rounding in `png-gif.md` §5.3.

### type:DurationRounding

- **Owner:** PXL

```rust
pub struct DurationRounding {
    pub frame: u32,                           // output frame index
    pub from_ms: u32,
    pub to_cs: u32,                           // centiseconds written (GIF only)
}
```

`DurationRounding` records each GIF frame whose written delay differs from its duration (`png-gif.md` §5.3).

## 7. References

- S-PXL-SPEC: pixel editor file format specification, https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (entry types, flags and property codes; fetched 2026-12-07)
- `contracts.md` §3.1, §7.1, §9.2 (types and units), `structure/types.md` (part C model fields)
