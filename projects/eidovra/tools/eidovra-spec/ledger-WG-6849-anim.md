# Ledger WG-6849 slice anim: advanced animation, animation painting, timelapse

Slice: brief section 1 (Advanced Animation) and, from section 8, animation painting with automatic frame advancement and drawing timelapse recording and playback. Owned paths: `spec/animation/`, `spec/rigging/`. ADR range 1300 to 1349 (used 1300 to 1309). Requests to other owners are in `requests-WG-6849-anim.md`.

## 1. Owner questions (hard to reverse)

Each question has a default that the spec already uses; the owner can overturn it before the data layout is generated.

| Id | Question | Options | Recommendation (used in the spec) |
|---|---|---|---|
| WG-6849-anim-1 | Where do the frame time map and the per-frame acceptance record of a pixel bake live (saved format and public REN interface)? | (a) fields `time_map` and `accepted_sources` on REN's `RenderBinding`, next to `detached_frames`; (b) a new ANI component `PixelBake` referencing the binding; (c) inside EDIT's pixel entries | (a). One binding is already the unit of render, cache and export; `detached_frames` is the precedent (ADR-1304). |
| WG-6849-anim-2 | Where are saved custom easings stored? | (a) `Libraries.easings` in the project library; (b) per clip; (c) in the user preferences only | (a). Shared by clips, survives export of the project, bounded by `MAX_EASING_PRESETS`. |
| WG-6849-anim-3 | Which audio formats does the project store in version 1? | (a) WAV PCM and float only; (b) also OGG Vorbis and MP3; (c) any, transcoded at import | (a). A decoder for a compressed format is a large dependency and a determinism risk for the waveform pyramid; compressed import can be added by a later ADR. |
| WG-6849-anim-4 | Id prefixes and stored fields that change the saved format: `cin_` (clip instance), `mrk_` (marker), `aud_` (audio asset), `apl_` (audio placement), `tlp_` (timelapse), `bcn_` (bone constraint), `slt_` (slot), `oft_` (skin set); `Clip.instances`, `Clip.markers`, `Clip.audio`, `Skeleton.constraints`, `Component::Slots`, `Component::SpriteMesh`, `Libraries.audio`, `AnimStateMachine.layout`; SkinWeights indexing a sprite mesh | accept as specified / merge `Slots` into `Skeleton` / keep outfits outside the asset | Accept as specified. Each is stored once where its owner's references already point (DATA request). |
| WG-6849-anim-5 | Timelapse export formats | (a) GIF and PNG sequence only; (b) add a video container (MP4 or WebM) | (a). No video encoder in the core; the host may add one later by ADR. Loss (palette limits of GIF) is reported by REQ-ANI-143. |
| WG-6849-anim-6 | Does a timelapse pin its revisions forever, or may PER evict old revisions of a project with a recording? | (a) pins keep revisions until the recording is deleted (storage grows); (b) the recording stores keyframes and deltas as images instead of revision ids | (a). Matches the existing pin table (ADR-0875); a recording shows its pinned storage so the user can delete it. |
| WG-6849-anim-7 | ChannelTarget count: the closed enum grows from 8 to 12 variants (ADR-1300). | accept / express layer and effect animation as component parameters of a new owner | Accept. The enum was designed to be extended by ADR; export reports unsupported targets as loss. |

## 2. Reversible decisions taken (recorded, not asked)

| Decision | Choice |
|---|---|
| Easing as data | Presets write Bezier handles and keys; no new segment kind (ADR-1301) |
| Motion paths | Derived, never stored; edits are key and handle commands (ADR-1302) |
| Audio purity | Core emits audio plans; host plays and chooses the clock (ADR-1303) |
| Corrections | Reuse EDIT pixel overrides; drift is advisory; no silent change (ADR-1304, rules C1 to C8) |
| Paint advance | Pure plan inside the stroke envelope; timelapse stores revision ids (ADR-1305) |
| Constraints | Six kinds, evaluated in E2c before IK; no scale (ADR-1306) |
| Sprite meshes | Nearest-neighbour deterministic rasterisation; no new colours (ADR-1307) |
| Outfits | Slots with never-reused attachment ordinals; fixed resolution precedence (ADR-1308) |
| State graph | Layout stored on the machine, never read by evaluation (ADR-1309) |
| Selection of timeline items | Keys, instances, markers and placements are panel-local focus, not selection targets (see request UI-3) |
| Test blocks | Acceptance criteria are written as `Criterion`/`Verification`/`Class` prose with worked numbers; no formal Noema blocks beyond those already in the area files |
| UI test ids | Frontend ids REQ-UI-1300 to REQ-UI-1361 and TEST-UI-1300 to TEST-UI-1360 are allocated by this slice |

