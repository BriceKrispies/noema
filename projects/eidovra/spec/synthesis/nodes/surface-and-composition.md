# Eidos catalog: repetition, conditionals, parts, symmetry and scattering

Owner: SYN. Operations for control (loops and conditionals), semantic composition of parts, mirroring and symmetry, repetition,
and scattering. Every operation has `catalog_version` 1. Scope arguments are the only arguments of kind scope
(`language/graph-model.md` §5).

## 1. Control

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `map` | `(over: List<T>, body: scope -> U) -> List<U>` | none | M | For `i` in ascending order over `0..len(over)`, evaluates the body with `item = over[i]` and `index = i` and appends its `yield`. When `U` is `Part`, the result is normalized (`semantics/evaluation.md` §5, §8.3). `body` is the scope block; `yield` is its last node. | `limit_exceeded` when `len(over) > max_map_items`; any error of the body |
| `repeat` | `(count: Int, init: T, body: scope -> T) -> T` | none | M | `state := init`; for `i` in `0..count` evaluates the body with `state` and `index = i` and sets `state` to its `yield`. Returns the final `state`. `count = 0` returns `init`. | `invalid_argument` when `count < 0` (arg `count`); `limit_exceeded` when `count > max_repeat_count` |
| `select` | `(cond: Bool, then: T, else: T) -> T` | none | M | Lazy operation. Demands `cond` first, then only the chosen operand, so `then` and `else` are lazy (`semantics/evaluation.md` §3). | any error of the demanded operand |
| `choose` | `(index: Int, cases: List<T>) -> T` | none | M | Lazy operation. Demands `index`, then only `cases[index]`; the other elements of the list literal are not evaluated. `cases` must be a list literal whose elements are names or literals. | `index_out_of_range` when `index` is not in `0..len(cases)` |

Lazy evaluation in `select` and `choose` is the only way a graph decides which nodes run. A node that is not demanded is neither
evaluated nor charged fuel, and the decision depends only on values (`semantics/evaluation.md` §6.4).

Bounded branch depth is the scope depth limit: a `select` nests as a graph and never as recursion (`language/graph-model.md` §8, G2).

## 2. Parts

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `part` | `(key: Str, body: Body, transform: Transform = transform(), tags: List<Str> = [], material: Str = "") -> Part` | `transform` is the value of `transform()` with all defaults (the identity); `tags` empty; `material` `""` | P | `Body` is one of `Mesh3`, `Shape`, `Curve3`, `Raster<Rgba>` (the variable of `language/types.md` §6.1 named `Body`). The part's `emitter` is the path of this call node and its `ordinal` is 0. `key` must match the `SemanticKey` grammar. `tags` are `SemanticTag` values, each matching the same grammar; duplicates are an error, and the remaining tags are sorted bytewise (ADR-0268). `material` `""` means no material; any other value is a material reference name and must satisfy the rule of `material` (§4.1 of `noise-pattern-material.md`: 1 to 64 bytes of `[a-z0-9._-]`). The `fingerprint` is set as in `seeds-and-keys.md` §5.1. | `invalid_argument` for a bad key or tag (arg `key` or `tags`, reason `bad_stream_key`, the reason of `SemanticKey::new`, `semantics/seeds-and-keys.md` §2.1), for a duplicate tag (arg `tags`, reason `duplicate_tag`), for a bad material name (arg `material`, reason `bad_material_name`); `degenerate_geometry` for a Mesh3 with no triangles |
| `part_empty` | `(key: Str, transform: Transform = transform()) -> Part` | identity transform | P | A part with `PartBody::Empty` and the given key and transform, used as a placement anchor. Its emitter is this call node. | `invalid_argument` for a bad key (arg `key`, reason `bad_stream_key`) |
| `parts_of` | `(part: Part) -> Parts` | none | P | The single-element `Parts` containing `part`, normalized. | none |
| `compose` | `(items: List<Part>) -> Parts` | none | P | The parts of `items` in order, normalized (`semantics/evaluation.md` §8.3) and sorted by identity (`language/types.md` §3.1). | `limit_exceeded` above `max_parts` |
| `group` | `(key: Str, items: Parts) -> Parts` | none | P | `items` plus one `part_empty` anchor with `key` emitted by this call node, normalized and sorted. The items keep their keys and transforms; the anchor is the group's placement. | `invalid_argument` for a bad key (arg `key`, reason `bad_stream_key`); `limit_exceeded` above `max_parts` |
| `select_part` | `(parts: Parts, key: Str) -> Part` | none | S | The single part with the given key. | `part_not_found` when there is none; `ambiguous_part` when there is more than one (`details.count`) |

## 3. Mirroring, symmetry and copies

