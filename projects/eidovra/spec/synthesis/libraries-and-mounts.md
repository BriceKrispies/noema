# Native libraries, artifacts and instance mounts

Owner: SYN. Defines three things that the project library and the asset tree need and that `commands.md` refers to:
how the native grammar libraries (one per `GrmKind` variant, `synthesis/grammars/common.md` §1) appear in the project
library and how they are addressed (DEF-SYN-R3-830); the query that reads their artifact record (DEF-SCN-R3-878); and the
command that writes an `Asset::generator_mounts` entry (DEF-SYN-R3-815). Requirements REQ-SYN-037 to REQ-SYN-039 are defined
in §6. The command and query namespaces are SYN's (`architecture/contracts.md` §9.1).

## 1. Generator origin

```rust
/// Where a library generator comes from. Native libraries are built into the application; they are never authored
/// by a command and never stored in a project's own objects.
pub enum GeneratorOrigin {
    Eidos,                                            // authored by cmd:generator.create; versions hold Eidos source
    Native { kind: GrmKind, grammar_version: u32 },   // one per GrmKind variant (§2); GrmKind and the version: GRM
}
```

`GeneratorSummary` (`commands.md` §1) carries `origin: GeneratorOrigin`. `Generator` values of the Eidos origin are
unchanged (`instances-and-versioning.md` §2). For a native library, `Generator::versions` holds one `GeneratorVersion`
with `number = 1`, `source` the empty string, `params` and `outputs` taken from the library descriptor, and
`semantic_hash` and `graph_hash` the `ContentHash` of the descriptor's canonical encoding (`data-model/serialization.md`).
Its `layout` is empty and its `next_node_index` is 0.

## 2. Native library ids and names

The native libraries are the <!--n:variants:GrmKind-->14 variants of `GrmKind` (`synthesis/grammars/common.md` §1), in their declaration
order. The variant at 1-based position `k` has the generator id whose authored id has replica `0` and counter `k`. The
128-bit value of that id is therefore `k`, with origin bit 0, and its text form is `gen_` followed by the 26 Crockford
base32 characters of the value (contracts §6.1). The rule has these consequences:

- No allocation: the id is a constant of the build. The same library has the same id in every project, and no project
  state (`id_counters`) changes when a library is used.
- No collision: a `ReplicaId` is never `0` (`data-model/identity.md` §1.1, values `1 ..= 2^63-1`), so no id allocated to
  a project writer equals a native id. The registry constructs native ids directly; `DATA` must permit that constructor
  (DEF-DATA-R4-345).

| Position `k` | `GrmKind` variant | Native library id |
|---|---|---|
| 1 | `Fauna` | `gen_00000000000000000000000001` |
| 2 | `Tree` | `gen_00000000000000000000000002` |
| 3 | `Bush` | `gen_00000000000000000000000003` |
| 4 | `Grass` | `gen_00000000000000000000000004` |
| 5 | `Flower` | `gen_00000000000000000000000005` |
| 6 | `RootSystem` | `gen_00000000000000000000000006` |
| 7 | `Vine` | `gen_00000000000000000000000007` |
| 8 | `Rock` | `gen_00000000000000000000000008` |
| 9 | `TerrainFormation` | `gen_00000000000000000000000009` |
| 10 | `WaterBody` | `gen_0000000000000000000000000A` |
| 11 | `Building` | `gen_0000000000000000000000000B` |
| 12 | `Prop` | `gen_0000000000000000000000000C` |
| 13 | `FxParticle` | `gen_0000000000000000000000000D` |
| 14 | `FxAtmosphere` | `gen_0000000000000000000000000E` |

The library name is the name that the grammar descriptor of that kind declares (GRM, DEF-GRM-R4-345). It matches
`[a-z0-9][a-z0-9._-]*`, 1 to 64 bytes (`instances-and-versioning.md` §2), and it is unique in the library. A native name is
taken: `cmd:generator.create` refuses it with `err:generator.name_taken`.

## 3. Native libraries in the project library

Rules N1 to N5. They apply to every native id of §2 in every project.

- N1. `qry:generator.list` returns the whole list in ascending id order, so the fourteen native libraries come first (their
  replica is 0, so their ids sort before every authored id), each with `origin` `Native`, `latest_version` `grammar_version`
  and its instance count (`commands.md`, decision table of `qry:generator.list`, row 2: `array.sort_by_id`).
