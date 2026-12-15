# Content lifecycle: the seven categories

Owner: DOM. Governing rules: `architecture/contracts.md` §3 (state layers and the category table), §6 (identity),
§8 (time: no wall clock in results), §10 (numerics), §12 (seeds). Types: `data-model/` (DATA). Persistence: PER.

## 1. The category table

Every piece of data belongs to exactly one category. The table is the complete classification; a new kind of data
is classified by the first row whose test it passes.

| Category | Owner | Test to classify | Layer | Identity | Depends on | Versioning | Invalidated when | Persisted |
|---|---|---|---|---|---|---|---|---|
| C1 Authored source data | DATA | Typed by a person or agent through a command, not computed | `project` | Authored id | nothing | DATA schema version in the object header | never (only commands change it) | project store, via revisions |
| C2 Procedurally generated data | SYN (generator evaluation) | Computed by a generator instance from its inputs | `derived` (generator output) | Derived id from the generator's derivation key | generator instance, generator definition, parameters, seed, libraries it reads | generator definition version and DATA schema version in the input hash | input hash changes | optional cache; never source of truth |
| C3 Manual modifications | EDIT | Recorded as a change relative to generated or authored data | `project` (override layers, EDIT) | Authored id of the layer and its entries | the data it modifies (anchored by derived or authored id) | override layer schema version | never; may enter the conflict state when its anchor changes | project store |
| C4 Derived representations | per kind, §2.4 (REN, ART, or the kind's named owner) | Computed from authored or generated data for another use (meshes for rendering, lookup tables, previews) | `derived` | Content hash of the request | the source data's content hash and the representation's own parameters | representation's version in the request hash | source content hash or parameters change | optional cache |
| C5 Simulation state, live | PHY | Produced by stepping a physical or animated system over time; the live sandbox of a session | `session` | Run id plus step count (`(SimRunKey, u64)`, §1.2) | simulation configuration, input poses and forces, step count | simulator version in the run's request | configuration or input changes, or an explicit reset | not persisted |
| C5 Simulation state, recorded run | PHY | The sequence of states of a live run, kept by `sim.record_start` (`physics/recording-modes.md` §2.5) | `derived` | Content hash of the recording | the recorded run's configuration, input poses and forces, and step count | simulator version in the run's request | request hash changes; a recorded run is never changed, a new run is recorded instead | optional cache entry |
| C6 Rendered outputs | REN | Pixels produced by the canonical or GPU renderer from a render request | `derived` | Content hash of the render request | the render request (asset view, camera, lights, art direction hash, frame) | renderer version in the request | request hash changes | optional cache; exports write them out |
| C7 Compiled exports | EXP | Files produced by compiling an export profile over a set of assets or scenes | `derived`, then written out by an effect | Content hash of the export request | export profile, its sources, renderer outputs where used | exporter version in the request | request hash changes | written only by an explicit export effect |

Rules that make the table exhaustive:

- Every value is C1 unless it is computed by a generator (C2), recorded as a change (C3), or computed from another
  category for a use (C4 to C7). A computed value that is also stored in the project layer is C2 with a bake, or C3.
- Categories C4 to C7 are always in the derived layer, never in the project layer. A value that must be kept
  across sessions and that is an export is written by C7's effect, not stored as a project value.

### 1.1 The closed category type (DEF-DOM-R1-006)

DOM owns the category classification. The type below is the Rust form of §1; its functions return the cells of the
table, and the test of AC-DOM-001.1 compares them with the table row by row.

```rust
/// The seven content categories of §1; category C5 has two variants, one per row of §1 (DEF-DOM-R7-126).
/// Closed: a new category or variant is a change to this specification.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum ContentCategory {
    AuthoredSource,          // C1
    Generated,               // C2
    Manual,                  // C3
    DerivedRepresentation,   // C4
    SimulationState,         // C5, live state (first C5 row)
    SimulationRecording,     // C5, recorded run (second C5 row)
    RenderedOutput,          // C6
    CompiledExport,          // C7
}

/// The layer of §1's Layer column. `Project` is contracts §3 `project`; `Derived` is `derived`; the live state of C5 is `Session`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LayerOfCategory { Project, Derived, Session, DerivedThenWrittenOut }

impl ContentCategory {
    pub fn layer(self) -> LayerOfCategory;
    /// Identity kind of the table's Identity column: `Authored`, `Derived`, `ContentHash` or `RunPlusStep`.
    pub fn identity_kind(self) -> IdentityKind;
    /// Whether a change of any input invalidates the value (`InputHash`), a command or an explicit reset invalidates it (`CommandOrReset`), or it is never invalidated (`Never`).
    pub fn invalidation(self) -> InvalidationRule;
}
```

- `layer`: `AuthoredSource`, `Manual` → `Project`; `Generated`, `DerivedRepresentation`, `SimulationRecording`, `RenderedOutput` →
  `Derived`; `SimulationState` → `Session`; `CompiledExport` → `DerivedThenWrittenOut`.
- `identity_kind`: `SimulationState` → `RunPlusStep`; `SimulationRecording`, `RenderedOutput` → `ContentHash`; the rest as in the table.
- `invalidation`: `SimulationState` → `CommandOrReset`; `SimulationRecording` → `InputHash`; the rest as in the table.

```noema domain.category
def domain.layer :: content_category -> layer_of_category.
def domain.identity_kind :: content_category -> identity_kind.
def domain.invalidation :: content_category -> invalidation_rule.

domain.layer(AuthoredSource()) := Project().
domain.layer(Generated()) := Derived().
domain.layer(Manual()) := Project().
domain.layer(DerivedRepresentation()) := Derived().
domain.layer(SimulationState()) := Session().
domain.layer(SimulationRecording()) := Derived().
domain.layer(RenderedOutput()) := Derived().
domain.layer(CompiledExport()) := DerivedThenWrittenOut().
domain.identity_kind(AuthoredSource()) := Authored().
domain.identity_kind(Generated()) := Derived().
domain.identity_kind(Manual()) := Authored().
domain.identity_kind(DerivedRepresentation()) := ContentHash().
domain.identity_kind(SimulationState()) := RunPlusStep().
domain.identity_kind(SimulationRecording()) := ContentHash().
domain.identity_kind(RenderedOutput()) := ContentHash().
domain.identity_kind(CompiledExport()) := ContentHash().
domain.invalidation(AuthoredSource()) := Never().
domain.invalidation(Generated()) := InputHash().
domain.invalidation(Manual()) := Never().
domain.invalidation(DerivedRepresentation()) := InputHash().
domain.invalidation(SimulationState()) := CommandOrReset().
domain.invalidation(SimulationRecording()) := InputHash().
domain.invalidation(RenderedOutput()) := InputHash().
domain.invalidation(CompiledExport()) := InputHash().
```

The block is the table of section 1 read column by column, one clause per variant: the Layer column (`ContentCategory::layer`), the Identity column (`identity_kind`) and the Invalidated column (`invalidation`). The Invalidated cell of C3 reads "never; may enter the conflict state when its anchor changes" and is `Never`: the conflict state is a state of the value, not an invalidation. The clauses agree with the three bullets above: they differ from "the rest as in the table" only where the bullets say so (`SimulationState`, `SimulationRecording`, `RenderedOutput`, `CompiledExport`).
```rust
/// The identity kinds of §1's Identity column. The variants carry no data; the identifiers they stand for are
/// DATA's (`Id`, `ContentHash`) and, for simulation, `(SimRunKey, u64)` (§1.2).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IdentityKind { Authored, Derived, ContentHash, RunPlusStep }

/// The invalidation rules of §1's Invalidated column.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InvalidationRule { InputHash, CommandOrReset, Never }
```

### 1.2 Simulation run identity (DEF-DOM-R1-007)

A live simulation run is addressed by the pair `(SimRunKey, u64)`. `SimRunKey(pub u64)` is the run index of the
session, and the second component is the `u64` step count of contracts §7.1 (`SimState::step`; `physics/queries.md` names it
`step: u64`). DOM defines no type named `StepIndex` (DEF-DOM-R7-140). A live run has no authored id:
`SimRecording` has no id prefix, because a recording is content-addressed (`physics/recording-modes.md` §2.5; DATA
prefixes.md, `srn` not allocated, rulings-r1 R3.5). A stored recorded run is addressed by the `ContentHash` of its
recording (DATA §5), and `sim.record_start` copies the run index into `SimRecording::run`. PHY owns `SimRunKey`, the
step rule and the reset rule (`physics/recording-modes.md` §2.5); DOM names only the pair. The owner of the run key is
PHY (`domain/_interfaces.md`, Consumes).

### REQ-DOM-001 — Each category has one layer, one identity kind and one invalidation rule

- **Statement:** The seven categories of §1 are a closed set. For each category, the layer, the identity kind, the dependency set and the invalidation rule are as stated in §1, and no category is stored in a layer other than the one stated.
- **Priority:** must

#### AC-DOM-001.1 — Closed classification

- **Criterion:** A test enumerates the `ContentCategory` values (<!--n:variants:ContentCategory-->8 variants, one per row of the §1 table, whose C5 category has two rows) and their layer, identity-kind and invalidation-rule functions, and checks each against §1: 100% of eight rows match.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, content_category,
        (holds(C == AuthoredSource()) => holds(domain.layer(C) == Project()))
      & (holds(C == Generated()) => holds(domain.layer(C) == Derived()))
      & (holds(C == Manual()) => holds(domain.layer(C) == Project()))
      & (holds(C == DerivedRepresentation()) => holds(domain.layer(C) == Derived()))
      & (holds(C == SimulationState()) => holds(domain.layer(C) == Session()))
      & (holds(C == SimulationRecording()) => holds(domain.layer(C) == Derived()))
      & (holds(C == RenderedOutput()) => holds(domain.layer(C) == Derived()))
      & (holds(C == CompiledExport()) => holds(domain.layer(C) == DerivedThenWrittenOut()))
      & (holds(C == AuthoredSource()) => holds(domain.identity_kind(C) == Authored()))
      & (holds(C == Generated()) => holds(domain.identity_kind(C) == Derived()))
      & (holds(C == Manual()) => holds(domain.identity_kind(C) == Authored()))
      & (holds(C == DerivedRepresentation()) => holds(domain.identity_kind(C) == ContentHash()))
      & (holds(C == SimulationState()) => holds(domain.identity_kind(C) == RunPlusStep()))
      & (holds(C == SimulationRecording()) => holds(domain.identity_kind(C) == ContentHash()))
      & (holds(C == RenderedOutput()) => holds(domain.identity_kind(C) == ContentHash()))
      & (holds(C == CompiledExport()) => holds(domain.identity_kind(C) == ContentHash()))
      & (holds(C == AuthoredSource()) => holds(domain.invalidation(C) == Never()))
      & (holds(C == Generated()) => holds(domain.invalidation(C) == InputHash()))
      & (holds(C == Manual()) => holds(domain.invalidation(C) == Never()))
      & (holds(C == DerivedRepresentation()) => holds(domain.invalidation(C) == InputHash()))
      & (holds(C == SimulationState()) => holds(domain.invalidation(C) == CommandOrReset()))
      & (holds(C == SimulationRecording()) => holds(domain.invalidation(C) == InputHash()))
      & (holds(C == RenderedOutput()) => holds(domain.invalidation(C) == InputHash()))
      & (holds(C == CompiledExport()) => holds(domain.invalidation(C) == InputHash()))).
