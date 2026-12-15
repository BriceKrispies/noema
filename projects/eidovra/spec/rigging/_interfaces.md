# RIG interfaces

Owner: RIG. This file lists what RIG needs from other areas (**Consumes**), what RIG provides
(**Provides**), and contract issues (**Contract issues**). It does not specify other areas' types; they are
referenced by their owners' names. Index: [index.md](index.md).

## Consumes

| Owner | Name | What RIG needs |
|---|---|---|
| GEO | `Transform`, `Affine3` (with `compose`, `inverse`, `transform_point`, `transform_dir`), `Vec3`, `Quat`, `Mat3` | Exact types and operations. RIG relies on `Affine3::inverse` for rigid transforms and uses GEO's own `f64` types only (rulings-r1 R1.3). |
| GEO | `Mesh3` (`positions`, `triangles`, `parts`, `corner_uv`) and the node's `Geometry` payload | Vertex positions in node-local space, edge graph through triangles (generation.md §2.3, §3.1), the `PartId` grouping used by the rigid-part rule (pixels-validation.md §1.3). |
| GEO | `VertexMap` with the rule of REQ-GEO-038, and the level chain `level_maps` of a subdivision (subdivision.md; AC-GEO-054.2, AC-GEO-054.3: composed parents at most `2^levels`, `MAX_SUBDIVIDE_LEVELS` = 4) | The topology merge of skinning.md §5, applied over the composed chain (ADR-0567). |
| GEO | `MAX_MESH_TRIANGLES` | Bounds the mesh input of an automatic-weights job (generation.md §3.3). |
| GEO | `GEO_EPS_POS` (1e-9 m), `GEO_EPS_UNIT` (1e-12), `GEO_EPS_WEIGHT` (1e-12), `GEO_EPS_DIR` (1e-12), `GEO_EPS_SCALE`, `GEO_COORD_LIMIT` (1e6 m), `SHAPE_DIM_MAX` (1e4 m), `MAX_MESH_VERTICES` (1 048 576) | Numeric values named by RIG in data-structures.md §1. |
| DATA | `Id<T>`, `Id<Document>` and the prefix table: `bon`, `sck` | Entity ids of RIG types (ADR-0200, prefixes.md). `IkChain` and `ContactPoint` have no id (keyed by `RigName`, ik.md §1; DEF-RIG-R11-321 resolution). `Id<Document>` is the routing field of every command payload (rulings-r1 R3.6; commands.md §1.7). |
| DATA | `Asset`, `Node`, `Component` and its keys `Skeleton`, `Skin`, `Sockets`, `Colliders` | Storage of RIG payloads (components.md §1 and §2). |
| DATA | `Component::Skeleton(Skeleton)`, `Component::Skin(SkinWeights)`, `Component::Sockets(OrdMap<Id<Socket>, Socket>)` | The storage form of RIG types. |
| DATA | INV-DATA-016: at most one Skeleton per asset; Skin requires a Skeleton in the asset and a Geometry on the node | Cross-component rules RIG's commands rely on (commands.md `cmd:rig.generate_skeleton`, `cmd:skin.set_weights`). |
| DATA | References R08 (skin bones, Reject), R09 (sockets' bones, Reject), R10 (colliders' bones, Reject), R23 (bone parent, Cascade on the subtree) | Deletion rules of `cmd:bone.remove` and `err:bone.in_use`. |
| DATA | `validate.asset` calls each owner's validator and reports issues under the owner's rule ids | RIG's V01 to V16 and warnings are reported this way (pixels-validation.md §2, §4). |
| DATA | Authored-id allocation from `id_counters` for the command's replica (ADR-0201) | New bone, chain, socket and contact ids. |
| DATA | `component.add`, `component.remove` | Adding and removing `Skeleton`, `Skin`, `Sockets` components as a whole. |
| DATA | `asset.duplicate` remap rules (references.md §3, §4) | Bones and sockets keep their relationships on duplication. |
| DATA | Derived-id rule (contracts §6.3) and `DerivationKey` | Ids of generator output (generation.md §1.2, ADR-0560). |
| ARCH | `Command` variants `Rig`, `Bone`, `Ik`, `Skin`, `Socket`, `Pose` and the mechanical name mapping (commands.md §1.1) | Dispatch of RIG commands. |
| ARCH | `CommandError`, `ErrorCode` (ADR-0104), `ErrorDetails`, `DetailValue`, `PathSegment` | Error values of commands.md §6; `RigError` maps onto them. |
| ARCH | `QueryRequest`, `QueryResult`, `QueryError` | Query dispatch for `qry:rig.*`, `qry:skin.*`, `qry:pose.*`. |
| ARCH | `Effect::Job(JobRequest)` with a `JobKind` variant `RigAutoWeights` (input: canonical bytes of the mesh, skeleton bind pose and bones, with their `ContentHash`; output: canonical bytes of `SkinWeights`) | Automatic weights at or above `RIG_JOB_VERTEX_THRESHOLD` (commands.md `cmd:skin.auto_weights`). Ruled R2.7 (variant listed). |
| ARCH | Per-document session field `pose_edit: Option<PoseEdit>` (RIG type; one per open document, commands.md section 4.6 (one-skeleton rule)) | Session storage of the pose being edited (data-structures.md §5.4). Ruled R4.1 (ARCH adds the field). |
| ARCH | Session is not persisted and not undoable | The session pose is never encoded. |
| ARCH | `cmd:txn.apply` atomicity and flat transactions (ADR-0101) | `skin.remap_vertices` in the same transaction as a GEO topology command (ADR-0308). |
| PER | One revision per successful top-level command; `txn.apply` is one undo step | Undo granularity of commands.md §1.3. |
| ANI | `Clip`, `TimeUs`, the key commands that store values, and the sampling of channels into `Pose` values | Poses become animation keys by the caller's transaction (commands.md §4.6). ANI's channel targets name bones (references R07). |
| ANI | Channel sampling produces, per bone, a `BonePose` (rotation and bone-local translation); ANI never produces scale for bones | Input to transform-fk.md §5 E1. ANI must not write scale into bone channels. |
| ANI | Retarget rule of `clip.retarget` (retarget-onion-playback.md §1.1) | RIG's rotation rule of retarget-locomotion.md §2.1 is the same rule. ANI applies RIG's `RetargetMap` and its `rest_delta`, and adopts the translation rule of §2.1 (ruled R6.8; CI-RIG-06). |
| PHY | `Collider` with its local frame and bone or node reference (R10), and the `Colliders` component | Collision proxies of pixels-validation.md §5. |
| PHY | Cone-twist mapping of a `Ball` joint (data-structures.md §3.4): the cone-twist parameters are the ball's `swing_y`, `swing_z`, `twist_min`, `twist_max` | Ragdoll constraints follow the bone's joint limit. Ruled R6.8: PHY adopts this mapping (CI-RIG-04). |
| PHY | `SimRecording` (deformation by recorded vertex positions) | Applied by REN after skinning (rendering pipeline S1); RIG does not interpret it. |
| REN | Object-origin snapping once per render from the rest-pose origin (projection.md §6, REQ-REN-004) | The root rest head rule V13 (pixels-validation.md §1.2). |
| REN | Surface anchors and band hysteresis (rasterization.md §4.4; ADR-0415) | The anti-jitter rule of pixels-validation.md §1.4. |
| REN | Pipeline stage S1 consumes the palette and world transforms (pipeline.md §4) | `Evaluation` (commands.md §2). |
| GRM | Production of a `SkeletonPlan` (RIG type, generation.md §1.1) from a creature's articulation | Plan skeletons. **Request:** GRM supplies `PlanLimb.pole` as the bend-plane point of its pole formula (fauna grammar, `03-articulation.md` §7.4), and does not supply `forward` or `up` (CI-RIG-03). **Request, DEF-GRM-R2-191 (accepted):** GRM supplies `PlanJoint.contact_radius` (the `r_c` of `04` §5.4 for a `Foot` joint, 0 otherwise); RIG stores it as `ContactPoint.radius`, separate from the threshold (generation.md §1.2 step 4, ADR-0566). |
| SYN | Generator output of skeleton components in the effective tree, with provenance `Generated` (DATA components.md §3) | Generated skeletons and skins are never stored (ADR-0206, ADR-0560); RIG's functions are applied to the generated effective tree by SYN. |
| SYN | Derived ids from `DerivationKey` (contracts §6.3) | The ids of generated bones, chains and contacts (generation.md §1.2). |
| EXP | File layouts for palette, inverse bind and weights (skinning.md §7) | Export of skinned assets. EXP writes RIG's values in RIG's export order (data-structures §4.3). `JointLimit` values are radians (data-structures §3.2; ruled R6.8). |
| VER | Named seeds and `StreamKey` derivation (contracts §12; tests.md §1.1) | Reproducible generated inputs for every RIG test. |
| VER | Replay harness across native x86-64, native aarch64 and wasm32; reference scenes `rig-ref-walk`, `rig-ref-trot`, `rig-verify-20` (tests.md §1.3) | Tests TEST-RIG-005, 010, 016, 017 and the scenes of TEST-RIG-019, 020. |
| PERF | Budgets for skinning, gait sampling, automatic weights and the job threshold (`RIG_JOB_VERTEX_THRESHOLD`, which applies to automatic weights only, ADR-0564) | Performance rules over RIG functions. The unit of `RigAutoWeights` is one vertex-bone pair and its count is generation.md §3.3 (ADR-1070, ADR-0567). Automatic weights admit at most `RIG_AUTO_WEIGHT_MAX_VERTICES` = 262 144 vertices, so the reference workload `WL-RIG-AUTO` must use that count (DEF-PERF-R3-401). |
| UI | Panel and control identifiers (`ui:panel.*`, `ui:menu.*`) for the inspector, pose editor, IK panel and skin panel | `Surfaces` fields of commands.md §4. RIG names no UI identifiers. The keep-skin-fixed control maps to `keep_skin_fixed` of `cmd:bone.update` only; `cmd:rig.set_bind_pose` has no such field and refuses on a skinned skeleton (ADR-0564). `cmd:rig.generate_skeleton` refuses an existing skeleton and has no root choice. RIG provides no sibling reordering: sibling order is not stored (data-structures §4.3). |
| MCP | Tool name generation from command ids (ADR-0010; `<ns>_<verb>`) | MCP names of commands.md §1.1. |
| AUTO | CLI generation (`eidovra <ns> <verb>` with hyphens) | CLI forms of commands.md §1.1. |

