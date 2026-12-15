# Tests: environment and scene synthesis

Owner: ENV. Each test names the acceptance criteria or invariants it verifies (`Verifies`) and its method. Tests of one
requirement may be split by method; every AC and INV of the area is verified by at least one test. Tests run on the
stacked change only (the coordinator runs suites; subagents run checks only, per the project rules). Property tests use
the seeds of `tests/fixtures/env/` (the fixture directory is an implementation artefact; the seeds below are the contract).

Under ADR-0015 the functional core of this area is authored as Noema definitions and emitted as Rust. The checks below
therefore have two parts: the properties of the definitions are checked by Noema's kernel and audit when they are
committed, and the emitted Rust is checked for agreement with Noema's reference machine on the same inputs. A "bit
equality" or "replay" method in this file means agreement between the emitted Rust (native and `wasm32-unknown-unknown`)
and the reference machine. Where the test names a Rust-level check, it is the shape of the emitted code, not a hand-written
implementation.

### TEST-ENV-001 — Scene lifecycle and naming

- **Verifies:** AC-ENV-001.1, AC-ENV-001.2
- **Method:** property (1 000 generated attempts; round trip on 1 000 scenes)

### TEST-ENV-002 — Extent range

- **Verifies:** AC-ENV-002.1
- **Method:** property (10 000 generated extents)

### TEST-ENV-003 — Explicit seed

- **Verifies:** AC-ENV-003.1
- **Method:** round trip on two machines' builds (byte equality of encoded scenes)

### TEST-ENV-004 — Validation after every write

- **Verifies:** AC-ENV-004.1, INV-ENV-001, INV-ENV-002, INV-ENV-003, INV-ENV-004
- **Method:** property (100 000 random command sequences; invariant check after each step)

### TEST-ENV-005 — Object identity and round trip

- **Verifies:** AC-ENV-005.1, AC-ENV-005.2
- **Method:** property (10 000 add, delete and duplicate sequences)

### TEST-ENV-006 — Transform validity

- **Verifies:** AC-ENV-006.1, INV-ENV-010
- **Method:** property (10 000 generated transforms)

### TEST-ENV-007 — Content reference resolution

- **Verifies:** AC-ENV-007.1, INV-ENV-011
- **Method:** property (unknown asset and unknown instance cases)

### TEST-ENV-008 — No-op updates

- **Verifies:** AC-ENV-008.1
- **Method:** property (content hash and revision count unchanged)

### TEST-ENV-009 — Duplication fields

- **Verifies:** AC-ENV-009.1
- **Method:** property (1 000 sources and offsets, f64 equality of translations)

### TEST-ENV-010 — Undo grain

- **Verifies:** AC-ENV-010.1
- **Method:** replay (1 000 random sequences, undo to start, counters not lowered)

### TEST-ENV-011 — Canonical encoding round trip

- **Verifies:** AC-ENV-011.1, INV-ENV-005
- **Method:** round-trip (10 000 generated scenes: `decode(encode(s)) == s`; byte-stable re-encoding of decodable inputs; malformed inputs give a decode error)

### TEST-ENV-012 — Noise reference values

- **Verifies:** AC-ENV-025.2
- **Method:** replay (4 096 reference points from a stored fixture; bit equality; native and wasm32)

### TEST-ENV-013 — Climate range and determinism

- **Verifies:** AC-ENV-025.1
- **Method:** property (100 000 points, 100 fields)

### TEST-ENV-020 — Single terrain and deletion

- **Verifies:** AC-ENV-020.1, AC-ENV-020.2
- **Method:** property

### TEST-ENV-021 — Grid and elevation validation

- **Verifies:** AC-ENV-021.1, AC-ENV-021.2
- **Method:** property (10 000 generated grids)

### TEST-ENV-022 — Generated grid identity with the grammar

- **Verifies:** AC-ENV-022.1
- **Method:** property (200 terrain-formation outputs, sample bit equality)

### TEST-ENV-023 — Terrain update classes

