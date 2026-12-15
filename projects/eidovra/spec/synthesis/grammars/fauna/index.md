# Fauna generation grammars (GRM) — subsystem index

Owner: GRM. Area code `GRM`, identifier range numbers 001 to 499, invariants `INV-GRM-001`..,
ADR range `0250`–`0299` (shared with SYN, the first 20 of which the flora-env grammars use). This index
covers the fauna grammars: humanoid, quadruped, biped, bird, fish, insect, reptile and fictional anatomies,
all expanded through one body-plan grammar. The flora and environment grammars are in
`../flora-env/`.

Files, in reading order:

| File | Content |
|---|---|
| `01-plan-model.md` | Plan types, body-plan grammar, semantic keys, expansion, numerics (REQ-GRM-001..019) |
| `02-pipeline.md` | Stages S0 to S11, artifacts, stage hashing, jobs, derived ids (REQ-GRM-020..029) |
| `03-articulation.md` | Bones, rest and bind pose, ground, skin, sockets, colliders, IK, joint limits, animatability (REQ-GRM-030..041) |
| `04-surface.md` | Cells, ART pattern binding, countershade, outline, extremities, regions (REQ-GRM-050..058) |
| `05-mammal-families.md` | Humanoid, quadruped (with the worked patterned-quadruped set), biped (REQ-GRM-070..077) |
| `06-other-families.md` | Bird, fish, insect, reptile (REQ-GRM-090..094) |
| `07-fictional-anatomy.md` | Authored body plans, limits, three worked plans (REQ-GRM-110..114) |
| `08-pixel-scale-validation.md` | Error codes, limits, readability warnings (REQ-GRM-120..126) |
| `09-library-exposure.md` | Library descriptor, editing through SYN, regeneration, inspection, MCP naming (REQ-GRM-140..144) |
| `10-verification.md` | Reference inputs, negative fixtures, random generator, snapshot, rubric, TEST-GRM-001..098 |
| `11-verification-r9.md` | Tests for AC-GRM-004.3, AC-GRM-054.4, AC-GRM-141.0 (TEST-GRM-617..619) |
| `_interfaces.md` | Consumes, Provides, contract issues |

Requirement numbers of `01` and `02` (REQ-GRM-001..029) and INV-GRM-001..005 were written first; `03`
onwards continue the numbering. The grammar defines no `cmd:` or `qry:` identifiers (`09` §1). Its
operations are SYN's `generator.*` commands.

---

## 1. Purpose

The fauna grammars turn a typed plan (a family, or an authored body plan) and a seed into a deterministic,
articulated, skinned and surfaced creature with skeleton, skin weights, sockets, collision proxies, IK
targets and material regions. The output is animatable by an external engine (§9 of `03`) and is sized in
metres, so that its pixel appearance is checked against the art direction's pixels per metre (`08` §4).

## 2. Scope

In scope: the eight families and fictional anatomies; the body-plan grammar they share; the stages S0 to S11
that produce `CreatureArtifacts`; the stage hashing and reuse that make regeneration incremental; the
limits, error codes and readability checks; the library descriptor and the exposure of plan types to SYN,
MCP and the CLI.

Out of scope: the synthesis language and kernel (SYN), the rig evaluation (RIG), physics (PHY), pattern
definitions and colour (ART), mesh types (GEO), export layouts (EXP), and all frontend presentation (UI).

## 3. Responsibilities

- Define every plan type and its ranges, units and defaults (`01`, `05`, `06`, `07`).
- Expand plans to segments with stable semantic keys and derived ids (`01` §2, §3; `02` §5).
- Produce the geometry, skeleton, skin, sockets, colliders, IK values, surface cells and regions (`02`–`04`).
- Enforce the grammar's limits and diagnostics (`08`).
- Provide the library descriptor that SYN registers (`09` §1).

## 4. Explicit non-responsibilities

