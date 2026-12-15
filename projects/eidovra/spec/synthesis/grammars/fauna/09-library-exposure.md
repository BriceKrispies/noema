# 09 — Library registration, editing, regeneration and exposure

Owner: GRM. This file states how the fauna grammars are used by the rest of the application: how a creature
is created, edited, regenerated and inspected, which commands carry those operations, and how the grammar's
types reach MCP, the CLI and the UI. The grammar defines no `cmd:` or `qry:` identifiers. Its operations
are the `generator.*` commands and queries of SYN (`synthesis/language/`), which drive the library's
functions through the generator registry. ADR-0010 makes every such command an MCP tool, so GRM's types must
serialize as the registry requires.

---

## 1. Library descriptor

GRM provides one library, `fauna`, to the generator registry of SYN. Its descriptor is a value, not code,
and it is what the registry reads to build the generator kinds, the parameter tables and the JSON schemas.
The library is a **native generator library** (ADR-0292): its stages are not Eidos catalog operations, and
the registry calls it as one generator kind with the fuel, lowering, node-key, diagnostic and versioning rules of
ADR-0292 as extended by ADR-0296. The stages are Noema definitions of this library, emitted as Rust (ADR-0015).

### type:FaunaLibraryDescriptor
- **Owner:** GRM

```rust
pub struct FaunaLibraryDescriptor {
    pub library: &'static str,                 // "fauna"
    pub grammar_version: u32,                  // GRM_GRAMMAR_VERSION (common.md §1)
    pub outputs: fn() -> Vec<OutputSpec>,      // SYN's OutputSpec (instances-and-versioning.md §2): exactly [{ name: "parts", ty: GenType::Parts }] (common.md §6)
    pub families: &'static [FamilyEntry],      // in the order of 05, 06, 07
}

pub struct FamilyEntry {
    pub name: &'static str,                    // "humanoid", "quadruped", "biped", "bird", "fish", "insect", "reptile", "fictional"
    pub params: fn() -> Vec<ParamSpec>,        // SYN's ParamSpec, one per ParamRow of the family table (05 §2.1, §3.1, §4.1, 06 §1.1 .. §4.1), by common.md §6.2; empty for "fictional"
    pub default_plan: Option<fn() -> CreaturePlan>, // pure constructor of the default (05 §5); None for "fictional"
}
```

SYN reads `library`, `grammar_version`, the list returned by `outputs` and, for each family, the list returned by `params`
(the `ParamSpec` field types of `synthesis/instances-and-versioning.md` §2). GRM and SYN therefore state the same descriptor shape.

Rules:

1. The family names are exactly the list above. A family is added only by a new `grammar_version` and an
   ADR.
2. `default_plan` of each of the seven animal families is a pure function of the constants in its file. Its
   canonical encoding hash is the snapshot of `10` §4. The `fictional` entry has `default_plan: None`; the
   descriptor returns `None` for it, and the registry then requires an explicit `BodyPlan` (rule 3).
3. The `fictional` entry has no `ParamRow` rows: its inputs are the `BodyPlan` value itself, whose schema
   is the Rust type of `01` §1.1.
4. Every `ParamRow` row has jitter 0 (the parameter-declaration note at the head of `05`; `06` uses the same form).
5. **Fuel.** One run of the library is one job, charged to SYN's `ResourceLimits` as one job (ADR-0292, `02` §4.2).
6. **Lowering and diagnostics.** A caller may lower any budget of `08` §3 for one run and may not raise it (ADR-0296).
   A request that names a value above the `08` §3 table (a raised budget) is refused before the run, never clamped, with
   `err:generator.limit_exceeded` and the details `limit` (the budget name), `value` (the requested value) and `max`
   (the table value), on every path that reaches the library: a direct call, `generator.evaluate`, its MCP and CLI forms,
   a variation run and the UI (ADR-0021, which amends ADR-0296 item 4; rule LB2 of
   `synthesis/semantics/limits-and-fuel.md`). `err:grm.param_out_of_range` is not used for a raised budget: it is the
   code of a parameter value outside its `ParamRow` range only. The two codes are different refusals.
   The library reports `GrmDiagnostic` values (`common.md` §3); SYN wraps them into its `GenError` only at the
   registry boundary, with the code and the stage unchanged.
