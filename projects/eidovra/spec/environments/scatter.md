# Scatter: ecological placement rules, per-tile Poisson-disk generation

Owner: ENV. Decisions: ADR-0701, 0702, 0703 (tile grid and neighbourhood), 0708, 0713 (fingerprint and orphans), 0709
(radii, budget), 0710 (density-independent candidates), 0712 (submerged), 0714 (nominal density), 0718 (feature admission).
Inputs: `model-terrain-biome.md`, `model-scene.md` (members are `ObjectContent`), `incremental.md`, contracts §12, ADR-0253.
Reference algorithm: Bridson, "Fast Poisson Disk Sampling in Arbitrary Dimensions", SIGGRAPH 2007 sketch (see
`references.md`), with the grid cell size `r / √2` for 2D.

## 1. Rule model

### type:ScatterRule

- **Owner:** ENV

```rust
/// An ecological placement rule. Prefix `sct`. Stored in `Scene::scatter_rules`. Generates members in every tile
/// of the scene's extent; members are derived values (never stored).
pub struct ScatterRule {
    pub id: Id<ScatterRule>,                    // prefix sct
    pub name: EnvName,
    /// Stream key of this rule, resolved at creation (§1.1). Changing it re-rolls the rule.
    pub stream_key: SmolStr,
    /// Members, 1..=MAX_MEMBERS_PER_RULE (16). Selected per candidate by weight (§4.7).
    pub members: Vec<Member>,
    /// Biomes in which the rule places members. Empty = every point; the biome decision is then not consulted.
    pub biomes: Vec<Id<Biome>>,                 // each names a biome of the same scene; at most 64 (DATA row R32)
    /// Nominal density in members per square metre, before environmental filters. Finite, > 0, and
    /// `density_per_m2 * π * min_distance_m^2 <= 1` (§4.3). The realized rate is `κ` times this value (§4.3).
    pub density_per_m2: f64,
    /// Optional multiplier of the density, in [0, 1] (clamped). `None` = 1 everywhere.
    pub density_field: Option<ParamField>,
    pub elevation_m: FieldRange,                // filter on terrain height (model-terrain-biome §3)
    pub slope_rad: FieldRange,                  // filter on terrain slope; within [0, π/2]
    pub moisture: FieldRange,                   // filter on climate moisture; within [0, 1]
    pub temperature: FieldRange,                // filter on climate temperature; within [0, 1]
    /// Uniform scale range of each placed member, both components in [MIN_PLACEMENT_SCALE, MAX_PLACEMENT_SCALE].
    pub scale: FieldRange,
    pub spacing: Spacing,
    /// Optional clustering. `None` = independent placements.
    pub cluster: Option<Cluster>,
    /// Exclusion radii against other rules' accepted sets (§4.6), at most MAX_EXCLUSIONS_PER_RULE (16).
    pub exclusions: Vec<ExclusionRule>,
    /// `false` (default): a candidate whose terrain height is below the terrain's `water_level_m` is not accepted.
    /// `true`: no water-level test (ADR-0712). Without a terrain or without a water level the flag has no effect.
    pub allow_submerged: bool,
}

pub struct Member {
    pub content: ObjectContent,                 // Asset (DATA row R33) or Generated (DATA row R27)
    /// Relative weight, finite, > 0. Weights are normalized by their sum at evaluation time.
    pub weight: f64,
    /// Diameter of the member in metres, finite, in (0, MAX_SCENE_EXTENT_M] (limits §4). Used only by the feature
    /// admission of §4.7 (ART `feature_admitted`, ADR-0718). Authored, not read from the content.
    pub footprint_m: f64,
}

pub struct Spacing {
    /// Minimum distance between members of this rule, metres, in [MIN_SPACING_M, min(MAX_SPACING_M, tile side)]
    /// = [0.05, min(64.0, T)] (§5, ADR-0709). Also bounded below by the candidate budget (§5).
    pub min_distance_m: f64,
}

pub struct Cluster {
    /// Expected members per cluster, in [1.0, 64.0]. Parents are thinned by `1 / mean_size` (§4.4).
    pub mean_size: f64,
    /// Children are placed uniformly in a disk of this radius around their parent, metres, in (0, 64].
    pub radius_m: f64,
}

pub struct ExclusionRule {
    pub against: ExclusionTarget,
    /// Radius in metres, in (0, min(64, T)]. A candidate is dropped if an accepted point of the target lies strictly
    /// closer than this radius.
    pub radius_m: f64,
}

pub enum ExclusionTarget {
    Rule(Id<ScatterRule>),                      // must not be the rule itself (err:scatter.exclusion_self)
    AllOtherRules,                              // every rule of the scene except this one
}

/// The stream key as written by a client. `Default` is resolved by the command (§1.1); no payload carries an
/// implicit value.
pub enum StreamKeyValue {
    Default,
    Explicit(SmolStr),
}
```

`FieldRange` is `model-terrain-biome.md` §3 (`min <= max`, finite).

### 1.1 Stream key resolution

- `StreamKeyValue::Explicit(s)` is a name of that grammar (`[a-z0-9][a-z0-9._-]{0,63}`, a segment of a stream key under `architecture/seeds.md` section 0 rules 1 and 2) and is valid when no other rule of the scene
  has it (`err:scatter.stream_key_taken`).
- `StreamKeyValue::Default` resolves to the lowercase ASCII text of the rule's id: `sct_` followed by the 26 Crockford
  base32 characters, lowercased (30 characters, all in `[a-z0-9_]`). On `scatter.rule_create` the id is allocated first
  and the key is resolved from it in the same command. On `scatter.rule_update` the resolved key is the id text of the
  rule being updated.