- N2. `cmd:generator.instance_create` accepts a native id as `generator`. `version` is `None` or `1`; any other value is
  `err:generator.unknown_version`. The overrides are checked against the descriptor's `ParamSpec` values exactly as for an
  Eidos generator (`instances-and-versioning.md` §3.2). The ids are read from `qry:generator.list` (N1) and passed as
  `generator` to `instance_create`. `qry:generator.get` reads the descriptor-derived version 1 of a native id.
- N3. `Evaluate` of an instance of a native library runs one `GeneratorEval` job (ADR-0292). Its `library_budgets` follow
  `semantics/limits-and-fuel.md` §2.1. The job result is a `GenerationOutput` whose `artifacts` field holds the library's
  record (§4), and whose `outputs` hold the descriptor's output values. The output `parts` of the fauna library is produced from
  `CreatureArtifacts.parts` by rule PM-MAP of `synthesis/grammars/common.md` §6.1, and the output `parts` of each of the thirteen flora
  and environment libraries is produced from `GrmOutput.parts` by rule PF-MAP of `synthesis/grammars/flora-env/18-part-bodies.md` §1,
  one `GenPart` per part, in order. The resulting bodies are `PartBody::Shape` or `PartBody::Mesh` only (PF-MAP maps Polyline, Point,
  Particle and Box to `Shape`, and Ring3 and Heightfield to `Mesh`), so `export/generated-sources.md` §2 accepts them and raises
  no `err:export.generated_unsupported` for a native library output.
- N4. A command that changes an Eidos generator refuses a native id with `err:generator.native_readonly`:
  `cmd:generator.rename`, `cmd:generator.delete`, `cmd:generator.replace_source` and `cmd:generator.graph_edit`. The
  refusal is checked before any other check of the command, and the state is unchanged.
- N5. Native libraries have no undo entry of their own; they are not in any document's history, because they are not
  changed by any command.

## 4. Artifacts query

### qry:generator.artifacts — Read the artifact record of a native instance

- **Satisfies:** REQ-SYN-039, REQ-SYN-033
- **Gating:** REQ-SCN-101, REQ-SCN-109, REQ-SYN-033, REQ-SYN-039, REQ-SYN-042
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, instance: Id<GeneratorInstance> }`.
- **Result:** `GrmArtifacts`, the record of the library's output for the instance's current run key, or of the latest run when
  the status is `Stale`, or `Pending` with an earlier output (the same choice as `qry:generator.output`, `commands.md` §4). `GrmArtifacts` is owned by GRM
  (`synthesis/grammars/common.md`, DEF-GRM-R4-345); SYN stores it and returns it unchanged.
- **Errors:** `err:document.not_found`, `err:generator.instance_not_found`; `err:generator.output_not_available` (details `key` = `artifacts`, `status`)
  when the status is `NotRun` or `Failed`, or `Pending` with no earlier output; `err:generator.unknown_output` (details `key` = `artifacts`) when the instance
  belongs to an Eidos generator, which has no artifact record.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-039` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `REQ-SYN-039` |
| 3 | `syn.is_eidos_instance(State, Document, Instance)` | `err:generator.unknown_output` | `AC-SYN-039.1`, `REQ-SYN-039` |
| 4 | `syn.artifacts_readable(State, Document, Instance) == None()` | `err:generator.output_not_available` | `AC-SYN-039.1`, `REQ-SYN-039` |
| 5 | `true` | `ok(syn.artifacts_value(State, Document, Instance))` | `REQ-SYN-039`, `REQ-SYN-033` |

```noema syn.generator_artifacts
def syn.artifacts_readable :: app_state -> id(document) -> id(instance) -> option(grm_artifacts).
def syn.is_eidos_instance :: app_state -> id(document) -> id(instance) -> bool.
def syn.artifacts_value :: app_state -> id(document) -> id(instance) -> grm_artifacts.
```

`syn.artifacts_readable` follows the status rule of `qry:generator.output` (`Current`: the record of the current run key; `Stale` and `Pending` with an earlier output: the latest run; otherwise `None()`). The rows follow the `Errors` field; for an Eidos instance the first row decides, so an Eidos instance gives `err:generator.unknown_output` whatever its run status (row 2 is tested before row 3).

The segment list, the bone list, the IK chain list, the contact point list and the diagnostic list that a creature
inspector shows are fields of `GrmArtifacts` (fauna 09 §4). A consumer reads them from this one query; the query names no
other source for them.

