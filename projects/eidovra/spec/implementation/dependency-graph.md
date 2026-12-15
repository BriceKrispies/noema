# Implementation dependency graph

Owner: IMPL (integration round 3, writer `write-r3-impl`; defects of review-r3-impl fixed by `fix-r3-impl`). Work packages are defined in
[work-packages.md](work-packages.md) (WP-01 to WP-16), [work-packages-2.md](work-packages-2.md) (WP-17 to WP-34)
[work-packages-3.md](work-packages-3.md) (WP-35 to WP-50) and [work-packages-4.md](work-packages-4.md) (WP-51 to WP-62). This document orders them by dependency only.
The edge list, the diagram and the layer check are in [dependency-edges.md](dependency-edges.md).
Build route through Noema: [noema-build-route.md](noema-build-route.md).

Binding inputs: `architecture/contracts.md` as amended by ADR-0017 (eff identifiers, type rows, pinned recordings, integer nearest colour, job kinds), `architecture/rulings-r1.md` (including the round-3 rulings R10.1 to R10.4, which do not change the packages here), ADR-0015 (Eidovra is authored as Noema
definitions, emitted as Rust and WGSL, with a trusted Rust runtime) and ADR-0016 (the canonical pixel pipeline is
integer arithmetic shared by CPU and GPU). The graph describes the shape of the emitted code and the runtime, not
a mechanism of its own.

## 1. Principles used to order the work

1. **Dependency, not calendar.** A package is ordered after the packages whose emitted types, functions or
   runtime interfaces it names. No package is scheduled by effort or by calendar.
2. **Layers label the packages; they do not order them.** The layer column of section 5 groups packages by
   subsystem for reading. Thirteen `Depends on` edges point to a higher-numbered layer (dependency-edges.md
   section 2), so the order of work is the gate table of section 10, which places every package no later than
   the packages it depends on.
3. **Trusted boundary last to bind, first to specify.** Every effectful crate (`eidovra-runtime`, the GPU
   adapter, platform adapters, storage adapters, MCP transports, the egui host) is a trusted Rust runtime listed in
   Noema's trusted base (ADR-0015). Its interface is specified with the core, but it binds after the Noema
   trusted runtime interface (WG-6581) and the typed UI view model (WG-6583) exist.
4. **Noema capabilities are dependencies, not assumptions.** Each Noema task named in ADR-0015 appears in the
   `Depends on` field of every work package that needs it: WG-6584 (authoring), WG-6288 (target contract),
   WG-6291 (Rust emitter), WG-6579 (vertical slice), WG-6580 (WGSL target), WG-6581 (trusted runtime interface),
   WG-6582 (elementary float functions), WG-6583 (typed UI view model). Section 10.1 places each task before the
   first gate that needs it, in the build order of ADR-0015 steps 1 to 4. The native shader path takes the emitted
   WGSL through wgpu (ADR-1115), so no SPIR-V target is among the tasks.
5. **Verification is a dependency of every package.** Each package names the tests that must pass on the stack
   tip before it counts as complete (section 10). The harness is split by when a gate first needs it: the generic
   drivers (property, exhaustive, numerical, round-trip, golden, snapshot, replay, UI interaction, MCP contract,
   agreement runner interface) and `eidovra-seed` are WP-50, in G0, and every package other than WP-01 and WP-49 names
   WP-50 in `Depends on`; each package pins its own golden records in its own gate with the WP-50 driver, and WP-48, in G9, owns only the
   cross-package reference scenes, scenario goldens, corpora, rubric, wiring to `eidovra-core` and full runs (section 10.2).

## 2. Foundational data types

The types below are the foundation every other package names. Each is defined once by its owner (contracts §9.2)
and placed in a core crate (rulings-r1 R1.1). The owning package is the one that emits the type.

