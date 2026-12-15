# Reference workloads

Owner: PERF. Subsystem index: [index.md](index.md). Decision: [ADR-1051](../decisions/ADR-1051.md).

A reference workload is a fixed input that a budget is measured on. Each workload is defined by a
formula over a seed, so it is reproduced from its definition, not from a stored file. Its manifest
(§2) records what the formula produced, and the harness refuses to run a workload whose manifest does
not match. The builders live in the tool crate `eidovra-workloads` (PERF; ADR-1076) and build each workload
through the ordinary domain constructors and commands, never through a backdoor.

## 1. Seed and streams

```rust
pub const PERF_WORKLOAD_ROOT: Seed = Seed(0x4550_4552_4600_0001);
```

- A workload value is `PERF_WORKLOAD_ROOT.derive(&StreamKey::new(<workload path>))`, where the path names the element, for example `"wl-spr-a/cel/12/57"` for the cel of layer 12 at frame 57. `StreamKey::new` is the only constructor of a stream key (ADR-0112, contracts §12); wherever this subsystem writes `derive("path")` it means `derive(&StreamKey::new("path"))`.
- Pixel and parameter values are `draw_u64(stream, index)` (contracts §12). No other randomness appears in a workload.
- Where a workload needs a real number, it is `libm` `sin`/`cos` of an exact rational angle (contracts §10 rule 3), never a platform trigonometric function.

## 2. Manifest

### type:WorkloadManifest

- **Owner:** PERF

```rust
pub struct WorkloadManifest {
    pub id: &'static str,                 // "WL-SPR-A"
    pub content_hash: ContentHash,        // BLAKE3 of the canonical encoding of the built fixture (DATA)
    pub counts: Vec<(&'static str, u64)>, // named counts the formula produced, e.g. ("cels", 12800)
    pub built_with: Version,              // the eidovra-workloads version that produced it
}
```

```rust
pub struct Version { pub major: u32, pub minor: u32, pub patch: u32 }   // the semantic-version triple of the crate
```

`Version` is the crate version of `eidovra-workloads`; it changes only with a change of a formula.`Version` is the crate version of `eidovra-workloads`; it changes only with a change of a formula. A change of
formula is a change of the workload and requires a new `id`, never an in-place edit.

The first build of each workload on `HW-A` records its `content_hash` in the verification log; every later build, on every class, is compared with that value (AC-PERF-003.1), so a formula that drifts is caught by replay rather than by a stored fixture.

## 3. Workload catalogue

Sizes are exact. "Stored bytes" is the tile payload of the canonical raster (`raster/pixel-buffer.md`); an
RGBA tile is 64 × 64 × 4 = 16 384 bytes, a Grayscale tile 8 192 bytes, an Indexed tile 4 096 bytes (ADR-0350).

### type:ReferenceWorkload

- **Owner:** PERF

```rust
pub struct ReferenceWorkload {
    pub id: &'static str,
    pub family: WorkloadFamily,
    pub manifest: WorkloadManifest,
}

pub enum WorkloadFamily {
    Sprite, LargeImage, Stroke, UndoHistory, McpBatch, Forest, GeneratorGraph,
    AssetLibrary, AssetCompile, Viewport, Physics, CanonicalRender, AssetValidation,
    Rig, Animation, Geometry, Application,
}
```