## 5. Instance mount

### cmd:generator.instance_mount — Mount an instance at a stored node of an asset

- **Satisfies:** REQ-SYN-037, REQ-SYN-020
- **Gating:** REQ-SCN-109, REQ-SCN-501, REQ-SYN-020, REQ-SYN-037
- **Effects:** none
- **Limits:** none
- **Generator:** gen.InstanceMount
- **Payload:** `InstanceMount { document: Id<Document>, instance: Id<GeneratorInstance>, asset: Id<Asset>, node: Id<Node> }`. The command writes the entry `instance → node` of
  `Asset::generator_mounts` for `asset` (`data-model/asset-node.md` §2, rows R25 and R26 of `data-model/references.md`).
  `node` must be a stored node of `asset`.
- **Result:** `()`.
- **Errors:** checked in this order, the first failing check is returned and nothing changes:
  `err:document.not_found` (the document is not in the project); `err:generator.instance_not_found` (no instance of `document` has the id); `err:asset.not_found` (DATA); `err:node.not_found`
  (DATA; `node` is not in the stored tree of `asset`); `err:generator.mount_point_invalid` (details `node`, `provenance`) when
  the node's provenance is `Generated` or `Override`, which exist only in the effective tree; `err:generator.already_mounted`
  (details `instance`, `asset`) when `instance` is already a key of `generator_mounts` in any asset of `document`
  (INV-DATA-032). The code `in_use` of the `node` namespace is not raised, because a mount removes no node.
- **Undo:** Removes the entry, restoring the asset's previous `generator_mounts`, as one history step.
- **Surfaces:** MCP `generator_instance_mount`; CLI `eidovra generator instance-mount --document <id> --instance <id> --asset <id> --node <id>`;
  UI: the scene and asset panels, owned by UI.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-SYN-037` |
| 2 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `AC-SYN-037.1`, `REQ-SYN-037` |
| 3 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `AC-SYN-037.1`, `REQ-SYN-037` |
| 4 | `\+ asset.has_stored_node(State, Asset, Node)` | `err:node.not_found` | `AC-SYN-037.1`, `REQ-SYN-037` |
| 5 | `asset.node_provenance(State, Asset, Node) == provenance.generated or asset.node_provenance(State, Asset, Node) == provenance.override` | `err:generator.mount_point_invalid` | `AC-SYN-037.1`, `REQ-SYN-037` |
| 6 | `document.mounts_instance(State, Document, Instance)` | `err:generator.already_mounted` | `AC-SYN-037.1`, `REQ-SYN-037` |
| 7 | `true` | `ok(asset.with_mount(State, Document, Asset, Instance, Node), Unit(), [])` | `REQ-SYN-037`, `AC-SYN-037.2` |

```noema syn.instance_mount
def asset.with_mount :: app_state -> id(document) -> id(asset) -> id(instance) -> id(node) -> app_state.
def document.mounts_instance :: app_state -> id(document) -> id(instance) -> bool.
```

The rows are the five checks of the `Errors` field in the order the field states (first failing check is returned, nothing changes). `err:node.in_use` is not raised. Row 4 holds for the provenances `Generated` and `Override`, which exist only in the effective tree; a node of provenance `Authored` or `Baked` is a valid mount point (AC-SYN-037.1). The `Effects` field is `eff:Store` alone: the mount starts no job, and its history entry is the `Store` effect of the command, which `Undo` reverts.

Algorithm: (1) instance check; (2) asset check; (3) node check; (4) provenance check; (5) search the `generator_mounts` of
every asset of `document` for the instance; (6) insert the entry in `asset.generator_mounts`. Steps 1 to 5 are reads, so a
refusal leaves the state unchanged.

```noema gen.InstanceMount
def gen.InstanceMount :: u64 -> u64 -> instance_mount_payload.
gen.InstanceMount(Seed, Case) :=
    InstanceMount(Id(0, rand.range(seed.derive(Seed, "document"), Case, 0, 3)),
                  Id(0, rand.range(seed.derive(Seed, "instance"), Case, 0, 7)),
                  Id(0, rand.range(seed.derive(Seed, "asset"), Case, 0, 3)),
                  Id(0, rand.range(seed.derive(Seed, "node"), Case, 0, 15))).
