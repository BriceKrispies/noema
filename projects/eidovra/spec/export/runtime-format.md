# Eidovra Runtime Format (ERF)

Owner: EXP. Identifiers: REQ-EXP-030..037, INV-EXP-005, INV-EXP-007, TEST-EXP-030..034.
Decisions: ADR-0751 (package layout, digests), ADR-0753 (alpha and sampling), ADR-0755 (coordinate convention),
ADR-0756 (payload encodings), ADR-0758 (native editable package), ADR-0763 (over operator; the blend of section 8),
ADR-0766 (native package closure), ADR-0769 (file names, integrity, element types, absent optional keys, validation
collects every issue).
Schema: `runtime-schema.md` (JSON Schema 2020-12 for `erf.json`).
Rig, physics, clip and scene payloads: `rig-physics-scene.md`. Engine behaviour: `engine-interop.md`.

ERF is what an engine loads. It is a self-contained set of files that needs no Eidovra application code, no
project store and no network access (REQ-EXP-055).

## 1. Package layout

An ERF package is a directory `{t}/` produced by a `RuntimePackage` target:

```
{t}/
  erf.json                      manifest (UTF-8 JSON, schema runtime-schema.md, at most 16 MiB)
  buffers/NNNN.bin              binary payloads: depth, index, mesh, skin, clip key data (little-endian)
  textures/NNNN.png             PNG payloads: colour sprite frames, atlases, normal maps
```

Rules:

1. Every payload file is named in `erf.json` with its byte length and SHA-256 (hex, lowercase). An engine verifies
   every payload it loads, always (section 6.1 `integrity`; section 10 `digest`).
2. File names are derived, not chosen. `NNNN` is the zero-based position of the declaration in `buffers` or `textures`,
   as four decimal digits (`buffers/0003.bin`). The manifest `name` is the human name of section 2 and is never used as
   a file name, so `leg.front.left#0` and `Leg` produce valid, distinct, portable file names (ADR-0769). A file name
   that is not the derived name is `err:export.validation_failed` (validation rule `file_mapping`).
3. `erf.json` is the only entry point. No file is required to be read in a particular order.
4. The package contains no file that `erf.json` does not name, except the native-package index of section 9
   (not in ERF packages).

## 2. Identifiers inside ERF

- Each table of the manifest is an array. Cross-references are integer indices into the target array,
  zero-based, validated to be in range (INV-EXP-007).
- Human-readable names are strings: `[A-Za-z0-9_.#-]{1,128}`, unique within their table. Eidovra names built from
  GRM semantic keys keep their form (`leg.front.left#0`), so names are stable across regeneration when the
  semantic key is stable (ADR-0007).
- No runtime identifier is a UUID or a hash. Derived and authored Eidovra ids are exported only as a `source_id`
  string for traceability; engines must not depend on them.

## 3. Units

| Quantity | Unit | Type in JSON |
|---|---|---|
| Length in world and object space | metre | number |
| Raster position and size | pixel (integer unless stated) | integer or number |
| Pivot and attachment origin in raster | pixel, f64 | number |
| Angle | radian | number |
| Quaternion | unit, order `[x, y, z, w]` (scalar last) | `[number, number, number, number]` |
| Mass | kilogram | number |
| Clip time | microsecond | integer (`i64`) |
| Sprite frame duration | millisecond | integer (`u32`) |
| Depth value | `2^-16` metre per count (`DEPTH_QUANTUM`); stored as the code `DC = D + 2^31` (ADR-0432) | integer (`u32`) |

`erf.json` declares `units` explicitly (section 6.1). `pixels_per_metre` (ppm) is the art direction value
(ART `pixels_per_metre`, default `16.0`). It converts pixels to metres along the projection's horizontal axis at
zoom 1: `metres = pixels / ppm`.

## 4. Coordinate conventions

### 4.1 Eidovra convention (declared as `"eidovra-world-v1"`)

Contracts §7.2: world and object space are right-handed; +X right, +Y up, +Z toward the viewer; the ground is the XZ
plane at Y = 0. Bone-local space is right-handed with +X from head to tail, +Y the bone's up vector at rest, and
+Z = X × Y. Raster space has its origin at the top-left, +x right, +y down, and pixel `(x, y)` covers
`[x, x+1) x [y, y+1)`.

Depth codes increase toward the viewer (contracts §7.3). Depth buffers of engines are often the opposite; section 4.3
gives the conversion, which acts on the signed depth `D = DC - 2^31`.

### 4.2 Projection

Sprites are already projected to raster space by the canonical renderer. The projection used is stored once per sprite
as `ProjectionDecl` (rig-physics-scene.md section 2), with REN's `Projection` fields: `family`, `ground_x`, `ground_z`,
`vertical`, `pixels_per_metre`. With these, for a world point `(X, Y, Z)` in metres:

```
raster.x = ppm * (ax * X + bx * Z)
raster.y = ppm * (ay * X + by * Z - vy * Y)
```

(`ground_x = (ax, ay)`, `ground_z = (bx, by)`, `vertical = vy`; `rendering/projection.md` §2 is the authority.)

The projection is linear: it has no translation term (`rendering/projection.md` section 2, the affine map of contracts
section 7.3 with a zero offset). The world origin `(0, 0, 0)` therefore maps to raster `(0, 0)`, the top-left corner of
the canvas. Sprite placement in a scene uses the pivot and the object origin of `engine-interop.md` section 2.3, not an
offset in this formula (ADR-0768).

Inverse on the ground plane `Y = 0`: given raster `(rx, ry)` in pixels, solve the 2 x 2 system with determinant
`D = ppm * (ax * by - bx * ay)` (a non-zero value for every valid projection):