- The resolved key is stored in `ScatterRule::stream_key`. Renaming a rule changes no placement, because the name is
  not part of any stream.

## 2. Tiles

The scene extent is divided into square tiles of side `T = tile_m(ChunkConfig::tile_m)` (`incremental.md` §2), with
`tile_m(TileSize::M8) = 8.0`, doubling up to `tile_m(TileSize::M128) = 128.0`. Tile `(ix, iz)` covers `[x0, x0 + T) × [z0, z0 + T)` with
`x0 = extent.min.x + ix·T`, `z0 = extent.min.z + iz·T`. Tile indices are `0 <= ix < nx_tiles`, `0 <= iz < nz_tiles`, with
`nx_tiles = ceil(extent_x / T)`. The last tile of a row may extend past `extent.max`; candidates outside `extent` are
dropped (§4.5).

## 3. Types of intermediate values

### type:ScatterCandidate

- **Owner:** ENV

```rust
/// One candidate of a tile, before environmental filters. Index = its position in `C(T)` (§4.2, §4.4).
pub struct ScatterCandidate {
    pub index: u32,
    pub position: Vec2,                         // world XZ, metres
    pub parent: Option<u32>,                    // Bridson index of the cluster parent, if this is a cluster child
}

```

### type:ScatterPlacement

- **Owner:** ENV

```rust
/// One member after filters and the neighbourhood rule (before overrides). Identity `key` is stable (model-scene §3.x).
pub struct ScatterPlacement {
    pub key: DerivationKey,                     // member key (model-scene §3.x)
    pub member: u8,                             // index into `ScatterRule::members`
    pub transform: Transform,                   // GEO; translation.y from terrain; yaw-only rotation; uniform scale
    pub instance_seed: Seed,                    // seed of the member's instance (model-scene `type:SceneObject` field `seed`)
    pub fingerprint: MemberFingerprint,         // §6.1, model-scene `type:MemberFingerprint`
}

/// One accepted candidate of the Accepted stage: its member key and its world XZ position. The neighbourhood
/// rule of §4.6 reads both, so the cached Accepted result holds both.
pub struct AcceptedPoint { pub key: DerivationKey, pub position: Vec2 }

```

The output of a tile stage is `TileResult` (incremental §4, `TileKey` plus one optional field per stage). Its `accepted` field
is A_r(T) (§4.5), which depends on no art input and is ascending by candidate index. Its Final `placements` field is P_r(T): F_r(T)
(§4.6) after the feature admission of §4.7, before overrides, ascending by candidate index. The Final key carries the art inputs
of the admission (incremental §4.1).

## 4. Algorithm

Inputs of each stage of `scatter_tile(rule, tile, scene, art)` are the `ScatterTileInput` of incremental §4.1: the rule's
fields of the stage, the scene's seed, the tile's rectangle, the terrain samples (`Option<&Terrain>` and its grid), the climate
fields, the biomes and, for the Final stage, the Accepted results of the neighbours and the art inputs of §4.7 (ART; read only by
§4.7). Output: the candidate list `C`, the accepted set `A` and the placement list `F`, as the `TileResult` of incremental §4. The neighbourhood rule (§4.6) is applied by the Final stage, which needs `A` of the eight
neighbours. Candidate generation (§4.2 to §4.4) reads the seed, the stream key, `min_distance_m`, the cluster parameters
and the tile origin only (ADR-0710). Terrain, climate, densities, filters and biomes enter at §4.5 only, and the art direction enters at §4.7 only.

### 4.1 Streams

```text
S_tile   = scene.seed.derive(&StreamKey::new("scatter/" + rule.stream_key + "/" + ix + "/" + iz)?)
S_gen    = S_tile.derive(&StreamKey::new("gen")?)        // Bridson draws
S_thin   = S_tile.derive(&StreamKey::new("thin")?)       // thinning draws, indexed by Bridson index (§4.4 parents)
S_clu    = S_tile.derive(&StreamKey::new("cluster")?)    // cluster child offsets, indexed by Bridson index
S_yaw    = S_tile.derive(&StreamKey::new("yaw")?)        // indexed by candidate index
S_scale  = S_tile.derive(&StreamKey::new("scale")?)      // indexed by candidate index
S_mem    = S_tile.derive(&StreamKey::new("member")?)     // indexed by candidate index
S_inst   = S_tile.derive(&StreamKey::new("instance")?)   // indexed by candidate index
```

`StreamKey::new` returns `Err` only for text outside 1 to 256 bytes (seeds.md §1); the keys above are ASCII and within
it for every validated rule, so the `?` never fires on a validated input. Every draw is `draw_unit_f64(stream, index)` (contracts §12). Each stream has its own counter that starts at 0. No
stream state is kept between calls. `ix` and `iz` are written in decimal.

```noema scatter.streams
def scatter.tile_seed :: seed -> str -> u64 -> u64 -> seed.
scatter.tile_seed(SceneSeed, RuleKey, Ix, Iz) :=
    seed.derive(SceneSeed, str.concat(["scatter/", RuleKey, "/", u64.to_text(Ix), "/", u64.to_text(Iz)])).

def scatter.sub_seed :: seed -> str -> seed.
scatter.sub_seed(STile, Name) := seed.derive(STile, Name).

def scatter.instance_seed :: seed -> u64 -> seed.
scatter.instance_seed(STile, C) := seed.derive(scatter.sub_seed(STile, "instance"), u64.to_text(C)).
```

The block states section 4.1. The seven streams of a tile are `scatter.sub_seed(STile, Name)` for the names `gen`, `thin`, `cluster`, `yaw`, `scale`, `member` and `instance`; `ix` and `iz` are written in decimal (`u64.to_text`) and are non-negative for every tile inside the scene tile grid. `seed.derive` is `Seed::derive` of `architecture/seeds.md` section 1 and every draw is `draw_unit_f64(stream, index)` with the counter of that stream starting at 0.

