# Crate graph

Owner: ARCH. Subsystem index: [index.md](index.md).

This document fixes every crate of the Cargo workspace, its class (core or boundary), its owner
area, and the only dependency edges permitted between crates. It is the authority for `Cargo.toml`
files. A crate that is not listed here does not exist; a dependency edge that is not listed here is
forbidden.

## 1. Classes

| Class | Meaning | May use |
|---|---|---|
| `core` | Pure functional core (contracts §2). No effects, no hidden state. | Pure Rust, `std::collections`, `std::sync::Arc`, `core` and `alloc` items, the allowed external crates in §4 |
| `boundary` | Effectful adapter or host, the trusted runtime of ADR-0015. Translates effects and external input into commands and back. Contains no domain logic. | Everything in §4 plus the platform, GPU, window, file, network and thread APIs of its platform |
| `tool` | Build-time or test-time tooling. Never linked into an application binary. | Any std and any external crate listed for tools in §4 |

Two further rules hold for every class: a crate has exactly one owner area (contracts §9), whose writer owns
its types, commands, queries and errors (a crate may host a type that another area owns, as ADR-0144 does for `HostSnapshot`); and a crate's class is never changed by a code change, only by a new ADR.

### 1.1 Emitted and trusted crates (ADR-0015, rulings-r1 R1.4)

- **Emitted crates** are the `core` crates. Their source of truth is a set of Noema definitions, emitted as Rust
  (ADR-0015); Noema's kernel guarantees purity and totality, and archlint checks the rules of §3 to §5 on the emitted code as a regression.
- **Trusted-runtime crates** are the `boundary` crates: hand-written Rust in Noema's trusted base. The rules of §3 to §5
  hold for them as dependency rules, and the conformance suite (verification/) checks their behaviour.
- **Tool crates** are unchanged.

Each crate records which it is: `[package.metadata.eidovra] source = "noema"` for a core crate, `source = "trusted"` for a boundary crate, and no `source` key for a tool crate (ARCH-LINT-002; ADR-0137).

## 2. Crate list

### 2.1 Core crates (pure)