```
X = (by * rx - bx * ry) / D
Z = (-ay * rx + ax * ry) / D
```

Both formulas use only `+ - * /`, so they are correctly rounded (contracts §10).

### 4.3 Conversion to engine conventions

An engine that does not use the Eidovra convention converts every position, quaternion and triangle with the
matrix `C` of its row in this table. Winding is reversed when `det(C) < 0`, because a reflection flips the
orientation of triangles. Depth is converted when the engine's depth buffer uses the opposite sense. The column `Depth after
conversion` states the engine value as a function of the signed depth `d = DC - 2^31` of a covered pixel (`DC != NO_DEPTH`); an
uncovered pixel stays uncovered.

| Engine convention (chosen by the engine's loader, not written to the file) | `C` (applied to positions) | Quaternion `(x, y, z, w)` after `C` | Reverse winding | Depth after conversion |
|---|---|---|---|---|
| `eidovra-world-v1` (identity) | `diag(1, 1, 1)` | `(x, y, z, w)` | no | `d` |
| `y-down-rh` (Y down, right-handed, Z toward viewer) | `diag(1, -1, 1)` | `(-x, y, -z, w)` | yes | `d` |
| `y-up-lh` (Y up, left-handed, Z into screen) | `diag(1, 1, -1)` | `(-x, -y, z, w)` | yes | `-d` |
| `y-down-lh` (Y down, left-handed, Z into screen) | `diag(1, -1, -1)` | `(x, -y, -z, w)` | no | `-d` |

Derivation of the quaternion column: for a rotation by `θ` about unit axis `a`, a reflection `M` gives
`M R M = R(θ' , M a)` with the same magnitude; for `diag(1,-1,1)` the axis `a` maps to `(ax, -ay, az)` and the angle
to `-θ`, which yields `(-qx, qy, -qz, qw)` up to the sign of the whole quaternion (the same rotation). The other rows
follow the same way. Quaternion sign is preserved by these formulas, so no renormalisation is needed.

Test vectors (AC-EXP-031.1): `C` applied to `(1, 2, 3)` gives `(1, -2, 3)`, `(1, 2, -3)`, `(1, -2, -3)` for the
three non-identity rows.

### 4.4 Normals and deformation

Normals transform with the same `C` (the matrices are diagonal, so inverse transpose equals `C`). Skinning and
clips are computed in Eidovra space and converted once at load, or the engine applies `C` to every bone transform
through its basis change; both give the same results within floating-point rounding.

## 5. Colour spaces and payload encodings

| Payload | File type | Encoding | `colour_space` in manifest |
|---|---|---|---|
| Colour frame, atlas, layer | PNG RGBA8 | straight alpha, sRGB-encoded values | `srgb` |
| Colour, grayscale sprite | PNG GrayAlpha8 | value and alpha, sRGB-encoded | `srgb` |
| Indexed sprite | PNG Indexed8 plus palette | indices; colours from the palette | `index` |
| Normal map | PNG RGBA8 | linear data, `c = (n * 0.5 + 0.5) * 255` | `data` |
| Depth | buffer `u32le` | depth code `DC = D + 2^31`, `NO_DEPTH = 0` (raster-maps.md section 5) | `data` |
| Part and material indices | buffer `u16le` | index, 0 is none | `data` |
| Collision mask | buffer `u8` packed rows | 1 bit per pixel, MSB first | `data` |

Decision (ADR-0753): colour values stay sRGB-encoded in files and are not converted on load. Eidovra blends
encoded values (contracts §11), so an engine that samples into an sRGB format (hardware decode) and blends in linear
light produces different pixels. Conformance requires the engine to sample into a non-sRGB format and blend encoded
values, or to state in its conformance report that it does not.

## 6. Manifest

### 6.1 Root

```rust
pub struct ErfManifest {
    pub format: SmolStr,                       // "eidovra.runtime"
    pub version: ErfVersion,                   // section 7; ERF 1.0 in v1
    pub required_extensions: Vec<SmolStr>,     // empty in v1; section 7.3
    pub exporter: SmolStr,                     // "eidovra-export/1"
    pub conventions: Conventions,
    pub units: Units,
    pub integrity: Integrity,
    pub buffers: Vec<BufferDecl>,
    pub textures: Vec<TextureDecl>,
    pub palettes: Vec<PaletteDecl>,
    pub sprites: Vec<SpriteDecl>,              // rig-physics-scene.md section 2
    pub assets: Vec<AssetDecl>,                // rig-physics-scene.md sections 3 to 6
    pub clips: Vec<ClipDecl>,                  // rig-physics-scene.md section 7
    pub scenes: Vec<SceneDecl>,                // rig-physics-scene.md section 8
    pub diagnostics: Vec<SmolStr>,             // exporter warnings (compile-pipeline.md section 4)
}

pub struct ErfVersion { pub major: u16, pub minor: u16 }   // ERF 1.0 is {1, 0}

pub struct Conventions {
    pub data_convention: SmolStr,              // "eidovra-world-v1" in every ERF 1.x file; the file is never pre-converted,
                                               // engines convert with section 4.3
    pub raster_origin: SmolStr,                // "top-left"
    pub quaternion_order: SmolStr,             // "xyzw"
}

pub struct Units {
    pub length: SmolStr,                       // "metre"
    pub angle: SmolStr,                        // "radian"
    pub time_clip: SmolStr,                    // "microsecond"
    pub time_frame: SmolStr,                   // "millisecond"
    pub pixels_per_metre: f64,                 // finite, in [1.0, 256.0] (ADR-0423); default 16.0; err:artdir.field_out_of_range otherwise
}

pub struct Integrity {
    pub digest: SmolStr,                       // "sha256"
    pub required: bool,                        // must be true in ERF 1.0 (section 10 rule `integrity`)
}
```

`integrity.required` has one defined meaning in ERF 1.0: it is `true`, and every reader verifies every payload
regardless of its value. A manifest with `required` set to `false` is rejected by rule `integrity`. The writer always
writes `true`. No reader option can skip verification.

Every `f64` in the manifest is finite (`err:export.value_not_finite`). Every array is sorted by its stated key where
the key exists (`name` or `index`), so the JSON is deterministic.

Optional fields are serialised by one rule (ADR-0769): an `Option::None` field is an **absent key**. A writer never writes
`null` for an object field and never writes a key whose value is absent. `null` appears only as an element of an array
typed `Vec<Option<T>>` (for example `LayerRecordDecl.textures`), where the position must be kept.

### 6.2 Payload declarations

```rust
pub struct BufferDecl {
    pub name: SmolStr,
    pub file: SmolStr,                         // "buffers/NNNN.bin", NNNN the four-digit derived index of section 1 rule 2
    pub element: ElementType,
    pub count: u64,                            // number of elements; bytes = count * element size
    pub sha256: SmolStr,                       // 64 lowercase hex characters
    pub bytes: u64,
}

/// Element types of buffers. The wire string is the value of `element` in `erf.json` (runtime-schema.md).
pub enum ElementType {
    U8,      // "u8",    1 byte
    U16Le,   // "u16le", 2 bytes
    I32Le,   // "i32le", 4 bytes
    U32Le,   // "u32le", 4 bytes
    I64Le,   // "i64le", 8 bytes
    F32Le,   // "f32le", 4 bytes
    F64Le,   // "f64le", 8 bytes
}

pub struct TextureDecl {
    pub name: SmolStr,
    pub file: SmolStr,                         // "textures/NNNN.png", NNNN the four-digit derived index of section 1 rule 2
    pub width: u32,
    pub height: u32,
    pub colour_space: SmolStr,                 // srgb | data | index (section 5)
    pub alpha: SmolStr,                        // "straight"
    pub sampling: SamplingDecl,
    pub sha256: SmolStr,
    pub bytes: u64,
}

pub struct SamplingDecl {
    pub min_filter: SmolStr,                   // "nearest"
    pub mag_filter: SmolStr,                   // "nearest"
    pub mipmaps: bool,                         // false
    pub wrap: SmolStr,                         // "clamp"
    pub premultiplied: bool,                   // false
}

pub struct PaletteDecl {
    pub name: SmolStr,
    pub entries: Vec<[u8; 4]>,                 // RGBA8 per index, 1..=256 entries; index 0 is the first entry
    pub transparent: Option<u8>,               // index that is transparent in Indexed textures
}
```

### 6.3 Sampling requirements (section 8 gives the full rules)

Every colour texture is `nearest`, `mipmaps: false`, `wrap: clamp`, `premultiplied: false`. These are fixed in v1; the
manifest records them so that an engine can verify its own sampler setup (AC-EXP-035.1).

## 7. Versioning and compatibility

### 7.1 Version fields

`version = { major, minor }`. ERF 1.0 is `{1, 0}`. The current writer version is ERF 1.0 and the writer rejects an
unsupported requested version with `err:export.schema_unsupported`.

### 7.2 Reader rules

| Case | Reader behaviour |
|---|---|
| `format` is not `eidovra.runtime` | reject |
| `major` greater than the reader's | reject |
| `major` equal, `minor` greater than the reader's | read; ignore unknown object fields; reject only if `required_extensions` names an unknown extension |
| `major` less than the reader's | read with the reader's rules for that major, if the reader supports it; otherwise reject |
| unknown field in a known object | ignore (fields are additive within a major) |
| missing field required by the reader's version | reject with the field path |

### 7.3 Extensions

`required_extensions` lists names of additive features that a reader must support to use the package correctly. v1
defines none. A future extension (for example, a second skinning mode) is added as a `minor` increment only if
readers may ignore it; otherwise it is a required extension name and the writer sets it.

### 7.4 Change policy

Within a major version, fields are never removed or renamed and their meanings never change. A change of meaning, a
change of a required convention, or a change of a payload encoding is a new major version, with the migration described
in an ADR. The `exporter` string names the writer and is not used for compatibility decisions.

## 8. Texture sampling and blending requirements

1. Filtering: nearest for minification and magnification. Linear filtering is forbidden for colour textures because it
   blends across slot borders.
2. Mipmaps: none. A texture is a single level.
3. Wrap: clamp to edge in both axes. Atlas extrusion (atlas-sheet.md section 3.2) makes clamping equal to the
   extruded slot edges.
4. Alpha: straight. Compositing of colour payloads is the Eidovra over operator of `engine-interop.md` section 2.6 (ADR-0763),
   applied to straight encoded values with the destination alpha term. A fixed-function factor blend
   (`src = SRC_ALPHA`, `dst = ONE_MINUS_SRC_ALPHA`, for colour and alpha) is conformant only when every destination pixel
   it writes has alpha 255; over a destination with alpha below 255 the engine must evaluate section 2.6 exactly, not the
   factor blend. Premultiplied blending (`ONE`, `ONE_MINUS_SRC_ALPHA`) must not be used with these files.
5. Format: `RGBA8` unorm (non-sRGB) for colour; `R8` for masks; `R32 uint` (`r32uint`) or the engine's equivalent exact unsigned 32-bit
   integer for the depth code of raster-maps.md section 5 (`DC = D + 2^31`, `NO_DEPTH = 0`, range up to 4294967231, which an `i32`
   cannot hold) when the engine samples depth as data; no signed 32-bit format is used for depth.
6. Filter policy for data textures: the same as colour (nearest, clamp, no mipmaps).

Decision (ADR-0753): straight alpha on disk and at runtime. Premultiplication at load is not used because it cannot
be undone exactly for low alpha values, and the Eidovra blend is defined on straight encoded values.

## 9. Native editable package (`NativePackage`)

Decision (ADR-0758): the native package holds the canonical encoding of the authored values, so another Eidovra
installation can reopen the assets without the original project.

Layout:

```
{t}.eidpkg/
  package.json                    NativePackageIndex (below)
  objects/<hex>.bin               one ObjectEnvelope per object (DATA serialization §4), name = BLAKE3 hex of the bytes
```

```rust
pub struct NativePackageIndex {
    pub schema: SmolStr,                       // "eidovra.native/1"
    pub minimum_schema: SchemaVersion,         // DATA SchemaVersion; the lowest schema the objects need
    pub objects: Vec<NativeObjectRef>,         // sorted by (kind, id)
    pub roots: Vec<Id<Asset>>,                 // the assets the profile named, in profile order
}

pub struct NativeObjectRef {
    pub kind: ObjectKind,                      // DATA: Document (3), PixelTile (18), Sprite (20), CelBuffer (22); never 4
    pub id: SmolStr,                           // Document, Sprite: canonical id text, DATA identity §2; PixelTile, CelBuffer: the content hash hex
    pub content: ContentHash,                  // DATA ContentHash of the envelope bytes
    pub file: SmolStr,                         // "objects/<content hex>.bin"
    pub bytes: u64,
}
```

Object closure (ADR-0766). A native package holds, for its roots (the assets of the `NativePackage` target):

1. the document envelope of every document that contains a root asset (`ObjectKind::Document`, kind 3, one object per
   document). Under `data-model/serialization.md` section 4.1 (ADR-0211, ADR-0216, rulings-r1 R9.2) the kind-3 body embeds
   every `Asset` of the document and holds its `sprites` by reference (`OrdMap<Id<Sprite>, ObjectRef<Sprite>>`); the
   assets, and the palettes, clips, scenes, generator instances, render bindings and overrides of the document, are inside
   the object and need no separate entry;
2. for every sprite the document holds, the sprite object (`ObjectKind::Sprite`, kind 20, `StoredSprite`), the `CelBuffer`
   objects (kind 22) its cels reference and the `PixelTile` objects (kind 18) those buffers reference, each by hash, so
   the package never leaves a sprite reference dangling;
3. the document envelopes of every other document that a package object references, transitively, by the DATA reference
   rules (`data-model/references.md`), each with its own item 2 objects;
4. no project library entry. A root or an object of the closure that references a project-level library entry (palette,
   material, brush or generator definition stored in `Project`, contracts section 3.1) is
   `err:export.package_not_self_contained` (details `root`, `reference`) at compile time. The package is never written with
   a dangling library reference.

`NativeObjectRef.kind` is therefore one of `Document` (3), `PixelTile` (18), `Sprite` (20) or `CelBuffer` (22). There is no
asset object: `ObjectKind` value 4 is reserved and never assigned (ADR-0211), a root asset is found inside its document
envelope, and a reader reads an entry of kind 4 as `err:validate.decode_failed` (DATA registry). A reference from a
document to a sprite or an asset is therefore a `NativeObjectRef` of kind 20 or an id inside a kind-3 body. The
closure is computed before the objects are encoded and is sorted by `(kind, id)` (section 9 index).

Envelope decoding (conforming reader, REQ-EXP-062). The object file is `postcard(header) || postcard(body value)` under
DATA `serialization.md` section 4: `ObjectHeader` is `magic` (four bytes `EIDO`), `kind` (varint discriminant, `Document` = 3, `PixelTile` = 18,
`Sprite` = 20 or `CelBuffer` = 22) and `schema.major`, `schema.minor` (varints). The body is decoded with the DATA section 2 and 3 rules (postcard
profile, ordered maps only). A reader must:

1. verify `BLAKE3-256(file bytes) == content` (`blake3::hash`, not derive-key mode, DATA identity section 1);
2. verify the magic, reject a kind outside `{3, 18, 20, 22}` for this index (kind 4 included), and reject a `schema` above the reader's `CURRENT_SCHEMA`
   (`err:validate.schema_too_new`, DATA);
3. decode the body under the header's schema; a decode failure is `err:validate.decode_failed` (DATA);
4. check that the decoded id text equals `NativeObjectRef.id`.

Load rules after decoding: each reference of an object to another object is either inside the package or reported as
`err:validate.reference_dangling` by DATA's validator with the details `rule` (the R-row id) and `target` (the id text)
(`data-model/errors.md` section 2; DATA
`validation.md` REQ on reference fields). A dangling reference is never silently dropped. The `NativePackageIndex`
`roots` must name assets present in the package, each inside the body of a kind-3 object of the index.

Native packages are not engine packages. They are read by a native conformance reader (`reference-consumer.md` section 5,
REQ-EXP-062), which implements exactly the envelope decoding above and is separate from the engine reference crate
`erf-reference`, whose dependency list excludes postcard and BLAKE3 (ADR-0766, REQ-EXP-037 AC-EXP-037.2).

The native package is created only from assets and documents that DATA validates. Its byte content depends only on the
values, so equal values give equal files (REQ-EXP-037).

## 10. Validation

`qry:export.validate_package` and `cmd:export.write` run the ERF validator (`ValidationReport`):

```rust
pub struct ValidationReport {
    pub issues: Vec<ValidationIssue>,          // sorted by (severity desc, path, code)
    pub files_checked: u32,
    pub bytes_checked: u64,
}

pub struct ValidationIssue {
    pub severity: DiagnosticSeverity,          // Error | Warning (ARCH)
    pub code: SmolStr,                         // snake_case, section table below
    pub path: SmolStr,                         // JSON pointer into erf.json, or the file name
    pub message: SmolStr,                      // English, at most 512 bytes
}
```

Validation runs every row below and collects every issue (ADR-0769). The report lists all `Error` issues and all
`Warning` issues; a package with any `Error` is not written. No row stops another row. Each row has one stable code.

| Code | Rule |
|---|---|
| `format` | `format` and `version` supported (section 7) |
| `required_extension` | every required extension known |
| `integrity` | `integrity.digest` is `sha256` and `integrity.required` is `true` (section 6.1) |
| `finite` | every `f64` finite and every integer field at most `2^53 - 1` (runtime-schema.md section 1) |
| `reference_range` | every index is within its array (INV-EXP-007) |
| `name_unique` | names unique within each table |
| `name_syntax` | names match section 2 |
| `file_mapping` | every `file` equals the derived name of section 1 rule 2 |
| `digest` | SHA-256 of every named file equals its declaration (INV-EXP-005) |
| `bytes` | file length equals the declared `bytes` and `count * element size` |
| `element_type` | the `element` wire string is one of the section 6.2 wire strings and the payload's type matches section 5 |
| `colour_space` | each texture's `colour_space` and `alpha` equal the section 5 value for its payload kind |
| `texture_size` | PNG dimensions equal `width` and `height`, each within `1..=8192` |
| `texture_sampling` | every `TextureDecl.sampling` equals the section 6.2 values (AC-EXP-035.1) |
| `palette_size` | each palette has `1..=256` entries and each `transparent` index is below its length |
| `sprite_palette` | an Indexed8 sprite names a palette; a non-Indexed sprite names none |
| `layer_depth_order` | the layers of one sprite are all partitioned or none is (raster-maps.md section 4.1) |
| `material_index` | every material index is in `0..=4095`, and a mesh with no texture has a material index not 0 |
| `skin_weights` | INV-EXP-003 for every skin |
| `bone_order` | INV-EXP-008 for every skeleton |
| `joint_limit` | `min <= max` for every limit; every swing limit lies in `[-pi/2, pi/2]` (rig-physics-scene.md section 4.1) |
| `unit_axis` | every hinge axis and every bone axis stored as a unit vector is unit within `1e-9` |
| `unit_quaternion` | every stored quaternion (rig rests, socket rotations, box rotations, rotation keys) has norm within `1e-9` of 1 |
| `clip_range` | keys inside `[0, duration_us]` and sorted (rig-physics-scene.md section 7) |
| `rotation_bezier` | no `BoneRotation` channel has `Bezier` interpolation (ADR-0767) |
| `event_order` | events sorted by `(time_us, name)` and inside `[0, duration_us]` |
| `collider_kind` | collider kinds are the ERF kinds of rig-physics-scene.md section 9 |
| `constraint_kind` | constraint kinds are the ERF kinds of rig-physics-scene.md section 9 |
| `constraint_rest` | a `Distance` rest value equals the distance between its anchors at rest within `1e-9` m |
| `body_mass` | a dynamic body has `mass_kg > 0`; a kinematic or static body has `mass_kg = 0` (ADR-0768) |
| `collider_shape` | a `ConvexHull` has `4..=32` vertices, its buffer holds `3 * n` finite `F64Le` values of magnitude at most 100, and its vertices are pairwise distinct and not coplanar; an `Ellipsoid` has every radius in `[0.0005, 100]` m; a `Heightfield` sits on a static body (rig-physics-scene.md section 9) |
| `attachment_bone` | an attachment with a bone sits on a sprite that has a `projection` |
| `scene_biome` | every terrain biome index is in range of `SceneDecl.biomes` (rig-physics-scene.md section 8) |
| `scene_partition` | every `SceneObjectDecl.partition` is in range of `partitions` |
| `scatter_member` | every `ScatterMemberDecl.asset` is in range of `assets`, every `member_of` value is in range of `members`, and `member_of` and `placements` hold `count` and `8 * count` elements (generated-sources.md section 3) |
| `scatter_rules` | `SceneDecl.scatters` holds at most 1,024 entries (rig-physics-scene.md section 15) |
| `scatter_count` | `ScatterDecl.count` is at most 1,048,576 and `members` holds 1 to 4,096 entries (generated-sources.md section 3) |

## 11. Requirements

### REQ-EXP-030 — Package layout and digests

- **Statement:** A runtime package is `erf.json` plus the payload files of section 1; every payload file is declared with
  its byte length and SHA-256, and no undeclared file exists.
- **Priority:** must

#### AC-EXP-030.1 — Declared files equal present files

- **Criterion:** For 300 compiled runtime packages, the set of files in the package directory equals the set of declared
  files plus `erf.json`, and every declared SHA-256 and length matches, in 100% of packages.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [compiled_runtime_packages(300)].
forward := [write_package_directory].
backward := [read_declared_files_and_sha256_lengths].
expect := [files_equal_declared_plus_erf_json == true, every_declared_sha256_and_length_match == true].
```

#### AC-EXP-030.2 — Derived file names

- **Criterion:** For 300 packages whose buffers and textures have names drawn from the full section 2 alphabet (including `#`, `.`
  and upper case), every file name equals `buffers/NNNN.bin` or `textures/NNNN.png` with the declaration index, and the set of
  names is injective, in 100% of packages.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.package_with_names_from_section_2_alphabet,
        holds(array.all(export.declared_files(P), F => export.file_name(F) == export.derived_file_name(F)))
        & all(F, export.declared_file, all(G, export.declared_file,
            holds(array.any(export.declared_files(P), Same(F)) and array.any(export.declared_files(P), Same(G)) and export.file_name(F) == export.file_name(G))
            => holds(export.declaration_index(F) == export.declaration_index(G))))).
