# Rigging: skeletons, skinning, forward and inverse kinematics, retargeting and locomotion

Owner: RIG (area code `RIG`, ADR ranges 0550–0599 and 1300–1349 (the second added by the expansion of 2026-12-12), requirement numbers in the range 001 to 999).
Governing sources: brief §10 (articulation and inverse kinematics), §12 (the animation system's
skeletal channel), §21 (reference scenarios, creature synthesis and the MCP workflow).
Binding: [../architecture/contracts.md](../architecture/contracts.md), especially §7 (units and spaces),
§9 (namespace ownership), §10 (numerics) and §17 (subsystem rules).

This index covers the 20 sections of the subsystem template of `spec/README.md`, in order. Each section
links to the file that defines it in full.

Files of this area:

| File | Content |
|---|---|
| [data-structures.md](data-structures.md) | Constants, names, sides, bone roles, joint limits, bones, skeletons, poses, sockets, contact points, skin weight storage |
| [transform-fk.md](transform-fk.md) | Rest frames, posed transforms, joint-limit clamping, rest-change bind compensation, evaluation order |
| [ik.md](ik.md) | IK chains, targets, poles, the two-bone solver, the weight blend, FABRIK |
| [skinning.md](skinning.md) | Linear blend skinning, influence invariants, VertexMap merge, export quantization |
| [generation.md](generation.md) | Skeleton from a grammar plan, skeleton from a point chain, farthest-point geodesic skeleton from a mesh, geodesic falloff weights |
| [retarget-locomotion.md](retarget-locomotion.md) | Role-based retargeting, pose transfer, gait specification, validation and simulation, foot-distance step trigger |
| [pixels-validation.md](pixels-validation.md) | Pixel appearance in motion, structural validation rules, anatomical presets, warnings, collision proxies |
| [constraints.md](constraints.md) | Bone constraints and evaluation step E2c; REQ-RIG-100, REQ-RIG-101; INV-RIG-004 (ADR-1306) |
| [mesh2d.md](mesh2d.md) | Sprite meshes, pixel-exact mesh deformation, weight painting; REQ-RIG-110 to REQ-RIG-114; INV-RIG-005 (ADR-1307) |
| [outfits.md](outfits.md) | Slots, attachments, skin sets, equipment, retarget compatibility; REQ-RIG-120 to REQ-RIG-123; INV-RIG-006 (ADR-1308) |
| [commands.md](commands.md) | Commands and queries of `rig`, `bone`, `ik`, `skin`, `socket`, `pose`; shared payloads; errors; routing and size rules |
| [command-criteria.md](command-criteria.md) | Acceptance criteria of the commands and queries (REQ-RIG-080 to REQ-RIG-083) |
| [tests.md](tests.md) | Test requirements, reference sets and agreement with Noema's reference machine |
| [_interfaces.md](_interfaces.md) | What RIG consumes and provides; contract issues |

## 1. Purpose

RIG defines how an asset's parts move. It defines the skeleton (bones, their rest geometry and joint
limits), the bind pose against which skin weights are authored, the evaluation of a pose into world
transforms, forward kinematics, inverse kinematics for chains of bones, skinning by linear blend, the
generation of skeletons and weights, retargeting between skeletons, procedural locomotion for N-legged
bodies, sockets for attachment, and the validation that keeps all of these consistent. Its output is a
set of pure functions over values, and the commands that store those values in an asset.

## 2. Scope

In scope:

- Skeleton structure: bones as a forest, rest geometry, joint limits (hinge, swing-twist ball, fixed, free),
  roles, sides, ordinals and the canonical export order.
- Rest and bind poses, and the pose type that every evaluation consumes.
- Forward kinematics with the exact composition order, joint-limit clamping, IK chains with targets and
  poles, and the evaluation order of all constraints.
