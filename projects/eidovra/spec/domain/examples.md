# Worked examples: one model for every kind of content

Owner: DOM. The examples are concrete data in DATA's JSON form (`data-model/serialization.md` §6), as an MCP client
would send or receive it. They show how one `Asset`, one `Document` and one `Scene` type carry a quadruped, a tree and
a forest scene. Every document below decodes under `deny_unknown_fields` with no default and no missing field, and names
no id that the examples do not define (§0.2 lists the library values they name and their owners).

## 0. Conventions that make every id concrete (DEF-DOM-R1-001)

- **Authored ids** are literal 30-byte text ids (identity.md §2). All authored ids use replica `1` and the counters of
  §0.1. `Id::authored(ReplicaId(1), n)` for `n` in `0 ..= 31` has the text `<prefix>_0000000000000G00000000000<C(n)>`,
  where `C(n)` is the Crockford character of `n`. Counters are global to `ProjectState` (identity.md §4.1), so no
  counter appears twice in §0.1.
- **Derived ids** (generated and baked nodes) are not written as literals, because each is a BLAKE3 output (identity.md
  §3.1). Each is written as `Id::<T>::derived(key)` with its complete `DerivationKey`, which is enough to recompute it.
  TEST-DOM-010 recomputes them and compares with the conformance vectors of TEST-DATA-003.
- **Components.** The documents below carry only the components whose payloads are DATA's (`Provenance`, `Semantic`,
  components.md §3 and §5). Components of other owners are not written (§2.2).
- **Enum JSON.** Unit variants are snake_case strings (`"authored"`); a variant with a payload is a one-key object
  (`{"generated": {...}}`); `Component` and `NodeTransform` follow the same rule (serialization.md §6).
- **Maps** are JSON arrays of `{"key": K, "value": V}` in ascending key order. Sets are arrays in ascending order.
- **Vectors** are JSON arrays in field order. A `Transform` is `{"translation": [x, y, z], "rotation": [x, y, z, w], "scale": [x, y, z]}`.
  A node stores its transform as `NodeTransform`, so a node transform is `{"trs": <Transform>}` (ADR-0215). A placement
  stores a bare `Transform` (environments/model-scene.md §3.x, `SceneObject`).
- **Unit quaternions** are given to 16 significant digits, and each has length within 1e-12 of 1 (INV-DATA-008).
- **Art direction.** The project art direction of these examples is the fixture "project art direction (initial preset)",
  and the document override of `doc_TREES` is the fixture "document override doc_TREES", both in
  `rendering/art-direction/fixtures.md`. Their values are ART's and are not restated here. The examples set
  `art_direction` to `null` in every document, so the project value applies to all of them. The examples are generation
  and placement examples and do not depend on any art direction value.

### 0.1 Authored id table (replica 1)

| Symbol | Counter | `C(n)` | Text id |
|---|---|---|---|
| `prj_GAME` | 0 | `0` | `prj_0000000000000G000000000000` |
| `doc_CREATURES` | 1 | `1` | `doc_0000000000000G000000000001` |
| `doc_TREES` | 2 | `2` | `doc_0000000000000G000000000002` |
| `doc_FOREST` | 3 | `3` | `doc_0000000000000G000000000003` |
| `ast_HOUND` | 5 | `5` | `ast_0000000000000G000000000005` |
| `nod_HOUND_ROOT` | 6 | `6` | `nod_0000000000000G000000000006` |
| `nod_HOUND_TORSO` | 7 | `7` | `nod_0000000000000G000000000007` |
| `nod_HOUND_LEG_FL` | 8 | `8` | `nod_0000000000000G000000000008` |
| `nod_HOUND_LEG_FR` | 9 | `9` | `nod_0000000000000G000000000009` |
| `nod_HOUND_LEG_BL` | 10 | `A` | `nod_0000000000000G00000000000A` |
| `nod_HOUND_LEG_BR` | 11 | `B` | `nod_0000000000000G00000000000B` |
| `nod_HOUND_HEAD` | 12 | `C` | `nod_0000000000000G00000000000C` |
| limb generator (`gen_…N`, the `Generator` of SYN §9) | 21 | `N` | `gen_0000000000000G00000000000N` |
| `ast_OAK` | 14 | `E` | `ast_0000000000000G00000000000E` |
| `nod_OAK_ROOT` | 15 | `F` | `nod_0000000000000G00000000000F` |
| `gin_OAK_01` | 16 | `G` | `gin_0000000000000G00000000000G` |
| `ter_CLEARING` | 17 | `H` | `ter_0000000000000G00000000000H` |
| `scn_FOREST` | 18 | `J` | `scn_0000000000000G00000000000J` |
| `sob_OAK_A` | 19 | `K` | `sob_0000000000000G00000000000K` |
| `ovl_OAK_OVR` | 20 | `M` | `ovl_0000000000000G00000000000M` |
| `nod_HOUND_TAIL` | 13 | `D` | `nod_0000000000000G00000000000D` |
| `mat_GROUND` | 22 | `P` | `mat_0000000000000G00000000000P` |