evidence := sampled(gen.PackageWithNamesFromSection2Alphabet, 300).
```

#### AC-EXP-030.3 — Integrity flag

- **Criterion:** For 100 manifests with `integrity.required` set to `false` and 100 with `integrity.digest` other than `sha256`, the
  reader rejects them with rule `integrity` in 100% of cases; for 300 valid packages every payload is verified in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, export.manifest_integrity_not_required,
        holds(export.reader_rejects(M, "integrity") == true))
    & all(M, export.manifest_integrity_digest_not_sha256,
        holds(export.reader_rejects(M, "integrity") == true))
    & all(P, export.valid_package, holds(export.verified_payload_count(P) == export.payload_count(P))).
evidence := [sampled(gen.ManifestIntegrityNotRequired, 100), sampled(gen.ManifestIntegrityDigestNotSha256, 100), sampled(gen.ValidPackage, 300)].
```

### REQ-EXP-031 — Coordinate conversion is exact

- **Statement:** Applying the matrices of section 4.3 to positions and quaternions gives the stated results, and winding and
  depth follow the table.
- **Priority:** must

#### AC-EXP-031.1 — Conversion vectors

- **Criterion:** For 10,000 random positions and unit quaternions, applying each row's `C` and quaternion formula yields
  the same result as converting the rotation matrix `R` to `C R C^-1` and reading its quaternion, within `1e-12` absolute
  error for positions and `1e-12` for quaternion components up to overall sign.
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** `1e-12` absolute on positions and quaternion components (up to sign).

