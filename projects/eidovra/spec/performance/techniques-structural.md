# Techniques: structural sharing, spatial indexing and chunking

Owner: PERF. Subsystem index: [index.md](index.md). Related: [techniques-incremental.md](techniques-incremental.md)
(memoization and jobs), [techniques-gpu.md](techniques-gpu.md) (GPU sharing and instancing).

This file says how the functional core keeps large documents cheap to change without mutating them. Every
technique here produces the same values as the naive form; only its cost changes (contracts §2, ADR-0009).
The owners of the containers (DATA, RAS, ENV, PHY, REN) define the types; PERF fixes the sharing rules,
the index exactness rules and the chunk sizes.

## 1. Sharing rules

Every large value in `AppState` is one of the following. A new large container must choose one of them
and say so in its owner's file; a container that copies its whole contents on each edit is not allowed
for any value with a `Large` bound in [workloads.md](workloads.md).

| Container | Owner | Sharing unit | Copy on write unit | Why |
|---|---|---|---|---|
| `imbl::OrdMap` / `OrdSet` / `Vector` in `ProjectState`, `Document`, `Asset`, `Sprite` | DATA, PXL | Map node (up to 64 entries) | Path from root to the changed entry | Node count per asset up to 65 536 (`MAX_NODES_PER_ASSET`) |
| `OrdMap<TileCoord, Arc<Tile>>` in `PixelBuffer` | RAS | `Arc<Tile>` payload of 64 × 64 pixels | One tile payload plus the map path | ADR-0350 |
| `Arc<[T]>` for mesh vertex, index and surface buffers | GEO | The whole buffer | The whole buffer is replaced when an edit changes it; unchanged buffers are shared | Meshes are edited by `VertexMap`-returning operations (ADR-0308) |
| `DerivedValue::Bytes(Arc<[u8]>)` | ARCH | The whole encoded value | Never written; values are immutable | `incremental-computation.md` §1 |
| Revision roots in the object store | PER | Content-addressed object | Never written; a revision is a root | ADR-0006 |
| `Vec` and `BTreeMap` local to one transition | any | Not shared | Built by the function, returned by value | contracts §2 rule 3 |

### REQ-PERF-040 — An edit copies only the payloads and map paths it changes
- **Statement:** A transition that changes `k` pixel tiles and `m` map entries allocates new storage for those `k` tiles and for the map path nodes of those `m` entries, and for nothing else of the project.
- **Priority:** must

#### AC-PERF-040.1 — Allocation count of one stroke
- **Criterion:** For 500 random strokes on a 1024 × 1024 cel, the number of newly allocated tile payloads equals the number of distinct tile coordinates the stroke writes (the transition's `touched` set, computed independently by the stroke's reference rasteriser), with zero differences.
- **Verification:** property (TEST-PERF-026)
- **Class:** exact

```formal
statement := all(S, perf.stroke_case_1024,
        holds(perf.new_tile_payloads(S) == array.len(perf.touched_reference(S)))).
evidence := sampled(gen.StrokeCase1024, 500).
```

#### AC-PERF-040.2 — Unchanged tiles keep identity
- **Criterion:** For 500 random strokes, every tile of the old buffer whose coordinate is not in `touched` is pointer-equal (`Arc::ptr_eq`) to the corresponding tile of the new buffer. Zero violations.
- **Verification:** property (TEST-PERF-026)
- **Class:** exact

```formal
statement := all(S, perf.stroke_case_1024,
        holds(array.all(perf.untouched_old_tiles(S), perf.pointer_equal_in_new(S)))).
evidence := sampled(gen.StrokeCase1024, 500).
```

#### AC-PERF-040.3 — Copy budget per tile
- **Criterion:** For `WL-STK` the bytes newly allocated by the commit, including the canonical payload that the boundary builds for the command, are at most `touched × 16 384 + path_nodes × node_size + payload_bytes` bytes, where `touched` is the touched-tile count recorded in the manifest, `path_nodes` the number of map nodes newly allocated on the copy paths of the changed entries (counted by the counting allocator), `node_size` the measured size of one `imbl` node (`memory.md` §2.1) and `payload_bytes` the canonical encoded size of the stroke payload, with zero exceedances over 20 commits.
- **Verification:** perf-regression (TEST-PERF-026)
- **Class:** exact