| Crate | Owner | Responsibility |
|---|---|---|
| `eidovra-math` | ARCH | The only source of transcendental functions and rounding rules (contracts §10). Its elementary functions (`eidovra_math::trig` and the rest) are Noema definitions emitted as Rust (ADR-0015, Noema WG-6582). Until they exist, the interim implementation wraps the `libm` crate (technology-baseline §2.2, ADR-0008). Provides `fixed_tree_reduce`, the only core reduction (ADR-1065, rulings-r1 R2.9); its signature takes no tree parameter and derives the tree from the input length (ADR-1075, which supersedes ADR-1065 for the signature). |
| `eidovra-seed` | ARCH | `Seed`, `StreamKey`, `draw_u64`, `draw_unit_f64` ([seeds.md](seeds.md)). |
| `eidovra-base` | DATA | `Id<T>`, `ReplicaId`, `Timestamp`, `ContentHash`, `SchemaVersion`, `SemanticTag`, `DerivationKey`, the canonical encoder, id prefix table, and the `budgets` module holding `DERIVED_BUDGET_NATIVE`, `DERIVED_BUDGET_BROWSER` and the job byte budgets (ADR-0117). |
| `eidovra-geometry` | GEO | `Transform`, vectors, curves, meshes, spatial primitives. |
| `eidovra-raster` | RAS | `PixelBuffer`, colour modes, `Rgba8`, `Palette`, compositing, `RasterMask`. |
| `eidovra-design` | DS | `ThemeTokens` as plain data. No egui types. |
| `eidovra-art` | ART | `ArtDirection`, `ColorRamp`, `DitherPattern`, `OutlinePolicy`, `ShadingBands`, `Material`, `Pattern`. |
| `eidovra-pixel-editor` | ASE | `Sprite`, `Frame`, `Layer`, `Cel`, `Tag`, `Slice`, `Tileset`, `Tilemap`, `Brush`, `ToolSettings`, all `ASE` command enums and their pure operations. |
| `eidovra-edit` | EDIT | `OverrideLayer`, `EditSpace`, `EditAnchor`, `Conflict`, bake. |
| `eidovra-synth` | SYN | Synthesis language, kernel, `SemanticKey` (ADR-0017) and the grammars module (GRM). |
| `eidovra-rig` | RIG | `Skeleton`, `Bone`, `Pose`, `SkinWeights`, IK. |
| `eidovra-physics` | PHY | `PhysicsBody`, `Collider`, `Constraint`, `SimConfig`, `SimState`, solvers. |
| `eidovra-anim` | ANI | `Clip`, `Channel`, `Keyframe`, `TimeUs`, `AnimStateMachine`, `AnimationBinding` and `AnimPlayback` (ADR-0017). |
| `eidovra-env` | ENV | `Scene`, `Terrain`, `Biome`, `ScatterRule`, spatial index, LOD. |
| `eidovra-render-core` | REN | Canonical CPU renderer, `Projection`, `Camera`, `RenderRequest`, `RenderOutput`, and the data types `GpuRequest`, `GpuOutput`, `PassTimings`, `GpuLimits`, `RenderBinding` and `FrameRange` (rulings-r1 R1.1, R4.5; ADR-0017). `RenderBinding` lives here because `Document` holds it (data depends on this crate). No light type: the key light is `ArtDirection.light`, and further lights are ENV scene objects (rulings-r1 R9.1). |
| `eidovra-synth-render` | SYN | Implements `RasterizeProvider` (ADR-0262) with the REN canonical renderer, and holds the `GeneratorEval` evaluation that takes the provider as an argument (ADR-0270). Pure, so a core crate (ADR-0135). |
| `eidovra-export` | EXP | `ExportProfile`, `ExportTarget`, `ExportManifest`, atlas layout, format encoders. |
| `eidovra-security` | SEC | Plain data `Capability`, `CapabilityGrant`, `Permission`, `PermissionState`, and the grant functions over them. `authorize` and its siblings are in `eidovra-core` (`authz`, ADR-0130). |
| `eidovra-store` | PER | Object store model, refs, revisions, history DAG, undo cursors, migrations. The storage adapters are separate boundary crates. |
| `eidovra-data` | DATA | Project composition: `ProjectState`, `Project`, `Document`, `Asset`, `Node`, `Component`, `Provenance`, validation. The aggregate of every domain crate's state types. |
| `eidovra-ui-model` | UI | `UiState` and its plain-data types: `DockTree`, `WorkspaceLayout`, `ViewportState`, `Preferences`, `Notification` (rulings-r1 R1.2), and the host-snapshot data types `HostSnapshot`, `FrameTimings`, `FrameSample` and `PairingStatus` (ADR-0144; owners ARCH, PERF and SEC, placed here so that `eidovra-ui` can name them). The selection types `SelectionTarget` and `SelectionScope` (owner UI, `frontend/interactions/selection-commands.md` §1) are defined here, because `UiState.selection_primary` names them and `eidovra-core` depends on this crate (ADR-0022 item 1). `UiState` holds only presentation of the selection (`selection_primary`, hover, marquee); the selection set itself is `SessionState` data in `eidovra-core` (rulings-r1 R10.1), built from these types. Holds no function of `AppState` and no palette search. |
| `eidovra-view` | UI | The pure view functions `view_*(&AppState) -> ViewModel`, and the view-model types (ADR-0123, rulings-r1 R1.2). It owns no palette search: the view functions call the pure functions of the `ui_queries` module of `eidovra-core` (palette search, `derive_menu_context`, menu state, status bar, notifications, modal stack, canvas cursor; ADR-0022 item 2). Depends on `eidovra-core` and `eidovra-ui-model`; the egui boundary depends on it. |
| `eidovra-mcp` | MCP | MCP protocol message model (JSON-RPC values), tool descriptor generation from the registry, session logic. No transport. |
| `eidovra-model` | ARCH | Plain identity and error data with no dependencies: `ActorId`, `CommandId`, `TimerKey`, `ErrorCode`, `ErrorDetails`, `DetailValue`, `PathSegment`, `CommandError`, `QueryError` (ADR-0107, ADR-0115). |
| `eidovra-agent` | MCP | Agent state: `AgentCommand`, `AgentQuery`, `AgentSession`, `AgentError`, `AGENT_SESSIONS_MAX` (ADR-0107). |
| `eidovra-platform-model` | PLAT | Platform effect payloads: `ClipboardRequest`, `ClipboardOutput`, `FilePickRequest`, `FilePickOutput`, `ExternalTarget`, `PlatformError` (ADR-0107). |
| `eidovra-core` | ARCH | `AppState`, `SessionState` (which holds the selection set per `(actor, document)`, whose values are the `SelectionTarget` and `SelectionScope` types of `eidovra-ui-model`, rulings-r1 R10.1, ADR-0022), `DerivedStore`, `Command`, `QueryRequest`, `QueryEnvelope`, `transition`, `query`, `authz` (`authorize`, `authorize_query`, `required_permissions`, ADR-0130), `Effect`, `EffectResult`, `TimerRequest`, `WakeSource`, `JobRequest`, `Step`, `DomainEvent`, the job registry, `WAKE_SOURCES`, `TICK_SUBSCRIBERS` and `POST_TRANSITION_STEPS` (ADR-0116, ADR-0127), diagnostics model, and the module `ui_queries`: the pure functions of `AppState` that answer every `qry:ui.*` query, including `qry:ui.palette_search` and `qry:ui.menu_context`, called by `query` and by the `view_*` functions of `eidovra-view` (ADR-0022 item 2). The only crate that composes all namespaces. |

### 2.2 Boundary crates (effectful)

| Crate | Owner | Responsibility |
|---|---|---|
| `eidovra-runtime` | ARCH | Host-independent dispatch loop, the single owner of the current `AppState`, the `EffectRunner` trait, the event bus, the timer adapter trait. |
| `eidovra-jobs` | ARCH | Job pool: native threads and browser Web Workers. Resolves `ByHash` inputs and spills large outputs through the blob adapters (ADR-0113). Implements the job adapter of `eidovra-runtime`. |
| `eidovra-store-fs` | PER | Native storage adapter (single pack file and project directory). |
| `eidovra-store-opfs` | PER | Browser storage adapter (Origin Private File System). |
| `eidovra-platform-native` | PLAT | Clipboard, file dialogs, open-external, notifications on native OS, and the pen-pressure binding of ADR-0916: `windows` and `objc2-app-kit` (Windows, macOS), `x11rb` and `wayland-protocols` (Linux). |
| `eidovra-platform-web` | PLAT | Clipboard, file access (File System Access API or upload/download), open-external on browsers. |
| `eidovra-gpu` | REN | wgpu adapter: resource uploads, render submissions, viewport paint. |
| `eidovra-ui` | UI | egui/eframe panels, viewport host, input translation into `Command` values; calls the view functions of `eidovra-view`. |
| `eidovra-sdk` | AUTO | Typed Rust client for the runtime for in-process automation (CLI and SDK actors, rulings-r1 R7.4). Named by AUTO; the boundary class is decided by this table. |
| `eidovra-mcp-host` | MCP | Native MCP server transports (stdio, localhost HTTP), browser pairing server (localhost WebSocket). |
| `eidovra-mcp-bridge` | MCP | Browser-side WebSocket client that relays MCP requests to the browser session. |
| `eidovra-app-native` | PLAT | Native desktop binary. Composes the crates above. |
| `eidovra-app-web` | PLAT | Browser binary (`wasm32-unknown-unknown`). Composes the crates above. Contains no application logic (ADR-0002). |
| `eidovra-cli` | AUTO | Headless crate: command-line, batch and stdio MCP modes. Its binary target is named `eidovra-headless` (ADR-0137). |