evidence := exhaustive.
```

#### AC-DOM-001.2 — No category in the wrong layer

- **Criterion:** For 10,000 random project states containing values of every category, no project-layer value is classified C4 to C7, and no derived-layer value is classified C1 or C3, in 100% of states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, project_state,
        all(V, categorised_value,
            holds(array.any(domain.values_of(P), domain.same_value(V)))
            => ((holds(domain.layer(domain.category_of(V)) == Project())
                  => holds(domain.category_of(V) \== DerivedRepresentation() and domain.category_of(V) \== SimulationState()
                       and domain.category_of(V) \== SimulationRecording() and domain.category_of(V) \== RenderedOutput()
                       and domain.category_of(V) \== CompiledExport()))
               & (holds(domain.layer(domain.category_of(V)) == Derived())
                  => holds(domain.category_of(V) \== AuthoredSource() and domain.category_of(V) \== Manual()))))).
evidence := sampled(gen.ProjectState, 10000).
```

## 2. Lifecycle of each category

Each category's lifecycle is: creation, identity, dependencies, versioning, invalidation, and persistence, with the
transitions between categories. Values are named by the DATA types of `data-model/`.

### 2.1 C1 Authored source data

- **Creation:** `asset.create`, `node.create`, `component.add`, and the other commands of `data-model/commands-*.md`.
- **Identity:** authored, from the envelope's replica and counter (`data-model/identity.md` §4).
- **Dependencies:** none. Authored values refer to other values only by id, under the reference rules of
  `data-model/references.md`.
