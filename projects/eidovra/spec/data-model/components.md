# Components, provenance, semantic tags and extensions

Owner: DATA. Contract basis: `architecture/contracts.md` §3.1 and §9.2 (each component payload type is
owned by the area named in the component's row of §2). Decisions: ADR-0203 (closed component enum;
components are addressed by node and key, not identified), ADR-0202 (external enum tagging in both
encodings). Crate: `eidovra-data`.

## 1. The closed component enum

### type:Component — One component of a node

- **Owner:** DATA

```rust
/// One variant per component kind. A node holds at most one component per `ComponentKey` (§2).
/// Payload types are owned by the areas named in §2; DATA references them by name only.
#[derive(Clone, Debug, PartialEq)]
pub enum Component {
    Geometry(Geometry),                                 // GEO: planar or volumetric shape
    Surface(PixelSurface),                              // RAS: pixel surface parameterization
    MaterialRef(MaterialRef),                           // ART: reference to a library material
    Skeleton(Skeleton),                                 // RIG: bones and joint limits
    Skin(SkinWeights),                                  // RIG: per-vertex bone influences
    Sockets(OrdMap<Id<Socket>, Socket>),                // RIG: attachment points
    Colliders(OrdMap<Id<Collider>, Collider>),          // PHY: collision geometry
    PhysicsBody(PhysicsBody),                           // PHY: mass, simulation parameters
    Constraints(OrdMap<Id<Constraint>, Constraint>),    // PHY: physical constraints
    AnimationBinding(AnimationBinding),                 // ANI: channel targets for clips
    RenderLayer(RenderLayer),                           // REN: layer order, depth and occlusion
    ExportMeta(ExportMeta),                             // EXP: names, tags, export hints
    Semantic(SemanticTags),                             // DATA: §5
    Provenance(Provenance),                             // DATA: §3
    Extension(Extension),                               // DATA: §6
    PhysicsDefaults(PhysicsDefaults),                   // PHY: asset-level default material and force fields (§2)
    Modifiers(ModifierStack),                           // GEO: non-destructive modifier stack (geometry/model-import.md §3; ADR-1506)
    SpriteMesh(SpriteMesh),                             // RIG: 2D mesh over a sprite source (rigging/mesh2d.md §2; ADR-1506)
    Slots(Slots),                                       // RIG: equipment slots, attachments and skin sets (rigging/outfits.md §2; ADR-1506)
}

impl Component {
    /// The key under which this component is stored. Exhaustive `match`; no wildcard arm.
    pub fn key(&self) -> ComponentKey;
}
```

### type:ComponentKey — Storage key of a component inside a node

- **Owner:** DATA

```rust
/// Declaration order is the canonical order and the derived `Ord` order. It is part of the encoding
/// (serialization.md §3.1) and must not change within schema major 1.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ComponentKey {
    Geometry, Surface, MaterialRef, Skeleton, Skin, Sockets, Colliders, PhysicsBody,
    Constraints, AnimationBinding, RenderLayer, ExportMeta, Semantic, Provenance,
    Extension(SchemaId), PhysicsDefaults, Modifiers, SpriteMesh, Slots,
}
```

- The enum is closed. A new component kind is a new variant, which is a schema change (PER migration).
  Extension components (§6) are the only path for kinds that no owner has specified. `PhysicsDefaults` is appended
  after `Extension` (serialization.md §3.1, index 15), so the indices 0 to 14 of every existing component are unchanged. `Modifiers`, `SpriteMesh` and `Slots` are appended after it at indices 16, 17 and 18 (ADR-1506; pending OQ-int-A1, WG-6849-anim-4, WG-6849-gen-6).
- `Component::key` maps the variants of `Component` bijectively onto the variants of `ComponentKey`
  (INV-DATA-011).

### REQ-DATA-015 — Components form one closed enum with one owner per variant

- **Statement:** Every component of every node is one `Component` variant whose payload type is owned by the area named in §2. A node holds at most one component per `ComponentKey`. Components are not identified entities: a component is addressed by its node id and its key.
- **Priority:** must