### 4.2 Candidate generation: Bridson's algorithm in the tile (exact)

Inputs: tile rectangle `[x0, x0+T) × [z0, z0+T)`, radius `r = min_distance_m`, `k = 30` (fixed, `BRIDSON_K`),
`gen` stream with counter `g`, `draw(g)` is `draw_unit_f64(S_gen, g)` followed by `g += 1`.

```text
g_cell = r / sqrt(2)                       // background grid, cell size for 2D (Bridson 2007)
grid   : [cols × rows] of Option<point>    // cols = ceil(T / g_cell), rows = ceil(T / g_cell)
points : Vec<Vec2>        // insertion order; the Bridson points of C(T) in creation order
active : Vec<usize>       // indices into points

p0 = (x0 + draw * T, z0 + draw * T)        // first point
insert(p0); active.push(0)
attempts = 0
while active is not empty:
    attempts += 1; if attempts > MAX_TILE_ATTEMPTS -> Err(err:scatter.candidate_budget_exceeded)
    i = min(floor(draw * len(active)), len(active) - 1)     // seeded choice of the active point
    base = points[active[i]]
    accepted = false
    for j in 0 .. k:                                        // k candidates per active point
        rho   = r * (1 + draw)                              // annulus [r, 2r)
        theta = 2π * draw
        q     = base + rho * (cos theta, sin theta)         // elementary cos, sin of contracts §10.3 (Noema definitions, ADR-0015)
        if q outside [x0, x0+T) × [z0, z0+T): continue
        if any point within distance < r of q:  continue    // checked via the 5×5 grid neighbourhood
        insert(q); active.push(index of q); accepted = true; break
    if not accepted: remove active[i] (swap_remove)
```

Rules that make this exact:

- Distances are compared as squared `f64` values: `dx*dx + dz*dz < r*r` means "closer than r". Equality is allowed.
- The grid neighbourhood check visits cells `(cx-2 .. cx+2, cz-2 .. cz+2)`, which covers radius `r` because
  `2 · g_cell ≥ r · √2 > r`. Cells are visited in ascending `(cz, cx)` order, though order does not affect the result
  because the test is a pure predicate.
- Draw order: one draw selects the active point, then each attempt consumes two draws in the order radius, angle. The
  total number of draws depends only on the stream, so replaying the same stream reproduces the same list.
- The list `points` is the Bridson set. The candidate index of `points[m]` is `m`.
- Any two Bridson points are at squared distance at least `r*r` (the insertion test).
- Limits, with the lemma of §5: a validated rule has `|C(T)| <= MAX_CANDIDATES_PER_TILE = 65 536`, so the attempt count
  is at most `2 |C(T)| <= 131 072 < MAX_TILE_ATTEMPTS`, because each loop iteration either inserts a point or removes an
  active point. The two budget errors of this stage are therefore defensive; they cannot occur for a validated rule, and AC-ENV-052.3 checks them on an input that validation refuses.

Complexity: expected `O(|C(T)| · k)` distance tests with constant neighbourhood size.

Maximality. A completed run has the property of Bridson's algorithm: every rejected attempt lies within distance `< r` of a
point of the set, or outside the tile (exact, by the insertion test). Whether every point of the tile lies within
`< r` of a point of the set is a probabilistic property of `k = 30` and is not claimed (ADR-0709).

```noema scatter.bridson
def scatter.closer_than :: vec2 -> f64 -> vec2 -> bool.
scatter.closer_than(Q, R, P) :=
    Dx is vec2.x(Q) - vec2.x(P),
    Dz is vec2.z(Q) - vec2.z(P),
    Dx * Dx + Dz * Dz < R * R.

def scatter.in_tile :: vec2 -> f64 -> f64 -> f64 -> bool.
scatter.in_tile(Q, X0, Z0, T) :=
    vec2.x(Q) >= X0 and vec2.x(Q) < X0 + T and vec2.z(Q) >= Z0 and vec2.z(Q) < Z0 + T.

def scatter.bridson :: seed -> f64 -> f64 -> f64 -> f64 -> bridson_result.
scatter.bridson(SGen, X0, Z0, T, R) :=
    P0 is Vec2(X0 + draw_unit_f64(SGen, 0) * T, Z0 + draw_unit_f64(SGen, 1) * T),
    scatter.bridson_loop(SGen, X0, Z0, T, R, [P0], [0], 2, 0).

def scatter.bridson_loop :: seed -> f64 -> f64 -> f64 -> f64 -> array(vec2) -> array(u64) -> u64 -> u64 -> bridson_result.
scatter.bridson_loop(SGen, X0, Z0, T, R, Points, Active, G, Attempts) :=
    (   array.len(Active) == 0 -> Ok(Points)
    ;   Attempts1 is Attempts + 1,
        (   Attempts1 > limit.env_tile_attempts_max -> Err(err:scatter.candidate_budget_exceeded)
        ;   I is u64.min(f64.floor_to_u64(draw_unit_f64(SGen, G) * u64.to_f64(array.len(Active))), array.len(Active) - 1),
            Base is array.at(Points, array.at(Active, I)),
            scatter.bridson_try(SGen, X0, Z0, T, R, Points, Active, G + 1, Attempts1, I, Base, 0) ) ).

def scatter.bridson_try :: seed -> f64 -> f64 -> f64 -> f64 -> array(vec2) -> array(u64) -> u64 -> u64 -> u64 -> vec2 -> u64 -> bridson_result.
scatter.bridson_try(SGen, X0, Z0, T, R, Points, Active, G, Attempts, I, Base, J) :=
    (   J >= limit.env_bridson_k -> scatter.bridson_loop(SGen, X0, Z0, T, R, Points, array.swap_remove(Active, I), G, Attempts)
    ;   Rho is R * (1.0 + draw_unit_f64(SGen, G)),
        Theta is 2.0 * math.pi * draw_unit_f64(SGen, G + 1),
        Q is Vec2(vec2.x(Base) + Rho * math.cos(Theta), vec2.z(Base) + Rho * math.sin(Theta)),
        (   scatter.in_tile(Q, X0, Z0, T) and (\+ array.any(Points, scatter.closer_than(Q, R)))
        ->  scatter.bridson_loop(SGen, X0, Z0, T, R, array.push(Points, Q), array.push(Active, array.len(Points)), G + 2, Attempts)
        ;   scatter.bridson_try(SGen, X0, Z0, T, R, Points, Active, G + 2, Attempts, I, Base, J + 1) ) ).
```