### 2.3 Tool and test crates

| Crate | Class | Owner | Responsibility |
|---|---|---|---|
| `eidovra-macros` | tool | ARCH | Procedural macro (proc-macro crate) deriving the command and query name tables from the enum definitions ([commands.md](commands.md)). Used as a procedural macro dependency (§3.5), never as a build script dependency. |
| `eidovra-archlint` | tool | ARCH | Static architecture checker ([archlint.md](archlint.md)). |
| `eidovra-conformance` | tool | VER | Conformance, golden-image and replay test harness, including the agreement checks against Noema's reference machine (ADR-0015). Dev-dependency of no core crate (§3.4). |
| `eidovra-fixtures` | tool | ARCH | Holds only the archlint fixtures: the deliberately violating and passing fixture crates of [archlint.md](archlint.md). It holds no workload builder. Never published. |
| `eidovra-workloads` | tool | PERF | The builders of the reference workloads of `performance/workloads.md`, built through domain constructors and commands (ADR-1076, ADR-0023). Outside the functional core, never linked into an application binary, linked by `eidovra-bench` and by tests. |
| `eidovra-bench` | tool | PERF | Performance harness. May read a clock (rulings-r1 R7.4, CI-PERF-04). Never linked into an application. |

The `fuzz/` directory at the repository root holds the fuzz targets of VER ([fuzzing.md](../verification/fuzzing.md)).
It is a separate package excluded from the workspace (`[workspace] exclude`), not one of the 47 members, and archlint never scans it.

## 3. Allowed dependency edges

Notation: `A → B` means crate A may list crate B in `[dependencies]` (normal dependencies). Dev
dependencies are governed by §3.4. Universal edges are governed by §3.5. The rows are exact (ADR-0119):
a row lists every normal workspace dependency of its crate that is not a universal edge. An edge not
listed is forbidden. The archlint check (REQ-ARCH-003, [archlint.md](archlint.md)) rejects any other edge.

### 3.1 Core crate edges

| From | May depend on (core only) |
|---|---|
| `eidovra-math` | none |
| `eidovra-seed` | none |
| `eidovra-base` | `eidovra-math` |
| `eidovra-geometry` | `eidovra-math`, `eidovra-base` |
| `eidovra-raster` | `eidovra-math`, `eidovra-base`, `eidovra-geometry` |
| `eidovra-design` | none |
| `eidovra-art` | `eidovra-math`, `eidovra-base`, `eidovra-raster` |
| `eidovra-pixel-editor` | `eidovra-math`, `eidovra-base`, `eidovra-geometry`, `eidovra-raster` |
| `eidovra-edit` | `eidovra-base`, `eidovra-raster`, `eidovra-pixel-editor` |
| `eidovra-synth` | `eidovra-math`, `eidovra-seed`, `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-art`, `eidovra-rig` (`joint_chain`, ADR-0262) |
| `eidovra-rig` | `eidovra-math`, `eidovra-base`, `eidovra-geometry` |
| `eidovra-physics` | `eidovra-math`, `eidovra-seed`, `eidovra-base`, `eidovra-geometry` |
| `eidovra-anim` | `eidovra-math`, `eidovra-base`, `eidovra-geometry`, `eidovra-rig`, `eidovra-physics` |
| `eidovra-env` | `eidovra-math`, `eidovra-seed`, `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-synth` |
| `eidovra-render-core` | `eidovra-math`, `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-art`, `eidovra-rig`, `eidovra-anim`, `eidovra-env` |
| `eidovra-synth-render` | `eidovra-synth`, `eidovra-render-core`, `eidovra-raster` |
| `eidovra-export` | `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-rig`, `eidovra-anim`, `eidovra-render-core` |
| `eidovra-security` | `eidovra-base` |
| `eidovra-store` | `eidovra-base`, `eidovra-data` |
| `eidovra-data` | `eidovra-base`, `eidovra-geometry`, `eidovra-raster`, `eidovra-render-core`, `eidovra-art`, `eidovra-pixel-editor`, `eidovra-edit`, `eidovra-synth`, `eidovra-rig`, `eidovra-physics`, `eidovra-anim`, `eidovra-env`, `eidovra-export`, `eidovra-security` |
| `eidovra-ui-model` | `eidovra-base`, `eidovra-design`, `eidovra-render-core`, `eidovra-geometry`, `eidovra-raster`, `eidovra-art`, `eidovra-pixel-editor`, `eidovra-rig`, `eidovra-physics`, `eidovra-anim`, `eidovra-env`, `eidovra-synth`, `eidovra-data` (the id types that the variants of `SelectionTarget` name, ADR-0022 item 1; no edge to `eidovra-core`) |
| `eidovra-view` | `eidovra-model`, `eidovra-base`, `eidovra-design`, `eidovra-core`, `eidovra-ui-model`, `eidovra-render-core` (for `ViewModel` types of render results), `eidovra-agent` |
| `eidovra-model` | none |
| `eidovra-agent` | `eidovra-base`, `eidovra-security` |
| `eidovra-platform-model` | `eidovra-base` |
| `eidovra-mcp` | `eidovra-base`, `eidovra-security`, `eidovra-agent`, `eidovra-core` |
| `eidovra-core` | every core crate in §2.1 except `eidovra-mcp` and `eidovra-view`, which depend on `eidovra-core` and not the reverse, including `eidovra-agent`, `eidovra-security` and `eidovra-platform-model`; `eidovra-model` and `eidovra-macros` by §3.5 |