Counter 4 is not used. The forest's terrain is a value of its scene (§4), so no terrain document exists.
The generator instance `gin_OAK_01` is `gin_…G` in every place of this file (§0.1, §3.1, §3.2). SYN's record in
`synthesis/instances-and-versioning.md` §9 and §9.1 names the same instance `gin_…G`, so one instance id is agreed (DEF-DOM-R3-160).
The symbols of this table name the values for the reader; the ids in the last column are the only ids the examples use.

### 0.2 Library values the examples name

The examples name four library values that are not written in this file. Each is an owner's value and is named by id only.

| Id | Owner | Where the value is defined | Why the examples need it |
|---|---|---|---|
| limb generator (`gen_…N`) | SYN | `synthesis/instances-and-versioning.md` §9 (§9, the record of the limb generator, with its JSON value in §9.1 under the same id `gen_…N`; see §3.1) | `GeneratorInstance::generator` (§3.1). A `Generator` is a project library entry (`Libraries::generators`), not a document value. |
| `mat_GROUND` (`mat_…P`) | ART | `rendering/art-direction/fixtures.md`, fixture "Ground material `mat_GROUND`" (the id and place are fixed by `environments/canonical-fixture.md` §4; the value is ART's and is not written here) | `TerrainLayer::material` of the forest terrain (§4.2). |
| `prj_GAME` | DATA | Not written (the project container) | Owns the libraries and the `AssetLocator` of §4.1. |
| ENV values of the scene | ENV | `environments/canonical-fixture.md` §2 and §3 | Written in full in §4.2, in the form of §0 (see §4.3). |

### 0.3 Art direction fixtures

The project art direction is the fixture "project art direction (initial preset)". The override of `doc_TREES` is the
fixture "document override doc_TREES". Both are cited by name; neither value is restated (§0).

## 1. Content kinds and how they are represented

| Content kind | Document kind | Asset tag on root | Components used on nodes (DATA-owned keys) | Notes |
|---|---|---|---|---|
| Creature | `creature` | `category.creature` | `provenance`, `semantic` (`role.*`), plus owner keys of §2.2 | Limbs carry `role.leg`; RIG reads the tags. |
| Character | `character` | `category.character` | as creature, with `role.head`, `role.arm`, `role.hand` | Same model; a humanoid skeleton is a RIG payload. |
| Vegetation | `vegetation` | `category.vegetation` | `provenance`, `semantic` (`role.trunk`, `role.branch`, `role.leaf`) | Usually generated (SYN); its stored form is the generator instance. |
| Terrain | `terrain` | `category.terrain` | `provenance`, `semantic` (`role.ground`) | Terrain and biomes are ENV types held in scenes. |
| Structure | `structure` | `category.structure` | `provenance`, `semantic` (`role.wall`, `role.roof`, `role.door`) | Same as objects, with structural roles. |
| Object | `object` | `category.object` | `provenance`, owner keys of §2.2 | Sockets hold attachment points (RIG). |
| Effect | `effect` | `category.effect` | `provenance`, `semantic` (`role.emitter`) | An emitter is a role; the particle rule is an extension schema (`Extension`, components.md §6). |
| Environment | `environment` | none | none on the root | An environment is a document of scenes. It holds no asset, so it has no `category.*` tag. |
| Pixel sprite | `sprite` | none | none (no assets) | Uses sprites, not assets. |
| Mixed | `mixed` | any | any | The kind of a new project's first document (concepts.md §3). |

Every row uses the same `Asset`, `Node` and `Component` types. No row needs a second container type (ADR-0151).
`DocumentKind` has the <!--n:variants:DocumentKind-->10 variants of data-model/project-document.md §2.2, and their JSON form is the snake_case variant name.

## 2. A quadruped: stored asset (authored)

A brown quadruped, authored by hand, stored in document `doc_CREATURES` of project `prj_GAME`. Its root has the
`category.creature` tag, its torso, head, tail and four legs carry `role.*` tags, and every node is authored. The asset
`ast_HOUND` is embedded in its document (ADR-0211); there is no separate asset object.

### 2.1 The stored document

```json
{
  "id": "doc_0000000000000G000000000001",
  "kind": "creature",
  "assets": [
    { "key": "ast_0000000000000G000000000005", "value": {
        "id": "ast_0000000000000G000000000005",
        "name": "Brown hound",
        "root": "nod_0000000000000G000000000006",
        "nodes": [
          { "key": "nod_0000000000000G000000000006", "value": {
              "id": "nod_0000000000000G000000000006",
              "name": "root",
              "children": ["nod_0000000000000G000000000007"],
              "transform": { "trs": { "translation": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["category.creature"] } }
              ] } },
          { "key": "nod_0000000000000G000000000007", "value": {
              "id": "nod_0000000000000G000000000007",
              "name": "torso",
              "children": ["nod_0000000000000G000000000008", "nod_0000000000000G000000000009", "nod_0000000000000G00000000000A", "nod_0000000000000G00000000000B", "nod_0000000000000G00000000000C", "nod_0000000000000G00000000000D"],
              "transform": { "trs": { "translation": [0.0, 0.9, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.2, 0.5, 0.45] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.body", "role.torso"] } }
              ] } },
          { "key": "nod_0000000000000G000000000008", "value": {
              "id": "nod_0000000000000G000000000008",
              "name": "leg.front.left",
              "children": [],
              "transform": { "trs": { "translation": [0.5, 0.45, 0.25], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [0.12, 0.45, 0.12] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.leg"] } }
              ] } },
          { "key": "nod_0000000000000G000000000009", "value": {
              "id": "nod_0000000000000G000000000009",
              "name": "leg.front.right",
              "children": [],
              "transform": { "trs": { "translation": [0.5, 0.45, -0.25], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [0.12, 0.45, 0.12] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.leg"] } }
              ] } },
          { "key": "nod_0000000000000G00000000000A", "value": {
              "id": "nod_0000000000000G00000000000A",
              "name": "leg.back.left",
              "children": [],
              "transform": { "trs": { "translation": [-0.5, 0.45, 0.25], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [0.12, 0.45, 0.12] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.leg"] } }
              ] } },
          { "key": "nod_0000000000000G00000000000B", "value": {
              "id": "nod_0000000000000G00000000000B",
              "name": "leg.back.right",
              "children": [],
              "transform": { "trs": { "translation": [-0.5, 0.45, -0.25], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [0.12, 0.45, 0.12] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.leg"] } }
              ] } },
          { "key": "nod_0000000000000G00000000000C", "value": {
              "id": "nod_0000000000000G00000000000C",
              "name": "head",
              "children": [],
              "transform": { "trs": { "translation": [0.85, 1.1, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [0.4, 0.35, 0.35] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.head"] } }
              ] } },
          { "key": "nod_0000000000000G00000000000D", "value": {
              "id": "nod_0000000000000G00000000000D",
              "name": "tail",
              "children": [],
              "transform": { "trs": { "translation": [-0.7, 1.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [0.5, 0.1, 0.1] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["role.tail"] } }
              ] } }
        ],
        "generator_mounts": []
    } }
  ],
  "sprites": [],
  "generators": [],
  "scenes": [],
  "clips": [],
  "render_bindings": [],
  "overrides": [],
  "conflicts": [],
  "art_direction": null,
  "export_profiles": [],
  "metadata": {
    "name": "Creatures",
    "description": "",
    "created_at": 1767225600000,
    "modified_at": 1767225600000,
    "created_by": "human.author"
  }
}
```

The asset has eight nodes, all `authored`, in the order of their ids. The root's `children` lists only stored ids (INV-DATA-004),
and each id appears under exactly one parent. `generator_mounts` is empty, so no generator output is composed into this asset
(DATA R25, R26). The `semantic` component is present on every node because each node has a non-empty tag set (INV-DATA-009).
The `category.creature` tag is on the root only (INV-DATA-018). Every node has a `provenance` component (INV-DATA-007).

### 2.2 Owner components not written

A real hound also has a `Skeleton` on the root, `Geometry`, `PixelSurface`, `MaterialRef` and `SkinWeights` on the torso and legs,
and `AnimationBinding` on the legs. Those payloads belong to RIG, GEO, RAS, ART and ANI. DOM does not restate them (the owners'
types are their own, and `environments/canonical-fixture.md` §1 makes the same choice for ENV values). The example is
therefore the DATA and DOM content of the hound, and every rule it exercises is a DATA rule. The owner keys a real hound adds
are:

| Node | Component key | Owner | Rule that governs it |
|---|---|---|---|
| root | `skeleton` | RIG | at most one per asset (INV-DATA-016); bones are owned by the node that holds them (components.md §2) |
| torso, leg nodes | `geometry` | GEO | at most one per node |
| torso, leg nodes | `surface` | RAS | requires `geometry` on the node (INV-DATA-016) |
| torso | `material_ref` | ART | R05 |
| torso, leg nodes | `skin` | RIG | requires `geometry` and `skeleton` (INV-DATA-016) |
| leg nodes | `animation_binding` | ANI | R06, R07 |

## 3. A tree: stored generator instance and effective tree

A vegetation asset is generated. The stored document holds the authored generator instance and the asset that it is mounted in.
The tree's generated nodes exist only in the effective tree.

### 3.1 Stored document `doc_TREES`

```json
{
  "id": "doc_0000000000000G000000000002",
  "kind": "vegetation",
  "assets": [
    { "key": "ast_0000000000000G00000000000E", "value": {
        "id": "ast_0000000000000G00000000000E",
        "name": "Oak, tall",
        "root": "nod_0000000000000G00000000000F",
        "nodes": [
          { "key": "nod_0000000000000G00000000000F", "value": {
              "id": "nod_0000000000000G00000000000F",
              "name": "oak",
              "children": [],
              "transform": { "trs": { "translation": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0] } },
              "components": [
                { "key": "provenance", "value": { "provenance": "authored" } },
                { "key": "semantic", "value": { "semantic": ["category.vegetation"] } }
              ] } }
        ],
        "generator_mounts": [
          { "key": "gin_0000000000000G00000000000G", "value": "nod_0000000000000G00000000000F" }
        ] } }
  ],
  "sprites": [],
  "generators": [
    { "key": "gin_0000000000000G00000000000G", "value": {
        "id": "gin_0000000000000G00000000000G",
        "generator": "gen_0000000000000G00000000000N",
        "version": 1,
        "overrides": [],
        "seed": 4242,
        "label": "Oak, tall"
    } }
  ],
  "scenes": [],
  "clips": [],
  "render_bindings": [],
  "overrides": [],
  "conflicts": [],
  "art_direction": null,
  "export_profiles": [],
  "metadata": {
    "name": "Trees",
    "description": "",
    "created_at": 1767225600000,
    "modified_at": 1767225600000,
    "created_by": "human.author"
  }
}
```

Notes:

- The `GeneratorInstance` fields are exactly those of SYN's `GeneratorInstance` (synthesis/instances-and-versioning.md §3): `id`,
  `generator`, `version`, `overrides`, `seed`, `label`. `generator` names the `Generator` `gen_…N` in the project's
  `Libraries::generators` (row R18, §0.2). `overrides` is an `OrdMap<SmolStr, GenValue>`, so its JSON is an array of
  `{key, value}` entries; this example sets no parameter, so the array is empty and every parameter takes the version
  default. A parameter such as `height_m` is one entry whose value is a `GenValue` in SYN's variant encoding; changing it
  changes the output and keeps every derived id (§3.2). `seed` is `Seed(pub u64)` (contracts §12), and its value 4242 is at
  most 2^53 - 1, so its JSON form is a number (ADR-0212).
- `gen_…N` (counter 21) names a project library generator and is the id that synthesis/instances-and-versioning.md §9 gives its
  tapered-limb `Generator` (`limb.tapered`), so the example and SYN's record agree on one generator id. Counters are global to
  `ProjectState`, so counter 21 belongs to the generator and `nod_HOUND_TAIL` takes counter 13 (§0.1), which SYN §9 names as
  "another entity". The complete `Generator` value, in the JSON form of serialization.md §6, is SYN §9.1 under `gen_…N`; this
  file names it by id and does not restate it. The instance is `gin_…G` (counter 16) in this file and in SYN §9 and §9.1, so one instance id is agreed; counter 17 is `ter_…H` and no instance uses it;
  the example's `generator` field is the only link to §9 and it is `gen_…N` in both files.
- The asset is mounted by `generator_mounts`: the instance `gin_…G` is attached under the stored root `nod_…F` (R25, R26).
  The instance has no field that names the asset; the link lives only in the asset (asset-node.md §2).
- The root is authored, so the asset is valid without its generated nodes. The stored asset has no `trunk` or `branch` nodes.
- `doc_TREES` is complete as written: every `Document` field of data-model/project-document.md §2 is present.

### 3.2 Effective tree (computed for queries and rendering; never stored)

| Node | Provenance | Derived id | Parent |
|---|---|---|---|
| `nod_…F` (`oak`) | `authored` | stored | none (root) |
| trunk | `{"generated": {"key": K_TRUNK}}` | `Id::<Node>::derived(K_TRUNK)` | `nod_…F` |
| branch 0 | `{"generated": {"key": K_BRANCH0}}` | `Id::<Node>::derived(K_BRANCH0)` | trunk |
| branch 1 | `{"generated": {"key": K_BRANCH1}}` | `Id::<Node>::derived(K_BRANCH1)` | trunk |

With the keys written out in full (`root = GeneratorInstance(gin_0000000000000G00000000000G)` in every key; the
`DerivationKey` fields of identity.md §3):

- `K_TRUNK = { root: GeneratorInstance(gin_0000000000000G00000000000G), node_path: ["trunk_root"], semantic_key: "trunk.0", ordinal: 0 }`
- `K_BRANCH0 = { root: GeneratorInstance(gin_0000000000000G00000000000G), node_path: ["trunk_root", "branch"], semantic_key: "branch", ordinal: 0 }`
- `K_BRANCH1 = { root: GeneratorInstance(gin_0000000000000G00000000000G), node_path: ["trunk_root", "branch"], semantic_key: "branch", ordinal: 1 }`

`trunk_root` and `branch` are `GenNodeKey` values (`GenNodeKey(pub SmolStr)`, synthesis/language/graph-model.md), so
their JSON form is the string itself. `semantic_key` is a `type:SemanticKey` (SYN, synthesis/semantics/seeds-and-keys.md §2.1),
so its JSON form is the string itself. The key contains the generator instance, the node path, the semantic key and the
ordinal, and no parameter value or seed (ADR-0007). Changing `height_m` keeps all three ids.

- Every generated node has provenance `generated` (INV-DATA-007). The root `nod_…F` stays `authored`.
- The effective tree is validated with the same rules as the stored tree (INV-DATA-004).

Override (EDIT's layer, stored separately): to make one generated branch thicker, EDIT stores an entry under the
override layer `ovl_0000000000000G00000000000M` that anchors to `Id::<Node>::derived(K_BRANCH0)`. The
generated node stays generated. Regeneration keeps the entry while the anchor's derived id recurs; if it does not,
the entry enters the conflict state (C3 in `lifecycle.md`).

Bake: EDIT's bake of the trunk stores that node in the document's stored tree with the same derived id and provenance
`baked` (`source_hash` set to the content hash of the generator output node). It is then editable with DATA commands
and keeps its lineage. Its generated descendants, the two branches, are baked with it (asset-node.md §7).

## 4. A forest scene: placements across documents

Project `prj_GAME` has documents `doc_TREES` (oak assets) and `doc_FOREST` (a scene). The scene `scn_…J` is in `doc_FOREST`,
holds the terrain `ter_…H` as one of its terrains, and places the oak asset `ast_…E` from `doc_TREES`.

### 4.1 Scene object

The scene object `sob_…K` is a `SceneObject` value (environments/model-scene.md §3, `type:SceneObject`) with exactly the fields
`id`, `name`, `kind`, `transform`, `ground_snap`, `ground_offset_m`, `seed`, `visible`, `band_override`, `collider` and
`interactive`. It is written in the scene's `objects` map of §4.2.

```json
{
  "id": "sob_0000000000000G00000000000K",
  "name": "Oak, clearing, A",
  "kind": { "placement": { "asset": {
      "asset": { "project": "prj_0000000000000G000000000000", "asset": "ast_0000000000000G00000000000E" },
      "clip": null,
      "time": 0
  } } },
  "transform": { "translation": [12.0, 0.0, -4.5], "rotation": [0.0, 0.3826834323650898, 0.0, 0.9238795325112867], "scale": [1.0, 1.0, 1.0] },
  "ground_snap": true,
  "ground_offset_m": 0.0,
  "seed": 4243,
  "visible": true,
  "band_override": null,
  "collider": null,
  "interactive": null
}
```

- `kind` is `SceneObjectKind::Placement(ObjectContent)` (environments/model-scene.md §3.x). Its JSON is the one-key object
  `{"placement": ...}`. The content is `ObjectContent::Asset { asset, clip, time }`, whose JSON is `{"asset": {...}}` with the
  three fields. `asset` is an `AssetRef { project, asset }` that names `ast_…E` in `prj_GAME`. `clip` is `null`, so no clip is
  referenced (R28). `time` is a `TimeUs` (`0` here).
- `transform` is a `Transform` (GEO), not a `NodeTransform`, because a placement has no node.
- The rotation is the unit quaternion of a yaw of 45 degrees: `(0, sin(π/8), 0, cos(π/8))` with the values
  `sin(π/8) = 0.3826834323650898` and `cos(π/8) = 0.9238795325112867`. The squared length differs from 1 by less than
  1e-15, inside the 1e-12 tolerance of INV-DATA-008.
- The placement is valid because both documents are in `prj_GAME`: the `AssetLocator` of the project resolves
  `ast_…E` to `doc_TREES` (project-document.md §1.3; ADR-0210; REQ-DOM-011).
- Deleting `ast_…E` while `sob_…K` exists returns `err:asset.in_use` with rule `R17` (references.md §2).

### 4.2 Document `doc_FOREST`

The document holds the one scene. Every ENV-owned value of the scene is written in full, in the JSON form of §0.
Its source is `environments/canonical-fixture.md`, §2 (scene-level values) and §3 (the terrain).

```json
{
  "id": "doc_0000000000000G000000000003",
  "kind": "environment",
  "assets": [],
  "sprites": [],
  "generators": [],
  "scenes": [
    { "key": "scn_0000000000000G00000000000J", "value": {
        "id": "scn_0000000000000G00000000000J",
        "name": "Forest clearing",
        "extent": { "min": [-64.0, -64.0], "max": [64.0, 64.0] },
        "seed": 4242,
        "terrains": [
          { "key": "ter_0000000000000G00000000000H", "value": {
              "id": "ter_0000000000000G00000000000H",
              "name": "Clearing",
              "source": { "authored": { "grid": {
                  "origin": [-64.0, -64.0],
                  "cell_m": 64.0,
                  "nx": 3,
                  "nz": 3,
                  "heights": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
              } } },
              "elevation": { "base_m": 0.0, "height_scale": 1.0 },
              "cliffs": { "slope_threshold_rad": 0.9, "cliff_layer": null },
              "layers": [
                { "material": "mat_0000000000000G00000000000P", "role": "surface", "min_m": 0.0, "max_m": 0.0, "max_slope_rad": 1.5707963267948966 }
              ],
              "water_level_m": null
          } }
        ],
        "biomes": [],
        "scatter_rules": [],
        "objects": [
          { "key": "sob_0000000000000G00000000000K", "value": {
              "id": "sob_0000000000000G00000000000K",
              "name": "Oak, clearing, A",
              "kind": { "placement": { "asset": {
                  "asset": { "project": "prj_0000000000000G000000000000", "asset": "ast_0000000000000G00000000000E" },
                  "clip": null,
                  "time": 0
              } } },
              "transform": { "translation": [12.0, 0.0, -4.5], "rotation": [0.0, 0.3826834323650898, 0.0, 0.9238795325112867], "scale": [1.0, 1.0, 1.0] },
              "ground_snap": true,
              "ground_offset_m": 0.0,
              "seed": 4243,
              "visible": true,
              "band_override": null,
              "collider": null,
              "interactive": null
          } }
        ],
        "object_order": ["sob_0000000000000G00000000000K"],
        "overrides": [],
        "climate": {
          "moisture": { "constant": { "value": 0.5 } },
          "temperature": { "constant": { "value": 0.5 } }
        },
        "atmosphere": { "band_haze": [], "default_haze": null },
        "layers": { "bands": [
          { "name": "ground", "role": "midground", "min": null, "max": null, "parallax": 1.0, "exported": true }
        ] },
        "chunking": { "tile_m": "m32", "max_tiles": 65536 },
        "lod": { "mode": "exact", "thresholds_px": [0.5, 4.0] },
        "wind": []
    } }
  ],
  "clips": [],
  "render_bindings": [],
  "overrides": [],
  "conflicts": [],
  "art_direction": null,
  "export_profiles": [],
  "metadata": {
    "name": "Forest",
    "description": "",
    "created_at": 1767225600000,
    "modified_at": 1767225600000,
    "created_by": "human.author"
  }
}
```

- The `Scene` fields are exactly those of environments/model-scene.md §3 (`type:Scene`): `id`, `name`, `extent`, `seed`, `terrains`,
  `biomes`, `scatter_rules`, `objects`, `object_order`, `overrides`, `climate`, `atmosphere`, `layers`, `chunking`, `lod` and
  `wind`. The scene has no `lights` field (rulings-r1 R9.1). Its `overrides` map is keyed by `DerivationKey` and is empty, because no
  scatter member is edited.
- `extent` is an `Aabb2` of 128 m per side, inside `[MIN_SCENE_EXTENT_M, MAX_SCENE_EXTENT_M]` (`environments/limits.md` §1; DEF-DOM-R7-137).
- `layers` has one band, so its ranges are contiguous and disjoint (depth-render.md §1.2). `chunking.tile_m` is `m32`, which gives
  `4 × 4 = 16` tiles at most `MAX_TILES_PER_SCENE` (`environments/limits.md` §1). The default LOD thresholds are `DEFAULT_LOD_THRESHOLDS_PX` (`environments/limits.md` §5). `lod.mode` is `exact`, the only mode canonical output and exports use
  (model-scene.md, `LodPolicy`).
- The terrain grid has 9 samples at 64 m spacing covering the 128 m extent (`nx = nz = 3`). `layers[0]` is the base layer:
  its role is `surface` and its range fields are ignored. `material` names `mat_…P`, a project library material whose value is the fixture "Ground material `mat_GROUND`" of `rendering/art-direction/fixtures.md` (§0.2).
- The document is valid as written. Its scene's `objects` map names `ast_…E` in `doc_TREES`, which the project's `AssetLocator`
  resolves (§4.1).

### 4.3 Form of the ENV-owned values

The ENV-owned values of §4.2 (`Climate`, `SceneAtmosphere`, `LayerPartition`, `ChunkConfig`, `LodPolicy` and `Terrain`) are the
values of `environments/canonical-fixture.md` §2 (scene-level fields), §3 (terrain `ter_…H`) and §4 (material `mat_…P`).
That file is the authority for the values (numbers, ids, list lengths) and is written in the JSON form of serialization.md §6
(its §1). The JSON of §4.2 for `climate`, `atmosphere`, `layers`, `chunking`, `lod` and the terrain `ter_…H` is identical to the
values of `environments/canonical-fixture.md` §2 to §4, character for character apart from layout; this file copies them one to
one and chooses none of them. The layer-0 material `mat_…P` is the ART fixture "Ground material `mat_GROUND`" of
`rendering/art-direction/fixtures.md` (§0.2).

## 5. Requirement

### REQ-DOM-010 — Every kind of content is one model, and its examples validate under the shared rules

- **Statement:** Every content kind of §1 is represented by `Document`, `Asset`, `Node` and `Component` with the field set of `data-model/`, and every example of §2 to §4 decodes under `deny_unknown_fields` and validates with zero errors under DATA's validation, when the library values of §0.2 that the examples name are supplied by their owners.
- **Priority:** must

#### AC-DOM-010.1 — Example validation

- **Criterion:** A test fixture decodes the documents `doc_CREATURES`, `doc_TREES` and `doc_FOREST` of §2.1, §3.1 and §4.2 from the JSON given there, under `deny_unknown_fields` with no default, and runs `validate.project` on each with the library values of §0.2 supplied; the report has zero errors in 100% of the runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [json("doc_CREATURES", "§2.1"), json("doc_TREES", "§3.1"), json("doc_FOREST", "§4.2"), library_values("§0.2"), decode_options("deny_unknown_fields", "no_default")].
do := [decode("doc_CREATURES"), decode("doc_TREES"), decode("doc_FOREST"), validate_project("doc_CREATURES"), validate_project("doc_TREES"), validate_project("doc_FOREST")].
expect := [decoded("doc_CREATURES"), decoded("doc_TREES"), decoded("doc_FOREST"), error_count("doc_CREATURES") == 0, error_count("doc_TREES") == 0, error_count("doc_FOREST") == 0].
```

#### AC-DOM-010.2 — Kind independence

- **Criterion:** For each of the ten `DocumentKind` variants of §1, a document with the same content and a different kind hint validates with an identical report, in 100% of 1,000 generated documents per kind (10,000 documents in total).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, document_kind, all(D, document,
        holds(validate.project_report(domain.with_kind(D, K)) == validate.project_report(D)))).
evidence := sampled_each(gen.DocumentOfKind, 1000).
```

#### AC-DOM-010.3 — Generated trees keep ids under parameter change

- **Criterion:** For 1,000 random oak instances with a parameter change that keeps the semantic keys, the set of derived ids of the effective tree, each computed by `Id::<Node>::derived` from its key, is unchanged in 100% of cases (REQ-DOM-003).
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, oak_param_change,
        holds(domain.keeps_semantic_keys(O))
        => holds(array.same_set(domain.tree_derived_ids(domain.effective_tree(domain.instance_before(O))), domain.tree_derived_ids(domain.effective_tree(domain.instance_after(O)))))).
evidence := sampled(gen.OakParamChange, 1000).
```

## Testing requirements

TEST-DOM-010 in `tests.md`.
