# Skinning: linear blend skinning, weight invariants, topology remap and export quantization

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md) §7.
Evaluation: [transform-fk.md](transform-fk.md). Automatic weights: [generation.md](generation.md).

Skin weights are a single representation: the `Skin` component's `SkinWeights` (data-structures §7).
`Mesh3` carries no skin (ADR-0308). Vertices are the node's `Geometry` mesh vertices, in node-local
(object) space, authored in the skeleton's bind pose.

## 0. Frame of the skin

The palette of §3 maps skin-space vertices through the bind and evaluated transforms of the skeleton, which are
expressed in the object space of the node that carries the `Skeleton` component (data-structures.md §0). A `Skin`
is therefore valid only on that same node: its `Geometry` vertices and its skeleton share one object space, and
no transform between two node spaces is defined. Commands and queries that address a `Skin` by `node` refuse any
other node with `err:skin.node_mismatch` (`node`, `skeleton_node`) before they read the geometry (commands.md §4.4,
§5), and the stored-state form of the same rule (a `Skin` whose node does not carry the `Skeleton`) is requested of DATA
(DEF-DATA-R11-811). The rest of this file applies to the one node of the asset that carries the
Skeleton.

## 1. Deformation method

**Linear blend skinning (LBS) is the only deformation method in version 1** (ADR-0550). Dual quaternion
skinning is not provided. The reasons, recorded in the ADR: LBS is the palette-of-matrices form that
engines accept directly; it reproduces every rigid bone transform exactly; its volume loss under large
twists is accepted and not compensated; and dual quaternion blending would add a second evaluation path
with a hemisphere sign rule and its own normalisation, with no gain in the exports this specification
defines.

## 2. Palette

Let the bind pose's world transforms be `B(b)` and the posed world transforms be `W(b)` (transform-fk.md
§2.2). The palette entry of bone `b` is the rigid transform

```text
M(b) = W(b) ∘ inverse(B(b))
```

`inverse` of a rigid transform `(R, t)` is `(Rᵀ, −Rᵀ·t)`, computed in `f64`. In the rest pose with the
bind pose equal to the rest pose, `M(b) = identity` for every bone.

The palette is indexed by export index (data-structures §4.3). Its inverse bind transforms
`inverse(B(b))` are part of the export (section 7).

## 3. Vertex evaluation

For vertex `v` with rest position `x` (object space, in the bind pose) and rest normal `n`, and influence
list `(b_1, w_1), …, (b_m, w_m)` with `1 ≤ m ≤ 4`, sorted by export index for the evaluation:

```text
x' = Σ_{i=1..m} w_i · ( M(b_i) · x )             // affine point transform, summed by fixed_tree_reduce in list order (see below)
n' = normalize( Σ_{i=1..m} w_i · ( R(M(b_i)) · n ) )
```

Each sum over `i = 1..m` is `fixed_tree_reduce(items, +)` (data-structures §0) over the `m` terms `t_i = w_i · (…)` in list order; its tree is `ReductionTree::new(m)`, and for `m ≤ 4` that tree is the left-to-right fold `((t_1 + t_2) + t_3) + t_4`. Only the operations `+` and `×` are used (no FMA, contracts §10 rule 2).
`normalize` divides by `sqrt(dot)` (`GEO_EPS_DIR` for degeneracy). A zero-length normal sum (only
possible with opposing rotations of equal weight) keeps the rest normal rotated by the first
influence's rotation.

**Notation of the formula blocks of this file.** The notation of the formula blocks of transform-fk.md and ik.md applies: arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `A²` is `A * A`; `vec3.*`, `quat.*` and `math.*` are the operations of GEO and the elementary functions of contracts §10 rule 3, `fk.compose`, `fk.inverse` and `fk.local` are the blocks `fk.world` and `fk.rest_edit` of transform-fk.md, and `math.round_half_even` converts `f64` to an integer by round half to even (contracts §10 rule 7). `array.sort(A, Before)` is a sort by the strict order `Before`, and `array.fold1(A, Op)` is the left-to-right fold that starts from the first element, `((t_1 + t_2) + t_3) + t_4`, which is `fixed_tree_reduce` for at most 1024 terms (data-structures.md §0). The block and the text beside it must agree.


