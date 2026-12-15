# Generated sources: generator instances and scatter rules in a runtime package

Owner: EXP. Identifiers: REQ-EXP-070, REQ-EXP-071, TEST-EXP-070. Decision: ADR-0775.
Consumes: SYN `type:GeneratorInstance` and `qry:generator.output` (`synthesis/instances-and-versioning.md`, `synthesis/generated-parts.md`),
ENV `type:ScatterRule`, `type:ScatterPlacement` and `type:ObjectContent` (`environments/scatter.md`, `environments/model-scene.md`).
Related: `compile-pipeline.md` (`ExportSources`, `ExportTarget`, `ResolvedValue`), `rig-physics-scene.md` sections 3, 6 and 8,
`runtime-format.md` sections 1 and 10, `runtime-schema.md`.

A scene of ENV places objects whose content is an authored asset or a generator instance (`ObjectContent::Generated`), and scatter
rules derive further members from assets or generator instances. A runtime package must carry all of them, because the brief
(section 21) requires that a scene export its runtime representations. This file defines the sources, the representation and the
counts. Nothing here evaluates a generator or a scatter rule: EXP reads stored or derived values that the export driver resolved.

## 1. Sources

`ExportSources` (compile-pipeline.md section 2) has six lists: `assets`, `sprites`, `scenes`, `clips`, `generators`
(`Vec<Id<GeneratorInstance>>`, SYN) and `scatters` (`Vec<Id<ScatterRule>>`, ENV). `total()` is the sum of the six lengths and the
limit of 1,024 applies to it. A `RuntimePackage` target has the lists `assets`, `scenes`, `clips`, `generators` and `scatters`; the
profile rules 10 and 11 of compile-pipeline.md section 2 apply to all five. A `NativePackage` target carries asset roots only and
has neither list (ADR-0775 item 5). In the JSON form of a command payload (`cmd:export.profile_create`, `cmd:export.profile_update`) an
absent `generators` or `scatters` key is the empty list, so a payload written for four lists stays valid; the stored and hashed value
always has all six lists.

Implied membership. A scene source brings the generated content it places, so a profile need not repeat it:

1. Every `SceneObject` of the scene whose kind is `Placement(Generated { instance })` makes `instance` a generator source of the
   same target, as if it were listed in `generators`.
2. Every `ScatterRule` of the scene (`Scene::scatter_rules`) makes the rule a scatter source of the same target, as if it were listed in
   `scatters`, and every `Member` of that rule whose content is `Generated { instance }` makes `instance` a generator source.
3. An id that is both listed and implied is exported once. A listed id that the scene does not place is exported as an asset
   representation (section 2) with no scene object. The warning `source_unused` (compile-pipeline.md section 4) is raised for a
   listed `generators` or `scatters` id that no package target names.

A listed `scatters` id belongs to one scene. A scatter source is exported only together with the scene that owns it; a listed
scatter rule whose scene is not a source of the same target is `err:export.profile_invalid` (rule `scatter_without_scene`).

## 2. Generator instance representation

A generator instance is compiled to one `AssetDecl` (rig-physics-scene.md section 3), appended to `ErfManifest.assets` after the
authored assets, in ascending byte order of the instance id text. Its fields are:

- `name`: the instance `label`, mapped to the ERF name alphabet by replacing every byte outside `[A-Za-z0-9_.#-]` with `_`, cut to 128
  bytes; when empty or when the result is not unique in `assets`, the name is `gen.` followed by the instance id text. Names stay
  unique within the table (runtime-format.md section 2).
- `source_id`: the instance id text (`gin_...`).
- `meshes`, `materials`, `skins`, `skeleton`: built from the instance's output named `parts` (type `Parts`, read through
  `qry:generator.output` and `qry:generator.parts`) by the mesh rules of rig-physics-scene.md section 6. One `GenPart` becomes one
  `MeshDecl` per part body of kind `Shape` (tessellated by GEO, `geometry/surface.md`) or `Mesh`, in the order of the `Parts` value
  (key, emitter, ordinal). `MeshDecl.part` is the part key text and `MeshDecl.name` is the derived node id text of
  `synthesis/generated-parts.md` section 1.1 mapped to the ERF name alphabet.
- A part body of kind `Empty` has no geometry and no `MeshDecl`; nothing is dropped by that. A part body of kind `Curve` or `Raster`
  is `err:export.generated_unsupported` (details `instance`, `part`, `kind`), because the ERF has no representation of it in v1.