The block states the pseudo-code of section 4.2. `SGen` is the `gen` stream and `G` its counter; the first point takes the draws 0 and 1, the choice of the active point one draw, and each attempt of a candidate takes two draws in the order radius, angle, whether or not the candidate is kept. `array.swap_remove(Active, I)` replaces element `I` by the last element and shortens the array by one. The test "any point within distance less than `r`" is written as a scan of all points: the 5 by 5 neighbourhood of the background grid is an index that returns the same answer (`2 * g_cell >= r * sqrt 2 > r`), and the order of the visit does not affect a predicate, so the grid is not part of the value. The squared distance test is an `f64` comparison without tolerance; equality is allowed. `math.cos` and `math.sin` are the elementary functions of contracts section 10 (ADR-0015). All other operations are the correctly rounded `+`, `-`, `*`, `/` and the exact `floor`, in the order written; the products are evaluated left to right (f64 arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2).

### 4.3 Density: thinning and the density multiplier

The nominal density is applied by thinning the Bridson set (for a rule without a cluster; §4.4 for a cluster rule). For a
Bridson point `c` at position `p`:

```text
f(p)   = if rule.density_field is Some(F): clamp(F.eval(p), 0, 1) else 1
p_acc  = min(1, rule.density_per_m2 · f(p) · π · r²)           // r = min_distance_m
accept_thin(c) = draw_unit_f64(S_thin, c.index) < p_acc
```

Feasibility: validation requires `density_per_m2 · π · r² <= 1` (§5), which makes `p_acc` a probability. Let `N` be the size
of a completed Bridson set in a tile of area `A = T²`. The expected size of the thinned set is `p_acc · N`, so its expected
rate is `κ · density_per_m2 · f` with `κ = N · π · r² / A`. Packing bound (every completed set, ADR-0714): the points are
pairwise at least `r` apart, so the disks of radius `r/2` around them are disjoint and lie in a square of side `T + r`;
hence `N <= 4 (T + r)² / (π r²)` and `κ <= 4 (1 + r/T)²` (AC-ENV-046.3). No lower bound on `κ` is claimed. Bridson's
maximality is witnessed only by rejected attempts (§4.2), not by every point of the tile, so `κ` is not calibrated, and
`density_per_m2` is a nominal rate. The realized rate is bounded above by `4 (1 + r/T)² · density_per_m2 · f` (AC-ENV-046.1).
With no density field, the expected accepted count per tile is `p_acc · N`, and doubling the density doubles it in
expectation (AC-ENV-046.2).

```noema scatter.thinning
def scatter.density_factor :: option(param_field) -> vec2 -> f64.
scatter.density_factor(None(), _) := 1.0.
scatter.density_factor(Some(F), P) := math.clamp(param_field.eval(F, P), 0.0, 1.0).

def scatter.p_acc :: f64 -> f64 -> f64 -> f64.
scatter.p_acc(Density, Factor, R) := math.min(1.0, Density * Factor * math.pi * (R * R)).

def scatter.accept_thin :: seed -> u64 -> f64 -> bool.
scatter.accept_thin(SThin, Index, PAcc) := draw_unit_f64(SThin, Index) < PAcc.

def scatter.accept_parent :: seed -> u64 -> f64 -> f64 -> bool.
scatter.accept_parent(SThin, Index, PAcc, MeanSize) := draw_unit_f64(SThin, Index) < math.min(1.0, PAcc / MeanSize).
```

The block states `f(p)`, `p_acc`, `accept_thin` (section 4.3) and `accept_parent` (section 4.4). `Density` is `density_per_m2`, `Factor` is `f(p)`, `R` is `min_distance_m`; `math.clamp(V, 0.0, 1.0)` is `math.min(1.0, math.max(0.0, V))`. The product `Density * Factor * pi * r^2` is evaluated left to right with `r^2` formed as `R * R` (f64 arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2).

### 4.4 Cluster stage (only when `rule.cluster` is `Some(cl)`)

Candidate generation of a cluster rule is §4.2 followed by the children below. It reads no density and no thinning.

```text
// The children are generated for every Bridson point q, in Bridson index order, whether or not q is later thinned.
// STRIDE = 2 · (MAX_CLUSTER_CHILDREN + 1) draws of S_clu per Bridson point; q owns offsets [q.index · STRIDE, (q.index+1) · STRIDE).
// Offset o0 = q.index · STRIDE is the count draw; the radius and angle of child m are at o0 + 1 + 2m and o0 + 2 + 2m.
// Since mean_size <= 64, every point has at most 2·64 − 2 = 126 < 127 children, so the blocks never overlap.
for q in bridson points (ascending index):
    u0       = draw_unit_f64(S_clu, o0)
    children = floor(u0 · (2 · cl.mean_size − 1))              // integer in [0, 2·mean_size − 2]
    for m in 0 .. children:
        u1 = draw_unit_f64(S_clu, o0 + 1 + 2m)
        u2 = draw_unit_f64(S_clu, o0 + 2 + 2m)
        d  = cl.radius_m · sqrt(u1);  θ = 2π · u2
        child = q.position + d·(cos θ, sin θ)
        if child is outside the tile rectangle: drop it                // no cross-tile children
        if child is closer than r to any Bridson point or to any earlier child of C(T): drop it   // squared f64 test
        else append child with parent = q.index and index = |C(T)|       // |C(T)| counts all points so far
```