```noema skin.deform
def skin.palette :: rigid -> rigid -> rigid.
skin.palette(World, Bind) := fk.compose(World, fk.inverse(Bind)).

def skin.point :: rigid -> vec3 -> vec3.
skin.point(Rigid(Q, P), X) := vec3.add(quat.rotate(Q, X), P).

def skin.position_term :: rigid -> f64 -> vec3 -> vec3.
skin.position_term(M, W, X) := vec3.scale(W, skin.point(M, X)).

def skin.normal_term :: rigid -> f64 -> vec3 -> vec3.
skin.normal_term(Rigid(Q, _), W, N) := vec3.scale(W, quat.rotate(Q, N)).

def skin.position :: array(infl) -> map -> vec3 -> vec3.
skin.position(Infl, Palette, X) :=
    array.fold1(array.map(skin.position_term_of(Palette, X), Infl), vec3.add).

def skin.position_term_of :: map -> vec3 -> infl -> vec3.
skin.position_term_of(Palette, X, Infl(B, W)) := skin.position_term(map.get(Palette, B), W, X).

def skin.normal_term_of :: map -> vec3 -> infl -> vec3.
skin.normal_term_of(Palette, N, Infl(B, W)) := skin.normal_term(map.get(Palette, B), W, N).

def skin.normal :: array(infl) -> map -> vec3 -> vec3.
skin.normal(Infl, Palette, N) :=
    Sum is array.fold1(array.map(skin.normal_term_of(Palette, N), Infl), vec3.add),
    (   skin.normal_degenerate(vec3.length(Sum)) ->
        First is array.at(Infl, 0),
        quat.rotate(skin.rotation_of(map.get(Palette, skin.bone_of(First))), N)
    ;   vec3.normalize(Sum) ).

def skin.normal_degenerate :: f64 -> bool.
skin.normal_degenerate(L) := L < geo.eps_dir.
```

The block restates §2 and §3. `M(b) = W(b) ∘ inverse(B(b))` is `fk.compose(W, fk.inverse(B))`, the point transform is `R · x + t`, and each of the two sums is the left fold of the terms `w_i · (…)` in list order, which starts from the first term (so no `0 + t_1` is formed) and uses only `+` and `*`. The normal is `normalize(Σ w_i · (R(M(b_i)) · n))`. A normal sum is "zero-length", the predicate `skin.normal_degenerate`, when its length is below `GEO_EPS_DIR` (`geo.eps_dir`): the comparison is on the length, it is strict, and the threshold is absolute, not relative to the terms. The block defines the predicate. When it holds the result is the rest normal rotated by the rotation of the first influence, as the text says. `skin.rotation_of` and `skin.bone_of` are the field accessors of a palette entry and of an influence.

### REQ-RIG-030 — Linear blend skinning evaluates the palette exactly

- **Statement:** Skinned positions and normals are the LBS formulas of §3 applied to the palette of §2, evaluated in list order.
- **Priority:** must

#### AC-RIG-030.1 — Rest reproduction

- **Criterion:** For 10,000 random skeletons and skins evaluated at `Pose::rest()` with the bind pose equal to the rest pose, every skinned position equals its rest position within `GEO_EPS_POS` (1e-9 m) and every normal equals its rest normal within 1e-12, in 100% of vertices.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m and 1e-12)

```formal
statement := all(C, rig.skin_at_rest_case, all(I, u64,
        holds(I < skin.vertex_count(skin(C)) and bind_pose(skeleton(C)) == pose.rest())
        => holds(vec3.length(vec3.sub(skin.position(skin.influences_at(skin(C), I),
                                                     skin.palette_map(skeleton(C), pose.rest(), bind_pose(skeleton(C))),
                                                     skin.position_at(skin(C), I)),
                                      skin.position_at(skin(C), I))) =< 1.0e-9
                 and vec3.length(vec3.sub(skin.normal(skin.influences_at(skin(C), I),
                                                      skin.palette_map(skeleton(C), pose.rest(), bind_pose(skeleton(C))),
                                                      skin.normal_at(skin(C), I)),
                                          skin.normal_at(skin(C), I))) =< 1.0e-12))).
evidence := sampled(gen.SkeletonSkinRest, 10000).
```

#### AC-RIG-030.2 — Single-influence vertices follow their bone

- **Criterion:** For 10,000 random vertices with a single influence of weight 1, the skinned position equals `M(b)·x` within 1e-12 on each coordinate and the skinned normal equals `R(M(b))·n` within 1e-12, in 100% of vertices.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.single_influence_vertex_case,
        holds(array.len(influences(C)) == 1 and weight(array.at(influences(C), 0)) == 1.0)
        => holds(vec3.max_component_diff(skin.position(influences(C), palette(C), position(C)),
                                         skin.point(map.get(palette(C), bone_of(array.at(influences(C), 0))), position(C))) =< 1.0e-12
                 and vec3.max_component_diff(skin.normal(influences(C), palette(C), normal(C)),
                                             quat.rotate(rotation(map.get(palette(C), bone_of(array.at(influences(C), 0)))), normal(C))) =< 1.0e-12)).
