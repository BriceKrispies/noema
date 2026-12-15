# PHY interfaces

Owner: PHY. This file lists what PHY needs from other owners (Consumes), what PHY supplies (Provides), and the contract or
cross-area problems found while writing this area (Contract issues). PHY defines none of the Consumes items.

## Consumes

| Owner | Identifier | What PHY needs |
|---|---|---|
| ARCH | `Command::Physics(PhysicsCommand)`, `Command::Sim(SimCommand)` (`architecture/commands.md` §1) | Dispatch variants for the `physics` and `sim` namespaces. The payload enums are `PhysicsCommand` and `SimCommand` (`commands.md` §1.1). |
| ARCH | `QueryRequest::Physics(PhysicsQuery)`, `QueryRequest::Sim(SimQuery)` (`architecture/queries.md`) | Dispatch of `qry:physics.*` and `qry:sim.*` (`queries.md` §1). |
| ARCH | `CommandReceipt` variants `Physics(PhysicsReceipt)` and `Sim(SimReceipt)` | Receipts of `commands.md` §1.4. **Requested addition**, see Contract issues. |
| ARCH | `CommandError`, `ErrorCode`, `PathSegment`, `QueryError` (contracts §16) | Error envelope; `PhysError` maps to these (`errors.md` §1). |
| ARCH | `Effect::Job(JobRequest)`, `JobKind::SimRun`, `JobId`, `Command::EffectResult` (contracts §14, `effects-jobs.md` §3.2) | Inline versus job execution (`performance.md` §2); replay and bake jobs (`commands.md` `sim.replay`, `sim.bake`). |
| ARCH | `DerivedKind::Simulation` (`incremental-computation.md`) | Derived store kind for recordings and bakes. |
| ARCH | `Command::App(AppCommand::Tick { now })` (`commands.md` §1.1 mapping, E3) | The tick that drives `Running` sandbox playback (`commands.md` `sim.play`). |
| ARCH | `Seed`, `StreamKey`, `Seed::derive`, `draw_unit_f64`, `draw_u64` (contracts §12, `architecture/seeds.md`) | Gust lattice values (`forces-fields.md` §3.1). |
| ARCH | `SessionState.sim: OrdMap<ActorId, SimSession>` (contracts §3, ADR-0148 item 4) | Holds the live simulation, one `SimSession` per actor (`commands.md` §1.3); absence of the actor's entry is Stopped. |
| ARCH | `WAKE_SOURCES`, `TICK_SUBSCRIBERS` (ADR-0116, ADR-0149) | PHY registers the wake source `sim` (`None` while every entry of `SessionState.sim` is Paused or absent) and the tick subscriber `sim` (`commands.md` §1.3). |
| ARCH | `eidovra_math` wrapper: `atan2` (contracts §10.3) | Constraint angles (`constraints.md` §3.3, §3.5, §3.7). `acos` is not used (ADR-0615). |
| ARCH | `ContentHash` hashing facility with a domain string (contracts §6.1, §12) | State hash, recording hash (`determinism.md` §4). |
| GEO | `Vec2`, `Vec3`, `Quat`, `Mat3`, `Transform`, `Aabb3`, `Polyline`, `Mesh3` (`geometry/_interfaces.md` Provides) | All spatial values. PHY uses `Transform` for collider placement and `Polyline` for chain sources. |
| GEO | `Vertex` indexing of `Mesh3` (`geometry/`) | Deformable mesh vertices and triangle edges (`bodies.md` §2). |
| DATA | `Id<Node>`, `Node`, `Id<Asset>`, `Asset`, `Id<Document>`, `Document`, `Id<Project>` | Gates and targets of authored commands. |
| DATA | `Component::PhysicsBody`, `Component::Colliders`, `Component::Constraints`, `ComponentKey::PhysicsBody` (`data-model/components.md`) | Storage of the authored physics data (rule R10, R11 in `data-model/references.md`). |
| DATA | World transforms of nodes (`data-model/asset-node.md` §4, rule of `asset-node.md` line 153) | Rest placement of bodies and colliders at build (`sim-state.md` §4.1). |
| DATA | `ContentHash` (`data-model/_interfaces.md`) | Recording and description hashes. |
| DATA | `err:validate.project_not_open`, `err:asset.not_found`, `err:node.not_found` (`data-model/errors.md`) | Authored command gates. |
| DATA | Reference rules R10 and R11 (`data-model/references.md`) | Collider owners and constraint endpoints; PHY's build rejects dangling ones (`errors.md`). |
| RIG | `Skeleton`, `Bone`, `Id<Bone>`, `JointLimit`, `Pose`, hinge axis per joint | `Articulated` bodies (`bodies.md` §5), chains from bones (`bodies.md` §2), driven roots (`bodies.md` §3.4), hinge limits. The pose is supplied per step as `SetDriverTarget` inputs. |
| RIG | Bone lookup: a `Bone` id that the asset does not contain | PHY reports the constraint form as `err:physics.constraint_endpoint_not_found` and the chain form as `err:physics.invalid_parameter`; RIG's own code is not used. |
| ANI | `TimeUs` (`animation/`), clip and key commands (`anim.*`, `clip.*`, `key.*`) | Insertion of `BakedChannels` into clips (`recording-modes.md` §4.4, ADR-0608). |
| ANI | Channel target model (`ChannelTarget`) | `BakeTarget` mapping to node and bone channels. |
| EDIT | `bake.*` commands (`editor/non-destructive/`, `BakeRequest`) | Materialising derived values into the project on explicit request (contracts §3). |
| ENV | `Scene`, `Id<Scene>`, `scene.not_found` (`environments/`) | `SimScope::Scene` (`commands.md` §1.3). |
| ENV | Scene instance order and world transforms of instances (`environments/`) | Build order of multi-asset scenes (`commands.md` §1.3). |
| ENV | LOD policy choosing the vegetation tier per patch (`environments/`) | Field and hero tiers (`performance.md` §3). |
| ENV | Ground colliders as `Plane` on `Static` owners (`environments/`) | Ground (`colliders.md` §1). |
| ENV | Terrain as a `Heightfield` collider on a `Static` owner: the grid, cell size and world transform (`environments/`, ADR-0614) | Terrain contacts (`colliders.md` §4.4). Not yet in ENV's contract. |
| ENV | Trigger decomposition of volumes into `Trigger` colliders (`environments/`) | Trigger events of `colliders.md` §2 rule 5 and `queries.md` `qry:sim.events`. |
| ENV | Wind zone bounds for the `wind_drag` check (`environments/`) | `sim-state.md` §6.2. The bound `|W|max` must be supplied with each wind field. |
| ENV | Water field extent and cell grid for `WaterParams` (`environments/`) | `models.md` §8 cell order. |
| PER | Revisions and undo of `physics.*` commands (`persistence/`) | `commands.md` §1.2 and REQ-PHY-042. |
| PER | Object store for immutable recordings keyed by content hash, with no revision (`persistence/`) | `recording-modes.md` §2.4, `sim.record_stop`, `sim.load_recording`, REQ-PHY-048. |
| PER | Project pin table `ProjectRoot::pins` of `ObjectRef<BakedChannels>` roots, one non-undoable `Registry` revision per new pin, `err:project.pin_limit`, and release at the first revision that no document references (`persistence/object-model.md` §2, §3.2, REQ-PER-122) | `sim.pin_baked` (`recording-modes.md` §4.5, ADR-0622), REQ-PHY-067. Requested by DEF-PER-R4-540. |
| GRM | Grammar output that uses beam or particle chains refers to `BodyKind::BeamChain` and `BodyKind::ParticleChain` by REQ-PHY-066 (`synthesis/grammars/`) | PHY defines the kinds and their entity sets; GRM-553 references them. Requested by DEF-GRM-R4-541. |
| PER | `err:project.not_found`, `err:document.not_found` | Authored command gates. |
| REN | Consumption of `PositionFrames` for deformation (`rendering/pipeline.md` §4) | `recording-modes.md` §3. REN defines the render-side mapping; PHY defines the frame layout. |
| REN | Field and water preview tolerance and GPU fallback (`rendering/`, ADR-0416) | `recording-modes.md` §6. |
| EXP | `CompiledPackage` embedding of `PhysicalDescription` (`export/`) | `recording-modes.md` §5 and ADR-0609. |
| SEC | Generic capability gate applied to every command (`security/`) | PHY declares no capability (`index.md` §17). |
| MCP | Tool generation from the registry, names `physics_*`, `sim_*` (ADR-0010) | `commands.md` §4. |
| AUTO | CLI parser for `eidovra physics` and `eidovra sim` (`automation/`) | `commands.md` §4 CLI forms. |
| UI | Binding of controls to the commands of `commands.md` §4 (`frontend/`) | UI names the controls. |
| PERF | Reference machine, budget measurement and the `clippy::disallowed_methods` configuration (`performance/`, `platforms/`) | `performance.md` §4 and §5; `determinism.md` §2. |
| VER | Cross-target conformance harness and golden storage (`verification/`) | TEST-PHY-040 to TEST-PHY-044 and AC-PHY-019.1. |
| PLAT | Worker pool on wasm for `SimRun` jobs (`platforms/`, ADR-0005) | Job execution in the browser. |