7. **Node keys.** The run uses the node paths `grm.<stage>` of `02` §5; no call count is part of a key.

---

## 2. Creating and editing a creature

A creature is a generator instance of kind `fauna` (SYN). Its plan is the record value of the instance, of type
`CreaturePlan` (`01` §1). The operations, and the SYN commands that carry them, are:

| Operation | Carried by | Effect on the plan | Undo |
|---|---|---|---|
| Create a family instance | SYN generator-instance creation, given the family name | Sets `PlanSource::Family` with the default parameters of that family | Undone by SYN's history like any instance creation |
| Set one parameter | SYN parameter update, given the field path (`family.<name>.<field>`) and a value in the unit of the field | Replaces one numeric field; the range checks of `08` §2 are applied first (S0) | One history step, through SYN |
| Set an enum or structural field | SYN parameter update on the whole family value (`family.<name>`, a `FamilyParams` value) or on `common` (a `CommonParams` value) | Replaces the whole `FamilyParams` or `CommonParams` value, so `foot_kind`, `symmetry`, the mirror, spread, IK role and extremity of a segment change only as part of that value. S0 validates the new value | One history step. These are whole-plan replacements, not field edits; a UI control that toggles `foot_kind` sends the whole family value |
| Set the surface plan | SYN parameter update on `surface` | Replaces the `SurfacePlan` as a whole | One history step |
| Replace the body plan | SYN parameter update on `fictional` | Replaces `PlanSource` with a `Fictional(BodyPlan)` | One history step |
| Set the seed | SYN seed update | Changes `GrammarInput.seed` (`01` §1.4) | One history step |
| Set the art inputs | SYN update of `GrmArtInputs` | Changes `pixels_per_metre` or `zoom` (`01` §1.4) | One history step |

GRM adds no undo behaviour. A parameter edit is one command; a sequence of edits is a transaction of SYN.
Editing a plan never changes a derived id (`02` REQ-GRM-026) and never changes a stage's output unless its
hash changes (`02` §3).

Validation happens at the command boundary: a parameter edit that fails S0 is rejected with the code of
`08` §2 and the state is unchanged (contracts.md §4, the transition returns `Err`). The range rules
that apply are those of `08` §2 (`param_out_of_range`, `nonfinite_value`) and the cross-field rules of
`05`–`07` (`param_relation_violated`); the limits of `08` §3 are checked by counting, as in S0.

---

## 3. Regeneration

Regeneration is the S0 to S11 pipeline of `02`, run as a job (`02` §4, contracts.md §14) and charged under
the fuel and limit rules of ADR-0292. For a change, the
pipeline recomputes S0 and S1, compares stage hashes and recomputes only the entities whose hash changed
(`02` §3.2, §3.3). The result is a new `CreatureArtifacts` in the derived store (contracts.md §3); the
artifacts are not written into the project.

Overrides made by EDIT (manual colour changes, for example) are keyed by derived id (ADR-0007). A regenerated
part keeps its id when its semantic key and ordinal are unchanged (`02` §5), so an override on the `trunk`
region survives a change of the body length. An override on a part whose key was removed enters conflict
state; EDIT owns that behaviour and GRM supplies only the stable keys.

---

## 4. Inspection

The inspection data of a creature is the `CreatureArtifacts` value, which is the `Fauna` variant of `GrmArtifacts` (`common.md` §5), read through `qry:generator.artifacts` of SYN.
Nothing new is defined here. The fields an inspector shows are:

| Shown as | Field of `CreatureArtifacts` (`02` §1) |
|---|---|
| Segment tree | `segments` (`01` §3.4) |
| Bones and rest pose | `articulation.joints` (`03` §2); the bone count is `articulation.joints.len()` |
| Sockets | `sockets` (`03` §5) |
| Colliders | `colliders` (`03` §6) |
| IK chains, targets, poles, contacts | the `PlanLimb` values of `articulation` (`03` §7.5): one chain per joint with `limb` `Some`, its links `limb.links`, its pole `limb.pole`, and one contact point per joint with role `Foot` (`common.md` §5 rule 2); and, in the built skeleton, the chains, targets and contact points that RIG derives from them (`rigging/generation.md` §1.2) |
| Surface cells | `surface` (`04` §3) |
| Regions | `regions` (`04` §6) |
| Diagnostics and readability | `diagnostics` (`08` §1, §4) |
| Stage hashes | `stage_records` (`02` §3) |

The inspection is read only. A panel that shows the segment tree or a diagnostic is a UI consumer of these
values (panel definitions are owned by UI), and it issues the commands of §2 to change anything.

---

## 5. MCP and CLI exposure

Exposure follows ADR-0010 and ADR-0011.

- Every SYN generator command that takes a grammar plan is an MCP tool. Its input schema is the JSON schema of
  the plan type, generated from the Rust definition of `01` (`serde` derive, externally tagged enums).
- JSON names are the Rust field names exactly (snake_case), units are part of the field name (`01` §1, REQ-GRM-003),
  and no field is renamed for JSON.
- Enum variants serialize as their variant names. A struct variant serializes as an object under its variant
  name (`{"Paw": {"toes": 4, ...}}`); a unit variant serializes as a string (`"Trunk"`).
- An MCP client that sends a plan gets the same `Err` for an invalid plan as the UI: the code of `08` §2, the
  `path` of the failing field (contracts.md §16), and the `details` payload.
- The CLI exposes the same commands with the same JSON bodies (`automation/`).

The tool surface of the grammar is therefore the SYN generator tools plus the schema of `FaunaLibraryDescriptor`.
GRM names no MCP tool of its own.

---

## 6. Platforms and purity

The fauna library is pure Rust in the functional core (contracts.md §2). It runs natively and in the browser
without change, because it uses no file system, clock, thread or randomness outside a seed (contracts.md §12).
Platform notes live in `platforms/`; GRM has none beyond the requirements of `02` §3.1 (canonical encodings
identical on every target, REQ-GRM-023).

---

## 7. Requirements

### REQ-GRM-140 — One library descriptor for all families
- **Statement:** The fauna library shall register exactly one `FaunaLibraryDescriptor` whose family list is the list of §1 and whose parameter rows equal the tables of `05`, `06` and `07`.
- **Priority:** must

#### AC-GRM-140.1 — Descriptor matches the tables
- **Criterion:** The family names of the descriptor equal the eight names in §1 in order; the `outputs` list is `[{ name: "parts", ty: GenType::Parts }]`; each family's `params` list equals its table in `05`, `06` row for row, mapped by common.md §6.2 (name, `ty` from the unit, default, range `[min, max]`), and every row's jitter is 0; `default_plan` is `Some` for the seven animal families and `None` for `fictional`. Exact.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.map(E => name(E), families(grm.fauna_descriptor())) == ["humanoid", "quadruped", "biped", "bird", "fish", "insect", "reptile", "fictional"])
    & holds(outputs(grm.fauna_descriptor()) == [OutputSpec("parts", Parts())])
    & holds(array.all(array.filter(families(grm.fauna_descriptor()), E => name(E) \== "fictional"),
              E => params(E) == array.map(R => grm.pr_map(R), grm.param_rows(name(E)))
                   and array.all(grm.param_rows(name(E)), R => jitter(R) == 0.0)))
    & holds(array.all(array.filter(families(grm.fauna_descriptor()), E => name(E) \== "fictional"), E => variant_name(default_plan(E)) \== "None")
            and array.all(array.filter(families(grm.fauna_descriptor()), E => name(E) == "fictional"), E => variant_name(default_plan(E)) == "None")).