- Skin weights: storage, invariants, normalisation, merge through topology changes, export quantization.
- Automatic generation of skeletons from grammar plans and from meshes, and automatic weights.
- Retargeting by role key with proportion scaling, and procedural locomotion for 2 to 8 legs.
- Pixel-appearance rules that RIG owns, validation rules, anatomical presets and warnings, and the
  rigidity of collision proxies that follow bones.
- The commands and queries of the six namespaces, their errors, undo behaviour and surfaces.

Out of scope and owned elsewhere: the geometry of meshes and their `VertexMap` (GEO); rasterization, the
projection and the snapping of object origins (REN); colliders, constraints and the physics solver (PHY);
clips, channels, keyframes and the sampling of channels into poses (ANI); the generative grammars that
produce plans (GRM, SYN); the document and history model (DATA, PER); the file formats of export (EXP).

## 3. Responsibilities

1. Define `Skeleton`, `Bone`, `BoneId` (an alias of `Id<Bone>`), `JointLimit`, `Pose` (with `Pose::rest()`), `SkinWeights`,
   `IkChain`, `IkTarget`, `PoleTarget`, `Socket` and `ContactPoint` (contracts §9.2), and the RIG-owned
   helper types of data-structures.md and the other files.
2. Evaluate skeletons and poses to world transforms and palettes, in the order of transform-fk.md §5.
3. Solve IK chains: two-bone analytic, FABRIK with joint limits.
4. Deform skins by linear blend, and merge skin through topology changes with the `VertexMap` rule.
5. Generate skeletons and automatic weights as pure functions.
6. Retarget poses and generate gait poses as pure functions.
7. Validate every RIG value and state the warnings that do not block a write.
8. Own the `rig.*`, `bone.*`, `ik.*`, `skin.*`, `socket.*` and `pose.*` commands and queries.

## 4. Explicit non-responsibilities

- RIG does not store animation. Poses become document content only through ANI keys, written by the caller.
- RIG does not rasterize, quantize vertices for display, or snap anything except through REN's rules.
- RIG does not define colliders, constraints, physical materials or simulation (PHY).
- RIG does not define file formats or engine-specific encodings beyond the palette and weight layout of
  skinning.md §7 (EXP owns formats).
- RIG does not define dual quaternion skinning, CCD, heat-diffusion weights or a humanoid-only rig.

## 5. Dependencies

| Area | Used for | Reference |
|---|---|---|
| GEO | `Transform`, `Affine3`, `Vec3`, `Quat`, `Mesh3`, `VertexMap`, tolerances `GEO_EPS_*`, `GEO_COORD_LIMIT`, `SHAPE_DIM_MAX` | geometry/ |
| DATA | `Id`, `Node`, `Asset`, the `Skeleton`, `Skin`, `Sockets` components, references R08 to R10 and R23, INV-DATA-016 | data-model/ |
| ANI | `Clip` and key commands that store poses (consumed only through the caller) | `_interfaces.md` |
| PHY | `Collider` and the collider-to-bone rule of §5 of pixels-validation.md | `_interfaces.md` |
| REN | Object-origin snapping, rasterization, surface anchors | rendering/ |
| ARCH | `Command`, `CommandEnvelope`, `Effect::Job`, `JobKind`, `SessionState` field for `PoseEdit`, errors | architecture/ |
| GRM, SYN | `SkeletonPlan` production from articulation | `_interfaces.md` |
| PER | One revision per successful top-level command | persistence/ |
| EXP | Layout of palette and weights in export files | export/ |

## 6. Data structures