```formal
statement := all(P, export.random_position_and_unit_quaternion,
        all(R, export.conversion_row,
            holds(f64.abs(export.row_position(R, P) - export.matrix_conversion_position(R, P)) =< 1.0e-12)
            & holds(export.quaternion_distance_up_to_sign(export.row_quaternion(R, P), export.matrix_conversion_quaternion(R, P)) =< 1.0e-12))).
evidence := sampled(gen.RandomPositionAndUnitQuaternion, 10000).
```

#### AC-EXP-031.2 — Winding and depth

- **Criterion:** For 1,000 random triangles per row of the table, the winding flag equals `det(C) < 0` in 100% of rows, and
  the depth transform equals the table in 100% of samples.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, export.conversion_row, all(C, export.triangle_case,
        holds(export.winding_flag(K, triangle(C)) == (det(export.c_matrix(K)) < 0.0))
        & holds(export.depth_transform(K, triangle(C)) == export.table_depth_transform(K, triangle(C))))).
evidence := sampled_each(gen.TriangleCaseOfRow, 1000).
```

### REQ-EXP-032 — Units are declared and used

- **Statement:** Every length is metres, angles are radians, clip times are microseconds, frame durations are milliseconds,
  and `pixels_per_metre` is declared.
- **Priority:** must

#### AC-EXP-032.1 — Unit declaration

- **Criterion:** For 300 packages, `units` matches section 3 exactly and every field documented in metres or radians
  round-trips through the writer's value within the shortest round-trip representation, in 100% of fields.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [packages(300)].
forward := [write_units_declaration].
backward := [read_units].
expect := [units_match_section_3_exactly == true, every_metre_or_radian_field_round_trips == true].
```

