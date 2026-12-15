# Errors: DATA error codes, typed enum and details

Owner: DATA. Contract basis: `architecture/contracts.md` §16 (errors are values; each subsystem's error
enum maps one-to-one onto its `err:` codes), `architecture/commands.md` §4 (`CommandError`, `ErrorDetails`,
rule E3: detail keys are fixed per code by the table in this file). Namespaces: `validate`, `asset`,
`node`, `component` (contracts §9.1).

## 1. The typed error enum

### type:ModelError — DATA's error values

- **Owner:** DATA

```rust
/// One variant per `err:` code of §2. `From<ModelError> for CommandError` sets `code`, `message`,
/// `path` and `details` (commands.md §4, rule E1). The `code()` method is exhaustive.
#[derive(Clone, Debug, PartialEq)]
pub enum ModelError {
    // validate.*
    /// Raised by the ARCH project-open gate (project-document.md §1.2), not by DATA's command functions.
    ProjectNotOpen { project: Id<Project> },
    IdExhausted { replica: ReplicaId },
    InvalidName { field: NameField, reason: NameError },
    InvalidTransform { reason: TransformIssue },
    NonFinite { path_hint: SmolStr },
    NonCanonical { offset: u64 },
    DecodeFailed { offset: u64, reason: SmolStr },
    SchemaTooNew { found: SchemaVersion, current: SchemaVersion },
    ReferenceDangling { rule: RuleId, target: SmolStr },
    ImportInvalid { issues: u32 },
    /// Raised by `build_asset_locator` only (project-document.md §1.3). The code is PER's `err:project.not_found`.
    ProjectNotFound { project: Id<Project> },
    /// Raised by `build_asset_locator` only: one asset or scene id held by two documents (INV-DATA-024).
    DuplicateId { id: SmolStr },
    // asset.*
    AssetNotFound { asset: Id<Asset> },
    AssetInUse { asset: Id<Asset>, referrers: Vec<Referrer> },
    AssetLimitExceeded { limit: u32 },
    // node.*
    NodeNotFound { node: Id<Node> },
    NodeCycle { node: Id<Node>, ancestor: Id<Node> },
    NodeMultipleParents { node: Id<Node> },
    NodeDepthExceeded { node: Id<Node>, depth: u32 },
    NodeRootProtected { node: Id<Node> },
    NodeIndexOutOfRange { index: u32, len: u32 },
    NodeGeneratedReadonly { node: Id<Node> },
    NodeLimitExceeded { parent: Id<Node>, limit: u32 },
    NodeInUse { node: Id<Node>, referrers: Vec<Referrer> },
    // component.*
    ComponentNotFound { node: Id<Node>, key: ComponentKey },
    ComponentAlreadyPresent { node: Id<Node>, key: ComponentKey },
    ComponentKeyNotSettable { key: ComponentKey },
    ComponentGeneratedReadonly { node: Id<Node> },
    ComponentUnknownTag { tag: SmolStr },
    ComponentInvalidPayload { issues: Vec<ValidationIssue> },
    ComponentLimitExceeded { limit: u32 },
    ComponentInUse { node: Id<Node>, key: ComponentKey, referrers: Vec<Referrer> },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NameField { Project, Document, Asset, Node, Description }

/// Reasons of `err:validate.invalid_transform`. The checks and limits are GEO's (ADR-0213).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransformIssue { NonFinite, ScaleTooSmall, ScaleTooLarge, TranslationTooLarge, RotationNotUnit, AffineSingular }

/// One entity that refers to a target that an operation wants to remove or change.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Referrer {
    /// `RuleId` of the reference row (R01 to R37, without the withdrawn R15 and R24) that holds the reference.
    pub rule: RuleId,
    /// Canonical text id of the referring entity.
    pub id: SmolStr,
}

impl ModelError {
    /// The `err:` code. Exhaustive `match`; the table in §2 lists exactly these codes.
    pub fn code(&self) -> ErrorCode;
}
```

