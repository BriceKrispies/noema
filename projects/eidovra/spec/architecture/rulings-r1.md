# Principal rulings after round 1

These rulings settle the contract issues that round-1 specialists raised in their `_interfaces.md` files
("Contract issues" sections). They bind every area with the authority of `contracts.md`; where a ruling
changes contract text, `contracts.md` has been amended in the same change. Each row names the areas that must
update their documents in the integration round. "Accepted" means the area's own position (as written in its
`_interfaces.md` or ADR) is adopted unchanged.

## R1. Crate placement and the cycle family

Raised as CI-MCP-01, CI-SEC-05, DEF-ARCH-R1-101, -102 and -103, C-PLAT-01 and C-PLAT-02.

| # | Ruling | Areas to update |
|---|---|---|
| R1.1 | **Core placement rule.** Every type that appears anywhere inside `AppState`, `Command`, `QueryRequest`, `QueryResult`, `Effect`, `EffectResult`, `DomainEvent` or a `JobKind` input or output is a core type and lives in a core crate, whichever area owns its definition. Ownership (contracts §9) says who *defines* a type. ARCH's crate graph says *where it is placed*. Boundary crates contain adapter code only, never a type that the core names. This covers the PLAT effect request types, UI `Notification`, the MCP `agent.*` payloads and `AgentSession`, SEC `PermissionState` and capabilities, and REN `GpuRequest`/`GpuOutput`. | ARCH (crate graph), MCP, PLAT, SEC, UI, REN |
| R1.2 | **UI state and view split.** `UiState` and its types live in a core state crate that `eidovra-core` depends on. The pure view functions `view_*(&AppState) -> ViewModel` live in a separate core crate that depends on `eidovra-core`. The egui boundary depends on the view crate. | ARCH, UI shell |
| R1.3 | **No glam in the core.** GEO defines its own `f64` vector, quaternion and matrix types (ADR-0109 stands). Contracts §10.3 is amended to drop the glam reference. Third-party crates appear only in the trusted runtime (ADR-0015). Its allow-list is ARCH's, with PLAT's pins. | GEO, PLAT, ARCH |
| R1.4 | **Emission.** Under ADR-0015 the core crates are emitted by Noema from Noema definitions. The crate graph names the emitted crates and the trusted-runtime crates separately, and the dependency rules apply to both. | ARCH, PLAT, VER |

## R2. Transition, query, effects and jobs