### REQ-EXP-033 — Pivots and attachments are in source pixels

- **Statement:** Sprite pivots and 2D attachment origins are stored in pixels of the untrimmed source frame, origin top-left,
  y down, and map to metres by `1 / ppm` along the projection axes.
- **Priority:** must

#### AC-EXP-033.1 — Pivot round trip

- **Criterion:** For 500 sprites with trimmed frames, the pivot stored in `erf.json` equals the authored pivot shifted by the
  trim offset in 100% of frames.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.sprite_with_trimmed_frames,
        all(F, export.frame_of_sprite, holds(export.pivot_in_erf_json(S, F) == export.authored_pivot_shifted_by_trim_offset(S, F)))).
evidence := sampled(gen.SpriteWithTrimmedFrames, 500).
```

### REQ-EXP-034 — Payload encodings match section 5

- **Statement:** Each payload is encoded as section 5 states, and the `colour_space` field matches.
- **Priority:** must

#### AC-EXP-034.1 — Encoding match

- **Criterion:** For 300 packages, each texture's `colour_space` equals the section 5 value for its payload kind, and each
  buffer's `element` equals the section 5 type, in 100% of entries.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.package_texture_and_buffer,
        holds(array.all(export.textures(P), T => export.colour_space(T) == export.section_5_colour_space(export.payload_kind(T))))
        & holds(array.all(export.buffers(P), B => export.element(B) == export.section_5_element(B)))).
evidence := sampled(gen.PackageTextureAndBuffer, 300).
```