`ValidationIssue`, `RuleId` and `ReplicaId` are defined in `validation.md` and `identity.md`.

## 2. Error codes

Each row defines one code. The `Details` column lists the detail keys that `ErrorDetails` carries for the
code (commands.md rule E3); no other key appears. `Path` states the payload location the error reports
(commands.md rule E4).

| Code | Meaning | Details | Path |
|---|---|---|---|
| `err:validate.project_not_open` | The command names a project that is not in `SessionState::open_projects`. Raised by the ARCH gate before DATA runs (project-document.md §1.2). | `project` (Id) | `project` |
| `err:validate.id_exhausted` | The replica counter is `u64::MAX`; no further authored id exists for that replica. | `replica` (Int) | — |
| `err:validate.invalid_name` | A name fails the grammar of project-document.md §4 (first failing check), or a document description fails its rule (`field` = `description`, `reason` `too_long` or `not_nfc` or `control_character`; empty is valid for a description). | `field` (Text: `project`, `document`, `asset`, `node`, `description`), `reason` (Text: `empty`, `too_long`, `not_nfc`, `control_character`, `edge_whitespace`) | the name field |
| `err:validate.invalid_transform` | A transform fails GEO's validator (ADR-0213; for an `Affine` value, ADR-0215): a non-finite component, a scale with `\|s\|` below `MIN_SCALE` or above `MAX_SCALE`, a translation component above `MAX_TRANSLATION_M`, or a rotation that is not unit length within the tolerance, or an affine value whose determinant is at most `GEO_EPS_DET` in magnitude. | `reason` (Text: `non_finite`, `scale_too_small`, `scale_too_large`, `translation_too_large`, `rotation_not_unit`, `affine_singular`) | `transform` |
| `err:validate.non_finite` | A NaN or infinite `f64` reached an encoder or decoder. | `path_hint` (Text) | the value's location |
| `err:validate.non_canonical` | Bytes are not the canonical encoding (overlong varint, unsorted map, non-NFC text, trailing bytes). | `offset` (Int) | — |
| `err:validate.decode_failed` | Bytes cannot be decoded: bad magic, unregistered object kind, bad `bool`, bad variant index, or malformed JSON. | `offset` (Int), `reason` (Text) | — |
| `err:validate.tag_duplicate` | A tagged field repeats the tag of the previous one (serialization.md §4.3). | `tag` (Int), `offset` (Int) | — |
| `err:validate.tag_out_of_order` | A tagged field has a tag below the previous one (serialization.md §4.3). | `tag` (Int), `offset` (Int) | — |
| `err:validate.schema_too_new` | The object's schema is newer than this build's `CURRENT_SCHEMA`. | `found_major`, `found_minor`, `current_major`, `current_minor` (Int) | — |
| `err:validate.reference_dangling` | A reference field names an id absent from its scope (decode or import). | `rule` (Text, R-row id), `target` (Text, id text) | the field |
| `err:validate.import_invalid` | Imported data fails validation; the import is refused. | `issues` (Int) | — |
| `err:validate.duplicate_id` | One asset or scene id is held by two documents of the project (INV-DATA-024), found by `build_asset_locator`. | `id` (Text) | — |
| `err:asset.not_found` | The asset id is not in the document. | `asset` (Id) | `asset` |
| `err:asset.in_use` | A `Reject` reference holds the asset: R17 (scene placement), R21 (export profile root), R33 (scatter member) or R35 (object override content). | `asset` (Id), `referrers` (List of Map: `rule`, `id`) | `asset` |
| `err:asset.limit_exceeded` | The document already holds `MAX_ASSETS_PER_DOCUMENT` assets. | `limit` (Int) | `document` |
| `err:node.not_found` | The node id is not in the stored tree of the asset, a child listed in a tree is missing, or the root of a `world_transforms` traversal is not a key of `nodes` (asset-node.md §4.1, step 0). | `node` (Id) | `node` |
| `err:node.cycle` | The target parent is in the subtree of the moved node, or a traversal found a real cycle (a child that is an ancestor on the current path). | `node` (Id), `ancestor` (Id) | `new_parent` |
| `err:node.multiple_parents` | A traversal reached a node a second time without a cycle, so the node has two parents (INV-DATA-004). Returned only by `world_transforms` (asset-node.md §4.1). | `node` (Id) | `node` |
| `err:node.depth_exceeded` | A move would make a node deeper than `MAX_TREE_DEPTH`. | `node` (Id), `depth` (Int) | `new_parent` |
| `err:node.root_protected` | The command deletes or reparents the root. | `node` (Id) | `node` |
| `err:node.index_out_of_range` | The index is greater than the child count of the target parent. | `index` (Int), `len` (Int) | `index` |
| `err:node.generated_readonly` | The command names a generator-owned node (a derived id not in the stored tree), or a parent that is generator-owned. | `node` (Id) | `node` or `parent` |
| `err:node.limit_exceeded` | The target parent would exceed `MAX_CHILDREN_PER_NODE` children. | `parent` (Id), `limit` (Int) | `parent` |
| `err:node.in_use` | A `Reject` reference holds the node: R07, R10, R11, R09 or R08 through a bone of the node's skeleton, or R26 (the node is a generator mount point). | `node` (Id), `referrers` (List of Map: `rule`, `id`) | `node` |
| `err:component.not_found` | The node has no component under the key. | `node` (Id), `key` (Text) | `key` |
| `err:component.already_present` | `component.add` names a key the node already has. | `node` (Id), `key` (Text) | `component` |
| `err:component.key_not_settable` | The key is `Provenance` (system-managed), `Semantic` (use `node.set_semantic_tags`) or `PhysicsDefaults` (PHY commands only, DEF-DATA-R11-122). | `key` (Text) | `component` |
| `err:component.generated_readonly` | The node is generator-owned. | `node` (Id) | `node` |
| `err:component.unknown_tag` | A semantic tag is not in the vocabulary (§5.1 of components.md). | `tag` (Text) | `tags[i]` |
| `err:component.invalid_payload` | The payload fails its owner's validator, a DATA cross-rule, or a reserved-schema check. | `issues` (List of Map: `rule`, `severity`, `message`) | `component` |
| `err:component.limit_exceeded` | A component count, tag count or payload size limit is exceeded. | `limit` (Int) | `component` |
| `err:component.in_use` | `component.remove` would leave a `Reject` reference (R08, R09, R10) dangling. | `node` (Id), `key` (Text), `referrers` (List of Map) | `key` |