#### AC-DATA-015.1 — One component per key

- **Criterion:** For 100,000 random component sets, the map keyed by `ComponentKey` rejects every set containing two components with the same key at decode time, and accepts every set with distinct keys: 100% classification accuracy.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, component_set,
        holds(is_ok(canon.decode_component_map(S)) == array.is_distinct(data.component_keys_of(S)))).
evidence := sampled(gen.ComponentSet, 100000).
```

#### AC-DATA-015.2 — Variant coverage

- **Criterion:** `Component` and `ComponentKey` each have exactly 19 variants, and `Component::key` maps the variants of `Component` bijectively onto the variants of `ComponentKey`. Checked by a compile-time exhaustive `match` in the test crate: 100% of builds.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(data.component_variant_count() == 16
        and data.component_key_variant_count() == 16
        and data.component_key_map_bijective()).
evidence := concrete.
```

## 2. Component table

| Key | Payload | Owner | Restrictions beyond `references.md` |
|---|---|---|---|
| Geometry | `Geometry` | GEO | At most one per node. Coordinates are node-local. |
| Surface | `PixelSurface` | RAS | Valid only on a node that also has Geometry (INV-DATA-016). |
| MaterialRef | `MaterialRef` | ART | `material` references a project library material (R05). |
| Skeleton | `Skeleton` | RIG | At most one per asset (INV-DATA-016). Bones form a forest (R23). The bones belong to the node that holds this component (the owning node, DEF-DATA-R1-009); deleting that node removes them, subject to the reject rules R08 to R10 (references.md §1). |
| Skin | `SkinWeights` | RIG | Requires a Skeleton in the same asset and a Geometry on the same node (INV-DATA-016). |
| Sockets | `OrdMap<Id<Socket>, Socket>` | RIG | Each socket names a bone of the asset's Skeleton (R09). |
| Colliders | `OrdMap<Id<Collider>, Collider>` | PHY | Each collider names a bone or the node itself (R10). |
| PhysicsBody | `PhysicsBody` | PHY | At most one per node (structural, by key). |
| Constraints | `OrdMap<Id<Constraint>, Constraint>` | PHY | Each constraint names up to two nodes of the same asset (R11). |
| AnimationBinding | `AnimationBinding` | ANI | Clip references resolve in the document (R06); channel targets are R07. |
| RenderLayer | `RenderLayer` (`rendering/composition.md` §4, type owned by REN) | REN | At most one per node (structural, by key). `order` is checked when stored: a value outside `0..=1023` returns `err:component.invalid_payload` with `details.issues` holding one entry `{ rule, severity: "error", message }`, where `rule` is the REN validator rule of the order range (DEF-DATA-R11-123; the single code for this rejection is `err:component.invalid_payload`, so `err:render.invalid_layer` is not used for it). An absent component means the REN default (`order` 0, both shadow flags true). |
| ExportMeta | `ExportMeta` | EXP | Export names satisfy EXP's name grammar. |
| Semantic | `SemanticTags` | DATA | §5 vocabulary; at most `MAX_TAGS_PER_NODE` tags; present only when non-empty (INV-DATA-009). |
| Provenance | `Provenance` | DATA | Required on every node. Stored nodes allow `Authored` and `Baked` only (§3, INV-DATA-007). |
| Extension(SchemaId) | `Extension` | DATA | §6 limits. |
| Modifiers | `ModifierStack` (`geometry/model-import.md` §3, type owned by GEO) | GEO | At most one per node, on a node that holds a `Geometry` (structural, by key); the base geometry is never changed by the stack (ADR-1406). Promoted from the extension component `eidovra.modifiers.v1` by ADR-1506. |
| SpriteMesh | `SpriteMesh` (`rigging/mesh2d.md` §2, type owned by RIG) | RIG | At most one per node; a node carries a `SpriteMesh` or a skinned `Geometry` mesh, never both (mesh2d.md §2). When a `Skin` component is present, its `SkinWeights::vertices` count equals the vertex count of the `SpriteMesh`. |
| Slots | `Slots` (`rigging/outfits.md` §2, type owned by RIG) | RIG | At most one per asset, on the node that carries the `Skeleton` (outfits.md §2). |
| PhysicsDefaults | `PhysicsDefaults` (`physics/forces-fields.md` §7b, type owned by PHY) | PHY | Valid only on the root node of an asset, and at most one per asset (INV-DATA-016). It holds `material: PhysicalMaterial` and `force_fields: Vec<ForceField>`, both PHY types. An absent component means the PHY defaults. Changed only through `cmd:physics.material_set` and `cmd:physics.force_default_set` (PHY). The generic `component.add`, `component.set` and `component.remove` refuse the key with `err:component.key_not_settable` on every node (commands-component.md, Key settability). |