#### AC-EXP-034.2 — Element wire strings

- **Criterion:** For each of the seven `ElementType` variants, the written `element` string equals the wire string of section 6.2
  and the byte size of the payload equals `count * size` of that variant, in 100% of buffers of 300 packages; the skin joint
  buffers are `u8` and the skin weight buffers are `u16le`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.package,
        all(V, export.element_type_variant,
            all(B, export.buffer_of_package, holds(array.any(export.buffers(P), Same(B)) and export.element_variant(B) == V) =>
                holds(export.element_string(B) == export.section_6_2_wire_string(V) and export.payload_byte_size(B) == export.count(B) * export.element_size(V))))
        & holds(array.all(export.skin_joint_buffers(P), B => export.element_variant(B) == U8()))
        & holds(array.all(export.skin_weight_buffers(P), B => export.element_variant(B) == U16le()))).
evidence := sampled(gen.Package, 300).
```

### REQ-EXP-035 — Sampling requirements are declared and checked

- **Statement:** Every colour and data texture declares the section 8 sampling, and the conformance engine samples it with
  nearest filtering, no mipmaps, clamped edges and straight-alpha blending.
- **Priority:** must

#### AC-EXP-035.1 — Declared sampling

- **Criterion:** For 300 packages, every `TextureDecl.sampling` equals the section 6.2 values in 100% of textures.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.package_texture,
        holds(array.all(export.textures(P), T => export.sampling(T) == export.section_6_2_sampling()))).
evidence := sampled(gen.PackageTexture, 300).
```