Codes owned by other areas that DATA commands also return: `err:document.not_found` (PER, document lookup),
`err:app.invalid_payload` (ARCH, payload decoding), `err:app.invalid_envelope` and `err:app.stale_command_id`
(ARCH, envelope checks). DATA does not define them.

### 2.1 Mapping from ModelError to codes

Each variant of `ModelError` maps to exactly one row of §2:

| Variant | Code |
|---|---|
| `ProjectNotOpen` | `err:validate.project_not_open` |
| `IdExhausted` | `err:validate.id_exhausted` |
| `InvalidName` | `err:validate.invalid_name` |
| `InvalidTransform` | `err:validate.invalid_transform` |
| `NonFinite` | `err:validate.non_finite` |
| `NonCanonical` | `err:validate.non_canonical` |
| `DecodeFailed` | `err:validate.decode_failed` |
| `TagDuplicate` | `err:validate.tag_duplicate` |
| `TagOutOfOrder` | `err:validate.tag_out_of_order` |
| `SchemaTooNew` | `err:validate.schema_too_new` |
| `ReferenceDangling` | `err:validate.reference_dangling` |
| `ImportInvalid` | `err:validate.import_invalid` |
| `ProjectNotFound` | `err:project.not_found` |
| `DuplicateId` | `err:validate.duplicate_id` |
| `AssetNotFound` | `err:asset.not_found` |
| `AssetInUse` | `err:asset.in_use` |
| `AssetLimitExceeded` | `err:asset.limit_exceeded` |
| `NodeNotFound` | `err:node.not_found` |
| `NodeCycle` | `err:node.cycle` |
| `NodeMultipleParents` | `err:node.multiple_parents` |
| `NodeDepthExceeded` | `err:node.depth_exceeded` |
| `NodeRootProtected` | `err:node.root_protected` |
| `NodeIndexOutOfRange` | `err:node.index_out_of_range` |
| `NodeGeneratedReadonly` | `err:node.generated_readonly` |
| `NodeLimitExceeded` | `err:node.limit_exceeded` |
| `NodeInUse` | `err:node.in_use` |
| `ComponentNotFound` | `err:component.not_found` |
| `ComponentAlreadyPresent` | `err:component.already_present` |
| `ComponentKeyNotSettable` | `err:component.key_not_settable` |
| `ComponentGeneratedReadonly` | `err:component.generated_readonly` |
| `ComponentUnknownTag` | `err:component.unknown_tag` |
| `ComponentInvalidPayload` | `err:component.invalid_payload` |
| `ComponentLimitExceeded` | `err:component.limit_exceeded` |
| `ComponentInUse` | `err:component.in_use` |