The graph is acyclic around `eidovra-ui-model`: it depends on `eidovra-base`, `eidovra-design`, `eidovra-render-core` and the domain crates of its row, none of which depends on `eidovra-core` or on `eidovra-ui-model`; the only crates that depend on `eidovra-ui-model` are `eidovra-core`, `eidovra-view` and `eidovra-ui`.

`eidovra-core` is the only core crate that may depend on `eidovra-store`, `eidovra-data`, `eidovra-agent`,
`eidovra-platform-model` and every domain crate. `eidovra-security` may be depended on by `eidovra-core`,
`eidovra-data`, `eidovra-agent` and `eidovra-mcp` only (no cycle: it depends on `eidovra-base` alone,
DEF-ARCH-R1-902). No domain crate depends on `eidovra-core`. The one exception, `eidovra-mcp`, reads the command and
query registry only (ARCH-LINT-018, ARCH-LINT-019); ARCH-LINT-012 keeps it away from `transition`. The agent state type
lives in `eidovra-agent` so that `eidovra-core` can store it without a cycle (ADR-0107). The synthesis edges are
acyclic: `eidovra-synth-render` sits above `eidovra-synth` and `eidovra-render-core` (ADR-0262, ADR-0135).

### 3.2 Boundary crate edges

| From | May depend on |
|---|---|
| `eidovra-runtime` | `eidovra-core` (capabilities are checked by `authorize` and `authorize_query` inside `eidovra-core`, so the runtime has no `eidovra-security` edge: runtime.md §9, ADR-0130) |
| `eidovra-jobs` | `eidovra-runtime`, `eidovra-core` |
| `eidovra-store-fs` | `eidovra-runtime`, `eidovra-store`, `eidovra-core` (returns `EffectResult`) |
| `eidovra-store-opfs` | `eidovra-runtime`, `eidovra-store`, `eidovra-core` (returns `EffectResult`) |
| `eidovra-platform-native` | `eidovra-runtime`, `eidovra-core`, `eidovra-platform-model` |
| `eidovra-platform-web` | `eidovra-runtime`, `eidovra-core`, `eidovra-platform-model` |
| `eidovra-gpu` | `eidovra-runtime`, `eidovra-render-core`, `eidovra-core` |
| `eidovra-ui` | `eidovra-core` (only `AppState`, `Command`, `CommandEnvelope`, `ExecutionMode`, `Precondition`, `QueryRequest`, `QueryEnvelope`, `QueryResult`, `QueryError`, `CommandError`, `query`), `eidovra-view`, `eidovra-model`, `eidovra-ui-model`, `eidovra-design`, `eidovra-gpu` (ADR-0108, ADR-0123; `eidovra-ui` does not depend on `eidovra-runtime`) |
| `eidovra-sdk` | `eidovra-runtime`, `eidovra-core`, `eidovra-model`, `eidovra-base`, `eidovra-mcp` (descriptors, `CommandOutcome`, `McpErrorPayload`, argument JSON; ADR-0137) |
| `eidovra-mcp-host` | `eidovra-runtime`, `eidovra-mcp`, `eidovra-core` |
| `eidovra-mcp-bridge` | `eidovra-mcp`, `eidovra-core` |
| `eidovra-app-native` | `eidovra-runtime`, `eidovra-jobs`, `eidovra-store-fs`, `eidovra-platform-native`, `eidovra-ui`, `eidovra-gpu`, `eidovra-mcp-host`, `eidovra-core` |
| `eidovra-app-web` | `eidovra-runtime`, `eidovra-jobs`, `eidovra-store-opfs`, `eidovra-platform-web`, `eidovra-ui`, `eidovra-gpu`, `eidovra-mcp-bridge`, `eidovra-core` |
| `eidovra-cli` | `eidovra-runtime`, `eidovra-jobs`, `eidovra-store-fs`, `eidovra-mcp-host`, `eidovra-core` |

The host-to-UI path of ADR-0108 needs no edge from `eidovra-ui` to `eidovra-runtime`.

**Runtime read path (runtime.md §6.1 step 2).** The row of `eidovra-ui` above is the whole read path. `eidovra-ui`
calls `eidovra_view::view_*(&AppState)` and names `eidovra_model`, `eidovra_ui_model`, `eidovra_design` and
`eidovra_gpu` for other items, as ARCH-LINT-010 allows. The frame function also receives `&HostSnapshot`. That type
and its field types `FrameTimings`, `FrameSample` and `PairingStatus` are plain data in `eidovra-ui-model` (ADR-0144),
whose dependencies (`eidovra-base` for `Timestamp`, with the other edges of its row) already cover their field types. So
`eidovra-ui` names `eidovra_ui_model::HostSnapshot` through an edge that exists, and no edge is added. `eidovra-ui`
re-exports the four types (`pub use eidovra_ui_model::...`), so the composition roots (`eidovra-app-native`,
`eidovra-app-web`), which build the snapshot from host data, name them as `eidovra_ui::HostSnapshot` and need no edge
to `eidovra-ui-model`. `eidovra-runtime` does not name them.

