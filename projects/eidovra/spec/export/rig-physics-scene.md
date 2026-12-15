# Engine metadata: sprites, skeletons, joints and IK, attachments, skinning, deformable geometry, clips, physics, scenes

Owner: EXP. Identifiers: REQ-EXP-040..048, INV-EXP-003, INV-EXP-008, TEST-EXP-040..043.
Decisions: ADR-0777 (per-constraint refusal order; Ball and ConeTwist), ADR-0770 (physics export v1; supersedes ADR-0759), ADR-0772 (convex hull, ellipsoid and trigger encodings; revises
the collider part of ADR-0770 and ADR-0771), ADR-0764 (material colour table), ADR-0765 (skin weight representation,
supersedes the export part of ADR-0558), ADR-0767 (clip Bezier, sprite clips, events), ADR-0768 (joint limits, IK, constraints,
mass), ADR-0769 (optional keys, element types). Encodings of ERF core: `runtime-format.md`. Schema: `runtime-schema.md`.
Consumes: RIG (`Skeleton`, `Bone`, `BoneId`, `JointLimit`, `Pose`, `SkinWeights`, `IkChain`, `IkTarget`, `PoleTarget`,
`Socket`, `ContactPoint`), PHY (`PhysicsBody`, `Collider`, `Constraint`, `PhysicalMaterial`, `SimRecording`), ANI (`Clip`,
`Channel`, `ChannelTarget`, `Keyframe`, `AnimCurve`, `AnimEvent`, `TimeUs`), ENV (`Scene`, `SceneObject`, `Terrain`,
`LayerPartition`), GEO (`Mesh3`, `Transform`, `Aabb3`, `SurfaceParam`), PXL (sprite frames, layers, tags, slices), REN
(`Projection`, `RenderOutput`), ART (`pixels_per_metre`, materials).

Every element here is a value copied from its owner. EXP does not compute rig, physics or animation results; it
only encodes them. Where an owner's type lacks a value that an engine needs, `_interfaces.md` lists it.

## 1. Conventions used here

- Positions in metres, object or bone-local as stated; rotations as unit quaternions `[x, y, z, w]`; angles in radians.
- Optional fields follow one serialisation rule (ADR-0769): a `None` value is an absent key, never `null`. The only `null`
  in the schema is an element of an array of `Option` values, `layer_record.textures`.

### type:TransformDecl

- **Owner:** EXP

```rust
/// Rigid-plus-scale transform in the frame named by the field that holds it. TRS order: scale, then rotation, then translation
/// (GEO `Transform`). Scale is stored as given and may be negative (GEO).
pub struct TransformDecl {
    pub translation: [f64; 3],               // metres
    pub rotation: [f64; 4],                  // unit quaternion [x, y, z, w]
    pub scale: [f64; 3],                     // dimensionless, finite (GEO bounds apply)
}
```
- Indices are zero-based indices into the manifest arrays (`runtime-format.md` section 2).
- All stored values are finite (`err:export.value_not_finite`).

## 2. Sprites

Sprites are 2D frame animations of projected canvases. They can be drawn directly, or articulated through
meshes (section 5).

```rust
pub struct SpriteDecl {
    pub name: SmolStr,
    pub source_id: SmolStr,                  // PXL sprite id, traceability only
    pub canvas: [u32; 2],                    // canvas width and height, pixels
    pub format: SpriteFormat,
    pub palette: Option<u32>,                // index into ErfManifest.palettes; required for Indexed
    pub projection: Option<ProjectionDecl>,  // absent for sprites that are not bound to an asset view
    pub pivot_px: [f64; 2],                  // default pivot in untrimmed frame pixels, origin top-left, y down
    pub frames: Vec<FrameDecl>,              // frame index order
    pub tags: Vec<TagDecl>,
    pub layers: Vec<LayerRecordDecl>,        // z-order, bottom first
    pub attachments: Vec<AttachmentPxDecl>,
    pub slices: Vec<SliceDecl>,
}

pub enum SpriteFormat { Rgba8, GrayAlpha8, Indexed8 }

pub struct ProjectionDecl {
    pub family: SmolStr,                     // "front" | "axonometric" (REN ProjectionFamily)
    pub ground_x: [f64; 2],                  // (ax, ay)
    pub ground_z: [f64; 2],                  // (bx, by)
    pub vertical: f64,                       // vy
    pub pixels_per_metre: f64,               // ppm, > 0
}

pub struct FrameDecl {
    pub index: u32,
    pub duration_ms: u32,                    // PXL frame duration
    pub texture: Option<u32>,                // composite texture; None when the frame has no visible pixels
    pub rect: [u32; 4],                      // [x, y, w, h] of the content inside the texture
    pub trim_offset: [u32; 2],               // content origin inside the untrimmed source frame
    pub source_size: [u32; 2],               // untrimmed frame size
    pub depth: Option<u32>,                  // buffer index: depth (raster-maps.md section 5)
    pub normal: Option<u32>,                 // texture index: normal map (raster-maps.md section 6)
    pub material: Option<u32>,               // buffer index: material indices (raster-maps.md section 7)
    pub mask: Option<u32>,                   // buffer index: collision mask (raster-maps.md section 8)
}

pub struct TagDecl {
    pub name: SmolStr,
    pub from: u32,
    pub to: u32,
    pub direction: PlayDirection,
    pub repeat: u32,                         // PXL tag repeat count; 0 = unbounded in playback (engine-interop.md section 2.4)
}
pub enum PlayDirection { Forward, Reverse, PingPong, PingPongReverse }   // cycles of engine-interop.md section 2.4

pub struct LayerRecordDecl {
    pub name: SmolStr,
    pub z_order: u32,
    pub visible: bool,
    pub opacity: u8,                         // 0..=255
    pub blend: SmolStr,                      // RAS BlendMode name
    pub depth_order: Option<i32>,            // index of the ENV DepthBand named like the layer (raster-maps.md section 4.1; engine-interop.md section 3)
    pub textures: Vec<Option<u32>>,          // per frame: texture index of the layer's cel, None when empty
}

pub struct AttachmentPxDecl {
    pub name: SmolStr,
    pub origin_px: [f64; 2],                 // untrimmed frame pixels, origin top-left, y down
    pub bone: Option<u32>,                   // bone the attachment follows; placed by engine-interop.md section 2.7
}

pub struct SliceDecl {
    pub name: SmolStr,
    pub keys: Vec<SliceKeyDecl>,
}
pub struct SliceKeyDecl { pub frame: u32, pub bounds: [u32; 4], pub pivot_px: Option<[f64; 2]> }
```

Rules:

1. `FrameDecl.rect` lies inside the texture (INV-EXP-006 of atlas placement); `trim_offset + rect size <= source_size`.
2. `pivot_px` and attachment origins are in untrimmed source-frame pixels. The engine adds `trim_offset` only when it
   places a trimmed content rectangle (engine-interop.md section 2).
3. `tags` are the PXL frame tags; `from <= to < frames.len()`.
4. The pixel-to-metre mapping of a sprite is `1 / pixels_per_metre` along the projection axes (`runtime-format.md` section 3).

## 3. Assets

```rust
pub struct AssetDecl {
    pub name: SmolStr,
    pub source_id: SmolStr,                  // DATA asset id, traceability only
    pub skeleton: Option<SkeletonDecl>,      // section 4
    pub skins: Vec<SkinDecl>,                // section 5
    pub meshes: Vec<MeshDecl>,               // section 6
    pub sockets: Vec<SocketDecl>,            // section 4.3
    pub ik: Vec<IkChainDecl>,                // section 4.4
    pub physics: Option<PhysicsDecl>,        // section 9; present when PhysicsExportMode is Primitives
    pub sprites: Vec<u32>,                   // indices into ErfManifest.sprites bound to this asset
    pub materials: Vec<MaterialRefDecl>,     // ART material names used by the asset's parts
}

pub struct MaterialRefDecl {
    pub index: u16,                          // EXP-assigned material index used by MeshDecl.material; 1..=4095 (0 is "none")
    pub name: SmolStr,                       // ART Material::name (materials-patterns.md, type:Material)
    pub colour: [u8; 4],                     // ART flat_colour(m, art) as RGBA8, straight alpha, sRGB-encoded (ADR-0764, ADR-0427)
}
```

`MaterialRefDecl` is an export row, not an ART type. It is derived from ART's `MaterialRef` (`type:MaterialRef`, the payload of
`Component::MaterialRef`, `rendering/art-direction/materials-patterns.md`) and from the referenced `Material`:

- `index` is assigned by EXP per asset. The distinct `MaterialRef.material` ids that the asset's parts use are sorted by their raw
  `Id<Material>` value in ascending order and numbered from 1 in that order. More than 4095 distinct materials on one asset is
  `err:export.resource_limit`.
- `name` is `Material::name`; `colour` is `flat_colour(m, art)` of `Material` `m` under the project's `ArtDirection` (ART
  `type:Material`, AC-ART-032.2, ADR-0427).
- A `MaterialRef` whose material does not exist is `err:export.material_unresolved` (compile-pipeline.md section 4.1).

`AssetDecl.materials` lists every material index used by the asset's meshes, sorted by `index`. Each index appears once.
The `colour` value is the ART material's flat colour as ART defines it (`_interfaces.md`, Consumes ART). An unresolved
name is `err:export.material_unresolved` at compile (compile-pipeline.md section 4).