- `sprites`: empty. `sockets`, `ik`: empty. `physics`: the physics description of the instance when `PhysicsExportMode::Primitives`
  is set, under section 9 of rig-physics-scene.md, else absent.

An instance whose status has no stored output (`NotRun`, `Pending` or `Failed`, `err:generator.output_not_available`) is
`err:export.generated_unavailable` (details `instance`, `status`); a `Stale` instance exports its latest run, as the SYN query does.
No generator is run by export.

Files of one instance. The instance's `AssetDecl` references buffers. Each mesh contributes exactly `2 + u + j + w` buffer files
(`positions` and `indices`, plus one each for `uv`, `joints` and `weights` when present: `u`, `j` and `w` are 0 or 1), and no other
file; buffers are not shared between meshes. The number of manifest entries (`ManifestEntry`, compile-pipeline.md section 2) that
belong to an instance is therefore `sum over its meshes of (2 + u + j + w)`, plus the textures of its textured meshes. Entries are
counted per object by the `source_id` of the declaration that names the file, not by the file name.

## 3. Scatter rule representation

A scatter rule is compiled to one `ScatterDecl` in `SceneDecl.scatters` of the scene that owns it. The member set is the value
`ScatterSourceValue.placements` (section 5), which is the result of `scatter_set(scene, art, rule)` of `environments/scatter-set.md`
section 1 for the scene, its effective art direction and the rule, in member-key order (`environments/model-scene.md` section 3.x: DATA
`Ord` of `DerivationKey`, candidate index within a tile). `scatter-set.md` is the definition: it applies feature admission and the
overrides of `scatter.md` section 6.2 (a hidden member is absent, a moved member carries its edited transform and seed). EXP does not
recompute any of that.

Content of a placement. A placement names its member by index, and `scatter_set` does not change that index for a content edit
(`scatter-set.md` section 2 step 4). The content of placement `p` is therefore `rule.members[p.member].content`, unless
`scene.overrides[p.key].content` is set, in which case that content is used. The export driver resolves every such content into
`ScatterSourceValue.content_overrides` (section 5). In the `ScatterDecl`, an override content is appended to `members` after the
rule's members, once per distinct content in order of first use by ascending placement index, with the `weight` and `footprint_m` of
the rule member that the first such placement names; `member_of` of that placement is the index of the appended entry. `members`
therefore holds 1 to 4,096 entries (the rule's at most 16, then at most 4,080 override contents); more than 4,080 distinct override
contents is `err:export.resource_limit` with `limit = "scatter_members"`. A generator instance named by an override content is a
generator source of the same target (section 1 item 2 applies to it as to a rule member).

Errors of the set. `scatter_set` returns `err:scatter.placement_limit_exceeded` (`scatter-set.md` section 3) when the count exceeds
1,048,576; the export maps it to `err:export.resource_limit` with `limit = "scatter_placements"`, `value` the `details.count` of the
scatter error and `max = 1,048,576`. No partial scatter source and no partial package is written. The bound text below is the
export's citation of that ENV limit; a `ScatterSourceValue` that nevertheless holds more placements (a value not produced by
`scatter_set`) is refused with the same code before any buffer is built.

```rust
pub struct ScatterDecl {
    pub name: SmolStr,                       // ENV ScatterRule name, in the ERF name alphabet
    pub source_id: SmolStr,                  // sct_..., traceability only
    pub members: Vec<ScatterMemberDecl>,     // the rule's members in rule order (at most 16), then override contents; 1..=4096
    pub count: u32,                          // number of placements, at most 1,048,576
    pub placements: u32,                     // buffer index: F64Le, 8 values per placement (see below)
    pub member_of: u32,                      // buffer index: U16Le, `count` values, an index into `members`
}

pub struct ScatterMemberDecl {
    pub asset: u32,                          // index into ErfManifest.assets: the asset or generator instance of the member
    pub weight: f64,                         // ENV Member::weight
    pub footprint_m: f64,                    // ENV Member::footprint_m
}
```

The `placements` buffer holds, per placement and in this order, `translation.x`, `translation.y`, `translation.z`, the rotation
quaternion `x`, `y`, `z`, `w`, and the uniform scale (the `scale.x` of the ENV `Transform`; ENV guarantees a uniform scale), copied
bit for bit from `ScatterPlacement.transform`. `member_of[i]` is `ScatterPlacement.member` of placement `i`. The buffers are in
world space with the conventions of runtime-format.md section 4. A member whose content is an asset indexes that asset
of `assets`; a member whose content is `Generated` indexes the instance's `AssetDecl` of section 2 (both are sources of the same
target by section 1).