| Id | Content (exact) | Size and derived quantities |
|---|---|---|
| `WL-SPR-A` | Sprite 256 × 256, RGBA. 64 layers in the root list, all normal blend, opacity 255. 200 frames, duration 100 ms each. Cel `(l, f)` has exactly one opaque 64 × 64 tile at tile coordinate `(draw_u64(s,0) mod 4, draw_u64(s,1) mod 4)` where `s = PERF_WORKLOAD_ROOT.derive("wl-spr-a/cel/l/f")`; its pixel `i` (0 ≤ i < 4096, row-major) has colour `draw_u64(s, 2+i)` with the low 24 bits as RGB and alpha 255. | 12 800 cels. Stored bytes 12 800 × 16 384 = 209 715 200 (200 MiB). Frame count 200 (timeline length 20 000 ms). |
| `WL-SPR-I` | As `WL-SPR-A` in Indexed mode with a 256-entry palette whose entry `k` (0 ≤ k < 256) is `draw_u64(s_pal, k)` with the low 24 bits as RGB, where `s_pal = PERF_WORKLOAD_ROOT.derive("wl-spr-i/palette")`, and entry 0 transparent. Tile pixel `i` of cel `(l, f)` has index `1 + draw_u64(s, 2 + i) mod 255`, with `s` as in `WL-SPR-A`. | Stored bytes 12 800 × 4 096 = 52 428 800 (50 MiB). |
| `WL-LRG` | One layer, one frame, sprite 4096 × 4096, RGBA. Tile `(i, j)` for `0 ≤ i, j < 64` is fully opaque. Its pixel `p` (0 ≤ p < 4096, row-major inside the tile) has colour `draw_u64(s_t, 2 + p)` with the low 24 bits as RGB and alpha 255, where `s_t = PERF_WORKLOAD_ROOT.derive("wl-lrg/tile/{i}/{j}")`. The tile coordinates `i, j` and the pixel index `p` are distinct names. | 4096 tiles. Stored bytes 67 108 864 (64 MiB). |
| `WL-STK` | Sprite cel 1024 × 1024, RGBA, empty. One stroke of 10 000 points: point `p_i`, `i = 0 … 9999`, is `(512 + 480·cos θ_i, 512 + 480·sin θ_i)` with `θ_i = 2π · 8 · i / 10000`, pressure 1.0, no jitter. Brush: round, diameter 16 px, hardness 100 %, opacity 255, simple paint ink. These parameters are the complete brush of the workload and are copied into each stroke payload (ADR-0452). | One `cmd:draw.stroke` (ASE) with 10 000 points. The stroke's touched-tile count is recorded in the manifest, not assumed. |
| `WL-STK-MAX` | Sprite cel 4096 × 4096, RGBA, empty. One stroke of 65 536 points (the limit of `limit.stroke_points_max`): point `p_i`, `i = 0 … 65535`, is `(2048 + 2000·cos θ_i, 2048 + 2000·sin θ_i)` with `θ_i = 2π · 64 · i / 65536`, pressure 1.0, no jitter. Brush: round, diameter 24 px, hardness 100 %, opacity 255, simple paint ink (65 536 × 452 = 29 622 272 mask cells, inside the 50 000 000 stamp-work limit, so the stroke is admitted). | One `cmd:draw.stroke` (ASE) with 65 536 points, the largest stroke the limits of `editor/pixel-editor/tools/stroke-model.md` §6 admit on this canvas. |
| `WL-TEXT-MAX` | A TrueType font file of 4 194 304 bytes (`limit.font_embedded_max`) with 20 000 glyphs (`limit.font_glyphs_max`), glyph `g` an outline of at most 4 000 points from `draw_u64(s_font, g)` with `s_font = PERF_WORKLOAD_ROOT.derive("text-font")`. Text of 4 096 scalar values `W` (`limit.text_chars_max`), size 24 px, box width 1 024 px, stroke width 4 px, antialias and ligatures on. | The font parse, then one `cmd:draw.text` (ASE) with that text. The layout area is recorded in the manifest and is at most `limit.text_area_max`. |
| `WL-CHK-S` | One document of 400 assets of 100 nodes each (40 000 nodes), two resident branches `main` and `other` whose heads differ in the name of one node. | The checkout of `other` and back, human actor. |
| `WL-CHK-L` | As `WL-CHK-S` with 4 000 assets of 100 nodes each (400 000 nodes, 10 times `WL-CHK-S`; inside `limit.data_assets_per_document_max`). | The same checkouts. |
| `WL-UNDO-100` | `WL-STK`'s cel, then 100 strokes, stroke `k` with 1000 points: centre `(512 + 300·cos(k·2π/100), 512 + 300·sin(k·2π/100))`, radius 100, same brush. | History length `H = 100`, which is the default undo limit of ADR-0499. |
| `WL-UNDO-1000` | As `WL-UNDO-100` with 1000 strokes of 100 points each, centres `(512 + 300·cos(k·2π/1000), …)`, radius 100. | `H = 1000` (stress). |
| `WL-MCP` | `WL-SPR-A` with one transaction `cmd:txn.apply` of exactly 4096 sub-commands in this order: 2048 × `cmd:draw.stroke` (4 points each, layer `k mod 64`, frame `k mod 200`, its points `j` (0 ≤ j < 4) are `(draw_u64(s, 2j) mod 1024, draw_u64(s, 2j + 1) mod 1024)` with `s = PERF_WORKLOAD_ROOT.derive("wl-mcp/stroke/k")`, pressure 1.0, and the brush of `WL-STK`), then 1024 × `cmd:layer.set_properties` (layer `k mod 64`, toggling visibility on odd `k`), then 1024 × `cmd:frame.set_duration` (frame `k mod 200`, duration `100 + (k mod 50)` ms). | `TXN_COMMANDS_MAX = 4096` (ARCH), the maximum the contract allows. Payload size is recorded and must be at most `MAX_COMMAND_PAYLOAD_BYTES`. |
| `WL-DAB-LRG` | `WL-SPR-A` with 30 round dabs of diameter 256 px at zoom 4. Dab `k` (0 ≤ k < 30) is centred at `(draw_u64(s_k, 0) mod 256, draw_u64(s_k, 1) mod 256)` with `s_k = PERF_WORKLOAD_ROOT.derive("wl-dab-lrg/dab/{k}")`, hardness 100 %, opacity 255. Each dab is one pointer down, one sample and one pointer up, so it is one stroke of one point committed on release. | Each dab touches at most 25 tiles (`(256 / 64 + 1)²`), so each commit takes the job path (`input-to-photon.md` §2, `JobKind::FlattenTiles`). |
| `WL-DAB-SPR` | `WL-SPR-A` with 1000 round dabs of diameter 16 px at zoom 4, hardness 100 %, opacity 255, the brush of `WL-STK`. Dab `k` (0 ≤ k < 1000) is one pointer sample at canvas position `(64 · (1 + draw_u64(s_k, 0) mod 3), 64 · (1 + draw_u64(s_k, 1) mod 3))` with `s_k = PERF_WORKLOAD_ROOT.derive("wl-dab-spr/dab/{k}")`, pressure 1.0, mouse kind. The positions are tile corners, so the 16 px span `[x − 8, x + 8)` straddles one tile boundary on each axis. | Every dab touches exactly 4 tiles, which is `INLINE_FLATTEN_TILES_MAX`, so every dab takes the inline path. Used by AC-PERF-011.1, AC-PERF-049.1, AC-PERF-051.1 and AC-PERF-051.2. |
| `WL-STK-MAX` | `WL-STK`'s cel and brush, with one stroke of 65 536 points: point `p_i`, `i = 0 … 65535`, is `(512 + 480·cos θ_i, 512 + 480·sin θ_i)` with `θ_i = 2π · 8 · i / 65536`, pressure 1.0. The largest stroke that `cmd:draw.stroke` admits (`stroke-model.md` §6). | 65 536 points, above `STROKE_INLINE_POINTS_MAX`, so the commit is a `JobKind::StrokeCommit` (`techniques-incremental.md` §4). |
| `WL-STK-LIM` | `WL-STK`'s cel, with one stroke whose stamp work is the largest admitted: brush round, diameter 256 px (`limit.brush_dim_max`, `brushes.md` §2), hardness 100 %, opacity 255, simple paint ink; point `p_i`, `i = 0 … K - 1`, is `(512 + 480·cos θ_i, 512 + 480·sin θ_i)` with `θ_i = 2π · 8 · i / K`, pressure 1.0, no jitter. `K` is the largest integer in `1 … limit.stroke_points_max` (65 536) for which the stamp work `draw.stamp_work` of the stroke (`stroke-model.md` §4 step 6) does not exceed `limit.stamp_cells_max` (50 000 000 mask cells visited). | One `cmd:draw.stroke` (ASE). The value of `K`, the stamp work of that stroke and the stroke's touched-tile count are recorded in the manifest, not assumed; one more point than `K` would give `err:draw.work_limit_exceeded`. `K` is defined by the limit and the brush, not by a hand-written constant, because the stamp count of the 256 px disk (`M(Round, 256)`, `brushes.md` §3.5) is a result of the rasteriser. |
| `WL-ROT-MAX` | One layer, 4 frames, sprite 256 × 256 (`ROTSPRITE_MAX_SIDE`), RGBA. Cel `f` (0 ≤ f < 4, `ROTSPRITE_MAX_CELS`) covers the whole sprite and is fully opaque: its pixel `p` (0 ≤ p < 65 536, row-major) has colour `draw_u64(s, p)` with the low 24 bits as RGB and alpha 255, where `s = PERF_WORKLOAD_ROOT.derive("wl-rot-max/cel/f")`. The operation is one `cmd:transform.apply` with scope all 4 cels, `ops = [Rotate { angle: π / 4 }]` (45 degrees), `method = RotSprite`, pivot the centre of the scope bounds. | 4 cels of 256 × 256 pixels, 262 144 stored pixels; the largest RotSprite scope admitted inline (`performance/budgets.md` rows `ROTSPRITE_MAX_CELS`, `ROTSPRITE_MAX_SIDE`; `transform.md` §4). |
| `WL-FOR-S` | The forest inputs of §3.2 with the counts 200 trees, 600 bushes, 100 rocks and 0 field patches. | 900 objects. |
| `WL-FOR-M` | The forest inputs of §3.2 with the counts 2000 trees, 6000 bushes, 1000 rocks and 16 field patches. | 9000 objects, 16 field patches. |
| `WL-FOR-L` | The forest inputs of §3.2 with the counts 20 000 trees, 60 000 bushes, 10 000 rocks and 64 field patches. | 90 000 objects (below `MAX_SCENE_OBJECTS = 100 000`, ENV), 64 field patches. Per instance set at most 65 536 (`MAX_INSTANCES_PER_SET`). |
| `WL-GEN` | Generator graph with 1000 nodes in 20 layers of 50. Layer 0: 50 `Constant` nodes with value `k / 8` (exact binary fraction). Node `(l, j)`, `l ≥ 1`, draws from `s = PERF_WORKLOAD_ROOT.derive("wl-gen/l/j")`: two operands `(l−1, draw_u64(s,0) mod 50)` and `(l−1, draw_u64(s,1) mod 50)`, operation `ops[draw_u64(s,2) mod 4]` with `ops = [add, sub, min, max]` on `Scalar` operands (SYN `synthesis/language/types.md` §7). Every value is then a finite sum, difference or extremum of finite values, and its magnitude is at most `6.125 · 2^19` (about 3.2 · 10^6), so the evaluation returns a finite value and no `GenError`. Output: the node of layer 19, index 0; the manifest records its hash and `error_free = true`. | 1000 nodes; `MAX_WORK_UNITS` (SYN) is not reached. |
| `WL-GEN-EDIT` | `WL-GEN` with node `(0, 0)` changed from `0` to `0.5` (one leaf parameter). | Downstream closure of the edit is measured and recorded. |
| `WL-LIB` | One document with 1000 assets. Asset `a` (0 ≤ a < 1000) is a tree of 50 nodes: one root and 49 children. Child `c` has translation `(draw_u64(s,3c) mod 1024, draw_u64(s,3c+1) mod 1024, draw_u64(s,3c+2) mod 1024) / 1024` metres, with `s = PERF_WORKLOAD_ROOT.derive("wl-lib/asset/a")`, and a box geometry of extents `(1 + draw_u64(s,150+c) mod 8) / 16` metres on each axis. | 50 000 nodes in total; each asset far below `MAX_NODES_PER_ASSET`. |
| `WL-CMP` | Asset `#0` of `WL-LIB` compiled with the project default export profile, cold (no derived entries). The full `WL-LIB` compiled cold, then once more warm. | Compiles are `JobKind::Compile` jobs (ARCH). |
| `WL-VIEW` | Viewport of 1920 × 1080 physical pixels, scale factor 1.0, showing `WL-SPR-A` at zoom 4 (and at zoom 1 and zoom 8 for the zoom sweep). For the forest workloads the view is the dimetric camera (ADR-0410) at position `(128 m, 40 m, 0 m)` looking at `(128 m, 0 m, 128 m)`, zoom 1. | Frame timing per `measurement.md` §3. |
| `WL-CAN-256` | Canonical flatten of frame 0 of `WL-SPR-A` (256 × 256, all 64 layers). | Exact canonical output, zoom 1 (ADR-0414). |
| `WL-CAN-VIEW` | Canonical render of `WL-FOR-M` at 1920 × 1080, one frame, the same view as `WL-VIEW`. | Run as `JobKind::CanonicalRender`. It is also the reference input of `JobKind::RevisionRenderDiff` (ADR-1070, persistence/diff-merge.md): the pair of canonical renders of this view, one of the `from` revision and one of the `to` revision, each 1920 × 1080. The unit is one pixel index of one view, read from both renders, so one view is 2 073 600 units, compared in two steps of at most 2^20 units. The unit count does not depend on pixel content, so the two renders of the pair may be equal. It is the reference input of `PixelDiffCount` and `ArtConstraintCheck` too (ADR-1070). |
| `WL-ASSET-MAX` | One asset whose tree has exactly 65 536 nodes: a root with 255 children, each child with 256 children, no further descendants. | `MAX_NODES_PER_ASSET = 65 536` exactly; depth 2 ≤ `MAX_TREE_DEPTH`. Used by DATA's validate and world-transform budgets. |
| `WL-PHY-A`, `WL-PHY-B` | Scene A (vegetation) as defined in `physics/tests.md` TEST-PHY-050, and Scene B (65 536 particles, 262 144 constraints, 1024 colliders) as defined in `physics/performance.md` §4. | Defined by PHY; PERF only measures them. |
| `WL-RIG-AUTO` | One skeleton of 64 bones in a chain on the x axis: bone `b` (0 ≤ b < 64) has head `(b / 64, 0, 0)` m and tail `((b + 1) / 64, 0, 0)` m, bone `b + 1` parented to bone `b`. One mesh of exactly `RIG_AUTO_WEIGHT_MAX_VERTICES` (262 144) vertices on a grid: vertex `(i, j)`, 0 ≤ i, j < 512, at `(i / 512, 0, j / 512)` m, with two triangles per cell `(i, j)` for 0 ≤ i, j < 511 (triangles `(v(i,j), v(i+1,j), v(i,j+1))` and `(v(i+1,j), v(i+1,j+1), v(i,j+1))`). Auto weights of `cmd:skin.auto_weights` with the falloff of RIG. | Largest input that `cmd:skin.auto_weights` admits, inline and as a job (rigging/generation.md §3.2); `MAX_MESH_VERTICES` is refused before any job exists, so it is not a reference input. Triangles `2 · 511 · 511` = 522 242, below `MAX_MESH_TRIANGLES` (2 097 152). Undirected edges `E` = 784 385 (`511 · 512` horizontal, `512 · 511` vertical, `511 · 511` diagonal). Units of `RigAutoWeights` (rigging/generation.md §3.3, one vertex-bone pair each): `64 · (2 · 262 144 + 2 · 784 385)` = 133 955 712 units, in steps of at most 2^20. Used by `RigAutoWeights` (ADR-1070). |
| `WL-ANI-BAKE` | Two cases of one clip each. Every channel `c` has the procedural source `sin(2π · 2 t)` for time `t` in seconds (libm, contracts §10 rule 3), baked at `R = 1000` samples per second with the sample times of animation/drivers.md §3.2, where `t_N = D`, so nothing is appended. **Case A, `reduce` true:** `D = 8 191 000` µs, `N = 8 191`, `M = 8 192`, `C = 1 024` channels, `tolerance = 2^-10`. **Case B, `reduce` false:** `D = 65 535 000` µs, `N = 65 535`, `M = 65 536`, `C = 16` channels. | Case A is the largest bake that the gate admits (animation/limits.md §5, reduce-true row). Units of `AnimBake` (ADR-1070): `U_b = M × C` = 8 388 608 sample evaluations, in steps of `M` = 8 192 per channel. Units of `CurveSimplify` (ADR-1070): `U_r` = 1 024 × 33 542 145 = 34 347 156 480, the per-channel bound of curves.md §6.2 summed over the channels, reached only in the worst case; the counted units are recorded and must not exceed that bound. Case B is the largest reduce-false bake that the commit admits (animation/limits.md §5, reduce-false row, `MAX_KEYS_PER_CLIP`): `U_b` = 16 × 65 536 = 1 048 576, in steps of 65 536 per channel, and `U_r` = 0. Used by `AnimBake` (ADR-1070, reference inputs as amended by ADR-1074) and, in Case A, `CurveSimplify`. |
| `WL-ANI-CURVE` | One channel of `MAX_SIMPLIFY_POINTS` (8 192) keys at times `k` µs for 0 ≤ k < 8 192, values `draw_u64(s, k) mod 2^20` divided by 2^20, with tolerance 2^-10, `s = PERF_WORKLOAD_ROOT.derive("wl-ani-curve/keys")`. | `n = 8 192`, the largest point count that `cmd:curve.simplify` admits (animation/curves.md §6, animation/limits.md §5, the `curve.simplify` row: `U_r` = 33 542 145, `U_b` = 0). Units of `CurveSimplify` (ADR-1070): one key point examined per inner-loop index. The bound is `(n − 2)(n − 1) / 2` = 33 542 145 units (curves.md §6.2), reached only in the worst case; the counted units of this workload are recorded and must not exceed that bound. Each popped range is at most `n − 2` = 8 190 units, within `JOB_STEP_BUDGET_UNITS`. Used by `CurveSimplify` (ADR-1070). |
| `WL-GEO-CHK` | One mesh that is a triangulated grid of 1024 × 1024 vertices, the largest count of `MAX_MESH_VERTICES` (1 048 576) that a grid of this shape admits: vertex `(i, j)`, 0 ≤ i, j < 1024, at `(i / 1024, 0, j / 1024)` m, with two triangles per cell `(i, j)` for 0 ≤ i, j < 1023, as in `WL-RIG-AUTO`, class `Surface`. `GeometryJob::CheckMesh` of this mesh (`geometry/commands.md` section 5). | 1023 · 1023 cells, `2 · 1023 · 1023` = 2 093 058 triangles, below `MAX_MESH_TRIANGLES` (2 097 152). Units of `Geometry` (`techniques-incremental.md` section 4, ADR-1085): triangle pass 2 093 058 (one per triangle), V1 and R 1 048 576 each (one per vertex), C 1 048 576 placements and 0 pair tests (the vertices are at least 1/1024 m apart, far above the cell size `GEO_EPS_POS` = 1e-9 m), F 6 279 174 (3 × 2 093 058 pairs), Sort 0 (the mesh has no issue: every triangle has area 2^-21 m² or more, above `GEO_EPS_AREA`); 11 517 960 units in all, in steps of at most 2^20. |
| `WL-GEO-SUB` | One mesh that is a triangulated grid of 512 × 512 vertices (vertex `(i, j)`, 0 ≤ i, j < 512, at `(i / 512, 0, j / 512)` m, two triangles per cell, class `Surface`), and `cmd:geometry.subdivide` with `levels` = 1 and Loop mode applied to it as `GeometryJob::Command` (`geometry/commands.md` section 5). | 511 · 511 cells, `2 · 511²` = 522 242 triangles and 262 144 vertices in; the result has `(2 · 511 + 1)²` = 1 046 529 vertices (at most `MAX_MESH_VERTICES`) and `8 · 511²` = 2 088 968 triangles (at most `MAX_MESH_TRIANGLES`), above `MAX_COMMAND_GEOMETRY_TRIANGLES`, so it runs as a job. Units of `Command`: one result triangle, 2 088 968 units in two steps of 1 048 576 and 1 040 392. |
| `WL-GEO-TRI` | One polygon of `MAX_TRIANGULATION_VERTICES` (1 024) vertices without holes: vertex `k`, 0 ≤ k < 1024, at `(cos(2π k / 1024), sin(2π k / 1024))` m (libm, contracts §10 rule 3), counter-clockwise, as `GeometryJob::Triangulate` (`geometry/commands.md` section 5). | N = 1 024, strictly convex, 1 022 output triangles. Units of `Triangulate`: the initial classification of step 4 is 1 024 orient classifications and 1 024 · 1 021 containment tests, 1 046 528 units, at most 2^20; the total is recomputed by the separate counter of AC-PERF-045.2. |
| `WL-GEO-BVH` | One mesh that is a triangulated grid of 1025 × 513 vertices (vertex `(i, j)`, 0 ≤ i < 1025, 0 ≤ j < 513, at `(i / 1024, 0, j / 1024)` m, two triangles per cell), as `GeometryJob::BuildBvh` (`geometry/commands.md` section 5). | 1024 · 512 cells, `2 · 1024 · 512` = 1 048 576 triangles = `MAX_BVH_TRIANGLES`, and 525 825 vertices. Units of `BuildBvh`: each of the root's passes (2a, 2c, 2f) is 1 048 576 units, so each is one step at most; the total is recomputed by the separate counter. |
| `WL-PACK-A` | A pack written by `eidovra-workloads` through PER's store writer with 1 000 000 `Object` records. Record `k` (0 ≤ k < 1 000 000) has `object_bytes` of 212 bytes, an opaque envelope whose byte `j` (0 ≤ j < 212) is the low byte of `draw_u64(s_k, j)`, with `s_k = PERF_WORKLOAD_ROOT.derive("wl-pack-a/object/{k}")`. Its `Object` payload is `hash || object_bytes` (`persistence/pack-format.md` §4.1), where `hash` is the plain content hash `blake3::hash(object_bytes)` (rulings-r1 R3.1), so the payload is 244 bytes. The scan does not decode payloads (`persistence/pack-format.md` §7). | Each record occupies 24 + 244 + 32 = 300 bytes (`pack-format.md` §3), so the file is 300 000 000 bytes plus the 64-byte file header of §2, which is 300 000 064 bytes (about 286 MiB). The manifest records the file length. |
| `WL-OPEN-HIST` | Two documents `D0` and `D1` in one project, each checked out on its own branch with 100 undoable revisions in its first-parent chain. Revision `k` of each document is one stroke of `WL-UNDO-100`'s brush, stroke `k` with centre `(512 + 300·cos(k·2π/100), 512 + 300·sin(k·2π/100))` and radius 100, on the cel of that document; each revision changes one document. Undo limit 100. | 200 revisions in total; `DAG_WALK_MAX` = 4 096 bounds the walk (`persistence/revisions-branches.md` §11). |
| `WL-EMPTY` | The application in its initial state with no project open: `AppState::initial` of the release build, with zero projects, zero documents and zero assets. The native run is one process launch, the browser run is one navigation with the module in the HTTP cache. The query round trip of AC-PERF-028.3 is measured on this state with the localhost MCP transport listening (`qry:app.status`). | 0 projects, 0 documents, 0 assets. Family `Application`. |
| `WL-BUNDLE` | The release browser build as served: the wasm module and every bootstrap asset, each compressed with gzip at level 9. | The byte count of the compressed files in total (AC-PERF-026.1). Family `Application`. |
| `WL-UI-PALETTE-SEARCH` | A command registry of 1500 entries, entry `k` (0 ≤ k < 1500) titled by three words, word `j` (0 ≤ j < 3) being `w` followed by the decimal of `draw_u64(s_k, j) mod 512`, with `s_k = PERF_WORKLOAD_ROOT.derive("wl-ui-palette-search/entry/k")`; and 500 queries, query `q` (0 ≤ q < 500) of `1 + draw_u64(s_q, 0) mod 8` tokens, token `t` being the prefix of length `1 + draw_u64(s_q, 1 + 3t) mod 3` of word `draw_u64(s_q, 2 + 3t) mod 3` of entry `draw_u64(s_q, 3 + 3t) mod 1500`, with `s_q = PERF_WORKLOAD_ROOT.derive("wl-ui-palette-search/query/q")`. Each query is one `qry:ui.palette_search`. | 1500 entries, 500 queries. Family `Application`. Used by AC-UI-065.1. |
| `WL-UI-POINTER` | A scene of 1000 objects, object `k` (0 ≤ k < 1000) a box at `(draw_u64(s_k, 0) mod 1024, 0, draw_u64(s_k, 1) mod 1024) / 16` m with `s_k = PERF_WORKLOAD_ROOT.derive("wl-ui-pointer/object/k")`, in a viewport as `WL-VIEW`, and 10 000 scripted pointer events, event `i` (0 ≤ i < 10 000) at the physical position `(draw_u64(s_i, 0) mod 1920, draw_u64(s_i, 1) mod 1080)` with `s_i = PERF_WORKLOAD_ROOT.derive("wl-ui-pointer/event/i")`: a press when `i mod 100 = 0`, a release when `i mod 100 = 99` and a move otherwise, so that a press on a body is followed by 98 moves of a streamed body drag. One event per frame; the run is made twice, with a frame rate of 60 Hz and of 120 Hz. | 1000 objects, 10 000 events per run, two runs. Family `Viewport`. Used by AC-UI-557.1 and AC-UI-557.2. |
| `WL-TREE-10K` | A tree control of 10 000 visible rows, row `r` (0 ≤ r < 10 000) titled `Row r`, rows 20 px high, in a viewport of 20 rows (400 px); the scroll position takes every integer row offset 0 ≤ p ≤ 9980. | 10 000 rows, 9981 scroll positions. Family `Application`. Used by AC-UI-210.4. |
| `WL-LIST-64K` | A list of 65 536 rows, row `r` (0 ≤ r < 65 536) titled `Object r+1`, rows 20 px high, in a viewport 400 px tall, scrolled from the first row to the last row; for the scene hierarchy the rows are the objects of a scene of 65 536 objects in the scene's order, served in pages of `QUERY_PAGE_ROWS_MAX` (512) rows. | 65 536 rows, 128 pages. Family `Application`. Used by AC-UI-309.1 and AC-UI-331.1. |
| `WL-UI-PLAY-BROWSER` | The physics experimentation workspace in the browser build with a built sandbox at the play rate of 120 steps per second. Run A: play for 60 frames at 60 Hz. Run B: play with the frames stalled while the play clock advances 1 s, then the following frames. | Run A advances at most 480 steps and at most 8 per frame; run B reaches `floor(1 s × 120)` = 120 steps. Family `Physics`. Used by AC-UI-727.1. |
| `WL-TILE-L`, `WL-CAT-L`, `WL-DEP-L`, `WL-HIST-L`, `WL-EXT-L` | The five scene-slice workloads (tile layer of 4 194 304 cells, asset catalog, project dependency graph, asset history, external files), defined by the formulas of `environments/performance.md` §6; PERF owns their budgets and the AC blocks of the cited files give the current values (WG-6849 integration, request CR-PERF-scene-1) |