## 4. Skeleton metadata

### 4.1 Bones

```rust
pub struct SkeletonDecl {
    pub bones: Vec<BoneDecl>,                // ordered; parents precede children (INV-EXP-008)
    pub bind: u32,                           // index into ErfManifest.buffers of the inverse bind matrices (4.2)
}

pub struct BoneDecl {
    pub name: SmolStr,                       // semantic key (GRM) or RIG BoneId name; unique within the asset
    pub parent: Option<u32>,                 // index of the parent bone; None for a root
    pub rest: TransformDecl,                 // rest transform, parent-local (GEO Transform)
    pub length_m: f64,                       // bone length, > 0; RIG bone length
    pub limit: JointLimitDecl,               // section 4.3
    pub role: Option<SmolStr>,               // GRM role name, metadata only
}

pub struct JointLimitDecl {
    pub flex: [f64; 2],                      // radians, about bone-local Z; min <= max
    pub swing: [f64; 2],                     // radians, about bone-local Y; min <= max and both in [-pi/2, pi/2]
    pub twist: [f64; 2],                     // radians, about bone-local X; min <= max
}
```

Swing limits are restricted to `[-pi/2, pi/2]` because the decomposition of engine-interop.md section 5.3 reaches only that
range (validation rule `joint_limit`, `err:export.skeleton_invalid`).

Bone-local axes are those of contracts §7.2: `+X` from head to tail, `+Y` the up vector at rest, `+Z = X × Y`. The
bone's head is its parent's frame origin after `rest`; the tail is `head + length_m * X`.

Limits are in radians, as RIG states them (`rigging/data-structures.md` section 3.2, R6.8). The exporter copies each finite
radian value unchanged; GRM converts its degree tables to radians before RIG (fauna `03` section 8). A value that is not finite
is `err:export.value_not_finite`. A range with `min > max` is `err:export.skeleton_invalid` (rule `joint_limit`).

### 4.2 Bind pose and inverse bind matrices

The bind pose is the one RIG stores (`Skeleton::bind_pose`, `rigging/skinning.md` sections 2 and 7; ADR-0554). It need not equal
the rest pose: a rest change on a skinned skeleton keeps the stored bind world transforms. Let `B_j` be the bind world transform
of bone `j` (product of the bind local transforms from the root to `j`, metres), The exported inverse bind of bone `j` is

```
IB_j = inverse(B_j)                                            (4 x 4 affine, column-major, f64)
```

`inverse` is the general 4 x 4 affine inverse by the adjugate formula divided by the determinant. For a rigid `B_j` it equals
the rigid inverse `(R, t) -> (R^T, -R^T t)` of `rigging/skinning.md` section 2, so skinning agrees with RIG's palette.

Only bones of a skin's joint list are needed, but the buffer holds one matrix per bone in bone order, `16 * bone_count` f64
values, so `SkinDecl.inverse_bind` and `SkeletonDecl.bind` index the same data. A bind transform whose scale makes the
affine part singular is `err:export.skeleton_invalid` (rule `singular_bind`). An engine computes skinning with these
matrices (engine-interop.md section 4).

### 4.3 Sockets

```rust
pub struct SocketDecl {
    pub name: SmolStr,
    pub bone: u32,                           // bone index (RIG Socket owner)
    pub local: TransformDecl,                // bone-local transform of the socket, metres
}
```

A socket names an attachment point; it carries no weights and no collision (fauna `03` §5). Socket names are unique
within the asset.

### 4.4 IK chains and targets

```rust
pub struct IkChainDecl {
    pub name: SmolStr,
    pub links: Vec<u32>,                     // bone indices, root first; contiguous parent chain; 2..=8 entries
    pub target: IkTargetDecl,
    pub pole: Option<PoleDecl>,              // the effective RIG pole (rigging/ik.md section 3); any chain of 2..=8 links may carry one
    pub contact: Option<ContactDecl>,        // present for foot chains (ground contact)
}

pub struct IkTargetDecl { pub name: SmolStr, pub position_m: [f64; 3] }   // asset space, rest position
pub struct PoleDecl { pub position_m: [f64; 3] }
pub struct ContactDecl { pub normal: [f64; 3], pub radius_m: f64 }        // unit normal, radius > 0
```