The accepted list for the child test is the whole Bridson set together with all earlier children appended to `C(T)`, in
both cases regardless of thinning. So every pair of candidates of `C(T)` is at least `r` apart (AC-ENV-045.1), and the
children test does not depend on density.

Thinning of a cluster rule. A Bridson point `q` is a selected parent when

```text
accept_parent(q) = draw_unit_f64(S_thin, q.index) < min(1, p_acc / cl.mean_size)     // p_acc of §4.3 at q.position
```

A candidate `c` of `C(T)` enters the thinned set exactly when `c` is a Bridson point with `accept_parent(c)`, or a child
whose parent `q` satisfies `accept_parent(q)`.

With an integer `mean_size = m`, a selected parent has `2m − 2` children at most and `m − 1` in expectation, so it
carries `m` members in expectation together with itself. For a non-integer `mean_size` the expectation is approximate;
AC-ENV-047.1 states the tolerance that is checked.

Each candidate then passes the environmental filters of §4.5.

```noema scatter.cluster_stage
def scatter.cluster_stride :: u64.
scatter.cluster_stride := 2 * (limit.env_cluster_children_max + 1).

def scatter.cluster_count_offset :: u64 -> u64.
scatter.cluster_count_offset(Index) := Index * scatter.cluster_stride.

def scatter.cluster_radius_offset :: u64 -> u64 -> u64.
scatter.cluster_radius_offset(Index, M) := scatter.cluster_count_offset(Index) + 1 + 2 * M.

def scatter.cluster_angle_offset :: u64 -> u64 -> u64.
scatter.cluster_angle_offset(Index, M) := scatter.cluster_count_offset(Index) + 2 + 2 * M.

def scatter.children_count :: f64 -> f64 -> u64.
scatter.children_count(U0, MeanSize) := f64.floor_to_u64(U0 * (2.0 * MeanSize - 1.0)).

def scatter.child_position :: vec2 -> f64 -> f64 -> f64 -> vec2.
scatter.child_position(Parent, RadiusM, U1, U2) :=
    D is RadiusM * math.sqrt(U1),
    Theta is 2.0 * math.pi * U2,
    Vec2(vec2.x(Parent) + D * math.cos(Theta), vec2.z(Parent) + D * math.sin(Theta)).
```

The block states the draw layout and the formulas of section 4.4: the point of Bridson index `q` owns the draws `[q * STRIDE, (q + 1) * STRIDE)` of the `cluster` stream, with `STRIDE = 2 * (MAX_CLUSTER_CHILDREN + 1) = 256`; the count draw is at the first offset and the radius and angle draws of child `m` are at the next two offsets of `m`. `children = floor(u0 * (2 * mean_size - 1))` is an integer in `[0, 2 * mean_size - 2]`: the product and the subtraction are `f64` operations in the order written and the floor is exact. The child is dropped when it is outside the tile rectangle or closer than `r` to a Bridson point or an earlier child (the squared test of `scatter.closer_than`).

### 4.5 Environmental filters and the accepted set A_r(T)

A candidate enters `A_r(T)` if it passes the thinning of §4.3 or §4.4, and every test below holds:

| Test | Exact condition |
|---|---|
| Inside the scene extent | `position` inside `scene.extent` (inclusive). |
| Terrain | If a terrain exists: `terrain_height(p)` is `Some(h)`, and `slope = terrain_slope(p)` is `Some(s)`; else `h = 0.0`, `s = 0.0`. A candidate whose `terrain_height` is `None` is not accepted when a terrain exists. |
| Submerged | If a terrain exists with `water_level_m = Some(l)` and `allow_submerged == false`: `h >= l`. |
| Elevation | `elevation_m.min <= h <= elevation_m.max` |
| Slope | `slope_rad.min <= s <= slope_rad.max` |
| Moisture | `moisture.min <= m <= moisture.max`, with `m = climate.moisture(p)` |
| Temperature | `temperature.min <= t <= temperature.max`, with `t = climate.temperature(p)` |
| Biome | `rule.biomes` is empty, or `biome_at(scene, grid, p)` is `Some(b)` with `b ∈ rule.biomes` (model-terrain-biome §3.1; `grid` is the terrain grid of §4). |

`A_r(T)` is the list of the candidates that pass, in ascending `index`. Only these candidates are visible to other
tiles (§4.6). A candidate that fails a filter is not in `A_r(T)` and is not in `F_r(T)`.

```noema scatter.accept
def scatter.in_range :: field_range -> f64 -> bool.
scatter.in_range(R, V) := field_range.min(R) =< V and V =< field_range.max(R).

def scatter.passes_filters :: scatter_rule -> f64 -> f64 -> f64 -> f64 -> bool.
scatter.passes_filters(Rule, H, S, M, T) :=
    scatter.in_range(elevation_m(Rule), H) and scatter.in_range(slope_rad(Rule), S)
    and scatter.in_range(moisture(Rule), M) and scatter.in_range(temperature(Rule), T).

def scatter.not_submerged :: option(f64) -> bool -> f64 -> bool.
scatter.not_submerged(Some(Level), false, H) := H >= Level.
scatter.not_submerged(_, _, _) := true.
```