- **Verifies:** AC-ENV-023.1, AC-ENV-028.1
- **Method:** property (plans empty for layer-only changes; class selection for biome updates)

### TEST-ENV-024 — Bounded sculpting

- **Verifies:** AC-ENV-024.1
- **Method:** property (1 000 random rectangles, outside samples bit-equal)

### TEST-ENV-025 — Biome reference refusal

- **Verifies:** AC-ENV-026.1, AC-ENV-027.1
- **Method:** property

### TEST-ENV-026 — Terrain sampling exactness

- **Verifies:** AC-ENV-029.1, AC-ENV-029.2
- **Method:** property (bilinear bit equality against an independent implementation; numerical slope check on planes)

### TEST-ENV-027 — Single-tile invalidation

- **Verifies:** AC-ENV-044.1, AC-ENV-060.1
- **Method:** property (1 000 single-tile changes; recomputed set equals the 3 × 3 neighbourhood)

### TEST-ENV-028 — Seed change and tile size scope

- **Verifies:** AC-ENV-060.2, AC-ENV-061.1
- **Method:** property (every candidate key changes; terrain build keys unchanged)

### TEST-ENV-029 — Incremental equals full regeneration

- **Verifies:** AC-ENV-066.1, AC-ENV-049.1, AC-ENV-068.1
- **Method:** property (1 000 sequences of 20 edits; byte equality with a full run; empty and full cache agree)

### TEST-ENV-030 — Incremental spatial index equals rebuild

- **Verifies:** AC-ENV-076.1
- **Method:** property (1 000 edit sequences; every cell and `bounds` equal)

### TEST-ENV-031 — Instancing equivalence

- **Verifies:** AC-ENV-074.1, AC-ENV-075.1
- **Method:** golden-image (forest scene, 10 views, instance draws equal per-object draws); property for run splitting

### TEST-ENV-032 — Candidate generation (Bridson)

- **Verifies:** AC-ENV-045.1, AC-ENV-045.3
- **Method:** property (minimum spacing exact, squared test in `f64`); unit (instrumented run records every rejected attempt)

### TEST-ENV-033 — Candidate reproducibility

- **Verifies:** AC-ENV-045.2
- **Method:** replay (1 000 tiles, native and wasm32 bit equality)

### TEST-ENV-034 — Culling exactness

- **Verifies:** AC-ENV-073.1, AC-ENV-073.2
- **Method:** property (visible set equals brute force); golden-image (culled and unculled canonical renders equal, 50 scenes)

### TEST-ENV-035 — Cell queries and bounds

- **Verifies:** AC-ENV-070.1, AC-ENV-072.1, AC-ENV-079.1
- **Method:** property (brute-force cell set; containment of sampled surfaces; brute-force colliders)

### TEST-ENV-036 — Parallax offsets

- **Verifies:** AC-ENV-087.1
- **Method:** property (exact rational reference over the grid of factors and camera deltas); `camera_delta_px` checked against the rational reference over a grid of targets, `pixels_per_metre` and zoom values; a non-finite component or a delta that does not fit in `i32` is refused with `err:scene.camera_delta_invalid` (depth-render §3)

### TEST-ENV-037 — Density bound and feasibility

- **Verifies:** AC-ENV-041.1, AC-ENV-040.1
- **Method:** property (10 000 density and spacing pairs; stream key uniqueness)

### TEST-ENV-038 — Stream independence per tile

- **Verifies:** AC-ENV-042.1
- **Method:** property (1 000 scenes, changes in one tile leave others bit-equal)

### TEST-ENV-039 — Rule update classes

- **Verifies:** AC-ENV-043.1
- **Method:** property

### TEST-ENV-040 — Rule creation paths