evidence := sampled(gen.SingleInfluenceVertexCase, 10000).
```

## 4. Influence invariants

### INV-RIG-003 — Every skin vertex has a valid influence list

- **Statement:** For every vertex of a `SkinWeights`, the influence list has between 1 and 4 entries; the bones are distinct and belong to the skeleton; the weights lie in `[0, 1]`; the weights sum to 1 within `RIG_SKIN_WEIGHT_SUM_TOLERANCE` (1e-12); and the list is sorted by ascending `Id<Bone>` (ADR-0563).
- **Verification:** property

```formal
statement := all(C, rig.skin_case, all(I, u64,
        holds(I < skin.vertex_count(skin(C)))
        => (holds(array.len(skin.influences_at(skin(C), I)) >= 1 and array.len(skin.influences_at(skin(C), I)) =< 4
                  and f64.abs(array.fold1(array.map(weight, skin.influences_at(skin(C), I)), f64.add) - 1.0) =< limit.rig_skin_weight_sum_tolerance)
            & all(J, u64,
                holds(J < array.len(skin.influences_at(skin(C), I)))
                => holds(map.has(bones(skeleton(C)), bone_of(array.at(skin.influences_at(skin(C), I), J)))
                         and 0.0 =< weight(array.at(skin.influences_at(skin(C), I), J)) and weight(array.at(skin.influences_at(skin(C), I), J)) =< 1.0))
            & all(J, u64,
                holds(J + 1 < array.len(skin.influences_at(skin(C), I)))
                => holds(id.lt(bone_of(array.at(skin.influences_at(skin(C), I), J)), bone_of(array.at(skin.influences_at(skin(C), I), J + 1)))))))).
evidence := universal.
```

### REQ-RIG-031 — Influence lists are bounded, normalised and ordered

- **Statement:** Every stored influence list satisfies INV-RIG-003. The normalisation of raw weights is the rule of §4.1, applied by every command that writes weights.
- **Priority:** must

#### AC-RIG-031.1 — Normalisation of raw weights

- **Criterion:** For 100,000 random raw weight lists of 1 to 8 positive entries over distinct bones, the normalised list has at most 4 entries, the 4 largest raw weights are kept (ties keep the entry with the lower `Id<Bone>`), the kept weights sum to 1 within 1e-12, and the list is sorted by ascending `Id<Bone>`, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(L, array(raw_entry),
        holds(array.len(L) >= 1 and array.len(L) =< 8
              and array.all(L, skin.positive)
              and array.len(array.sort(array.map(bone_of, L))) == array.len(L))
        => (holds(array.len(skin.normalise(L)) =< 4)
            & all(J, u64, all(K, u64,
                holds(J < array.len(L) and K < array.len(L)
                      and array.any(array.map(bone_of, skin.normalise(L)), Same(bone_of(array.at(L, J))))
                      and (\+ array.any(array.map(bone_of, skin.normalise(L)), Same(bone_of(array.at(L, K))))))
                => holds(skin.before(array.at(L, J), array.at(L, K)))))
            & holds(f64.abs(array.fold1(array.map(weight, skin.normalise(L)), f64.add) - 1.0) =< 1.0e-12)
            & all(J, u64,
                holds(J + 1 < array.len(skin.normalise(L)))
                => holds(id.lt(bone_of(array.at(skin.normalise(L), J)), bone_of(array.at(skin.normalise(L), J + 1))))))).
evidence := sampled(gen.RawWeightList, 100000).
```

#### type:WeightListRule — The five ways a raw weight list is refused

- **Owner:** RIG

```rust
/// The classes of AC-RIG-031.2. `AbsentBone` is refused with `err:bone.not_found`; the other four with `err:skin.influence_invalid`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WeightListRule { Negative, NonFinite, ZeroSum, TooManyRaw, AbsentBone }
```

#### AC-RIG-031.2 — Rejected weight lists

- **Criterion:** A raw list with a negative entry, a non-finite entry, a zero sum, or more than `RIG_SKIN_RAW_MAX_INFLUENCES` (32) entries is rejected with `err:skin.influence_invalid` (details: `vertex`, `rule`; `rule = "too_many_raw"` for the 32-entry limit, commands.md section 3), and a raw list that names a bone absent from the skeleton is rejected with `err:bone.not_found` (commands.md section 4.4, decision table row 10); in every case no partial write occurs; zero exceptions in 10,000 generated lists per rule (five rules).
- **Verification:** exhaustive
- **Class:** exact


```formal
statement := all(K, weight_list_rule, all(C, rig.rejected_weight_list_case, all(R, cmd_result,
        holds(R == cmd:skin.set_weights(document(C), asset(C), node(C), entries(C), state(C)))
        => holds(state_hash(cmd.state_after(R, state(C))) == state_hash(state(C))
                 and (K == AbsentBone() => R == Err("bone.not_found"))
                 and (K \== AbsentBone() => (R == Err("skin.influence_invalid")
                                             and err.has_detail(R, "vertex") and err.has_detail(R, "rule")))
                 and (K == TooManyRaw() => err.detail(R, "rule") == "too_many_raw"))))).
evidence := sampled_each(gen.RejectedWeightList, 10000).
```

#### AC-RIG-031.3 — Bone commands leave stored influence lists unchanged