Notes on the table:

- All counts in `Size` are recomputed from the formula by `eidovra-workloads` and must equal the manifest count; a mismatch is a fixture bug and fails the workload before any measurement.
- The forest scatter densities are inputs to ENV's rule language. The accepted counts are what the formula produces; the targets in the table are the counts the rules are tuned to reach, and the manifest records the accepted counts as the authority.
- `WL-STK` and `WL-UNDO-*` use the same brush body, copied into each stroke payload (ADR-0452), so the payload size of each stroke is a function of its point count only.

### 3.1 Elements outside version 1

Flowers, individual grass blades, water, atmospheric effects and interactive creatures are not measured by any workload of this file. The ENV scatter rules and `InstanceSet` catalogue define no instance record for them, and the PHY field tier (128 × 128 cells, field patches) is a physical field, not ground cover, so field patches are not a grass workload. A budget for any of these needs a new workload id and a formula (ADR-1051).

### 3.2 Forest inputs (`WL-FOR-S`, `WL-FOR-M`, `WL-FOR-L`)

Every length is in metres, every angle is an exact rational multiple of π used with `libm` `sin` and `cos`
(contracts §10 rule 3), and `sqrt` is IEEE correctly rounded. The three forest workloads share the terrain,
the assets and the rule parameters below and differ only in their counts.

