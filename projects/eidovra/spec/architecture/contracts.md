# Cross-subsystem contracts

This document is the highest authority in the specification after the ADRs it cites. Every
subsystem document conforms to it. A conflict between a subsystem document and this document is
a deficiency against the subsystem document, unless an ADR records a change to this document.

It fixes the things every subsystem must agree on: the state and transition model, identity,
units, coordinate spaces, time, numerics and determinism, colour, randomness, rendering
authority, compute jobs, errors, and who owns which types, commands and queries.

## 1. Technology baseline

- Source of truth: the functional core is authored as Noema definitions and emitted as Rust and
  WGSL; the boundary is a trusted Rust runtime (ADR-0015). Everything below describes the code that
  runs.

- Language: Rust, edition 2024, for all application logic (ADR-0001). The pinned toolchain and
  crate versions live in `platforms/technology-baseline.md`, owned by PLAT.
- GPU: `wgpu` with WGSL shaders. Native backends: Vulkan, Metal, DX12. Browser: WebGPU only (ADR-1640); a
  browser without WebGPU is not supported. Missing capabilities are handled per §13 and `platforms/` (ADR-1641).
- UI: `egui`, hosted by `eframe` on native and in the browser.
- Browser: `wasm32-unknown-unknown`, `wasm-bindgen`. Generated bindings and a minimal bootstrap
  HTML/JS file are infrastructure only; they contain no application logic (ADR-0002).
- No React, TypeScript, Electron, or handwritten JavaScript application logic.

## 2. The functional core

The application is divided into a **functional core** (pure crates) and **boundary adapters**
(effectful crates). `architecture/` specifies the crate graph and the enforcement in detail; the
rules every subsystem must respect are:

1. Every domain operation is a pure function from explicit inputs to explicit outputs.
2. Domain public APIs take arguments by value or shared reference (`&T`). They never take `&mut`,
   never return references into hidden state, and never retain state between calls.
3. A function may mutate values it constructed itself and that no caller can observe (local
   builders, accumulators, a `Vec` being filled before it is returned). That is the only mutation
   the core allows.
4. No global mutable state, no `static mut`, no `thread_local!` state, no interior mutability
   (`Cell`, `RefCell`, `Mutex`, `RwLock`, atomics, `OnceCell`/`OnceLock` holding computed state)
   in core crates. Immutable `const` and `static` data without interior mutability is allowed.
5. No ambient authority in the core: no file system, network, clock, environment variables,
   process, thread spawning, GPU, or OS randomness.
6. Randomness comes only from explicit seeds (§12). Time comes only from explicit inputs (§8).
7. Collections whose iteration order is observable are ordered (`imbl::OrdMap`, `imbl::OrdSet`,
   `imbl::Vector`, `Vec`, `BTreeMap`). Hash-ordered iteration never influences a result.
8. Effects are data (`type:Effect`), executed only by boundary adapters (§5).
9. UI event handlers translate input into commands; they contain no domain logic.
10. Infrastructure adapters translate between effects and the outside world; they contain no
    domain logic.

## 3. State layers

All application state is one immutable value, `type:AppState`, made of layers with different
lifetimes. Every layer is plain, serializable data.

| Layer | Holds | Persisted | Undoable |
|---|---|---|---|
| `project` | Projects, documents and all authored content: assets, sprites, generators, scenes, art direction, overrides, export profiles | Yes, in the project store | Yes, through revisions |
| `session` | Open documents, active branch per (actor, document), undo cursors, selection per (actor, document), animation playback (`animation`), live simulation (`sim`), permissions, tool settings, colour picks, active jobs, agent sessions | Partly: tool settings and recent files as preferences | No (except as specified by PER for undo cursors) |
| `ui` | Workspace layouts, dock trees, panel state, viewport cameras, theme | Layouts and preferences only | No |
| `derived` | Content-addressed cache of derived data: generator outputs, renders, simulations, compiled exports | Optional cache files; never treated as source | Never; always reproducible |

A derived object that project data references by hash (for example a simulation recording that an
animation driver uses) is project data: it is stored in the project store, pinned, and never evicted
while referenced. Unreferenced derived objects stay in the derived layer (ADR-0017).

```rust
pub struct AppState {
    pub project: ProjectState,   // owned by DATA (types) and PER (lifecycle)
    pub session: SessionState,   // owned by ARCH
    pub ui: UiState,             // owned by UI
    pub derived: DerivedStore,   // owned by ARCH, policies by PERF
}
```

The content categories required by the brief map onto these layers and onto provenance
(`type:Provenance`, owned by DATA):