## Provides

| Consumer | RIG identifier | What is provided |
|---|---|---|
| All areas | `type:Skeleton`, `type:Bone`, `type:BoneId` (alias of `Id<Bone>`), `type:JointLimit`, `type:Pose`, `type:BonePose`, `type:IkTargetState`, `type:SkinWeights`, `type:SkinInfluence`, `type:IkChain`, `type:IkTarget`, `type:PoleTarget`, `type:Socket`, `type:ContactPoint`, `type:RigName`, `type:BoneSide`, `type:BoneRole`, `type:HingeAxis`, `type:PoseEdit` | The value types of data-structures.md and ik.md. |
| ANI | `type:RetargetMap` with `new(source, source_node, destination, destination_node)`, `map_bone`, `map_node`, `map_chain`, `rest_delta`, `scale` (retarget-locomotion.md §1.2) | `clip.retarget`. Oriented source → destination. `map_chain` returns `None` for an unpaired chain. |
| ANI | `rest_value(skeleton, bone) -> Option<BonePose>` (retarget-locomotion.md §1.4) | Rest value of a bone target, used by the rest map `Rest(asset)`. Ruled R6.8: ANI adopts this signature as an adapter over its state (CI-RIG-06). |
| ANI | `solve_ik(skeleton, pose) -> Result<SolvedPose, RigError>` (commands.md §2; transform-fk.md §5) | IK post-process (class 4). RIG writes no keys. Ruled R6.8: ANI adopts this signature as an adapter over its state (CI-RIG-06). |
| REN | `Evaluation` (commands.md §2): posed world transforms, palette, bone export order, IK reports, limited bones | Pipeline S1 and the rigid-part rule (pixels-validation.md §1.3). |
| REN | `Pose::rest()` (data-structures.md §5) and the rest-pose origin rule (V13) | Anchors for dither and band stability. |
| ANI | `Pose`, `BonePose`, `evaluate` (transform-fk.md §5), the export order of bones (data-structures.md §4.3) | Channel targets are resolved to bones and sampled into `BonePose`. |
| PHY | Bone world transforms `W(b)` (transform-fk.md §2.2), the collider rule (pixels-validation.md §5.1), the `Ball` joint parameters (data-structures.md §3.4) | Bone-attached colliders and cone-twist limits. |
| EXP | Palette and weight layouts (skinning.md §6, §7), inverse bind transforms, export order | Engine export. |
| GRM, SYN | `SkeletonPlan`, `PlanJoint`, `PlanLimb`, `PlanIds`, `build_skeleton` (generation.md §1), `Skeleton::chain` (generation.md §1.3) | Plan skeletons and the joint chain of synthesis. |
| UI | `PoseEdit`, `IkReport`, `Evaluation`, the query results of commands.md §5 (including `qry:pose.limit_status` with `JointLimitStatus`, CI-UI-18), `RigIssue`, `DeformedMesh` | Display and editing of rigs. |
| UI | `RigError` and the `err:` codes of commands.md §6 | Messages for refused commands. |
| MCP, AUTO | The commands and queries of commands.md with their payloads and results | Generated tools and CLI forms. |
| PER | The rule that session commands (`pose.*`) produce no revision | History. |
| VER | TEST-RIG-001 to TEST-RIG-026 and the reference sets of tests.md §1 | Conformance and golden inputs. |
| ANI | `qry:rig.retarget_report`, `BoneConstraint`, `Slot` ordinals | Compatibility verdict before `clip.retarget`; the targets `ConstraintInfluence` and `SlotAttachment` of ADR-1300 (WG-6849) |
| REN | `rig.rasterize_sprite_mesh`, `qry:rig.outfit_resolve` | Pixel-exact sprite mesh deformation (mesh2d.md §4) and the resolved attachments of an asset (outfits.md §3), called when an asset is rendered (requested of REN) |
| DATA | `Component::SpriteMesh`, `Component::Slots`, `Skeleton.constraints`, rules V17 and V18 | Stored RIG data added by WG-6849 (requests file); SkinWeights may index a sprite mesh |
| UI | `ui:panel.anim_constraints`, `anim_mesh`, `anim_weight_paint`, `anim_outfits`, `ui:ws.skeletal_rigging` | Surfaces of the commands added by WG-6849 |