Defined in [data-structures.md](data-structures.md) (`RigName`, `BoneSide`, `BoneRole`, `HingeAxis`,
`JointLimit`, `Bone`, `BoneId` (alias of `Id<Bone>`), `Skeleton`, `BonePose`, `IkTargetState`, `Pose` with
`Pose::rest()`, `PoseEdit`, `Socket`, `ContactPoint`, `SkinInfluence`, `SkinWeights`), [transform-fk.md](transform-fk.md)
(`SolvedPose` is defined in [commands.md](commands.md)), [ik.md](ik.md) (`IkChain`, `IkSolver`, `IkTarget`,
`PoleTarget`, `IkReport`), [generation.md](generation.md) (`SkeletonPlan`, `PlanJoint`, `PlanLimb`, `PlanIds`),
[retarget-locomotion.md](retarget-locomotion.md) (`RetargetMap`, `GaitSpec`, `LegPhase`, `GaitPreset`) and
[commands.md](commands.md) (`Evaluation`, `SolvedPose`, `AutoWeightOptions`, `MeshSkeletonOptions`, `SkeletonSource`,
`FieldPatch`, `BonePatch`, `ChainPatch`, `VertexWeights`, `PoseScope`, `DeformedMesh`, `JointLimitStatus`, `RigIssue`, `RigError`);
[generation.md](generation.md) also defines `Skeleton::chain` (§1.3).
Ids are DATA's: `bon_` and `sck_` (ADR-0200). Chains and contact points have no id and are keyed by `RigName` (ik.md §1). Every command payload carries `document: Id<Document>` (rulings-r1 R3.6). Ids of generator output are derived from a
`DerivationKey` (ADR-0560).

Derived structure: the export order of §4.3 of data-structures.md, which is the index space of the
palette and of exported weights.

## 7. Public interfaces

Interfaces are the commands and queries of [commands.md](commands.md) and the pure functions named in
the topic files:

| Function | File | Signature in words |
|---|---|---|
| `Pose::rest()` | data-structures.md §5 | → `Pose` (identity entries, no IK targets) |
| `evaluate` | transform-fk.md §5 | skeleton and pose → `Evaluation` |
| `clamp` | transform-fk.md §3 | rotation and joint limit → rotation |
| `solve_ik` | transform-fk.md §5, ik.md §4, §6 | skeleton and pose → `SolvedPose` (pose with chain rotations, `IkReport`s) |
| `skin_evaluate` | skinning.md §3 | skin, palette, rest vertices → positions and normals |
| `quantize_weights` | skinning.md §6 | normalised influences → `u8` indices and `u16` weights |
| `build_skeleton` | generation.md §1.2 | plan and `PlanIds` → skeleton |
| `skeleton_from_mesh` | generation.md §2.3 | mesh and `MeshSkeletonOptions` → skeleton |
| `auto_weights` | generation.md §3 | mesh, skeleton, bind pose → `SkinWeights` |
| `RetargetMap::new`, `map_bone`, `map_node`, `map_chain`, `rest_delta`, `scale` | retarget-locomotion.md §1.2 | source and destination skeletons → map |
| `retarget_pose` | retarget-locomotion.md §2.1 | map and source pose → pose |
| `rest_value` | retarget-locomotion.md §1.4 | skeleton and bone → `BonePose` |
| `gait_pose` | retarget-locomotion.md §4 | gait spec and step → pose |
| `validate` (the rules of qry:rig.validate) | pixels-validation.md §2 | skeleton, skin and sockets → `RigIssue` list |

## 8. Functional transformations

All functions are pure (contracts §2). Each takes values and returns values. None reads state, a clock, a
random source, a file or the network. Each command is a transition that calls one of these functions and
stores the result.

- Evaluation is a sequence of steps E1 to E5 (transform-fk.md §5).
- Skinning is a fold over the influence list in export order (skinning.md §3).
- Generation runs in a fixed order over ids and indices (generation.md).

## 9. Algorithms