Each payload's internal validity (for example, a bone hierarchy has no cycles, a mass is positive) is
owned by the payload's owner. `validate.asset` calls the owner's validator for every component it
contains and reports the owner's issues under the owner's rule ids. DATA owns the cross-component and
reference rules only.

### REQ-DATA-016 — Owner validators run for every component

- **Statement:** Validation of a component is the owner's validator for its payload plus the DATA rules in this document and `references.md`. No component is stored, returned by a query or accepted by a command without having passed both.
- **Priority:** must

#### AC-DATA-016.1 — Coverage of owner validators

- **Criterion:** For 10,000 generated assets, the set of owner validators invoked by `validate.asset` equals the set of component keys present on the asset's nodes, in 100% of assets.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(10000, asset)].
do := [validate.asset(each(given))].
expect := [owner_validators_invoked(each(given)) == component_keys_present(each(given))].
```

#### AC-DATA-016.2 — Cross-component prerequisites

- **Criterion:** For 10,000 generated assets with random component sets, `validate.asset` reports INV-DATA-016 for exactly the cases where a Surface lacks a Geometry on its node, a Skin lacks a Geometry on its node or lacks a Skeleton in the asset, or the asset has two Skeleton components: 100% detection, zero false positives.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, asset,
        holds((array.len(validate.asset_issues_rule(A, "INV-DATA-016")) > 0)
            == (data.surface_lacks_geometry(A) or data.skin_lacks_geometry(A)
                or data.skin_lacks_skeleton(A) or data.has_two_skeletons(A)))).
evidence := sampled(gen.Asset, 10000).
```

## 3. Provenance

### type:Provenance — How a node came to exist

- **Owner:** DATA

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum Provenance {
    /// Created by a user, an agent or a command. Id origin Authored. Stored.
    Authored,
    /// Produced by a generator run. Id origin Derived, equal to `Id::derived(key)`. Effective tree only.
    Generated { key: DerivationKey },
    /// Added by an override layer (EDIT) under a generated parent. Id origin Authored. Effective tree only.
    Override { layer: Id<OverrideLayer> },
    /// Generated data materialized by an explicit bake (EDIT). Id origin Derived, equal to `Id::derived(key)`. Stored.
    Baked { key: DerivationKey, source_hash: ContentHash },
}