## Provides

| Identifier | Consumers |
|---|---|
| `PhysicsBody`, `BodyKind` (including `BeamChain` and `ParticleChain`, REQ-PHY-066), `MotionType`, `MassSpec`, `ChainSpec`, `ChainValues` (ADR-0289), `ChainSource`, `RootSpec`, `DeformableSpec`, `PinSpec` | DATA (component payload), EDIT, UI, EXP, GRM |
| `Collider`, `ColliderShape`, `ColliderOwner`, `ColliderRole` | DATA (component payload), EDIT, UI, EXP, GRM |
| `Constraint`, `ConstraintKind`, `ConstraintRef`, `Endpoint`, `EndpointTarget` | DATA (component payload), RIG (joint generation), EXP |
| `PhysicalMaterial` | DATA (embedded), ART (not shared: ART's materials are visual), EXP |
| `ForceField`, `WindField`, `GustSpec` | ENV (scene wind), UI, MCP |
| `DisplacementFieldSpec`, `FieldKind`, `VegetationParams`, `WaterParams` | ENV, REN (preview), UI |
| `SimConfig`, `SimState`, `ParticleState`, `RigidState`, `ConstraintState`, `ColliderState`, `FieldState`, `Diagnostics`, `AppliedForce`, `BodyRef`, `BodyId`, `AnchorRef`, `ColliderId`, `SimColliderEntry` | UI, MCP, tests |
| `SimEvent`, `SimInput`, `TimedInput`, `TimedEvent`, `Checkpoint` | UI, MCP, recording |
| `SimRecording`, `PositionFrames`, `ReplayResult`, `PinBakedArgs` | REN (deformation), UI, AUTO, SCN (brief section 21, the interactive vegetation scenario: tree, bush and grass with wind, a moving character collider and an exported runtime description, all through the commands of `commands.md`) |
| `BakedChannels`, `BakedChannel`, `BakeTarget`, `BakedProperty`, `BakedKey`, `BakedValue`, `BakeSelection` | ANI (insertion), EDIT (materialisation), UI |
| `PhysicalDescription`, `BodyDescription`, `ColliderDescription`, `ConstraintDescription`, `SolverSettings`, `BodySummary` | EXP, AUTO |
| `PhysicsCommand`, `SimCommand`, the argument types of `commands.md` §1.4, `PhysicsReceipt`, `SimReceipt` | ARCH (dispatch), MCP, UI, AUTO |
| `PhysicsQuery`, `SimQuery`, `PhysicsQueryResult`, `SimQueryResult` (`queries.md` §1), and the result types of `queries.md` | ARCH (dispatch), MCP, UI |
| `PhysError` and `err:physics.*`, `err:sim.*` codes (`errors.md`) | every area that reports physics errors |
| `cmd:physics.body_set`, `cmd:physics.body_remove`, `cmd:physics.collider_add`, `cmd:physics.collider_set`, `cmd:physics.collider_remove`, `cmd:physics.constraint_add`, `cmd:physics.constraint_set`, `cmd:physics.constraint_remove` | UI, MCP, CLI, AUTO |
| `cmd:sim.init`, `cmd:sim.stop`, `cmd:sim.play`, `cmd:sim.pause`, `cmd:sim.step`, `cmd:sim.reset`, `cmd:sim.set_config`, `cmd:sim.apply_force`, `cmd:sim.apply_impulse`, `cmd:sim.move_collider`, `cmd:sim.drag_attachment`, `cmd:sim.set_driver`, `cmd:sim.set_force_fields`, `cmd:sim.poke_water`, `cmd:sim.release_forces`, `cmd:sim.record_start`, `cmd:sim.record_stop`, `cmd:sim.replay`, `cmd:sim.bake`, `cmd:sim.pin_baked` | UI, MCP, CLI, AUTO |
| `qry:physics.describe`, `qry:physics.check`, `qry:sim.state`, `qry:sim.bodies`, `qry:sim.body`, `qry:sim.colliders`, `qry:sim.contacts`, `qry:sim.events`, `qry:sim.diagnostics`, `qry:sim.field_sample`, `qry:sim.energy`, `qry:sim.recording_info` | UI, MCP, EXP, AUTO |
| `fn state_hash(&SimState) -> ContentHash` and `fn build_sim`, `fn sim_step`, `fn run_steps`, `fn replay`, `fn bake`, `fn describe` (signatures in `index.md` §8) | ARCH (job registry), tests, VER |
| `ADR-0600` to `ADR-0623` (`spec/decisions/`) | every area that depends on the solver, the time base, or the output modes |

## Contract issues and cross-area requests

Round-3 additions (raised by conv-r3-phy): PHY defines `BodyId` and `AnchorRef` (`sandbox-control.md` §2) as the only body and anchor
identifiers of commands. UI's `ManipulationTarget` and `HitTarget` name bodies by `Id<PhysicsBody>` today, which PHY does not define
(a physics body is per node, `Component::PhysicsBody`); UI must use `BodyId` (new deficiency for UI). `domain/lifecycle.md` §1.2 names
`Id<SimRecording>` and `srn`; PHY's run key is `SimRunKey` (`recording-modes.md` §2.5) and DOM must cite it (new deficiency for DOM).
Wind bounds are `WindField::bounds` (`forces-fields.md` §2 to §4); ENV's wind zone box maps to that field (new deficiency for ENV).
Convex hull, ellipsoid and trigger colliders are `ColliderShape::ConvexHull`, `ColliderShape::Ellipsoid` and `ColliderRole::Trigger`
(`colliders.md` §1, §9); EXP's encodings and ADR-0770 refusals must be revised to use them (new deficiency for EXP).

1. **`CommandReceipt` has no physics variant (ARCH).** `commands.md` §1.4 defines `PhysicsReceipt` and `SimReceipt`. ARCH must add
   `CommandReceipt::Physics(PhysicsReceipt)` and `CommandReceipt::Sim(SimReceipt)` to the receipt enum, or name where receipts of the
   `physics` and `sim` namespaces are carried. Until then, PHY's commands return these values as stated and the mapping is pending.
2. **Prefix table lists `pmt`, `ffd`, `srn` for identified entities (DATA, `data-model/prefixes.md`).** PHY embeds `PhysicalMaterial` and
   `ForceField` as values (no identity), and content-addresses `SimRecording` by hash (no authored id). DATA should mark `pmt`, `ffd` and
   `srn` as not allocated, or PHY would have to introduce identities it does not need.
3. **Shape vocabulary (GEO, `geometry/_interfaces.md` Consumes PHY "collision shapes" as `Shape`).** GEO's `Shape` includes ellipsoid and
   frustum, which have no support function for GJK and EPA, and no closed-form capsule with endpoints. PHY defines its own collision primitive
   set `ColliderShape` (`colliders.md` §1). GEO should stop listing `Shape` as a PHY input; GEO's `Shape` remains the geometry primitive. Both are
   needed and neither replaces the other.
4. **Dihedral and bending constraints use node-level particle indices (DATA R11).** The `Constraint` payload names nodes and bones, not particles.
   PHY resolves them at build. DATA should keep R11 as "node or bone of the same asset" and not add particle references.
5. **`Transform` fields (GEO).** PHY relies on `Transform` being the composition of translation, unit rotation and scale, and on a scale component
   that is not used by collider placement (collider scale is rejected, `colliders.md` §1). GEO's `Transform` must allow it to be ignored for
   colliders; no change is required if GEO documents the rule.
6. **Frame index rule (REN, `rendering/pipeline.md` §4).** REN's `floor(time * step_rate)` is consistent with `PositionFrames` (`recording-modes.md`
   §3.2) only when `stride == 1` and frame 0 is at time 0. REN should state the requirement that deformation sources use stride 1.