- **Terrain** `WL-FOR-TERRAIN`: origin `(0, 0)`, extent 256 × 256 m, 512 × 512 samples at spacing 0.5 m. Sample
  `(i, j)`, `0 ≤ i, j < 512`, is at `x = 0.5 i`, `z = 0.5 j` and has height `h = 4 · sin(2π x / 64) · cos(2π z / 64)`.
- **Biomes**: four, by quadrant. Biome index `b(x, z) = 2 · [x ≥ 128] + [z ≥ 128]`, the builder creates
  four ENV biome definitions with the ids `wl-for-biome-0` to `wl-for-biome-3` (ENV `scatter.md` biome references), one per
  quadrant index. Every rule of this section lists all four biomes and no other.
- **`TREE-REF`** (200 nodes, radius 0.05 m unless stated). Trunk nodes `T_t` for `0 ≤ t < 20` at
  `(0, 0.25 t, 0)`, radius 0.1 m. Branch nodes `B_{b,k}` for `0 ≤ b < 20`, `1 ≤ k ≤ 9` at
  `(0, 0.25 b, 0) + 0.1 k · (cos θ_b, 0.5, sin θ_b)` with `θ_b = 2π b / 20`. Total 20 + 180 = 200.
- **`BUSH-REF`** (40 nodes, radius 0.04 m). Node `q`, `0 ≤ q < 40`, at `0.4 · (r_q cos(g q), y_q, r_q sin(g q))`
  with `y_q = 1 − 2 (q + 0.5) / 40`, `r_q = sqrt(1 − y_q²)` and the golden angle `g = 2.399963229728653`.