`ProjectNotFound` is raised only by `build_asset_locator` (project-document.md §1.3), when the project is not a key of
`ProjectState::projects`; it reports PER's code `err:project.not_found` with the same details (`project`), as PER defines it
(persistence/errors.md). DATA does not define that code.

Messages are English, one sentence, and never contain a file-system path (commands.md rule E2).

### 2.2 Rule-to-code table (DEF-DATA-R1-006)

Every rule of validation.md that a command, decoder or import can violate maps to one code below. The command's
own checks return this code before any state change; a violation that a command did not check is returned with
the code of this table (operations.md §1, step 5). Rules not listed are reported only as validation issues and
cannot be violated by a command.

| Rule | Reached by | Code | Detail keys |
|---|---|---|---|
| INV-DATA-004 (child missing) | node.* and component.* commands on a stored tree | `err:node.not_found` | `node` |
| INV-DATA-004 (cycle) | `node.reparent` | `err:node.cycle` | `node`, `ancestor` |
| INV-DATA-004 (two parents) | `qry:node.world_transforms` on a corrupt tree | `err:node.multiple_parents` | `node` |
| INV-DATA-005 (nodes per asset, children per node) | `node.create`, `node.reparent`, `asset.duplicate`, import | `err:node.limit_exceeded` | `parent`, `limit` |
| INV-DATA-005 (depth) | `node.create`, `node.reparent` | `err:node.depth_exceeded` | `node`, `depth` |
| INV-DATA-005 (assets per document) | `asset.create`, `asset.duplicate`, import | `err:asset.limit_exceeded` | `limit` |
| INV-DATA-006 (name grammar) | every command that writes a name | `err:validate.invalid_name` | `field`, `reason` |
| INV-DATA-006 (description) | the PER command that writes `DocumentMetadata::description` | `err:validate.invalid_name` | `field` = `description`, `reason` |
| INV-DATA-007 (provenance) | `component.add`, `component.set` (key `Provenance`); decode | `err:component.key_not_settable`; `err:validate.decode_failed` | `key`; `offset`, `reason` |
| INV-DATA-008 (transform) | `node.create`, `node.set_transform` | `err:validate.invalid_transform` | `reason` |
| INV-DATA-009 (semantic shape) | `node.set_semantic_tags` (an empty set removes the component, so no violation); `asset.create` and `node.set_semantic_tags` with a duplicate tag in `tags` (DEF-DATA-R7-139) | `err:component.limit_exceeded`, `err:component.invalid_payload` | `limit`; `issues` (rule `INV-DATA-009`, message names the duplicate tag) |
| INV-DATA-012 (owner validator) | `component.add`, `component.set` | `err:component.invalid_payload` | `issues` |
| INV-DATA-014 (derived id stored) | decode of a stored node with a derived id and provenance other than `Baked` | `err:validate.decode_failed` | `offset`, `reason` |
| INV-DATA-015 (reference) | deletions, `component.remove`, `component.set` | `err:asset.in_use`, `err:node.in_use`, `err:component.in_use` | `referrers` |
| INV-DATA-015 (reference) | decode; import | `err:validate.reference_dangling`; `err:validate.import_invalid` | `rule`, `target`; `issues` |
| INV-DATA-016 (cross-component) | `component.add`, `component.set` | `err:component.invalid_payload` | `issues` (rule INV-DATA-016) |
| INV-DATA-016 (Geometry or Skeleton removed) | `component.remove` | `err:component.in_use` | `node`, `key`, `referrers` |
| INV-DATA-018 (category tag) | `asset.create`, `node.set_semantic_tags` | `err:component.invalid_payload` | `issues` (rule INV-DATA-018) |
| INV-DATA-019 (extension bounds) | `component.add`, `component.set` | `err:component.limit_exceeded`; `err:component.invalid_payload` (reserved schema) | `limit`; `issues` |
| INV-DATA-020 (extension schema) | decode | `err:validate.decode_failed` | `offset`, `reason` |
| INV-DATA-024 (asset or scene id held twice) | `build_asset_locator` | `err:validate.duplicate_id` | `id` |
| INV-DATA-033 (outgoing set) | Not a command rule. The decoder does not recompute `outgoing`; PER refuses a project whose stored set differs, on open (`err:store.corrupt`, PER); `validate.project` reports it as an issue with rule `INV-DATA-033` | `err:store.corrupt` (PER) | — |
| INV-DATA-027 (counter dominance) | `alloc_authored`; import | `err:validate.id_exhausted`; `err:validate.import_invalid` | `replica`; `issues` |
| INV-DATA-029 (id uniqueness) | import | `err:validate.import_invalid` | `issues` |
| INV-DATA-032 (generator mount) | the SYN or EDIT command that writes a mount | that owner's code; the DATA validator reports INV-DATA-032 | owner's keys |
| INV-DATA-025 (finite numbers) | every encoder, decoder and constructor | `err:validate.non_finite` | `path_hint` |

