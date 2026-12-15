# Requests WG-6849 slice anim

Changes needed outside `spec/animation/` and `spec/rigging/`. Each item gives the file, what to change and why.

## DATA (`spec/data-model/`)

| Id | File | Change | Why |
|---|---|---|---|
| D-1 | `data-model/identifiers.md` | Add id prefixes `cin_` (`Id<ClipInstance>`), `mrk_` (`Id<TimelineMarker>`), `aud_` (`Id<AudioAsset>`), `apl_` (`Id<AudioPlacement>`), `tlp_` (`Id<Timelapse>`), `bcn_` (`Id<BoneConstraint>`), `slt_` (`Id<Slot>`), `oft_` (`Id<SkinSet>`) | The new entities have stable ids (WG-6849-anim-4) |
| D-2 | `data-model/` component table | Add `Component::SpriteMesh(SpriteMesh)` and `Component::Slots(Slots)` (rigging/mesh2d.md §2, outfits.md §2); a node carries a `SpriteMesh` or a skinned `Geometry` mesh, not both | Stored RIG data |
| D-3 | `data-model/` skeleton data | `Skeleton.constraints: OrdMap<Id<BoneConstraint>, BoneConstraint>` (constraints.md) | Stored RIG data |
| D-4 | `data-model/` library | `Libraries.audio` (content-addressed audio assets, aud_) and `Libraries.easings` (named easings, WG-6849-anim-2); `Document::timelapses` (ids and pinned revisions, no pixels) | ANI stores references only |
| D-5 | `data-model/references.md` | Rows with policy Reject: placement to audio asset; clip instance to clip; slot to socket; attachment to node or asset; skin set include and assign to slots; channel target to layer, effect, slot and constraint; sprite mesh source to sprite, layer, frame | Deletion refused with referrers |
| D-6 | `data-model/` validation | RIG rules V17 and V18 (pixels-validation.md §2) and ANI instance acyclicity (INV-ANI-018) are reported by `qry:validate.asset` | Same report path as V01 to V16 |
| D-7 | `rigging` skin vertex rule | `SkinWeights::vertices` count equals the vertex count of the node's `SpriteMesh` when it has one (mesh2d.md §2) | REQ-RIG-031 extension |

## REN (`spec/rendering/`)

| Id | Change | Why |
|---|---|---|
| R-1 | `RenderBinding` asset source gains `time_map: FrameTimeMap { origin: TimeUs, speed_permille: u32 }` (pixel-bake.md §1; WG-6849-anim-1) | Baking a clip with a speed and offset |
| R-2 | `RenderBinding` gains `accepted_sources: OrdMap<u32, ContentHash>` | Drift advisory of corrections |
| R-3 | Asset render of a node with `Component::SpriteMesh` calls `rig.rasterize_sprite_mesh` (mesh2d.md §4); draw order of resolved slots from `qry:rig.outfit_resolve` | Sprite mesh and equipment render |
| R-4 | `BindingSource::Asset` gains `outfit: Option<Id<SkinSet>>` and per-slot overrides | Bake of a chosen skin set |
| R-5 | Quantisation boundary of ADR-0016: rule R1 to R7 of mesh2d.md §4 is the only quantisation of a sprite mesh | Determinism |
| R-6 | Job kinds: `PeakPyramid` (audio asset hash to peaks) and `TimelapseFrame` (revision to canonical composite) | Derived data computed off the core thread |

## EDIT (`spec/editor/non-destructive/`)

| Id | Change | Why |
|---|---|---|
| E-1 | Acknowledge in reconciliation that a content change never parks pixel entries and that ANI reports drift advisorily (pixel-bake.md rules C1 to C8); no rule change | Cross-reference only |

## ASE (`spec/editor/pixel-editor/`)

| Id | Change | Why |
|---|---|---|
| A-1 | `StepUnit` gains `Marker` and `Event` (markers-audio.md §3) | Navigation by marker |
| A-2 | Timeline lane list names the dope sheet lanes (cel tracks, instances, markers, audio) as a read of `qry:anim.timeline` | Coexistence on one timeline |
| A-3 | State that paint advance commands (`cmd:frame.create`, `cmd:cel.link`, `cmd:cel.move` with Copy, `cmd:frame.seek`) are sent in the stroke's envelope when `anim.set_paint_advance` is on | REQ-ANI-140 |

## Raster and effects slice

| Id | Change | Why |
|---|---|---|
| X-1 | Define `Id<LayerEffect>` and the effect parameter descriptors so `ChannelTarget::EffectParameter { sprite, layer, effect, param }` can reference them (kind and range per parameter) | ADR-1300 |
| X-2 | Define layer transform parts (translation, rotation, scale) of a sprite layer and the integer rounding of an evaluated layer position at render | `ChannelTarget::LayerTransform` |