| Type | Owner package | Core crate | Used by (examples) |
|---|---|---|---|
| `type:Id` | WP-04 | eidovra-base | every domain type; references (contracts §6.1) |
| `type:ReplicaId` | WP-04 | eidovra-base | `CommandEnvelope.replica` (contracts §6.2) |
| `type:Timestamp` | WP-04 | eidovra-base | envelopes, tick commands (contracts §8) |
| `type:ContentHash` | WP-04 | eidovra-base | job inputs, derived stores (contracts §14) |
| `type:DerivationKey` | WP-04 | eidovra-base | generator outputs (contracts §6.3) |
| `type:SchemaVersion` | WP-04 | eidovra-base | project format (contracts §15) |
| `type:SemanticTag` | WP-05 | eidovra-data | semantic assets |
| `type:Seed` | WP-50 | eidovra-seed | every generator and simulation stream (contracts §12) |
| `type:StreamKey` | WP-50 | eidovra-seed | per-part random streams (rulings-r1 R3.3) |
| `type:Vec3` | WP-06 | eidovra-geometry | transforms, meshes (GEO's own `f64` types, rulings-r1 R1.3) |
| `type:Transform` | WP-06 | eidovra-geometry | node transforms (contracts §7.2) |
| `type:Quat` | WP-06 | eidovra-geometry | rotations |
| `type:Aabb3` | WP-06 | eidovra-geometry | spatial index, culling |
| `type:Mesh3` | WP-06 | eidovra-geometry | part geometry, collision |
| `type:Shape` | WP-06 | eidovra-geometry | planar outlines |
| `type:Curve` | WP-06 | eidovra-geometry | curves, tube geometry |
| `type:SurfaceParam` | WP-06 | eidovra-geometry | surface coordinates (contracts §7.2) |
| `type:PixelBuffer` | WP-07 | eidovra-raster | every raster operation |
| `type:Palette` | WP-07 | eidovra-raster | colour selection (contracts §11) |
| `type:ColorMode` | WP-07 | eidovra-raster | RGBA, Grayscale, Indexed |
| `type:Rgba8` | WP-07 | eidovra-raster | encoded colour values |
| `type:BlendMode` | WP-07 | eidovra-raster | compositing |
| `type:ArtDirection` | WP-08 | eidovra-art | project and document art direction (contracts §3.1) |
| `type:ColorRamp` | WP-08 | eidovra-art | shading bands (ADR-0016 integer tables) |
| `type:Pattern` | WP-08 | eidovra-art | materials |
| `type:Projection` | WP-09 | eidovra-render-core | orthographic projection (contracts §7.3) |
| `type:Camera` | WP-09 | eidovra-render-core | render bindings |
| `type:RenderRequest` | WP-09 | eidovra-render-core | canonical renders (contracts §14) |
| `type:RenderOutput` | WP-09 | eidovra-render-core | renders, exports |
| `type:RenderBinding` | WP-09 | eidovra-render-core | document render bindings (rulings-r1 R4.5) |
| `type:GpuRequest` | WP-10 | eidovra-render-core | `Effect::Gpu` payload (rulings-r1 R1.1) |
| `type:GpuOutput` | WP-10 | eidovra-render-core | GPU results re-entering the core |
| `type:Skeleton` | WP-14 | eidovra-rig | rigs, IK, retargeting |
| `type:Bone` | WP-14 | eidovra-rig | skeleton hierarchy |
| `type:Pose` | WP-14 | eidovra-rig | poses, animation output |
| `type:SkinWeights` | WP-14 | eidovra-rig | skinning |
| `type:IkChain` | WP-14 | eidovra-rig | IK targets |
| `type:PhysicsBody` | WP-15 | eidovra-physics | bodies, colliders |
| `type:Collider` | WP-15 | eidovra-physics | collision, sandbox |
| `type:SimConfig` | WP-15 | eidovra-physics | simulation configuration |
| `type:SimState` | WP-15 | eidovra-physics | simulation state (contracts §3) |
| `type:SimRecording` | WP-15 | eidovra-physics | recorded runs by step count (contracts §8) |
| `type:Clip` | WP-16 | eidovra-anim | animation clips |
| `type:Channel` | WP-16 | eidovra-anim | the one animation container (rulings and REQ-ANI-001) |
| `type:Keyframe` | WP-16 | eidovra-anim | keyed values |
| `type:TimeUs` | WP-16 | eidovra-anim | timeline time (contracts §7.1) |
| `type:AnimStateMachine` | WP-16 | eidovra-anim | state machines |
| `type:Scene` | WP-17 | eidovra-env | scenes (contracts §3.1) |
| `type:SceneObject` | WP-17 | eidovra-env | scene objects, lights (rulings-r1 R9.1) |
| `type:Terrain` | WP-17 | eidovra-env | terrain |
| `type:Biome` | WP-17 | eidovra-env | biomes |
| `type:ScatterRule` | WP-17 | eidovra-env | scatter roots (rulings-r1 R3.2) |
| `type:SpatialIndex` | WP-18 | eidovra-env | spatial queries |
| `type:LodPolicy` | WP-18 | eidovra-env | level of detail |
| `type:OverrideLayer` | WP-19 | eidovra-edit | non-destructive overrides (contracts §3.1) |
| `type:EditSpace` | WP-19 | eidovra-edit | edit anchors |
| `type:Conflict` | WP-19 | eidovra-edit | override conflicts |
| `type:Sprite` | WP-20 | eidovra-pixel-editor | pixel editor-compatible sprites |
| `type:Frame` | WP-20 | eidovra-pixel-editor | sprite frames |
| `type:Layer` | WP-20 | eidovra-pixel-editor | sprite layers |
| `type:Cel` | WP-20 | eidovra-pixel-editor | layer cels |
| `type:Tag` | WP-20 | eidovra-pixel-editor | frame tags |
| `type:Slice` | WP-20 | eidovra-pixel-editor | slices |
| `type:Tileset` | WP-21 | eidovra-pixel-editor | tilesets |
| `type:Tilemap` | WP-21 | eidovra-pixel-editor | tilemaps |
| `type:Brush` | WP-22 | eidovra-pixel-editor | brushes |
| `type:BrushImage` | WP-22 | eidovra-pixel-editor | the brush copy buffer of a Pattern body (rulings-r1 R6.6: ASE renames its brush buffer type to `BrushImage`) |
| `type:PointerSample` | WP-39 | eidovra-platform-model | the one input sample type (rulings-r1 R5.5) |
| `type:ExportProfile` | WP-44 | eidovra-export | export profiles (contracts §3.1) |
| `type:ExportManifest` | WP-44 | eidovra-export | compiled packages |
| `type:ExportTarget` | WP-44 | eidovra-export | export destinations |
| `type:AtlasLayout` | WP-44 | eidovra-export | sprite and part atlases |
| `type:Revision` | WP-37 | eidovra-store | history DAG nodes (contracts §15) |
| `type:Branch` | WP-37 | eidovra-store | branches (rulings-r1 R4.1) |
| `type:Capability` | WP-40 | eidovra-security | capabilities (rulings-r1 R7.2) |
| `type:PermissionState` | WP-40 | eidovra-security | session grants (rulings-r1 R2.3) |
| `type:AgentSession` | WP-42 | eidovra-agent | agent sessions (rulings-r1 R1.1) |
| `type:McpToolDescriptor` | WP-41 | eidovra-mcp | tool descriptors (rulings-r1 R7.1) |
| `type:UiState` | WP-29 | eidovra-ui-model | UI layers (rulings-r1 R1.2) |
| `type:ViewportState` | WP-31 | eidovra-ui-model | viewport cameras |
| `type:ThemeTokens` | WP-28 | eidovra-design | design tokens (plain data) |
| `type:CommandEnvelope` | WP-02 | eidovra-core | every write (contracts §4) |
| `type:Command` | WP-02 | eidovra-core | `transition` input (contracts §4, §9.1) |
| `type:CommandError` | WP-02 | eidovra-model | typed failures (contracts §16) |
| `type:QueryEnvelope` | WP-02 | eidovra-core | `query` input (rulings-r1 R2.2) |
| `type:AppState` | WP-02 | eidovra-core | the one application state (contracts §3) |
| `type:SessionState` | WP-02 | eidovra-core | session layer (rulings-r1 R4.1) |
| `type:DerivedStore` | WP-02 | eidovra-core | derived layer (contracts §3) |
| `type:Effect` | WP-03 | eidovra-core | effects (contracts §5) |
| `type:EffectResult` | WP-03 | eidovra-core | results re-entering the core |
| `type:JobKind` | WP-03 | eidovra-core | compute job vocabulary (rulings-r1 R2.7) |
| `type:JobRequest` | WP-03 | eidovra-core | jobs (contracts §14) |
| `type:Step` | WP-03 | eidovra-core | resumable job steps (contracts §14) |
| `type:DomainEvent` | WP-02 | eidovra-core | `evt:` emission (rulings-r1 R7.9) |

Each type above has its authoritative definition in the file named by its owner package; the `type:` identifiers
resolve through the registry.

## 3. Architectural boundaries

Three classes of crate exist (crate-graph §1). Emitted core crates are pure and generated by Noema from
definitions (`[package.metadata.eidovra] source = "noema"`). Trusted runtime crates are hand-written Rust in
Noema's trusted base (`source = "trusted"`). Tool crates are never linked into an application.

| Boundary | Crates | Class and source | Rule that enforces it |
|---|---|---|---|
| Pure functional core | eidovra-math, eidovra-seed, eidovra-base, eidovra-geometry, eidovra-raster, eidovra-design, eidovra-art, eidovra-pixel-editor, eidovra-edit, eidovra-synth, eidovra-rig, eidovra-physics, eidovra-anim, eidovra-env, eidovra-render-core, eidovra-synth-render, eidovra-export, eidovra-security, eidovra-store, eidovra-data, eidovra-model, eidovra-agent, eidovra-platform-model, eidovra-core, eidovra-ui-model, eidovra-view, eidovra-mcp | core, emitted by Noema | crate-graph §3.1 edges; REQ-ARCH-002, REQ-ARCH-003 |
| Trusted runtime (dispatch and adapters) | eidovra-runtime, eidovra-jobs, eidovra-store-fs, eidovra-store-opfs, eidovra-platform-native, eidovra-platform-web, eidovra-gpu, eidovra-ui | boundary, trusted | crate-graph §3.2; REQ-ARCH-004 |
| Hosts and composition roots | eidovra-app-native, eidovra-app-web, eidovra-cli (binary `eidovra-headless`), eidovra-sdk, eidovra-mcp-host, eidovra-mcp-bridge | boundary, trusted; composition roots | REQ-ARCH-005; crate-graph §6 |
| Tools | eidovra-archlint, eidovra-fixtures, eidovra-macros, eidovra-conformance, eidovra-bench | tool | crate-graph §2.3 |

The UI path is `eidovra-ui` (trusted, egui) → `eidovra-view` (pure `view_*` functions over `AppState`) →
`eidovra-core` (`query`, `transition`). The runtime is the single owner of the current `AppState`
(contracts §2; WP-03).

## 4. Dependency graph

The dependency edges are the `Depends on` fields of [work-packages.md](work-packages.md),
[work-packages-2.md](work-packages-2.md) and [work-packages-3.md](work-packages-3.md). They are listed in
[dependency-edges.md](dependency-edges.md) (section 1 of that file) and drawn there as a diagram. Each arrow reads
"is needed by". The graph is acyclic: the packages are ordered by the gates of section 10, and every edge lies in
the same or an earlier gate. Layers are labels only (section 1, principle 2); thirteen edges point to a
higher-numbered layer and are listed in dependency-edges.md section 2.

Packages WP-09 (canonical renderer) and WP-14 to WP-17 are ordered as follows: rigging (WP-14), physics
(WP-15), animation (WP-16) and scenes (WP-17) precede the renderer because `eidovra-render-core` depends on
`eidovra-rig`, `eidovra-anim` and `eidovra-env` (crate-graph §3.1).

## 5. Work package table

Counts are the number of requirements each package owns (every requirement in the registry, excluding
REQ-PRD and REQ-SCN, belongs to exactly one package; section 12 gives the check). "Gate tests" is the number of
distinct `TEST-` identifiers in the package's completion gate. The counts were updated in fix-r3-impl for the 24
requirements that no package owned before; each is listed in its package's Requirements field.

| WP | Name | Layer | Requirements | Depends on (packages) | Noema tasks | Gate tests |
|---|---|---|---|---|---|---|
| WP-01 | Crate workspace and architecture enforcement | L0 foundations | 13 | none | WG-6584, WG-6288 | 23 |
| WP-02 | Core state, transition, commands and queries | L1 foundations | 44 | WP-01, WP-50 | WG-6291, WG-6579 | 47 |
| WP-03 | Effects, jobs and trusted runtime contract | L1 foundations | 28 | WP-02, WP-04, WP-50, WP-02 | WG-6579, WG-6581 | 36 |
| WP-04 | Identity, encoding and references | L1 foundations | 16 | WP-01, WP-50 | WG-6291 | 18 |
| WP-05 | Project, document and asset data model | L2 domain | 33 | WP-02, WP-04, WP-50 | WG-6584, WG-6291 | 39 |
| WP-06 | Geometry kernel | L2 domain | 64 | WP-04, WP-50 | WG-6582, WG-6291 | 67 |
| WP-07 | Raster model and compositing | L2 domain | 43 | WP-05, WP-06, WP-50 | WG-6579 | 47 |
| WP-08 | Art direction and visual constraints | L2 domain | 35 | WP-05, WP-07, WP-50 | none | 47 |
| WP-09 | Canonical CPU renderer | L3 rendering | 46 | WP-03, WP-06, WP-07, WP-08, WP-11, WP-14, WP-16, WP-17, WP-50 | WG-6291 | 50 |
| WP-10 | GPU renderer and integer shader pipeline | L3 rendering | 15 | WP-03, WP-09, WP-50 | WG-6580, WG-6581, WG-6583 | 17 |
| WP-11 | Synthesis language and kernel | L3 synthesis | 43 | WP-05, WP-06, WP-07, WP-08, WP-14, WP-50 | WG-6582, WG-6584 | 103 |
| WP-12 | Fauna generation grammar | L3 synthesis | 80 | WP-09, WP-11, WP-14, WP-50 | WG-6584 | 120 |
| WP-13 | Flora and environment grammar | L3 synthesis | 71 | WP-09, WP-11, WP-12, WP-50 | WG-6584 | 106 |
| WP-14 | Skeleton, skinning, IK and retargeting | L3 rigging | 38 | WP-04, WP-05, WP-06, WP-50 | none | 26 |
| WP-15 | Physics model, solvers and sandbox | L3 physics | 88 | WP-03, WP-05, WP-06, WP-14, WP-50 | WG-6582 | 183 |
| WP-16 | Animation model, timeline, blending and state machines | L3 animation | 52 | WP-03, WP-05, WP-14, WP-15, WP-50 | WG-6582 | 51 |
| WP-17 | Scenes, terrain, biomes and scatter | L3 environments | 38 | WP-05, WP-06, WP-07, WP-08, WP-11, WP-50 | none | 62 |
| WP-18 | Spatial index, LOD, depth rendering and environment incremental | L3 environments | 44 | WP-03, WP-09, WP-17, WP-50 | none | 53 |
| WP-19 | Non-destructive editing and overrides | L4 editing | 27 | WP-05, WP-07, WP-11, WP-20, WP-50 | none | 66 |
| WP-20 | Sprite structure and layers | L4 pixel editor | 71 | WP-03, WP-05, WP-07, WP-50 | WG-6579 | 69 |
| WP-21 | Tilesets, tilemaps and timeline playback | L4 pixel editor | 39 | WP-16, WP-20, WP-50 | none | 36 |
| WP-22 | Drawing tools, brushes and stroke model | L4 pixel editor | 115 | WP-03, WP-07, WP-20, WP-39, WP-50 | none | 157 |
| WP-23 | Selection, clipboard and transform | L4 pixel editor | 50 | WP-07, WP-20, WP-50 | none | 40 |
| WP-24 | Colour and image operations | L4 pixel editor | 53 | WP-07, WP-08, WP-20, WP-50 | none | 43 |
| WP-25 | pixel editor file formats | L4 pixel editor | 53 | WP-07, WP-20, WP-24, WP-44, WP-50 | none | 54 |
| WP-26 | Sprite sheets | L4 pixel editor | 26 | WP-20, WP-25, WP-44, WP-50 | none | 26 |
| WP-27 | Keymap, preferences, sessions and history parity | L4 pixel editor | 87 | WP-03, WP-20, WP-29, WP-37, WP-50 | none | 86 |
| WP-28 | Design system | L5 interface | 29 | WP-01, WP-50 | none | 27 |
| WP-29 | Application shell | L5 interface | 88 | WP-02, WP-03, WP-28, WP-38, WP-39, WP-50 | WG-6581, WG-6583 | 75 |
| WP-30 | Components, interactions and accessibility | L5 interface | 44 | WP-28, WP-29, WP-50 | none | 85 |
| WP-31 | Viewport | L5 interface | 25 | WP-09, WP-10, WP-29, WP-30, WP-50 | WG-6583 | 79 |
| WP-32 | Inspector and scene panels | L5 interface | 144 | WP-05, WP-09, WP-11, WP-14, WP-15, WP-17, WP-18, WP-19, WP-29, WP-30, WP-50 | none | 145 |
| WP-33 | Pixel, output and agent panels | L5 interface | 139 | WP-03, WP-07, WP-08, WP-09, WP-16, WP-20, WP-22, WP-24, WP-29, WP-30, WP-37, WP-41, WP-44, WP-50 | none | 139 |
| WP-34 | Pixel, animation, rigging, physics and procedural workspaces | L5 interface | 61 | WP-11, WP-14, WP-15, WP-16, WP-21, WP-31, WP-32, WP-33, WP-50 | none | 35 |
| WP-35 | Asset, scene, output, agent and art-direction workspaces, and mockups | L5 interface | 86 | WP-08, WP-17, WP-31, WP-32, WP-33, WP-34, WP-42, WP-44, WP-50 | none | 49 |
| WP-36 | Object store and pack format | L6 persistence | 60 | WP-02, WP-03, WP-04, WP-05, WP-50 | WG-6581 | 74 |
| WP-37 | Revisions, history and branches | L6 persistence | 84 | WP-05, WP-36, WP-50 | none | 87 |
| WP-38 | Project commands, layouts, migration, autosave and import/export | L6 persistence | 60 | WP-03, WP-05, WP-36, WP-37, WP-50 | none | 89 |
| WP-39 | Native and browser platform hosting | L6 platforms | 57 | WP-01, WP-02, WP-03, WP-50 | WG-6581 | 79 |
| WP-40 | Security capabilities and isolation | L6 security | 40 | WP-01, WP-02, WP-04, WP-50 | none | 85 |
| WP-41 | MCP protocol, tools and hosting | L7 integration | 27 | WP-02, WP-39, WP-40, WP-50 | none | 31 |
| WP-42 | MCP agent sessions and permissions | L7 integration | 18 | WP-37, WP-40, WP-41, WP-50 | none | 30 |
| WP-43 | Command-line, SDK and batch export | L7 integration | 55 | WP-03, WP-10, WP-25, WP-26, WP-29, WP-36, WP-39, WP-41, WP-42, WP-50 | none | 57 |
| WP-44 | Asset compilation and raster export | L7 export | 24 | WP-03, WP-06, WP-07, WP-08, WP-09, WP-50 | none | 17 |
| WP-45 | Engine formats and interoperability | L7 export | 26 | WP-14, WP-15, WP-16, WP-17, WP-44, WP-50 | none | 16 |
| WP-46 | Performance budgets and measurement | L7 performance | 36 | WP-03, WP-09, WP-10, WP-18, WP-36, WP-50 | none | 34 |
| WP-47 | Performance techniques | L7 performance | 14 | WP-03, WP-18, WP-46, WP-50 | none | 14 |
| WP-48 | Verification harness and conformance | L0 verification | 25 | WP-01, WP-02, WP-50 | WG-6579 | 87 |
| WP-49 | Implementation plan integrity | L0 verification | 1 | WP-48 | none | 1 |
| WP-50 | Seed streams and the verification kit | L0 verification | 3 | WP-01 | WG-6291 | 7 |
| WP-51 | Derived content, bulk operations and the dependency graph | L1 foundations | 22 | WP-02, WP-03, WP-04, WP-05, WP-36, WP-50 | none | 29 |
| WP-52 | Expanded MCP surface and scene automation | L6 interface | 9 | WP-41, WP-42, WP-51, WP-50 | none | 8 |
| WP-53 | Expanded performance workloads and budgets | L7 performance | 9 | WP-46, WP-47, WP-51, WP-50 | none | 11 |
| WP-54 | Animation expansion: unified timeline, markers, audio, paths, timelapse and pixel bake | L3 simulation | 26 | WP-16, WP-07, WP-09, WP-51, WP-50 | none | 20 |
| WP-55 | Rigging expansion: sprite mesh, constraints and outfits | L3 simulation | 11 | WP-14, WP-16, WP-54, WP-51, WP-50 | none | 8 |
| WP-56 | Non-destructive effects, vector, text, input and reference boards | L4 editor | 40 | WP-19, WP-07, WP-20, WP-51, WP-50 | none | 40 |
| WP-57 | Raster utilities: dither brushes, hardware profiles and palette tools | L4 editor | 17 | WP-07, WP-24, WP-50 | none | 15 |
| WP-58 | Procedural images, model import, pixel 3D, material lighting and effects simulation | L2 synthesis | 51 | WP-06, WP-09, WP-10, WP-11, WP-15, WP-51, WP-50 | none | 12 |
| WP-59 | Scene composition, tile layers, tile rules and scene playback | L3 simulation | 29 | WP-17, WP-16, WP-21, WP-51, WP-54, WP-50 | none | 27 |
| WP-60 | Persistence expansion: asset catalog, history, evolution, external changes and project operations | L6 persistence | 34 | WP-36, WP-37, WP-38, WP-51, WP-50 | none | 43 |
| WP-61 | Export expansion: atlas sets, pipelines, engine sync, scene export and loss reports | L7 export | 26 | WP-43, WP-44, WP-45, WP-59, WP-60, WP-50 | none | 11 |
| WP-62 | Workspaces and panels of the expansion | L5 interface | 193 | WP-29, WP-30, WP-31, WP-32, WP-33, WP-34, WP-35, WP-51, WP-54, WP-55, WP-56, WP-57, WP-58, WP-59, WP-60, WP-61, WP-50 | none | 150 |
| WP-63 | Live editing: rooms, ordered relay, presence and per-actor undo | L7 integration | 18 | WP-02, WP-03, WP-36, WP-37, WP-38, WP-39, WP-41, WP-60, WP-50 | none | 4 |
| WP-64 | Hosted service: accounts, storage, sync, sharing, hosted agents and abuse controls | L7 integration | 21 | WP-36, WP-37, WP-39, WP-41, WP-42, WP-60, WP-63, WP-50 | none | 3 |

Requirement total: 2964 (the 2590 requirements defined by the area files other than REQ-PRD and REQ-SCN, plus REQ-IMPL-001; section 12). Gate tests are distinct within a package; one test may appear in more than one gate
when it verifies acceptance criteria owned by two packages.

## 6. Subsystem dependencies

The table lists, per area, the areas whose `_interfaces.md` "Consumes" tables name it, with the number of
consumed rows. The row counts were taken from the Consumes tables of the 25 area interface files and are a measure
of coupling, not of implementation effort. Areas consumed by many others (ARCH, DATA, GEO, PER, SEC, MCP) are
built first.

| Area | Packages | Consumes from (rows) |
|---|---|---|
| ARCH | WP-01, WP-02, WP-03, WP-50 | none in the core; defines the model others consume |
| DATA | WP-04, WP-05 | ARCH 4, PER 4, GEO 5, SYN 3, ENV 2, ASE 2, RAS 2 |
| GEO | WP-06 | ARCH 7, DATA 5, PER 2, RIG 3 |
| RAS | WP-07 | ARCH 5, DATA 3, ASE 7, GEO 1 |
| ART | WP-08 | ARCH 6, DATA 5, GEO 3, RAS 2, ASE 1 |
| REN | WP-09, WP-10 | ARCH 6, DATA 5, GEO 3, RAS 2, ART 3, ANI 1, RIG 1 |
| SYN | WP-11 | ARCH 10, DATA 5, GEO 8, ART 2, REN 2, RIG 1 |
| GRM | WP-12, WP-13 | SYN and REN through SYN; common model owned by GRM (rulings-r1 R6.7) |
| RIG | WP-14 | GEO 5, DATA 10, ARCH 7, ANI 3, PHY 3, REN 3, SYN 2 |
| PHY | WP-15 | ARCH 11, DATA 6, ENV 8, GEO 2, RIG 2, ANI 2 |
| ANI | WP-16 | ARCH 9, DATA 7, RIG 6, GEO 3, PHY 3, ASE 3 |
| ENV | WP-17, WP-18 | ARCH 7, DATA 9, GRM 6, ART 7, REN 5, PHY 4 |
| EDIT | WP-19 | ARCH and DATA via ASE raster and document model |
| ASE | WP-20 to WP-27 | ARCH 5, DATA 2, RAS 7, PER 1, REN 1, PLAT 1 |
| UI | WP-28 to WP-35 | ARCH 9, DATA 1, PLAT 2, REN 4, MCP 1, SEC 1 |
| PER | WP-36 to WP-38 | DATA 4, ARCH 5, REN 2, SEC 1, PLAT 1 |
| PLAT | WP-39 | ARCH 6, UI 2, REN 2, EXP 2 |
| SEC | WP-40 | ARCH 9, PER 4, MCP 4, ASE 3 |
| MCP | WP-41, WP-42 | ARCH 14, SEC 6, PER 5, DATA 5, PLAT 4, UI 4 |
| AUTO | WP-43 | ARCH 6, MCP 3, PER 2, SEC 2 |
| EXP | WP-44, WP-45 | ARCH 7, DATA 9, ASE 7, REN 7, RAS 4 |
| PERF | WP-46, WP-47 | ARCH 7, REN 7, ENV 5, RAS 2, ASE 2 |
| VER | WP-48, WP-50 | ARCH 8, PLAT 6, PER 3, MCP 3, RAS 3 |

## 7. Independently implementable components

After WP-01, WP-50 and the Noema slice (WG-6579), and once WP-02 to WP-04 have their emitted shapes, these groups share no
dependency with each other and can be implemented in parallel:

- **Geometry (WP-06)** and **identity (WP-04)** beside **design tokens (WP-28)**, which is plain data with no
  egui types.
- **Object store (WP-36)** beside **security (WP-40)** and **platform hosting (WP-39)**, which depend only on the
  core model and the trusted runtime interface.
- **Physics (WP-15)** and **animation (WP-16)** once rigging (WP-14) exists.
- **Synthesis language (WP-11)** and **art direction (WP-08)** once raster (WP-07) exists.
- **Performance budgets (WP-46)** and **conformance content (WP-48)** in parallel with all domain packages,
  because they measure outputs rather than produce them.

## 8. Integration contracts

These are the contracts that connect packages. Each is defined once by its owner and is binding for every package
that names it.

| Contract | Source | Packages that must agree |
|---|---|---|
| Transition, query and envelopes | contracts §4; rulings-r1 R2.2, R2.3 | WP-02 with every command owner (WP-05, WP-19 to WP-27, WP-37, WP-38, WP-42) |
| Effects and effect results | contracts §5; rulings-r1 R2.6 (`WriteFiles`) | WP-03 with WP-38, WP-39, WP-44 |
| Compute jobs and step functions | contracts §14; rulings-r1 R2.7 to R2.10 | WP-03 with WP-09, WP-11, WP-15, WP-16, WP-44 |
| Tick to step count | rulings-r1 R2.5; ADR-0616 | WP-02 (the `Tick` step and `TickSubscriber` calls) with WP-15 (`steps_owed`) and WP-16 (playback); WP-03 delivers the timer wake only |
| Identity and derived ids | contracts §6; rulings-r1 R3.1, R3.2 | WP-04 with WP-12, WP-13, WP-17, WP-19 |
| Seeds and streams | contracts §12; rulings-r1 R3.3 | WP-50 with WP-11, WP-12, WP-13, WP-15 |
| Units, spaces and projection | contracts §7; ADR-0016 | WP-06, WP-09, WP-14, WP-17 |
| Numerics and determinism | contracts §10; rulings-r1 R2.9 (`fixed_tree_reduce`) | every numerical package; WP-46 measures it |
| Colour | contracts §11 | WP-07, WP-08, WP-09, WP-10 |
| Canonical pixel pipeline (integer) | ADR-0016; rulings-r1 R5.1, R9.3, R9.4 | WP-08, WP-09, WP-10 |
| Persistence summary | contracts §15 | WP-36 to WP-38 |
| Errors | contracts §16 | every package; each command lists its error codes |
| Crate placement and edges | crate-graph §2, §3; rulings-r1 R1 | WP-01 with every package |
| Surfaces | contracts §4, rulings-r1 R7.1 (MCP tool names) | WP-41, WP-42, WP-43 with every command owner |

## 9. Reference scenarios

The six reference scenarios of the brief (source-brief section 21) are the end-to-end completion gates. Each
scenario is referenced by identifier. Scenario files are in `reference-scenarios/`.

The Scenario gate clause of each work package is the single source for this table. A package's clause names the
scenario steps its gate runs; the table is the inverse of those clauses, so a package appears under a scenario if and
only if its clause names that scenario. A scenario passes when, on the stack tip, every listed package passes the
steps its clause names.

| Scenario | Name | Packages whose Scenario gate clause names the scenario |
|---|---|---|
| SCN-01 | Creature synthesis | WP-12, WP-14, WP-15, WP-16, WP-19, WP-34, WP-35, WP-45 |
| SCN-02 | Interactive vegetation | WP-13, WP-15, WP-16, WP-45 |
| SCN-03 | Environment synthesis | WP-13, WP-17, WP-19, WP-35, WP-44 |
| SCN-04 | Traditional pixel art | WP-20, WP-21, WP-22, WP-23, WP-25, WP-26, WP-27, WP-33, WP-34, WP-37, WP-44 |
| SCN-05 | Autonomous MCP workflow | WP-14, WP-33, WP-35, WP-37, WP-42 |
| SCN-06 | Cross-platform workflow | WP-03, WP-10, WP-25, WP-36, WP-37, WP-38, WP-39, WP-40, WP-44, WP-48 |

All six scenario identifiers, SCN-01 to SCN-06, are present in `reference-scenarios/` at the time of this round.

## 10. Completion gates

A work package is complete when every test in its `Completion gate` field passes on the stack tip. The stack
gates below group packages by layer. They are checked in this order, and each gate requires the previous one.
Every package sits in a gate no later than the gates of the packages it depends on (dependency-edges.md
section 1 lists those edges), so the strict order never waits on a later gate.

| Gate | Packages | Condition |
|---|---|---|
| G0 Toolchain | WP-01, WP-04, WP-28, WP-50 | Crate workspace, identity, design tokens, `eidovra-seed` and the verification kit build for native and `wasm32-unknown-unknown`; archlint passes (REQ-ARCH-001 to REQ-ARCH-005). Noema WG-6584, WG-6288 and WG-6291 are complete before this gate runs |
| G1 Core model, persistence and hosts | WP-02, WP-03, WP-05, WP-36, WP-37, WP-38, WP-39, WP-40, WP-41, WP-51, WP-60 | Transition, query, effects and the trusted runtime contract run end to end on the native and browser hosts of WP-39; authorization runs first (rulings-r1 R2.3); the store, history and project commands round-trip. Noema WG-6579 and WG-6581 are complete before this gate runs; WG-6579 does not wait for any package (section 10.1) |
| G2 Emitted slice and geometry | WP-06, WP-07, WP-14, WP-20 | The palette model (WP-07) and the sprite command `cmd:sprite.create` (WP-20, pixel editor structure) agree with Noema's reference machine (ADR-0015 build order step 2). The slice itself (WG-6579) was completed before G1 on slice-local definitions emitted by WG-6291; WP-07 and WP-20 adopt those definitions and rerun the same agreement check on their full emitted crates |
| G3 Domain | WP-08, WP-11, WP-15, WP-16, WP-17 | Each package's gate tests pass; integer pixel pipeline stated (ADR-0016) |
| G4 Rendering | WP-09, WP-10, WP-18, WP-44, WP-45, WP-54, WP-55, WP-58 | Canonical renders are bit-identical across native and wasm; Every GPU path that is exact under contracts section 13 (ADR-1561, ADR-0016) equals canonical output with zero differing bytes; every other GPU path is a labelled preview (`term:gpu-preview`) and is compared with no equal-bytes claim. WP-09 also delivers `eidovra-synth-render`, so TEST-SYN-043, TEST-SYN-070 and TEST-SYN-088 of WP-11, which need the canonical `RasterizeProvider`, run in this gate and not in G3 |
| G5 Generation | WP-12, WP-13 | Grammars emit deterministic output; the SCN-01, SCN-02 and SCN-03 generation steps named in the Scenario gate clauses pass |
| G6 Editing and pixel editor | WP-19, WP-21, WP-22, WP-23, WP-24, WP-25, WP-26, WP-56, WP-57, WP-59 | Pixel-editing and parity tests pass; the SCN-04 steps named in the clauses pass |
| G7 Interface | WP-27, WP-29, WP-30, WP-31, WP-32, WP-33, WP-34 | UI interaction, accessibility and panel tests pass; the interface steps named in the Scenario gate clauses of these packages pass |
| G8 Integration | WP-35, WP-42, WP-43, WP-52, WP-61, WP-62, WP-63, WP-64 | MCP and CLI contracts pass; WP-43 builds and starts the two application hosts `eidovra-app-native` and `eidovra-app-web` (TEST-PLAT-005, TEST-PLAT-056); the SCN-05 steps named in the clauses pass. WP-35 completes here because its MCP activity panel needs the agent sessions of WP-42 |
| G9 Performance and final | WP-46, WP-47, WP-48, WP-49, WP-53 | Budgets measured; the full conformance suite passes on the stack tip; the plan-integrity check (TEST-IMPL-001) passes; all six scenarios pass |

WP-48 and WP-49 appear in G9 only, and no package other than WP-49 depends on them. WP-50 appears in G0 only and is a dependency of every package except WP-01, WP-49 and itself.

### 10.1 Noema prerequisites by gate

The Noema tasks follow the build order of ADR-0015 (steps 1 to 4). The vertical slice WG-6579 (step 2) is authored,
emitted and checked against Noema's reference machine on its own definitions (the palette model and `cmd:sprite.create`
in slice-local crates outside the Eidovra workspace), so it needs the authoring interface and the Rust emitter of step 1
and no Eidovra package. WP-02, WP-04, WP-07 and WP-20 adopt its definitions, and the agreement check is rerun on their
full emitted crates (WP-07 and WP-20 in G2, the whole core in WP-48 in G9). This removes the wait of WP-02 on a task that
needed WP-02.