INV-DATA-010, 011, 001, 002, 003, 013, 017, 021, 022, 023, 024, 026, 028, 030 and 031 cannot be violated through a
command: they are type-level or decode-level rules, or they are checked by the owner. Their decode-path codes are
`err:validate.decode_failed` (for bytes that do not form a value) and `err:validate.non_canonical`.

### REQ-DATA-027 — Every DATA error is a typed value with a fixed code and detail set

- **Statement:** Every rejection by a DATA command, query, decoder or validator is a `ModelError` variant whose code is listed in §2, whose details are exactly the keys of its row, and whose state change is nothing (commands.md rule E5).
- **Priority:** must

#### AC-DATA-027.1 — Code and detail agreement

- **Criterion:** For 50,000 generated failing inputs over the commands of `operations.md`, the returned error's code is the row code of its variant, and its detail keys equal the row's key set, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, failing_input,
        holds(data.error_code(I) == data.row_code(I) and data.detail_keys(I) == data.row_keys(I))).
evidence := sampled(gen.FailingInput, 50000).
```

#### AC-DATA-027.2 — Unchanged state on error

- **Criterion:** For the same 50,000 inputs, the state after an `Err` has the same `ContentHash` as the input state, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, failing_input,
        holds(content_hash(state_after(I)) == content_hash(state(I)))).
evidence := sampled(gen.FailingInput, 50000).
```

## Testing requirements

TEST-DATA-027 in `tests.md`.