```test
kind := counted.
workload := "WL-STK".
unit := "allocated_byte_per_commit".
threshold := at_most(manifest_touched_tiles * 16384 + path_nodes * node_size + payload_bytes).
given := [commits(20), allocator("counting")].
runs := 20.
expect := [commits_over_bound == 0].
```

## 2. Spatial indexing

Every query that returns "the objects at a place" or "the objects in a region" is answered by an index
whose result equals the brute-force result. The table names the index of each query family; the owner
of the index defines its structure, and PERF fixes the exactness rule and the tie-break.

| Query family | Index | Owner | Structure fixed by |
|---|---|---|---|
| Pixel lookup, tile occupancy | Ordered map of tiles | RAS | ADR-0350 |
| Ray and closest point on a mesh | Binned SAH BVH, 16 bins, leaves of at most 4 triangles | GEO | ADR-0307 |
| Broad-phase pairs of colliders | Sweep and prune on X intervals | PHY | `physics/colliders.md` §3.2 |
| Scene picking, visible set, scatter neighbourhoods | Uniform grid of scene cells, indexed by `SpatialIndex` | ENV | `environments/spatial-lod.md` |
| Shadow and depth lookups | Direct array of texels | REN | ADR-0411 |

### REQ-PERF-041 — Indexed queries return the brute-force answer
- **Statement:** For every index of §2, the result of a query equals the result of the brute-force scan of the same data, with the same tie-break (the lowest identifier in key order among equal distances).
- **Priority:** must

#### AC-PERF-041.1 — Ray pick equals brute force
- **Criterion:** For 10 000 random rays against random meshes of 1 to 4096 triangles, the BVH hit (triangle, distance) equals the brute-force hit, with zero differences.
- **Verification:** property (TEST-PERF-027)
- **Class:** exact

```formal
statement := all(R, perf.ray_mesh_case,
        holds(perf.bvh_hit(R) == perf.brute_force_hit(R))).
evidence := sampled(gen.RayMeshCase, 10000).
```

#### AC-PERF-041.2 — Scene region query equals brute force
- **Criterion:** For 1000 random regions against `WL-FOR-M`, the `SpatialIndex` result set equals the result of a linear scan of the instance set, as a sorted list of keys, with zero differences.
- **Verification:** property (TEST-PERF-027)
- **Class:** exact

```formal
statement := all(R, perf.region_query_case,
        holds(perf.spatial_index_keys_sorted(R) == perf.linear_scan_keys_sorted(R))).
evidence := sampled(gen.RegionQueryCase, 1000).
```

#### AC-PERF-041.3 — Broad phase equals all-pairs
- **Criterion:** For 1000 random collider sets of 1 to 256 colliders, the sweep-and-prune candidate pairs, after the narrow-phase test, equal the all-pairs narrow-phase result, with zero differences.
- **Verification:** property (TEST-PERF-027)
- **Class:** exact

```formal
statement := all(C, perf.collider_set,
        holds(perf.sweep_prune_pairs_after_narrow(C) == perf.all_pairs_narrow_result(C))).
evidence := sampled(gen.ColliderSet, 1000).
```

### REQ-PERF-042 — Chunked evaluation equals whole evaluation
- **Statement:** Evaluating a value in chunks (raster stripes, scatter tiles, frame sets) gives the same bytes as evaluating it whole, for every chunking the owner defines.
- **Priority:** must

#### AC-PERF-042.1 — Canonical stripes equal the whole frame
- **Criterion:** For `WL-CAN-256` and for 50 random views of `WL-FOR-S`, the canonical render split into horizontal stripes of 64 raster rows is byte-identical to the whole-frame render, with zero differences. A stripe is the 64-row band step of REN's `CanonicalRender` job (`rendering/rasterization.md` section 7, `rendering/pipeline.md` section 1), run through the job adapter in stripe order; the test concatenates the outputs of the band steps in stripe order and compares them with the whole-frame output (ADR-1084, [_interfaces.md](_interfaces.md) Consumes).
- **Verification:** property (TEST-PERF-027)
- **Class:** exact