| Algorithm | Where | Choice and rationale |
|---|---|---|
| Forward kinematics, parent-first recurrence | transform-fk.md §2 | Exact composition order; rigid transforms only (ADR-0555) |
| Swing-twist decomposition and elliptical swing clamp | transform-fk.md §3.3 | Ellipse in angle space with half-angles ≤ 1.5 rad; domain d.x > 0 with identity fallback (ADR-0552, ADR-0561) |
| Analytic two-bone IK with pole plane | ik.md §4 | Closed form; reach clamp; pole fallback; elbow must be Free (ADR-0551, ADR-0561) |
| FABRIK with carried roll and pole axis rotation | ik.md §6 | Iterative, bounded, deterministic (ADR-0551, ADR-0561) |
| Linear blend skinning | skinning.md §3 | Only deformation in version 1 (ADR-0550) |
| Largest-remainder quantization to 65 535 | skinning.md §6 | Exact integer sum per vertex (ADR-0558) |
| Farthest-point geodesic skeleton | generation.md §2 | Dijkstra with index ties; cyclic Jacobi axis; bounded joints; every bone parent a joint (ADR-0559, ADR-0565) |
| Geodesic falloff weights | generation.md §3 | Shifted log-scale weights; no linear solve (ADR-0553) |
| Bind compensation on rest change | transform-fk.md §6 | Exact rigid solve; bind world preserved (ADR-0554) |
| Gait by fixed-step integration from step 0 | retarget-locomotion.md §4 | Pure and periodic; step trigger by foot distance; bounded step and inline bounded cost (ADR-0556, ADR-0562, ADR-0564) |
| Linear blend skinning as the only method, rejected alternatives | skinning.md §1 | Recorded in ADR-0550 |
| Mesh and plan ids by derivation | generation.md §1.2 | DerivationKey with a derivation root, no stored generator output (ADR-0560, ADR-0565) |
| Single root and root origin | pixels-validation.md §2 | Exactly one root at the node origin (ADR-0563) |

## 10. State transitions

Document state changes only through the commands of commands.md. Each command reads the asset, applies a
pure function from section 7, and writes the result as one revision. The session's `PoseEdit` changes
through `pose.*` commands only and is never persisted (data-structures.md §5.4). A query changes nothing
(REQ-RIG-081).

Lifecycle of a skeleton within an asset:

1. Absent. `rig.generate_skeleton` or the caller's `component.add` with a `Skeleton` value makes it present.
2. Present and unskinned. Bones, chains and contacts are edited by their commands.
3. Present and skinned. `skin.auto_weights` or `skin.set_weights` add a `Skin`; rest changes then require
   `keep_skin_fixed` (REQ-RIG-013), and topology edits require `skin.remap_vertices` in the same
   transaction (REQ-RIG-033).
4. Removed by DATA's component command, which is refused while a Skin, Sockets or Colliders reference
   the skeleton (DATA rule R08 to R10 through `Component` rules).

## 11. Mathematical semantics

- Quaternions are unit, `(x, y, z, w)`, with Hamilton product and the conventions of transform-fk.md §1.1.
- Rotations act as `q v q*`. Transforms are rigid: rotation and translation, no scale.
- Angles are radians. Lengths are metres. Simulation time is `step / step_rate`.
- Joint limits are constraints on the pose rotation `r` in the bone's rest frame.
- The palette is `M(b) = W(b) ∘ inverse(B(b))`, with `B` the bind world transform.
- Skin: `x' = Σ w_i M_i x`; normals by `Σ w_i R_i n`, normalised.
- Two-bone solution: the law of cosines for the elbow angle; the pole fixes the bend plane.
- FABRIK: alternating backward and forward passes on joint positions, with link lengths preserved.
- Geodesic falloff: `w ∝ exp(−(g/σ)²)` with `g` the Dijkstra distance to the bone segment, evaluated in shifted log scale (generation.md §3.1).

## 12. Invariants

| Id | Statement | File |
|---|---|---|
| INV-RIG-001 | Evaluated world transforms are rigid. | transform-fk.md §7 |
| INV-RIG-002 | Evaluated poses satisfy every joint limit. | transform-fk.md §7 |
| INV-RIG-003 | Every skin vertex has 1 to 4 distinct influences, sorted by `Id<Bone>`, summing to 1. | skinning.md §4 |