Validation: `links` contiguous (each link's parent is the previous link), `2 <= len <= 8`, every bone index valid,
the target and pole at rest positions that are finite. The targets are the rest positions RIG and GRM state; they are
not animated values, and `ChannelTargetDecl` has no IK target (section 7.2). Animated IK, such as foot planting over a walk
cycle, is exported as baked bone channels only: the bake is performed by RIG and ANI before export, and the export records
no IK motion of its own (ADR-0768, AC-EXP-041.3).

## 5. Skinning

```rust
pub struct SkinDecl {
    pub name: SmolStr,
    pub joints: Vec<u32>,                    // bone indices, in joint-slot order
    pub inverse_bind: u32,                   // = SkeletonDecl.bind; repeated for locality
}
```

Skin weights are stored per mesh vertex (section 6): four joint slots and four weights per vertex, as integers (ADR-0765).
Rules (INV-EXP-003):

1. Each vertex has between 1 and 4 non-zero influences. Unused slots have weight `0` and joint slot `0`.
2. Influences are sorted by weight descending, then by bone id ascending (the bone that the joint slot names, `SkinDecl.joints[slot]`).
   The stored order is the sort order. This is the tie rule of rulings R6.8.
3. The four stored weights are `u16` integers and sum to exactly `65535`.
4. Every joint slot is an index into `SkinDecl.joints` (so at most 256 slots, a `u8` value), and every joint is a valid bone index.

Source and quantisation. The source weights are the RIG `SkinWeights` (or GRM's skin, `synthesis/grammars/fauna/03-articulation.md`
section 9, item 4). Subdivided vertices reach the exporter already reduced: `geometry/subdivision.md` applies R6.8 (keep the
four largest weights, ties to the smaller bone id, then renormalise), so the exporter receives at most four non-zero influences
for them. A vertex with more than four non-zero influences in the source is `err:export.skin_invalid` (rule `influence_count`,
details `vertex`); the exporter never truncates and does not apply the R6.8 reduction itself. The source weights of a vertex are first normalised in f64 to
sum 1 by division (`w'_i = w_i / sum`). Quantisation is largest remainder: `q_i = floor(w'_i * 65535)`, the remainder
`r = 65535 - sum q_i` (between 0 and 3 for four entries) is added as `+1` to the `r` entries with the largest fractional parts
`w'_i * 65535 - q_i`, ties to the smaller bone id. Entries with weight `0` never receive a unit. The result sums to 65535 exactly.

## 6. Meshes and deformable geometry

```rust
pub struct MeshDecl {
    pub name: SmolStr,
    pub part: SmolStr,                       // GRM part name or RIG part name
    pub skin: Option<u32>,                   // index into AssetDecl.skins; None for rigid meshes
    pub attached_bone: Option<u32>,          // rigid mesh follows this bone when skin is None
    pub vertex_count: u32,
    pub triangle_count: u32,
    pub positions: u32,                      // buffer index: F64Le, 3 per vertex, asset space at rest (metres)
    pub indices: u32,                        // buffer index: U32Le, 3 per triangle, counter-clockwise from outside
    pub uv: Option<u32>,                     // buffer index: F32Le, 2 per vertex, surface (u, v) in [0, 1]
    pub joints: Option<u32>,                 // buffer index: U8, 4 per vertex, joint slot indices (0..=255)
    pub weights: Option<u32>,                // buffer index: U16Le, 4 per vertex, integers summing to 65535 (section 5)
    pub surface: Option<SurfaceDecl>,        // GEO SurfaceParam
    pub texture: Option<u32>,                // texture index of the part's pixels, when the mesh is textured
    pub material: u16,                       // index into AssetDecl.materials; 0 = none (allowed only with a texture)
}

pub struct SurfaceDecl { pub kind: SmolStr, pub extent_m: [f64; 2], pub periodic_u: bool }
```

Mesh export rules:

1. GEO `Mesh3` is indexed by vertex with `parts` per triangle and optional `corner_uv` per corner. When `corner_uv` is
   present, the exporter expands the mesh to one vertex per distinct tuple `(position, uv, joint slots, weights)` of
   each triangle corner, in first-occurrence order over triangles and corners, so the uv of each corner is exact in the
   result. Otherwise vertices are kept.
2. Triangles are counter-clockwise seen from outside (GEO). The winding is preserved in `indices`; engines with the
   opposite convention reverse it when they convert (`runtime-format.md` section 4.3).
3. `triangle_count` counts only triangles whose `parts` value names this mesh's part.
4. Deformation from a physics recording (PHY `SimRecording`) is a `DeformTrack` clip channel (section 7.3), not a
   separate mesh.
5. The texture of a textured mesh is the part's surface image (Contract issue 7 of `_interfaces.md`). `MeshDecl.material` is
   `0` only for textured meshes (validation rule `material_index`); an untextured mesh names a material in `AssetDecl.materials`.

### 6.1 Attachment to bones

A rigid mesh with `attached_bone` is drawn with its positions in the bone's frame; the engine applies the bone's world
transform. A skinned mesh ignores `attached_bone`.

## 7. Clips

### 7.1 Clip

```rust
pub struct ClipDecl {
    pub name: SmolStr,
    pub source_id: SmolStr,                  // ANI clip id, traceability only
    pub duration_us: i64,                    // > 0
    pub loop_mode: LoopMode,
    pub channels: Vec<ChannelDecl>,
    pub events: Vec<EventDecl>,
    pub asset: Option<u32>,                  // asset the clip animates; None for sprite-only clips
}

pub enum LoopMode { Once, Loop, PingPong }

pub struct EventDecl { pub time_us: i64, pub name: SmolStr, pub payload: SmolStr }
```

Events are sorted by `(time_us, name)`. `time_us` lies in `[0, duration_us]`. `EventDecl.payload` is the text of the ANI
`EventPayload` (`animation/model.md`, `type:AnimEvent`): `EventPayload::None` gives the empty string, `EventPayload::Text(t)` gives `t`
unchanged, and `EventPayload::Int(n)` gives the base-10 text of `n` with no leading zeros, no plus sign and a minus sign only when
negative (`0` for zero). The mapping is total and never refuses, and the three payload kinds are not distinguishable in the file; a
consumer that needs the integer parses the text (AC-EXP-036.3).

### 7.2 Channels

```rust
pub struct ChannelDecl {
    pub target: ChannelTargetDecl,
    pub interpolation: Interpolation,
    pub times: u32,                          // buffer index: I64Le, key times in microseconds, strictly increasing
    pub values: u32,                         // buffer index: F64Le; 3 per key (translation, scale), 4 per key (rotation), 1 (SpriteFrame)
    pub tangents: Option<u32>,               // buffer index: F64Le; 2 values per key of the same dimension, Bezier channels only
}

pub enum ChannelTargetDecl {
    BoneTranslation { bone: u32 },
    BoneRotation { bone: u32 },
    BoneScale { bone: u32 },
    SpriteFrame { sprite: u32 },             // sprite-driven clip of sprite `sprite` (section 7.4)
    DeformTrack { mesh: u32 },               // vertex positions from a physics recording (section 7.3)
}

pub enum Interpolation { Step, Linear, Bezier }
```

Keys: `times` strictly increasing, first key at `0` or later, last key at `<= duration_us`. A channel with one key is
constant. The number of keys of a channel is at most 65,536.

Bezier (ADR-0767). A `Bezier` channel is allowed only for `BoneTranslation` and `BoneScale`; `DeformTrack` and `SpriteFrame`
channels are `Step`. A `BoneRotation` channel with `Bezier` is `err:export.clip_invalid` (reason `rotation_bezier`), because rotation keys are
quaternions and the ANI rule of `animation/curves.md` forbids Bezier on quaternions. `tangents` are the cubic Hermite tangents in
value units per second. They are derived from the ANI handles of each segment `k` (`P0 = key k`, `P1 = out handle of key k`,
`P2 = in handle of key k+1`, `P3 = key k+1`, each handle a `(time_us, value)` pair of `animation/curves.md` section 2):

- the segment is exportable only if `3 * (P1.time_us - P0.time_us) = h` and `3 * (P3.time_us - P2.time_us) = h`, where
  `h = P3.time_us - P0.time_us`, so that the time parameter is linear and no time solve is needed; otherwise
  `err:export.clip_invalid` (reason `bezier_handles`);
- the tangent at `k` is `m_k = 3 * (P1.value - P0.value) * 1e6 / h` and at `k+1` is `m_{k+1} = 3 * (P3.value - P2.value) * 1e6 / h`.

Under these conditions the Hermite form of `engine-interop.md` section 6.3 equals the ANI cubic exactly.

### 7.2.2 Mapping of ANI channel targets

`animation/model.md` `type:ChannelTarget` has eight variants. The exporter maps them as follows, for every channel of every clip of
the profile's sources, and the rule is exhaustive: no variant is left to implementation choice (REQ-EXP-036, AC-EXP-036.3).

| ANI `ChannelTarget` | ERF `ChannelTargetDecl` or outcome |
|---|---|
| `BoneTransform { bone, part }` | `BoneTranslation`, `BoneRotation` or `BoneScale` by `part`; `bone` is the index of that bone in the asset's `BoneDecl` list |
| `SpriteFrame { sprite }` | `SpriteFrame { sprite }` (section 7.4) |
| `NodeTransform`, `ComponentParameter`, `SpriteLayerProperty`, `MaterialParameter`, `GeneratorParameter`, `IkTarget` | no ERF encoding in v1: the channel is dropped from the `ClipDecl` and the warning `channel_dropped` is reported (`compile-pipeline.md` section 4, `ExportDiagnostic`); no error is raised and the clip's other channels, events and duration are unchanged |

`DeformTrack` has no ANI source; it comes from a PHY recording (section 7.3). A channel whose target names a bone or sprite that is
absent from the exported asset is `err:export.clip_invalid` (reason `target_missing`).

### 7.2.1 Sprite-driven clips

Sprite clips are one `ClipDecl` per tag (section 7.4), with `asset = None` and one channel of target `SpriteFrame { sprite }`.

### 7.3 Deformation tracks

`DeformTrack` channels carry vertex positions from a recorded simulation. The track's vertices are the exported vertices of
the mesh `mesh` after corner expansion (section 6 rule 1): the exporter copies each exported vertex's position from its source
vertex in the recording, so `values` holds `3 * MeshDecl.vertex_count` f64 per key in asset space, in exported vertex order
(validation rule `clip_range` checks the length). Keys are the recording's step times converted to microseconds:
`t_us = round_half_even(step * 1e6 / step_rate)`, computed in f64 with one multiplication and one division, rounded as
contracts section 10 item 7 states. Keys must be strictly increasing after rounding; if two steps round to the same key the
export fails with `err:export.clip_invalid` (reason `deform_keys_collide`). Interpolation is `Step` (PHY recordings are sampled,
not interpolated). The size of a track is `8 * 3 * vertex_count * key_count` bytes and is limited by section 15.

### 7.4 Sprite-driven clips

A sprite-driven clip is produced per tag (ADR-0767). Its cycle is the frame sequence of the tag's `direction` for one cycle
(engine-interop.md section 2.4 table; a `PingPong` cycle has `2n - 2` frames). For each frame `f` of the cycle with
`duration_ms > 0`, one key is written: its time is the sum of the durations of the earlier frames of the cycle, in microseconds
(`duration_ms * 1000`). Frames with `duration_ms = 0` have no key; they occupy no time (engine-interop.md section 2.4). Values are
the frame indices of the sprite (F64Le, integer values), Interpolation is `Step`, and channel target `SpriteFrame { sprite }`.

- `cycle_us` is the sum of the durations of the cycle's frames times 1000. If `cycle_us = 0` (every frame of the cycle has duration 0),
  the clip has one key at time 0 for the first frame of the cycle and `cycle_us` is replaced by 1.
- `repeat = 0` (unbounded): `loop_mode = Loop`, `duration_us = cycle_us`, the keys of one cycle.
- `repeat = k > 0`: `loop_mode = Once`, `duration_us = k * cycle_us`, the keys of the cycle written `k` times at offsets `j * cycle_us`,
  `j = 0 .. k-1`. `Once` holds the last key, which is the last frame of the last cycle.
- The end behaviour of a sprite clip is that of its `LoopMode`: `Once` holds the last frame, `Loop` wraps to the first key, and
  `PingPong` is not produced by tags (a `PingPong` tag is the `PingPong` cycle, whose wrap is in the cycle itself). A sprite clip
  therefore plays identically to its tag in engine-interop.md section 2.4.
- `ClipDecl.duration_us` of a sprite clip is the value above, never a derived sum over several tags.

PXL frame durations are the only source of timing for these clips (ANI converts them to `TimeUs`).

### 7.5 Sampling

Sampling rules are in `engine-interop.md` section 6; they are part of the format because the conformance suite checks
them.

## 8. Scenes

```rust
pub struct SceneDecl {
    pub name: SmolStr,
    pub source_id: SmolStr,                  // ENV scene id, traceability only
    pub partitions: Vec<PartitionDecl>,      // one per ENV DepthBand of LayerPartition.bands, in band order
    pub objects: Vec<SceneObjectDecl>,       // scene object order (ENV)
    pub terrain: Option<TerrainDecl>,
    pub biomes: Vec<BiomeDecl>,              // the ENV biome table of the scene, by index (section 8)
    pub scatters: Vec<ScatterDecl>,          // the scene's scatter rules as placement sets (generated-sources.md section 3)
}

pub struct PartitionDecl { pub name: SmolStr, pub depth_order: i32 }   // name = DepthBand.name; depth_order = the band's index in LayerPartition.bands (0 = farthest, drawn first)

pub struct BiomeDecl {
    pub index: u16,                          // position in SceneDecl.biomes; equal to the value stored in TerrainDecl.biomes
    pub name: SmolStr,                       // ENV Biome name
}

pub struct SceneObjectDecl {
    pub name: SmolStr,
    pub asset: u32,                          // index into ErfManifest.assets
    pub clip: Option<u32>,                   // default clip index for the object, if any
    pub transform: TransformDecl,            // world transform of the object origin, metres (GEO Transform)
    pub partition: Option<u32>,              // index into partitions; the only partition membership (rule of section 8)
    pub bounds_m: [f64; 6],                  // world AABB min xyz, max xyz, metres
}

pub struct TerrainDecl {
    pub cols: u32,                           // >= 2
    pub rows: u32,                           // >= 2
    pub cell_m: [f64; 2],                    // cell size in X and Z, metres, > 0
    pub origin_m: [f64; 3],                  // world position of the grid's first sample
    pub heights: u32,                        // buffer index: F64Le, cols * rows heights (metres), row-major by Z
    pub biomes: Option<u32>,                 // buffer index: U16Le, cols * rows biome indices into SceneDecl.biomes
}
```

Terrain heights and biomes are the ENV `Terrain` values sampled at the grid points, not interpolated by EXP. The `origin_m.y`
is added to every height (engine-interop.md section 8). Every biome index is in range of `SceneDecl.biomes` (validation rule
`scene_biome`). Biome parameters other than name and index are not exported in v1; an engine that needs them reads its own
table keyed by name.

`SceneObjectDecl.asset` of a placement of generated content is the index of the instance's `AssetDecl` (generated-sources.md
section 4); scatter rules are exported as `ScatterDecl` values, never as objects.