| Category | Where it lives | Identity | Invalidation |
|---|---|---|---|
| Authored source data | `project` | Authored id | Never invalidated; edited by commands |
| Procedurally generated data | `derived`, keyed by generator input hash; materialized into `project` only by an explicit bake | Derived id (§6.3) | Inputs' hash changes |
| Manual modifications | `project`, as override layers and edits anchored in an edit space (EDIT) | Authored id | Never; may enter conflict state |
| Derived representations | `derived` | Content hash | Inputs' hash changes |
| Simulation state | `session` (live sandbox) and `derived` (recorded runs) | Run id + step index | Config or input change; explicit reset |
| Rendered outputs | `derived` | Content hash of render request | Request hash changes |
| Compiled exports | `derived`, then written out by an effect | Content hash of export request | Request hash changes |

The composition rules of these categories (content classes, evaluation stages, product keys, references, overrides, corrections over generated output, bakes) are in [derived-content.md](derived-content.md); where a subsystem document disagrees with it on those questions, it wins (ADR-1500).

### 3.1 Document composition

A **project** holds documents, the project art direction, shared libraries (palettes, materials,
brushes, generator definitions) and export profiles. A **document** is the unit that is opened in a
tab, versioned on branches and saved. One document type holds every kind of content, so a creature,
a sprite, a tree and a forest scene never need incompatible architectures:

```rust
pub struct Document {
    pub id: Id<Document>,
    pub kind: DocumentKind,                       // hint for the default workspace only
    pub assets: OrdMap<Id<Asset>, Asset>,         // semantic assets: node trees with components
    pub sprites: OrdMap<Id<Sprite>, Sprite>,      // pixel editor-compatible frame/layer/cel stacks
    pub generators: OrdMap<Id<GeneratorInstance>, GeneratorInstance>,
    pub scenes: OrdMap<Id<Scene>, Scene>,
    pub clips: OrdMap<Id<Clip>, Clip>,
    pub overrides: OrdMap<Id<OverrideLayer>, OverrideLayer>,
    pub render_bindings: OrdMap<Id<RenderBinding>, RenderBinding>,   // REN (rulings-r1 R4.5)
    pub conflicts: OrdMap<Id<Conflict>, Conflict>,
    pub art_direction: Option<ArtDirection>,      // document-level override of the project's
    pub export_profiles: OrdMap<Id<ExportProfile>, ExportProfile>,
    pub metadata: DocumentMetadata,
}
```

DATA owns the exact field list; the composition rules are fixed here:

- An **asset** is a tree of nodes; each node has a `Transform` and a set of typed components
  (geometry, surface, material, skeleton, skin, sockets, colliders, physics bodies, constraints,
  animation bindings, render layer, export metadata). Assets can be authored by hand, produced by
  a generator instance, or both.
- A **sprite** is the pixel editor-compatible raster model (frames, layers, cels, tags, slices,
  tilesets, palette). A traditional pixel art document is a document with sprites and no assets.
- A **render binding** connects an asset view (asset, camera/projection, animation, frame range)
  to a sprite: the bound sprite's *derived layers* are rendered by the canonical renderer and are
  read-only; its *override layers* (EDIT) hold manual edits anchored in a chosen edit space. The
  pixel editor edits overrides and plain raster layers with the same tools.
- A **scene** places asset instances in world space; scenes reference assets in the same document
  or in other documents of the project by id.

## 4. Transition and query

The canonical transition is

```rust
pub fn transition(state: &AppState, envelope: &CommandEnvelope)
    -> Result<(AppState, Vec<Effect>), CommandError>;
```

and the canonical query is

```rust
pub fn query(state: &AppState, envelope: &QueryEnvelope) -> Result<QueryResult, QueryError>;
// QueryEnvelope { actor: ActorId, request: QueryRequest }; authorized as data (rulings-r1 R2.2)
```

```rust
pub struct CommandEnvelope {
    pub id: CommandId,                         // unique per actor; supplied by the caller
    pub actor: ActorId,                        // human user, agent session, CLI, test
    pub replica: ReplicaId,                    // id-allocation namespace of the writer (§6.2)
    pub issued_at: Timestamp,                  // metadata only (§8)
    pub precondition: Option<Precondition>,    // e.g. expected revision of the target branch
    pub mode: ExecutionMode,                   // Execute | DryRun
    pub command: Command,
}

pub enum ExecutionMode { Execute, DryRun }
```

- `transition` is total over its input type: it returns `Ok` or a typed `CommandError`; it never
  panics on any input (verified by fuzzing; see VER).
- On `Err`, the state is unchanged; the caller keeps the input state.
- `DryRun` returns exactly the state and effects `Execute` would; the runtime executes none of
  them, and descriptions come from the pure `describe_effects` (ADR-0111). The caller discards the
  state unless it chooses to show it as a preview.
- A `Command::Transaction(Vec<Command>)` applies its commands in order and is atomic: the first
  error aborts it and the whole transaction returns that error with the index of the failing
  command.
- Results of effects re-enter the core as commands (`Command::EffectResult`). The core never waits.
- `query` never changes state and has no effects.