Files of one scatter rule: exactly two buffer files, `placements` and `member_of`, and no texture. A rule with `count = 0` has two
buffers of zero elements. The number of placements above 1,048,576 is `err:export.resource_limit` (details `limit =
"scatter_placements"`).

A scatter placement is not a `SceneObjectDecl`: the scene object table carries only stored objects (rig-physics-scene.md section 8), and
derived members never become objects (`environments/model-scene.md` section 3.x). Validation rules `scatter_member` and
`scatter_count` of runtime-format.md section 10 check the ranges.

## 4. Scene objects of generated content

A stored `SceneObject` with `Placement(Generated { instance })` becomes a `SceneObjectDecl` whose `asset` is the index of the
instance's `AssetDecl` (section 2). Its `transform`, `partition` and `bounds_m` are those of any other placement
(rig-physics-scene.md section 8); `bounds_m` is the world AABB that ENV reports for the object.

## 5. Compile inputs

`ResolvedSource.kind` (compile-pipeline.md section 3) gains `Generator` and `Scatter`; the `content` hash of a generator source is the
hash of the canonical encoding of the instance output value (`parts` and `status`) together with the instance record, and that of a scatter
source is the hash of the rule, of its placement set and of its content overrides. `CompileInput.values` gains the variants
`ResolvedValue::Generator(Arc<GeneratedSourceValue>)` and `ResolvedValue::Scatter(Arc<ScatterSourceValue>)`.

### type:GeneratedSourceValue

- **Owner:** EXP

```rust
/// The stored output of one generator instance, as read from SYN. Compile never runs a generator.
pub struct GeneratedSourceValue {
    pub instance: GeneratorInstance,         // SYN
    pub parts: Parts,                        // SYN output named `parts`; empty when the generator has no such output
    pub status: InstanceStatus,              // SYN status of the instance's output (qry:generator.output)
}
```

### type:ScatterSourceValue

- **Owner:** EXP

```rust
/// A scatter rule and its derived placements over the scene extent, with overrides applied.
pub struct ScatterSourceValue {
    pub rule: ScatterRule,                   // ENV
    pub placements: Vec<ScatterPlacement>,   // `scatter_set(scene, art, rule)` (scatter-set.md section 1), in member-key order
    pub content_overrides: Vec<(u32, ObjectContent)>,   // (index into `placements`, `scene.overrides[key].content`), ascending index; only set contents
}
```

## 6. Errors

| Code | Meaning | Details |
|---|---|---|
| see `err:export.generated_unavailable` | A generator source has no stored output (`NotRun`, `Pending` or `Failed`) | `instance`, `status` |
| see `err:export.generated_unsupported` | A generated part body has no ERF representation (`Curve`, `Raster`) | `instance`, `part`, `kind` |

`err:export.resource_limit` with `limit = "scatter_placements"` and `err:export.profile_invalid` with rule `scatter_without_scene` are
the existing codes of compile-pipeline.md section 10 with the details stated above. Both new codes are listed in the code table of
that section, in the `ExportError` enum of compile-pipeline.md section 2 (`GeneratedUnavailable`, `GeneratedUnsupported`) and in the Errors list of
`cmd:export.compile`; the two tables carry the same meaning and details.

## 7. Requirements

### REQ-EXP-070 — Generator instances are exported as assets

- **Statement:** A generator instance, listed in `generators` or placed by a scene, is exported as one `AssetDecl` built from its stored
  `parts` output with the mesh rules of rig-physics-scene.md section 6; an instance that cannot be represented is refused with a named code.
- **Priority:** must

#### AC-EXP-070.1 — Instance geometry is exact

- **Criterion:** For 300 generated instances whose `parts` output holds `Shape` and `Mesh` parts, compile succeeds, and every
  `MeshDecl` has `positions`, `indices` and (when present) `uv` buffers equal to the GEO mesh of the part bit for bit, in 100% of cases.
  The manifest entries that name the instance's buffers number exactly `sum over its meshes of (2 + u + j + w)` in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, export.generated_instance_shape_mesh,
        holds(export.compiles(I))
        & all(D, export.mesh_decl_of(I),
            holds(export.positions(D) == export.geo_mesh_positions(D) and export.indices(D) == export.geo_mesh_indices(D) and (holds(export.has_uv(D)) => holds(export.uv(D) == export.geo_mesh_uv(D)))))
        & holds(export.manifest_buffer_entries(I) == export.sum_over_meshes_2_plus_u_plus_j_plus_w(I))).