```formal
statement := holds(perf.stripe_render("WL-CAN-256") == perf.whole_frame_render("WL-CAN-256"))
    & all(V, perf.forest_view_s,
        holds(perf.stripe_render(V) == perf.whole_frame_render(V))).
evidence := [concrete, sampled(gen.ForestViewS, 50)].
```

#### AC-PERF-042.2 — Scatter tiles equal the full scatter
- **Criterion:** The per-tile results of ENV's scatter, unioned in tile order, equal the full scatter of `WL-FOR-M`, with zero differences (ENV `TEST-ENV-029` is the owner's proof; PERF measures it on the reference workload).
- **Verification:** replay (TEST-PERF-027)
- **Class:** exact

```test
kind := replay.
given := [workload("WL-FOR-M")].
do := [scatter_per_tile(), union_in_tile_order()].
expect := [differences == 0].
```

## 3. Chunk sizes

| Chunk | Size | Owner of the size | Reason |
|---|---|---|---|
| Raster tile | 64 × 64 pixels | RAS (ADR-0350) | Copy unit of structural sharing and upload unit of the atlas |
| Canonical render stripe | 64 raster rows, equal to one 64-row band of `rendering/rasterization.md` section 7 | PERF (this file), REN band | One stripe is one job step at most `JOB_STEP_BUDGET_UNITS` work units |
| Scatter tile | ENV `TileSize` (ENV `ChunkConfig`) | ENV | Scatter neighbourhood rule |
| Field patch | 128 × 128 cells | PHY tier, placed by ENV | `physics/performance.md` §3 |
| Generator reduction chunk | `CHUNK_LEN` = 1024 items | PERF ([parallelism.md](parallelism.md)) | Fixed reduction tree |

## 4. Invariants

### INV-PERF-005 — Sharing never changes a value
- **Statement:** For every value `v` built with sharing and the same value built by deep copy, the canonical encodings are identical; sharing is observable only through allocation counts and timings.
- **Verification:** property (TEST-PERF-026)

```formal
statement := all(V, perf.shared_value,
        holds(perf.canonical_encoding(perf.shared_build(V)) == perf.canonical_encoding(perf.deep_copy_build(V))
              and perf.observables_without_allocations_and_timings(perf.shared_build(V)) == perf.observables_without_allocations_and_timings(perf.deep_copy_build(V)))).
evidence := universal.
```

## 5. Error behaviour

- A query whose index cannot be built within its owner's limit (for example a mesh above `MAX_BVH_TRIANGLES`, GEO) returns the owner's limit error and is not answered by brute force silently, because brute force of an oversized mesh would exceed the bound of REQ-PERF-020.
- A chunk that exceeds `JOB_STEP_BUDGET_UNITS` is split further by its owner; a chunk is never truncated.

## 6. Edge cases

- A stroke that writes no tile (every pixel clipped away) allocates no tile payload and returns the input buffer by pointer.
- Two scatter tiles on the same boundary are both evaluated; the union is de-duplicated by key, which is the owner's rule.
- A query against an empty index returns the empty result without building the index.

## 7. Platform considerations

Sharing uses `Arc` and `imbl`; both are `Send` and `Sync` on native and on wasm32 with the same semantics (no nightly features, ADR-0005). No platform-specific allocator is assumed; the allocation counts of AC-PERF-040.1 are counted by the harness's counting allocator, which wraps the platform allocator on each target.

## 8. Security considerations

A chunk or index never reads outside its own owner's bounds: index construction uses the owner's limits (for example `MAX_NODES_PER_ASSET`, `MAX_BVH_TRIANGLES`), so a malicious input cannot force an unbounded index.

## 9. Interaction behaviour

Not applicable. The sharing and index rules are invisible to users except through the budgets of [budgets-interactive.md](budgets-interactive.md).

## 10. Testing requirements

- TEST-PERF-026 (property, perf-regression): allocation identity, copy budget and value equality of sharing (AC-PERF-040.1 to 040.3, INV-PERF-005).
- TEST-PERF-027 (property, replay): index exactness and chunk equality (AC-PERF-041.1 to 041.3, AC-PERF-042.1 to 042.2).

## 11. Acceptance criteria

AC-PERF-040.1 to 040.3, AC-PERF-041.1 to 041.3 and AC-PERF-042.1 to 042.2, as listed in §§1–2.