Partition membership: `SceneObjectDecl.partition` is the one representation (ADR-0769). The partition list stores only name and
depth order. Object order inside a partition is the object order of `SceneDecl.objects`.

## 9. Physics descriptions

Physics is exported only when `PhysicsExportMode::Primitives` is set. The v1 mapping from PHY kinds is ADR-0772, which revises
the collider part of ADR-0770 and ADR-0771 (ADR-0770 supersedes ADR-0759): every PHY kind is either encoded exactly or refused
with a named code. EXP never approximates a collider, never drops a constraint and never converts compliance. Summary of the
v1 outcome per PHY kind:

| PHY value | v1 outcome |
|---|---|
| `Sphere`, `Capsule`, `Box` (solid role) | encoded in `colliders` |
| `Heightfield` (solid role, static owner) | encoded in `colliders` |
| `ConvexHull` (4 to 32 vertices) | encoded as `ColliderDecl::ConvexHull` |
| `Ellipsoid` | encoded as `ColliderDecl::Ellipsoid` |
| any encoded shape with `ColliderRole::Trigger` | encoded in `triggers` (no response, no mass) |
| `Cylinder`, `Prism`, `Plane` | refused, kinds `cylinder`, `prism`, `plane` (ruling of ADR-0774: no grammar emits them) |
| `Heightfield` on a non-static owner | refused, kind `heightfield_owner` (rule 3c) |
| `FluidRegion` | refused, kind `fluid_region` (rule 3b); every grammar water output with `physics_enabled = true` carries one, so it is refused and no package is produced |
| `Distance`, `Hinge` with rigid endpoints and `alpha = 0` | encoded |
| every other `ConstraintKind`, particle endpoints, `alpha > 0` | refused, kinds of rule 3 |
| `BodyKind::BeamChain` and `BodyKind::ParticleChain` bodies with their junctions | refused: their constraints are `Bending`, `Anchor`, compliant or particle-endpoint constraints (rule 3 names the kind) |

```rust
pub struct PhysicsDecl {
    pub bodies: Vec<BodyDecl>,
    pub constraints: Vec<ConstraintDecl>,
}

pub struct BodyDecl {
    pub name: SmolStr,
    pub bone: Option<u32>,                   // body follows this bone; None for a static body at the asset origin
    pub mass_kg: f64,                        // > 0 for dynamic bodies; 0.0 for kinematic or static (rule body_mass)
    pub kinematic: bool,
    pub material: PhysicalMaterialDecl,
    pub colliders: Vec<ColliderDecl>,        // solid colliders; at least one for a dynamic body (warning no_collider otherwise)
    pub triggers: Vec<ColliderDecl>,         // PHY colliders with ColliderRole::Trigger, in source order; empty when none
}

/// Friction, restitution and density, all >= 0. `density_kg_m3` is informative: engines take the mass from `mass_kg`
/// (engine-interop.md section 7.1), so the value never changes a mass, an inertia or a constraint (ADR-0768).
pub struct PhysicalMaterialDecl { pub friction: f64, pub restitution: f64, pub density_kg_m3: f64 }

pub enum ColliderDecl {
    Sphere { center_m: [f64; 3], radius_m: f64 },
    Capsule { a_m: [f64; 3], b_m: [f64; 3], radius_m: f64 },       // segment a to b, radius > 0
    Box { center_m: [f64; 3], rotation: [f64; 4], half_extents_m: [f64; 3] },
    /// PHY `Heightfield` (colliders.md section 4.4): `nx * nz` heights in a `F64Le` buffer, sample (i, j) at
    /// `(i * cell_m, heights[j * nx + i], j * cell_m)` in collider space. Static bodies only (PHY rule).
    Heightfield { nx: u32, nz: u32, cell_m: f64, heights: u32 },   // heights: buffer index
    /// PHY `ConvexHull` (colliders.md section 1): the vertices in collider space, in PHY order, copied unchanged;
    /// `center_m` and `rotation` are the translation and rotation of the PHY `Collider::local`.
    ConvexHull { center_m: [f64; 3], rotation: [f64; 4], vertices: u32 },   // vertices: buffer index, F64Le, 3 * n values (x, y, z per vertex), 4 <= n <= 32
    /// PHY `Ellipsoid`: semi-axes along the collider axes; `center_m` and `rotation` as for `Box`.
    Ellipsoid { center_m: [f64; 3], rotation: [f64; 4], radii_m: [f64; 3] },
}

pub enum ConstraintDecl {
    /// PHY `Distance` with `alpha = 0`.
    Distance { a: u32, b: u32, anchor_a_m: [f64; 3], anchor_b_m: [f64; 3], rest_m: f64 },
    /// PHY `Hinge` with `alpha = 0`; `axis` is PHY `axis_a`, `limit_rad` is PHY `limit` (offset from the build pose).
    Hinge { a: u32, b: u32, anchor_m: [f64; 3], axis: [f64; 3], limit_rad: Option<[f64; 2]> },
}
```

Rules:

1. Collider and anchor positions are in the frame of the body's bone (bone-local) or the asset origin for static bodies.
   `anchor_m` and `axis` of a `Hinge` are in the frame of body `a`. `Distance.anchor_a_m` is in `a`, `Distance.anchor_b_m` in `b`.
   The build-time placement on `b` is that of engine-interop.md section 7.3 (ADR-0768).
2. `a` and `b` are body indices. `axis` is a unit vector (tolerance `1e-9`). `rest_m` of `Distance` equals the distance between the
   two anchors at rest within `1e-9` m (validation rule `constraint_rest`). `limit_rad` has `min <= max`.
3. Collider refusals are checked rule by rule: each of rules 3a to 3c is applied to the whole physics description (colliders in
   source order) before the next rule, and the first rule that matches names the kind (`err:export.collider_unsupported`,
   details `kind`):
   a. A collider shape is `Cylinder`, `Prism` or `Plane`. Kind: `cylinder`, `prism` or `plane` (the lowercase form of the PHY
      variant). The refusal rests on the ruling of ADR-0774: v1 encodes a PHY shape only if a grammar or a reference scenario
      emits it.
   b. The physics description holds a `FluidRegion` (`physics/forces-fields.md` section 7a). Kind: `fluid_region`.
   c. A `Heightfield` collider (either role) whose owner body is not static. Kind: `heightfield_owner`.
   Every other collider is encoded (ADR-0772): `Sphere`, `Capsule`, `Box`, `ConvexHull`, `Ellipsoid` and `Heightfield` (static
   owners only).
   A collider with `ColliderRole::Solid` is appended to `colliders`; a collider with `ColliderRole::Trigger` is appended to
   `triggers`, whatever its encoded shape. A trigger is never placed in `colliders`, so an engine never gives it a response.
   Constraint refusals are checked after all collider refusals (ADR-0777, which supersedes rule 4 of ADR-0771 for constraints). They are checked per constraint in source order; the constraints
   of a `BeamChain` or `ParticleChain` body are taken in the PHY expansion order of `physics/bodies.md` section 3 (`Distance` per
   segment, `Bending` per interior particle triple, `Anchor` if the chain is `Pinned`). The order is: first the authored
   constraints in their listed order, then each chain body in body order with its expanded constraints. The first refused constraint names the kind, and within one constraint the first matching rule below names it
   (`err:export.constraint_unsupported`, details `kind`). The kind is therefore a function of the one constraint, by rules 3d to
   3g:
   d. The kind is not `Distance` or `Hinge`. Kind: the PHY variant name exactly (`Spring`, `Ball`, `Anchor`, `AngularLimit`, `Bending`,
      `Dihedral`, `ConeTwist`), whatever its endpoints or `alpha`. A `Bending` or `Anchor` constraint on a particle endpoint is
      therefore kind `Bending` or `Anchor`, never `particle_endpoint`. A water output with `physics_enabled = true` has no chain
   constraint; it is refused by rule 3b before any constraint rule is reached.
   e. `Distance` or `Hinge` with an endpoint of `EndpointTarget::Particle`. Kind: `particle_endpoint`.
   f. `Distance` or `Hinge` between rigid endpoints with `alpha > 0`. Kind: `compliance`.
   g. A `Hinge` whose `axis_b` does not agree with `axis_a` under the build-time relative orientation (tolerance `1e-9`). Kind:
      `hinge_axes`.
   Encoded constraint kinds are therefore `Distance` and `Hinge` with rigid endpoints and `alpha = 0`.
   A body of kind `BeamChain` or `ParticleChain` is not a rigid body of the ERF; it is refused through its constraints and
   junctions by the rules above (ADR-0772 records the decision), so no chain is exported without its constraints.
   Encoding of the new kinds (ADR-0772): `ConvexHull.vertices` is a `F64Le` buffer of `3 * n` values, `4 <= n <= 32`, the PHY
   vertices in PHY order, so the hull is the convex hull of exactly those points (interior points stay, as in PHY section 1);
   `Ellipsoid.radii_m` are the PHY `radii` and each lies in `[0.0005, 100]`. Validation rule `collider_shape`
   (runtime-format.md section 10).