| Completed | Noema tasks | Packages that need them |
|---|---|---|
| before G0 | WG-6584, WG-6288, WG-6291 (step 1) | WP-01, WP-04, WP-50 |
| before G1 | WG-6579 (step 2), WG-6581 (step 3) | WP-02 (WG-6579, through it WP-03); WP-03, WP-36, WP-39 (WG-6581) |
| before G2 | WG-6582 (step 4) | WP-06 |
| before G4 | WG-6580 (step 4), WG-6583 (step 3) | WP-10 |

WG-6584 and WG-6291 are also named by WP-05, WP-09, WP-11, WP-12 and WP-13, which run later. WP-48 names WG-6579 for the
agreement check and runs in G9. The edges are listed in dependency-edges.md section 1.1.

### 10.2 Harness capabilities by gate

| Capability | Built by | Gate | Packages that run it |
|---|---|---|---|
| `eidovra-seed` streams, property, exhaustive, numerical and round-trip drivers, golden comparator, snapshot configuration, replay runner, UI interaction driver, MCP contract validator, agreement runner interface, fuzz scaffolding (the drivers take the function under test as a parameter) | WP-50 | gate G0 | every package except WP-01 and WP-49 (each lists WP-50 in `Depends on`) |
| Archlint over the workspace and its fixtures | WP-01 | gate G0 | WP-01, run without the kit |
| The `goldens/` directory with its empty `manifest.bin` and `goldens/values/manifest.bin`, and the `conformance golden update` command that writes a golden and its manifest entry | WP-50 | gate G0 | every package that has a golden-image test |
| The golden records of one package's own golden-image tests (for example WP-08, WP-09, WP-10, WP-25 and WP-28 to WP-33): one `GoldenRecord` and one manifest entry per test, generated in the package's own gate by `conformance golden update` from a scene fixture that the package defines in its crate test directory, with the `GoldenChange` review record of AC-VER-009.4 committed in the same change | the package that names the test in its Completion gate | the gate of that package | that package; it needs no golden of another package and no part of WP-48 |
| Corpora, the reference scenes of ART that span several packages, the scenario goldens registered in golden-snapshot-subjective.md section 1.1, the review rubric, the wiring of the drivers to `eidovra-core`, the cross-platform runs (native and wasm), the agreement run over the whole core, coverage and mutation gates | WP-48 | gate G9 | the full suite on the stack tip; no earlier gate needs it |
| Plan-integrity check (TEST-IMPL-001) | WP-49 | gate G9 | the stack tip |