The `Command` and `QueryRequest` enums are namespaced (§9). The mapping from a command identifier
to the enum is mechanical: `cmd:layer.create` is `Command::Layer(LayerCommand::Create(..))`
and serializes in JSON as `{"cmd": "layer.create", "args": {...}}`. Its MCP tool name is the
command id with `.` replaced by `_` (`layer_create`; ADR-0800). ARCH specifies the full
enum shape; each namespace owner specifies its variants.

## 5. Effects

```rust
pub enum Effect {
    Store(StoreRequest),          // persistence adapter (PER)
    Job(JobRequest),              // compute adapter: run a pure job off the UI thread (§14)
    CancelJob(JobId),
    Gpu(GpuRequest),              // GPU adapter: resource uploads and render submissions (REN)
    Clipboard(ClipboardRequest),  // platform clipboard (PLAT)
    WriteFiles(FileWriteRequest), // write files outside the project store, e.g. exports (PLAT)
    PickFile(FilePickRequest),    // platform file dialogs / browser file access (PLAT)
    Timer(TimerRequest),          // ask to be sent a Tick command at a time (playback, autosave)
    Notify(Notification),         // user-visible notification (UI)
    Emit(DomainEvent),            // notify subscribers: MCP clients, panels, automation (MCP)
    OpenExternal(ExternalTarget), // open a URL or reveal a file (PLAT)
    Log(LogRecord),               // diagnostics log (ARCH)
    SampleWindowPixel(WindowPixelRequest),   // read one pixel of the application's own last presented frame (PLAT; ADR-1273)
    SampleDesktopPixel(DesktopPixelRequest), // one interactive pick of a desktop pixel outside the window, native hosts only (PLAT; ADR-1273)
    Sync(SyncRequest),            // exchange objects and branch heads with the hosted service (SVC; ADR-1602)
}
```

Each effect carries an `EffectId` derived from the command id and the effect's index, so results
correlate deterministically. Effects of one transition are executed in list order by the
`EffectRunner` boundary; independent effects may run concurrently only where the effect's owner
says so. An effect that fails produces an `EffectResult` with a typed failure; it never panics the
application.

Each variant has an `eff:` identifier (identifiers.md section 2.2). The request type's owner is
named in the enum comments above; failure codes are the owner's.

| Effect | Variant and owner of its request type |
|---|---|
| `eff:Store` | `Effect::Store(StoreRequest)`, PER |
| `eff:Job` | `Effect::Job(JobRequest)`, ARCH (job kinds are listed in architecture/effects-jobs.md) |
| `eff:CancelJob` | `Effect::CancelJob(JobId)`, ARCH |
| `eff:Gpu` | `Effect::Gpu(GpuRequest)`, REN |
| `eff:Clipboard` | `Effect::Clipboard(ClipboardRequest)`, PLAT |
| `eff:WriteFiles` | `Effect::WriteFiles(FileWriteRequest)`, PLAT (rulings-r1 R2.6, ADR-0126) |
| `eff:PickFile` | `Effect::PickFile(FilePickRequest)`, PLAT |
| `eff:Timer` | `Effect::Timer(TimerRequest)`, ARCH (owner-named wake contributions, ADR-0149) |
| `eff:Notify` | `Effect::Notify(Notification)`, UI |
| `eff:Emit` | `Effect::Emit(DomainEvent)`, ARCH type, delivered by MCP and the panels |
| `eff:OpenExternal` | `Effect::OpenExternal(ExternalTarget)`, PLAT |
| `eff:Log` | `Effect::Log(LogRecord)`, ARCH |
| `eff:SampleWindowPixel` | `Effect::SampleWindowPixel(WindowPixelRequest)`, PLAT (ADR-1273) |
| `eff:SampleDesktopPixel` | `Effect::SampleDesktopPixel(DesktopPixelRequest)`, PLAT (ADR-1273) |
| `eff:Sync` | `Effect::Sync(SyncRequest)`, SVC (`service/sync.md` §2, ADR-1602) |
| `eff:Effect` | not a sixteenth variant: the head of an `each(Xs, X, Effect(X))` element of a decision table (mechanical-forms.md section 3.1) whose effects are produced by an owner (the subscribers of `cmd:app.tick`, the sub-commands of `cmd:txn.apply`, the owner handler of `cmd:effect.result`) and may be any of the fifteen variants above |

## 6. Identity

### 6.1 Id representation

```rust
pub struct Id<T> { raw: u128, _kind: PhantomData<fn() -> T> }
```