- **`ROCK-REF`** (12 nodes, radius 0.06 m). Node `r`, `0 ≤ r < 12`, at `(0.3 cos(2π r / 12), 0.15 sin(2π · 3 r / 12), 0.3 sin(2π r / 12))`.
- **Scatter rules** (ENV `scatter.md`), one per asset, with scene seed `PERF_WORKLOAD_ROOT` and stream keys
  `wl-for/tree`, `wl-for/bush`, `wl-for/rock`: `min_distance_m` 0.9 for trees and rocks and 0.5 for bushes;
  `density_per_m2` equal to the rule's target count divided by 65 536 m² (the terrain area); no `density_field`,
  no cluster, no exclusion, no environmental filter, `allow_submerged` false. Each rule satisfies
  `density_per_m2 · π · min_distance_m² ≤ 1` (ENV REQ-ENV-041) for every forest workload: the largest product is
  0.7770 (trees, `WL-FOR-L`) and 0.7190 (bushes, `WL-FOR-L`).
- **Targets** (the counts the rules are tuned to reach, and the counts AC-PERF-003.2 checks): trees, bushes and
  rocks as in the catalogue of §3; field patches of 128 × 128 cells of 0.5 m, patch `p` with lower corner
  `(0.5 · (draw_u64(s_f, 2p) mod 256), 0.5 · (draw_u64(s_f, 2p + 1) mod 256))` m, `s_f = PERF_WORKLOAD_ROOT.derive("wl-for/patch")`,
  patches may overlap, and no patch for `WL-FOR-S`.