Structural invariants of skeletons are REQ-RIG-001 and REQ-RIG-002; chain invariants are REQ-RIG-023 (rules C1 to C8).

## 13. Error behaviour

Every error is a `CommandError` (ARCH contracts §16) with a code from the table in commands.md §6. Errors
are values: a command that fails returns the error and the unchanged state (REQ-RIG-080). Queries return
their error without effects. Non-fatal findings are warnings in `qry:rig.validate` and never block a write
(REQ-RIG-072, AC-RIG-072.2). No RIG code panics on input (contracts §16). Purity, totality and the absence of hidden state of the RIG functions are
checked by Noema's kernel and audit, as the core of the specification is Noema definitions (ADR-0015); the
acceptance criteria of this area check behaviour, not those properties.

## 14. Edge cases

The edge cases are stated with their behaviour where each function is defined: singular two-bone
configurations (ik.md §4.4, §8), targets at the root joint (ik.md §8), FABRIK stretch (ik.md §6.2), zero-
height skeletons in retargeting (retarget-locomotion.md §1.3), disconnected meshes in automatic weights
(generation.md §3.1, distances are Euclidean-initialised), rest changes on skinned skeletons
(transform-fk.md §6), and fresh vertices after topology edits (skinning.md §5).

## 15. Resource constraints

| Resource | Limit | Source |
|---|---|---|
| Bones per skeleton | 256 | data-structures.md §1 |
| IK chains; links per chain | 64; 32 | data-structures.md §1 |
| Contacts per skeleton; sockets per asset | 32; 256 | data-structures.md §1 |
| Influences per vertex | 4 | data-structures.md §1 |
| FABRIK iterations | default 64, maximum 256 | data-structures.md §1 |
| Auto weights: bones; vertices | 64; 262 144 | generation.md §3.2 |
| Skeleton from mesh: joints | 2 to 64 | generation.md §2.2 |
| Gait legs; cycle steps | 2 to 8; 8 to 65 536 | retarget-locomotion.md §3.1 |
| Vertices above which work is a job | 4096 | skinning.md §9 |
| Raw skin influences per vertex | 32 | data-structures.md §1 |
| Gait step bound | 1 048 576 | retarget-locomotion.md §4.4 |
| Raw influences per `skin.set_weights` | 131 072 | commands.md §3, data-structures.md §1 |
| Canonical size of one command | 4 MiB | commands.md §1.8 (rulings-r1 R2.11) |
| Auto weights vertex limit | 262 144 | generation.md §3.2 |

Cost is stated per function: forward kinematics `O(B)`, one chain solve `O(1)` (two-bone) or `O(n · it)`
(FABRIK), skinning `O(4V)`, automatic weights `O(B · (V log V + E))`.

## 16. Platform considerations

All RIG arithmetic is `f64`, with transcendentals from the elementary functions of contracts §10 rule 3 (Noema definitions, ADR-0015). The solvers, skinning,
generation and gait are bit-identical on native x86-64, native aarch64 and wasm32, verified by replay tests
(TEST-RIG-005, TEST-RIG-010, TEST-RIG-017), and against Noema's reference machine (ADR-0015). Evaluation is `f64` on
the CPU before the quantization boundary of ADR-0016, which REN applies; RIG outputs are never quantized. No RIG
function requires threads: automatic weights above the vertex threshold are an `Effect::Job` (ADR-0005, ADR-0564).
Browser builds run the same functions in workers.

## 17. Security considerations

- All inputs are validated at the command boundary: finiteness, grammars, id membership, count and range
  limits (commands.md §3 and §6). Unknown fields are rejected (ARCH commands §2 rule J3).
- RIG reads no files and no network; it has no ambient authority (contracts §2 rule 5).
- Names are restricted to the `RigName` grammar, so they cannot carry paths or markup into exports.
- Limits bound every loop: FABRIK iterations, Dijkstra over bounded meshes, gait steps by the cycle bound.

## 18. Interaction behaviour