A package's own tests (including its golden-image, replay, UI interaction and MCP contract tests) are written against
the WP-50 drivers and run in the gate of that package; they do not wait for WP-48.

The specification is complete only when every package gate passes, every reference scenario passes, the
validator reports no error in the specification (`python tools/specval.py --check`), and no open critical or high
deficiency remains (section 11).

## 11. Blockers recorded in the deficiency registry

The open deficiencies of the registry are counted by the generated summary `reviews/deficiency-summary.md` and by
`python tools/specval.py --check --area <CODE>`; this section records no counts, because a count written here goes
stale as soon as an area fixes an item. A critical or high deficiency that is open for a subsystem blocks the packages
named below, because an implementer would otherwise have to make an undocumented decision. The specification is
complete only when the summary reports no open critical or high deficiency (brief section 23).

| Subsystem | Packages that cannot close their gate while a critical or high item is open |
|---|---|
| ARCH | WP-01, WP-02, WP-03, WP-50 |
| UI | WP-29 to WP-35 |
| ENV | WP-17, WP-18 |
| GRM | WP-12, WP-13 |
| SYN | WP-11 |
| ASE | WP-20 to WP-27 |
| REN | WP-09, WP-10 |
| EXP | WP-44, WP-45 |
| DATA | WP-04, WP-05 |
| DS | WP-28 |
| PHY | WP-15 |
| ART | WP-08 |
| ANI | WP-16 |
| SEC | WP-40 |
| PLAT | WP-39 |
| MCP | WP-41, WP-42 |
| AUTO | WP-43 |
| PER | WP-36 to WP-38 |
| VER | WP-48, WP-50 |
| DOM | WP-05 |
| EDIT | WP-19 |
| GEO | WP-06 |
| PERF | WP-46 |
| RAS | WP-07 |
| IMPL | WP-49 |

