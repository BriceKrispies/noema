# Eidos generators, instances and versions

Owner: SYN. Specifies the project-level `Generator` (a versioned library definition), the document-level
`GeneratorInstance` (an authored use of a generator with parameter overrides and a seed), the version and migration rules,
parameter validation, the evaluation inputs of an instance, and the derived-store keys of its output. Data categories follow
contracts §3: the generator and instance are authored source data; their outputs are derived data.

## 1. Scope

- A **Generator** is a named, versioned Eidos definition in the project's shared library (`contracts.md` §3.1).
- A **GeneratorInstance** is an authored use of one generator version, stored in a document (`contracts.md` §3).
- Generated entities are never authored; they are derived (`contracts.md` §3, §6.3).

## 2. Generator and versions

```rust
/// A generator definition in the project library. Prefix gen_ (data-model/prefixes.md).
pub struct Generator {
    pub id: Id<Generator>,
    pub name: SmolStr,                        // unique in the library; 1..=64 bytes, [a-z0-9][a-z0-9._-]*
    pub versions: Vector<GeneratorVersion>,   // versions[k] has number k + 1; never empty
    pub next_node_index: u32,                 // allocation counter of graph edit keys (commands.md §3, cmd:generator.graph_edit)
    pub layout: OrdMap<GenNodeKey, (i32, i32)>, // presentation record: node positions in canvas units (rulings-r1 R4.6)
}

/// One immutable version. Versions are numbered 1, 2, ... without gaps.
pub struct GeneratorVersion {
    pub number: u32,
    pub source: SmolStr,                      // canonical text print(G) (syntax.md §8); lossless
    pub semantic_hash: ContentHash,           // graph-model.md §6
    pub graph_hash: ContentHash,              // graph-model.md §6
    pub params: Vector<ParamSpec>,            // declaration order
    pub outputs: Vector<OutputSpec>,          // declaration order
}

pub struct ParamSpec {
    pub name: SmolStr,
    pub ty: GenType,
    pub default: GenValue,
    pub range: Option<(GenValue, GenValue)>,
}

pub struct OutputSpec {
    pub name: SmolStr,
    pub ty: GenType,
}
```

2.0 **Presentation record.** `Generator::layout` holds node positions for the editor. It belongs to the generator record next to
the source it presents (rulings-r1 R4.6, ADR-0963). It is not part of any version, it is not hashed, and it never changes a
semantic or graph hash. Only `cmd:generator.graph_edit` (`commands.md` §3) changes it; undo restores it with the source.
`next_node_index` is the counter from which the editor allocates keys (`commands.md` §3).

2.1 **Source of truth.** The stored `source` is the canonical text of the graph. The graph is recovered by parsing it, and
parse of the canonical print is the identity on graphs (`syntax.md` §8.2). `semantic_hash`, `graph_hash`, `params` and `outputs`
are derived from the graph when the version is created and are stored for display and for keys. Each stored hash equals the
hash recomputed from the stored source; a mismatch is an invariant violation (INV-SYN-007).

2.2 **Creating a version.** The command `cmd:generator.replace_source` (`commands.md` §2) validates the new source (`graph-model.md` §8)
and computes its canonical text `print(G)`. If that text equals the latest version's `source`, nothing changes. Otherwise a new
version `latest + 1` is appended with the new source and hashes, including for a comment-only or formatting-only change. Such a
version has the same `semantic_hash` as its predecessor. Stored versions are never modified (ADR-0265). Instances keep their pinned
version number, so a comment edit is visible to an instance only when it is moved to the new version.

2.3 **Generator names.** A generator name is unique in the library. A rename is `err:generator.name_taken` on conflict.

2.4 **Parameter descriptors.** The descriptor of every declared parameter is what ANI's `GeneratorParameter` targets are checked
against (`animation/model.md`, descriptor rules of REQ-ANI-004). Its kind follows the declared type of the parameter:

### type:GenParamDescriptor

- **Owner:** SYN

The animation-facing descriptor of one generator parameter of one version.

```rust
pub struct GenParamDescriptor {
    pub kind: GenParamKind,
    pub range: Option<(f64, f64)>,            // the declared closed range, finite; None when the parameter has no range
}

pub enum GenParamKind { Scalar, Int, Bool, Str }
```

