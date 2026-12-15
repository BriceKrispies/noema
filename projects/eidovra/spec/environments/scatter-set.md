# Scatter: placement set of one rule over the scene extent

Owner: ENV. Defines `scatter_set` (scatter.md §6.3), the whole-extent form of the per-tile stages of scatter.md §4 and of the
overrides of scatter.md §6.2. Inputs: `scatter.md` (tiles §2, stages §4, overrides §6), `model-scene.md` (`Scene`, member keys),
`model-terrain-biome.md` (terrain), `limits.md` §4 (the bound). Every section number below without a file name refers to `scatter.md`.

## 1. Function

```rust
/// The placement set of `rule` over `scene.extent`, after feature admission (§4.7) and overrides (§6.2), in member-key order.
/// `art` is the effective ArtDirection of §4; it is the only argument besides the scene and the rule. `rule` is a value of
/// `scene.scatter_rules`, so its id is in the scene (INV-ENV-001).
pub fn scatter_set(scene: &Scene, art: &ArtDirection, rule: &ScatterRule)
    -> Result<Vec<ScatterPlacement>, EnvError>;
```

The function is pure: every input is explicit, and it reads no cache, clock or random source (contracts §2).

## 2. Algorithm

Let `T = tile_m(scene.chunking.tile_m)`, and let the tile grid be the one of §2 (`nx_tiles × nz_tiles`).

1. Candidate and accepted stages. For each tile `(ix, iz)` in ascending `ix`, then ascending `iz`, whose rectangle intersects
   `scene.extent`, compute `C(T)` (§4.2 and §4.4) and `A_r(T)` (§4.5). The terrain argument of §4.5 is `scene.terrains`, which
   holds at most one terrain (requirements-terrain-biome), or `None` when it is empty. Tiles that do not intersect the
   extent are skipped (§8), so their `A` is empty.
2. Final stage. For each computed tile compute `F_r(T)` by §4.6, reading `A` of its neighbours from the set of step 1.
3. Placement. For each `a ∈ F_r(T)` compute the placement of §4.7, including the admission by `art`. A refused member is not emitted.
4. Overrides. For each placement `p`, apply §6.2 in the order given there: an orphan or an absent override emits `p` unchanged;
   a hidden override removes `p`; a non-hidden override replaces `transform` and `instance_seed` where it sets them. The
   `fingerprint` of the emitted placement stays the fingerprint of the generated `p`, the value that §6.2 compares with the
   override. A content replacement of an override does not change `ScatterPlacement`, which names its member by index;
   a consumer that needs the content reads `scene.overrides[key].content` for the placement's `key`.
5. Collect the emitted placements of all tiles, sort them by DATA's `Ord` of `DerivationKey` (model-scene §3.x, member-key
   order), and return them.

## 3. Bound

The count after step 4 must satisfy `count <= MAX_SCATTER_PLACEMENTS_PER_RULE = 1 048 576` (limits §4). Above the bound,
`scatter_set` returns `err:scatter.placement_limit_exceeded` with `details.limit = 1048576` and `details.count`, and it returns
no partial list. The bound is checked once, after step 4, so it does not depend on the order of tile evaluation.

## 4. Ordering and determinism

Each tile's output is determined by its own stage inputs (§4.2 to §4.7, and the neighbour reads of §4.6). The final sort of
step 5 fixes the output order, so the result is independent of the order in which tiles are computed. No hash-ordered
container is used (contracts §2 rule 7).