- **Criterion:** For 10,000 random skeletons with skins, after one `cmd:bone.create`, one `cmd:bone.update` that changes a parent or a head, or one `cmd:bone.remove` of a bone that no skin references, every stored influence list of every surviving bone is bit-identical to its previous value, and the export index of every bone equals its position in the order of data-structures §4.3 of the new skeleton (not of the old one), in 100% of cases. INV-RIG-003 holds afterwards for every vertex.
- **Verification:** property
- **Class:** exact

```noema skin.normalise
def skin.before :: raw_entry -> raw_entry -> bool.
skin.before(Raw(B1, W1), Raw(B2, W2)) := W1 > W2 or (W1 == W2 and id.lt(B1, B2)).

def skin.by_bone :: infl -> infl -> bool.
skin.by_bone(Infl(B1, _), Infl(B2, _)) := id.lt(B1, B2).

def skin.positive :: raw_entry -> bool.
skin.positive(Raw(_, W)) := W > 0.

def skin.scale_entry :: f64 -> raw_entry -> infl.
skin.scale_entry(Total, Raw(B, W)) := Infl(B, W / Total).

def skin.raw_weight :: raw_entry -> f64.
skin.raw_weight(Raw(_, W)) := W.

def skin.normalise :: array(raw_entry) -> array(infl).
skin.normalise(Entries) :=
    Kept is array.take(array.sort(array.filter(skin.positive, Entries), skin.before), 4),
    Total is array.fold1(array.map(skin.raw_weight, Kept), f64.add),
    array.sort(array.map(skin.scale_entry(Total), Kept), skin.by_bone).
```

The block restates the four steps: entries with `ω = 0` are dropped, the rest are sorted by `ω` descending with ties by ascending `Id<Bone>` and the first 4 are kept, `w_i = ω_i / Σ kept ω` with the sum folded left to right in the order of step 2, and the kept entries are sorted by ascending `Id<Bone>`. The input satisfies the precondition of the rule (every `ω_i ≥ 0` and finite, `Σ ω_i > 0`); a list that breaks it is refused before this function by the write rules of commands.md.

```formal
statement := all(C, rig.bone_op_case, all(R, cmd_result,
        holds(R == rig.run_bone_op(bone_op(C), state(C)) and result.is_ok(R))
        => (holds(skin.bits(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)))
                  == skin.bits(skin.of(state(C), asset(C), node(C))))
            & all(I, u64,
                holds(I < array.len(export_order(skeleton.of(cmd.state_after(R, state(C)), asset(C), node(C)))))
                => holds(export_index(skeleton.of(cmd.state_after(R, state(C)), asset(C), node(C)),
                                      id(array.at(export_order(skeleton.of(cmd.state_after(R, state(C)), asset(C), node(C))), I))) == I))
            & all(V, u64,
                holds(V < skin.vertex_count(skin.of(cmd.state_after(R, state(C)), asset(C), node(C))))
                => (holds(array.len(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V)) >= 1
                          and array.len(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V)) =< 4
                          and f64.abs(array.fold1(array.map(weight, skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V)), f64.add) - 1.0) =< limit.rig_skin_weight_sum_tolerance)
                    & all(J, u64,
                        holds(J < array.len(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V)))
                        => holds(map.has(bones(skeleton.of(cmd.state_after(R, state(C)), asset(C), node(C))),
                                         bone_of(array.at(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V), J)))
                                 and 0.0 =< weight(array.at(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V), J))
                                 and weight(array.at(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V), J)) =< 1.0))
                    & all(J, u64,
                        holds(J + 1 < array.len(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V)))
                        => holds(id.lt(bone_of(array.at(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V), J)),
                                       bone_of(array.at(skin.influences_at(skin.of(cmd.state_after(R, state(C)), asset(C), node(C)), V), J + 1)))))))))).
evidence := sampled(gen.BoneOpCase, 10000).
```

### 4.1 Normalisation rule

Given raw entries `(b_i, ω_i)` with `ω_i ≥ 0`, finite, and `Σ ω_i > 0`:

1. Drop entries with `ω_i = 0`.
2. Sort by `ω` descending, ties by ascending `Id<Bone>`; keep the first 4.
3. `w_i = ω_i / Σ kept ω`, where the sum is `fixed_tree_reduce(kept ω values, +)` over the kept entries in the order of step 2, with tree `ReductionTree::new(k)` for `k ≤ 4` kept entries, which is the left-to-right fold (data-structures §0).
4. Sort the kept entries by ascending `Id<Bone>`.

The rule is invariant under a common positive scale of all `ω_i`. Automatic weights rely on this
invariance to evaluate in a shifted log scale without underflow (generation.md §3.1).

## 5. Topology remap (VertexMap merge)

Commands that change the vertex count return a chain of `VertexMap`s, one per subdivision level (GEO `mesh3.md`,
`subdivision.md` `level_maps`; a single-level edit returns a chain of one). The same transaction must apply
`skin.remap_vertices` with that chain (ADR-0308; commands.md). The merge runs over the **composed** chain (ADR-0567):