## 3. Coverage of brief section 1

Columns: authoritative spec ids, frontend behaviour id, MCP command or query (tool name is the id with the dot replaced by an underscore), acceptance criterion.

| # | Brief bullet | Spec | Frontend | MCP | Acceptance |
|---|---|---|---|---|---|
| 1 | Traditional frame-by-frame animation | existing `pxl` frames and cels; REQ-ANI-100 (frame sources), REQ-ANI-140 | `ui:panel.timeline` (REQ-UI-400..404), `ui:panel.anim_dopesheet` (REQ-UI-1303) | `cmd:frame.create`, `qry:anim.frame_sources`, `qry:anim.frame_plan` | AC-ANI-100.1, AC-UI-1303.1 |
| 2 | Skeletal rigging and hierarchical bones | REQ-RIG-001.. (data-structures), REQ-RIG-010 | `ui:ws.skeletal_rigging` (REQ-UI-700..), `ui:panel.skeleton` | `cmd:bone.create`, `cmd:rig.generate_skeleton`, `qry:rig.evaluate` | existing AC-RIG-010.x |
| 3 | Bone constraints | REQ-RIG-100, REQ-RIG-101, INV-RIG-004, ADR-1306 | `ui:panel.anim_constraints` (REQ-UI-1320, 1321) | `cmd:bone.constraint_add`, `cmd:bone.constraint_update`, `cmd:bone.constraint_remove`, `qry:bone.constraint_status` | AC-RIG-100.x, AC-RIG-101.x, AC-UI-1320.1 |
| 4 | Forward and inverse kinematics | REQ-RIG-010, REQ-RIG-011 (order E1..E5, E2c added), REQ-RIG-020..022 | `ui:panel.ik_targets`, `ui:ws.skeletal_rigging` (REQ-UI-701) | `cmd:pose.set_bone`, `cmd:pose.set_ik_target`, `cmd:ik.chain_create` | existing AC-RIG-020.x, AC-RIG-101.x |
| 5 | Automatic keyframe interpolation and tweening | REQ-ANI-111, REQ-ANI-113 (auto-key), REQ-ANI-012 | `ui:panel.anim_graph_tools` (REQ-UI-1306) | `cmd:key.tween`, `cmd:anim.set_authoring`, `qry:anim.authoring` | AC-ANI-111.x, AC-UI-1306.1 |
| 6 | Editable animation curves and handles | REQ-ANI-018..021, REQ-ANI-116 | `ui:panel.animation_curves`, `ui:panel.anim_motion_paths` (REQ-UI-1310) | `cmd:key.set_curve`, `cmd:curve.set_tangents`, `cmd:curve.set_path_handle` | existing AC-ANI-019.x, AC-ANI-116.x |
| 7 | Configurable interpolation and easing | REQ-ANI-110, REQ-ANI-112, ADR-1301 | `ui:panel.anim_graph_tools` (REQ-UI-1305) | `cmd:curve.apply_easing`, `cmd:curve.easing_preset_save`, `qry:curve.easing_presets`, `qry:curve.easing_preview` | AC-ANI-110.x, AC-ANI-112.x, AC-UI-1305.1 |
| 8 | Dope sheet and graph editor views | REQ-ANI-100, REQ-ANI-101 (rows from `qry:anim.timeline`) | `ui:panel.anim_dopesheet` (REQ-UI-1300..1303), `ui:panel.animation_curves` | `qry:anim.timeline`, `cmd:key.move`, `cmd:key.insert` | AC-UI-1300.1 to AC-UI-1303.1 |
| 9 | Mesh-based sprite deformation | REQ-RIG-110..112, INV-RIG-005, ADR-1307 | `ui:panel.anim_mesh` (REQ-UI-1325, 1326), `ui:ws.anim_mesh_weights` (REQ-UI-1360) | `cmd:rig.sprite_mesh_generate`, `cmd:rig.sprite_mesh_edit`, `cmd:rig.sprite_mesh_set_source`, `qry:rig.sprite_mesh_deform`, `qry:rig.sprite_mesh_raster` | AC-RIG-110.x to AC-RIG-112.x |
| 10 | Mesh weight painting | REQ-RIG-113, REQ-RIG-114 | `ui:panel.anim_weight_paint` (REQ-UI-1330, 1331) | `cmd:skin.paint_stroke`, `qry:skin.paint_preview`, `cmd:skin.set_locks`, `cmd:skin.smooth_all`, `cmd:skin.mirror_weights`, `cmd:skin.auto_weights` | AC-RIG-113.x, AC-RIG-114.x |
| 11 | Animation blending and transitions | REQ-ANI-026..033, REQ-ANI-039, REQ-ANI-101 (instance weight and blend) | `ui:panel.animation_layers`, `ui:panel.anim_dopesheet` (instance lane) | `cmd:anim.layer_add`, `cmd:anim.layer_set`, `cmd:clip.instance_set` | existing AC-ANI-027.x, AC-ANI-101.x |
| 12 | Animation state machines | REQ-ANI-034..040, REQ-ANI-146, REQ-ANI-147, ADR-1309 | `ui:panel.animation_states`, `ui:panel.anim_state_graph` (REQ-UI-1355, 1356) | `cmd:animstate.set_layout`, `qry:animstate.simulate`, `qry:animstate.describe` | AC-ANI-146.1, AC-ANI-147.1, AC-ANI-147.2 |
| 13 | Timeline events and markers | REQ-ANI-015 (events), REQ-ANI-120 (markers) | `ui:panel.anim_dopesheet` (marker lane) | `cmd:clip.add_event`, `cmd:clip.add_marker`, `cmd:clip.set_marker`, `cmd:clip.remove_marker` | AC-ANI-120.x |
| 14 | Audio tracks with waveform visualisation | REQ-ANI-121, REQ-ANI-122, ADR-1303 | `ui:panel.anim_audio` (REQ-UI-1315), `ui:panel.anim_dopesheet` (audio lanes) | `cmd:clip.audio_import`, `cmd:clip.audio_place`, `qry:clip.waveform`, `qry:clip.audio_onsets` | AC-ANI-121.x, AC-ANI-122.x, AC-ANI-123.x |
| 15 | Audio synchronisation and timeline scrubbing | REQ-ANI-124, REQ-ANI-016 | `ui:panel.anim_audio` (REQ-UI-1316) | `cmd:anim.set_audio`, `qry:anim.audio_plan`, `qry:anim.audio_session` | AC-ANI-124.x, AC-UI-1316.1 |
| 16 | Nested and independently looping animations | REQ-ANI-101, INV-ANI-018, REQ-ANI-011 | `ui:panel.anim_dopesheet` (instance lane) | `cmd:clip.instance_add`, `cmd:clip.instance_set`, `cmd:clip.instance_make_unique` | AC-ANI-101.x |
| 17 | Reusable animation clips | REQ-ANI-001..009, REQ-ANI-101 | `ui:panel.anim_dopesheet`, `ui:panel.asset_browser` | `cmd:clip.create`, `cmd:clip.duplicate`, `qry:clip.list`, `qry:clip.referrers` | existing AC-ANI-00x |
| 18 | Character skins and interchangeable equipment | REQ-RIG-120..122, INV-RIG-006, ADR-1308 | `ui:panel.anim_outfits` (REQ-UI-1335, 1336) | `cmd:rig.slot_create`, `cmd:rig.attachment_add`, `cmd:rig.outfit_create`, `cmd:rig.outfit_set`, `cmd:rig.outfit_preview`, `qry:rig.outfit_resolve`, `qry:rig.outfit_list` | AC-RIG-120.x to AC-RIG-122.x |
| 19 | Editable motion paths | REQ-ANI-115, REQ-ANI-116, ADR-1302 | `ui:panel.anim_motion_paths` (REQ-UI-1310, 1311) | `qry:anim.motion_path`, `cmd:curve.set_path_point`, `cmd:curve.set_path_handle` | AC-ANI-115.x, AC-ANI-116.x |
| 20 | Keyframeable position, rotation, scale | REQ-ANI-102 (`LayerTransform`), model.md `NodeTransform`, `BoneTransform` | `ui:panel.anim_dopesheet` | `cmd:key.insert`, `cmd:clip.add_channel` | AC-ANI-102.x |
| 21 | Keyframeable opacity and visibility | model.md `SpriteLayerProperty` (REQ-ANI-001), REQ-ANI-102 | `ui:panel.anim_dopesheet` | `cmd:key.insert`, `cmd:clip.add_channel` | AC-ANI-001.1, AC-ANI-102.x |
| 22 | Keyframeable effect parameters | REQ-ANI-102 (`EffectParameter`, effects owned by the raster slice, referenced by id) | `ui:panel.anim_dopesheet` (effect groups) | `cmd:clip.add_channel`, `cmd:key.insert` | AC-ANI-102.x |
| 23 | Retargeting between compatible rigs | REQ-ANI-049, REQ-ANI-050, REQ-RIG-050, REQ-RIG-051, REQ-RIG-123 | `ui:panel.anim_outfits` (compatibility row) | `qry:rig.retarget_report`, `qry:rig.retarget_map`, `cmd:clip.retarget`, `cmd:pose.retarget` | AC-RIG-123.1, existing AC-ANI-049.x |
| 24 | Baking procedural, skeletal and interpolated animation into pixel frames | REQ-ANI-130, REQ-ANI-131, ADR-1304 (key bake: REQ-ANI-041..046) | `ui:panel.anim_bake` (REQ-UI-1340) | `cmd:anim.bake_pixels`, `cmd:anim.bake_set_source`, `cmd:anim.rebake`, `qry:anim.bake_list` | AC-ANI-130.x, AC-ANI-131.x |
| 25 | Manual pixel correction without destroying the source | REQ-ANI-131..135 (rules C1 to C8) | `ui:panel.anim_bake` (REQ-UI-1340, 1341) | `qry:anim.correction_status`, `cmd:anim.correction_accept`, `cmd:anim.correction_transfer`, `cmd:anim.correction_promote`, `cmd:anim.bake_remove` | AC-ANI-131.x to AC-ANI-135.x, AC-UI-1340.1, AC-UI-1341.1 |
| 26 | Frame-by-frame and advanced techniques coexist on one timeline | REQ-ANI-100, REQ-ANI-101, REQ-ANI-102, INV-ANI-018, ADR-1300 | `ui:panel.anim_dopesheet` (REQ-UI-1301, 1303) | `qry:anim.timeline`, `qry:anim.frame_sources` | AC-ANI-100.x, AC-UI-1301.1, AC-UI-1303.1 |