| # | Ruling | Areas to update |
|---|---|---|
| R2.1 | **Dry run** (CI-ARCH-01). ADR-0111 is accepted: a dry run returns exactly the effect list of `Execute`, and nothing is executed. Descriptions come from the pure `describe_effects`. Contracts §4 is amended. | ARCH |
| R2.2 | **Queries carry an actor** (CI-SEC-04). `query` takes a `QueryEnvelope { actor, request }` and authorizes it as data, in the same way `transition` authorizes commands. Contracts §4 is amended. | ARCH, SEC, MCP, UI |
| R2.3 | **Authorization order** (CI-SEC-01, -02, -19). `authorize(state, envelope)` runs inside `transition` before every other envelope check except payload decoding, and in both modes. An unauthorized caller learns nothing beyond `err:permission.denied`. Grants are `SessionState.permissions: PermissionState` (SEC). | ARCH, SEC |
| R2.4 | **Audit commit order** (CI-SEC-21). Accepted: new session state is committed only after the security audit record is appended. | ARCH |
| R2.5 | **Ticks** (CI-ARCH-04, CI-ANI-01, -08, PHY item 7). The binding form is `Command::App(AppCommand::Tick { now })`. Contracts §8 is amended: a timestamp may determine *session playback state* (playheads, the sandbox's owed step count) and scheduling. It never determines generated, rendered, simulated or exported content. The **core** converts tick times into an explicit step count for the live physics sandbox (`steps_owed = f(now, last_tick, step_rate)`, defined by PHY), then steps the simulation by that count. A simulation result depends only on its initial state, its inputs and the step count. Recordings store step counts, never times. PHY's ADR-0613 is superseded on one point: the conversion is core logic, not adapter logic. | ARCH, ANI, PHY |
| R2.6 | **File writes** (EXP item 1). `Effect::WriteFiles(FileWriteRequest)` is added. PLAT owns `FileWriteRequest` (destination token, then per file a relative path, bytes and SHA-256). Contracts §5 is amended. | ARCH, PLAT, EXP |
| R2.7 | **Job kinds.** `JobKind` (ARCH) contains at least: `GeneratorEval`, `CanonicalRender`, `SimRun` (`Step`, `Replay`, `Bake` variants with by-value captured input), `Compile`, `Validate`, `ScatterTile`, `TerrainBuild`, `RigAutoWeights`, `RevisionRenderDiff`, `AnimBake`, `CurveSimplify` and `PixelDiffCount`. A job payload may hold by-value state. Commit of a job result is conditional on a base revision when the requesting area says so (GEO item 7). | ARCH, GEO, PHY, ENV, RIG, PER, ANI, UI viewport |
| R2.8 | **Bounded inline work** (CI-PERF-03, ASE item 4). ADR-1063 and ADR-0471 are accepted: pure work whose bound is a named constant may run inside `transition`. Contracts §14 is amended to cite both. | ARCH, PERF, ASE |
| R2.9 | **Reductions** (CI-PERF-05). ADR-1065 is accepted. `fixed_tree_reduce` is the only core reduction, and contracts §10.5 names it. | ARCH, PERF |
| R2.10 | **Progress cadence** (C-PLAT-08). Accepted: progress is recorded every 16 job steps, and progress is excluded from the conformance state hash. | ARCH |
| R2.11 | **Command size** (CI-PER-12). One command envelope is at most 4 MiB. A stored revision record holding several commands is at most 16 MiB. | ARCH, PER |
| R2.12 | **Receipts** (PHY item 1). Every namespace that returns a receipt gets a `CommandReceipt` variant. ARCH lists them all. | ARCH, PHY |

## R3. Identity, seeds and hashing

| # | Ruling | Areas to update |
|---|---|---|
| R3.1 | **One BLAKE3 construction.** Wherever the specification writes `BLAKE3(derive_key(C), x)`, it means BLAKE3's derive-key mode, `blake3::derive_key(C, x)`, with context string `C` and key material `x` (ADR-0103). Plain content hashes use `blake3::hash`. DATA's identity.md must use derive-key mode for derived ids, not a keyed hash under a key derived from the context. Contracts §6.1 and §12 are amended. | DATA, ENV, EDIT, ARCH |
| R3.2 | **Derivation roots** (ENV item 3). `DerivationKey.generator_instance` becomes `root: DerivationRoot`, where `DerivationRoot` is `GeneratorInstance(Id<GeneratorInstance>)` or `ScatterRule(Id<ScatterRule>)`. ENV's `ScatterKey` is withdrawn in favour of `DerivationKey` with a `ScatterRule` root. Contracts §6.3 is amended. | DATA, ENV, SYN |
| R3.3 | **`StreamKey`** (CI-ARCH-07). ADR-0112 is accepted: the field is private and `StreamKey::new` is the only constructor. Contracts §12 is amended. `draw_u64` and `draw_unit_f64` are owned by ARCH (SYN item 1). | ARCH, ANI, SYN |
| R3.4 | **`SemanticKey`** is owned by SYN, which assigns semantic keys (contracts §6.3). GRM uses SYN's type. | SYN, GRM |
| R3.5 | **Prefix table.** Accepted: DATA adds `gde` (Guide), and marks `crv`, `pmt`, `ffd` and `srn` as not allocated, because those concepts are values or content-addressed. | DATA |
| R3.6 | **Node ids** (GEO item 6) are unique within a project by construction. Every command that addresses document content carries `document: Id<Document>` in its payload, so that routing never searches. | ARCH, all command owners |

## R4. State fields

| # | Ruling | Areas to update |
|---|---|---|
| R4.1 | **Session fields.** ARCH adds every session field requested in round 1. Per open document: `branch`, `saved_at`, `undo` (PER); onion settings, playback, preview state and the two edit modes (ASE); the active tool and `ToolSettings` by `ToolId` (ASE); colour picks as RAS `PixelValue` (ASE); `pose_edit` (RIG). Session-wide: `animation` (ANI), `permissions` (SEC), `persistence` (PER). `ProjectState` gains `branches: BranchTable` (PER). | ARCH, DATA |
| R4.2 | **Branch binding per actor** (CI-MCP-02). The session maps `(actor, document)` to the active branch. The envelope's actor selects it, so agents work on several branches of one document at once without wrapping commands in `branch.checkout`. MCP's wrapping rule is withdrawn. | ARCH, MCP, PER |
| R4.3 | **UI shell state.** The UI shell adds `canvas_cursor`, `viewports`, `interaction`, `sync_groups`, `outline_epochs`, per-document `selection_primary`, and `Preferences.viewport` and `reduced_motion` (CI-UI-09, -11, -16). | UI |
| R4.4 | **Selection** (CI-UI-05, panels item 1). `SelectionTarget` is owned by UI (the `selection.*` owner). It covers every selectable kind the panels and viewport name, including `Frame` and `Cel`. ARCH references it. | UI, ARCH |
| R4.5 | **Render bindings** (REN item 1). `Document` gains `render_bindings: OrdMap<Id<RenderBinding>, RenderBinding>`. REN owns `RenderBinding` and `FrameRange`. Contracts §3.1 is amended. | DATA, REN |
| R4.6 | **Presentation records.** Accepted: per-node presentation data, such as generator graph node positions, may live in the document next to the data it presents (CR-5, ADR-0963). | SYN, UI |
| R4.7 | **Node transforms** (EDIT item 6). Composed transforms are `Affine3`. Stored nodes carry `NodeTransform`, either `Trs(Transform)` or `Affine(Affine3)`. A bake writes `Trs` when the result decomposes exactly, and `Affine` otherwise. DATA defines `NodeTransform`; GEO defines `Affine3`. | DATA, GEO, EDIT |

## R5. Rendering, input and platform

| # | Ruling | Areas to update |
|---|---|---|
| R5.1 | **Integer canonical pixel pipeline** (DEF-REN-R0-001, ADR-0016). Accepted, see ADR-0016. | REN, ART, RAS, PERF, VER |
| R5.2 | **Presentation needs a GPU adapter** (C-PLAT-07). Accepted: the interface is drawn through wgpu. The CPU fallback of contracts §13 covers feature paths, not interface presentation. A software adapter (WARP or llvmpipe) is an acceptable adapter. Contracts §13 is amended. | PLAT, REN |
| R5.3 | **Display zoom** (CI-UI-01). pixel editor parity requires zoom from 6.25% to 6400%. Display zoom is `[0.0625, 64.0]`, and the pixel-perfect integer levels are `1..=64`. The export zoom stays REN's `ZoomLevel`. | REN, UI viewport |
| R5.4 | **Pen input is required, not optional.** The brief requires pressure-sensitive input. Native hosts on Windows, macOS and Linux and the browser (PointerEvent `pressure`, `tiltX`/`tiltY`, eraser via `button == 5` or `pointerType`) must deliver pressure, tilt and the eraser end. ADR-0910 is superseded in this respect. PLAT specifies the binding mechanism per OS, and a host without it reports `Degraded` with a defined fallback (pressure 1.0). | PLAT, ASE, UI |
| R5.5 | **One input sample type.** PLAT's `PointerSample` (now with `eraser: bool` and a `PointerPhase`) and `PointerKind` are the only input types. ASE renames its stroke point to `StrokeSample` and uses `PointerKind`. | PLAT, ASE, UI |
| R5.6 | **Normals are world space** (EXP item 6), stated by REN. | REN |
| R5.7 | **Part surface textures** (EXP item 7). REN provides a canonical part surface texture render mode, producing texels in the part's surface uv, for engine export. | REN, EXP |
| R5.8 | **Tile atlas** (CI-PERF-06). REN adopts PERF's tile atlas for interactive display (ADR-1061). | REN |
| R5.9 | **Key light** (CI-UI-14). Accepted per ADR-0417. ART provides the query that the light overlay reads. | ART |
| R5.10 | **Texel counts** (GEO item 3) come from GEO's `texel_counts`, and nothing else stores a second count. | RAS, REN |

## R6. Ownership splits

| # | Ruling | Areas to update |
|---|---|---|
| R6.1 | **Sprite sheets** (EXP item 3). ADR-0760 is accepted. EXP owns packing, arrangements and the pixel editor-compatible metadata. ASE's `sheet.*` commands build an `ExportTarget::Atlas`. | ASE, EXP |
| R6.2 | **PNG and GIF codecs** (EXP item 2). EXP owns the PNG codec rules. ASE part D references them, and keeps GIF and the other formats. | ASE, EXP |
| R6.3 | **ASE numbering.** Part A uses ids 001–199, part B 200–399, part C 400–599 and part D 600–799, for REQ, AC, INV and TEST alike. Part A's stale partition text is corrected. ASE ADRs use free numbers in 0450–0499 as listed in `decisions/README.md`. | ASE |
| R6.4 | **Frame duration** is `u32` with range `1..=65535` ms. Importing a 0 ms frame stores 1 ms and emits a diagnostic, because a 0 ms frame is not representable in the pixel editor's interface. | ASE |
| R6.5 | Accepted: part D's model requests (b), (c) and (d), part D's `keymap` namespace, and the split of `sprite` error codes by prefix. | ASE, DATA |
| R6.6 | **Name collisions.** ASE renames its brush buffer type to `BrushImage`, leaving `Pattern` to ART. PHY keeps `ColliderShape`, separate from GEO's `Shape`, and GEO stops listing `Shape` as a PHY input. | ASE, GEO |
| R6.7 | **Grammar common model** (critical, both GRM `_interfaces.md`). One shared document, `synthesis/grammars/common.md`, defines `GrmPlanHeader`, `GrmStage`, `GrmDiagnostic` and the `err:grm.*` code table. Fauna and flora adopt it and delete their own stage, diagnostic and header types. `REQ-GRM-501` is flora's. | GRM |
| R6.8 | **Rigging authority.** RIG is authoritative for joint-limit units (radians) and ranges, the rest-frame definition (CI-RIG-01), the Ball-to-cone-twist mapping (PHY adopts it), fresh-vertex weights, and the ANI adapter signatures and retarget translation rule (ANI adopts them). Subdivided vertices with more than four influences keep the four largest weights, ties broken by smaller bone id, then renormalize. | RIG, ANI, PHY, GEO, EXP |
| R6.9 | **Owners are authoritative for their variants.** For EXP item 9 (variant names), EXP maps the owners' variants and does not dictate them. | EXP |
| R6.10 | **Material flat colour** (EXP item 14). ART defines `Material::flat_colour` as the ramp entry at the material's middle band. | ART |
| R6.11 | **Parameter overrides** are SYN's `GeneratorInstance` store, as tier 1 of EDIT's precedence. A binding hosts pixel overrides (ADR-0508). `Provenance::Override` stays reserved. | EDIT, DATA, SYN |

## R7. Surfaces, security and verification

| # | Ruling | Areas to update |
|---|---|---|
| R7.1 | **MCP tool names** (CI-MCP-03). ADR-0800 is accepted: the tool name is the command id with `.` replaced by `_` (e.g. `layer_create`), and namespaces contain no underscore. Contracts §4 is amended. | MCP, ARCH |
| R7.2 | **Capability names** (CI-MCP-06, CI-SEC-06). SEC's ADR-1001 names and the profiles of `capabilities.md` §9 are canonical, and MCP and AUTO adopt them. `agent.open` installs the session's grants in its own transition, under rules G8, G8b and G9 (CI-MCP-09, CI-SEC-23). | MCP, AUTO, SEC |
| R7.3 | Accepted as SEC states: SEC items 7–10, 18, 20, 22, 24 and 25, `err:permission.path_refused`, and the token record and carriage. | MCP, UI, AUTO |
| R7.4 | Accepted: CLI and SDK actors take Human trust with no host capability (CI-AUTO-04). The `eidovra-headless` binary and `eidovra-sdk` crate exist (CI-AUTO-01). The `eidovra-bench` tool crate may read a clock (CI-PERF-04). | ARCH, AUTO, SEC, PERF |
| R7.5 | **Performance gates** are verification artefacts, not commands (CI-PERF-01). | PERF |
| R7.6 | **Panics** are allowed in test code only. The no-panic rule of contracts §16 applies to non-test code of core crates. | VER |
| R7.7 | **State hash.** VER's ADR-1109 is the definition, and PLAT references it. | PLAT, VER |
| R7.8 | **Error namespaces.** An area owns the `err:` namespaces equal to its command namespaces, plus the extra namespaces listed here: `platform` (PLAT), `store` (PER), `keymap` (ASE), `grm` (GRM), `format` (ASE). Contracts §16 is amended. | all |
| R7.9 | **`evt:` identifiers** (CI-ARCH-06). The form `evt:<namespace>.<name>` is added to `traceability/identifiers.md`, with heading or table-row definitions owned by ARCH. | ARCH |
| R7.10 | **Forbidden phrases** do not apply inside fenced code blocks or inline code spans, so lint names such as `clippy::todo` can be written (DEF-ARCH-R1-134). | ARCH |
| R7.11 | **Browser screen reader** support is `Degraded` (ADR-0979) until PLAT pins an egui/eframe version with a verified AccessKit web adapter. PLAT adds the capability row. | PLAT, UI |

## R8. Duplicate definitions found by the validator after round 1

Within one area: keep the definition in the dedicated file (the `errors.md` catalogue, the panel's own file,
the component's own file, `structure/types.md` once) and turn every other occurrence into a reference. An index
or registry table refers to an identifier without a definition row: write the id in a non-first column or as a link.

Across areas, the keeper is fixed here; the other area deletes its definition and references the keeper, or renames
its own different concept as stated.

| Identifier | Keeper | Other area does |
|---|---|---|
| `type:PlaybackState` | ANI | ASE references ANI's type |
| `type:SelectionTarget` | UI (`frontend/interactions/selection-commands.md`) | ARCH references |
| `err:validate.decode_failed`, `err:validate.schema_too_new` | DATA | PER references |
| `type:ContentHash` | DATA | GRM references |
| `term:sprite`, `term:frame`, `term:layer` | ASE (`structure/types.md`, one occurrence) | DOM references |
| `type:Pattern` | ART | ASE renames its brush buffer to `BrushImage` |
| `type:PointerSample` | PLAT | ASE renames its stroke point to `StrokeSample` |
| `type:Side` | none | UI renames to `DockSide`, GRM renames to `BodySide` |
| `type:PaletteEntry` | RAS | UI renames its view row to `PaletteEntryView` |
| `type:CommandRef` | UI shell (`application-shell/types.md`) | components reference |
| `type:NodeView` | SYN (presentation record, R4.6) | UI panel renames its view model to `GraphNodeView` |
| `type:ConstraintKind` | PHY | ART renames to `VisualConstraintKind` |
| `type:ReviewRecord`, `type:GoldenManifestEntry` | VER | ART references |

## R9. Rulings on items raised in round 2

| # | Ruling | Areas to update |
|---|---|---|
| R9.1 | **Lights** (DEF-ARCH-R2-102). `Document` has no `lights` table. The key light is the art direction's `LightConvention` (ADR-0417). Additional point and spot lights are scene objects of an ENV `Scene` (`SceneObjectKind::Light`), placed and selected like other scene objects. ADR-0132 is superseded on this point. `SelectionTarget::SceneObject` covers lights, and `SelectionScope::AllLights` selects the light scene objects of the active scene (DEF-ARCH-R1-500). | ARCH, ENV, REN, UI |
| R9.2 | **Sprites are separate store objects** (DEF-PER-R2-131). Each sprite is its own content-addressed object, and the document body references it by hash. Cel pixel buffers are separate blobs referenced by hash from the sprite object. Identical cels and sprites are therefore shared between revisions and branches, and a small edit rewrites only the touched cel blob, the sprite object and the document body. | PER, DATA |
| R9.3 | **Wide integer words** (DEF-REN-R2-310). ADR-0425 is confirmed. ADR-0016's "intermediates fit in 32 bits" means every primitive operation is a 32-bit word operation. Multi-word values (`Wide<2>`, `Wide<3>`) built from 32-bit words with defined carry, borrow and multiply-high algorithms are allowed, provided each algorithm is specified once and emitted for CPU and GPU alike. | REN, ART, VER |
| R9.4 | **Exact GPU visibility** (DEF-REN-R2-311). The GPU canonical-feature path does not use the fixed-function depth test. It rasterizes in compute passes over the quantized primitives with the canonical top-left coverage rule. Pass 1 takes a storage-buffer `atomicMax` of the 32-bit quantized depth per pixel. Pass 2 takes an `atomicMin` of the primitive ordinal among fragments whose depth equals the stored maximum. Pass 3 shades the winners. This equals the canonical CPU winner rule (greatest depth, then smallest primitive ordinal) bit for bit. A backend that reports neither compute shaders nor atomics reports the features `Degraded` and shows canonical CPU output for them (contracts §13, ADR-1641); the browser build requires both (ADR-1640). Display-only overlays (gizmos, grids) may use the fixed-function pipeline. | REN, PLAT, PERF |

## R10. Rulings after round 3

| # | Ruling | Areas to update |
|---|---|---|
| R10.1 | **Where selection lives** (DEF-UI-R3-665). The selection *set* is session state. `SessionState` holds it per `(actor, document)`, so an agent's selection never disturbs the human's, and commands and MCP tools act on the caller's selection. `UiState` holds only presentation of it: the primary item shown in inspectors, hover and the marquee in progress. Panels read the set through `qry:selection.get`. Rulings R4.3's `selection_primary` stays in `UiState` as presentation. | ARCH, UI |
| R10.2 | **Contract amendments** are recorded in ADR-0017 (eff identifiers, type rows, pinned recordings, integer nearest colour, job kinds). | all |
| R10.3 | **Default layouts** (DEF-UI-R1-651, DEF-UI-R3-700). The single authority for the default dock tree of each workspace is `frontend/application-shell/workspaces-presets.md` `preset(id)`. The workspace documents in `frontend/workspaces/` cite it and annotate it. They never define a second tree. Each preset contains the document group, and that group is never closed. | UI |
| R10.4 | **Panel ids** (DEF-UI-R1-653, DEF-UI-R2-914). The panel registry (`frontend/application-shell/panel-registry.md`) is the only list of `ui:panel.*` ids. Workspaces, mockups, scenarios and other areas use those ids exactly. Alias rows are removed. A panel the workspaces need that has no registry row gets a row and a panel document in `frontend/panels/`. | UI, all |

## R11. Rulings after round 5

| # | Ruling | Areas to update |
|---|---|---|
| R11.1 | **Gesture state lives in `UiState`** (DEF-UI-R3-680). `UiState.interaction` holds the viewport and panel gesture state machine, with default `Idle`. It is never persisted: it is not part of layouts or preferences. Keeping it in the core state makes gestures replayable and testable as data, which the functional core requires. ADR-0956's `UiTransient` is superseded on this point: the boundary keeps only raw platform handles (pointer capture tokens and IME composition handles), never a gesture state. `interactions/state-machines.md` section 1.3 and `viewport/_interfaces.md` name `UiState.interaction`. | UI |
| R11.2 | **No local highlight sets** (DEF-UI-R3-664 item 1). Under R4.4 and R10.1, `SelectionTarget` covers every selectable kind, so panels never keep a local highlight set. ADR-0961's interim local-highlight clause is superseded. ADR-0986's bounded list of ten kinds becomes variants of `SelectionTarget`, and `frontend/panels/common.md` section 5.5 rule 7 reads the session selection. | UI, ARCH |
| R11.3 | **Editorial ADR fixes** (DEF-UI-R3-664 items 2–4). Panel ids and command names cited inside earlier ADRs are corrected in place to the registry names (ADR-0960, ADR-0966, ADR-0967). This is a correction of references, not a change of decision. The commands `cmd:ui.sampler_pause`, `cmd:ui.export_pick_destination` and `cmd:ui.export_cancel` join ADR-0967's write list. Records that need a new number when an area's range is full take the next free number in the principal range 0018–0099. | UI |

## R12. Rulings during round 8

| # | Ruling | Areas to update |
|---|---|---|
| R12.1 | **Validator rules of REQ-VER-023.** `tools/specval.py` now enforces AC-VER-023.1 (identifier fragments in heading and identifier-list field positions), AC-VER-023.2 (ownership and duplicates, as before) and AC-VER-023.3 (every AC and INV is named by a TEST `Verifies` field). The format of error catalogues is the principal's (identifiers.md). Catalogues are not required to carry a `Returned by` column. AC-VER-023.4 is therefore restated by VER as a one-directional check: every code in a command's or query's `Errors` field resolves to a defined `err:` identifier (the dangling-reference check), and every defined `err:` code is named by at least one `Errors` field, acceptance criterion or test, so no catalogue entry is orphaned. | VER, all |
| R12.2 | **Test coverage is part of completeness.** An AC or INV that no TEST names is a validator error. Areas add TEST entries (with `Verifies` and `Method`) for each one the validator reports. A PRD criterion is verified by a TEST-PRD that runs the conformance check its criterion names. | all |

## R13. Rulings after round 9

| # | Ruling | Areas to update |
|---|---|---|
| R13.1 | **Computed vectors are implementation deliverables** (DEF-VER-R6-346, DEF-SYN-R2-130, DEF-SYN-R4-332). A value that only a conforming implementation can compute, such as a BLAKE3 content hash over a canonical encoding, is not written into the specification by hand. The specification defines the input exactly and names the vector, for example `V-LIMB-SEM`, together with its file (`vectors/*.tsv`) and the command that generates it. Examples write the value as the named vector in angle brackets, for example `<V-LIMB-SEM>`, and decoders in tests substitute it from the vector file. Generating and freezing each vector is part of the completion gate of the work package that implements the producing function, and the implementation dependency graph lists it there. A placeholder that names its vector is therefore complete specification text. | SYN, VER, IMPL |
| R13.2 | **Validator tooling** (DEF-VER-R7-990, -R8-320, -R9-765, DEF-IMPL-R9-616, DEF-ARCH-R9-615, DEF-VER-R2-858). `tools/specval.py` implements AC-VER-023.1 to AC-VER-023.5 and the registry annotations of `data-model/annotations.md` section 2. Its fixtures live under `tools/fixtures/specval/`. This is done by the coordinator's tooling work package, not by the area authors. | VER, IMPL |
| R13.3 | **Owner and project resolution** (DEF-SEC-R7-502, DEF-PER-R7-900, DEF-PER-R9-600). PER defines `owner_of(&ProjectState, AnyId) -> Option<OwnerRef>` and `project_of(&ProjectState, AnyId) -> Option<Id<Project>>`, covering every authored entity kind, including library entries (which belong to their project's library). SEC uses them as defined. | PER, SEC |