1. **Composition.** For a chain of `L` maps (`L ≤ MAX_SUBDIVIDE_LEVELS` = 4), expand the chain for each new vertex of
   the final level: the composed origin list is `[(o_1, α_1), …, (o_k, α_k)]`, where the `o_j` are original vertices and
   the `α_j` are the weights of the paths through the chain summed per original vertex (`k ≤ 2^L`, AC-GEO-054.3). The
   composed weights are finite, in `[0, 1]`, and sum to 1 (GEO `GEO_EPS_WEIGHT`).
2. **Merge.** The composed weights are not truncated before composition. For each new vertex:

```text
raw(bone) = Σ_j α_j · w_{o_j}(bone)          // fixed_tree_reduce over j in composed origin order, tree ReductionTree::new(k), k ≤ 16; bones in ascending Id<Bone> order
keep the 4 largest raw entries (ties by lower Id<Bone>, rulings-r1 R6.8), normalise by §4.1
```

A new vertex whose composed origin is empty is a fresh vertex. Fresh vertices are allowed only in the final map of a
chain; an empty entry in an intermediate map is refused (`err:skin.map_mismatch`).

A fresh vertex's influence list is the single entry
`(nearest_bone, 1.0)`, where `nearest_bone` is the bone whose bind rest segment is nearest to the vertex's
bind position. The distance is the Euclidean distance from the vertex's bind position to the closed segment
from the bind head to the bind tail of the bone, both taken from the bind world transforms `B(b)`:
the head is `p_bind(b)` and the tail is `p_bind(b) + length(b) · (q_bind(b) · X)`. Ties between bones at equal
distance go to the lower export index.

Removed old vertices are dropped; the origin lists reference old indices, which the map defines.

The same fresh-vertex rule applies to `cmd:skin.set_weights` on a node whose `Skin` is created by that command
(commands.md, `cmd:skin.set_weights`). A node that has a Skeleton but no `Skin` has no influence lists to merge:
`cmd:skin.remap_vertices` validates its chain (`err:skin.map_mismatch`), changes nothing and creates no `Skin`
(commands.md §4.4).

### REQ-RIG-033 — Topology changes carry skin by the VertexMap merge

- **Statement:** `skin.remap_vertices` replaces the influence list of every new vertex by the merge of §5 over the composed chain and leaves no vertex without influences. The first map's `old_count` must equal the current vertex count, and each map's `new_count` must equal the next map's `old_count`.
- **Priority:** must

#### AC-RIG-033.1 — Merge matches the weighted average

- **Criterion:** For 10,000 random chains of one to four subdivision level maps with composed origin lists of 1 to 16 original parents and random valid skins, the raw merged influence vector of every new vertex equals the weighted average of its composed parents' vectors (before the 4-entry truncation) within 1e-12 whenever the union of those parents' bones has at most 4 entries, and the merged vector has the sum 1 within 1e-12 and at most 4 entries, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.remap_merge_case, all(V, u64,
        holds(V < skin.vertex_count(skin.remapped(skin(C), vertex_maps(C))) and array.len(skin.composed_origins(vertex_maps(C), V)) >= 1
              and array.len(skin.composed_origins(vertex_maps(C), V)) =< 16
              and array.len(vertex_maps(C)) >= 1 and array.len(vertex_maps(C)) =< 4)
        => ((holds(array.len(skin.union_bones(skin(C), skin.composed_origins(vertex_maps(C), V))) =< 4)
             => all(B, id(bone),
                  holds(array.any(skin.union_bones(skin(C), skin.composed_origins(vertex_maps(C), V)), Same(B)))
                  => holds(f64.abs(skin.weight_of(skin.influences_at(skin.remapped(skin(C), vertex_maps(C)), V), B)
                                   - skin.merge_raw(B, skin.composed_origins_with_skin(skin(C), vertex_maps(C), V), 0, 0.0)) =< 1.0e-12)))
            & holds(f64.abs(array.fold1(array.map(weight, skin.influences_at(skin.remapped(skin(C), vertex_maps(C)), V)), f64.add) - 1.0) =< 1.0e-12
                    and array.len(skin.influences_at(skin.remapped(skin(C), vertex_maps(C)), V)) =< 4)))).
evidence := sampled(gen.RemapMergeCase, 10000).
```

#### AC-RIG-033.2 — Fresh vertices and map mismatch

- **Criterion:** For 10,000 random maps with fresh vertices, each fresh vertex receives exactly one influence whose bone is the nearest bone of §5 (computed from the bind transforms, Euclidean distance to the closed segment), with weight 1, in 100% of cases. A chain whose first `old_count` differs from the current vertex count, whose consecutive maps do not match, or which holds a fresh vertex in an intermediate map, is rejected with `err:skin.map_mismatch` with details `expected` and `actual` (commands.md section 4.4, `remap.expected` and `remap.actual`: for a first `old_count` that differs, the vertex count and that `old_count`; for consecutive maps that do not match, the `new_count` of map `l` and the `old_count` of map `l + 1`; for a fresh vertex in an intermediate map `l`, the level indices `l` and `l + 1`), in 100% of 1,000 trials.
- **Verification:** property
- **Class:** exact

```noema skin.merge
def skin.weight_of :: array(infl) -> id -> f64.
skin.weight_of(Infl, B) := array.find_or(Infl, B, 0).