- Bit 127 is the **origin bit**: `0` = authored, `1` = derived.
- **Authored ids**: bits 64..=126 hold the `ReplicaId` (63 bits), bits 0..=63 a counter.
- **Derived ids**: `x` is the three-byte entity prefix of the id's type followed by
  `canonical_encoding(DerivationKey)`. The first 16 bytes of
  `blake3::derive_key("eidovra.derived-id.v1", x)` (BLAKE3 derive-key mode), read little-endian,
  masked to bits 0..=126, with bit 127 set (ADR-0145 item 1, `data-model/identity.md` section 3.1;
  rulings-r1 R3.1).
- Text form: `<prefix>_<26 Crockford base32 chars>` of the 128-bit value, big-endian. The prefix
  is fixed per type (`ast_` asset, `nod_` node, `lay_` layer, ...). DATA owns the prefix table.
- Ids are opaque. Nothing may derive meaning from an id except its origin bit.
- Ids are never reused within a project, including after deletion.

### 6.2 Authored id allocation

`ReplicaId` is supplied in every `CommandEnvelope`. The boundary obtains it when a session, agent
session or CLI run starts: from OS entropy on first use, persisted per installation and per agent
session. The core treats it as input data. The next counter value for each replica is part of
`ProjectState` (`id_counters: OrdMap<ReplicaId, u64>`); allocating an id is a pure state change.
Two writers with different replicas can never allocate the same id, so branches made by different
agents merge without id collisions.

### 6.3 Derived id allocation

Every entity produced by a generator gets a derived id from its `DerivationKey`:

```rust
pub struct DerivationKey {
    pub root: DerivationRoot,                       // GeneratorInstance(Id) | ScatterRule(Id) (R3.2)
    pub node_path: Vec<GenNodeKey>,                 // stable keys of generator graph nodes
    pub semantic_key: SmolStr,                       // e.g. "leg.front.left", "branch"
    pub ordinal: u32,                                // index among siblings with the same semantic key
}
```

Because the key does not include parameter values or seed, re-running a generator with different
parameters keeps the ids of entities that still exist in the same structural role. That is what
lets manual overrides survive regeneration (EDIT). SYN specifies how semantic keys and ordinals
are assigned so they are stable under parameter changes.

### 6.4 Reference validity

References between entities are ids, never pointers or indices. DATA specifies, for every
reference field, what happens when the target is deleted (cascade, nullify, or reject) and how
references are remapped on duplication and import. A dangling reference is a validation error,
never undefined behaviour.

## 7. Units and coordinate spaces

### 7.1 Units

| Quantity | Unit | Rust representation |
|---|---|---|
| Length (world, object, bone space) | metre | `f64` |
| Raster position | pixel index | `i32` |
| Sub-pixel position (raster, screen) | pixel | `f64` |
| Angle | radian | `f64` |
| Mass | kilogram | `f64` |
| Simulation time | second, as `step_index / step_rate` | `u64` step, `u32` steps per second |
| Timeline time | microsecond | `TimeUs(i64)` |
| Sprite frame duration | millisecond (pixel editor-compatible) | `u32` |
| Force | newton | `f64` |
| Colour channel | 8-bit encoded value, or linear `f32` where stated | `u8` / `f32` |

**Angles in the interface.** Every stored angle and every angle in a command, a query or a formula is in radians (`Angle` of `rendering/material-lighting.md`). The editor shows and edits degrees and converts at the widget edge: a degree field multiplies by `pi / 180` when it builds the command value and a display multiplies by `180 / pi`. The conversion is in the boundary and in no core crate (owner decision 2026-12-13, WG-6860). Hue (HSL and HSV hue, palette-tools `hue_shift_*`, pixel editor hue fields) is a colour-space coordinate, not a geometric angle, and stays in degrees.

The project's art direction defines `pixels_per_metre` (`f64`, `> 0`, default `16.0`): the number
of output pixels that one world metre spans along the projection's horizontal axis at zoom 1.

### 7.2 Spaces

| Space | Origin and axes | Handedness |
|---|---|---|
| World | Scene origin; +X right (east), +Y up, +Z toward the viewer (south). Ground plane is XZ at Y = 0 | Right-handed |
| Object (node-local) | Node origin; same axes as world, transformed by the node's `Transform` | Right-handed |
| Bone-local | Bone head; +X from head to tail, +Y the bone's up vector at rest, +Z = X × Y | Right-handed |
| Surface | `(part, u, v)`, `u, v ∈ [0, 1]`, parameterization defined per geometry kind by GEO | — |
| Raster (sprite/canvas) | Top-left corner of the canvas; +x right, +y down; pixel `(x, y)` covers `[x, x+1) × [y, y+1)`, centre `(x+0.5, y+0.5)` | — |
| Screen (viewport) | Top-left of the viewport in egui logical points; +x right, +y down | — |

Transforms map child space to parent space: `world = parent.world ∘ local`. GEO owns `Transform`
(translation, unit quaternion rotation, non-uniform scale; composition and inverse rules).

### 7.3 Projection

REN owns `type:Projection`: an affine map from world space to raster space plus a depth value.
Every projection satisfies these conventions:

- It is parallel (orthographic or axonometric) **or** a perspective projection, by `ProjectionFamily`.
  A parallel projection has no perspective division. A perspective projection
  (`ProjectionFamily::Perspective`, owner-decided 2026-12-12, ADR-1517) divides by the view-axis distance in the exact
  integer pipeline of `rendering/projection.md` section 2.3 and `rendering/pixel-3d.md` section 3.1: transforms in `f64`
  without FMA, screen positions rounded half to even to 1/256 pixel, depth to `2^-16` m, attributes interpolated
  perspective-correctly in `i128` integers. A perspective result is bit-identical on every supported platform, as every
  other canonical result is (section 10). The default projection of every camera stays parallel (`DEFAULT_PROJECTION`);
  perspective is chosen per camera, never implied.
- The viewport's free inspection camera (`PerspectiveInspect`, UI session state) is a separate thing: it is never a
  `Projection`, never occurs in a `RenderRequest` and produces no canonical pixels. Only a camera whose
  `Projection.family` is `Perspective` renders perspective into canonical pixels.
- **Depth increases toward the viewer.** Of two surfaces covering one pixel, the one with the
  larger depth is in front.
- World +X maps to raster +x. World +Y maps to raster −y (up on screen).

## 8. Time

- `Timestamp(i64)`: Unix epoch milliseconds, UTC. Supplied in `CommandEnvelope::issued_at` and in
  effect results. Used as metadata (revision times, audit logs), for scheduling, and to advance
  session playback state (playheads, the live sandbox's owed step count) from explicit
  `Command::App(AppCommand::Tick { now })` commands. It never changes a generated, rendered,
  simulated or exported result (rulings-r1 R2.5).
- Playback, autosave and other periodic behaviour work through `Effect::Timer` and the resulting
  `Command::App(AppCommand::Tick { now })`.
- Simulation advances only by a step count: explicit step commands, jobs that carry a count, or
  the core's conversion of tick times into an owed step count for the live sandbox. A simulation
  result depends only on its initial state, inputs and step count; recordings store counts, never
  times.

## 9. Namespace and type ownership

### 9.1 Command and query namespaces

A namespace's owner is the only directory that defines commands (`cmd:`) and queries (`qry:`) in
it. Other subsystems reference them.

| Owner | Namespaces |
|---|---|
| ARCH | `app`, `txn`, `effect`, `diag`, `job`, `dep` (derived-content.md §8, ADR-1502) |
| PER | `project`, `document`, `history`, `revision`, `branch`, `autosave`, `catalog`, `external` (persistence/asset-catalog.md, external-changes.md; WG-6849) |
| DATA | `asset`, `node`, `component`, `validate` |
| SYN | `generator`, `variation` |
| GEO | `geometry`, `model` (model import and modifiers, geometry/model-import.md; WG-6849) |
| RAS | `palette`, `dither`, `hw` (raster/dither-brush.md, hardware-profiles.md; WG-6849) |
| PXL | `sprite`, `frame`, `layer`, `cel`, `tag`, `slice`, `tileset`, `tilemap`, `mask`, `draw`, `brush`, `transform`, `clipboard`, `image`, `grid`, `guide`, `tool`, `color`, `onion`, `sheet`, `script`, `extension` |
| EDIT | `override`, `conflict`, `bake`, `fx`, `smart`, `vector`, `font`, `refboard`, `input` (editor/non-destructive/; `input` is a preference namespace with no history entry; WG-6849) |
| REN | `render`, `camera`, `channel`, `lighting` (no `light` namespace: lights are art direction and scene objects, rulings-r1 R9.1; `lighting` is the preview and bake of lighting presets, rendering/material-lighting.md; WG-6849) |
| ART | `artdir`, `material` |
| RIG | `rig`, `bone`, `ik`, `skin`, `socket`, `pose` (these include the mesh, outfit and constraint commands of `rigging/`, animation request C-2, confirmed 2026-12-12) |
| PHY | `physics`, `sim` |
| ANI | `anim`, `clip`, `key`, `curve`, `animstate` |
| ENV | `scene`, `terrain`, `biome`, `scatter`, `tilelayer`, `tilerule` (environments/tile-layers.md, tile-rules.md; WG-6849) |
| EXP | `export` |
| MCP | `agent` |
| SEC | `permission` |
| UI | `ui`, `workspace`, `panel`, `viewport`, `selection`, `prefs` |
| COL | `live` (collaboration/live-undo.md; ADR-1603) |
| PLAT | `embed` (the embedding host: ABI information, input and token validation, canvas damage planning, the pairing of an embedding host; platforms/embedding.md, ADR-1169) |

Panels never get private command namespaces: a panel that edits layers issues `layer.*` commands.

`selection.*` is the object selection (which nodes, layers, bones, scene objects are selected;
session state, not undoable). `mask.*` is the pixel selection of a sprite (document state,
undoable, pixel editor-compatible).

### 9.2 Type ownership

A type is defined (with `type:` and a Rust block) only by its owner. Other documents reference it.

| Owner | Types (non-exhaustive; the owner adds the rest of its domain) |
|---|---|
| ARCH | `AppState`, `SessionState`, `DerivedStore`, `CompositeKey`, `SpriteComposite`, `CommandEnvelope`, `Command`, `ExecutionMode`, `Precondition`, `QueryRequest`, `QueryResult`, `QueryError`, `CommandError`, `Effect`, `EffectId`, `EffectResult`, `JobRequest`, `JobKind`, `JobId`, `ActorId`, `CommandId`, `DomainEvent`, `Seed`, `StreamKey`, `TimerKey`, `TimerRequest`, `WakeSource`, `DetailValue`, `ErrorDetails`, `QueryEnvelope`, `ContentClass`, `EvalStage`, `ProductKey`, `ProductHost`, `ImpactReport`, `BakeStamp`, `TxnTemplate` (derived-content.md, bulk-operations.md) |
| DATA | `Id`, `ReplicaId`, `Timestamp`, `ContentHash`, `ProjectState`, `Project`, `Document`, `DocumentKind`, `Asset`, `Node`, `Component`, `Provenance`, `DerivationKey`, `SchemaVersion`, `SemanticTag` |
| GEO | `Transform`, `Vec2`, `Vec3`, `Quat`, `Aabb2`, `Aabb3`, `Polyline`, `Polygon`, `Mesh2`, `Mesh3`, `Curve`, `Shape`, `SurfaceParam` |
| RAS | `PixelBuffer`, `Tile`, `TileCoord`, `ColorMode`, `Rgba8`, `Gray8`, `PaletteIndex`, `Palette`, `BlendMode`, `RasterMask` |
| PXL | `Sprite`, `Frame`, `Layer`, `LayerKind`, `Cel`, `Tag`, `Slice`, `Tileset`, `Tilemap`, `Brush`, `InkMode`, `ToolSettings`, `ToolId`, `Grid`, `Guide` |
| EDIT | `OverrideLayer`, `EditSpace`, `EditAnchor`, `Conflict`, `ConflictResolution`, `BakeRequest` |
| SYN | `Generator`, `GenGraph`, `GenNode`, `GenNodeKey`, `GenType`, `GenValue`, `GeneratorInstance`, `ResourceLimits`, `GenError`, `GenerationOutput`, `VariationSet`, `SemanticKey` |
| GRM | Grammar parameter and plan types (`CreaturePlan`, `TreePlan`, ...) |
| REN | `Projection`, `Camera`, `RenderRequest`, `RenderOutput`, `ViewSpec`, `DepthImage`, `GpuRequest`, `GpuOutput`, `PassTimings`, `GpuLimits`, `RenderBinding`, `FrameRange` |
| ART | `ArtDirection`, `ColorRamp`, `DitherPattern`, `OutlinePolicy`, `ShadingBands`, `Material`, `Pattern` |
| RIG | `Skeleton`, `Bone`, `BoneId`, `JointLimit`, `Pose`, `SkinWeights`, `IkChain`, `IkTarget`, `PoleTarget`, `Socket`, `ContactPoint` |
| PHY | `PhysicsBody`, `Collider`, `Constraint`, `PhysicalMaterial`, `SimConfig`, `SimState`, `ForceField`, `SimRecording` |
| ANI | `Clip`, `Channel`, `ChannelTarget`, `Keyframe`, `AnimCurve`, `AnimLayer`, `AnimStateMachine`, `AnimEvent`, `TimeUs`, `AnimationBinding`, `AnimPlayback` (stored in `SessionState.animation`) |
| ENV | `Scene`, `SceneObject`, `Terrain`, `Biome`, `ScatterRule`, `InstanceSet`, `SpatialIndex`, `LodPolicy`, `LayerPartition` |
| EXP | `ExportProfile`, `ExportTarget`, `ExportManifest`, `AtlasLayout`, `CompiledPackage` |
| PER | `Revision`, `RevisionId`, `Branch`, `BranchId`, `ObjectRef`, `StoreRequest`, `UndoStack`, `Checkpoint`, `Migration` |
| MCP | `AgentSession`, `McpToolDescriptor` |
| SEC | `Capability`, `CapabilityGrant`, `Permission` |
| UI | `UiState`, `DockTree`, `WorkspaceId`, `WorkspaceLayout`, `PanelId`, `ViewportState`, `Preferences` |
| DS | `ThemeTokens` |
| PERF | `BudgetConstant`, `HardwareClass`, `WorkloadManifest`, `ReferenceWorkload`, `MemoryAccount`, `ReductionTree`, `FlattenedTileKey`, `RunRecord`, `BenchmarkSummary`, `Verdict` |

## 10. Numerics and determinism

The same inputs produce bit-identical domain outputs on every supported platform (native x86-64,
native aarch64, wasm32). To make that true:

1. Continuous domain quantities are `f64`. GPU-side data is `f32` and is never fed back into the
   domain state.
2. Only IEEE 754 operations that are correctly rounded are used directly: `+ − × ÷`, `sqrt`,
   comparisons, conversions. Rust never contracts these into FMA, and `mul_add` is not used in the
   core.
3. Transcendental and power functions (`sin`, `cos`, `tan`, `atan2`, `exp`, `ln`, `pow`, `cbrt`,
   `hypot`, ...) come from the pure-Rust `libm` crate through the `eidovra-math` wrapper, never
   from `std` methods that call platform libm; GEO defines its own vector types (rulings-r1
  R1.3). Under ADR-0015 they are Noema definitions (Noema WG-6582).
4. NaN and infinity are never stored in domain state. Validation rejects them at every boundary
   (command payloads, deserialization). An operation that could produce one checks and returns a
   typed error instead.
5. Parallel computation in the core must give the same result as sequential computation:
   reductions use a fixed tree shape that depends only on the input length, never on thread count
   or scheduling; `fixed_tree_reduce` is the only core reduction (ADR-1065).
6. Integer raster operations are exact.
7. Where floating-point output is quantized (to pixels, to palette indices), the rounding rule is
   stated by the owner (default: round half to even for `f64 → integer` conversions; ties in
   nearest-colour search go to the lowest palette index).

## 11. Colour

- Pixel data uses the three pixel editor colour modes, owned by RAS: **RGBA** (8-bit sRGB-encoded,
  straight alpha), **Grayscale** (8-bit value + 8-bit alpha), **Indexed** (8-bit index into the
  sprite palette, with a designated transparent index).
- Layer compositing of pixel data is defined on 8-bit encoded values with exact integer formulas
  (RAS), so manual pixel art composites identically to pixel editor where the pixel editor's behaviour is the
  parity baseline.
- Shading and lighting in the synthesis renderer compute in linear-light `f64`, then convert to
  sRGB and quantize to the art direction's palette.
- Nearest-colour selection uses squared Euclidean distance over the integer Q12 OKLab tables of
  RAS (`raster/colour-modes.md` section 8.4, ADR-0361), in line with ADR-0016; ties go to the
  lowest index. `f64` OKLab is only the reference from which the tables are generated.
- GPU textures holding pixel data use `Rgba8Unorm` with encoded values (not `Rgba8UnormSrgb`), so
  the GPU composites the same encoded values the CPU does. Display conversion is the last step.

## 12. Randomness

```rust
pub struct Seed(pub u64);
pub struct StreamKey(SmolStr);   // private; StreamKey::new is the only constructor (ADR-0112)
```

- `Seed::derive(self, key: &StreamKey) -> Seed` = the first 8 bytes, little-endian, of
  `blake3::derive_key("eidovra.seed.v1", self.0.to_le_bytes() || key.as_bytes())` (derive-key
  mode, ADR-0103).
- `draw_u64(seed: Seed, index: u64) -> u64` = SplitMix64 finalizer applied to
  `seed.0.wrapping_add(index.wrapping_mul(0x9E37_79B9_7F4A_7C15))`:
  `z = (z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB; z ^ (z >> 31)`
  (wrapping multiplications).
- `draw_unit_f64(seed, index) = (draw_u64(seed, index) >> 11) as f64 * 2^-53`, in `[0, 1)`.
- Generators draw from streams derived by semantic key (`seed.derive("leg.front.left")`) so that
  adding or removing one part does not shift the random values of unrelated parts.
- No other source of randomness exists in the core. OS entropy is used only by boundaries, only
  to create seeds and replica ids that then enter the core as data.

## 13. Rendering authority

- The **canonical renderer** (`eidovra-render-core`, REN) is CPU code in the functional core. It
  produces every exported image, every golden image, and every value shown by pixel inspection.
  Its output is bit-identical on every platform.
- The **GPU renderer** (`eidovra-gpu`, REN, boundary) renders the interactive viewport. It never
  produces a saved, exported, hashed or inspected value.
- **One rule for CPU against GPU (owner decision of 2026-12-13, ADR-1561).** The CPU result is
  canonical everywhere. A GPU path is **exact** when every stage it runs is the integer-only
  stage of ADR-0016 (32-bit intermediates, specified once, emitted for both) and a conformance row
  states zero differing bytes against the canonical result; for such a path the GPU image equals
  the canonical image bit for bit, and a difference is a defect of the GPU path. Every other GPU
  path is a **GPU preview** (`term:gpu-preview`): a stage that needs 64-bit or wider integer
  intermediates, `f64`, or a transcendental function (the perspective division and
  perspective-correct interpolation of ADR-1517, shader-expression nodes outside the exact subset
  such as `noise3`) is evaluated approximately or not at all on the GPU, is labelled `approximate`
  where it is shown, and is covered by no criterion that claims equal bytes with the CPU: its
  criterion states a tolerance or that the viewport shows the canonical result. Every other file
  that says the GPU equals the CPU refers to this rule and to the exact-path conformance rows,
  and does not restate it.
- **GPU preview** (`term:gpu-preview`): A GPU image of a stage that is not exact under the rule of contracts section 13; it is shown labelled approximate, is replaced by the canonical CPU result for any saved, exported, hashed or inspected value, and carries no equal-bytes claim.
- When a GPU capability is missing (no compute shaders, no storage buffers, small limits), the
  feature falls back to the canonical CPU path. No feature is removed; only its speed changes.
  PLAT and REN list every such fallback. Presentation of the interface itself requires a GPU
  adapter (a software adapter such as WARP or llvmpipe qualifies); the fallback covers feature
  paths, not presentation (rulings-r1 R5.2).

## 14. Compute jobs

- Expensive pure work (generator evaluation, canonical renders, simulation runs, compilation,
  validation) runs as a **job**: `Effect::Job(JobRequest)` names a `JobKind` (an enumerated pure
  function) and its input by value or by `ContentHash`.
- A job function is pure. It is split into resumable steps, `step(JobState) -> Step<JobState,
  Output>` where `Step` is `Continue(state, Progress)` or `Done(output)`, so progress reporting
  and cancellation happen between steps without shared state.
- Native: a thread pool in the jobs adapter runs steps. Browser: a pool of Web Workers, each a
  separate instance of the same wasm module, exchanges job inputs and outputs as canonical bytes;
  no shared memory and no nightly atomics are required (ADR-0005).
- Job outputs are content-addressed and land in `DerivedStore` through `Command::EffectResult`.
- Cancellation discards the job's pending steps; a result for a cancelled job is ignored.
- `JobKind` contains at least the kinds of rulings-r1 R2.7, including `CanonicalRender` for the
  ordered frames of a render chain; architecture/effects-jobs.md lists them all.
- Pure work whose bound is a named constant may run inside `transition` instead of as a job
  (ADR-0471, ADR-1063).

## 15. Persistence model (summary)

PER owns the detail. Fixed here:

- The project is a content-addressed object store: objects are canonical binary encodings
  (serde + `postcard`, ordered maps only) addressed by BLAKE3 hash, plus named refs (branches).
- A revision is an immutable snapshot root plus parents, the commands that produced it, and
  metadata. History is a DAG. Undo and redo move a session's cursor along its branch's history.
- Native storage: a single project file (append-only pack with checksummed records) or an
  unpacked project directory. Browser storage: the Origin Private File System, with the File
  System Access API or upload/download for opening and saving files outside it.
- Platform storage code never appears in the core; the core only emits `StoreRequest`s.

## 16. Errors

```rust
pub struct CommandError {
    pub code: ErrorCode,          // stable code, e.g. "layer.not_found" (err:layer.not_found)
    pub message: String,          // human-readable, English
    pub path: Vec<PathSegment>,   // location in the payload or the document
    pub details: ErrorDetails,    // typed, per-code payload; serializes to JSON for MCP
}
```

- Each subsystem defines its error codes as `err:` identifiers in its own namespaces (§9.1, plus
  `platform` for PLAT, `store` for PER, `keymap` and `format` for PXL, `grm` for GRM, `room` for COL, and `sync`,
  `auth`, `account`, `share` and `svc` for SVC, whose service requests are not core commands: `service/index.md`) and a typed
  Rust error enum that maps one-to-one onto them.
- Every command definition lists the error codes it can return.
- Errors are values. The core never panics on reachable input; `unwrap`, `expect`, indexing that
  can fail, and arithmetic that can overflow are denied in core crates by lints (ARCH).

## 16a. Principal rulings

`architecture/rulings-r1.md` records the principal's rulings on round-1 contract issues. They bind with
the authority of this document.

## 17. Rules for every subsystem specification

1. Do not define a type, command, query or error outside your ownership (§9). Reference the owner.
2. Do not introduce a second representation of a concept that already has an owner. If the owner's
   representation lacks something you need, record a deficiency against the owner.
3. Every requirement has acceptance criteria with a verification method and a class.
4. Every command lists its errors, its undo behaviour and its surfaces.
5. State every numeric constant, tolerance, limit and default you rely on.
6. Name every algorithm precisely enough to implement it, with its inputs, outputs, complexity
   and failure behaviour. Where a published algorithm is used, cite it and state every parameter.
7. Platform differences go through `platforms/` and the effect boundary, never into the core.