- The accepted counts are the counts ENV's rule produces from these inputs. The manifest records them as the
  authority (§2), and AC-PERF-003.2 requires each accepted count to lie within 10 % of its target.

## 4. Requirements

### REQ-PERF-003 — Workloads are reproducible from their formulas
- **Statement:** Building a reference workload twice, on any supported platform, yields the same canonical encoding and the same content hash.
- **Priority:** must

#### AC-PERF-003.1 — Same hash on repeated builds
- **Criterion:** Each workload of the replay set, which is the 14 workloads `WL-SPR-A`, `WL-SPR-I`, `WL-LRG`, `WL-STK`, `WL-UNDO-100`, `WL-MCP`, `WL-DAB-LRG`, `WL-FOR-S`, `WL-GEN`, `WL-LIB`, `WL-CAN-256`, `WL-ASSET-MAX`, `WL-RIG-AUTO` and `WL-ANI-CURVE` of section 3, is built 3 times on `HW-A` and once on `HW-C-GPU`; all four builds have an identical `content_hash`. Zero differences over the 14 workloads (56 builds). A catalogue workload outside this set is not replayed by this criterion; its manifest is recorded at its first budget run (section 2).
- **Verification:** replay (TEST-PERF-004)
- **Class:** exact

```test
kind := replay.
given := [workloads(["WL-SPR-A", "WL-SPR-I", "WL-LRG", "WL-STK", "WL-UNDO-100", "WL-MCP", "WL-DAB-LRG", "WL-FOR-S", "WL-GEN", "WL-LIB", "WL-CAN-256", "WL-ASSET-MAX", "WL-RIG-AUTO", "WL-ANI-CURVE"])].
do := [build_workload(3, "HW-A"), build_workload(1, "HW-C-GPU")].
expect := [content_hash_differences == 0, builds == 56].
```