4. Mass, friction, restitution and density are as PHY states them; EXP does not derive them.

## 10. Attachment metadata summary

| Attachment | Declared in | Frame | Unit |
|---|---|---|---|
| 2D sprite attachment | `SpriteDecl.attachments` | untrimmed source-frame pixels, top-left, y down; with a bone, placed by engine-interop.md section 2.7 | pixel |
| Bone socket | `AssetDecl.sockets` | bone-local | metre |
| Bone-following rigid mesh | `MeshDecl.attached_bone` | bone frame | metre |

## 11. Invariants

### INV-EXP-003 — Skin weights are normalised and bounded

- **Statement:** For every skinned vertex, the number of non-zero influences is at most 4, the four stored weights are `u16`
  integers that sum to exactly 65535, the non-zero weights are in descending weight order with ties in ascending bone id, and
  every joint slot is below the joint count of its skin and names an existing bone.
- **Verification:** exhaustive

```formal
statement := all(V, export.skinned_vertex,
        holds(export.non_zero_influence_count(V) =< 4 and export.weight_sum_u16(V) == 65535)
        & all(I, u32, all(J, u32,
            holds(I < J and J < 4 and export.weight_u16(V, J) > 0)
            => holds(export.weight_u16(V, I) > export.weight_u16(V, J)
                     or (export.weight_u16(V, I) == export.weight_u16(V, J) and export.bone_id_at(V, I) < export.bone_id_at(V, J)))))
        & all(J, u32, holds(J < 4)
            => holds(export.joint_slot(V, J) < export.joint_count_of_skin(V) and export.bone_exists(export.skin_bone(V, J))))).
evidence := universal.
```

### INV-EXP-008 — Bones form a rooted forest with ordered parents

- **Statement:** For every skeleton, `parent` of each bone is `None` or an index smaller than the bone's own index, and
  every bone has a rest transform, a bind matrix and a joint limit.
- **Verification:** exhaustive

```formal
statement := all(S, export.skeleton,
        all(B, export.bone_of_skeleton,
            holds(export.parent(S, B) == None() or export.parent_index(S, B) < export.bone_index(S, B))
            & holds(export.rest_transform(S, B) \== None() and export.bind_matrix(S, B) \== None() and export.joint_limit(S, B) \== None()))).
evidence := universal.
```

## 12. Requirements

### REQ-EXP-040 — Skeleton metadata is complete

- **Statement:** A skeleton export contains the hierarchy, rest transforms, lengths, joint limits and inverse bind matrices
  of section 4 for every bone.
- **Priority:** must

#### AC-EXP-040.1 — Bind matrices invert rest

- **Criterion:** For 500 random skeletons, `IB_j * W_j` equals the identity within `1e-12` absolute on every entry, for every
  bone `j`, in 100% of bones.
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** absolute error `1e-12` per matrix entry.

```formal
statement := all(S, export.random_skeleton,
        all(J, export.bone_of_skeleton,
            all(E, export.matrix_entry, holds(f64.abs(export.ib_times_w(S, J, E) - export.identity_entry(E)) =< 1.0e-12)))).
evidence := sampled(gen.RandomSkeleton, 500).
```

#### AC-EXP-040.2 — Hierarchy order

- **Criterion:** For 500 skeletons, INV-EXP-008 holds in 100% of cases and the exported parent of each bone equals the source
  parent in 100% of bones.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.skeleton,
        all(B, export.bone_of_skeleton,
            holds(export.parent(S, B) == None() or export.parent_index(S, B) < export.bone_index(S, B))
            & holds(export.rest_transform(S, B) \== None() and export.bind_matrix(S, B) \== None() and export.joint_limit(S, B) \== None())
            & holds(export.exported_parent(S, B) == export.source_parent(S, B)))).
evidence := sampled(gen.Skeleton, 500).
```

#### AC-EXP-040.3 — Inverse bind of the stored bind pose

- **Criterion:** For 300 skeletons whose stored bind pose differs from the rest pose, each exported inverse bind matrix equals
  `inverse(B_j)` of section 4.2 in 100% of bones (compared bit for bit with the same adjugate evaluation), and for 300 skeletons
  with a singular bind transform the compile returns `err:export.skeleton_invalid` with rule `singular_bind` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.skeleton_bind_differs_from_rest,
        all(B, export.bone_of_skeleton, holds(export.exported_inverse_bind(S, B) == export.inverse_adjugate(S, B))))
    & all(S, export.skeleton_with_singular_bind,
        holds(cmd:export.compile(S) == Err("export.skeleton_invalid") and export.error_rule(S) == "singular_bind")).
evidence := [sampled(gen.SkeletonBindDiffersFromRest, 300), sampled(gen.SkeletonWithSingularBind, 300)].
```

### REQ-EXP-041 — Joint limits and IK metadata

- **Statement:** Joint limits and IK chains are exported as section 4 states, with the chain validation of section 4.4.
- **Priority:** must

#### AC-EXP-041.1 — Limit conversion

- **Criterion:** For 500 random limit tables in radians with `min <= max` and swing ranges in `[-pi/2, pi/2]`, each exported
  value equals the stored radian value bit for bit in 100% of values; 500 tables with a non-finite value fail with
  `err:export.value_not_finite` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, export.limit_table_in_radians,
        all(V, export.limit_value_of_table(T), holds(export.exported_value(V) == export.stored_radian_value(V))))
    & all(T, export.limit_table_non_finite,
        holds(cmd:export.compile(T) == Err("export.value_not_finite"))).
evidence := [sampled(gen.LimitTableInRadians, 500), sampled(gen.LimitTableNonFinite, 500)].
```

#### AC-EXP-041.2 — Chain validity

- **Criterion:** For 500 random chains, a chain is exported if and only if its links are a contiguous parent chain of length
  2..=8 (100% of cases); otherwise `err:export.skeleton_invalid` with rule `chain_links`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.random_chain,
        holds(export.compiles(C) == (export.links_contiguous_parent_chain(C) and export.chain_length(C) >= 2 and export.chain_length(C) =< 8))
        & (holds((\+ (export.links_contiguous_parent_chain(C) and export.chain_length(C) >= 2 and export.chain_length(C) =< 8)))
           => holds(cmd:export.compile(C) == Err("export.skeleton_invalid") and export.error_rule(C) == "chain_links"))).
evidence := sampled(gen.RandomChain, 500).
```

#### AC-EXP-041.3 — IK targets are rest values

- **Criterion:** For 100 generated clips over rigs with IK chains whose targets are animated in the source (baked by the owner before
  export), the exported `IkTargetDecl.position_m` and `PoleDecl.position_m` equal the rest positions of the source in 100% of
  chains, and no channel of any clip has an IK target (the `ChannelTargetDecl` enumeration has none).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.clip_over_rig_with_ik_chains,
        holds(array.all(export.ik_chains(C), K => export.ik_target_position_m(C, K) == export.rest_position_of_source(C, K) and export.pole_position_m(C, K) == export.rest_position_of_source_pole(C, K)))
        & holds((\+ export.any_channel_has_ik_target(C)))).
evidence := sampled(gen.ClipOverRigWithIkChains, 100).
```

### REQ-EXP-042 — Sockets and 2D attachments are exact

- **Statement:** Sockets and attachments keep their transforms and origins as section 4.3 and section 2 state.
- **Priority:** must

#### AC-EXP-042.1 — Attachment equality

- **Criterion:** For 300 assets with sockets and 300 sprites with attachments, exported values equal the source values in
  100% of entries.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [assets_with_sockets(300), sprites_with_attachments(300)].
forward := [export_values].
backward := [read_source_values].
expect := [exported_values_equal_source == true].
```

#### AC-EXP-042.2 — Bone-following attachment placement

- **Criterion:** For 500 generated sprites with projection and bone-following attachments on random bone poses, the engine's
  `attach_raster` of engine-interop.md section 2.7 equals the value computed from `W_b` and `project` in f64 within `1e-9` px, and
  the rule `attachment_bone` rejects every attachment with a bone on a sprite without projection (100% of cases).
- **Verification:** numerical
- **Class:** approximate
- **Tolerance:** `1e-9` px absolute on raster coordinates.