def skin.merge_term :: id -> array(origin) -> u64 -> f64.
skin.merge_term(B, Origins, J) :=
    Origin(Alpha, Infl) is array.at(Origins, J),
    Alpha * skin.weight_of(Infl, B).

def skin.merge_raw :: id -> array(origin) -> u64 -> f64 -> f64.
skin.merge_raw(B, Origins, J, Acc) :=
    (   J >= array.len(Origins) -> Acc
    ;   skin.merge_raw(B, Origins, J + 1, Acc + skin.merge_term(B, Origins, J)) ).

def skin.merge_vertex :: array(origin) -> array(id) -> array(infl).
skin.merge_vertex(Origins, BonesAscending) :=
    skin.normalise(array.map(skin.merge_entry(Origins), BonesAscending)).

def skin.merge_entry :: array(origin) -> id -> raw_entry.
skin.merge_entry(Origins, B) := Raw(B, skin.merge_raw(B, Origins, 1, skin.merge_term(B, Origins, 0))).
```

The block restates the merge of §5 for one new vertex: for every bone `b` (the union of the bones of the composed parents, in ascending `Id<Bone>` order) `raw(b) = Σ_j α_j · w_{o_j}(b)`, folded left to right over `j` in composed origin order starting from the first term, a parent that does not hold `b` contributing the weight 0; the four largest raw entries are then kept and normalised by `skin.normalise`, which implements the tie rule (lower `Id<Bone>`). The composition of the chain into the origin list `[(o_1, α_1), …]` is the text of step 1 (GEO `GEO_EPS_WEIGHT`) and is not restated. A vertex with an empty composed origin list is a fresh vertex.

```noema skin.nearest
def skin.closest_on_segment :: vec3 -> vec3 -> vec3 -> vec3.
skin.closest_on_segment(P, A, B) :=
    D is vec3.sub(B, A),
    T is vec3.dot(vec3.sub(P, A), D) / vec3.dot(D, D),
    Tc is math.min(1, math.max(0, T)),
    vec3.add(A, vec3.scale(Tc, D)).

def skin.nearest_step :: vec3 -> array(bind_bone) -> u64 -> u64 -> f64 -> u64.
skin.nearest_step(P, Bones, I, Best, BestDist) :=
    (   I >= array.len(Bones) -> Best
    ;   Bone is array.at(Bones, I),
        Dist is vec3.length(vec3.sub(P, skin.closest_on_segment(P, skin.bind_head(Bone), skin.bind_tail(Bone)))),
        (   Dist < BestDist -> skin.nearest_step(P, Bones, I + 1, I, Dist)
        ;   skin.nearest_step(P, Bones, I + 1, Best, BestDist) ) ).

def skin.nearest_bone :: vec3 -> array(bind_bone) -> u64.
skin.nearest_bone(P, Bones) :=
    First is array.at(Bones, 0),
    skin.nearest_step(P, Bones, 1, 0,
        vec3.length(vec3.sub(P, skin.closest_on_segment(P, skin.bind_head(First), skin.bind_tail(First))))).

def skin.bind_tail :: bind_bone -> vec3.
skin.bind_tail(Bone) :=
    vec3.add(skin.bind_head(Bone), vec3.scale(skin.bind_length(Bone), quat.rotate(skin.bind_rotation(Bone), Vec3(1, 0, 0)))).