| Declared type (`ParamSpec.ty`) | `kind` | `range` |
|---|---|---|
| `Real`, `Scalar<d>` | `Scalar` (the value is `f64` in SI units of `d`) | the `ParamDecl` range, when declared |
| `Int` | `Int` | the `ParamDecl` range as `i64` values converted to `f64`, when declared |
| `Bool` | `Bool` | none |
| `Str` | `Str` | none; not animatable, so ANI refuses a target of this kind with `err:clip.target_invalid` |

Parameters of a version are the only generator descriptors. Vector, colour and frame kinds do not occur, because no generator
parameter has those types in version 1 (`language/types.md` §5.6).

2.5 **Source of truth for ids.** Generator and instance ids are the authored ids of contracts §6.2. Node keys inside a generator
are `GenNodeKey` values (`language/graph-model.md` §2).

## 3. Generator instances

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.generator_name_bytes_min` | `1` | bytes | `REQ-SYN-042` |
| `limit.generator_name_bytes_max` | `64` | bytes | `REQ-SYN-042` |
| `limit.instance_label_bytes_max` | `64` | bytes | `REQ-SYN-020` |

The first two rows are the length bound of `Generator::name` (section 2, the comment of the field), checked by `cmd:generator.create` and `cmd:generator.rename` (AC-SYN-042.3). The third is the bound of `GeneratorInstance::label` (section 3, the comment of the field), checked by `cmd:generator.instance_create`: a longer label is refused with `err:generator.limit_exceeded`.


### type:GeneratorInstance

- **Owner:** SYN

An authored use of a generator version in one document (prefix `gin_`, `data-model/prefixes.md`). Its overrides are the store
that EDIT's precedence reads as tier 1 (rulings-r1 R6.11, ADR-0501); pixel overrides are EDIT's override layers and are not stored
here. `Provenance::Override` is reserved and unused by this type (contracts §3). ANI addresses an instance by `Id<GeneratorInstance>`
in `ChannelTarget::GeneratorParameter`, and its parameters are described by `GenParamDescriptor` (§2.2).

```rust
/// An authored use of a generator version in one document. Prefix gin_.
pub struct GeneratorInstance {
    pub id: Id<GeneratorInstance>,
    pub generator: Id<Generator>,             // the library entry
    pub version: u32,                         // the pinned version number
    pub overrides: OrdMap<SmolStr, GenValue>, // authored parameter values; parameters not listed take the default
    pub seed: Seed,                           // ARCH type; the instance seed (contracts §12)
    pub label: SmolStr,                       // human label, 0..=64 bytes
}
```

3.1 **Overrides only.** An instance stores only the parameters the author set. A parameter that is not in `overrides` takes
the version's default. Changing a default in a later version therefore changes instances on that version only when they are
migrated (§4).

3.2 **Validation.** Setting an override validates the value against the version (the instance layer performs these checks, with
the errors of `errors.md` §3):

| Check | Error |
|---|---|
| The name is a parameter of the pinned version | `err:generator.unknown_name` |
| The value's type equals `ParamSpec.ty` exactly (widening of `types.md` §5.4 is applied to the literal when it is a `Const`) | `err:generator.type_mismatch` |
| The value is finite | `err:generator.non_finite` |
| The value lies in `range` when one is declared, both bounds inclusive | `err:generator.param_out_of_range` |
| A `Str` value is at most `max_string_bytes` | `err:generator.limit_exceeded` |

3.3 **Effective parameters.** `effective(instance, version) = { p -> instance.overrides[p] if present, else version.params[p].default }`
for every declared parameter `p`. The result is complete and is the `params` of the evaluation request (`evaluation.md` §1).

3.4 **Seeds.** The seed is an authored value. The command `cmd:generator.instance_set_seed` replaces it. A new seed is an input
change (`evaluation.md` §10.2) and does not change any derived id (`seeds-and-keys.md` §5).

## 4. Migration

4.1 **Blocks.** A version's migration blocks (`graph-model.md` §7) describe how instances on earlier versions move to it. A
block with `from_version = k` upgrades instances from version `k` to version `k + 1` in its source. Blocks are applied in
ascending `from_version` order.

4.2 **Upgrade.** `cmd:generator.instance_set_version` with target `t = v` (current pinned version `v`) is a no-op: the result is `()`, no state changes, no undo step is recorded and no job is emitted. With target `t > v` it applies, for each
`k` from `v` up to `t - 1` in ascending order, the migration block with `from_version = k` if it exists, then pins version `t`.
Versions `k` without a block are upgraded with no operations. A version whose `from_version` block is missing is still valid
upgrade path.

4.3 **Operations.** Applied to `overrides` of the instance, in source order:

| Op | Effect on overrides |
|---|---|
| `Rename { from, to }` | If `from` is present, move its value to `to` (replacing any existing `to`); if `from` is absent, nothing. |
| `Drop(p)` | Remove `p` from overrides if present. |
| `Default { param, value }` | Only when `param` is a new parameter (M3): if `param` is not in overrides, set `overrides[param] = value`. This preserves the behaviour the instance had before the parameter existed. |

4.4 **Result check.** After the operations, every override is validated against the target version (§3.2), in ascending order of
parameter name. The first failure is returned with the code of §3.2 unchanged (for example `err:generator.type_mismatch` or
`err:generator.param_out_of_range`), and the instance is unchanged. `err:generator.migration_invalid` is raised only for the static
rules M1 to M4 of a stored version (`language/graph-model.md` §8, G9), which a stored version cannot break, so a chain over stored
versions does not raise it.

4.5 **Downgrade.** A target `t < v` is `err:generator.version_downgrade`. Downgrade is never performed by migration; it is not
supported in version 1 because migrations are not reversible.

4.6 **Determinism.** Migration is a pure function of (instance, versions). Applying the same chain yields the same overrides.

## 5. Evaluation inputs of an instance

An instance is evaluated by building an `EvalRequest` (`evaluation.md` §1):

| Field | Value |
|---|---|
| `graph` | the parse of `version.source` for the pinned version |
| `semantic_hash` | `version.semantic_hash` |
| `params` | `effective(instance, version)` |
| `seed` | `instance.seed` |
| `art` | the document's effective art direction (`contracts.md` §3.1: document override or project art direction) |
| `limits` | the caller's `ResourceLimits`, default `ResourceLimits::DEFAULT` |
| `cache` | the snapshot of the derived store's node cache: one cache of `NodeKey` to `CacheEntry` shared by every version and instance of the project. It is not partitioned by `semantic_hash`, because node keys are structural (`semantics/evaluation.md` §4.2, ADR-0263); a stale entry cannot be hit, because a key identifies the node's whole input |

The run's **run key** identifies the whole output:

```
RunKey = ContentHash(blake3::derive_key("eidovra.gen.run.v1",
            canonical_encoding((semantic_hash, params, seed, art_hash, limits))))