## 12. Counts and verification of this graph

- **Requirement ownership.** The requirements are the `### REQ-` headings of the area files other than REQ-PRD and
  REQ-SCN: 2066, plus REQ-IMPL-001 owned by WP-49 (2067 in all). Each is listed in exactly one package's
  `Requirements` field, none is unassigned and none is listed twice. The per-package counts of section 5 sum to 2067 and were
  recomputed from the Requirements fields of the three package files (and `tools/specval.py` step 7 recomputes them).
  Requirements that were defined after the first assignment and are now owned: REQ-ANI-054 (WP-16), REQ-AUTO-017
  (WP-43), REQ-ENV-030 (WP-17), REQ-ENV-123 (WP-18), REQ-PLAT-035 (WP-39), REQ-SYN-041 to REQ-SYN-043 (WP-11),
  REQ-UI-146 and REQ-UI-147 (WP-29, the panel registry and the start-up probe, which reads recoverable projects through the
  commands of WP-38, now a dependency), REQ-UI-464, REQ-UI-875 and REQ-UI-876 (WP-32) and REQ-VER-024 (WP-48); and, in fixer-r11-impl, thirty requirements that no package listed: REQ-ARCH-160 to REQ-ARCH-165, REQ-ARCH-167 to REQ-ARCH-169, REQ-ASE-579, REQ-ASE-821 to REQ-ASE-823 (WP-02 and WP-20), REQ-ARCH-166 and REQ-ARCH-170 (WP-03), REQ-ASE-054 (WP-24), REQ-DATA-036 and REQ-DATA-037 (WP-04), REQ-GEO-087 (WP-06), REQ-MCP-051 (WP-42), REQ-PER-130 and REQ-PER-132 (WP-38), REQ-PER-131 (WP-36), REQ-PHY-069 and REQ-PHY-070 (WP-15), REQ-PLAT-036 (WP-39), REQ-RAS-043 (WP-07), REQ-REN-026 (WP-09), REQ-UI-148 and REQ-UI-149 (WP-29). REQ-PLAT-003, REQ-PLAT-020 and REQ-PLAT-021 moved from WP-39 to WP-43, which delivers the application binaries.
  REQ-ARCH-100 and REQ-ARCH-101 moved from WP-02 to WP-50, which owns `eidovra-seed`, and REQ-VER-003 moved from
  WP-48 to WP-50.