The block states the range tests of the table of section 4.5 (inclusive bounds) and the submerged test (`h >= l` when a terrain with `water_level_m = Some(l)` exists and `allow_submerged` is `false`). The other rows of the table (inside the extent, terrain height and slope present, biome membership) are conjuncts of the acceptance with the same inclusive comparisons; a candidate is in `A_r(T)` when it passes the thinning and every row.

### 4.6 Neighbourhood rule: final set F_r(T) (ADR-0703, ADR-0709)

`F_r(T)` is the subset of `A_r(T)` that no neighbouring accepted point removes. For candidate `a` of `A_r(T)`:

1. **Same-rule spacing.** `a` is removed if some `b ∈ A_r(N)` exists with `N` one of the eight neighbours of `T`
   (`N ≠ T`), `key(N) < key(T)` in the lexicographic order of `(ix, iz)`, and `|a − b| < min_distance_m`.
2. **Exclusions.** For each exclusion `e` of the rule: `a` is removed if some `b ∈ A_{target(e)}(N)` exists with `N`
   in the nine tiles `T` and its eight neighbours, and `|a − b| < e.radius_m`. `AllOtherRules` expands to every rule of
   the scene except this rule, each checked with its own radius.

Because `min_distance_m` and every `radius_m` are at most the tile side (§5), any `b` with `|a − b| < radius` lies in
`T` or one of its eight neighbours, so the nine-tile block of rule 2 is exact and no tile two away is read.

Order-independence: rule 1 removes a point only when a point of a lower-keyed tile is present in `A`, never in `F`. Two
conflicting points in two tiles therefore cannot both be removed: the point in the higher-keyed tile is the one
removed. The result depends only on `A` of the neighbourhood, not on the order of tile evaluation.

Within the same tile, `A_r(T)` already satisfies the spacing of rule 1: all Bridson points and all children are pairwise at
least `r` apart (§4.4), and the accepted points are a subset.

Dependency: `F_r(T)` reads `A` of nine tiles for each rule in its exclusion list, and `A` of the tile's own rule. So a change
of `A_s(T)` invalidates `F` of the tile and its eight neighbours for every rule `r` that names `s`, or `AllOtherRules`,
in its exclusions (`incremental.md` §5).

### 4.7 Placement of each accepted member

For each `a ∈ F_r(T)` with index `c = a.index`:

```text
u_member = draw_unit_f64(S_mem,   c)
member   = the first m with  sum_{i<=m} w_i / W  >  u_member      // W = sum of weights, exact f64 partial sums in member order
admitted = feature_admitted(rule.members[member].footprint_m, art.pixels_per_metre, &art.detail)   // ART REQ-ART-014.2
if not admitted: skip a                                           // not emitted; F_r(T) itself is unchanged
u_yaw    = draw_unit_f64(S_yaw,   c)
u_scale  = draw_unit_f64(S_scale, c)
yaw      = 2π · u_yaw
scale    = scale.min + (scale.max − scale.min) · u_scale
y        = terrain_height(p) or 0.0                                // ground snap; scatter members are always grounded
transform = yaw_transform(Vec3(p.x, y, p.z), yaw, scale)         // model-scene `yaw_transform`
instance_seed = S_inst.derive(&StreamKey::new(c.to_string())?)   // a seed per candidate; c in decimal text
key      = member_key(rule, T, c)            // model-scene §3.x
fingerprint = MemberFingerprint(p)                               // §6.1, from the translation and instance_seed above
```

`terrain_height(p)` is the same function, with the same operation order, as the one used by the filters (§4.5), so
`translation.y` equals the filter's height bit for bit. If `member` cannot be found (`u_member` at or above the last
partial sum due to rounding), the last member is used. This is the only tie rule of the member choice and is part of the
algorithm.