- **Versioning:** the object header carries the schema version (`data-model/serialization.md` §5). Each revision is a
  complete snapshot, so an old revision is readable under its own version.
- **Invalidation:** none. Only commands change a value; no derived process changes it.
- **Persistence:** project store, as objects addressed by content hash, through revisions and branches (PER).
- **Transitions:** C1 to C3 when an override is recorded against it (EDIT); C1 is never changed into C2.

### 2.2 C2 Procedurally generated data

- **Creation:** a generator instance evaluates over its inputs and produces a generator output: a tree of generated
  nodes with derived ids (`data-model/identity.md` §3).
- **Identity:** derived. A generated entity keeps its id while its derivation key recurs, so overrides anchored to it
  survive regeneration (ADR-0007).
- **Dependencies:** generator instance, generator definition, parameter values, the seed (contracts §12), and the
  libraries the generator reads (palettes, materials, art direction). The input hash covers all of them.
- **Versioning:** the generator definition has a version; the input hash includes the definition version and the
  DATA schema version. A new definition version invalidates every output.
- **Invalidation:** when the input hash changes, the output is stale. A stale output is never returned as current; it is
  recomputed by a job (contracts §14).
- **Persistence:** the output is cache data, optional and reproducible. The generator instance itself (its inputs) is C1
  and is persisted.