```formal
statement := all(S, export.sprite_with_bone_following_attachment,
        holds(f64.abs(export.engine_attach_raster(S) - export.value_from_w_b_and_project_f64(S)) =< 1.0e-9))
    & all(S, export.sprite_without_projection_with_bone_attachment,
        holds(export.error_rule(S) == "attachment_bone")).
evidence := [sampled(gen.SpriteWithBoneFollowingAttachment, 500), universal].
```

### REQ-EXP-043 — Skinning weights are normalised

- **Statement:** Skin weights satisfy INV-EXP-003 after export, with at most four influences per vertex.
- **Priority:** must

#### AC-EXP-043.1 — Weight invariant

- **Criterion:** For 1,000 generated skinned meshes with up to 5,000 vertices and 1 to 4 non-zero influences per vertex, every exported
  vertex satisfies INV-EXP-003 in 100% of vertices, and the exported influence sets equal the source influence sets after
  normalisation and largest-remainder quantisation of section 5 in 100% of vertices (the weights are integers summing to 65535).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, export.generated_skinned_mesh,
        all(V, export.vertex_of_mesh(M),
            holds(export.non_zero_influence_count(V) =< 4 and export.weight_sum_u16(V) == 65535
                  and export.exported_influence_set(V) == export.normalised_quantised_source_influence_set(V))
            & all(I, u32, all(J, u32,
                holds(I < J and J < 4 and export.weight_u16(V, J) > 0)
                => holds(export.weight_u16(V, I) > export.weight_u16(V, J)
                         or (export.weight_u16(V, I) == export.weight_u16(V, J) and export.bone_id_at(V, I) < export.bone_id_at(V, J)))))
            & all(J, u32, holds(J < 4)
                => holds(export.joint_slot(V, J) < export.joint_count_of_skin(V) and export.bone_exists(export.skin_bone(V, J)))))).
evidence := sampled(gen.GeneratedSkinnedMesh, 1000).
```

#### AC-EXP-043.2 — Influence count rule

- **Criterion:** For 1,000 generated vertices with 5 to 8 non-zero influences, the compile returns `err:export.skin_invalid` with
  rule `influence_count` in 100% of cases and returns no package.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, export.vertex_with_5_to_8_influences,
        holds(cmd:export.compile(V) == Err("export.skin_invalid") and export.error_rule(V) == "influence_count" and (\+ export.package_returned(V)))).
evidence := sampled(gen.VertexWith5To8Influences, 1000).
```

### REQ-EXP-044 — Deformable geometry is exact

- **Statement:** Mesh positions, indices and corner uv are exported exactly, with the per-corner expansion of section 6.

- **Priority:** must

#### AC-EXP-044.1 — Mesh equality

- **Criterion:** For 500 generated meshes, the exported triangles, expanded per corner when `corner_uv` is present, reproduce
  the source triangles' positions and uv in 100% of corners, with bit-equal `f64` positions.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, export.generated_mesh,
        all(C, export.corner_of_mesh(M),
            holds(export.exported_positions_bit_equal(M, C) and export.exported_uv_equal(M, C)))).
evidence := sampled(gen.GeneratedMesh, 500).
```

#### AC-EXP-044.2 — Texel of a surface point

- **Criterion:** For 500 textured meshes and 100 surface points each, the texel of engine-interop.md section 4.6, for uv `(u, v)`, equals
  `(clamp(floor(u * W), 0, W - 1), clamp(floor(v * H), 0, H - 1))` in 100% of points, including `u = 1` and `v = 1`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, export.textured_mesh,
        all(P, export.surface_point_of_mesh(M),
            holds(export.texel(M, P) == (export.clamp(floor(export.u(P) * export.w(M)), 0, export.w(M) - 1), export.clamp(floor(export.v(P) * export.h(M)), 0, export.h(M) - 1))))).
evidence := sampled(gen.TexturedMesh, 500).
```

### REQ-EXP-045 — Clips encode the sampled channels

- **Statement:** Clip channels, keys, tangents and events are exported with the interpolation and loop mode of section 7.
- **Priority:** must

#### AC-EXP-045.1 — Key equality

- **Criterion:** For 500 generated clips, the exported key times equal the source key times in microseconds, and every value
  equals the source value bit-for-bit, in 100% of keys.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.generated_clip,
        all(K, export.key_of_clip,
            holds(export.exported_key_time_us(C, K) == export.source_key_time_us(C, K) and export.exported_value_bits(C, K) == export.source_value_bits(C, K)))).
evidence := sampled(gen.GeneratedClip, 500).
```

#### AC-EXP-045.2 — Sprite clip timing

- **Criterion:** For 300 tags with random frame durations 1..=65,535 ms (ruling R6.4: a sprite holds no zero duration), each key of the
  sprite clip of the tag equals the cumulative durations of the earlier cycle frames times 1000 in 100% of keys, `duration_us` equals `cycle_us` (repeat 0) or `k * cycle_us` (repeat k) in 100% of cases. The rules for zero durations (a frame of
  duration 0 has no key; an all-zero cycle has one key at 0 with `duration_us = 1`) are defensive behaviour for clips that
  the exporter did not write, and are exercised only by the hand-written fixtures of `reference-consumer.md` section 4.2.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, export.tag_with_frame_durations,
        holds(array.all(export.sprite_clip_keys(T), K => export.key_time(T, K) == export.cumulative_earlier_cycle_durations(T, K) * 1000))
        & (holds(export.repeat(T) == 0) => holds(export.duration_us(T) == export.cycle_us(T)))
        & (holds(export.repeat(T) > 0) => holds(export.duration_us(T) == export.repeat(T) * export.cycle_us(T)))).
evidence := sampled(gen.TagWithFrameDurations(1, 65535), 300).
```

#### AC-EXP-045.3 — Bezier segments

- **Criterion:** For 300 generated ANI curves, a `Bezier` segment with `3 * (P1.time - P0.time) = h` and `3 * (P3.time - P2.time) = h`
  exports tangents `m_k`, `m_{k+1}` of section 7.2 in 100% of segments; a segment that violates either equation is rejected with
  `err:export.clip_invalid` (reason `bezier_handles`) in 100% of segments; and a rotation channel with any `Bezier` segment is
  rejected with reason `rotation_bezier` in 100% of channels.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, export.ani_curve_with_bezier,
        all(S, export.bezier_segment_of_curve(C),
            (holds(3.0 * (export.p1_time(S) - export.p0_time(S)) == export.segment_h(S) and 3.0 * (export.p3_time(S) - export.p2_time(S)) == export.segment_h(S))
                => holds(export.exported_tangents(S) == export.section_7_2_tangents(S)))
            & (holds(3.0 * (export.p1_time(S) - export.p0_time(S)) \== export.segment_h(S) or 3.0 * (export.p3_time(S) - export.p2_time(S)) \== export.segment_h(S))
                => holds(cmd:export.compile(C) == Err("export.clip_invalid") and export.error_reason(C) == "bezier_handles")))
        & (holds(export.rotation_channel_bezier_segment_count(C) >= 1) => holds(cmd:export.compile(C) == Err("export.clip_invalid") and export.error_reason(C) == "rotation_bezier"))).
evidence := sampled(gen.AniCurveWithBezier, 300).
```

### REQ-EXP-046 — Physics descriptions use primitives only

- **Statement:** Physics export carries bodies, the solid and trigger collider kinds and the constraint kinds of section 9
  (ADR-0770, ADR-0772), and refuses every other kind with its named code.
- **Priority:** must

#### AC-EXP-046.1 — Supported kinds exported

- **Criterion:** For 500 generated physics sets over the supported kinds (`Sphere`, `Capsule`, `Box`, `ConvexHull`, `Ellipsoid`,
  static `Heightfield`, each with the solid and the trigger role, and `Distance` and `Hinge` with `alpha = 0`), every body,
  collider and constraint is exported with its values equal to the source values in 100% of cases, every solid collider is in
  `colliders` and every trigger collider is in `triggers`, and no trigger collider appears in `colliders`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.physics_set_supported_kinds,
        holds(array.all(export.bodies_colliders_and_constraints(P), X => export.exported_value(P, X) == export.source_value(P, X)))
        & all(C, export.collider_of_set, holds(array.any(export.colliders_of(P), Same(C))) =>
            ((holds(export.role(C) == Solid()) => holds(export.in_colliders(P, C)))
             & (holds(export.role(C) == Trigger()) => holds(export.in_triggers(P, C) and (\+ export.in_colliders(P, C))))))).
evidence := sampled(gen.PhysicsSetSupportedKinds, 500).
```

#### AC-EXP-046.3 — Body mass and constraint rest

- **Criterion:** For 300 generated physics sets, a dynamic body with `mass_kg = 0` or a kinematic or static body with `mass_kg > 0`
  fails validation rule `body_mass`, and a `Distance` constraint whose `rest_m` differs from its anchor distance by more than `1e-9` m
  fails rule `constraint_rest`, each in 100% of cases; `density_kg_m3` never changes an exported mass (100% of bodies).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.physics_set,
        all(B, export.body_of_set, holds(array.any(export.bodies(P), Same(B)) and export.body_kind(B) == Dynamic() and export.mass_kg(B) == 0.0)
            => holds(export.error_rule(P) == "body_mass"))
        & all(B, export.body_of_set, holds(array.any(export.bodies(P), Same(B)) and (export.body_kind(B) == Kinematic() or export.body_kind(B) == Static()) and export.mass_kg(B) > 0.0)
            => holds(export.error_rule(P) == "body_mass"))
        & all(D, export.distance_constraint, holds(array.any(export.distances(P), Same(D)) and f64.abs(export.rest_m(D) - export.anchor_distance(D)) > 1.0e-9)
            => holds(export.error_rule(P) == "constraint_rest"))
        & all(B, export.body_of_set, holds(array.any(export.bodies(P), Same(B)) and export.mass_kg(B) > 0.0 and export.body_kind(B) == Dynamic())
            => holds(export.exported_mass(P, B) == export.mass_kg(B)))).