- GRM does not evaluate poses, solve IK, or skin at runtime (RIG).
- GRM does not define pattern kinds or colours (ART).
- GRM does not define mesh, curve or transform types (GEO).
- GRM does not define commands, queries or MCP tools (SYN, MCP; `09` §5).
- GRM does not write files, read the clock or hold state (`02` REQ-GRM-029).
- GRM does not choose export formats or engine naming (EXP).

## 5. Dependencies

Listed in `_interfaces.md` under Consumes: ARCH (seeds, jobs, errors), DATA (ids, encoding), GEO (meshes,
transforms, shapes), RIG (skeleton and IK types), PHY (colliders), ART (patterns, art inputs, colour ramps),
SYN (generator instances, commands, registry), EDIT (override anchors), EXP and MCP (consumers).

## 6. Data structures

`01` §1 (plans: `CreaturePlan`, `CommonParams`, `BodyPlan`, `SegmentSpec`, `Attach`, `ProfileStation`,
`Spread`, `Mirror`, `IkRole`, `SegmentRole`, `Extremity`, `SurfacePlan`, `PatternBinding`, `RegionSelector`,
`MaterialRole`, `GrammarInput`, `GrmArtInputs`), `01` §3.4 (`ExpandedSegment`, `BodySide`; `SemanticKey` is SYN's), `02` §1
(`CreatureArtifacts`, `PartMesh`, `PartKind`, `RegionRecord`, `StageRecord`, `GrammarJobState`), the shared types of
`../common.md` (`GrmPlanHeader`, `GrmStage`, `GrmDiagnostic`, `GrmErrorCode`), `04` §3 (`PartSurface`), `05`–`06` (`FamilyParams` variants),
`09` §1 (`FaunaLibraryDescriptor`, `FamilyEntry`).

## 7. Public interfaces

The public interfaces are the expansion and pipeline functions (`01` §3.5, `02` §2), the stage functions
S0 to S11, the job step interface (`02` §4), and the SYN generator commands through which a plan is edited
(`09` §2). There are no grammar-level commands or queries.

## 8. Functional transformations

`template(FamilyParams) -> BodyPlan` (`01` §2.4, `05`–`06`); `EXPAND(root, plan)` (`01` §3.5); the stage
functions of `02` §2; `SURFACE` (`04` §3); the rest transform (`01` §3.1); the ground rule (`03` §3).

## 9. Algorithms

- Expansion: breadth-first, children in key-byte order (`01` §3.5, §4.1).
- Stage hashing and reuse: BLAKE3 of canonical encodings, dirty propagation (`02` §3).
- Skin: bounded distance blend to tree neighbours, four influences (`03` §4.2).
- Pole target: forward projection with sign by role (`03` §7.4).
- Surface cells: ART pattern sampling at surface metric with per-copy phase (`04` §2, §4.2).
- Extremity geometry: primitive tables (`04` §5.2).
- Readability: thickness in pixels (`08` §4).

## 10. State transitions

GRM has no state. The only state transitions are the SYN generator edits of `09` §2 and the job of `02` §4,
which SYN runs. A failed edit leaves the instance unchanged (`09` REQ-GRM-141).

## 11. Mathematical semantics

Rest transforms: `T_child = T_P · Translate(t·L_P + o) · Rot_X(splay) · Rot_Z(bend)` (`01` §3.1).
Mirror: left copies negate `o.z` and `splay` (`01` §3.2). Smoothstep profile interpolation (`02` §2.3).
Skin raw weights and normalization (`03` §4.2). Pole direction (`03` §7.4). Surface metric and phase
(`04` §2.2, §4.2). All angles in degrees become radians by one division and one multiplication (`01` §5.2).

## 12. Invariants

`INV-GRM-001` chain connectivity; `INV-GRM-002` parents precede children; `INV-GRM-003` keys identify
copies; `INV-GRM-004` artifacts are complete or absent; `INV-GRM-005` stage records match inputs;
`INV-GRM-006` skin influence bound; `INV-GRM-007` IK chains are ancestor chains; `INV-GRM-008` cells
partition the surface; `INV-GRM-009` mammal templates use fixed keys; `INV-GRM-010` other families use
fixed keys; `INV-GRM-011` fictional and family plans share the expansion; `INV-GRM-012` limits hold in
every artifact set; `INV-GRM-013` edits are pure.

## 13. Error behaviour

Every error is a `GrmDiagnostic` (`../common.md` §3) with an `err:grm.*` code and a stage (`08` §1, §2). An error
stops the pipeline after its stage and returns no artifact (`02` REQ-GRM-027). Warnings do not stop it
(`08` REQ-GRM-125). Shared codes are defined once in `../common.md` §4 (`08` §2 lists the fauna codes).

## 14. Edge cases

Covered in the files that define them: a `count` of 1 with `Spread::Along` (`01` §1, `06` §3); a chain of
two links without a pole target (`03` §7.4); a foot-less body (`03` §3, tails rule); a leaf with no
extremity (`04` §5.4 contact radius 0); a creature with `leg_pairs = 1` (`06` §3.2); a seed change that
leaves every key unchanged (`02` §5); a plan with no bindings (`04` §2.6); a spine at the depth limit
(`07` §5).

## 15. Resource constraints

`08` §3: 256 copies, 48 appendage copies, depth 11, 16 children per node, 32 copies per spec, 8 links per
chain, 32 bindings, 3 072 cells and 3 138 vertices per Body part, 65 536 vertices and 131 072 triangles per
creature, 256 sockets, 256 colliders, 64 IK chains, 32 contacts.

## 16. Platform considerations

The library is pure Rust in the functional core and has no platform code (`09` §6). Its outputs are
bit-identical on native and wasm32 (`02` REQ-GRM-023, `10` TEST-GRM-030). Transcendental functions come from
`libm` (contracts §10.3).

## 17. Security considerations

Plans may come from MCP clients and the CLI, so they are untrusted input. GRM validates every numeric field
for range and finiteness before any allocation (`08` REQ-GRM-121), rejects unknown header versions before
reading fields (`10` TEST-GRM-004), and performs no I/O, so a plan cannot reach the file system, the
network or the environment. Resource exhaustion is bounded by the limits of §15.

## 18. Interaction behaviour

The user edits a creature through the registered generation panels of UI, `ui:panel.generation_params` (the parameter
form) and `ui:panel.generator_graph` (the generator graph), as listed in `frontend/application-shell/panel-registry.md`.
They issue the SYN commands of `09` §2 and show the inspection data of `09` §4 (the segment tree, the built skeleton and
the built skeleton in `ui:panel.skeleton`, the part geometry in `ui:panel.geometry`, and the diagnostics in
`ui:panel.diagnostics`). A parameter edit is one history step. Readability warnings appear in `ui:panel.diagnostics`. The panel layout is UI's; GRM uses the `ui:panel.*`
ids exactly as the registry gives them (ruling R10.4).

## 19. Testing requirements

`10` defines the layers, the reference inputs (`ref-*`), the negative fixtures (`neg-*`), the random plan
generator (§3), the default-plan snapshot (§4), the subjective rubric (§5) and TEST-GRM-001..098.

## 20. Acceptance criteria

Every requirement of this area has acceptance criteria in its file, each with a criterion, a verification
method and a class. The requirements are REQ-GRM-001..014 (`01`), REQ-GRM-015..019 (`01`), REQ-GRM-020..029
(`02`), REQ-GRM-030..041 (`03`), REQ-GRM-050..058 (`04`), REQ-GRM-070..077 (`05`), REQ-GRM-090..094 (`06`),
REQ-GRM-110..114 (`07`), REQ-GRM-120..126 (`08`) and REQ-GRM-140..144 (`09`). Tests that verify them are
listed in `10` §6.

---

## Decisions

ADR-0280 to ADR-0288 (`../../../decisions/`), listed in `decisions/README.md` once that file is updated by its
owner.