- **Transitions:** C2 to C1 only by bake: EDIT's bake copies the generated node into the stored tree as `Baked`, keeping
  its derived id (`data-model/asset-node.md` §6). After a bake the node is editable like C1 and keeps its lineage.

### REQ-DOM-002 — Generated data is recomputed from its inputs and never stored as source

- **Statement:** A generator output is a pure function of its input hash. Recomputing it from the same inputs gives the same output, and the stored project never contains a generated node except after an explicit bake.
- **Priority:** must

#### AC-DOM-002.1 — Determinism

- **Criterion:** For 1,000 generator instances with random parameters and seeds, two evaluations from the same inputs give outputs with equal content hashes, in 100% of cases.
- **Verification:** property
- **Class:** exact
- **Formal:** ? Determinism of a pure generator function is stated against two evaluations from the same inputs. Two evaluations of one pure term are equal by definition, so the block would be f(X) == f(X), a tautology. Should the second evaluation be an independent re-run (a term for a second path, or a recorded earlier output with the same input hash)? Name the term that the second evaluation uses.

#### AC-DOM-002.2 — Stored form

- **Criterion:** After 10,000 random sequences of generator changes, regenerations, and overrides, the stored project contains no node with provenance `Generated` (INV-DATA-014), in 100% of states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, change_history,
        all(N, stored_node,
            holds(array.any(domain.stored_nodes(domain.project_after(H)), domain.same_node(N)))
            => holds(domain.provenance(N) \== Generated()))).
evidence := sampled(gen.ChangeHistory, 10000).
```

### REQ-DOM-003 — Regeneration keeps the ids of structurally equal parts

- **Statement:** Changing only parameter values or the seed of a generator instance keeps the derived id of every generated entity whose derivation key recurs, and gives new ids only to entities whose key is new.
- **Priority:** must

#### AC-DOM-003.1 — Id stability under parameter change

- **Criterion:** For 10,000 random generator instances and one random parameter change each that keeps the set of semantic keys, the set of derived ids of the output is unchanged in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, generator_param_change,
        holds(domain.keeps_semantic_keys(C))
        => holds(array.same_set(domain.output_derived_ids(domain.generate(domain.instance(C))), domain.output_derived_ids(domain.generate(domain.changed_instance(C)))))).
evidence := sampled(gen.GeneratorParamChange, 10000).
```

### 2.3 C3 Manual modifications

- **Creation:** EDIT's `override.*` commands record a change anchored to a derived or authored id.
- **Identity:** authored: the override layer and each of its entries have authored ids.
- **Dependencies:** the anchor id, the value it modifies, and the edit space the change was made in (pixel, surface, bone-local, object or world; EDIT).
- **Versioning:** the override layer has a schema version under DATA's encoding rules.
- **Invalidation:** an override is never invalidated by a time or a cache. When its anchor disappears from a regeneration, the override enters the conflict state (EDIT's `conflict.*`), and its data is preserved.
- **Persistence:** project store, with the layer (C3 is project-layer data).
- **Transitions:** C3 is never silently discarded. Resolving a conflict is an explicit command that keeps, moves or drops the override.

### REQ-DOM-004 — Manual modifications survive regeneration or enter a conflict, never vanish

- **Statement:** After any regeneration, every override either still applies to a live anchor or is in the conflict state; no override is removed without a command.
- **Priority:** must

#### AC-DOM-004.1 — Survival

- **Criterion:** For 10,000 random sequences of overrides and regenerations, after each regeneration the count of overrides equals the count of applied overrides plus the count of conflicts, in 100% of states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, override_history,
        all(S, project_state,
            holds(array.any(domain.regeneration_states(H), domain.same_state(S)))
            => holds(domain.override_count(S) == domain.applied_override_count(S) + domain.conflict_count(S)))).