impl Provenance {
    /// The derivation root of `Generated` and `Baked` (`key.root`); `None` otherwise.
    pub fn root(&self) -> Option<DerivationRoot>;
    /// True for `Generated` and `Baked` (the derived-id lineage).
    pub fn is_generated_lineage(&self) -> bool;
    /// True for the two variants that may be stored.
    pub fn is_storable(&self) -> bool;
}
```

| Variant | Node id origin | In stored tree | Editable by DATA commands | Set by |
|---|---|---|---|---|
| Authored | Authored | Yes | Yes | `asset.create`, `node.create`, `asset.duplicate` (copies) |
| Generated | Derived | No (effective tree only) | No | SYN, when a generator instance produces the node |
| Override | Authored | No (EDIT's override layer) | No; changed through EDIT's `override.*` | EDIT |
| Baked | Derived | Yes | Yes | EDIT's `bake` commands, which convert a Generated node |

- `Provenance::Override` is reserved for EDIT's override-layer nodes and carries no parameter value. Parameter
  overrides are SYN's `GeneratorInstance::overrides` (rulings-r1 R6.11, tier 1 of EDIT's precedence) and never use
  this variant.
- `key.root` of `Generated` and `Baked` is a `DerivationRoot` (identity.md §3): a generator instance (row R03) or a
  scatter rule (row R36).
- A bake records `key` (unchanged) and `source_hash`, the `ContentHash` of the generator output node at
  bake time. The node keeps its derived id, so overrides and references anchored to the id keep
  resolving after the bake.
- Duplication never produces a `Generated`, `Override` or `Baked` node: copies are `Authored`
  (`references.md` §3).

### REQ-DATA-017 — Provenance is set on every node and fixes the id origin

- **Statement:** Every node has exactly one `Provenance` component. A node id has origin `Derived` if and only if its provenance is `Generated` or `Baked`, and in those cases the id equals `Id::derived(key)`. Stored nodes have provenance `Authored` or `Baked`.
- **Priority:** must

#### AC-DATA-017.1 — Origin agreement

- **Criterion:** For 100,000 random nodes produced by the generators in the test suite and by commands, the origin of the node id equals `Derived` exactly when provenance is `Generated` or `Baked`, and the id equals `Id::derived(key)` for the stored key, in 100% of nodes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, node,
        holds((id.origin(node.id(N)) == Derived()) == (node.provenance_kind(N) == Generated() or node.provenance_kind(N) == Baked())))
    & all(N, node,
        (holds(id.origin(node.id(N)) == Derived())
            => holds(node.id(N) == id.derived(node.stored_key(N))))).
evidence := [sampled(gen.AnyNode, 100000), sampled(gen.AnyNode, 100000)].
```

#### AC-DATA-017.2 — Missing or duplicated provenance

- **Criterion:** A node set with no `Provenance` component, or with two keys that are both `Provenance`, is rejected by `validate.asset` with rule INV-DATA-007 in 100% of 10,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, bad_provenance_node_set,
        holds(array.len(validate.asset_issues_rule(data.asset_of(A), "INV-DATA-007")) > 0)).
evidence := sampled(gen.BadProvenanceNodeSet, 10000).
```

#### AC-DATA-017.3 — Stored provenance

- **Criterion:** A stored node with provenance `Generated` or `Override` is rejected with rule INV-DATA-007 in 100% of 10,000 generated cases, and every stored node with `Authored` or `Baked` provenance passes that rule in 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, stored_generated_or_override_node,
        holds(array.len(validate.asset_issues_rule(data.asset_of(N), "INV-DATA-007")) > 0))
    & all(N, stored_authored_or_baked_node,
        holds(array.len(validate.asset_issues_rule(data.asset_of(N), "INV-DATA-007")) == 0)).
evidence := [sampled(gen.StoredGeneratedOrOverrideNode, 10000), universal].
```

## 4. Derivation key

`DerivationKey` and its id computation are defined in `identity.md` §3. Its fields reference SYN types
(`Id<GeneratorInstance>`, `GenNodeKey`). DATA requires `GenNodeKey` to have a canonical encoding fixed by
SYN (`_interfaces.md`, Consumes).

## 5. Semantic tags

### type:SemanticTag — One tag from the vocabulary or the user namespace

- **Owner:** DATA

```rust
/// Validated by `SemanticTag::new` against §5.1. Ordered by its string.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct SemanticTag(SmolStr);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SemanticTagError { TooLong, UnknownNamespace, UnknownMember, BadUserName }

impl SemanticTag {
    pub fn new(s: &str) -> Result<Self, SemanticTagError>;
    pub fn namespace(&self) -> TagNamespace;       // Category, Role or User
    pub fn as_str(&self) -> &str;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TagNamespace { Category, Role, User }
```