evidence := sampled(gen.PhysicsSet, 300).
```

#### AC-EXP-046.2 — Unsupported kinds rejected

- **Criterion:** For 100 physics sets containing one unsupported collider kind or constraint kind, compile returns
  `err:export.collider_unsupported` or `err:export.constraint_unsupported` respectively in 100% of cases, with no partial
  package.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.physics_set_with_one_unsupported_kind,
        holds(cmd:export.compile(P) == Err(export.unsupported_error_code(P)) and (\+ export.partial_package(P)))).
evidence := sampled(gen.PhysicsSetWithOneUnsupportedKind, 100).
```

### REQ-EXP-047 — Scene descriptions place objects and partitions

- **Statement:** Scene objects keep their transforms, bounds, partitions and order, and terrain samples equal the ENV values.
- **Priority:** must

#### AC-EXP-047.1 — Scene equality

- **Criterion:** For 200 generated scenes with 1 to 512 objects, every object's transform and bounds equal the source values, the
  object order equals ENV's order, and every terrain sample equals the ENV sample, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.scene_with_objects,
        all(O, export.scene_object, holds(array.any(export.objects(S), Same(O)))
            => holds(export.exported_transform(S, O) == export.source_transform(S, O) and export.exported_bounds(S, O) == export.source_bounds(S, O)))
        & holds(export.object_order(S) == export.env_object_order(S))
        & all(X, export.terrain_sample_point, holds(array.any(export.terrain_sample_points(S), Same(X)))
            => holds(export.exported_terrain_sample(S, X) == export.env_terrain_sample(S, X)))).
evidence := sampled(gen.SceneWithObjects, 200).
```

#### AC-EXP-047.2 — Biome table and terrain indices

- **Criterion:** For 200 generated terrains, `SceneDecl.biomes` lists every biome of the scene once with `index` equal to its position
  in 100% of cases, every stored biome value is in range in 100% of samples, and a terrain with an out-of-range value fails
  validation rule `scene_biome` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, export.generated_terrain,
        holds(export.listed_biome_names(T) == export.distinct_scene_biome_names(T))
        & all(I, u32, holds(I < export.listed_biome_count(T)) => holds(export.biome_index(T, I) == I))
        & holds(array.all(export.stored_biome_values(T), V => V < export.listed_biome_count(T))))
    & all(T, export.terrain_with_out_of_range_biome_value,
        holds(export.error_rule(T) == "scene_biome")).
evidence := [sampled(gen.GeneratedTerrain, 200), universal].
```

## 13. Testing requirements

### REQ-EXP-048 — Each grammar physics kind has a named export outcome

- **Statement:** For every physics kind that a grammar emits (flora-env `08` sections 2 to 5, fauna `03` section 6), the export
  either encodes it exactly as section 9 states or refuses it with the code of section 9 rule 3. No grammar kind is approximated.
- **Priority:** must

#### AC-EXP-048.1 — Encoded grammar kinds are exact

- **Criterion:** For 300 generated physics sets using only the encoded solid kinds emitted by grammars (`Capsule` and `Sphere`
  of fauna `03` section 6; `Box` of flora `06` and `08` section 5.5; the static terrain `Heightfield` of flora `05` section 1.7
  and `08` section 5.4, terrain only; `Distance` and `Hinge` with `alpha = 0`), every collider and constraint is exported with
  values equal to the source values in 100% of cases. The water floor trigger heightfield of flora `05` section 2.6 is not in this
  criterion; a grammar water output carries a `FluidRegion` and is refused (AC-EXP-048.4).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.physics_set_encoded_grammar_kinds,
        holds(array.all(export.colliders_and_constraints(P), X => export.exported_value(P, X) == export.source_value(P, X)))).
evidence := sampled(gen.PhysicsSetEncodedGrammarKinds, 300).
```

#### AC-EXP-048.2 — Convex hull and trigger ellipsoid are encoded

- **Criterion:** For 300 generated grammar outputs with a rock or barrel convex hull (flora `04` section 3.4, `08` section 5.2)
  and 300 with a bush trigger ellipsoid (flora `08` section 5.3), compile succeeds and the package holds the hull as
  `ColliderDecl::ConvexHull` in `colliders` (vertex buffer equal to the source vertices, in source order, bit for bit) and the
  ellipsoid as `ColliderDecl::Ellipsoid` in `triggers` (radii equal to the source radii bit for bit), and the decoded package
  re-encodes to the same bytes, in 100% of cases. A hull with fewer than 4 or more than 32 vertices fails validation rule
  `collider_shape` in 100% of 100 generated cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, export.grammar_output_hull,
        holds(export.compiles(O) and export.hull_in_colliders_as_convex_hull(O) and export.hull_vertex_buffer(O) == export.source_hull_vertices(O)
              and export.decode_then_encode_bytes(O) == export.package_bytes(O)))
    & all(O, export.grammar_output_bush_trigger_ellipsoid,
        holds(export.compiles(O) and export.ellipsoid_in_triggers_as_ellipsoid(O) and export.ellipsoid_radii(O) == export.source_ellipsoid_radii(O)
              and export.decode_then_encode_bytes(O) == export.package_bytes(O)))
    & all(O, export.grammar_output_hull_vertex_count_outside_4_to_32,
        holds(export.error_rule(O) == "collider_shape")).
evidence := [sampled(gen.GrammarOutputHull, 300), sampled(gen.GrammarOutputBushTriggerEllipsoid, 300), sampled(gen.GrammarOutputHullVertexCountOutside4To32, 100)].
```

#### AC-EXP-048.3 — Particle chains and compliant constraints are refused

- **Criterion:** The kind is a function of the first refused constraint in source order, with the constraints of a chain body taken
  in PHY expansion order (section 9 rule 3). For 300 generated flora beam, particle and hero chains (flora `08` sections 2.2 to
  2.5, every chain has at least one segment), the first refused constraint is the `Distance` of the first segment, whose endpoints
  are particles, so compile returns `err:export.constraint_unsupported` with kind `particle_endpoint` in 100% of cases, and never
  `Bending` or `Anchor` (flora `08` section 9a, AC-GRM-568.2). For 300 generated physics sets whose chain body is preceded by no
  particle-endpoint `Distance` (an authored `Bending` or `Anchor` constraint, on any endpoint, any `alpha`, which is taken before every chain body) it returns kind equal to that PHY
  variant name (`Bending` or `Anchor`) in 100% of cases. For 300 `Distance` or `Hinge` constraints between rigid bodies with
  `alpha > 0` it returns kind `compliance` in 100% of cases, and kind `compliance` occurs only for those constraints. No package is
  produced in any case.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, export.flora_beam_particle_hero_chain,
        holds(cmd:export.compile(O) == Err("export.constraint_unsupported") and export.error_kind(O) == "particle_endpoint"
              and export.error_kind(O) \== "Bending" and export.error_kind(O) \== "Anchor" and (\+ export.package_returned(O))))
    & all(S, export.physics_set_chain_without_preceding_particle_endpoint,
        holds(cmd:export.compile(S) == Err("export.constraint_unsupported") and export.error_kind(S) == export.phy_variant_name(export.first_refused_constraint(S)) and (\+ export.package_returned(S))))
    & all(C, export.rigid_distance_or_hinge_with_positive_alpha,
        holds(cmd:export.compile(C) == Err("export.constraint_unsupported") and export.error_kind(C) == "compliance" and (\+ export.package_returned(C))))
    & all(S, export.physics_set,
        holds(cmd:export.compile(S) == Err("export.constraint_unsupported") and export.error_kind(S) == "compliance")
        => holds((export.constraint_kind(export.first_refused_constraint(S)) == Distance() or export.constraint_kind(export.first_refused_constraint(S)) == Hinge())
                 and export.alpha(export.first_refused_constraint(S)) > 0.0)).
