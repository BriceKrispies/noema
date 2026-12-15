# Limits: every numeric bound of the data model

Owner: DATA. Every constant used by `data-model/` and `domain/` is listed here (contracts §17 rule 5).
A limit is enforced at command ingestion and at decoding. Exceeding a limit is always a typed error
(`errors.md`), never a truncation. Changing a value is a schema-level decision recorded by an ADR.

## 1. Constants

| Name | Value | Unit | Enforced by | Error when exceeded |
|---|---|---|---|---|
| `REPLICA_MAX` | 2^63 - 1 | replica value | `ReplicaId::new` | `ReplicaError::TooLarge` |
| `MAX_NAME_BYTES` | 128 | bytes, UTF-8 | every name constructor | `err:validate.invalid_name` (`too_long`) |
| `MAX_SEMANTIC_KEY_BYTES` | 64 | bytes | SYN's `SemanticKey` constructor (rulings-r1 R3.4; identity.md §3.2) | SYN's error (`TooLong`); DATA cites the value only |
| `MAX_TAG_BYTES` | 64 | bytes | `SemanticTag::new` | `SemanticTagError::TooLong` |
| `MAX_TAGS_PER_NODE` | 32 | tags | Semantic component | `err:component.limit_exceeded` |
| `MAX_SCHEMA_ID_BYTES` | 128 | bytes, `name@version` | `SchemaId::new` | `SchemaIdError::TooLong` |
| `MAX_EXTENSION_PAYLOAD_BYTES` | 1,048,576 | bytes (1 MiB) | extension ingestion and decoding | `err:component.limit_exceeded` |
| `MAX_EXTENSIONS_PER_NODE` | 16 | components | component ingestion | `err:component.limit_exceeded` |
| `MAX_NODES_PER_ASSET` | 65,536 | nodes | node creation, duplication, import | `err:node.limit_exceeded` |
| `MAX_CHILDREN_PER_NODE` | 4,096 | children | insert and reparent | `err:node.limit_exceeded` |
| `MAX_TREE_DEPTH` | 64 | edges from the root | reparent and create | `err:node.depth_exceeded` |
| `MAX_ASSETS_PER_DOCUMENT` | 4,096 | assets | asset create, duplicate, import | `err:asset.limit_exceeded` |
| `MAX_DOCUMENTS_PER_PROJECT` | 1,024 | documents | document creation | owned by PER; PER states the code |
| `MAX_PROJECTS_PER_STATE` | 64 | projects | project create and open | owned by PER; PER states the code |
| `MAX_DOC_DESCRIPTION_BYTES` | 4,096 | bytes | `DocumentMetadata::description` | `err:validate.invalid_name` (`field` = `description`, `reason` = `too_long`); rule INV-DATA-006 |
| `MIN_SCALE` | 1e-8 | dimensionless, `\|s_i\|` | transform validation (GEO's limit, ADR-0213) | `err:validate.invalid_transform` (`scale_too_small`) |
| `MAX_SCALE` | 1e8 | dimensionless, `\|s_i\|` | transform validation (GEO's limit, ADR-0213) | `err:validate.invalid_transform` (`scale_too_large`) |
| `MAX_TRANSLATION_M` | 1e6 | metres, `\|t_i\|` | transform validation (GEO's limit, ADR-0213) | `err:validate.invalid_transform` (`translation_too_large`) |
| `GEO_EPS_UNIT` | 1e-12 | dimensionless, `\| \|q\| - 1 \|` | transform validation; GEO defines the constant once (`geometry/tolerances.md`), and DATA has no name of its own for it (DEF-DATA-R7-871) | `err:validate.invalid_transform` (`rotation_not_unit`) |
| `MAX_FRAMES_PER_BINDING` | 4,096 | frames | REN's frame range of a render binding (`rendering/camera.md` §5) | INV-DATA-023 |
| `MAX_GEN_PATH_DEPTH` | 32 | keys | `DerivationKey::node_path` | owned by SYN; SYN states the code |
| `MAX_COMMAND_PAYLOAD_BYTES` | 4,194,304 | bytes (4 MiB), canonical JSON of one command | command ingestion | `err:app.invalid_payload` (ARCH) |
| `MAX_OBJECT_BYTES` | 67,108,864 | bytes (64 MiB), one encoded object | decoding | `err:validate.decode_failed` |
| `MAX_DECODE_DEPTH` | 128 | nested containers | canonical and JSON decoding | `err:validate.decode_failed` |

Limits whose error code is owned by another area (PER, SYN, ARCH) define only the value here; the owner
states the code in its own table.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.data_name_bytes_max` | `128` | bytes, UTF-8 (MAX_NAME_BYTES) | `INV-DATA-006` |
| `limit.data_tag_bytes_max` | `64` | bytes (MAX_TAG_BYTES) | `REQ-DATA-018` |
| `limit.data_tags_per_node_max` | `32` | tags (MAX_TAGS_PER_NODE) | `REQ-DATA-018` |
| `limit.data_extension_payload_max` | `1048576` | bytes, 1 MiB (MAX_EXTENSION_PAYLOAD_BYTES) | `REQ-DATA-019` |
| `limit.data_extensions_per_node_max` | `16` | components (MAX_EXTENSIONS_PER_NODE) | `REQ-DATA-019` |
| `limit.data_nodes_per_asset_max` | `65536` | nodes (MAX_NODES_PER_ASSET) | `REQ-DATA-030` |
| `limit.data_children_per_node_max` | `4096` | children (MAX_CHILDREN_PER_NODE) | `REQ-DATA-030` |
| `limit.data_tree_depth_max` | `64` | edges from the root (MAX_TREE_DEPTH) | `REQ-DATA-011` |
| `limit.data_assets_per_document_max` | `4096` | assets (MAX_ASSETS_PER_DOCUMENT) | `INV-DATA-031` |
| `limit.data_documents_per_project_max` | `1024` | documents (MAX_DOCUMENTS_PER_PROJECT) | `INV-DATA-031` |
| `limit.data_projects_per_state_max` | `64` | projects (MAX_PROJECTS_PER_STATE) | `INV-DATA-031` |
| `limit.data_scale_min` | `1e-8` | dimensionless, each scale factor in absolute value (MIN_SCALE) | `INV-DATA-008` |
| `limit.data_scale_max` | `1e8` | dimensionless, each scale factor in absolute value (MAX_SCALE) | `INV-DATA-008` |
| `limit.data_translation_max` | `1e6` | metres, each translation component in absolute value (MAX_TRANSLATION_M) | `INV-DATA-008` |

The atoms above are the numeric limits the decision tables of `commands-*.md` and `operations.md` use (WG-6699); each `MAX_*` name of section 1
that a table uses maps to the atom of the same meaning, with the same value. `MAX_DOCUMENTS_PER_PROJECT`, `MAX_PROJECTS_PER_STATE` and
`MAX_OBJECT_BYTES` are used by no decision table of these files and keep their names in section 1.

## 2. Structural constants (not configurable)

| Quantity | Value | Source |
|---|---|---|
| Component variants | 16 keys of the closed enum (the 15 variants of components.md §1 up to and including `Extension`, and `PhysicsDefaults`, which follows them), plus up to `MAX_EXTENSIONS_PER_NODE` extension keys | components.md §1 |
| Object kinds | 1 to 3 defined here; 4 reserved and never assigned (ADR-0211); 5 to 15 reserved for DATA; 16 to 22 registered by PER (22 is `CelBuffer`); 23 to 65535 for other owners | serialization.md §4, §4.1 |
| Derivation roots | <!--n:variants:DerivationRoot-->2 variants (`GeneratorInstance`, `ScatterRule`) | identity.md §3 (`DerivationRoot`, ADR-0214) |
| Transform variants | <!--n:variants:NodeTransform-->2 variants (`Trs`, `Affine`) | asset-node.md (`NodeTransform`, ADR-0215) |
| Schema major and minor | `u16` and `u16` | identity.md §5 |
| Id text length | 30 bytes | identity.md §2 |
| Authored counter range | counters `0 ..= 2^64 - 2` are allocatable; `2^64 - 1` is never allocated (`IdExhausted`) | identity.md §4.1 |
| Stored traversal bound | `world_transforms` visits at most `MAX_NODES_PER_ASSET` nodes, so its stack and output are bounded by that value | asset-node.md §4.1 |

## 3. Enforcement order

When a command or a decode exceeds several limits, the first failing check in this order determines the
error: payload size (ingestion), then identifiers and names, then the per-node limits (tags, children,
extensions, payload bytes), then the depth limit, then the per-asset and per-document limits, then the
per-project and per-state limits.

## Testing requirements

TEST-DATA-035 checks that every row of §1 is enforced at the boundary named in its "Enforced by" column
(`tests.md`).