evidence := [static("the descriptor family names against section 1 of 09"), static("the descriptor outputs against section 1 of 09"),
             static("the parameter rows of each family against its table of 05 or 06 by rule PR-MAP"), static("the default plans of the descriptor entries")].
```

#### AC-GRM-140.2 — Each PartMesh maps to one distinct GenPart
- **Criterion:** For `ref-quad-patterned` (`10` §2), the `Parts` output has one `GenPart` per `PartMesh` of `CreatureArtifacts.parts`, with the fields of `common.md` §6.1 (rule PM-MAP). The identities `(emitter, key, ordinal)` are pairwise distinct. For the key `trunk.leg_hind.right.shin.foot` there are exactly two rows: the Body row with the emitter `grm.segment` and `ordinal` 0, and the Extremity row with the emitter `grm.extremity` and `ordinal` 0. The row that `SCN-01` step 9 selects is the Body row. The Paw extremity of that copy exposes the raw `Mesh3::parts` values 0 to 8 (pad 0, toes 1 to 4, claws 5 to 8, `04` §5.2), with the first toe at position 1, and a `Hoof` extremity exposes exactly one raw value, 0. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned")))) == array.len(parts(grm.artifacts(grm.fixture("ref-quad-patterned"))))
        and array.all(array.map(I =>
              key(array.get(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))), I)) == key(array.get(parts(grm.artifacts(grm.fixture("ref-quad-patterned"))), I))
              and ordinal(array.get(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))), I)) == ordinal(array.get(parts(grm.artifacts(grm.fixture("ref-quad-patterned"))), I))
              and emitter(array.get(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))), I)) == ( variant_name(kind(array.get(parts(grm.artifacts(grm.fixture("ref-quad-patterned"))), I))) == "Body" -> "grm.segment" ; "grm.extremity"), array.range(0, array.len(parts(grm.artifacts(grm.fixture("ref-quad-patterned")))))), B => B)
        and (\+ array.has_repeat(array.map(X => Identity(emitter(X), key(X), ordinal(X)), grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))))))
        and array.count(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))), X => key(X) == "trunk.leg_hind.right.shin.foot") == 2
        and array.count(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))), X => key(X) == "trunk.leg_hind.right.shin.foot" and emitter(X) == "grm.segment" and ordinal(X) == 0) == 1
        and array.count(grm.pm_map(grm.artifacts(grm.fixture("ref-quad-patterned"))), X => key(X) == "trunk.leg_hind.right.shin.foot" and emitter(X) == "grm.extremity" and ordinal(X) == 0) == 1
        and array.count(parts(grm.artifacts(grm.fixture("ref-quad-patterned"))), M => key(M) == "trunk.leg_hind.right.shin.foot" and ordinal(M) == 0 and variant_name(kind(M)) == "Extremity") == 1
        and array.all(array.filter(parts(grm.artifacts(grm.fixture("ref-quad-patterned"))), M => key(M) == "trunk.leg_hind.right.shin.foot" and ordinal(M) == 0 and variant_name(kind(M)) == "Extremity"),
              M => array.dedup(parts(mesh(M))) == [PartId(0), PartId(1), PartId(2), PartId(3), PartId(4), PartId(5), PartId(6), PartId(7), PartId(8)])
        and array.all(array.filter(parts(grm.artifacts(grm.fixture("ref-quadruped-hoof"))), M => variant_name(kind(M)) == "Extremity"),
              M => array.dedup(parts(mesh(M))) == [PartId(0)])).
evidence := concrete.
```