- **Verifies:** AC-ENV-040.1, AC-ENV-040.2
- **Method:** round-trip (1 000 creations with `StreamKeyValue::Default`: the stored key equals the lowercase id text of the created rule, and the rule's candidates equal those of a rule created with the same explicit key; delete with overrides and undo). No placeholder rename is used (DEF-ENV-R1-009).

### TEST-ENV-041 — Density nominal behaviour

- **Verifies:** AC-ENV-046.1, AC-ENV-046.2
- **Method:** numerical (200 rules, 50 tiles each; the upper bound of AC-ENV-046.1 is the tolerance; AC-ENV-046.2 with its stated tolerance)

### TEST-ENV-109 — Packing bound of completed sets

- **Verifies:** AC-ENV-046.3
- **Method:** property (10 000 completed Bridson sets of random tiles and radii; `N π r² / T² <= 4 (1 + r/T)²` in `f64`)

### TEST-ENV-042 — Cluster behaviour

- **Verifies:** AC-ENV-047.1, AC-ENV-047.2
- **Method:** numerical (mean members per parent); property (children bounds and spacing)

### TEST-ENV-043 — Filter exactness

- **Verifies:** AC-ENV-048.1
- **Method:** property (100 000 candidates)

### TEST-ENV-044 — Queries leave the document unchanged

- **Verifies:** AC-ENV-112.1
- **Method:** property (10 000 queries; content hash and revision count unchanged)

### TEST-ENV-045 — Neighbourhood order independence and spacing

- **Verifies:** AC-ENV-049.2
- **Method:** property (no two final members of one rule closer than `min_distance_m`)

### TEST-ENV-046 — Exclusion exactness

- **Verifies:** AC-ENV-050.1, AC-ENV-050.2
- **Method:** property (strict comparison; self exclusion refused)

### TEST-ENV-047 — Member selection and placement transform

- **Verifies:** AC-ENV-051.1, AC-ENV-051.2
- **Method:** numerical (member frequencies, 1 000 000 placements); property (yaw-only transforms, grounded heights)

### TEST-ENV-048 — Candidate budget

- **Verifies:** AC-ENV-052.1
- **Method:** property (200 tiles, limit enforcement and no partial result)

### TEST-ENV-050 — Override semantics

- **Verifies:** AC-ENV-062.1, AC-ENV-062.2, AC-ENV-063.1
- **Method:** property (field replacement; clear restores generated values; class C plans)

### TEST-ENV-051 — Orphans and status

- **Verifies:** AC-ENV-064.1, AC-ENV-064.2
- **Method:** property (no silent deletion; status equals absence from final sets)

### TEST-ENV-052 — Bake of one tile

- **Verifies:** AC-ENV-065.1, AC-ENV-065.2, AC-ENV-065.3
- **Method:** property (no double display; orphan refusal; 500 tiles: the entries added equal `F_r(T)` with no entry for a candidate outside it; a bake that would exceed `MAX_SCENE_OVERRIDES` fails with `err:scene.limit_exceeded` and changes nothing)

### TEST-ENV-053 — Derived keys

- **Verifies:** AC-ENV-067.1, INV-ENV-020, INV-ENV-021
- **Method:** property (key equality exactly when encodings are equal); unit (members not stored; candidate indices stable)

### TEST-ENV-054 — Terrain collider and water level

- **Verifies:** AC-ENV-102.1, AC-ENV-103.1
- **Method:** property (collider samples bit-equal; water level refusal)

### TEST-ENV-055 — Scene layering validation

- **Verifies:** AC-ENV-085.1, AC-ENV-086.1, AC-ENV-092.1
- **Method:** property (partition rules; every count from 1 to 256; plan shape)

### TEST-ENV-056 — Composition equals flattened render

- **Verifies:** AC-ENV-089.1
- **Method:** golden-image (20 golden scenes, only scenes whose `export_plan` has `composition_flattened = true`: no straddling object, no parallax offset and no band haze)

### TEST-ENV-057 — Haze selection and layer plan counts

- **Verifies:** AC-ENV-088.1, AC-ENV-091.1
- **Method:** property (haze per band; counts equal assignment)

### TEST-ENV-058 — Lights and kinds

- **Verifies:** AC-ENV-090.1, AC-ENV-093.1, INV-ENV-004
- **Method:** property (light object limit of 16 and `LightSpec` validity; no light object in a visible set, render gather or instance set; generated kind checks)

### TEST-ENV-059 — Interactive objects, triggers and wind

- **Verifies:** AC-ENV-100.1, AC-ENV-101.1, AC-ENV-104.1, AC-ENV-104.2
- **Method:** property (validation); replay (one event per entry); property (`wind_field` conversion, bit equality of every field of `WindField`, AC-ENV-104.2)

### TEST-ENV-060 — Simulation scene hash

- **Verifies:** AC-ENV-105.1
- **Method:** property (stale runs equal runs using the edited value)

### TEST-ENV-061 — Vine anchor resolution

- **Verifies:** AC-ENV-106.1
- **Method:** property (affine formula `target.apply(attachment + offset)`; `anchor_in_vine_space` as the inverse vine transform; `AnchorNotFound` exactly when the key, the ordinal or the attachment kind excludes a point)

### TEST-ENV-062 — Extent refusal and region of objects

- **Verifies:** AC-ENV-071.1, AC-ENV-001.1
- **Method:** property (stranded objects listed; name uniqueness)

### TEST-ENV-063 — Command and query surfaces

- **Verifies:** AC-ENV-110.1
- **Method:** mcp-contract (generated tool and CLI names equal the registry)

### TEST-ENV-064 — Error table

- **Verifies:** AC-ENV-111.1
- **Method:** unit (each code produced by a generated failing input with the listed details)

### TEST-ENV-065 — Instance set run partition

- **Verifies:** AC-ENV-075.1
- **Method:** property (500 generated groups)

### TEST-ENV-066 — Yaw and scale of generated placements

- **Verifies:** AC-ENV-051.2, AC-ENV-051.3
- **Method:** property (100 000 placements; rotation within `1e-12`, `translation.y` bit-equal to `terrain_height`)

### TEST-ENV-067 — Layer plan and inspection output

- **Verifies:** AC-ENV-091.1
- **Method:** property (500 scenes)

### TEST-ENV-080 — One-object edit recomputation

- **Verifies:** AC-ENV-121.1
- **Method:** property (500 edits of one object in `WL-FOR-M`; recomputed tile count zero)

### TEST-ENV-081 — Spatial index cell set

- **Verifies:** AC-ENV-070.1
- **Method:** property (cell set equals the brute-force set on the `WL-FOR-M` and `WL-FOR-L` scenes of `performance.md` §1)

### TEST-ENV-082 — Culling time

- **Verifies:** AC-ENV-122.1
- **Method:** perf-regression (200 visible-set queries over `WL-FOR-L` at `WL-VIEW`; the bound of AC-PERF-020.2, `performance.md` §3)

### TEST-ENV-083 — Scatter tile and instancing time

- **Verifies:** AC-ENV-120.1
- **Method:** perf-regression (cold scatter of `WL-FOR-M` and a rule-edit regeneration; the bounds of AC-PERF-018.4 and AC-PERF-018.3; scaling with workers)

### TEST-ENV-084 — Edit latency

- **Verifies:** AC-ENV-121.2
- **Method:** perf-regression (`scene.object_update` moving one object in `WL-FOR-M`; the bound of AC-PERF-022.1)

### TEST-ENV-085 — Scatter generation of the forest reference

- **Verifies:** AC-ENV-040.1, AC-ENV-045.1
- **Method:** integration (forest workload end to end; spacing and stream keys)

### TEST-ENV-086 — Terrain build job and cancellation

- **Verifies:** AC-ENV-022.1
- **Method:** integration (job steps of 64 rows; cancellation discards output)

### TEST-ENV-087 — Fog, particle and water placement kinds

- **Verifies:** AC-ENV-093.1, AC-ENV-103.1
- **Method:** integration (placed water body on a terrain with level)

### TEST-ENV-088 — Forest export end to end

- **Verifies:** AC-ENV-089.1, AC-ENV-092.1
- **Method:** integration (exported bands of the forest scene composited; equality with the flattened render, asserted only for a scene whose `export_plan` has `composition_flattened = true`; for a scene with `composition_flattened = false` the test asserts the `composition_inexact` warning, keyed on that flag, with the `straddling` keys as its key list (empty when only a parallax offset or band haze differs), and asserts no equality)

### TEST-ENV-089 — Schema stability

- **Verifies:** AC-ENV-011.1
- **Method:** round-trip (encoding stability across a schema revision fixture)

### TEST-ENV-090 — Undo of every command

- **Verifies:** AC-ENV-010.1, INV-ENV-001
- **Method:** replay (every command of `commands-*.md` once, undo, equality)

### TEST-ENV-091 — Export refusal of approximate LOD

- **Verifies:** AC-ENV-077.1
- **Method:** unit (an export request with `LodMode::Approximate` for every export kind)

### TEST-ENV-092 — Exact mode draws every visible object at Full

- **Verifies:** AC-ENV-077.2
- **Method:** property (10 000 generated views)

### TEST-ENV-093 — LOD threshold validation

- **Verifies:** AC-ENV-078.1
- **Method:** property (10 000 generated threshold pairs)

### TEST-ENV-094 — Tile cache hit ratio after a one-object edit

- **Verifies:** AC-ENV-067.2
- **Method:** property (500 generated scenes; content key of every tile unchanged) and perf-regression (hit ratio on `WL-FOR-M`, `performance.md` §4)

### TEST-ENV-095 — Cells visited by the cell query

- **Verifies:** AC-ENV-070.2
- **Method:** property (cells visited equals cells returned, each visited once, for 10 000 random grids and rectangles; `performance.md` §3, the exact criterion of AC-ENV-070.2 with no time budget)

### TEST-ENV-096 — Art direction palette change

- **Verifies:** AC-ENV-069.1
- **Method:** property (200 generated scenes; palette-only change yields an empty regeneration plan)

### TEST-ENV-097 — Density edit on a clustered rule equals full regeneration

- **Verifies:** AC-ENV-047.3, AC-ENV-066.1
- **Method:** property (500 cluster rules; a density or density-field edit leaves every candidate list bit-equal, and the incremental final and accepted sets after the edit equal a full regeneration, byte for byte)

### TEST-ENV-098 — Submerged candidates are removed

- **Verifies:** AC-ENV-048.2
- **Method:** property (500 scenes with a water level and rules with `allow_submerged = false`; no accepted candidate below the level; a rule with `allow_submerged = true` keeps them)

### TEST-ENV-099 — Water level change scope

- **Verifies:** AC-ENV-023.2
- **Method:** property (200 scenes; a `water_level_m` change yields accepted-stage entries only for rules with `allow_submerged = false`, and no candidate-stage entry)

### TEST-ENV-100 — Biome priority swap equals full regeneration

- **Verifies:** AC-ENV-028.2
- **Method:** property (500 scenes with two overlapping biomes named by one rule; priority swap then incremental regeneration equals the full regeneration, byte for byte)

### TEST-ENV-101 — Declared-value check of a generated terrain

- **Verifies:** AC-ENV-022.2
- **Method:** property (500 `terrain.create` payloads with a Generated source, against an empty and a full derived store; a payload differing in `size` or footprint from the plan's declared values is refused with `err:terrain.source_mismatch`, and the results agree across both stores)

### TEST-ENV-102 — Overrides never reattach to another member

- **Verifies:** AC-ENV-064.3
- **Method:** property (1 000 scenes with overrides; after a seed change, an extent move and a stream key change, every override is either applied to a member with an equal fingerprint or reported as an orphan, and no override is applied to a different member)

### TEST-ENV-103 — Candidate budget at two tile sizes

- **Verifies:** AC-ENV-052.2
- **Method:** property (200 tiles of rules accepted by validation at tile sizes 32 m and 128 m, at the admissible minimum spacing of `scatter.md` §5; candidate and attempt counts within `MAX_CANDIDATES_PER_TILE` and `MAX_TILE_ATTEMPTS`)

### TEST-ENV-104 — Tile-side bound at 8 m and 128 m

- **Verifies:** AC-ENV-041.2
- **Method:** property (10 000 generated (tile size, spacing, exclusion radius) triples; the rules with spacing 20 m and exclusion radius 50 m are refused at an 8 m tile and accepted at a 128 m tile when the radii are at most 64 m; refusal exactly when a radius exceeds `min(64, T)`)

### TEST-ENV-105 — Formation placement and its effect

- **Verifies:** AC-ENV-094.1, AC-ENV-094.2
- **Method:** property (500 formations placed inside and outside the extent; with and without a formation the terrain, layer table, accepted sets and final sets are equal)

### TEST-ENV-106 — Draw order of authored objects

- **Verifies:** AC-ENV-012.1, AC-ENV-012.2, INV-ENV-012
- **Method:** property (10 000 random add, delete, duplicate and move sequences against a list model; permutation after every step; move refusal with `err:scene.object_index_invalid`; undo restores the order)

### TEST-ENV-107 — Atmosphere band keys after partition changes

- **Verifies:** AC-ENV-088.2, INV-ENV-006
- **Method:** property (1 000 sequences of `scene.set_layers` and `scene.set_atmosphere`; every key of `band_haze` names a band after each accepted command; a removal or rename that would leave a key naming no band is refused and changes nothing)

### TEST-ENV-108 — Ground-snapped objects after a sculpt

- **Verifies:** AC-ENV-013.1, AC-ENV-013.2
- **Method:** property (10 000 objects and terrains for the effective-height formula, bit equality; 500 sculpts over scenes with snapped objects, instance sets equal a full regeneration)

### TEST-ENV-110 — Unmatched vine anchors

- **Verifies:** AC-ENV-014.1, AC-ENV-014.2
- **Method:** property (10 000 generated targets and anchors: unmatched key or ordinal returns `AnchorNotFound` and the generator reports `err:grm.anchor_unresolved` with the anchor key; matched parts without an attachment point return `AnchorNotFound`; a `Polyline` with points or a `Point` returns its attachment point bit for bit)

### TEST-ENV-111 — Feature admission at emission

- **Verifies:** AC-ENV-051.4, AC-ENV-069.1 (the admission predicate is ART's REQ-ART-014.2, checked by TEST-ART-023)
- **Method:** property (100 000 generated placements over random art directions: emitted if and only if `feature_admitted` holds at zoom 1; the accepted sets and `F_r(T)` are equal across art directions with equal `pixels_per_metre` and `detail` changes; a palette change leaves the regeneration plan empty)

### TEST-ENV-112 — Composition flag predicate

- **Verifies:** AC-ENV-089.2
- **Method:** property (1000 generated scenes and camera deltas: `composition_flattened` equals `composition_exact` and every selection has zero parallax offset and `haze == None`; `composition_exact` equals the emptiness of `straddling`)

### TEST-ENV-113 — Linear field scale

- **Verifies:** AC-ENV-025.3
- **Method:** property (100 000 points and 1 000 `ParamField::Linear` values; bit equality with the formula of model-terrain-biome §1.3)

### TEST-ENV-114 — Layer selection fixture

- **Verifies:** AC-ENV-029.3
- **Method:** property (fixed fixture of 10 000 (terrain, point) pairs; `terrain_layer` against the reference of §2.2, bit-exact indices)

### TEST-ENV-115 — Biome dominance

- **Verifies:** AC-ENV-030.1
- **Method:** property (100 000 points over 200 biome sets with equal and unequal priorities; scenes with and without terrain)

### TEST-ENV-116 — Generated grid access

- **Verifies:** AC-ENV-030.2
- **Method:** property (500 generated scenes with a Generated terrain, queried three ways: generator output unreadable, which must give `err:generator.output_not_available`; output readable with an empty derived store, which must give `Pending` with the `TerrainBuild` request of the grid read from the output; and output readable with the `TerrainBuild` result present, which must equal the Authored terrain values, as model-terrain-biome §6.1 chain)

### TEST-ENV-117 — Final set is a function of its key

- **Verifies:** AC-ENV-049.3
- **Method:** property (1 000 random neighbourhoods; the final set built from the stored `AcceptedPoint` results equals the set recomputed from the same key inputs, in byte order; the canonical bytes of each `ScatterTileInput` variant (incremental §4.1) round-trip through the DATA decoder, `TileKey::hash` equals `blake3::hash` of them, and `final_tiles` (spatial-lod §1.3) returns `Pending` naming the first missing request in the order Candidates, Accepted, Final when a neighbour `Accepted` result is absent)

### TEST-ENV-118 — Member key encoding bound

- **Verifies:** AC-ENV-067.3
- **Method:** property (1 000 000 generated member keys, including tile indices of the largest scene and candidate indices up to 65 535; the canonical encoding is at most `MEMBER_KEY_MAX_BYTES` bytes)

### TEST-ENV-127 — Landmark height refusal

- **Verifies:** AC-ENV-006.2
- **Method:** property (1 000 generated objects with and without the asset tag `landmark`, with heights on both sides of `min_environment_ratio * reference_height_m`; the refusal code and path, the unchanged document on refusal, and the untouched generated and light cases)

### TEST-ENV-119 — Member fingerprint vector

- **Verifies:** AC-ENV-064.4
- **Method:** conformance (fixed inputs `x = 1.5`, `z = -0.0`, seed `0x0123_4567_89AB_CDEF`, with the 24-byte material of scatter §6.1; the 16 bytes of `MemberFingerprint`, written as 32 lowercase hexadecimal digits, equal `<V-ENV-FINGERPRINT>`, the value on the single line of the file `vectors/env-fingerprint.tsv`, which the command `conformance vectors env-fingerprint` writes from the emitted core, and whose generation the generated-vectors table of `implementation/dependency-edges.md` lists under the work package that implements `MemberFingerprint` (rulings-r1 R13.1); the decoder of the test substitutes that value; run native and wasm32)

### TEST-ENV-120 — Defensive budget codes

- **Verifies:** AC-ENV-052.3
- **Method:** unit (rules that validation refuses are passed directly to the tile stage; `err:scatter.candidate_budget_exceeded` is returned and no partial result is stored; a rule set whose `scatter_set` count after overrides exceeds `MAX_SCATTER_PLACEMENTS_PER_RULE` returns `err:scatter.placement_limit_exceeded` with `details.limit` and `details.count` and no partial list, scatter-set.md §3)

### TEST-ENV-121 — Object add latency

- **Verifies:** AC-ENV-123.1
- **Method:** perf-regression (`scene.object_add` in `WL-FOR-M`; the bound of AC-PERF-022.2, `performance.md` §3)

### TEST-ENV-122 — Member override latency

- **Verifies:** AC-ENV-123.2
- **Method:** perf-regression (`scatter.override_set` of one member in `WL-FOR-M`, inside the transition; the bound of AC-PERF-053.1)

### TEST-ENV-123 — Tile bake latency

- **Verifies:** AC-ENV-123.3
- **Method:** perf-regression (`scatter.bake_tile` of the tile with the largest accepted member count in `WL-FOR-M`, then undo of each bake; the bound of AC-PERF-053.1)

### TEST-ENV-124 — Terrain sculpt latency

- **Verifies:** AC-ENV-123.4
- **Method:** perf-regression (`terrain.set_heights` of a 64 × 64 rectangle in `WL-FOR-M`, including the touched scatter tiles; the bound of AC-PERF-053.2)

### TEST-ENV-125 — Layer plan latency

- **Verifies:** AC-ENV-123.5
- **Method:** perf-regression (`qry:scene.layer_plan` for `WL-VIEW` with every needed tile ready in `WL-FOR-M`; the bound of AC-PERF-053.3)

### TEST-ENV-126 — Terrain and biome query latency

- **Verifies:** AC-ENV-123.6
- **Method:** perf-regression (`qry:terrain.sample` and `qry:biome.evaluate`, per call, in `WL-FOR-M`; the bound of AC-PERF-053.4)