Boundary crates never depend on another boundary crate unless listed above. `eidovra-ui` must not
depend on any domain crate; its domain access is limited to the `eidovra-core` items named in the row
above and enforced by ARCH-LINT-010 ([archlint.md](archlint.md)).

### 3.3 Tool edges

| From | May depend on |
|---|---|
| `eidovra-archlint` | external tool crates only (`syn`, `proc-macro2`, `toml`, `serde_json`, `walkdir`, `cargo_metadata`); no `eidovra-*` crate |
| `eidovra-fixtures` | `eidovra-core` (fixtures are checked against the rules, they do not run them) |
| `eidovra-macros` | external proc-macro crates only (`syn`, `quote`, `proc-macro2`); named as a procedural macro dependency by core crates under §3.5 |
| `eidovra-conformance` | every core and boundary crate (dev-dependency only) |
| `eidovra-workloads` | `eidovra-core`, `eidovra-base`, `eidovra-math`, `eidovra-seed`, `eidovra-geometry`, `eidovra-raster`, `eidovra-art`, `eidovra-pixel-editor`, `eidovra-rig`, `eidovra-physics`, `eidovra-anim`, `eidovra-env`, `eidovra-synth`, `eidovra-render-core`, `eidovra-export`, `eidovra-data`, `eidovra-store` (the domain constructors and the store writer that build each workload; no boundary crate, no `eidovra-bench`; ADR-0023) |
| `eidovra-bench` | `eidovra-workloads`, and every core and boundary crate it measures (normal dependency of the tool), except `eidovra-security` and the connection code `eidovra-runtime` and `eidovra-mcp-host`: the tool is not a connection and has no edge to them (AC-SEC-004.4, rulings-r1 R7.4) |

### 3.4 Dev-dependencies

Dev-dependencies are in scope for every rule of this document (DEF-ARCH-R1-803): a core crate's test build links
them, so ARCH-LINT-021 applies to them. No core crate lists `eidovra-conformance` or a boundary crate in
`[dev-dependencies]`. Core tests are in-crate tests that draw random inputs from `eidovra-seed` (ADR-0110).
Cross-crate conformance tests, including the agreement of the emitted core with Noema's reference machine
(ADR-0015), live in `eidovra-conformance` or an application crate and never feed a core crate's dev-dependencies.

### 3.5 Universal edges

| Edge | Rule |
|---|---|
| any crate → `eidovra-model` | Allowed for every crate of every class. `eidovra-model` has no dependencies, so it cannot form a cycle. |
| core crate → `eidovra-macros` | Allowed as a normal procedural macro dependency for every core crate that defines a command or query namespace enum (commands.md §1.2). Never as a build script dependency. |

These edges are excluded from the exact-row check of `AC-ARCH-002.2`. ARCH-LINT-020 checks them against
this table instead (ADR-0119).

## 4. External crates

Versions are pinned by PLAT in `platforms/technology-baseline.md`. ARCH fixes which crates a class may
name at all.