### type:SemanticTags — Tag set of one node

- **Owner:** DATA

```rust
/// Ordered, unique, at most MAX_TAGS_PER_NODE (32). Stored as the payload of `Component::Semantic`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SemanticTags(pub OrdSet<SemanticTag>);
```

### 5.1 Vocabulary

| Namespace | Grammar | Members |
|---|---|---|
| `category.` | closed list | `creature`, `character`, `vegetation`, `terrain`, `structure`, `object`, `effect`, `environment` |
| `role.` | closed list | `body`, `head`, `torso`, `neck`, `tail`, `leg`, `arm`, `wing`, `fin`, `foot`, `hand`, `eye`, `ear`, `snout`, `jaw`, `trunk`, `canopy`, `branch`, `leaf`, `root`, `stem`, `flower`, `fruit`, `ground`, `rock`, `water`, `prop`, `pillar`, `roof`, `wall`, `door`, `window`, `emitter` |
| `user.` | `user.` followed by `[a-z][a-z0-9_]{0,31}` | open, chosen by the author |

- A tag string is at most `MAX_TAG_BYTES` (64) bytes. An unknown `category.` or `role.` member is
  rejected with `err:component.unknown_tag`.
- Adding a vocabulary member is a minor-version change (serialization.md §5).
- A `category.*` tag may appear only on an asset's root node, at most one per asset (INV-DATA-018).
  `role.*` and `user.*` tags may appear on any node.
- Semantic tags carry meaning for selection and for other areas' rules (RIG treats `role.leg` as a limb
  candidate). They never change geometry, transforms or ids.

### REQ-DATA-018 — Semantic tags are a closed vocabulary with user extension

- **Statement:** Semantic tags come from the vocabulary of §5.1 or from the `user.` namespace, and from nowhere else. Tag sets are ordered, unique per node and bounded in number and length.
- **Priority:** must

#### AC-DATA-018.1 — Grammar acceptance

- **Criterion:** For 100,000 generated strings, `SemanticTag::new` accepts exactly the strings that are a `category.` or `role.` member or that match `user.[a-z][a-z0-9_]{0,31}`, in at most 64 bytes: 100% classification accuracy.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X, str,
        holds(is_ok(semantic_tag.new(X)) == ((data.vocabulary_category(X) or data.vocabulary_role(X)
            or str.matches(X, "user[.][a-z][a-z0-9_]{0,31}")) and str.byte_len(X) =< 64))).
evidence := sampled(gen.TagString, 100000).
```

#### AC-DATA-018.2 — Category placement

- **Criterion:** A `category.*` tag on a non-root node, or a second `category.*` tag on the root, is reported with rule INV-DATA-018 in 100% of 10,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, category_violation_asset,
        holds(array.len(validate.asset_issues_rule(A, "INV-DATA-018")) > 0)).
evidence := sampled(gen.CategoryViolationAsset, 10000).
```

## 6. Extension components

### type:Extension — Opaque component of an extension schema

- **Owner:** DATA

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Extension {
    /// Must equal the schema id of the component key that stores this value (INV-DATA-020).
    pub schema: SchemaId,
    /// Canonical bytes of the extension's own schema. Opaque to DATA. At most MAX_EXTENSION_PAYLOAD_BYTES.
    pub payload: Vec<u8>,
}
```

### type:SchemaId — Name and version of an extension schema

- **Owner:** DATA

```rust
/// Text form `<name>@<version>`. `name` matches `[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+`, at most
/// MAX_SCHEMA_ID_BYTES (128) bytes in total. `version` is a decimal u32 without leading zeros, 1..=4294967295.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct SchemaId { name: SmolStr, version: u32 }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SchemaIdError { Empty, TooLong, BadName, BadVersion }