## PER (`spec/persistence/`)

| Id | Change | Why |
|---|---|---|
| P-1 | Pin table (ADR-0875): rows for revisions pinned by a timelapse, released on `cmd:anim.timelapse_delete` (WG-6849-anim-6) | REQ-ANI-141 |

## ARCH (`spec/architecture/`)

| Id | Change | Why |
|---|---|---|
| C-1 | `JobKind` variants `PeakPyramid`, `TimelapseFrame` (R-6) with their input and output types | Derived data |
| C-2 | Namespace table: no new namespace; confirm that `rig` and `skin` commands of mesh2d.md and outfits.md, `bone.constraint_*`, `curve.*` easing and path commands and `anim.*` bake, paint and timelapse commands live in the owned namespaces `anim, clip, key, curve, animstate` and `rig, bone, ik, skin, socket, pose` | Namespace ownership (contracts §9.1) |
| C-3 | `SessionState`: `anim.authoring`, `anim.audio_session`, `anim.paint_advance`, active timelapse, `rig.outfit_preview`, `skin.locks` (session, not undoable, not persisted) | Session commands of this slice |
| C-4 | Effects: no new effect kind (audio is played by the host from `qry:anim.audio_plan`; file bytes arrive staged as a `ContentHash` like `cmd:sprite.import`) | Purity |

## UI shell (`spec/frontend/application-shell/`, `panels/common.md`, `panels/index.md`)

| Id | Change | Why |
|---|---|---|
| U-1 | `PanelKind` (common.md §1): add `AnimDopesheet`, `AnimGraphTools`, `AnimMotionPaths`, `AnimAudio`, `AnimConstraints`, `AnimMesh`, `AnimWeightPaint`, `AnimOutfits`, `AnimBake`, `AnimPaint`, `AnimTimelapse`, `AnimStateGraph` | Panels defined in `frontend/panels/anim-*.md` |
| U-2 | `panel-registry.md`: one row per panel above with default dock, minimum size and workspaces | Registry |
| U-3 | `workspaces-presets.md`: add `preset(anim_mesh_weights)` and the workspace id `anim_mesh_weights` with the tree of `workspaces/anim-mesh-weights.md` §2 | Workspace |
| U-4 | `interactions/selection-commands.md`: decide whether keys, instances, markers, audio placements, slots and recordings become `SelectionTarget` kinds; this slice treats them as panel-local focus | UI-3 |
| U-5 | Menu entries: Animation menu rows for Bake to frames, Add marker, Import audio, Mesh generate, and the panel toggles | Reachability from menus |
| U-6 | `panels/index.md` and `index.md`: add the new files; requirement range REQ-UI-1300..1361 and TEST-UI-1300..1360 | Index |
| U-7 | The two UI reviewers complete the frontend files against `frontend/conformance-WG-6849.md` | Owner addition |

## EXP (`spec/export/`)

| Id | Change | Why |
|---|---|---|
| X-3 | Loss report entries: channel targets `LayerTransform`, `EffectParameter`, `SlotAttachment`, `ConstraintInfluence` when a format cannot carry them; bone constraints (`err:export.constraint_unsupported` exists for physics constraints, a RIG kind is needed); sprite meshes; slots and skin sets (equipment); markers and audio placements; clip instances (flattened with report); timelapse GIF palette quantisation (REQ-ANI-143) | Loss is reported, never silent |
| X-4 | Atlas and skeletal export formats: carry `SpriteMesh` vertices, triangles and weights, slots and attachment lists where the format supports them | Spine-like exports |

## ENV (`spec/environments/`)

| Id | Change | Why |
|---|---|---|
| N-1 | `SceneObject.outfit: Option<Id<SkinSet>>` with per-slot overrides (row 2 of outfits.md §3) | Instances wear different outfits |

## VER and implementation

| Id | Change | Why |
|---|---|---|
| V-1 | `implementation/work-packages.md`: list REQ-ANI-100..102, 110..113, 115, 116, 120..124, 130..135, 140..143, 146, 147; REQ-RIG-100, 101, 110..114, 120..123; REQ-UI-1300..1361 in the Requirements field of work packages | specval requires each requirement in a work package |
| V-2 | `implementation/dependency-graph.md`: the requirement total (currently 2228, now larger by the count above) | AC-VER-023.5 |
| V-3 | `glossary.md`: terms `timeline`, `frame source`, `clip instance`, `hold`, `motion path`, `sprite mesh`, `mesh source`, `weight painting`, `slot`, `attachment`, `skin set`, `equipment`, `compatibility report` are defined in the owned files in list form; the glossary should link them | Single glossary |