### REQ-GRM-141 — Parameter edits are validated at the boundary
- **Statement:** A parameter edit shall be validated by S0 before the new value is stored, and a failed edit shall leave the instance unchanged.
- **Priority:** must

#### AC-GRM-141.0 — Edit range rules are S0 rules
- **Criterion:** An edit of one numeric field outside its `ParamRow` range fails with `err:grm.param_out_of_range` before any other check, and an edit that breaks a cross-field rule of `05`–`07` fails with `err:grm.param_relation_violated`. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(E, plan_edit,
        (holds(value(E) < min(grm.param_row(path(E))) or value(E) > max(grm.param_row(path(E)))) => holds(grm.apply_edit(E) == Err("grm.param_out_of_range")))
        & (holds(array.len(grm.relation_violations(grm.edited_plan(E))) > 0 and (\+ (value(E) < min(grm.param_row(path(E))) or value(E) > max(grm.param_row(path(E))))))
           => holds(grm.apply_edit(E) == Err("grm.param_relation_violated")))).
evidence := universal.
```

#### AC-GRM-141.1 — Rejected edit leaves state unchanged
- **Criterion:** For 200 invalid edits drawn by `random_invalid_edit` (`10` §3), the transition returns `Err` with the code of `08` §2, and the instance's plan equals its plan before the edit. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, plan_edit,
        holds(array.any(["grm.plan_key_syntax", "grm.plan_mirror_degenerate", "grm.plan_chain_branching", "grm.rig_name_too_long", "grm.pattern_sample_failed", "grm.semantic_key_collision", "grm.plan_duplicate_key", "grm.plan_chain_detached", "grm.plan_symmetry_mismatch", "grm.plan_no_root", "grm.plan_profile_invalid", "grm.plan_spread_invalid", "grm.plan_too_many_children", "grm.plan_depth_exceeded", "grm.plan_too_many_segments", "grm.plan_too_many_appendages", "grm.plan_extremity_invalid", "grm.ik_chain_length", "grm.ik_role_invalid", "grm.plan_pattern_binding_invalid", "grm.plan_family_invalid", "grm.internal", "grm.unknown_grammar_version", "grm.param_out_of_range", "grm.param_relation_violated", "grm.nonfinite_value", "grm.budget_exceeded"], C => grm.apply_edit(E) == Err(C))
              and grm.instance_plan_after(E) == plan(input(E)))).
evidence := sampled(gen.RandomInvalidEdit, 200).
```

### REQ-GRM-142 — Stable identity under edits
- **Statement:** A parameter edit shall not change the derived id of any entity whose semantic key and ordinal are unchanged.
- **Priority:** must

#### AC-GRM-142.1 — Ids survive numeric edits
- **Criterion:** For 500 valid numeric edits drawn by `random_edit` (`10` §3), the set of derived ids of the artifacts before and after the edit is equal for every key that exists in both. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, plan_edit,
        holds(array.all(array.filter(segments(grm.artifacts(input(E))), S => array.any(segments(grm.artifacts(GrammarInput(grm.edited_plan(E), seed(input(E)), art(input(E))))), T => key(T) == key(S) and ordinal(T) == ordinal(S))),
              S => grm.derived_id(grm.artifacts(input(E)), key(S), ordinal(S)) == grm.derived_id(grm.artifacts(GrammarInput(grm.edited_plan(E), seed(input(E)), art(input(E)))), key(S), ordinal(S))))).
evidence := sampled(gen.RandomEdit, 500).
```

### REQ-GRM-143 — Plan types serialize as the registry requires
- **Statement:** Every plan type of `01` and every type of `05` to `07` that appears in a command shall serialize to and from JSON such that decode(encode(v)) == v, with the naming rules of §5.
- **Priority:** must

#### AC-GRM-143.1 — JSON round trip
- **Criterion:** For 5 000 valid plans drawn by `random_plan` (`10` §3), JSON encode then decode returns an equal value, and the JSON object keys equal the Rust field names. Exact.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(5000, "random_plan")].
forward := grm.json_encode.
backward := grm.json_decode.
samples := 5000.
expect := [json_decode(json_encode(plan)) == plan, json_object_keys(json_encode(plan)) == rust_field_names(plan)].
```