- **Acceptance criteria of the packages** (binding reading of brief section 22, AC-PRD-116.1): a requirement in a
  Requirements field includes every acceptance criterion `AC-<AREA>-<NNN>.<n>` of that requirement, and the Completion
  gate names every `TEST` identifier whose Verifies field names one of those criteria. Every such test is in the gate
  of the package that owns the requirement. Verifying tests of the following requirements and the gates that hold them:
  REQ-ASE-053 by TEST-ASE-075 (WP-27); REQ-PER-116 by TEST-PER-121, REQ-PER-117 by TEST-PER-122, REQ-PER-119 by
  TEST-PER-124 and REQ-PER-122 by TEST-PER-119 (WP-36); REQ-PER-118 by TEST-PER-116 and TEST-PER-123, REQ-PER-120 by
  TEST-PER-117, REQ-PER-121 by TEST-PER-118 and REQ-PER-123 by TEST-PER-120 (WP-38); REQ-PHY-066 to REQ-PHY-068 by
  TEST-PHY-132 to TEST-PHY-139 (WP-15); REQ-UI-018 by TEST-UI-134, REQ-UI-146 by TEST-UI-135, REQ-UI-147 by TEST-UI-136
  and REQ-UI-010 by TEST-UI-137 (WP-29). REQ-UI-141 (WP-29) has three criteria, AC-UI-141.1 to AC-UI-141.3, and TEST-UI-158 verifies all three; it is in the WP-29 gate.