```

The block restates the fresh-vertex rule: the bones are taken in ascending export index, the distance is the Euclidean distance `|P − c|` from the vertex's bind position `P` to the nearest point `c` of the closed segment from the bind head `p_bind(b)` to the bind tail `p_bind(b) + length(b) · (q_bind(b) · X)`, and a later bone replaces the best one only when its distance is strictly smaller, so ties go to the lower export index. The point `c` is `skin.closest_on_segment(P, A, B)`, defined in the block `skin.nearest` below: the projection parameter `t = dot(P − A, B − A) / dot(B − A, B − A)` is clamped to `[0, 1]` (one division), and `c = A + t · (B − A)`. The segment length is at least `RIG_BONE_LENGTH_MIN`, so the division is by a positive value. The same function serves the Euclidean distance `d_E(v, S_b)` of generation.md §3.1.


```formal
statement := all(C, rig.fresh_vertex_remap_case, all(V, u64,
        holds(V < skin.vertex_count(skin.remapped(skin(C), vertex_maps(C)))
              and array.len(skin.composed_origins(vertex_maps(C), V)) == 0)
        => holds(skin.influences_at(skin.remapped(skin(C), vertex_maps(C)), V)
                 == [Infl(id(array.at(export_order(skeleton(C)),
                                      skin.nearest_bone(mesh.vertex(mesh(C), V), skin.bind_bones(skeleton(C))))),
                          1.0)])))
    & all(C, rig.mismatched_chain_case,
        holds(array.len(vertex_maps(C)) >= 1
              and remap.chain_mismatch(state(C), asset(C), node(C), vertex_maps(C)))
        => holds(cmd:skin.remap_vertices(state(C), document(C), asset(C), node(C), vertex_maps(C)) == Err("skin.map_mismatch")
                 and err.detail(cmd:skin.remap_vertices(state(C), document(C), asset(C), node(C), vertex_maps(C)), "expected")
                     == remap.expected(node.vertex_count(state(C), asset(C), node(C)), vertex_maps(C))
                 and err.detail(cmd:skin.remap_vertices(state(C), document(C), asset(C), node(C), vertex_maps(C)), "actual")
                     == remap.actual(node.vertex_count(state(C), asset(C), node(C)), vertex_maps(C)))).
evidence := [sampled(gen.FreshVertexRemapCase, 10000), sampled(gen.MismatchedChainCase, 1000)].
```

## 6. Export quantization

Engines receive four `u8` bone indices and four `u16` weights per vertex. The entries of a vertex are first
sorted by ascending export index, which is the order of the export. Quantization converts the
normalised weights `w_i` as follows.

```text
raw_i = w_i · 65535
q_i   = round_half_even(raw_i)                 // for each kept entry
D     = 65535 − Σ q_i                          // integer, |D| ≤ 4 for ≤ 4 entries
while D ≠ 0:
    pick the entry with the largest signed remainder in the direction of D:
        if D > 0: the entry with the largest (raw_i − q_i) among those with q_i < 65535
        if D < 0: the entry with the smallest (raw_i − q_i) among those with q_i > 0
    ties: lower export index
    q_i ← q_i + sign(D);  D ← D − sign(D)
```

Unused slots are index 0 with weight 0. The exported index of entry `i` is its export index (a `u8`
because `RIG_MAX_BONES` is 256).

```noema skin.quantise
def skin.quant_entry :: infl -> quant.
skin.quant_entry(Infl(B, W)) :=
    Raw is W * 65535,
    Quant(B, Raw, math.round_half_even(Raw)).

def skin.quant_sum :: array(quant) -> i64.
skin.quant_sum(Es) := array.fold1(array.map(skin.quant_q, Es), i64.add).

def skin.pick :: array(quant) -> i64 -> u64 -> option(u64) -> option(u64).
skin.pick(Es, Dir, I, Best) :=
    (   I >= array.len(Es) -> Best
    ;   skin.pick(Es, Dir, I + 1, skin.pick_better(Es, Dir, I, Best)) ).

def skin.pick_better :: array(quant) -> i64 -> u64 -> option(u64) -> option(u64).
skin.pick_better(Es, Dir, I, Best) :=
    Quant(_, Raw, Q) is array.at(Es, I),
    Rem is Raw - Q,
    (   Dir > 0 and Q >= 65535 -> Best
    ;   Dir < 0 and Q =< 0 -> Best
    ;   case(Best, [None() => Some(I),
                    Some(J) => skin.pick_replace(Es, Dir, I, J, Rem)]) ).

def skin.pick_replace :: array(quant) -> i64 -> u64 -> u64 -> f64 -> option(u64).
skin.pick_replace(Es, Dir, I, J, Rem) :=
    Quant(_, RawJ, QJ) is array.at(Es, J),
    RemJ is RawJ - QJ,
    (   Dir > 0 and Rem > RemJ -> Some(I)
    ;   Dir < 0 and Rem < RemJ -> Some(I)
    ;   Some(J) ).

def skin.settle :: array(quant) -> i64 -> array(quant).
skin.settle(Es, D) :=
    (   D == 0 -> Es
    ;   Sign is ( D > 0 -> 1 ; -1 ),
        case(skin.pick(Es, Sign, 0, None()), [Some(I) =>
            skin.settle(skin.bump(Es, I, Sign), D - Sign)]) ).

def skin.quantise :: array(infl) -> array(quant).
skin.quantise(Weights) :=
    Es is array.map(skin.quant_entry, Weights),
    skin.settle(Es, 65535 - skin.quant_sum(Es)).