```

`art_hash` is `Option<ContentHash>` under the one rule of `EvalEnvironment.art_hash` in `synthesis/procedural/model.md` (the art direction's hash exactly when a rasterize or palette node is demanded, otherwise `None`); it is
encoded with the canonical encoding of an option (`data-model/serialization.md`), so `None` and any hash are distinct.
`params` is encoded as the ordered map of `(name, value)` pairs. The instance id is not part of the run key, so two instances with
identical inputs share their output, and equal run keys give equal `Skeleton` values: the bone ids of evaluation are independent of the instance, and the instance-bound ids are created after the run (`semantics/seeds-and-keys.md` §5.2). `semantic_hash` enters the run key and the identity of the stored output of a version; it never enters a node key, and the node cache is not partitioned by it.

5.1 **Output.** A successful run produces

```rust
pub struct GenerationOutput {
    pub outputs: OrdMap<SmolStr, GenValue>,   // by output name
    pub artifacts: Option<GrmArtifacts>,      // native libraries only (libraries-and-mounts.md §3, N3); GRM owns the type; None for Eidos
    pub output_hash: ContentHash,             // ContentHash of the canonical encoding of outputs and artifacts
    pub fuel_used: u64,
}
```

stored in the derived store under `RunKey` (`contracts.md` §14: job outputs land in `DerivedStore` through `Command::EffectResult`).

5.2 **Status.** The status of an instance is computed, not stored:

Precedence is the order of this table; the first condition that holds gives the status.

| Status | Condition |
|---|---|
| `Current` | the derived store holds a `GenerationOutput` under the instance's current `RunKey` |
| `Pending` | a `GeneratorEval` job for the current `RunKey` is queued or running |
| `Failed` | the last completed job for the current `RunKey` failed with a `GenError`, and no job for it is pending. The record is held in session state, not in the derived store (ADR-0264) |
| `Stale` | the derived store holds output under an earlier `RunKey` and no job is pending |
| `NotRun` | no output exists for any `RunKey` of the instance |

A `Failed` record is cleared by a successful run for the same `RunKey` or when the instance's inputs change to another `RunKey`.
A cancelled job leaves no record and no status change (ADR-0264).

5.3 **Regeneration.** A command that changes an instance's inputs (`params`, `seed`, `version`) or the document's art direction
emits an `Effect::Job` for `JobKind::GeneratorEval` with the new request. The derived store keeps earlier outputs (they are keyed
by their own run keys and remain valid for undo, `contracts.md` §3). Cancellation of a superseded job is requested by the
command, and a result for a cancelled job is ignored (`contracts.md` §14).

## 6. Deletion

6.1 A generator version may not be deleted. A generator with at least one instance on any version may not be deleted
(`err:generator.in_use`, details `count`). A generator without instances may be deleted with all its versions.

6.2 Deleting an instance removes it from its document. Its derived outputs are not deleted; they are content-addressed and
may be reused by another instance with the same run key, so they are reclaimed by the derived store's policy (`performance/`).

## 7. Document placement

A document's `generators` field (`contracts.md` §3.1) is `OrdMap<Id<GeneratorInstance>, GeneratorInstance>`. The project's
library holds `Generator` values. An instance refers to a library entry by id; the library entry and the instance are both
project data. Generated nodes of an asset are keyed by the instance id in their `DerivationKey` (`seeds-and-keys.md` §5).

## 8. Requirements and invariants

REQ-SYN-020 and REQ-SYN-021 in `requirements-runtime.md`. INV-SYN-007 in `invariants.md`.

## 9. Example values

Complete values of the two records for the tapered limb of `language/syntax.md` §9, with one override. `domain/examples.md` §3 needs
a complete `Generator` value for its `gen_OAK` reference; this section is that value under the id `gen_…N`, the id that `domain/examples.md` §0.1 allots to it (DEF-SYN-R2-130, DEF-DOM-R3-160, DEF-SYN-R4-332). The source below
is the text of `syntax.md` §9, unchanged.
The ids are authored (replica `1`) and written in the text form of `data-model/identity.md`. The `Generator` has counter 21 in the project of
`domain/examples.md` (`gen_…N`), because counters are global to a project (`identity.md` §4.1) and counter 13 is another entity there. The
hash fields are `ContentHash` values, BLAKE3 outputs that are recorded in the conformance vector store as V-LIMB-SEM and V-LIMB-GRAPH
(`verification/`, TEST-SYN-095, DEF-VER-R3-160); in the JSON of §9.1 each is written as its named vector in angle brackets, `<V-LIMB-SEM>` and `<V-LIMB-GRAPH>` (rulings-r1 R13.1). The vectors are the file `vectors/limb-hashes.tsv`, written by the command `conformance vectors limb-hashes` (`verification/test-data.md` §1), and a decoder in a test substitutes the 64-character lowercase hexadecimal form (`data-model/serialization.md` §6) from that file; the angle-bracket name is therefore the complete value of the example. Every argument of the source below exists in the catalog with its bounds (`ellipsoid` takes `radii` and `chord_error`, `nodes/shape-and-topology.md` §2), so the source is valid under rule G3 and every parameter is read by an operation (DEF-SYN-R7-143). The two vectors are computed from exactly this text; they are not computable by this specification alone, because they need BLAKE3 over the canonical encoding (DEF-VER-R7-720). Under rulings-r1 R13.1 the angle-bracket vector names are the complete value of the example: the input is defined exactly (this source, the canonical print and the contexts of `verification/test-data.md` §1), and the file is generated and frozen at the gate of WP-11 (`implementation/work-packages.md`), whose gate fails while the file is absent.

```text
eidos 1;
/// A tapered limb built from one ellipsoid.
generator "limb.tapered" {
    param limb_length: Length = 0.45m in [0.2m, 0.8m];
    param taper_ratio: Real = 0.6 in [0.3, 1.0];
    param chord_error: Length = 0.0005m in [0.0001m, 0.01m];

    // Radius at the root.
    let r0: Length = 0.09m;
    let radii = vec3(x: r0, y: r0, z: limb_length);
    let shaft = ellipsoid(radii: radii, chord_error: chord_error);
    let profile = taper(mesh: shaft, axis: "z", start: 0.0m, end: limb_length,
                        scale_start: 1.0, scale_end: taper_ratio);
    let limb = part(key: "limb", body: profile);

    output parts: Parts = compose(items: [limb]);
}
```

```rust
// Generator, as stored by cmd:generator.create (version 1, next_node_index 0, no layout entries yet).
Generator {
    id: Id::<Generator>("gen_0000000000000G00000000000N"),
    name: "limb.tapered",
    versions: vector![GeneratorVersion {
        number: 1,
        source: <the text above in the canonical print of syntax.md §8; the JSON string of §9.1>,
        semantic_hash: <V-LIMB-SEM>,
        graph_hash: <V-LIMB-GRAPH>,
        params: vector![
            ParamSpec { name: "limb_length", ty: GenType::Scalar(Dim::LENGTH),
                        default: GenValue::Scalar { value: 0.45, dim: Dim::LENGTH, unit: Some(UnitLiteral { unit: UnitSuffix::M, magnitude: 0.45 }) },
                        range: Some((GenValue::Scalar { value: 0.2, dim: Dim::LENGTH, unit: Some(UnitLiteral { unit: UnitSuffix::M, magnitude: 0.2 }) },
                                     GenValue::Scalar { value: 0.8, dim: Dim::LENGTH, unit: Some(UnitLiteral { unit: UnitSuffix::M, magnitude: 0.8 }) })) },
            ParamSpec { name: "taper_ratio", ty: GenType::Scalar(Dim::DIMENSIONLESS),
                        default: GenValue::Scalar { value: 0.6, dim: Dim::DIMENSIONLESS, unit: None },
                        range: Some((GenValue::Scalar { value: 0.3, dim: Dim::DIMENSIONLESS, unit: None },
                                     GenValue::Scalar { value: 1.0, dim: Dim::DIMENSIONLESS, unit: None })) },
            ParamSpec { name: "chord_error", ty: GenType::Scalar(Dim::LENGTH),
                        default: GenValue::Scalar { value: 0.0005, dim: Dim::LENGTH, unit: Some(UnitLiteral { unit: UnitSuffix::M, magnitude: 0.0005 }) },
                        range: Some((GenValue::Scalar { value: 0.0001, dim: Dim::LENGTH, unit: Some(UnitLiteral { unit: UnitSuffix::M, magnitude: 0.0001 }) },
                                     GenValue::Scalar { value: 0.01, dim: Dim::LENGTH, unit: Some(UnitLiteral { unit: UnitSuffix::M, magnitude: 0.01 }) })) },
        ],
        outputs: vector![OutputSpec { name: "parts", ty: GenType::Parts }],
    }],
    next_node_index: 0,
    layout: OrdMap::new(),
}