Let `F` be the reflection `diag(±1, ±1, ±1)` with `−1` only on the component named by `axis`. Each operation below normalizes its
result (§2 `compose` rules).

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `mirror` | `(part: Part, axis: Str = "x") -> Parts` | `axis` `"x"` | T | Returns the original part and its mirror. The mirror's key is the original key with each segment `left` replaced by `right` and each `right` by `left` (segments split on `.`). Its emitter is the path of this call node. Its body is reflected: a Mesh3 has each vertex `p` replaced by `F p` and each triangle's second and third indices swapped so the outward winding is kept; a Curve3 has each point reflected; a Shape is reflected only when it is a `Tube` (its curve), other shapes being symmetric about the origin; `Empty` is unchanged. Its transform is `(F t, F R F, s)` for transform `(t, R, s)`, with the scale `s` unchanged. The rotation `F R F` in quaternion form: for a quaternion `(w, v)` and the reflection on `axis` `a`, the result is `(w, v')` with `v'_a = v_a` and `v'_j = −v_j` for the other two components. | `invalid_argument` when `axis` is unknown (arg `axis`); when the key has no `left` or `right` segment (arg `part`, reason `no_side_segment`); when the body is a `Raster` (reason `raster_mirror_unsupported`) |
| `radial` | `(part: Part, count: Int, axis: Str = "y") -> Parts` | `axis` `"y"` | P | `count` copies of `part`, copy `i` rotated by `2π i / count` about `axis` through the origin, applied on the left of the part's transform. Keys are unchanged; the emitter of every copy is this call node, and copies differ only in ordinal `0..count`. | `invalid_argument` for `count` outside `1..=256` or an unknown `axis`; `limit_exceeded` above `max_parts` |
| `array` | `(item: Part, transforms: List<Transform>) -> Parts` | none | P | Copy `i` has transform `transform_compose(transforms[i], item.transform)` and the item's body, key and material. Its emitter is this call node; ordinals are normalized. | `invalid_argument` when a composition is not representable (`transform_compose` rule, reason `non_trs`); `limit_exceeded` above `max_parts`; `invalid_argument` when `transforms` is empty |

## 4. Repetition by scatter

### 4.1 scatter_dart

`scatter_dart` is a generator-level primitive; ENV's `ScatterRule` (`environments/scatter.md`) is a different placement algorithm
for scenes and is not used here (ADR-0260).

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `scatter_dart` | `(count: Int, extent: Vec2<Length>, min_spacing: Length, stream: Str) -> List<Transform>` | none | K | Dart throwing on the ground plane (XZ at `y = 0`, `contracts.md` §7.2). Let `A = 16 · count`. Let `r = min_spacing`. For candidate `k` in `0..A`: `u = draw_unit_f64(s, 2k)`, `v = draw_unit_f64(s, 2k + 1)`, `p = ((u − 0.5) · extent.x, (v − 0.5) · extent.y)` in the `(x, z)` plane. Candidate `p` is accepted when, for every accepted point `q`, `dx·dx + dy·dy >= r·r` with `(dx, dy) = p − q` computed in f64. Accepted point `i` gets the transform with translation `(p.x, 0, p.y)` and rotation `quat_axis_angle(axis: vec3(x: 0, y: 1, z: 0), angle: 2π · draw_unit_f64(s, 2A + i))`, with `axis` the `Vec3<Dimensionless>` of `Int` components. The result has `count` transforms in acceptance order. `s` is the stream seed of `stream` (`semantics/seeds-and-keys.md` §2.2). The loop stops as soon as `count` points are accepted. | `invalid_argument` for `count` outside `1..=4096`, a non-positive extent component or spacing (args `extent`, `min_spacing`), or a bad `stream`; `scatter_exhausted` when fewer than `count` candidates are accepted within `A` (`details`: `placed`, `requested`, `attempts` = `A`) |

**Grid evaluation (exact).** The acceptance test is evaluated over a uniform grid, which gives the same results as testing every
accepted point. Let `c = (r / 2) · (1 + 2^-20)`. The cell of `p` is `(floor((p.x + extent.x / 2) / c), floor((p.y + extent.y / 2) / c))`,
stored in an ordered map from cell to the accepted point in it. Two points in one cell are closer than `c√2 < r`, so a cell holds at
most one accepted point, and a candidate needs to be tested only against the accepted points in the 5×5 block of cells around its
own cell. A point in a cell at index distance 3 or more is at distance at least `2c = r(1 + 2^-20) > r` in that axis, so it can never
fail the test; the margin `2^-20 · r` exceeds the rounding error of the cell index computation, so no conflict is missed. The
result is identical to the brute-force test, and an acceptance criterion checks this against brute force.

**Fuel.** The charge is class `K` with `C_max = 25 · A` (at most 25 cell tests per candidate), made before the first draw:
`1 + ceil((A + 25 · A) / 16) = 1 + 26 · count`. For `count = 4096` this is 106,497, far inside `max_fuel`. A run whose fuel does not
fit fails with `fuel_exhausted` before any draw.

Indices consumed: `0..2A + count`. A candidate that is rejected still consumes its two draws, so the sequence is fixed by `(s, A)`.

## 5. Requirements and tests

REQ-SYN-029 and REQ-SYN-030 in `requirements-runtime.md`. Golden tests: `tests.md` §4.