evidence := [sampled(gen.FloraBeamParticleHeroChain, 300), sampled(gen.PhysicsSetChainWithoutPrecedingParticleEndpoint, 300), sampled(gen.RigidDistanceOrHingeWithPositiveAlpha, 300), universal].
```

#### AC-EXP-048.4 — Trigger volumes are encoded and fluid regions are refused

- **Criterion:** For 300 generated flora water outputs with `physics_enabled = true` (flora `05` section 2.6, `08` section 8), each of
  which holds a `FluidRegion` and a trigger floor heightfield, compile returns `err:export.collider_unsupported` with kind
  `fluid_region` in 100% of cases, with no package produced. For 300 generated physics sets that hold the trigger heightfield of
  flora `05` section 2.6 (`Heightfield`, `Trigger` role, static owner) and no `FluidRegion` (hand-authored or sandbox sets; no
  grammar output has this form), the heightfield is exported in `triggers` with `nx`, `nz`, `cell_m` and the height buffer equal
  to the source bit for bit, and `colliders` of that body does not hold it, in 100% of cases. For 300 generated trigger `Box` and
  `Sphere` colliders the result is an entry of `triggers` and never of `colliders` in 100% of cases. For 300 generated
  `Heightfield` colliders on a non-static owner compile returns kind `heightfield_owner` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, export.flora_water_output_physics_enabled,
        holds(cmd:export.compile(O) == Err("export.collider_unsupported") and export.error_kind(O) == "fluid_region" and (\+ export.package_returned(O))))
    & all(S, export.physics_set_trigger_heightfield_without_fluid,
        holds(export.in_triggers_heightfield(S) and export.heightfield_nx_nz_cell_height_buffer(S) == export.source_heightfield_nx_nz_cell_height_buffer(S) and (\+ export.heightfield_in_colliders_of_body(S))))
    & all(T, export.generated_trigger_box_or_sphere,
        holds(export.entry_in_triggers(T) and (\+ export.entry_in_colliders(T))))
    & all(H, export.heightfield_collider_non_static_owner,
        holds(cmd:export.compile(H) == Err("export.collider_unsupported") and export.error_kind(H) == "heightfield_owner")).
evidence := [sampled(gen.FloraWaterOutputPhysicsEnabled, 300), sampled(gen.PhysicsSetTriggerHeightfieldWithoutFluid, 300), sampled(gen.GeneratedTriggerBoxOrSphere, 300), sampled(gen.HeightfieldColliderNonStaticOwner, 300)].
```

#### AC-EXP-048.5 — Refusal precedence

- **Criterion:** For 300 generated physics sets that combine several refusals in one description (a `FluidRegion`, a
  `Bending` constraint with `alpha > 0`, a `Cylinder` collider), the returned kind equals the first matching rule of section 9
  rule 3 in 100% of cases, with the collider rules 3a to 3c checked before the constraint rules 3d to 3g (so `Cylinder` is named before
  `fluid_region`, `fluid_region` before `heightfield_owner`, and all three before `Bending`), and the same set with the refused items removed exports to the same bytes as the
  set without them.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, export.physics_refusal_case,
        holds(export.error_kind(combined(P)) == export.first_matching_kind_section_9_rule_3(combined(P)))
        & (holds(export.has_cylinder_collider(combined(P))) => holds(export.error_kind(combined(P)) == "Cylinder"))
        & (holds((\+ export.has_cylinder_collider(combined(P))) and export.has_fluid_region(combined(P))) => holds(export.error_kind(combined(P)) == "fluid_region"))
        & (holds(export.has_collider_refusal(combined(P))) => holds(export.error_kind(combined(P)) \== "Bending"))
        & holds(export.package_bytes(export.remove_refused_items(combined(P))) == export.package_bytes(clean(P)))).
evidence := sampled(gen.PhysicsRefusalCase, 300).
```

#### AC-EXP-048.6 — Vegetation with physics has a defined outcome

- **Criterion:** For 300 generated flora outputs (trees, bushes, grass, flowers, vines, rocks) with `physics_enabled = true`,
  and 300 water outputs with `physics_enabled = true` (each holds a `FluidRegion`; compile returns kind `fluid_region` in 100% of
  cases and no package), compile returns `err:export.constraint_unsupported` with the kind of the first refused constraint (section 9 rule 3) in 100% of
  cases for every output that holds a beam chain, a particle chain or a junction (for every flora chain output the kind is `particle_endpoint`, the `Distance` of the first segment in PHY expansion order, and never `Bending` or `Anchor`), and exports successfully, with the physics
  encoded as section 9 states, in 100% of cases for every output that holds only rigid colliders (rocks, bush envelopes,
  terrain). The same 300 outputs with `physics_enabled = false` export with an empty `PhysicsDecl` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, export.flora_output_physics_enabled,
        (holds(export.contains_family(O, BeamChain()) or export.contains_family(O, ParticleChain()) or export.contains_family(O, Junction()))
            => holds(cmd:export.compile(O) == Err("export.constraint_unsupported") and export.error_kind(O) == export.first_refused_constraint_kind(O)))
        & (holds(export.contains_family(O, BeamChain()) or export.contains_family(O, ParticleChain()))
            => holds(export.error_kind(O) == "particle_endpoint" and export.error_kind(O) \== "Bending" and export.error_kind(O) \== "Anchor"))
        & (holds((\+ export.contains_family(O, BeamChain())) and (\+ export.contains_family(O, ParticleChain())) and (\+ export.contains_family(O, Junction())))
            => holds(export.compiles(O) and export.physics_decl(O) == export.section_9_physics_encoding(O))))
    & all(O, export.water_output_physics_enabled,
        holds(cmd:export.compile(O) == Err("export.collider_unsupported") and export.error_kind(O) == "fluid_region" and (\+ export.package_returned(O))))
    & all(O, export.flora_output_physics_disabled,
        holds(export.physics_decl(O) == export.empty_physics_decl())).
evidence := [sampled(gen.FloraOutputPhysicsEnabled, 300), sampled(gen.WaterOutputPhysicsEnabled, 300), sampled(gen.FloraOutputPhysicsDisabled, 300)].
```

### TEST-EXP-040 — Skeleton and IK suite

- **Verifies:** AC-EXP-040.1, AC-EXP-040.2, AC-EXP-040.3, AC-EXP-041.1, AC-EXP-041.2, AC-EXP-041.3, INV-EXP-008
- **Method:** generated rigs; cofactor inverse checked against an independent high-precision inverse.

### TEST-EXP-041 — Skinning and mesh suite

- **Verifies:** AC-EXP-042.1, AC-EXP-043.1, AC-EXP-043.2, AC-EXP-044.1, AC-EXP-044.2, INV-EXP-003
- **Method:** generated meshes and skins; exact comparison after decoding.

### TEST-EXP-042 — Clip, sprite-timing suite

- **Verifies:** AC-EXP-045.1, AC-EXP-045.2, AC-EXP-045.3
- **Method:** exact comparison of decoded buffers.

### TEST-EXP-043 — Physics and scene suite

- **Verifies:** AC-EXP-046.1, AC-EXP-046.2, AC-EXP-046.3, AC-EXP-047.1, AC-EXP-047.2, AC-EXP-048.1, AC-EXP-048.2, AC-EXP-048.3, AC-EXP-048.4, AC-EXP-048.5, AC-EXP-048.6
- **Method:** generated physics and scene sets, with the unsupported-kind cases and the grammar-kind cases of REQ-EXP-048.

## 14. Platform notes

- Matrices and quaternions are stored in f64 little-endian; engines with f32 downcast at load with round-half-even, and
  their conformance report states the precision.
- Joint slot indices are `u8` (`0..=255`), so a skin holds at most 256 joints (section 15, ADR-0765). Skin weights are `u16`.

## 15. Resource limits

| Limit | Value | Error |
|---|---|---|
| Bones per skeleton | 1,024 | `err:export.skeleton_invalid` (rule `bone_count`) |
| Joints per skin | 256 | `err:export.skin_invalid` |
| Influences per vertex | 4 | `err:export.skin_invalid` |
| IK chain links | 2..=8 | `err:export.skeleton_invalid` (rule `chain_links`) |
| Sockets per asset | 1,024 | `err:export.resource_limit` (`limit = "sockets"`) |
| Vertices per mesh after expansion | 1,048,576 | `err:export.mesh_invalid` |
| Triangles per mesh | 2,097,152 | `err:export.mesh_invalid` |
| Meshes per asset | 256 | `err:export.resource_limit` (`limit = "meshes"`) |
| Clip channels | 512 per clip | `err:export.clip_invalid` |
| Keys per channel | 65,536 | `err:export.clip_invalid` |
| Deform track bytes | 64 MiB per track | `err:export.resource_limit` (`limit = "deform_bytes"`) |
| Clips per package | 1,024 | `err:export.resource_limit` (`limit = "clips"`) |
| Scene objects per scene | 4,096 | `err:export.scene_invalid` |
| Biomes per scene | 65,536 (`u16` index) | `err:export.scene_invalid` |
| Materials per asset | 4,095 | `err:export.resource_limit` (`limit = "materials"`) |
| Terrain samples | 4,194,304 (2048 x 2048) | `err:export.scene_invalid` |
| Physics bodies per asset | 256 | `err:export.resource_limit` (`limit = "bodies"`) |
| Scatter rules per scene | 1,024 (the `maxItems` of `scene.scatters` in runtime-schema.md) | `err:export.scene_invalid` (reason `scatter_rules`) |
| Members of one scatter rule after override contents | 4,096 | `err:export.resource_limit` (`limit = "scatter_members"`, generated-sources.md section 3) |

## 16. Acceptance criteria summary

Each requirement above lists its ACs. Tolerance-bearing ACs: AC-EXP-040.1 (`1e-12` per matrix entry) and AC-EXP-042.2 (`1e-9` px absolute). All others are exact.

## 17. References

- glTF 2.0 Specification, skins and inverse bind matrices: https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html (concept
  reference only; see `runtime-format.md` section 16).
- RIG, GRM, PHY, ANI, ENV, GEO and ART specifications of this repository (owners of the consumed values).