impl SchemaId {
    /// Accepts every well-formed `<name>@<version>`, including reserved names, so that every stored value is representable.
    pub fn new(text: &str) -> Result<Self, SchemaIdError>;
    /// True exactly when the name starts with `eidovra.`. The check is made by the commands and by INV-DATA-019, not by `new`.
    pub fn is_reserved(&self) -> bool;
}
```

- DATA stores and round-trips `payload` byte-for-byte, including payloads whose schema is unknown to the
  running build. An unknown schema produces a warning, never an error (INV-DATA-021).
- The name prefix `eidovra.` is reserved for this specification (DEF-DATA-R7-125: `SchemaId::new` accepts it, and
  `is_reserved` is the check). The check runs in `cmd:component.add` and `cmd:component.set` (commands-component.md step 5)
  and in the validator rule INV-DATA-019. A reserved schema is refused by those commands with
  `err:component.invalid_payload` (rule INV-DATA-019). Closed kinds in §2 are never stored as extensions.

### REQ-DATA-019 — Extensions are opaque, bounded and round-trip exactly

- **Statement:** An extension's payload is preserved exactly on encode, decode, duplication and import, is never interpreted by DATA, and is bounded in size and count. Schemas under the reserved `eidovra.` name are rejected.
- **Priority:** must

#### AC-DATA-019.1 — Byte preservation

- **Criterion:** For 10,000 random payloads of 0 to 1 MiB with random valid schema ids, encode then decode returns byte-identical payloads and identical schema ids in 100% of cases; duplication and import preserve them in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(10000, extension(payload_bytes_between(0, 1048576), valid_schema_id()))].
forward := [encode(each(given))].
backward := [decode(each(given))].
expect := [payload_bytes_equal(decode(encode(each(given))), payload(each(given))),
    schema_id_equal(decode(encode(each(given))), schema(each(given))),
    duplicate_preserves_payload_and_schema(each(given)),
    import_preserves_payload_and_schema(each(given))].
samples := 10000.
```

#### AC-DATA-019.2 — Bounds

- **Criterion:** An extension payload of 1,048,577 bytes, or a 17th extension component on one node, is rejected with `err:component.limit_exceeded` in 100% of 1,000 trials; exactly 1,048,576 bytes and 16 extensions are accepted in 100%.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(component.check_extension_payload(1048577) == Err("component.limit_exceeded")
        and component.check_extension_count(17) == Err("component.limit_exceeded")
        and is_ok(component.check_extension_payload(1048576))
        and is_ok(component.check_extension_count(16))).
evidence := concrete.
```

#### AC-DATA-019.3 — Reserved names

- **Criterion:** For 10,000 generated schema ids, the reserved check returns true exactly when the name begins with `eidovra.`, and `Extension` values with reserved schemas are rejected with `err:component.invalid_payload` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, schema_id,
        holds(schema_id.is_reserved(S) == str.starts_with(name(S), "eidovra."))
        & (holds(schema_id.is_reserved(S)) => holds(data.extension_outcome(S) == Err("component.invalid_payload")))).
evidence := sampled(gen.SchemaId, 10000).
```

## 7. Terms

- **Asset** (`term:asset`): A rooted tree of nodes, each carrying a transform and components, that is the semantic unit of content. Assets are the same type for every content category (contracts §3.1).
- **Node** (`term:node`): One element of an asset tree, with a stable id, a local transform, an ordered child list and at most one component of each kind.
- **Provenance** (`term:provenance`): The fact of how a node came to exist: authored, generated by a generator instance, added by an override, or baked from generated data.
- **Semantic tag** (`term:semantic-tag`): A namespaced label on a node from the closed vocabulary or the user namespace, used for selection and for other areas' rules.
- **Generator-owned node** (`term:generator-owned-node`): A node of the effective tree whose provenance is Generated. It is never stored, so DATA commands cannot change it; only overrides (EDIT) or a bake change it.

## Testing requirements

TEST-DATA-015 to TEST-DATA-019 in `tests.md`; INV-DATA-007, 009, 011, 016, 018, 019, 020 and 021 in `validation.md`.