evidence := sampled(gen.GeneratedInstanceShapeMesh, 300).
```

#### AC-EXP-070.2 — Unavailable and unsupported outputs are refused

- **Criterion:** For 100 instances with status `NotRun`, `Pending` or `Failed`, compile returns `err:export.generated_unavailable`, and for 100
  instances holding a `Curve` or `Raster` part it returns `err:export.generated_unsupported` with the part key, in 100% of cases and with no
  package. A `Stale` instance exports its latest run in 100% of 100 cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, export.instance_status_unavailable,
        holds(cmd:export.compile(I) == Err("export.generated_unavailable") and (\+ export.package_returned(I))))
    & all(I, export.instance_holding_curve_or_raster,
        holds(cmd:export.compile(I) == Err("export.generated_unsupported") and export.part_key(I) == export.curve_or_raster_part_key(I) and (\+ export.package_returned(I))))
    & all(I, export.stale_instance, holds(export.exported_latest_run(I) == export.latest_run(I))).
evidence := [sampled(gen.InstanceStatusUnavailable, 100), sampled(gen.InstanceHoldingCurveOrRaster, 100), sampled(gen.StaleInstance, 100)].
```

#### AC-EXP-070.3 — Scene placements and implied sources

- **Criterion:** For 300 scenes that place generator instances and list only the scene as a source, the package holds one
  `AssetDecl` per distinct instance, every `SceneObjectDecl` of a generated placement has the `asset` index of its instance, and the
  same package results when the instances are also listed in `generators` (byte-equal packages) in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, export.scene_placing_generator_instances,
        holds(export.asset_decl_count(S) == export.distinct_instance_count(S))
        & all(O, export.generated_scene_object_decl(S),
            holds(export.asset_index(O) == export.instance_index(O)))
        & holds(export.package_bytes(export.with_instances_listed(S)) == export.package_bytes(S))).
evidence := sampled(gen.ScenePlacingGeneratorInstances, 300).
```

### REQ-EXP-071 — Scatter rules are exported as placement sets

- **Statement:** A scatter rule of a scene source is exported as one `ScatterDecl` whose placement set equals the ENV placement set
  bit for bit.
- **Priority:** must

#### AC-EXP-071.1 — Placement set equality

- **Criterion:** For 300 generated scatter rules with 0 to 5,000 placements, the decoded `placements` buffer equals the 8 values of every
  `ScatterPlacement.transform` bit for bit in member-key order, `member_of` equals `ScatterPlacement.member`, `count` equals the number of
  placements, and the manifest holds exactly two entries for the rule (the two buffers), in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, export.scatter_rule,
        holds(export.decoded_placements_buffer(R) == export.transform_values_in_member_key_order(R))
        & holds(export.decoded_member_of(R) == export.placement_members(R))
        & holds(export.decoded_count(R) == export.placement_count(R))
        & holds(export.manifest_entry_count(R) == 2)).
evidence := sampled(gen.ScatterRule(0, 5000), 300).
```

#### AC-EXP-071.2 — Limit and ownership

- **Criterion:** A rule with more than 1,048,576 placements returns `err:export.resource_limit` with `limit = "scatter_placements"`, and a
  listed scatter rule whose scene is not a source of the same target returns `err:export.profile_invalid` with rule
  `scatter_without_scene`, each in 100% of 100 generated cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, export.scatter_rule,
        holds(export.placement_count(R) > limit.exp_scatter_placements_max)
        => holds(cmd:export.compile(R) == Err("export.resource_limit") and export.error_limit(R) == "scatter_placements"))
    & all(R, export.listed_scatter_rule_scene_not_source,
        holds(cmd:export.compile(R) == Err("export.profile_invalid") and export.error_rule(R) == "scatter_without_scene")).
evidence := [sampled(gen.ScatterRule, 100), sampled(gen.ListedScatterRuleSceneNotSource, 100)].
```

### TEST-EXP-070 — Generated sources suite

- **Verifies:** AC-EXP-070.1, AC-EXP-070.2, AC-EXP-070.3, AC-EXP-071.1, AC-EXP-071.2
- **Method:** generated instances, scenes and scatter rules compiled twice (listed and implied), decoded with the reference consumer and compared with the source values bit for bit; manifest entries counted per object.