#### AC-EXP-035.2 — Engine sampling

- **Criterion:** For the 30 golden packages, the reference engine's rendered output (`reference-consumer.md`) equals the
  expected composite of the frames with a maximum per-channel difference of 0 in 100% of pixels.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [golden_packages(30), frames_expected_composite].
reference := expected_composite_of_frames.
tolerance := exact.
expect := [rendered_output_equals_expected_composite == true, max_per_channel_difference == 0].
```

#### AC-EXP-035.3 — Over operator on a semi-transparent destination

- **Criterion:** For 10,000 random pairs of straight encoded pixels with alpha in `1..=254` in both source and destination, the engine
  composite of section 2.6 of `engine-interop.md` equals the reference `over` of that section in 100% of pixels, with zero
  difference per channel. The worked vector of `engine-interop.md` section 2.6 (source `(255, 0, 0, 128)` over destination
  `(0, 0, 255, 128)` gives `(170, 0, 85, 192)`) is part of every run.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.straight_pixel_pair_alpha_1_to_254,
        holds(export.engine_over(export.source(P), export.destination(P)) == export.reference_over(export.source(P), export.destination(P))))
    & holds(export.engine_over(export.over_vector_source(), export.over_vector_destination()) == rgba(170, 0, 85, 192)).
evidence := [sampled(gen.StraightPixelPair(1, 254), 10000), concrete].
```

### REQ-EXP-036 — Versioning and compatibility

- **Statement:** Readers follow section 7.2 for every combination of versions and unknown fields. The writer produces only ERF 1.0 and refuses another requested version with `err:export.schema_unsupported`; it maps clip channel targets and event payloads by `rig-physics-scene.md` sections 7.1 and 7.2.2.
- **Priority:** must

#### AC-EXP-036.1 — Reader rules

- **Criterion:** For 200 generated manifests (versions 0.9, 1.0, 1.1, 2.0; unknown fields present or absent; required extensions
  known or unknown), the reader's accept or reject decision equals the section 7.2 table in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, export.generated_manifest,
        holds(export.reader_accept_or_reject(M) == export.section_7_2_table_decision(M))).
evidence := sampled(gen.GeneratedManifest, 200).
```

#### AC-EXP-036.2 — Unsupported requested version

- **Criterion:** For 200 profiles whose `ErfOptions.format_version` is drawn from `{0.9, 1.0, 1.1, 2.0}`, `cmd:export.compile`
  returns `err:export.schema_unsupported` with details `requested` (the value) and `supported` (`1.0`) for every value other
  than `{1, 0}` in 100% of cases, requests no job for them, and compiles the `{1, 0}` profiles.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.profile_with_requested_version,
        (holds(export.requested_version(P) \== 1.0) => holds(cmd:export.compile(P) == Err("export.schema_unsupported") and export.error_details(P) == [requested(P), supported(1.0)] and (\+ export.job_requested(P))))
        & (holds(export.requested_version(P) == 1.0) => holds(export.compiles(P)))).
evidence := sampled(gen.ProfileWithRequestedVersion, 200).
```

#### AC-EXP-036.3 — Channel targets and event payloads

- **Criterion:** For clips that use every `ChannelTarget` variant of `animation/model.md` and every `EventPayload` variant
  (`None`, `Int` including negative values and zero, `Text`), the compiled `ClipDecl` holds exactly the channels the
  `rig-physics-scene.md` section 7.2.2 table maps (`BoneTransform`, `SpriteFrame`), reports one `channel_dropped` warning per
  other channel with the clip `source_id` in `keys`, and writes `EventDecl.payload` as the text of the payload defined in `rig-physics-scene.md` section 7.1, in 100%
  of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.clip_with_every_channel_target_and_event_payload,
        holds(export.compiled_channels(C) == export.channels_mapped_section_7_2_2(C))
        & holds(export.channel_dropped_warning_count(C) == export.other_channel_count(C))
        & holds(array.all(export.channel_dropped_warnings(C), W => export.warning_keys(W) == [export.clip_source_id(C)]))
        & holds(array.all(export.events(C), E => export.event_payload_text(E) == export.section_7_1_payload_text(export.event_payload(E))))).