## 4. Coverage of brief section 8 (this slice only)

| # | Brief bullet | Spec | Frontend | MCP | Acceptance |
|---|---|---|---|---|---|
| 27 | Animation painting with automatic frame advancement | REQ-ANI-140, ADR-1305 | `ui:panel.anim_paint` (REQ-UI-1345) | `cmd:anim.set_paint_advance`, `cmd:anim.paint_advance_apply`, `qry:anim.paint_advance_plan` | AC-ANI-140.x, AC-UI-1345.1 |
| 28 | Drawing timelapse recording and playback | REQ-ANI-141..143, ADR-1305 | `ui:panel.anim_timelapse` (REQ-UI-1350, 1351) | `cmd:anim.timelapse_start`, `cmd:anim.timelapse_capture`, `cmd:anim.timelapse_stop`, `cmd:anim.timelapse_delete`, `cmd:anim.timelapse_export`, `qry:anim.timelapse_list`, `qry:anim.timelapse_plan`, `qry:anim.timelapse_frame` | AC-ANI-141.x to AC-ANI-143.x, AC-UI-1350.1, AC-UI-1351.1 |

All 28 rows are mapped. No bullet is left without a spec id, a frontend id, an MCP operation and an acceptance criterion.

## 5. How manual pixel corrections survive source changes (statement for the whole spec)

A bake is a render binding of an animated asset into a sprite's derived layer. Manual corrections are EDIT pixel entries anchored to a frame of the binding. A change of the source animation (clip, rig, outfit, constraint, mesh, weights) changes only the rendered content hash; EDIT does not park an entry on a content change. ANI records, per frame, the content hash the artist accepted; a frame whose source hash differs from its accepted hash and which has corrections is reported as Drifted by `qry:anim.correction_status`, never changed. Only the explicit commands accept, transfer, promote, rebake or detach act on corrections, and removing a bake with any correction is refused. Loss on export (timelines, audio, effect channels, constraints, equipment that a format cannot carry) is reported by the EXP loss report; see the requests.

## 6. Residual checks

`python -I tools/specval.py --check` reports no error from files of this slice. The remaining errors are the requirement-total mismatch of `implementation/dependency-graph.md` and the work-package listing of the new requirement ids; both are in files outside this slice and are in the requests file.