| Crate | Allowed in classes | Notes |
|---|---|---|
| `libm` | core (only `eidovra-math`) | interim elementary functions until Noema WG-6582 (ADR-0008, ADR-0137) |
| `blake3` | core | `derive_key` and `hash` only (ADR-0006, ADR-0012) |
| `postcard` | core | canonical encoding (ADR-0006) |
| `serde`, `serde_json` | core and boundary; `serde_json` also tool (`eidovra-archlint`) | serialization and JSON shapes (ADR-0134) |
| `smol_str` | core | short validated identifiers |
| `imbl` | core | `OrdMap`, `OrdSet`, `Vector` (ADR-0009) |
| `wgpu`, `naga` | boundary (`eidovra-gpu` only) | ADR-0001 |
| `egui`, `eframe`, `egui-wgpu` | boundary (`eidovra-ui`, `eidovra-app-*`) | ADR-0001 |
| `wasm-bindgen`, `web-sys`, `js-sys` | boundary (`eidovra-app-web`, `eidovra-platform-web`, `eidovra-store-opfs`, `eidovra-jobs`, `eidovra-mcp-bridge`) | ADR-0002 |
| `wasmi` | boundary (`eidovra-script-host`, native only) | hosts the Lua module of the scripting engine (`editor/pixel-editor/parity-gaps/scripting.md` §1.1, ADR-1237); the crate `eidovra-script-host` is requested from ARCH |
| `tungstenite` | boundary (`eidovra-mcp-host`, `eidovra-mcp-bridge`) | localhost WebSocket (ADR-0010) |
| `crossbeam-channel` | boundary | host channels |
| `clap` | boundary (`eidovra-cli`) | argument parsing |
| `syn`, `proc-macro2`, `quote`, `toml`, `walkdir`, `cargo_metadata` | tool | archlint and macros |
| `png`, `gif` | core (`eidovra-export`, `eidovra-pixel-editor`); `png` also tool (`eidovra-conformance`) | pure image codecs; PNG rules owned by EXP, GIF by ASE (ADR-0120, ADR-0134, rulings-r1 R6.2) |
| `miniz_oxide` | core (`eidovra-export` and `eidovra-pixel-editor`); reached by the `png` codec route, directly or through `flate2` | pure deflate for PNG and pixel editor zlib cels; `eidovra-pixel-editor` depends on it directly for the cel codec (ADR-1156 item 2, ADR-0120); the `png` route is ADR-0143 |
| `sha2` | core (`eidovra-export`); tool (`eidovra-conformance`) | SHA-256 of exported files (ADR-0914, ADR-0134) |
| `schemars` | core (`eidovra-mcp` only) | JSON schema of tool descriptors (ADR-0120) |
| `rmcp` | boundary (`eidovra-mcp-host` only) | MCP transport SDK; `eidovra-mcp` keeps its own JSON-RPC value model (ADR-0120) |
| `egui_dock` | boundary (`eidovra-ui` only) | dock trees (ADR-0120) |
| `winit` | boundary (`eidovra-app-native`, `eidovra-platform-native`) | window and pointer events (ADR-0120) |
| `arboard`, `rfd`, `open` | boundary (`eidovra-platform-native` only) | clipboard, file dialogs, external open (ADR-0120) |
| `windows`, `objc2-app-kit` | boundary (`eidovra-platform-native` only) | pen pressure on Windows and macOS (ADR-0905, ADR-0120) |
| `x11rb`, `wayland-protocols` | boundary (`eidovra-platform-native` only) | Linux pen binding: XInput2 and `zwp_tablet_v2` (ADR-0916, ADR-0134); TEST-PLAT-001 checks that one `wayland-client` version is resolved |
| `getrandom` | boundary (`eidovra-app-native`, `eidovra-app-web`, `eidovra-cli`) | OS entropy for `ReplicaId` and root seeds only (contracts §12; ADR-0120). The `rand_core` route is ADR-0143 |
| `glam` | none | forbidden in every class (ADR-0109, rulings-r1 R1.3; GEO defines its own `f64` vector types) |
| `proptest` | tool (`eidovra-conformance` only); none in core | property and round-trip tests (ADR-1100, ADR-0136); core tests draw from `eidovra-seed` (ADR-0110). Its transitive route to `rand` and `rand_core` (forbidden in core, §4.1 of enforcement-lints) is ADR-0143 |
| `insta` | tool (`eidovra-conformance` only) | snapshot tests (ADR-1100) |
| `egui_kittest` | tool (`eidovra-conformance` only, built without `wgpu`) | UI interaction tests (ADR-1100) |
| `jsonschema` | tool (`eidovra-conformance` only) | schema checks of tool descriptors (ADR-1100) |
| `wasm-bindgen-test` | tool (`eidovra-conformance` only) | browser conformance runs (ADR-1100) |
| `libfuzzer-sys`, `arbitrary` | tool (the `fuzz/` package, outside the workspace, §2.3) | fuzz targets (ADR-1100) |
| `tokio` | none named by a workspace member | appears only transitively, under `rmcp` (§5 and enforcement-lints §5) |

Any external crate not in this table is forbidden in every class until ARCH adds a row by ADR. A crate that
appears only as a transitive dependency of an allowed crate is governed by §5, not by this table.
Core crates in particular must not name `getrandom`, `rand`, `rand_core`, `tokio`, `rayon`, `glam`,
`nalgebra`, `winit` or any crate that transitively requires them (§5).

Third-party routes to restricted crates are exactly the wrapper entries of enforcement-lints §5 that are not
workspace members, each read as a direct dependent of the restricted crate it is listed under (ADR-0143):

| Route (third-party direct dependent) | Restricted crate it reaches |
|---|---|
| `eframe` | `wgpu`, `egui`, `egui-wgpu`, `winit`, `wasm-bindgen`, `web-sys` |
| `egui-wgpu` | `wgpu`, `egui` |
| `egui_dock`, `egui_kittest` | `egui` (`egui_kittest` also `eframe`) |
| `wgpu` | `naga` (wgpu depends on `naga` directly; `eidovra-gpu` is the only workspace crate that may name either) |
| `winit` | `wasm-bindgen`, `web-sys` |
| `web-sys` | `wasm-bindgen`, `js-sys` |
| `js-sys` | `wasm-bindgen` |
| `wasm-bindgen-test` | `wasm-bindgen` (tool route: `eidovra-conformance` only) |
| `rmcp` | `tokio` |
| `png`, `flate2` | `miniz_oxide` |
| `proptest` | `rand` (tool route) |
| `rand` | `rand_core` |
| `rand_core` | `getrandom` |

No core crate names any of them, and ARCH-LINT-021 decides every core closure.

`eidovra-sdk` names no external crate; its stdio transport uses `std::process`. Its Streamable HTTP transport is built
only when PLAT pins one HTTP client crate in `platforms/technology-baseline.md` §2.2 and ARCH adds that crate's row
to this table by ADR; until then the SDK's only remote transport is the stdio child process of
`eidovra-headless mcp --stdio` (spec/decisions/ADR-0817.md point 2). That row will list `eidovra-sdk` as the only
member that may name the crate (DEF-ARCH-R4-601).

## 5. The core purity rule

Core crates never depend, directly or transitively, on a boundary crate, `wgpu`, `egui`, `eframe`, `winit`,
`getrandom`, or any crate that performs file, network, clock or thread operations on its own. `std::fs`, `std::net`,
`std::time::Instant`, `std::time::SystemTime`, `std::thread`, `std::env`, `std::process` and `std::io` standard
input and output are forbidden in core source (enforcement-lints.md, archlint.md).