- **Check procedure.** The rules of AC-IMPL-001.1 and AC-IMPL-001.2 are applied by the procedure of TEST-IMPL-001 (plan-integrity.md).
  Its result for this change: 0 requirements with zero or several owners, 0 gate tests undefined, 0 verifying tests missing
  from the owner's gate (91 were added in fixer-r11-impl, for example 32 to WP-29, 12 to WP-35 and 12 to WP-48), 0 dependencies on a later gate, no cycle, 62 packages each with its three fields.
  The rules are those of AC-VER-023.5; `python tools/specval.py --check --area IMPL` applies the steps and reports no error in the
  implementation files after fixer-r11-impl (TEST-IMPL-001 names that command).
- **Work packages:** **62** (WP-01 to WP-62; WP-51 to WP-62 added by WG-6849). Each has the three required fields. WP-49 owns REQ-IMPL-001 (defined in
  [plan-integrity.md](plan-integrity.md), realising REQ-PRD-116): the per-package field check, the single-owner check
  and the gate-order check are its acceptance criteria AC-IMPL-001.1 and AC-IMPL-001.2, verified by TEST-IMPL-001.
- **Scenario gate tests** (DEF-SCN-R3-950): TEST-SCN-601 to TEST-SCN-614 each appear in a completion gate
  of the package that delivers their subsystem (TEST-SCN-601, -609, -614 in WP-38; -602, -603, -608 in WP-37;
  -604 in WP-25; -605 in WP-44; -611 in WP-36; -612 in WP-39; -613 in WP-10; -606, -607, -610 in WP-48). Every AC-SCN
  identifier of REQ-SCN-601 to REQ-SCN-607 is verified by one of them.
- The `TEST-037` cross-reference in the fauna grammar is not a separate test (fauna `10-verification.md` section 6);
  AC-GRM-070.1 is verified by TEST-GRM-060, which is in the WP-12 gate.
- Identifiers and references are checked by `python tools/specval.py --check`.
- Noema build route: [noema-build-route.md](noema-build-route.md) names the Noema tasks and the packages that depend on them.
