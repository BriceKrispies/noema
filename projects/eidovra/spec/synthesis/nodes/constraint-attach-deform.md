# Eidos catalog: constraints, attachment, deformation and articulation

Owner: SYN. Constraint application, attachment of parts to parts, deformation of meshes, and articulation (posing hinged parts
and building joint chains). Every operation has `catalog_version` 1. Skeleton construction is delegated to RIG (`consumes` in
`_interfaces.md`).

## 1. Constraint application

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `constrain` | `(part: Part, min: Vec3<Length>, max: Vec3<Length>, mode: Str = "reject") -> Part` | `mode` `"reject"` | T | `min` and `max` are the allowed box, with `min <= max` componentwise, in the **parent space of the part**, the space in which the part's transform places its body (not the object space of the body). `mode` `"reject"`: let `B` be the axis-aligned bounds of the body in object space, transformed by the part's transform (`Aabb3::transformed`, GEO), so `B` is measured in that same parent space; when `B` is not inside the box (inclusive), the operation fails. `mode` `"clamp"`: each vertex (Mesh3) or each point (Curve3) `p` is replaced by `clamp(transform_point(part.transform, p), min, max)` componentwise, and the transform of the result is the identity transform; the transform is baked into the body, so the box holds in the one space that the result's transform defines. Triangles, key, ordinal and material are unchanged. The bounds of a clamped body are the bounds of its clamped points, which lie inside the box, so a part returned by `clamp` passes `constrain` in `"reject"` mode with the same `min` and `max` (AC-SYN-030.8). A `Shape` body is never clamped (below). An `Empty` body has no bounds: the part is returned unchanged in either mode (no test is made). | `constraint_violated` in reject mode (`measured` = `B`, `min`, `max`); `invalid_argument` for `min > max` (arg `min`), an unknown `mode` (arg `mode`), or a Raster body (reason `raster_unsupported`) |

In clamp mode a `Shape` body is not clamped: the operation fails with `invalid_argument` (arg `part`, reason
`shape_clamp_unsupported`). This is the only behaviour of clamp on a `Shape`. The primitive operations of `nodes/shape-and-topology.md` return `Mesh3` and no catalog operation returns a `Shape`, so a `Shape` body occurs only in parts that a native library produces (`libraries-and-mounts.md` §3, N3). `Shape` stays in the variable `Body` because the type `Part` carries it (`language/types.md` §3.1). Authors clamp by choosing the dimensions of a primitive, or by clamping the `Mesh3` it returns.

## 2. Attachment

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `attach` | `(part: Part, parent: Part, offset: Vec3<Length> = (0, 0, 0), rotation: Vec3<Angle> = (0, 0, 0)) -> Part` | zero offset, zero rotation | S | Places `part` relative to `parent`: `local = transform(translation: offset, rotation: euler_xyz(rotation), scale: (1, 1, 1))`, and the new transform is `transform_compose(parent.transform, local)` composed with `part.transform` on the inside, that is `transform_compose(transform_compose(parent.transform, local), part.transform)`. The body, key, ordinal and material of `part` are unchanged. | `invalid_argument` with reason `non_trs` when a composition is not representable (`transform_compose` rule) |

Both compositions of `attach` use the condition of `transform_compose` (`nodes/catalog-core.md` §4, ADR-0267). The local transform has uniform scale `(1,1,1)`, so a rotated child on a non-uniformly scaled parent fails with `non_trs`, and a child with no rotation succeeds.

Attachment does not check that the parent has a socket or that the child fits it. Sockets and their semantics belong to RIG; an
attachment expressed through a socket is written as an explicit `offset` and `rotation` produced by the author.

## 3. Deformation

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `twist` | `(mesh: Mesh3, axis: Str, angle: Angle, length: Length) -> Mesh3` | none | T | With `a` the unit vector of `axis` and `c = p · a` the axial coordinate of a vertex `p`, the vertex is rotated about the axis through the origin by `θ(c) = angle · c / length`. The linear extension beyond `[0, length]` is intentional. Triangles are unchanged. | `invalid_argument` for `length <= 0` (arg `length`), an unknown `axis`, or `|angle| > π` |
| `bend` | `(mesh: Mesh3, axis: Str, angle: Angle, length: Length) -> Mesh3` | none | T | Bends the mesh into a circular arc of arc length `length` in the plane spanned by `a` (the `axis`) and `b`, where `b` is `e_y` when `axis` is `"x"` or `"z"`, and `e_x` when `axis` is `"y"`. Let `e` be the third axis, `R = length / angle`. For a vertex with coordinates `c = p·a`, `d = p·b`, `k = p·e`: let `s = clamp(c / length, 0, 1)`, `θ = angle · s`. Centreline point `P(s) = (R sin θ, R (1 − cos θ))` in `(a, b)`, tangent `T = (cos θ, sin θ)`, normal `N = (−sin θ, cos θ)`. For `c <= 0`, the vertex is `(c, d)` in `(a, b)` (straight). For `c > 0` the vertex is `P(s) + (c − length·s) · T + d · N` for `c <= length`, and for `c > length` it is `P(1) + (c − length) · T(1) + d · N(1)`. `k` is unchanged. `angle == 0` is the identity. | `invalid_argument` for `length <= 0`, an unknown `axis`, or `|angle| > π` |
| `hinge` | `(part: Part, pivot: Vec3<Length>, axis: Str, angle: Angle) -> Part` | none | S | `axis` maps to the unit vector `"x"` → `vec3(x: 1, y: 0, z: 0)`, `"y"` → `vec3(x: 0, y: 1, z: 0)`, `"z"` → `vec3(x: 0, y: 0, z: 1)`, each a `Vec3<Dimensionless>` (`nodes/catalog-core.md` §4: `Int` components give `Dimensionless`). Let `R = quat_axis_angle(axis: mapped, angle: angle)`. The new transform is `transform_compose(transform(translation: pivot − R·pivot, rotation: R, scale: (1,1,1)), part.transform)`, where `R·pivot` is the GEO action of a quaternion on a vector (`geometry/vectors-transform.md`). Body, key and material are unchanged. | `invalid_argument` for an unknown `axis` (arg `axis`, reason `unknown_axis`) or a non-finite angle |