// GeneratorInstance, as stored in the document by cmd:generator.instance_create, then cmd:generator.instance_set_params.
GeneratorInstance {
    id: Id::<GeneratorInstance>("gin_0000000000000G00000000000G"),
    generator: Id::<Generator>("gen_0000000000000G00000000000N"),
    version: 1,
    overrides: ordmap! {
        "taper_ratio".into() => GenValue::Scalar { value: 0.5, dim: Dim::DIMENSIONLESS, unit: None },
    },
    seed: Seed(4242),
    label: "Limb, slim".into(),
}
```

The effective parameters (§3.3) of this instance are `limb_length` 0.45 m (default), `taper_ratio` 0.5 (override) and `chord_error` 0.0005 m
(default). Its status before any run is `NotRun` (§5.2). The layout of the generator record is empty because no graph edit has
moved a node.

### 9.1 JSON form

The `Generator` and the `GeneratorInstance` above in the JSON form of `data-model/serialization.md` §6: object fields in `snake_case`, a
unit variant as a string, a variant with a payload as a one-key object, `Dim` as `{ "exp": [...] }` in the index order of `language/types.md`
§2 (length, angle, time, pixel, mass), a tuple as an array, `OrdMap` as an array of `{ key, value }`, and `Seed(4242)` as the number 4242. The
`source` string is the canonical text of §9 with `
` for each line end. The generator:

```json
{
  "id": "gen_0000000000000G00000000000N",
  "name": "limb.tapered",
  "versions": [
    {
      "number": 1,
      "source": "eidos 1;\n/// A tapered limb built from one ellipsoid.\ngenerator \"limb.tapered\" {\n    param limb_length: Length = 0.45m in [0.2m, 0.8m];\n    param taper_ratio: Real = 0.6 in [0.3, 1.0];\n    param chord_error: Length = 0.0005m in [0.0001m, 0.01m];\n\n    // Radius at the root.\n    let r0: Length = 0.09m;\n    let radii = vec3(x: r0, y: r0, z: limb_length);\n    let shaft = ellipsoid(radii: radii, chord_error: chord_error);\n    let profile = taper(mesh: shaft, axis: \"z\", start: 0.0m, end: limb_length,\n                        scale_start: 1.0, scale_end: taper_ratio);\n    let limb = part(key: \"limb\", body: profile);\n\n    output parts: Parts = compose(items: [limb]);\n}\n",
      "semantic_hash": "<V-LIMB-SEM>",
      "graph_hash": "<V-LIMB-GRAPH>",
      "params": [
        {
          "name": "limb_length",
          "ty": {
            "scalar": {
              "exp": [
                1,
                0,
                0,
                0,
                0
              ]
            }
          },
          "default": {
            "scalar": {
              "value": 0.45,
              "dim": {
                "exp": [
                  1,
                  0,
                  0,
                  0,
                  0
                ]
              },
              "unit": {
                "unit": "m",
                "magnitude": 0.45
              }
            }
          },
          "range": [
            {
              "scalar": {
                "value": 0.2,
                "dim": {
                  "exp": [
                    1,
                    0,
                    0,
                    0,
                    0
                  ]
                },
                "unit": {
                  "unit": "m",
                  "magnitude": 0.2
                }
              }
            },
            {
              "scalar": {
                "value": 0.8,
                "dim": {
                  "exp": [
                    1,
                    0,
                    0,
                    0,
                    0
                  ]
                },
                "unit": {
                  "unit": "m",
                  "magnitude": 0.8
                }
              }
            }
          ]
        },
        {
          "name": "taper_ratio",
          "ty": {
            "scalar": {
              "exp": [
                0,
                0,
                0,
                0,
                0
              ]
            }
          },
          "default": {
            "scalar": {
              "value": 0.6,
              "dim": {
                "exp": [
                  0,
                  0,
                  0,
                  0,
                  0
                ]
              },
              "unit": null
            }
          },
          "range": [
            {
              "scalar": {
                "value": 0.3,
                "dim": {
                  "exp": [
                    0,
                    0,
                    0,
                    0,
                    0
                  ]
                },
                "unit": null
              }
            },
            {
              "scalar": {
                "value": 1.0,
                "dim": {
                  "exp": [
                    0,
                    0,
                    0,
                    0,
                    0
                  ]
                },
                "unit": null
              }
            }
          ]
        },
        {
          "name": "chord_error",
          "ty": {
            "scalar": {
              "exp": [
                1,
                0,
                0,
                0,
                0
              ]
            }
          },
          "default": {
            "scalar": {
              "value": 0.0005,
              "dim": {
                "exp": [
                  1,
                  0,
                  0,
                  0,
                  0
                ]
              },
              "unit": {
                "unit": "m",
                "magnitude": 0.0005
              }
            }
          },
          "range": [
            {
              "scalar": {
                "value": 0.0001,
                "dim": {
                  "exp": [
                    1,
                    0,
                    0,
                    0,
                    0
                  ]
                },
                "unit": {
                  "unit": "m",
                  "magnitude": 0.0001
                }
              }
            },
            {
              "scalar": {
                "value": 0.01,
                "dim": {
                  "exp": [
                    1,
                    0,
                    0,
                    0,
                    0
                  ]
                },
                "unit": {
                  "unit": "m",
                  "magnitude": 0.01
                }
              }
            }
          ]
        }
      ],
      "outputs": [
        {
          "name": "parts",
          "ty": "parts"
        }
      ]
    }
  ],
  "next_node_index": 0,
  "layout": []
}
```

The instance:

```json
{
  "id": "gin_0000000000000G00000000000G",
  "generator": "gen_0000000000000G00000000000N",
  "version": 1,
  "overrides": [
    {
      "key": "taper_ratio",
      "value": {
        "scalar": {
          "value": 0.5,
          "dim": {
            "exp": [
              0,
              0,
              0,
              0,
              0
            ]
          },
          "unit": null
        }
      }
    }
  ],
  "seed": 4242,
  "label": "Limb, slim"
}
```