```

`gen.InstanceMount` draws the four ids of AC-SYN-037.1 from small pools, so that a request is valid, names a missing entity, a generated node or an instance that is already mounted with each of those happening in a share of the cases; the random documents of the criterion are an input of the test, not a payload.

## 6. Requirements

### REQ-SYN-037 — Instance mounts are written by one command and keep INV-DATA-032

- **Statement:** A generator instance is mounted at a stored node of an asset only by `cmd:generator.instance_mount`, which
  refuses a second mount of the instance anywhere in its document, and the stored state after the command satisfies
  INV-DATA-032 (`libraries-and-mounts.md` §5; `data-model/validation.md`).
- **Priority:** must

#### AC-SYN-037.1 — A mount is accepted only when it is valid

- **Criterion:** For 10,000 random documents and random mount requests, a request that names a valid instance, a stored
  node of the asset with provenance `Authored` or `Baked`, and an instance that no asset of the document mounts, succeeds, and
  leaves exactly one entry `instance → node`; every other request returns the first error of §5 in its order, with the state
  unchanged, and `validate.document` reports no INV-DATA-032 issue after any sequence of requests; in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, syn.mount_request_case,
        all(R, command_result,
            holds(cmd:generator.instance_mount(state(Q), document(Q), instance(Q), asset(Q), node(Q)) == R)
            => holds(( (\+ map.has(documents(session(state(Q))), document(Q))) -> R == Err("document.not_found") and arch.state_after(state(Q), R) == state(Q)
                     ; (\+ map.has(syn.instances(state(Q), document(Q)), instance(Q))) -> R == Err("generator.instance_not_found") and arch.state_after(state(Q), R) == state(Q)
                     ; (\+ asset.exists(state(Q), document(Q), asset(Q))) -> R == Err("asset.not_found") and arch.state_after(state(Q), R) == state(Q)
                     ; (\+ asset.has_stored_node(state(Q), asset(Q), node(Q))) -> R == Err("node.not_found") and arch.state_after(state(Q), R) == state(Q)
                     ; asset.node_provenance(state(Q), asset(Q), node(Q)) == provenance.generated or asset.node_provenance(state(Q), asset(Q), node(Q)) == provenance.override -> R == Err("generator.mount_point_invalid") and arch.state_after(state(Q), R) == state(Q)
                     ; document.mounts_instance(state(Q), document(Q), instance(Q)) -> R == Err("generator.already_mounted") and arch.state_after(state(Q), R) == state(Q)
                     ; R == Ok(arch.state_after(state(Q), R), Unit(), []) and syn.mount_entries(arch.state_after(state(Q), R), document(Q), instance(Q)) == [(asset(Q), node(Q))] ))))
    & all(S, syn.mount_sequence_case,
        all(I, u64,
            holds(I < array.len(states(S)))
            => holds((\+ array.contains(array.map(rule, issues(validation.document_report(array.at(states(S), I), project(S), document(S)))), "INV-DATA-032"))))).
evidence := [sampled(gen.MountRequestCase, 10000), sampled(gen.MountSequenceCase, 10000)].
```

#### AC-SYN-037.2 — Undo restores the mount state exactly

- **Criterion:** For 10,000 random mount commands followed by their undo, the asset's canonical encoding after the undo equals
  its encoding before the command, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.mount_command_case,
        holds(canon.encode(asset_after_undo(C)) == canon.encode(asset_before(C)))).
evidence := sampled(gen.MountCommandCase, 10000).
```

### REQ-SYN-038 — Native libraries have fixed ids and are read-only

- **Statement:** The project library holds exactly the fourteen native libraries of §2, under the ids of §2, and no command
  changes them (§3 rules N1 to N5).
- **Priority:** must

#### AC-SYN-038.1 — The native ids and their listing are fixed

- **Criterion:** For each of the fourteen `GrmKind` variants, the id of §2 is the id of its library, and `qry:generator.list`
  returns the whole list in ascending id order, with the fourteen native libraries first and with origin `Native`, in 100% of cases over 100 projects.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, syn.project_case,
        all(L, array(generator_summary),
            holds(qry:generator.list(state(P), project(P)) == Ok(L))
            => (holds(array.sort_by_id(L) == L)
                & holds(array.len(L) >= 14)
                & all(I, u64,
                    holds(I < 14)
                    => holds(id(array.at(L, I)) == Id(0, I + 1)
                             and case(origin(array.at(L, I)),
                                  [ Native(K, _) => K == array.at([Fauna(), Tree(), Bush(), Grass(), Flower(), RootSystem(), Vine(), Rock(), TerrainFormation(), WaterBody(), Building(), Prop(), FxParticle(), FxAtmosphere()], I),
                                    _ => false ])))))).
evidence := sampled(gen.ProjectCase, 100).
```