evidence := sampled(gen.OverrideHistory, 10000).
```

### 2.4 C4 Derived representations

- **Owners (DEF-DOM-R7-127).** The owner of a representation is the area that computes it. Meshes for a view are REN's
  (`rendering/`); lookup tables for a palette or colour ramp are ART's (`rendering/art-direction/`). A representation kind not
  named here names its owner in its own area's document before any command uses it, and DOM records that owner here.
- **Creation:** a representation is computed on request from C1 to C3 data, for example a mesh for a view or a lookup table for a palette.
- **Identity:** content hash of the request, which includes the source content hashes and the representation's parameters.
- **Dependencies:** the source values' content hashes and parameters; the representation's version.
- **Versioning:** the representation's version is part of the request hash, so a new version never returns an old value.
- **Invalidation:** when any source hash or parameter changes, the request hash changes and the old value is no longer looked up.
- **Persistence:** optional cache. Never source of truth.

### 2.5 C5 Simulation state

- **Creation:** a live simulation is started from a configuration and an initial pose. It advances only by a step count
  (contracts §8, as amended by rulings-r1 R2.5): an explicit step command, a job that carries a count, or, for the live
  physics sandbox only, the core's conversion of `Tick { now }` times into an owed step count. Tick times never reach the
  simulation in any other form. A recorded run stores the sequence of states, and its step counts, never times.
- **Identity:** the live state has the run id plus step index; a recorded run is addressed by its content hash.
- **Dependencies:** simulation configuration, input poses and forces (C1 data), and the step count.
- **Versioning:** the simulator version is part of the run request.
- **Invalidation:** a configuration or input change, or an explicit reset, discards the live state. A recorded run is never
  changed; a new run is recorded instead.
- **Persistence:** the live state is session data and is not persisted. A recorded run is an optional derived cache entry.

### REQ-DOM-005 — Simulation advances only by step counts and reproduces from its recording

- **Statement:** A simulation's state changes only by a step count: an explicit step command, a job that carries a count, or the core's owed-step conversion of tick times for the live physics sandbox (contracts §8, rulings-r1 R2.5). A simulation result depends only on its initial state, its inputs and its step count, and a recorded run replays to the same states from its configuration, inputs and recorded counts.
- **Priority:** must

#### AC-DOM-005.1 — Replay

- **Criterion:** For 1,000 recorded runs with random configurations and 100 steps each, replaying from the recorded configuration gives states with equal content hashes at every step, in 100% of runs.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, recorded_run_configuration), steps(100)].
do := [replay_from_recorded_configuration].
expect := [runs_with_equal_hashes_at_every_step == 1000].
```

#### AC-DOM-005.2 — No wall-clock dependence

- **Criterion:** Running the same run with two different wall-clock sources gives equal recorded states in 100% of 1,000 runs. For 1,000 live sandbox runs with random `Tick { now }` sequences, the states equal those of the same run stepped by the same total count of explicit step commands, in 100% of runs, which shows that tick times reach the simulation only through the owed count.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, sim_run,
        holds(domain.recorded_states(R, domain.clock_source_a(R)) == domain.recorded_states(R, domain.clock_source_b(R))))
    & all(T, live_tick_run,
        holds(domain.live_states(T) == domain.step_by_count(T, domain.total_step_count(T)))).