#### AC-PERF-003.2 — Counts equal the table
- **Criterion:** For each workload of the replay set of AC-PERF-003.1, every named count in the manifest equals the value stated in section 3 (cels, tiles, strokes, nodes, objects, commands). For `WL-FOR-S`, `WL-FOR-M` and `WL-FOR-L`, the accepted trees, bushes and rocks are each within 10 % of the target of section 3 and equal the manifest, and the field patch count equals the target exactly (0, 16 and 64). Zero mismatches.
- **Verification:** unit (TEST-PERF-004)
- **Class:** exact

```formal
statement := all(W, perf.replay_workload, holds(perf.counts_equal_table(W)))
    & all(W, perf.forest_workload,
        holds(perf.accepted_within_ten_percent(W) and perf.accepted_equal_manifest(W)
              and perf.field_patch_count(W) == perf.field_patch_target(W))).
evidence := [exhaustive, exhaustive].
```

### REQ-PERF-004 — A run uses only a matching manifest
- **Statement:** The harness refuses to measure a workload whose built manifest differs from the manifest recorded for that workload id, and a manifest change requires a new workload id.
- **Priority:** must

#### AC-PERF-004.1 — Mismatched manifest refuses the run
- **Criterion:** For 10 injected fixture changes (one count or one byte of content each), the harness refuses the run in 10 of 10 cases and emits no timing record.
- **Verification:** unit (TEST-PERF-004)
- **Class:** exact