7. **`Command::Tick` conversion (contracts §8, ruling R2.5, ARCH E3).** `Command::App(AppCommand::Tick { now })` is a core command, and the
   conversion of its time into steps is core logic. The core computes the owed step count, `steps_owed = f(now, tick_accounted, step_rate)`,
   with the integer accounting of `sandbox-control.md` §1 (ADR-0616), and runs that many steps as an explicit `sim.step { count }`. The count
   is the recorded command, so replays never read a clock. The adapter converts no time and issues no step count. ADR-0613 is superseded on
   that point (the conversion is in the core, not the adapter); its replay rule, that recordings store counts, stays. ARCH confirms that
   `AppCommand::Tick` is dispatched to the core.
8. **ANI track namespace withdrawn.** An earlier draft referred to an ANI track namespace for baked channels. ANI does not define one. Baked
   channels target node and bone channels only (`recording-modes.md` §4.2, `BakeTarget`). ANI should keep the namespace out of its contract.
9. **`JobKind::SimRun` variants (ARCH, contracts §14).** PHY needs `Step`, `Replay` and `Bake` as variants of one job kind with a captured-input
   payload (`sim-jobs.md` §2). ARCH should state whether a job payload may hold by-value state and a recording builder.
10. **Flexible beams and particle chains (GRM-553).** The physical definition of the two chain kinds is PHY's: `BodyKind::BeamChain` and
    `BodyKind::ParticleChain` with their entity sets, validation and constraint kinds (REQ-PHY-066). GRM-553 must reference REQ-PHY-066 instead
    of defining the chains (DEF-GRM-R4-541).
11. **Pinned baked channels (PER).** `sim.pin_baked` (ADR-0622) needs a pin table in `ProjectRoot` and a release rule at revision commit.
    PHY requests both from PER (DEF-PER-R4-540).
12. **Collider identity (UI).** `ColliderId` (`sandbox-control.md` §2.1) is the only collider identifier of commands and queries. UI's viewport
    target names colliders by `Id<Collider>` today, which is not unique across the instances of a scene; UI must use `ColliderId` (DEF-UI-R4-542).