evidence := universal.
```

### REQ-EXP-037 — Native packages round trip

- **Statement:** A native package's objects decode to the values they were encoded from, and equal values give equal files.
- **Priority:** must

#### AC-EXP-037.1 — Native round trip

- **Criterion:** For 300 asset sets, decoding each object of the native package yields a value equal to the encoded value in
  100% of objects, and two packages of equal values are byte-identical in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [asset_sets(300)].
forward := [encode_native_package].
backward := [decode_each_object].
expect := [decoded_object_equals_encoded == true, equal_values_byte_identical == true].
```

#### AC-EXP-037.2 — Native closure

- **Criterion:** For 300 generated asset sets with cross-document references, the native package contains exactly the document
  envelopes of section 9 (roots' documents plus the transitive reference closure) together with the sprite, cel buffer and
  pixel tile objects they reference, with no object of kind 4, in 100% of cases; a package that holds a document with one
  sprite decodes back to a document value whose `sprites` entry resolves to the sprite object and to its cel pixels
  (round trip with a sprite), and a set that references a
  project library entry returns `err:export.package_not_self_contained` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.asset_set_with_cross_references,
        holds(export.package_document_envelopes(S) == export.roots_documents_and_transitive_reference_closure(S)
              and export.package_sprite_cel_and_tile_objects(S) == export.objects_referenced_by_documents(S)
              and export.object_count_of_kind(S, 4) == 0))
    & all(D, export.document_with_one_sprite,
        holds(export.sprites_entry_resolves_to_sprite_object(export.decode(export.package(D))) and export.sprites_entry_resolves_to_cel_pixels(export.decode(export.package(D)))))
    & all(S, export.asset_set_referencing_project_library_entry,
        holds(cmd:export.compile(S) == Err("export.package_not_self_contained"))).
evidence := [sampled(gen.AssetSetWithCrossReferences, 300), universal, sampled(gen.AssetSetReferencingProjectLibraryEntry, 300)].
```

## 12. Invariants

### INV-EXP-005 — Digests match payloads

- **Statement:** For every ERF package, every declared SHA-256 equals the digest of the file bytes and every declared length
  equals the file length.
- **Verification:** property

```formal
statement := all(P, export.erf_package,
        all(F, export.declared_file_of(P), holds(export.declared_sha256(F) == export.digest_of_file_bytes(F) and export.declared_length(F) == export.file_length(F)))).
evidence := universal.
```

### INV-EXP-007 — References are in range

- **Statement:** Every index in an ERF manifest is less than the length of the array it names.
- **Verification:** property

```formal
statement := all(M, export.erf_manifest,
        all(I, export.index_in_manifest(M), holds(export.index_value(I) < export.length_of_named_array(M, I)))).
evidence := universal.
```

## 13. Testing requirements

### TEST-EXP-030 — Package and digest suite

- **Verifies:** AC-EXP-030.1, AC-EXP-030.2, AC-EXP-030.3, INV-EXP-005, AC-EXP-034.1, AC-EXP-034.2
- **Method:** the package corpus of 300 generated packages; digests recomputed independently.

### TEST-EXP-031 — Convention suite

- **Verifies:** AC-EXP-031.1, AC-EXP-031.2, AC-EXP-032.1, AC-EXP-033.1
- **Method:** numerical comparison against high-precision reference rotation matrices; unit and pivot round trips.

### TEST-EXP-032 — Sampling and reader suite

- **Verifies:** AC-EXP-035.1, AC-EXP-035.2, AC-EXP-035.3, AC-EXP-036.1, AC-EXP-036.2, AC-EXP-036.3, INV-EXP-007
- **Method:** the reference consumer over the golden packages and the manifest variants of section 7.

### TEST-EXP-033 — Native package suite

- **Verifies:** AC-EXP-037.1, AC-EXP-037.2
- **Method:** encode, decode and re-encode of generated asset sets; closure checks over generated document graphs.

### TEST-EXP-034 — Validator suite

- **Verifies:** AC-EXP-030.1, INV-EXP-005, INV-EXP-007
- **Method:** one corrupted package per validation row of section 10 (every row of the table has one fixture, including
  `file_mapping`, `integrity`, `rotation_bezier`, `constraint_rest`, `body_mass` and `collider_shape`); each must yield exactly that row's code
  and no other `Error` code.

## 14. Platform and security notes

- Endianness: buffers are little-endian on every platform; loaders on big-endian hosts must byte-swap.
- Paths in `erf.json` are relative and follow `PackagePath` rules (compile-pipeline.md section 4). Loaders reject absolute
  paths and `..` segments before opening any file.
- Loaders bound memory from declarations: a buffer's declared `bytes` is checked against the file length and a limit
  (section 15 of `rig-physics-scene.md`) before allocation.
- The manifest is untrusted input. Its JSON form follows the strict rules of DATA §6 (no duplicate keys, no non-finite
  numbers).

## 15. Acceptance criteria summary

Every REQ of this file has ACs in section 11. Exact ACs are checked by equality. The approximate AC (AC-EXP-031.1) has
the tolerance stated in its own definition.

## 16. References

- glTF 2.0 Specification, Khronos Group: https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html (the convention of
  scalar-last quaternions and the skinning concepts used in `rig-physics-scene.md`; the fetched copy was truncated, so only
  the concepts named there are relied on).
- JSON Schema, draft 2020-12 (core and validation): https://json-schema.org/specification
- FIPS 180-4 (SHA-256).
- BLAKE3 specification: https://github.com/BLAKE3-team/BLAKE3-specs
- `rendering/projection.md` §2, `rendering/pipeline.md` §6, `contracts.md` §7, §10, §11 (in this repository).