## Contract issues

These are disagreements between contracts.md (or another binding document) and RIG's needs. RIG follows
the contract as written in the meantime, as the document rules require. Each issue asks the owner to
decide.

| ID | Document | Issue | RIG position |
|---|---|---|---|
| CI-RIG-01 | contracts §7.2 (bone-local space) | "+Y the bone's up vector at rest" does not say how the up vector is chosen. | RIG defines it by `R_rest = align_x(direction) ⊗ rot_x(roll)` (transform-fk.md §1.2): the minimal rotation from +X to the bone's direction, followed by the authored roll about the direction. Decision requested: confirm this as the definition of the rest frame. |
| CI-RIG-02 | ARCH `commands.md` §3 and `session` layer (contracts §3) | The session has no field for the pose being edited. | RIG requests the field `SessionState::pose_edit` (Consumes, ARCH). Until ARCH adds it, RIG's `pose.*` commands have no state to act on. Decision requested. |
| CI-RIG-03 | GRM `03-articulation.md` §7.4 and RIG `generation.md` §1.1 | GRM's pole formula needs the creature's facing, which RIG's earlier plan carried as `forward` and `up`. | RIG takes the pole as `PlanLimb.pole: Option<PoleTarget>` verbatim and no longer carries `forward` or `up` (pole_offset is removed). Decision requested from GRM to confirm the field. |
| CI-RIG-04 | PHY (ragdoll cone-twist) | PHY's joint constraint type has no defined mapping from RIG's `Ball` limit. | RIG defines the mapping (data-structures.md §3.4): `Fixed` is locked, `Hinge` is single-axis, `Ball` is cone-twist with the same four parameters, `Free` has none. Decision requested: PHY accepts this mapping. |
| CI-RIG-05 | ARCH `effects-jobs.md` (`JobKind`) | No `JobKind` variant exists for automatic weights. | Request in Consumes: `JobKind::RigAutoWeights`. |
| CI-RIG-06 | ANI `_interfaces.md` lines 32 to 34 and `retarget-onion-playback.md` §1 | (a) ANI's `rest_value(&state, target) -> Option<ChannelValue>` and `solve_ik(&AnimOutput, &state) -> SolvedPose` take ANI's state; RIG defines `rest_value(skeleton, bone)` and `solve_ik(skeleton, pose)`. (b) ANI's translation rule for retargeting omits the rotation `conj(δ)` that RIG's rule of retarget-locomotion.md §2.1 applies. | RIG keeps its signatures, which are pure over values, and its translation rule, which is the only one that keeps a translated root in the destination rest frame. Decision requested: ANI adopts RIG's signatures as adapters over its state, and its translation rule as in retarget-locomotion.md §2.1. The ANI rotation rule already agrees. |
| CI-RIG-07 | contracts §9.2 (RIG type list) | `BoneId` is listed as a RIG type. DATA's prefix table says `Id<Bone>` is the only bone id type. | RIG defines `BoneId` only as the alias `type alias BoneId = Id<Bone>` (data-structures.md §4). This is consistent with both; no change requested. |
| CI-RIG-08 | ADR-0308 (Mesh3 carries no skin) and contracts §3 (`Skin` component) | Fresh vertices after a topology edit need a rule for their initial influences; GEO gives an empty origin only. | RIG defines the rule (skinning.md §5): the nearest bone of the bind pose by Euclidean distance to the closed bone segment, weight 1. Decision: confirm that RIG owns this rule. |