```formal
statement := all(F, perf.injected_fixture_change,
        holds(perf.run_refused(F) and perf.timing_records(F) == [])).
evidence := exhaustive.
```

### REQ-PERF-005 — Workload sizes are the stated sizes
- **Statement:** The stored byte sizes of the sprite, large-image and stroke workloads are exactly the values of section 3.
- **Priority:** must

#### AC-PERF-005.1 — Stored tile bytes
- **Criterion:** `WL-SPR-A` stores 209 715 200 tile bytes, `WL-SPR-I` 52 428 800, `WL-LRG` 67 108 864. Measured as the sum of `Tile` payload lengths in the built raster. Zero differences.
- **Verification:** unit (TEST-PERF-004)
- **Class:** exact

```formal
statement := holds(perf.tile_bytes("WL-SPR-A") == 209715200
        and perf.tile_bytes("WL-SPR-I") == 52428800
        and perf.tile_bytes("WL-LRG") == 67108864).
evidence := concrete.
```

## 5. Invariants

### INV-PERF-002 — Workloads never bypass the domain
- **Statement:** Every reference workload is constructed by domain constructors and commands (`cmd:` and the `eidovra-workloads` builders over domain types); no workload is loaded from a file the harness can edit.
- **Verification:** static-analysis (TEST-PERF-004)

```formal
statement := all(W, perf.reference_workload,
        holds(perf.built_by_domain_constructors(W) and (\+ perf.loaded_from_editable_file(W)))).
evidence := static("static analysis of how the reference workloads are built").
```

## 6. Error behaviour

- A workload whose formula cannot be built within the limits of the owners (for example a forest rule that exceeds `MAX_CANDIDATES_PER_TILE`) is a fixture failure: the fixture builder returns the owner's typed error, the harness reports `fixture_failed` with that error code and runs no timing for that workload.
- A command of `WL-MCP` that returns an error in the built transaction is a fixture failure, not a benchmark result.

## 7. Edge cases

- `WL-UNDO-100` strokes that land on already-covered pixels still create one undo entry each; their cost is measured, not skipped.
- A stroke of `WL-STK` that touches a tile at the canvas border clips to the canvas (ASE clip rule), which changes the touched-tile count and is recorded in the manifest.
- `WL-FOR-L` at a scene extent beyond `MAX_SCENE_EXTENT_M` (ENV) is impossible by construction: the terrain is 256 m.

## 8. Platform considerations

- The formulas use only integer arithmetic, `draw_u64` and `libm`, so the same workload is built bit-identically on native x86-64, native aarch64 and wasm32 (contracts §10).
- Browser runs use the same formulas. The fixture build for browser measurement runs on the browser's worker pool like any other job; its build time is not part of any budget.

## 9. Security considerations

Workloads contain no file paths, no network references and no user data. They are generated, so they cannot carry payloads from an untrusted source.

## 10. Interaction behaviour

Not applicable: workloads are measurement inputs. No user-facing behaviour depends on them.

## 11. Testing requirements

- TEST-PERF-004 (unit, replay, static-analysis): manifest counts, stored bytes, refusal on a mismatched manifest, and the no-backdoor rule.

## 12. Acceptance criteria

AC-PERF-003.1, AC-PERF-003.2, AC-PERF-004.1 and AC-PERF-005.1 (section 4).