Two checks enforce the transitive part:

1. `eidovra-archlint` walks the `cargo metadata` resolve graph and fails if any core crate reaches a
   forbidden crate through normal or dev-dependencies (ARCH-LINT-021, §3.4).
2. `cargo-deny` declares wrapper rules for the forbidden crates (enforcement-lints §5). These cover
   direct dependents only, so they are a second line of defence, not the authority.

## 6. Composition

Every binary is a composition root. `eidovra-app-native`, `eidovra-app-web` and `eidovra-cli` are the only crates
that construct the runtime and pick the storage adapter, platform adapter and host transport. Libraries never select
an adapter, and a binary's `main` contains no domain logic.

## 7. Requirements

### REQ-ARCH-001 — Workspace crate set is exactly the listed crates
- **Statement:** The Cargo workspace contains exactly the crates listed in §2 of this document, each with the class and owner shown there, and no other crate.
- **Priority:** must

#### AC-ARCH-001.1 — Crate list matches the workspace
- **Criterion:** The set of `[package] name` values of workspace members equals the union of the names in §2.1 (27 names, including `eidovra-model`, `eidovra-agent`, `eidovra-platform-model`, `eidovra-view` and `eidovra-synth-render`), §2.2 (14 names, including `eidovra-sdk`) and §2.3 (6 names, including `eidovra-bench` and `eidovra-workloads`), 47 names in total, with zero extra and zero missing names. The `fuzz/` package is outside the workspace (§2.3).
- **Verification:** static-analysis (archlint rule ARCH-LINT-001 over `cargo metadata`)
- **Class:** exact

```formal
statement := holds(set.equal(workspace.member_names(), crate_list.all_names()) and array.len(crate_list.all_names()) == 47 and (\+ workspace.has_member_dir("fuzz/"))).
evidence := static("archlint rule ARCH-LINT-001 over cargo metadata").
```

#### AC-ARCH-001.2 — Class is recorded in each manifest
- **Criterion:** Every workspace member `Cargo.toml` contains `[package.metadata.eidovra] class = "core"`, `"boundary"` or `"tool"`, equal to §2, and `owner = "<AREA>"` equal to §2, and `source` equal to §1.1 (`"noema"` for core, `"trusted"` for boundary, absent for tool).
- **Verification:** static-analysis (archlint rule ARCH-LINT-002)
- **Class:** exact

```formal
statement := all(M, workspace_member,
        holds(manifest_class(M) == crate_class(M)
              and manifest_owner(M) == crate_owner(M)
              and ( crate_class(M) == Core() -> manifest_source(M) == Some("noema")
                  ; crate_class(M) == Boundary() -> manifest_source(M) == Some("trusted")
                  ; manifest_source(M) == None() ))).
evidence := static("archlint ARCH-LINT-002").
```

### REQ-ARCH-002 — Dependency edges are exactly those of §3
- **Statement:** Every normal dependency edge between workspace members appears in §3.1, §3.2 or §3.3 for its source crate, and every edge listed there exists in the manifests.
- **Priority:** must

#### AC-ARCH-002.1 — No unlisted edge
- **Criterion:** For every workspace member A and every normal dependency B of A that is a workspace member, the pair (A, B) appears in §3.1–§3.3 or is a universal edge of §3.5 (the reading of ARCH-LINT-020). The check reports zero violations on the stack tip.
- **Verification:** static-analysis (archlint rule ARCH-LINT-020)
- **Class:** exact

```formal
statement := all(A, workspace_member, all(B, workspace_member,
        (holds(arch.normal_dependency(A, B))
            => holds(array.any(arch.edges_3_1_to_3_3(), Same(pair(A, B))) or array.any(arch.universal_edges_3_5(), Same(pair(A, B))))))).
evidence := static("archlint ARCH-LINT-020").
```

#### AC-ARCH-002.2 — No listed edge is missing
- **Criterion:** For every row of §3 the manifest of the source crate lists exactly the crates in the row's second column, plus the universal edges of §3.5 that apply to it, as workspace-member normal dependencies. Zero differences.
- **Verification:** static-analysis (archlint rule ARCH-LINT-020, reverse direction)
- **Class:** exact

```formal
statement := all(R, crate_graph_row, holds(set.equal(workspace.normal_member_deps(crate_graph.row_source(R)), array.concat(crate_graph.row_targets(R), crate_graph.universal_edges_for(crate_graph.row_source(R)))))).
evidence := static("archlint ARCH-LINT-020, reverse direction").
```

### REQ-ARCH-003 — Core crates never depend on boundary or forbidden crates
- **Statement:** No core or tool-linked core crate reaches, through normal dependencies at any depth, a boundary crate, `wgpu`, `egui`, `eframe`, `winit`, `getrandom`, `rand`, `rand_core`, `tokio`, `rayon`, `glam` or `nalgebra`. `deny.toml` permits as direct dependents of these crates only boundary crates, the tool crates of §4, and the third-party routes listed after the §4 table (ADR-0143).
- **Priority:** must

#### AC-ARCH-003.1 — Transitive closure check
- **Criterion:** For each core crate, the transitive closure of its normal and dev dependencies (crate-graph §3.4, the reading of ARCH-LINT-021; from `cargo metadata` resolve graph, all features of the workspace profile `release` for `wasm32-unknown-unknown` and for `x86_64` native) contains none of the forbidden names. Zero hits.
- **Verification:** static-analysis (archlint rule ARCH-LINT-021)
- **Class:** exact