#### AC-GRM-143.2 — Error payload identical across surfaces
- **Criterion:** An invalid plan sent through the MCP tool, the CLI and the UI transition produces byte-identical `CommandError` JSON. Exact.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [negative_fixtures].
do := [send_plan_via(mcp_tool), send_plan_via(cli), send_plan_via(ui_transition)].
expect := [bytes_equal(command_error_json(mcp_tool), command_error_json(cli)), bytes_equal(command_error_json(cli), command_error_json(ui_transition))].
```

### REQ-GRM-144 — Inspection is read only
- **Statement:** Reading the artifacts of a creature shall not change any state, and the inspection fields shall be exactly those of §4.
- **Priority:** must

#### AC-GRM-144.1 — Query has no effects
- **Criterion:** A query of the artifacts returns no `Effect` and leaves the state value equal to its input. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated_states, request("qry:generator.artifacts")].
do := [run_query_on_each_state].
expect := [effects_returned == [], canonical_hash(state_after) == canonical_hash(state_before)].
```

---

## 8. Invariants

### INV-GRM-013 — Edits are pure
- **Statement:** Applying a parameter edit computes the new plan and the new artifacts from the edit and the prior state only, with no effect other than the job of `02` §4.
- **Verification:** static-analysis

```formal
statement := all(F, grm_core_function,
        holds(grm.is_pure_function(F) and array.all(grm.constructed_effects(F), X => X == "Job"))).
evidence := static("archlint ARCH-LINT-006, ARCH-LINT-008 and ARCH-LINT-011 on the grammar crate").
```

---

## 8. Brief creature synthesis mapped to requirements

The brief's creature-synthesis workflow (section 21 of `requirements/source-brief.md`) is:
generate a patterned quadruped with articulated limbs, an automatically generated skeleton, collision
geometry and IK targets; manually modify its coloration; regenerate its anatomy; reconcile the
modifications; test its walking animation; and export it for an independent game engine. Each step maps
to the requirement that covers it. The end-to-end scenario itself is the SCN area's (`reference-scenarios/`).

| Brief step | Covered by |
|---|---|
| Generate a patterned quadruped with articulated limbs | `05` §3 (template), REQ-GRM-072, `ref-quad-patterned` (`10` §2) |
| Automatically generated skeleton | `03` §2 and §2.1 (RIG `SkeletonPlan`), REQ-GRM-030, REQ-GRM-031 |
| Collision geometry | `03` §6, REQ-GRM-035 |
| IK targets | `03` §7, REQ-GRM-036, REQ-GRM-037, REQ-GRM-038 |
| Manually modify its coloration | `04` §2 to §6 (roles, not colours), REQ-GRM-057; colour is ART's and EDIT's (`editor/non-destructive/`) |
| Regenerate its anatomy | `02` §3 and §3.2 (stage hashes and reuse), REQ-GRM-021, `09` §3 |
| Reconcile the modifications | `09` §3 (overrides keyed by derived id, REQ-GRM-142), EDIT's conflict state |
| Test its walking animation | `03` §3 (ground), §7 (IK chains and contacts), §9 (animatability, REQ-GRM-040) |
| Export it for an independent game engine | `03` §9, `09` §5 (JSON naming), REQ-GRM-143; layouts are EXP's (`export/`) |

## 9. Decisions

- The grammar exposes no commands of its own; SYN's generator commands are the single surface (ADR-0288).
- The fauna library is a native generator library with its own fuel and versioning, not a set of Eidos catalog
  operations (ADR-0292). Lowering of budgets, node keys, diagnostics and versioning of that library are fixed by
  ADR-0296.