`bend` and `twist` are exact closed forms. They do not preserve area or volume (no such constraint is part of v1). Mesh orientation is
preserved because every transform is continuous and the Jacobian has positive determinant for `|angle| < π`.

## 4. Articulation

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `joint_chain` | `(points: List<Vec3<Length>>, names: List<Str>) -> Skeleton` | none | S | Builds a RIG `Skeleton` with one chain of `points.len() - 1` bones in node-object space. Bone `i` runs from `points[i]` (its rest head) to `points[i+1]` (its rest tail) and is named `names[i]`; `points[0]` must lie at the node origin (§4.1, rule S3). The operation checks the rules of §4.1 in the order shown, then calls `Skeleton::chain(points, names, ids)` of `eidovra-rig` (`rigging/generation.md` §1.3, type `SkeletonChain`) with `ids[i] = Id::<Bone>::derived(DerivationKey { root: DerivationRoot::GeneratorInstance(EVAL_NEUTRAL_INSTANCE), node_path, semantic_key: SemanticKey::new(names[i]), ordinal: 0 })`, where `node_path` is the node path of the evaluating node (contracts §6.3) and `EVAL_NEUTRAL_INSTANCE` is the constant of §4.2. The evaluator never receives an instance id, so the value of the node is a function of its node key alone (`semantics/evaluation.md` §2, §4.2). Distinct names (rule S5) give distinct ids. The bind pose is `Pose::rest()`, with no IK chain and no contact. | `invalid_argument` with the arg and reason of §4.1 |

### 4.1 joint_chain validation and error mapping

`joint_chain` checks the rules of RIG's `Skeleton::chain` (`rigging/generation.md` §1.3, S1 to S5) itself, in that order, and returns
the first failure. Each RIG rule has one SYN error, so the caller sees the same rule under the SYN code:

| Step | Condition (RIG rule) | `err:generator.invalid_argument` arg | reason |
|---|---|---|---|
| S1 | `points.len() < 2` (`too_few_points`) | `points` | `too_few_points` |
| S1 | a point has a non-finite component (`bone.invalid_geometry`, field `head`) | `points` | `non_finite` |
| S1 | a point has `|x| > GEO_COORD_LIMIT` for some component (field `head`) | `points` | `coordinate_range` |
| S2 | `names.len() != points.len() - 1` (`names_count`) | `names` | `length_mismatch` |
| S3 | `points[0]` is farther than `RIG_EPS_FRAME` from the node origin (`root_offset`) | `points` | `root_offset` |
| S4 | two consecutive points are equal (segment length 0) | `points` | `zero_bone` |
| S4 | a segment length is outside `[RIG_BONE_LENGTH_MIN, RIG_BONE_LENGTH_MAX]` (field `length`) | `points` | `bone_length` |
| S5 | a name is not a valid `SemanticKey` (`seeds-and-keys.md` §2.1) or not a valid `RigName` (`bone.name_invalid`) | `names` | `bad_name` |
| S5 | two names are equal (`bone.name_taken`) | `names` | `duplicate_name` |

After these checks `Skeleton::chain` cannot fail for input this operation accepted. Any error it returns anyway is a defect and maps to
`err:generator.internal` with `detail` = the RIG code. Constants `GEO_COORD_LIMIT`, `RIG_EPS_FRAME`, `RIG_BONE_LENGTH_MIN` and
`RIG_BONE_LENGTH_MAX` are RIG's and GEO's (`rigging/generation.md` §1.3, `geometry/tolerances.md`), and are not restated here.

### 4.2 Bone ids: evaluation ids and instance-bound ids

`EVAL_NEUTRAL_INSTANCE` is the `Id<GeneratorInstance>` whose 128-bit value is `0` (replica `0`, counter `0`, origin bit `0`). It is a
constant of the build like the native library ids of `libraries-and-mounts.md` §2, and no allocation produces it, because its
replica field is `0`, which is outside every writer's namespace (`data-model/identity.md` §1.2); it is built only by
`NativeIdRegistry::eval_neutral_instance`. The bone ids of a `Skeleton` value that evaluation produces are
therefore **evaluation ids**: they depend on no instance, so two instances with equal run keys receive equal `Skeleton`
values (AC-SYN-041.1).

The ids that the document holds for the bones of an instance are **instance-bound ids**. They are created after the run by
`bind_skeleton` (`semantics/seeds-and-keys.md` §5.2), a function of the evaluation ids, the instance id and the output key. No
evaluation reads or writes an instance-bound id.

Articulation is composed from the operations above: a skeleton from `joint_chain`, parts placed on bones by `attach`, and poses set by
`hinge`. There is no separate articulation object in Eidos; the RIG skeleton is the only articulation structure and it is consumed as
data.

## 5. Requirements and tests

REQ-SYN-029 and REQ-SYN-030 in `requirements-runtime.md`. Tests in `tests.md` §4. AC-SYN-030.8: for a part whose transform translates and scales its body, `constrain(clamp)` followed by `constrain(reject)` with the same `min` and `max` succeeds, and the clamped body has transform identity and every vertex inside the box.