Interaction is defined by surfaces (commands.md §1.1). The inspector edits bones, limits, chains, contacts,
sockets and weights; the pose editor edits the session `PoseEdit` with `pose.set_bone` and
`pose.set_ik_target`, and updates the displayed evaluation from `qry:rig.evaluate`. Dragging a handle issues
one session command per change, which is not undoable and does not create a revision. Undo of a skeleton
edit is one step per command (REQ-RIG-080). The UI never computes IK or skinning itself; it issues commands
and displays query results (contracts §2 rule 9).

## 19. Testing requirements

[tests.md](tests.md) defines TEST-RIG-001 to TEST-RIG-026 over the reference sets `rig-rand-skel`,
`rig-rand-chain`, `rig-rand-mesh`, `rig-ref-walk`, `rig-ref-trot` and `rig-verify-20`, with named seeds
(tests.md §1.1). Replay tests run on the three platforms of contracts §10.

## 20. Acceptance criteria

The acceptance criteria are defined with their requirements in the topic files. The requirements of this
area are:

- Structure and geometry: REQ-RIG-001, REQ-RIG-002, REQ-RIG-003, REQ-RIG-004, REQ-RIG-005, REQ-RIG-006,
  REQ-RIG-007.
- Evaluation: REQ-RIG-010, REQ-RIG-011, REQ-RIG-012, REQ-RIG-013.
- IK: REQ-RIG-020, REQ-RIG-021, REQ-RIG-022, REQ-RIG-023.
- Skinning: REQ-RIG-030, REQ-RIG-031, REQ-RIG-032, REQ-RIG-033.
- Generation: REQ-RIG-040, REQ-RIG-041, REQ-RIG-042 (including `Skeleton::chain`, AC-RIG-040.5).
- Retargeting and locomotion: REQ-RIG-050, REQ-RIG-051, REQ-RIG-060, REQ-RIG-061, REQ-RIG-062, REQ-RIG-063, REQ-RIG-064.
- Gait validation and step bound: REQ-RIG-063.
- Pixels, validation, anatomy and collision: REQ-RIG-070, REQ-RIG-071, REQ-RIG-072, REQ-RIG-073,
  REQ-RIG-074.
- Commands and queries (in [command-criteria.md](command-criteria.md)): REQ-RIG-080, REQ-RIG-081, REQ-RIG-082, REQ-RIG-083.
- Invariants: INV-RIG-001, INV-RIG-002, INV-RIG-003.

Scenario coverage: the creature synthesis scenario (brief §21) uses REQ-RIG-040, REQ-RIG-042, REQ-RIG-020,
REQ-RIG-060 and the commands of commands.md; the MCP workflow uses REQ-RIG-072 and REQ-RIG-081.
The criteria of REQ-RIG-083 (AC-RIG-083.1 to .22) give each command and query an observable result.

## Terms

- **Bone rest pose** (`term:rest-pose`): The pose in which every bone has its authored rest local transform,
  `Pose::rest()`. Bones are at rest; joint rotations are identity.
- **Bind pose** (`term:bind-pose`): The pose in which a skin's rest vertex positions are authored. Inverse bind
  transforms are derived from it (skinning.md §2).
- **Joint limit** (`term:joint-limit`): The closed set of rotations a bone may take relative to its rest frame,
  as one of Fixed, Hinge, Ball (swing-twist) or Free.
- **Socket** (`term:socket`): A rigid attachment frame on a bone, used to attach another asset or an effect.
- **Rig contact point** (`term:rig-contact-point`): A point on a bone that touches the ground when its IK chain is
  planted; it drives foot placement and step timing. Renamed from `term:contact-point` so that it does not collide
  with the fauna grammar's contact point (`term:contact-point`, GRM).
- **Export index** (`term:export-index`): The position of a bone in the canonical export order of its skeleton
  (data-structures.md §4.3); the index space of palettes and exported weights.

## Testing requirements

Section 19 above, and [tests.md](tests.md).