```formal
statement := all(C, core_crate, all(N, crate_name,
        (holds(array.any(arch.forbidden_names(), Same(N)))
            => holds((\+ array.any(arch.transitive_closure_normal_and_dev(C), Same(N))))))).
evidence := static("archlint ARCH-LINT-021 over cargo metadata for wasm32-unknown-unknown and x86_64").
```

#### AC-ARCH-003.2 — Forbidden crates are direct-wrapper restricted
- **Criterion:** `deny.toml` contains a `[[bans.deny]]` entry for each of `wgpu`, `egui`, `eframe`, `winit`, `getrandom`, `rand`, `rand_core`, `tokio`, `rayon`, `glam`, `nalgebra` with a `wrappers` list naming only boundary crates, `eidovra-conformance` where §4 gives a tool row, the third-party routes listed after the §4 table, or nothing; none of these eleven wrapper lists names a core crate. `cargo deny check bans` passes on the stack tip.
- **Verification:** static-analysis (cargo-deny check bans)
- **Class:** exact

```formal
statement := all(N, banned_crate_name,
        holds(deny.has_ban(N))
      & all(W, str, (holds(array.any(deny.wrappers(N), Same(W)))
            => holds((crate_graph.is_boundary_crate(W) or W == "eidovra-conformance" or crate_graph.is_listed_third_party_route(N, W))
                     and (\+ crate_graph.is_core_crate(W))))))
    & holds(cargo_deny.check_bans_exit_code("stack tip") == 0).
evidence := [exhaustive, static("cargo-deny check bans")].
```

### REQ-ARCH-004 — Boundary crates hold all effectful code
- **Statement:** Every use of a platform, file, network, clock, thread, GPU or window API lies in a boundary crate or in a `tool` crate. No core crate uses those APIs.
- **Priority:** must

#### AC-ARCH-004.1 — No effectful path in core source
- **Criterion:** The archlint scan of every core crate's `src/**/*.rs`, with items under `#[cfg(test)]` excluded, finds zero paths beginning with the names in [enforcement-lints.md](enforcement-lints.md) §4.2 (forbidden std paths) outside `#[cfg(test)]` items. Files under a core crate's `tests/` directory are compiled only for tests and are outside the scan (archlint.md §2). Zero exceptions.
- **Verification:** static-analysis (archlint rule ARCH-LINT-008)
- **Class:** exact

```formal
statement := all(F, core_source_file, holds(array.len(archlint.forbidden_paths_outside_cfg_test(F)) == 0)).
evidence := static("archlint ARCH-LINT-008").
```

### REQ-ARCH-005 — Composition roots are the only binaries
- **Statement:** Exactly three crates produce application binaries: `eidovra-app-native`, `eidovra-app-web` and `eidovra-cli` (whose binary is `eidovra-headless`). Every other crate is a library.
- **Priority:** must

#### AC-ARCH-005.1 — Binary targets
- **Criterion:** `cargo metadata` reports a `bin` target only for `eidovra-app-native`, `eidovra-app-web`, `eidovra-cli` (bin target named `eidovra-headless`) and the `eidovra-archlint` tool binary. Zero other binary targets.
- **Verification:** static-analysis (archlint rule ARCH-LINT-001)
- **Class:** exact

```formal
statement := holds(set.equal(cargo.bin_target_packages(), ["eidovra-app-native", "eidovra-app-web", "eidovra-cli", "eidovra-archlint"]) and cargo.bin_target_name("eidovra-cli") == "eidovra-headless").
evidence := static("archlint rule ARCH-LINT-001").
```

## 8. Invariants

### INV-ARCH-001 — The core is closed under its own dependency rule
- **Statement:** At every commit on the integration line the dependency graph satisfies REQ-ARCH-002 and REQ-ARCH-003; a commit that breaks either is not accepted into the stack.
- **Verification:** static-analysis (archlint run on every stack verification)

```formal
statement := all(C, integration_commit,
        (holds(on_integration_line(C)) => holds(array.len(archlint.diagnostics_for(C, "ARCH-LINT-020")) == 0 and array.len(archlint.diagnostics_for(C, "ARCH-LINT-021")) == 0))
      & (holds(accepted_into_stack(C)) => holds(array.len(archlint.diagnostics_for(C, "ARCH-LINT-020")) == 0 and array.len(archlint.diagnostics_for(C, "ARCH-LINT-021")) == 0))).
evidence := static("archlint run on every stack verification").
```

## 9. Platform considerations

- `wasm32-unknown-unknown` builds the core crates and `eidovra-app-web`. Browser-only code lives in `eidovra-platform-web`, `eidovra-store-opfs`, `eidovra-jobs` (worker side) and `eidovra-mcp-bridge`.
- Native targets are `x86_64` and `aarch64` on Windows, macOS and Linux (PLAT).

## 10. Security considerations

The purity rule is also a capability rule: core code cannot read files or open sockets. Capability grants (SEC) are
evaluated in core and enforced at the host edge (`eidovra-runtime`, `eidovra-mcp-host`).

## 11. Testing requirements

See [tests.md](tests.md), TEST-ARCH-001 to TEST-ARCH-006, which name the archlint fixtures for §3 and §5. The
acceptance criteria are those under REQ-ARCH-001 to REQ-ARCH-005 in §7.