```

The block restates §6 for the entries of one vertex already sorted by ascending export index: `raw_i = w_i · 65535` as one `f64` product, `q_i = round_half_even(raw_i)`, and `D = 65535 − Σ q_i` as an exact integer. While `D ≠ 0` one entry is moved by one: for `D > 0` the entry with the largest `raw_i − q_i` among those with `q_i < 65535`, and for `D < 0` the one with the smallest `raw_i − q_i` among those with `q_i > 0`; the entries are scanned in ascending export index and a later entry replaces the chosen one only when strictly better, so ties go to the lower export index. `raw_i − q_i` is one `f64` subtraction. `skin.quant_q` and `skin.bump` are the field accessor and the update `q_i ← q_i + sign(D)`. Unused slots (index 0, weight 0) are added by the export layout and are not entries here. When no entry is eligible for the direction of `D`, the case is unreachable for a vertex that satisfies INV-RIG-003: the bound `|D| ≤ 4` for at most 4 entries and `Σ w_i = 1` within `1e-12` make an eligible entry exist whenever `D ≠ 0`. The block states that as a property and writes no branch for its failure.

### REQ-RIG-032 — Quantized weights sum exactly to 65535

- **Statement:** Export quantization produces, for every vertex, weights whose sum is exactly 65535, whose indices are export indices, and whose deviation from the normalised weights is small.
- **Priority:** must

#### AC-RIG-032.1 — Exact sum and bounded deviation

- **Criterion:** For 1,000,000 random normalised influence vectors of 1 to 4 entries, the quantized weights sum to exactly 65535, every `|q_i − raw_i| ≤ 2`, and every index is in `[0, 255]`, in 100% of vectors.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, rig.influence_vector_case,
        holds(array.len(influences(C)) >= 1 and array.len(influences(C)) =< 4)
        => (holds(skin.quant_sum(skin.quantise(influences(C))) == 65535)
            & all(J, u64,
                holds(J < array.len(influences(C)))
                => holds(f64.abs(f64.of_int(quant_q(array.at(skin.quantise(influences(C)), J))) - quant_raw(array.at(skin.quantise(influences(C)), J))) =< 2.0
                         and export_index(skeleton(C), quant_bone(array.at(skin.quantise(influences(C)), J))) >= 0
                         and export_index(skeleton(C), quant_bone(array.at(skin.quantise(influences(C)), J))) =< 255)))).
evidence := sampled(gen.InfluenceVectorCase, 1000000).
```

## 7. Export layout (per skinned mesh)

| Item | Layout | Source |
|---|---|---|
| Bone indices | `u8 × 4` per vertex, export indices | §6 |
| Bone weights | `u16 × 4` per vertex, sum 65535 | §6 |
| Inverse bind | `f64` affine per bone, in export order, `inverse(B(b))` | §2 |
| Bone names | UTF-8 strings in export order | data-structures §2.1 |

EXP (export) owns the file formats and the conversion of these values to engine precision. RIG owns
their meaning and their order.

## 8. Deformation query

`qry:skin.deform` evaluates the skin for one pose and returns positions and normals in node-local space
(commands.md). Its result is the output of §3 on the `Evaluation` of the pose, with the vertex order of
the `Mesh3`; a node without a `Skin` returns `err:skin.no_skin` (commands.md §5). It never reads a cache and has no effects. It is single-pose: a caller that needs several
poses issues one query per pose.

## 9. Resource limits

| Quantity | Limit |
|---|---|
| Vertices per skin | `MAX_MESH_VERTICES` (1 048 576), GEO |
| Influences per vertex | 4 |
| Bones per skeleton | 256 |
| Skin evaluations per query | one pose per query (no batched form) |
| Vertex count at which automatic weights are a job | `RIG_JOB_VERTEX_THRESHOLD` = 4096 (`Job` of ARCH's `JobKind`, `_interfaces.md`); below it they run inline |
| Vertex count of one skin evaluation | `MAX_MESH_VERTICES` (1 048 576), inline |
| Vertex count of one automatic-weights request, inline or job | `RIG_AUTO_WEIGHT_MAX_VERTICES` (262 144); `MAX_MESH_VERTICES` is refused (generation.md §3.2) |
| Levels in one vertex-map chain | `MAX_SUBDIVIDE_LEVELS` (4), so at most 16 composed parents per vertex (GEO) |

Skinning cost is `O(4 · V)` multiply-adds per evaluated pose. The skin query (`qry:skin.deform`) has no effects and
runs inline (rulings-r1 R2.8): its work is bounded by `MAX_MESH_VERTICES`, so it is never a job (ADR-0564).
A caller that evaluates a sequence of poses multiplies this cost by the number of poses; the budget for such
sequences is a PERF budget (`_interfaces.md`, Consumes, PERF).

## 10. Platform notes

All arithmetic is `f64` (contracts §10). Quantization uses round-half-even (contracts §10 rule 7).
The evaluation is identical on native and wasm32 because it uses only correctly rounded operations.

## 11. Security notes

Influence lists and weights are validated at every boundary (REQ-RIG-031). A skin cannot reference a
bone outside its skeleton because the reference is an id checked at write time and by DATA reference R08
(Reject on removal). Nothing in this file reads files or the network.

## Testing requirements

TEST-RIG-012 to TEST-RIG-014 in [tests.md](tests.md).