#### AC-SYN-038.2 — Native libraries refuse every change of an Eidos generator

- **Criterion:** For every native id and each of `cmd:generator.rename`, `cmd:generator.delete`,
  `cmd:generator.replace_source` and `cmd:generator.graph_edit`, the command returns `err:generator.native_readonly`; a
  `cmd:generator.create` with a native name returns `err:generator.name_taken`; and the state is unchanged, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, syn.native_change_case,
        holds(syn.change_result(C) == Err("generator.native_readonly") and arch.state_after(state(C), syn.change_result(C)) == state(C)))
    & all(C, syn.native_create_case,
        holds(cmd:generator.create(state(C), project(C), syn.native_library_name(kind(C)), source(C)) == Err("generator.name_taken")
              and arch.state_after(state(C), cmd:generator.create(state(C), project(C), syn.native_library_name(kind(C)), source(C))) == state(C))).
evidence := [exhaustive, exhaustive].
```

#### AC-SYN-038.3 — Native libraries instantiate at version 1 only

- **Criterion:** `cmd:generator.instance_create` with a native id and version `None` or `1` succeeds, and with version `2`
  returns `err:generator.unknown_version`, in 100% of cases over the fourteen ids.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, syn.native_instance_create_case,
        holds(result.is_ok(cmd:generator.instance_create(state(C), document(C), syn.native_library_id(kind(C)), None(), overrides(C), seed(C), label(C)))
              and result.is_ok(cmd:generator.instance_create(state(C), document(C), syn.native_library_id(kind(C)), Some(1), overrides(C), seed(C), label(C)))
              and cmd:generator.instance_create(state(C), document(C), syn.native_library_id(kind(C)), Some(2), overrides(C), seed(C), label(C)) == Err("generator.unknown_version"))).
evidence := exhaustive.
```

### REQ-SYN-039 — The artifact query reads the native record of a run

- **Statement:** `qry:generator.artifacts` returns the `GrmArtifacts` record of the instance's run, and returns the errors of §4
  for every status and for Eidos instances (`libraries-and-mounts.md` §4).
- **Priority:** must

#### AC-SYN-039.1 — The record and the errors of the artifact query

- **Criterion:** For each native library and each status of an instance, `qry:generator.artifacts` returns a record equal to
  the record of the run's `GenerationOutput` when the status is `Current`, `Stale` or `Pending` with an earlier output, returns `err:generator.output_not_available`
  when the status is `NotRun`, `Failed` or `Pending` with no earlier output, and returns `err:generator.unknown_output` for an Eidos instance; in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_grm_kind(14), fixture("current_instance", Current()), fixture("stale_instance", Stale()), fixture("pending_instance_with_earlier_output", Pending(), earlier_output()), fixture("not_run_instance", NotRun()), fixture("failed_instance", Failed()), fixture("pending_instance_without_earlier_output", Pending()), fixture("eidos_instance", eidos_origin())].
do := [qry:generator.artifacts(document, current_instance), qry:generator.artifacts(document, stale_instance), qry:generator.artifacts(document, pending_instance_with_earlier_output), qry:generator.artifacts(document, not_run_instance), qry:generator.artifacts(document, failed_instance), qry:generator.artifacts(document, pending_instance_without_earlier_output), qry:generator.artifacts(document, eidos_instance)].
expect := [qry:generator.artifacts(document, current_instance) == Ok(artifacts_record(run_output(current_instance))),
           qry:generator.artifacts(document, stale_instance) == Ok(artifacts_record(run_output(stale_instance))),
           qry:generator.artifacts(document, pending_instance_with_earlier_output) == Ok(artifacts_record(run_output(pending_instance_with_earlier_output))),
           qry:generator.artifacts(document, not_run_instance) == Err("generator.output_not_available"),
           qry:generator.artifacts(document, failed_instance) == Err("generator.output_not_available"),
           qry:generator.artifacts(document, pending_instance_without_earlier_output) == Err("generator.output_not_available"),
           qry:generator.artifacts(document, eidos_instance) == Err("generator.unknown_output")].
```