evidence := [sampled(gen.SimRun, 1000), sampled(gen.LiveTickRun, 1000)].
```

### 2.6 C6 Rendered outputs

- **Creation:** the canonical renderer (for exports, golden images and pixel inspection) or the GPU renderer (for the
  interactive viewport) renders a request.
- **Identity:** content hash of the render request (view, camera, lights, art direction hash, frame range, renderer version).
- **Dependencies:** all of the above, through the request.
- **Invalidation:** request hash changes. The GPU output is never used as an export value (ADR-0004).
- **Persistence:** optional cache.

### 2.7 C7 Compiled exports

- **Creation:** an export profile is compiled over its sources. The result is written out by an effect only when the user or
  an agent asks for it.
- **Identity:** content hash of the export request (profile, source hashes, exporter version).
- **Invalidation:** request hash changes.
- **Persistence:** written by the export effect (EXP) to the file system or browser storage. Not written to the project store.

### REQ-DOM-006 — Exports are reproducible from their request hash

- **Statement:** Two exports from requests with equal hashes are byte-identical, and an export is written only by its explicit effect.
- **Priority:** must

#### AC-DOM-006.1 — Byte identity

- **Criterion:** For 500 random export requests, two compilations from equal request hashes produce byte-identical files in 100% of cases, on native and wasm32 builds.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(500, export_request), equal_request_hash_pairs].
reference := [native_build, wasm32_build].
tolerance := exact.
expect := [byte_identical_pairs == 500].
```

## 3. Layers and queries

- A query reads the project layer, and reads the derived layer only through its request hash. If a derived value is absent
  from the cache, the query returns a job request, not an error (contracts §3, §14).
- A query never returns stale derived data as current; "current" means the request hash of the query equals the hash of the
  value returned.

### REQ-DOM-007 — Queries never return stale derived data

- **Statement:** A query that returns a derived value returns one whose request hash equals the hash of the current inputs, or returns a job request for it.
- **Priority:** must

#### AC-DOM-007.1 — Freshness

- **Criterion:** For 10,000 random sequences of input changes followed by queries, every returned derived value's recorded input hash equals the current input hash, in 100% of queries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, input_history,
        all(V, derived_value,
            holds(array.any(domain.query_results(H), domain.same_value(V)))
            => holds(domain.recorded_input_hash(V) == domain.current_input_hash(V)))).
evidence := sampled(gen.InputHistory, 10000).
```

## 4. Invalidation and dependency tracking

- Every derived value records the content hash of each input it used. A derived value is valid iff every recorded hash equals the
  current hash of that input.
- Invalidation propagates along the dependency graph. The graph is the set of (dependent, input) pairs recorded with each value.
  Changing one input invalidates exactly the values whose recorded inputs include it, directly or through other derived values.
- Invalidation is never time-based: no value expires because time passed (contracts §8).

### REQ-DOM-008 — Changing one input invalidates exactly its dependents

- **Statement:** After one input changes, the set of invalidated derived values equals the set of values that depend on that input, directly or transitively, and no other value is invalidated.
- **Priority:** must

#### AC-DOM-008.1 — Exact propagation

- **Criterion:** For 10,000 random dependency graphs of up to 200 derived values and one random input change each, the invalidated set equals the transitive dependent set in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, dependency_graph_change,
        holds(array.same_set(domain.invalidated_set(G), domain.transitive_dependents(G)))).
evidence := sampled(gen.DependencyGraphChange(200), 10000).
```

## 5. Invariants

### INV-DOM-001 — One layer per category

- **Statement:** Each value belongs to exactly one category of §1, and the layer of the value is the layer stated for its category.
- **Verification:** property

```formal
statement := all(V, categorised_value,
        holds(domain.category_count(V) == 1)
        & holds(domain.layer_of_value(V) == domain.layer(domain.category_of(V)))).
evidence := universal.
```

### INV-DOM-002 — Validity by recorded input hash

- **Statement:** A derived value is valid if and only if every input hash it recorded equals the current hash of that input.
- **Verification:** property

```formal
statement := all(V, derived_value,
        holds(domain.valid(V) == array.all(domain.recorded_inputs(V), domain.recorded_hash_equals_current))).
evidence := universal.
```

### INV-DOM-003 — Derived operations never change project data

- **Statement:** A computation in the derived layer (generation, rendering, representation, export, simulation step of a recorded run) leaves the project layer unchanged; only a command or an explicit bake or export effect changes it.
- **Verification:** property

```formal
statement := all(P, project_state,
        all(C, derived_computation,
            holds(domain.project_layer(domain.run_derived(C, P)) == domain.project_layer(P))))
    & all(T, project_transition,
        holds(domain.project_layer_changed(T))
        => holds(domain.is_command(T) or domain.is_bake(T) or domain.is_export_effect(T))).
evidence := [universal, universal].
```

## Testing requirements

TEST-DOM-001 to TEST-DOM-008 in `tests.md`.