Feature admission (ADR-0718). ART's predicate is evaluated at zoom 1 for every candidate that reaches this step, and it has
no zoom parameter (REQ-ART-014.2). `feature_admitted` is the only use of `art`. Because `member` depends only on the
candidate index and the weights, the admission of a candidate is a function of the rule, the art direction and the
candidate index. A refused placement is not stored in `P_r(T)`, while `A_r(T)` and `F_r(T)` (and so every neighbour's rule)
do not change. The art inputs `pixels_per_metre` and `detail` are in the Final key (incremental §4), so a change of either
re-runs the final stage of every tile (incremental §5, class J) and nothing else.

Overrides (§6) are applied after this step. They never change `A` or `F` of any tile.

```noema scatter.member_choice
def scatter.member_scan :: array(f64) -> f64 -> f64 -> u64 -> f64 -> u64.
scatter.member_scan(Weights, W, U, M, Acc) :=
    (   M >= array.len(Weights) - 1 -> array.len(Weights) - 1
    ;   Acc2 is Acc + array.at(Weights, M),
        (   Acc2 / W > U -> M
        ;   scatter.member_scan(Weights, W, U, M + 1, Acc2) ) ).

def scatter.member_index :: array(f64) -> f64 -> u64.
scatter.member_index(Weights, U) := scatter.member_scan(Weights, array.sum_in_order(Weights), U, 0, 0.0).

def scatter.placement_scale :: field_range -> f64 -> f64.
scatter.placement_scale(Scale, U) := field_range.min(Scale) + (field_range.max(Scale) - field_range.min(Scale)) * U.

def scatter.placement_yaw :: f64 -> f64.
scatter.placement_yaw(U) := 2.0 * math.pi * U.
```

The block states the member choice and the yaw and scale of section 4.7. `W` is the sum of the weights, `array.sum_in_order` the `f64` sum from the first member to the last, and the partial sum of member `m` is the sum of the first `m + 1` weights in that order. The result is the first `m` with partial sum divided by `W` above `u_member`, and the last member when none matches: `scatter.member_scan` returns the last index at the last member whatever the comparison says, which is the tie rule of the section (a `u_member` at or above the last partial sum by rounding). The chosen member is `scatter.member_index(Weights, draw_unit_f64(S_mem, c))`.

## 5. Validation

| Check | Code |
|---|---|
| `min_distance_m` in `[0.05, min(64, T)]` | `err:scatter.invalid_range` (`details.field = "min_distance_m"`, `min` = 0.05, `max` = `min(64, T)`) |
| Candidate bound: `4 · (T + r)² / (π · r²) <= MAX_CANDIDATES_PER_TILE` with `T` the tile side and `r = min_distance_m` (ADR-0709) | `err:scatter.invalid_range` (`details.field = "min_distance_m"`, `min` = the smallest admissible `r` for `T` = `T / (sqrt(π · MAX_CANDIDATES_PER_TILE / 4) − 1)`) |
| `density_per_m2 > 0`, finite, and `density_per_m2 · π · min_distance_m² <= 1` | `err:scatter.density_exceeds_spacing` |
| Member count `1..=16`, weights finite and `> 0`, `footprint_m` finite and in `(0, MAX_SCENE_EXTENT_M]`, contents valid (asset in project; generated instance of same document) | `err:scatter.members_invalid` |
| `biomes` each name a biome of the scene, at most 64 entries, no duplicates | `err:scatter.biome_not_found` |
| `scale` range inside `[MIN_PLACEMENT_SCALE, MAX_PLACEMENT_SCALE]` | `err:scatter.invalid_range` |
| Each filter range: `elevation_m` within `limit.env_elevation_abs_max_m`, `slope_rad` within `[0, pi/2]`, `moisture` and `temperature` within `[0, 1]`; both bounds finite, `min <= max`, inside the domain | `err:scatter.invalid_range` (`details.field` names the filter) |
| `cluster.mean_size` in `[1, 64]`, `cluster.radius_m` in `(0, 64]` | `err:scatter.cluster_invalid` |
| Exclusion targets exist, not the rule itself, radius in `(0, min(64, T)]`, at most 16 | `err:scatter.exclusion_invalid` (`details.field = "radius_m"` for a radius above the tile side) |
| Exclusion target is the rule itself (`cmd:scatter.rule_update` only: a created rule has no id before the command) | `err:scatter.exclusion_self` |
| Stream key: explicit key matches the grammar and is unique among the scene's rules | `err:scatter.stream_key_taken` (grammar failure: `err:validate.invalid_name`) |
| Name unique among the scene's scatter rules | `err:scatter.name_taken` |
| Rule count `<= 256` | `err:scatter.limit_exceeded` |

Lemma (candidate budget). For a tile of side `T` and `r = min_distance_m`, every candidate set `C(T)` produced by §4.2 and
§4.4 has pairwise distances at least `r` and lies in `[x0, x0+T) × [z0, z0+T)`. The disks of radius `r/2` around its points
are pairwise disjoint and lie in a square of side `T + r`. Their count is therefore at most `(T + r)² / (π r² / 4)`. Validation
enforces `4 (T + r)² / (π r²) <= MAX_CANDIDATES_PER_TILE`, so no validated rule exceeds the candidate budget. The
admissible spacing for a tile side is `r >= T / (sqrt(π · MAX_CANDIDATES_PER_TILE / 4) − 1)`, which evaluates to about
0.1417 m at `T = 32` and 0.5667 m at `T = 128`. The inequality is evaluated in `f64` with no rounding of `r`.

## 6. Manual edits of members (overrides)

A manual edit of a member is a member-key entry of `Scene::overrides` (model-scene `type:ObjectOverride`). Commands are
`scatter.override_set` and `scatter.override_clear` (`commands-scatter.md`).

### 6.1 Member fingerprint

```text
MemberFingerprint(p) = first 16 bytes of
    blake3::derive_key("eidovra.env.scatter.fingerprint.v1", M)

M (24 bytes, exact order) = LE64(bits(nz(x))) || LE64(bits(nz(zc))) || LE64(p.instance_seed.0)
    x  = p.transform.translation.x,  zc = p.transform.translation.z   (f64; finite by validation)
    nz(v) = v, except that −0.0 is replaced by +0.0 before its bits are taken (no NaN can reach it)
    bits(v) = the IEEE 754 binary64 bit pattern of v as a u64;  LE64(u) = u as 8 bytes, little-endian
```

BLAKE3 derive-key mode with the context string as the context and `M` as the key material (rulings-r1 R3.1; ADR-0713).
No keyed hash under a key derived from the context is used. The fingerprint is a value: `TEST-ENV-119` checks the 16 bytes
for its fixed inputs against the named vector `<V-ENV-FINGERPRINT>` (rulings-r1 R13.1; the vector file and its generating
command are given in `TEST-ENV-119`). For those inputs `M` is the 24 bytes `00 00 00 00 00 00 f8 3f | 00 00 00 00 00 00 00 00 |
ef cd ab 89 67 45 23 01` (`x = 1.5` has bit pattern `0x3FF8000000000000`, `nz(−0.0) = +0.0` has bit pattern `0`, and the seed
is `0x0123_4567_89AB_CDEF` in little-endian order).

The fingerprint covers the placement in the plane and the instance seed, and so it changes when the seed, the tile origin
(extent), the stream key or the candidate's position changes. It does not change under a density, filter, biome,
exclusion, scale or member change, which keep the position and the instance seed of the candidate.

```noema scatter.fingerprint
def scatter.nz :: f64 -> f64.
scatter.nz(V) := (   V == 0.0 -> 0.0 ; V ).

def scatter.fingerprint_input :: f64 -> f64 -> u64 -> bytes.
scatter.fingerprint_input(X, Zc, InstanceSeed) :=
    bytes.concat([u64.le_bytes(f64.bits(scatter.nz(X))), u64.le_bytes(f64.bits(scatter.nz(Zc))), u64.le_bytes(InstanceSeed)]).

def scatter.fingerprint :: f64 -> f64 -> u64 -> bytes.
scatter.fingerprint(X, Zc, InstanceSeed) :=
    bytes.take(blake3.derive_key("eidovra.env.scatter.fingerprint.v1", scatter.fingerprint_input(X, Zc, InstanceSeed)), 16).
```

The block states `MemberFingerprint` of section 6.1 and agrees with the vector of the section: for `x = 1.5`, `zc = -0.0` and the seed `0x0123456789ABCDEF` the input is the 24 bytes `00 00 00 00 00 00 f8 3f 00 00 00 00 00 00 00 00 ef cd ab 89 67 45 23 01`. `scatter.nz` replaces `-0.0` by `+0.0` (`-0.0 == 0.0` holds for `f64`, so the first branch applies to both zeros), `f64.bits` is the IEEE 754 binary64 bit pattern as a `u64`, `u64.le_bytes` is the 8-byte little-endian encoding, and `blake3.derive_key` is BLAKE3 in derive-key mode with the string as the context and the bytes as the key material.

### 6.2 Application and the one orphan definition

Application order in `placements_for_tile`:

```text
for p in placements_r(T):               // F_r(T) after the admission of §4.7; overrides do not change F or the placements
    o = scene.overrides.get(p.key)
    if o is None or o.fingerprint != MemberFingerprint(p): emit p      // no override, or an orphan: not applied
    else if o.hidden: skip (key stays reserved)
    else emit p with transform = o.transform or p.transform, content = o.content or member(p),
                    instance_seed = o.seed or p.instance_seed
```

Orphan. An override `o` at key `k` is an orphan when either `k` is not a placement of the tile (not in `F_r(T)` after the
admission of §4.7) or `o.fingerprint != MemberFingerprint(p)` for the placement `p` of `k`. This is the only orphan definition. Orphan overrides are kept in `overrides`, are not
applied (§6.2 above), are reported by `qry:scatter.override_status`, and are not deleted by a regeneration. EDIT creates one
conflict for each orphan (`incremental.md` §7, REQ-ENV-064).

### 6.3 Placement set of one rule over the scene extent

`scatter_set` returns every placement of one rule over the scene extent, after feature admission (§4.7) and overrides (§6.2),
in member-key order. It is the source of `ScatterSourceValue::placements` (export `generated-sources.md` §3). Its algorithm,
its bound and its ordering are defined in `scatter-set.md`.

```rust
/// The placement set of `rule` over `scene.extent`, after feature admission (§4.7) and overrides (§6.2), in member-key order.
/// `art` is the effective ArtDirection of §4; it is the only argument besides the scene and the rule. `rule` is a value of
/// `scene.scatter_rules`, so its id is in the scene (INV-ENV-001).
pub fn scatter_set(scene: &Scene, art: &ArtDirection, rule: &ScatterRule)
    -> Result<Vec<ScatterPlacement>, EnvError>;
```

## 7. Ordering and determinism

- Every list in §4 is ordered: `C` by creation index, `A` and `F` by candidate index, placements by key, and tile
  results by `TileIndex` ascending in `ix` then `iz`.
- No hash-ordered container appears in the algorithm (contracts §2 rule 7). The fingerprint hash is a value, not a
  container key.
- All floating-point operations are `+ − × ÷ sqrt` and `floor`, or `cos`, `sin`, `atan` from the elementary functions of
  contracts §10.3 (Noema definitions with agreement evidence, ADR-0015), in the order stated. Reassociation is forbidden.

## 8. Edge cases

| Case | Behaviour |
|---|---|
| Tile fully outside the extent | `C(T)` is generated, but every candidate fails the extent test; `A` and `F` are empty. (The tile is skipped without a job when its rectangle does not intersect the extent.) |
| `density_per_m2` tiny, e.g. `1e-6` | Valid. `C` may be non-empty; `A` is usually empty. The result is exact. |
| `min_distance_m` equal to the tile side | Valid. Bridson produces at most a few points per tile; the neighbourhood rule remains exact because `|a − b| < T` reaches only the eight neighbours. |
| Empty `biomes` and no terrain | Every candidate passes the terrain test with `h = 0`, `s = 0`; elevation ranges must include `0` or nothing is placed. |
| Two rules with the same stream key | Rejected with `err:scatter.stream_key_taken`. Two rules sharing a stream would draw identical random values. |
| Candidate exactly on a tile edge | Belongs to the tile whose half-open rectangle contains it; tile membership is `ix = floor((x − extent.min.x) / T)` computed in `f64` with the same rule. |
| Cluster child exactly on the tile edge | Dropped (`child is outside` uses the half-open rectangle). |
| Override whose member's position changed by an extent move | Orphan (§6.2); the member is generated and the override is reported. |

## 9. Performance notes

Memory per tile job: at most `MAX_CANDIDATES_PER_TILE` entries plus the Bridson grid (`ceil(T/(r/√2))²` slots of `u32`),
freed when the job ends. Cost `O(|C| · k)` distance tests. Byte figures are in `limits.md` §6; budgets are in `performance.md`.

## 10. Errors

Errors of this file are `err:scatter.*` (`errors.md`). Every error is returned from the tile job before any output is
produced; a partially computed tile is never stored.