### Round-2 status of the contract issues

The principal's rulings of round 2 (rulings-r1.md) decide the issues above. The position of each row below is
RIG's position as written, now in force.

| ID | Status | Ruling or resolution |
|---|---|---|
| CI-RIG-01 | Adopted | rulings-r1 R6.8 (RIG is authoritative for the rest frame). The definition is transform-fk.md §1.2. contracts §7.2 reads it through that definition. |
| CI-RIG-02 | Adopted | rulings-r1 R4.1: ARCH adds `SessionState` field `pose_edit`. |
| CI-RIG-03 | Open | Requested from GRM: confirm `PlanLimb.pole` as the bend-plane point and that GRM supplies no `forward` or `up`. |
| CI-RIG-04 | Adopted | rulings-r1 R6.8: PHY adopts the Ball-to-cone-twist mapping of data-structures.md §3.4. |
| CI-RIG-05 | Adopted | rulings-r1 R2.7: `JobKind::RigAutoWeights` is listed. |
| CI-RIG-06 | Adopted | rulings-r1 R6.8: ANI adopts RIG's adapter signatures (`rest_value`, `solve_ik`) and the translation rule of retarget-locomotion.md §2.1. Raised to ANI (see the new deficiencies of the resolutions file). |
| CI-RIG-07 | Resolved | `BoneId` is the alias `Id<Bone>` (data-structures.md §4.1). |
| CI-RIG-08 | Adopted | rulings-r1 R6.8: RIG owns the fresh-vertex rule (skinning.md §5). Round 3 (DEF-RIG-R2-250): the fresh-vertex merge composes the `level_maps` chain of a subdivision (AC-GEO-054.2, AC-GEO-054.3, at most `2^levels` composed parents) and applies R6.8 to the composed weights, not to each level's weights; `cmd:skin.remap_vertices` therefore takes the chain (commands.md §4.4, ADR-0567). |

## Interaction with other areas' open decisions

- DATA's `Component::Skin` and RIG's `SkinWeights` are the same type (data-structures.md §7). No second
  representation exists (ADR-0308).
- DATA's `validate.asset` uses rule ids of each owner. RIG's rule ids are V01 to V16 and the warnings of
  pixels-validation.md §4; DATA reports them unchanged.
- The rule that RIG commands which change the vertex count run together with `skin.remap_vertices` is an
  instance of ADR-0308's requirement that RIG and GEO commands share one transaction.
