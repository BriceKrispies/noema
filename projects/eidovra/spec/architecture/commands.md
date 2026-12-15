# Commands, envelopes and errors

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §4, §9.1, §16.

A command is the only way application state changes. This document fixes the `Command` enum, the
mechanical mapping from command identifiers to enum variants, the JSON shape, the envelope, the
error model, and the commands of the `app` and `txn` namespaces. Diagnostics commands are in
[diagnostics.md](diagnostics.md); `effect.result` and `job.cancel` are in
[effects-jobs.md](effects-jobs.md).

## 1. The Command enum

Every namespace of contracts §9.1 has one variant. The namespace owner defines the payload enum
`<Pascal(ns)>Command` in its own crate (`type:<Pascal(ns)>Command`, owner = namespace owner).
Pascal(ns) is the namespace with its first letter uppercased (`layer` → `Layer`, `animstate` →
`Animstate`, `ui` → `Ui`).


### type:Command

- **Owner:** ARCH

```rust
pub enum Command {
    App(AppCommand),                  // cmd:app.*                        ARCH (section 3)
    Transaction(Vec<Command>),        // cmd:txn.apply                    ARCH, exception E1 (section 4)
    EffectResult(EffectResult),       // cmd:effect.result                ARCH, exception E2 (effects-jobs.md)
    Job(JobCommand),                  // cmd:job.*                        ARCH (effects-jobs.md)
    Diag(DiagCommand),                // cmd:diag.*                       ARCH (diagnostics.md)
    Project(ProjectCommand),          // project.*                        PER
    Document(DocumentCommand),        // document.*                       PER
    History(HistoryCommand),          // history.*                        PER
    Revision(RevisionCommand),        // revision.*                       PER
    Branch(BranchCommand),            // branch.*                         PER
    Autosave(AutosaveCommand),        // autosave.*                       PER
    Asset(AssetCommand),              // asset.*                          DATA
    Node(NodeCommand),                // node.*                           DATA
    Component(ComponentCommand),      // component.*                      DATA
    Validate(ValidateCommand),        // validate.*                       DATA
    Generator(GeneratorCommand),      // generator.*                      SYN
    Variation(VariationCommand),      // variation.*                      SYN
    Geometry(GeometryCommand),        // geometry.*                       GEO
    Palette(PaletteCommand),          // palette.*                        RAS
    Sprite(SpriteCommand),            // sprite.*                         ASE
    Frame(FrameCommand),              // frame.*                          ASE
    Layer(LayerCommand),              // layer.*                          ASE
    Cel(CelCommand),                  // cel.*                            ASE
    Tag(TagCommand),                  // tag.*                            ASE
    Slice(SliceCommand),              // slice.*                          ASE
    Tileset(TilesetCommand),          // tileset.*                        ASE
    Tilemap(TilemapCommand),          // tilemap.*                        ASE
    Mask(MaskCommand),                // mask.*                           ASE
    Draw(DrawCommand),                // draw.*                           ASE
    Brush(BrushCommand),              // brush.*                          ASE
    Transform(TransformCommand),      // transform.*                      ASE
    Clipboard(ClipboardCommand),      // clipboard.*                      ASE
    Image(ImageCommand),              // image.*                          ASE
    Grid(GridCommand),                // grid.*                           ASE
    Guide(GuideCommand),              // guide.*                          ASE
    Tool(ToolCommand),                // tool.*                           ASE
    Color(ColorCommand),              // color.*                          ASE
    Onion(OnionCommand),              // onion.*                          ASE
    Sheet(SheetCommand),              // sheet.*                          ASE
    Override(OverrideCommand),        // override.*                       EDIT
    Conflict(ConflictCommand),        // conflict.*                       EDIT
    Bake(BakeCommand),                // bake.*                           EDIT
    Render(RenderCommand),            // render.*                         REN
    Camera(CameraCommand),            // camera.*                         REN
    Artdir(ArtdirCommand),            // artdir.*                         ART
    Material(MaterialCommand),        // material.*                       ART
    Rig(RigCommand),                  // rig.*                            RIG
    Bone(BoneCommand),                // bone.*                           RIG
    Ik(IkCommand),                    // ik.*                             RIG
    Skin(SkinCommand),                // skin.*                           RIG
    Socket(SocketCommand),            // socket.*                         RIG
    Pose(PoseCommand),                // pose.*                           RIG
    Physics(PhysicsCommand),          // physics.*                        PHY
    Sim(SimCommand),                  // sim.*                            PHY
    Anim(AnimCommand),                // anim.*                           ANI
    Clip(ClipCommand),                // clip.*                           ANI
    Key(KeyCommand),                  // key.*                            ANI
    Curve(CurveCommand),              // curve.*                          ANI
    Animstate(AnimstateCommand),      // animstate.*                      ANI
    Scene(SceneCommand),              // scene.*                          ENV
    Terrain(TerrainCommand),          // terrain.*                        ENV
    Biome(BiomeCommand),              // biome.*                          ENV
    Scatter(ScatterCommand),          // scatter.*                        ENV
    Export(ExportCommand),            // export.*                         EXP
    Embed(EmbedCommand),              // embed.*                          PLAT (platforms/embedding.md, ADR-1169)
    Agent(AgentCommand),              // agent.*                          MCP
    Permission(PermissionCommand),    // permission.*                     SEC
    Ui(UiCommand),                    // ui.*                             UI
    Workspace(WorkspaceCommand),      // workspace.*                      UI
    Panel(PanelCommand),              // panel.*                          UI
    Viewport(ViewportCommand),        // viewport.*                       UI
    Selection(SelectionCommand),      // selection.*                      UI
    Prefs(PrefsCommand),              // prefs.*                          UI
}
```

### 1.1 Mapping rule

- Namespace-to-variant mapping is mechanical: `cmd:<ns>.<verb>` is `Command::<Pascal(ns)>(<Pascal(ns)>Command::<Pascal(verb)>)`, where Pascal(verb) turns `snake_case` into `CamelCase` (`set_opacity` → `SetOpacity`). Contracts §4 example: `cmd:layer.create` is `Command::Layer(LayerCommand::Create(..))`.
- Exception E1: the `txn` namespace maps to `Command::Transaction(Vec<Command>)` because contracts §4 fixes that name and shape.
- Exception E2: `cmd:effect.result` maps to `Command::EffectResult(EffectResult)` because contracts §4 and §14 fix that name.
- Exception E3: `cmd:app.tick` maps to `Command::App(AppCommand::Tick { now })`. Contracts §8 writes `Command::Tick { now: Timestamp }` as shorthand; this document is the binding form, and the shorthand refers to it.
- The exceptions are exactly E1–E3. Any other top-level variant that does not follow §1.1 is an archlint failure (ARCH-LINT-018).
- `validate` is a query-only namespace (`qry:validate.*`, DATA operations §1.2). Its payload enum `ValidateCommand` is
  uninhabited, so the variant `Command::Validate` exists, as §9.1 requires one variant per namespace, and cannot
  be constructed. The rule of §1.2 counts it. This is the decision of DEF-ARCH-R1-004.
- There is no `light` namespace: contracts §9.1 lists none (rulings-r1 R9.1, ADR-0417 withdraw `cmd:light.*`), so the enum has no `Light` variant. The key light is `ArtDirection.light` and additional lights are scene objects (ADR-0138).

### 1.2 Registry check

`eidovra-macros` derives, for every namespace enum, a static table `NAMES: &[&str]` of its `<ns>.<verb>`
strings. The `Command` enum's full name table is the concatenation of those tables plus the three
exception names. archlint compares that table with the `cmd:` identifiers in
`spec/traceability/registry.json` (ARCH-LINT-018). A `cmd:` identifier without a variant, or a
variant without a `cmd:` identifier, fails the check.

## 2. JSON shape

A command serializes as

```json
{"cmd": "layer.create", "args": { ... }}
```

Rules:

| Rule | Statement |
|---|---|
| J1 | `cmd` is the exact `<ns>.<verb>` string. Lookup is case-sensitive. |
| J2 | `args` is the JSON object of the variant payload, with field names in `snake_case`. A command with no payload has `args` equal to `{}`; `args` may be omitted for such a command and is then read as `{}`. |
| J3 | Every payload struct carries `#[serde(deny_unknown_fields)]`. An unknown field is `err:app.invalid_payload`. |
| J4 | Defaults are not allowed in command payloads (no `#[serde(default)]`). A missing required field is `err:app.invalid_payload`. |
| J5 | `u64`, `i64` and `u128` values that can exceed 2^53−1 are serialized as decimal strings (u64, i64) or as 32 lowercase hexadecimal characters (u128). `CommandId`, `ReplicaId` and `Timestamp` are decimal strings in JSON. This keeps browser JavaScript interop exact. |
| J6 | `Transaction` serializes as `{"cmd": "txn.apply", "args": {"commands": [<command>, ...]}}`. |
| J7 | Floats are serialized only where the owner allows them; NaN and infinity are rejected at deserialization (`err:app.invalid_payload`, contracts §10 rule 4). |
| J8 | Byte strings (`Vec<u8>`, `Arc<[u8]>`) are serialized as lowercase hexadecimal text of two characters per byte, with no prefix. A 1 MiB inline job output therefore occupies 2 MiB of JSON, inside the 4 MiB envelope limit (effects-jobs.md §2, `JOB_OUTPUT_INLINE_MAX`). Deserialization rejects odd length and uppercase digits. |
| J9 | Every payload that addresses document content carries `document: Id<Document>` (rulings-r1 R3.6), so routing never searches for the owning document. Node ids are unique within a project by construction (GEO). |

## 3. Envelope and identity types


### type:CommandEnvelope

- **Owner:** ARCH

```rust
pub struct CommandEnvelope {
    pub id: CommandId,
    pub actor: ActorId,
    pub replica: ReplicaId,                  // eidovra-base
    pub issued_at: Timestamp,                // eidovra-base; metadata only
    pub precondition: Option<Precondition>,
    pub mode: ExecutionMode,
    pub command: Command,
}

```


### type:ExecutionMode

- **Owner:** ARCH

```rust
pub enum ExecutionMode { Execute, DryRun }   // JSON: "execute" | "dry_run"

```


### type:CommandId

- **Owner:** ARCH

```rust
pub struct CommandId(pub u64);               // valid range 1..=u64::MAX; 0 is invalid
```


### type:ActorId

- **Owner:** ARCH (crate `eidovra-model`, ADR-0107)

```rust
pub struct ActorId(SmolStr);                 // validated: [a-z0-9][a-z0-9._-]{0,63}; field private

impl ActorId {
    pub fn new(text: &str) -> Result<ActorId, ActorIdError>;
    pub fn system() -> ActorId;              // the reserved actor "system" of ADR-0118; host input cannot name it
}
```

The reserved actor `system` belongs to the runner and the timers (ADR-0118). The host rejects submissions
that name it with `err:app.invalid_envelope`.


### type:Precondition

- **Owner:** ARCH

```rust
pub enum Precondition {
    ProjectHash(ContentHash),                              // ContentHash of the whole ProjectState
    DocumentHead { document: Id<Document>, revision: RevisionId },
}
```

| Type | Rule |
|---|---|
| `CommandId` | Unique per actor. Within one actor it is strictly increasing across successfully applied commands (S8 in state-model §2.1, rule E4 in transition.md §2.1). |
| `ActorId` | Chosen by the caller. Conventions: `user`, `cli`, `test`, `agent-<session>`. The core treats it as an opaque validated string. |
| `ReplicaId` | Supplied by the boundary (contracts §6.2). The core validates only that it is a valid `ReplicaId`. |
| `ExecutionMode` | `DryRun` changes nothing and executes nothing (transition.md §5). |
| `Precondition` | Checked before the command runs (transition.md §3). |

The envelope itself is validated before dispatch:

| Code | Condition |
|---|---|
| [err:app.invalid_envelope](transition.md) | `id == 0`, `actor` fails its syntax, or `replica` is not a valid `ReplicaId`. Defined in transition.md §7. |
| [err:app.stale_command_id](transition.md) | `id <= last_command_per_actor[actor]`, for any actor except `system` (ADR-0118). Defined in transition.md §7. |
| [err:app.actor_limit](transition.md) | `last_command_per_actor` would exceed `ACTORS_MAX` (state-model §5). Defined in transition.md §7. |

## 4. Errors


### type:CommandError

- **Owner:** ARCH

```rust
pub struct CommandError {
    pub code: ErrorCode,              // err:<ns>.<code>
    pub message: String,              // English, one sentence, for humans
    pub path: Vec<PathSegment>,       // location in the payload or in the document
    pub details: ErrorDetails,        // typed per code; serialized to JSON for MCP
}

```


### type:ErrorCode

- **Owner:** ARCH (crate `eidovra-model`)

```rust
pub struct ErrorCode(SmolStr);            // private field; e.g. "app.stale_command_id"; matches [a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+

impl ErrorCode {
    pub fn new(text: &str) -> Result<ErrorCode, ErrorCodeError>;   // the only validated constructor (ADR-0115)
    pub fn known(text: &str) -> ErrorCode;   // a declared code; falls back to err:app.internal if text fails validation
    pub fn as_str(&self) -> &str;
}
```

`ErrorCode` serializes as its text (ADR-0104, ADR-0115). The fallback of `known` is unreachable in a
passing build, because every owner's test checks that its codes validate (TEST-ARCH-020).


### type:PathSegment

- **Owner:** ARCH

```rust
pub enum PathSegment {
    Field(SmolStr),                   // a named payload field
    Index(u32),                       // position in a list; a failing transaction prefixes its index (section 6)
    Key(SmolStr),                     // a map key
}

```


### type:ErrorDetails

- **Owner:** ARCH (crate `eidovra-model`)

```rust
pub struct ErrorDetails {
    pub fields: OrdMap<SmolStr, DetailValue>,   // the serialized form; keys and value types declared per code in the owner's err: table (ADR-0115)
}

```

Each owner's typed error enum builds its `ErrorDetails` through one function that produces exactly the
keys of the `err:` row (rule E3). The schema is the typed per-code payload that contracts §16 requires.


### type:DetailValue

- **Owner:** ARCH

```rust
pub enum DetailValue {
    Null,
    Bool(bool),
    Int(i64),
    Text(String),
    Id(String),                       // a canonical id text (eidovra-base prefix form)
    List(Vector<DetailValue>),
    Map(OrdMap<SmolStr, DetailValue>),
}
```

A `DetailValue` nests lists and maps at most 8 levels (WG-6877): the values the commands build are at most 3 deep (a map of lists of ids), and the canonical encoder of the type declares that bound to the application build (`canon.encode.DetailValue`, `tools/eidovra-spec/translate.py`, `CANON_DEPTH`), which refuses a recursion with no declared depth.

Rules:

| Rule | Statement |
|---|---|
| E1 | Each subsystem's error values are a typed Rust enum that maps one-to-one onto its `err:` codes; `From<Enum> for CommandError` sets `code`, `message`, `path` and `details`. The enum is owned by the subsystem. |
| E2 | `message` is English, one sentence, and never contains a secret or a file system path outside the project. |
| E3 | `details` key sets are fixed per code by the `err:` table row. A detail key not in that table is a defect caught by TEST-ARCH-020. |
| E4 | `path` lists the payload location of the fault, root first. An empty list means the whole command. |
| E5 | Errors are values. A command that returns `Err` leaves the input state unchanged (contracts §4). |

```noema arch.command_result
def arch.state_after :: app_state -> result(pair(app_state, array(effect)), error_code) -> app_state.
arch.state_after(S, R) := case(R, [ Ok(Next) => pair.first(Next), Err(_) => S ]).
def arch.error_detail :: any -> str -> detail_value.
```

`arch.state_after(S, R)` is the state that results from applying a command to `S` with the outcome `R` (the value of `cmd:` function, `mechanical-forms.md` section 3.3): the state of the pair of `Ok(Next)`, and `S` itself for an `Err` (rule E5). `arch.error_detail(R, Key)` is the value under the details key `Key` of the error that the result `R` carries (a `CommandError` for a `cmd:` or `qry:` function, rule E3 fixes the keys of each code; the same keys of an `err:` row for a function of a subsystem that returns an error value, rule E1); it is defined for an `Err`.

`QueryError` is specified in [queries.md](queries.md).

### 4.1 Error codes of the app namespace

These codes are declared by ARCH in `app`, and their details follow rule E3.

| Code | Condition | Details keys |
|---|---|---|
| `err:app.internal` | A declared code failed validation (ADR-0115); unreachable in a passing build | `name` (text) |
| `err:app.inbox_full` | A host submission finds the inbox at `INBOX_MAX` (runtime.md §2, ADR-0118) | `limit` (1024) |
| `err:app.host_stopped` | The host stopped before the reply was sent (ADR-0118) | none |
| `err:app.replica_missing` | A create route (`cmd:project.new`, `cmd:document.create`, `cmd:sprite.create`, `cmd:layer.create`) runs while the window's replica is `None`, that is before the host's `Started` event (runtime.md section 2.2) | none |

The codes of `transition` are in [transition.md](transition.md) §7.

**Gate codes of registered steps** (ADR-0092 item 5). A code that a registered post-transition step returns (transition.md §2.5) is a gate of every command and is not repeated in each command's `Errors` line. The registered steps and their codes at this revision: `edit.reconcile` returns `err:validate.id_exhausted` (DATA; the counter of the envelope's replica is exhausted). The project gate (transition.md §3.1) is a gate in the same sense: `err:project.not_found` and `err:validate.project_not_open` need not be listed by a command whose payload names a project, although the DATA and ANI commands list them for the reader.

**Session writes outside the namespace.** A command may write the session field of another owner only where state-model.md §2.1 allows it: `cmd:brush.delete` (ASE) resets `SessionState.tool_settings` entries in the same transition as the library change, and that write is not undone (rule S21). `cmd:agent.open` (MCP) calls `evict_actor` (state-model.md §2.5). No other command writes a field outside its owner's namespace except through the rules S10, S20 and the project and document close commands of PER.

### 4.2 Command receipts

A command whose owner returns a value (a created id, a camera, a count) returns it as a receipt. The value
travels as `Effect::Emit(DomainEvent::Receipt { command, receipt })` (domain-events.md §1), so `transition`
keeps its contract signature (contracts §4), and the runtime copies each receipt of an applied command into
its reply (runtime.md §1.1). Every namespace whose owner returns a receipt has one variant (rulings-r1 R2.12).

### Receipt enum `CommandReceipt` (ARCH, not an identifier)

This enum is named `CommandReceipt` without a `type:` identifier, because the receipt type of DATA's own
namespaces (data-model/operations.md §2) is a different concept and is not registered here. DATA renames that type
(DEF-ARCH-R2-100), so no two definitions share the name.

- **Owner:** ARCH

```rust
pub enum CommandReceipt {
    Data(DataReceipt),              // asset.*, node.*, component.* (DATA)
    Edit(EditReceipt),              // override.*, conflict.*, bake.* (EDIT)
    Sprite(SpriteReceipt),          // sprite.* (ASE)
    Frame(FrameReceipt),            // frame.*, including playback (ASE)
    Layer(LayerReceipt),            // layer.* (ASE)
    Cel(CelReceipt),                // cel.* (ASE)
    Tag(TagReceipt),                // tag.* (ASE)
    Slice(SliceReceipt),            // slice.* (ASE)
    Grid(GridReceipt),              // grid.* (ASE)
    Guide(GuideReceipt),            // guide.* (ASE)
    Tilemap(TilemapReceipt),        // tilemap.* (ASE)
    Tileset(TilesetReceipt),        // tileset.* (ASE)
    Onion(OnionReceipt),            // onion.* (ASE)
    Draw(DrawReceipt),              // draw.* (ASE)
    Physics(PhysicsReceipt),        // physics.* only (PHY); sim.* has the one variant Sim below
    Render(RenderReceipt),          // render.* (REN)
    Camera(CameraReceipt),          // camera.* (REN)
    Sim(SimReceipt),                // sim.* (PHY)
    Mask(MaskInfo),                 // mask.* (ASE; editor/pixel-editor/selection/commands.md)
    Clipboard(ClipboardReceipt),    // clipboard.* (ASE; editor/pixel-editor/selection/clipboard.md)
    Transform(ScopeReceipt),        // transform.* (ASE; editor/pixel-editor/selection/)
    Image(ImageReceipt),            // image.* (ASE; editor/pixel-editor/color-image/, incl. ConvertReceipt and ScopeReceipt)
    Geometry(GeometryReceipt),      // geometry.* (GEO): None, VertexMap or VertexMaps; geometry/commands.md §1 (triangles_add, remove_triangles, extrude_triangles, subdivide)
    Generator(GeneratorReceipt),    // generator.* (SYN): graph_edit gives version, new_version and allocated keys (synthesis/commands.md §3)
    Variation(VariationReceipt),    // variation.* (SYN): materialize gives the created instance ids (synthesis/commands.md)
}
```

Each payload type is defined by its owner. The namespaces that return a receipt are those whose owner's
specification names one; a namespace whose command returns no value uses `CommandReceipt::None` of its
owner. A namespace missing from the enum with a receipt is a defect found by review. Each namespace has at most one variant: `sim.*` is `Sim(SimReceipt)` only, and the `physics.*` row never lists it (DEF-ASE-R2-400).

## 5. The app namespace

Owner: ARCH. Session behaviour: state-model §2.


### type:AppCommand

- **Owner:** ARCH

```rust
pub enum AppCommand {
    Quit,                                  // no payload: no force flag (ADR-0869, ADR-0146 item 17)
    Tick { now: Timestamp },
    TimerSet { key: TimerKey, due: Timestamp },
    TimerClear { key: TimerKey },
}

```


### Host-only commands

`cmd:app.tick` is gated by the SEC capability `host.clock`, which only the host session holds. `cmd:autosave.probe` (PER) is host trust in the same way: the host submits it at start, and the Home view refresh and the MCP tool `autosave_probe` reach it only under the host grant (`persistence/autosave-recovery.md` §4.2). It fills `SessionState.recovery` (state-model.md §2, S19). `cmd:autosave.recover` is not host-only: it starts the ordinary `cmd:project.open` pipeline and is gated like it. Neither command changes any field other than `recovery` and the project-open fields of the pipeline.

### type:TimerKey

- **Owner:** ARCH

```rust
pub struct TimerKey(SmolStr);   // validated [a-z0-9][a-z0-9._-]{0,63}
```

**An id in a key.** The text form of an id is `<prefix>_<26 Crockford base32 characters>` (contracts §6.1), uppercase on output, and a key admits lowercase letters only. A key segment that names an id is the 26-character body in lowercase, without the prefix: `ui.eval.0000000000000g00000000000g`. Decoding folds case (`data-model/identity.md` §2), so the segment maps back to the id without loss. A key built from a longer text is `err:app.timer_key_invalid`.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_timers_max` | `256` | keys | `REQ-ARCH-033` |

### cmd:app.quit — Request application quit

- **Satisfies:** REQ-ARCH-030, REQ-ARCH-036
- **Gating:** REQ-ARCH-030, REQ-ARCH-036, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`. There is no `force` flag (ADR-0869, REQ-PER-056): a quit never discards unsaved work, and the only discard is `confirmed = true` on `cmd:project.close` or `cmd:document.close`, which the shell issues for each dirty project before the quit (`frontend/application-shell/window-and-chrome.md` §2.2).
- **Result:** `()`. On success `session.quit_requested = true`. The host observes it with `qry:app.status` and exits after the current frame (runtime.md §4).
- **Errors:** `err:app.unsaved_changes` (details: `documents` = list of `Id` for each open document whose `is_dirty` is true).
- **Undo:** None. Session state is not undoable.
- **Surfaces:** menu `ui:menu.file.quit`; shortcut `Ctrl+Q`; MCP tool `app_quit`; CLI `eidovra app quit` (the CLI form exits its own process after applying the command). `UI: menu entry above`.

Algorithm:
1. Collect `[id for (id, doc) in documents in key order if doc.is_dirty(head_of(&state.session.persistence, doc.branch))]` (ADR-0090 item 3). If non-empty → `Err(err:app.unsaved_changes)`.
2. Set `quit_requested = true`.
3. Return `Ok((state', []))`. The `CommandApplied` event is appended by transition.md §2 step 8 and is not emitted again here.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(dirty_documents(State)) > 0` | `err:app.unsaved_changes` | `REQ-ARCH-030`, `AC-ARCH-030.1` |
| 2 | `true` | `ok(app.quit_state(State), unit(), [])` | `REQ-ARCH-030`, `REQ-ARCH-036` |

`dirty_documents(State)` is the ascending list of the ids of the open documents whose `is_dirty(head_of(...))` holds (Algorithm step 1; the same list that `qry:app.status` reports). `app.quit_state(State)` is `State` with `session.quit_requested` set to `true` and no other field changed (step 2). `unit()` is the value `()`. The details of the error list the dirty documents.

**The two functions of the table as definitions (WG-6739).** `head_of(Persistence, Branch)` is `PersistenceSession.heads.get(&branch).copied()` (`persistence/revisions-branches.md` section 4): the head of the branch, or `None()` when `heads` has no entry for it. `document_is_dirty(State, D)` is `OpenDocument::is_dirty(head_of(...))` of the open document `D` (`state-model.md` section 1): the id of the head revision differs from `saved_at` (`head.map(|r| r.id) != self.saved_at`, so a branch without a head is dirty unless `saved_at` is `None()`); a document that is not open is not dirty. `dirty_documents(State)` is the ids of `documents` in key order for which `document_is_dirty` holds (Algorithm step 1); `array.filter` keeps the order of `map.keys`, which is ascending. `app.quit_state(State)` is `State` with `session.quit_requested` set to `true`, through the setters of `state-model.md` section 10.

```noema app.quit
def head_of :: persistence_session -> id(branch) -> option(revision_ref).
head_of(Persistence, Branch) := map.find(heads(Persistence), Branch).

def document_is_dirty :: app_state -> id(document) -> bool.
document_is_dirty(State, D) :=
    case(open_document.lookup(State, D),
         [ None() => false
         , Some(Od) => document_is_dirty_at(Od, head_of(persistence(session(State)), branch(Od))) ]).

def document_is_dirty_at :: open_document -> option(revision_ref) -> bool.
document_is_dirty_at(Doc, Head) :=
    case(Head, [ Some(R) => case(saved_at(Doc), [ Some(S) => S \== id(R), None() => true ])
               , None() => case(saved_at(Doc), [ Some(_) => true, None() => false ]) ]).

def dirty_documents :: app_state -> array(id(document)).
dirty_documents(State) := array.filter(document_is_dirty(State), map.keys(documents(session(State)))).

def app.quit_state :: app_state -> app_state.
app.quit_state(State) := app_state.with_session(State, session_state.with_quit_requested(session(State), true)).
```

### cmd:app.tick — Deliver a clock tick

- **Satisfies:** REQ-ARCH-033
- **Gating:** REQ-ARCH-033, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002, REQ-ASE-801
- **Effects:** eff:Emit, eff:Effect
- **Limits:** none
- **Payload:** `{ now: Timestamp }` (supplied by the host from its monotonic-to-epoch clock, contracts §8).
- **Result:** `()`.
- **Errors:** none of its own. The envelope errors (commands.md §4.1) apply to it before the decision table is read, and the `CommandError` of a `TickSubscriber` (state-model §2.4, `type:TickSubscriber`) is returned unchanged by row 1 (`pass`): ARCH defines no code for it, the code belongs to the subscriber's owner, and the whole tick fails with the input state kept.
- **Undo:** None.
- **Surfaces:** UI: none (the host sends it when a `Timer` effect is due); MCP: `app_tick`, generated like every command (ADR-0010) and gated by the SEC capability `host.clock`, which only the host session holds; CLI: `eidovra app tick --now <ms>` for batch replay only.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `tick.subscriber_failed(State, Now, Requester)` | `pass(tick.subscriber_error(State, Now, Requester))` | `REQ-ARCH-033`, `ADR-0116` |
| 2 | `true` | `ok(tick.state(State, Now, Requester), unit(), [each(tick.due_keys(State, Now), K, Emit(TimerFired(K))), each(tick.subscriber_effects(State, Now, Requester), E, Effect(E))])` | `REQ-ARCH-033`, `ADR-0116` |

Helper atoms of the table, each a pure function of its arguments (the numbered steps of the algorithm below are the same behaviour in order). `tick.now(State, Now)` is `max(Now, T)` when `last_tick` of `State` is `Some(T)` and `Now` otherwise (step 1; a clock that moves backwards is clamped, not an error). `tick.due_keys(State, Now)` is the ascending list of the keys of `timers` whose due time is at most `tick.now(State, Now)` (step 2). `tick.timers_state(State, Now)` is `State` with `last_tick` set to `Some(tick.now(State, Now))` and every due key removed from `timers` (steps 1 and 3). `tick.subscriber_run(State, Now)` is the fold of the registered subscribers of `TICK_SUBSCRIBERS` in name order (`anim`, `sim`, `ui.nudge_burst`, `ui.pending_eval`) over `tick.timers_state(State, Now)`: each `on_tick` receives the clamped time `tick.now(State, Now)` and the state the previous subscriber returned, and the fold ends at the first `Err` (step 4). `tick.subscriber_failed(State, Now)` holds when the fold ended with an `Err`, and `tick.subscriber_error(State, Now)` is that error, unchanged. `tick.subscriber_effects(State, Now)` is the concatenation, in subscriber order, of the effect lists the subscribers returned, and `tick.state(State, Now)` is the state of the fold with the closed documents expired (step 4a). Row 1 returns the error with the input state kept and none of the effects of the earlier subscribers: a tick is all or nothing (state-model §2.4). The `Emit(TimerFired(K))` effects come first, one per due key in key order, and the subscriber effects follow; the wake effect of step 5 is added by finalisation (transition.md §2.3 step 1), not by this table. `Effect(E)` stands for the effect `E` exactly as the subscriber returned it, of any variant of `type:Effect` (the head `eff:Effect` of `contracts.md` section 5).

**The helper atoms as definitions (WG-6739).** The functions of the table are the blocks below, each restating the sentence of the paragraph above that names it. A `Timestamp` is compared through `ui.ts` (`frontend/application-shell/commands-queries.md`), its integer of milliseconds. The four subscribers are the definitions `anim_on_tick` (`animation/time.md` section 8), `sim_on_tick` (`physics/commands.md` section 1.3), `ui.nudge_burst_on_tick` (`frontend/workspaces/index.md` section 18) and `ui.pending_eval_on_tick` (`frontend/workspaces/procedural-synthesis.md` section 7), each of the type `AppState -> Timestamp -> Result<(AppState, Vec<Effect>), CommandError>` with the error as its code text; `tick.subscriber(I, State, NowC)` is the subscriber at position `I` of `TICK_SUBSCRIBERS` in name order (`anim` 0, `sim` 1, `ui.nudge_burst` 2, `ui.pending_eval` 3), and `tick.subscriber_run` folds the positions `0` to `3` in that order: the effect list of a position is appended to those before it, and the first `Err` ends the fold and is its value (step 4). `tick.subscriber_error` and `tick.subscriber_effects` and `tick.state` are defined for a fold that did not fail (`tick.subscriber_failed` false) or, for the error, did fail; table row 1 reads the error only when the fold failed and row 2 reads the other two only when it did not, and outside that domain each function is total: `tick.subscriber_error` of a fold that did not fail is the empty text, `tick.subscriber_effects` of a fold that failed is the empty list, and `tick.state` of a fold that failed is the state it was given (the tick fails whole and keeps the input state, so none of the three is observed). `tick.state` is the state of the fold with step 4a applied (`tick.expire`): a record is removed when `closed_retention_min` is `0` or `now' - closed_at >= closed_retention_min * 60_000` (state-model S17 states both conditions: with `0` the list is empty), the kept records keep their order and `next_serial` is unchanged, and the retained undo information of each removed record is released by removing its `serial` from `PersistenceSession.closed_undo` (`persistence/closed-documents.md` section 1 rule 3). The setters are those of `architecture/state-model.md` section 10.

```noema app.tick
def tick.now :: app_state -> timestamp -> timestamp.
tick.now(State, Now) :=
    case(last_tick(session(State)), [ Some(T) => ( ui.ts(Now) >= ui.ts(T) -> Now ; T ), None() => Now ]).

def tick.is_due :: app_state -> timestamp -> timer_key -> bool.
tick.is_due(State, Now, K) :=
    case(map.find(timers(session(State)), K),
         [ None() => false
         , Some(T) => ui.ts(T) =< ui.ts(tick.now(State, Now)) ]).

def tick.due_keys :: app_state -> timestamp -> array(timer_key).
tick.due_keys(State, Now) :=
    array.filter(tick.is_due(State, Now), map.keys(timers(session(State)))).

def tick.remove_key :: map(timer_key, timestamp) -> timer_key -> map(timer_key, timestamp).
tick.remove_key(Timers, K) := map.remove(Timers, K).

def tick.timers_state :: app_state -> timestamp -> app_state.
tick.timers_state(State, Now) :=
    S is session(State),
    Timers is array.fold(tick.remove_key, timers(S), tick.due_keys(State, Now)),
    app_state.with_session(State, session_state.with_last_tick(session_state.with_timers(S, Timers), Some(tick.now(State, Now)))).

def tick.no_effects :: array(effect).
tick.no_effects := array.empty().

def tick.subscriber :: int -> app_state -> timestamp -> command_id -> result(pair(app_state, array(effect)), str).
tick.subscriber(I, State, NowC, Requester) :=
    (   I == 0 -> anim_on_tick(State, NowC, Requester)
    ;   I == 1 -> sim_on_tick(State, NowC, Requester)
    ;   I == 2 -> ui.nudge_burst_on_tick(State, NowC, Requester)
    ;   ui.pending_eval_on_tick(State, NowC, Requester) ).

def tick.fold_step :: timestamp -> command_id -> result(pair(app_state, array(effect)), str) -> int -> result(pair(app_state, array(effect)), str).
tick.fold_step(NowC, Requester, Acc, I) :=
    case(Acc, [ Err(E) => Err(E)
              , Ok(P) => case(tick.subscriber(I, fst(P), NowC, Requester),
                              [ Err(E) => Err(E)
                              , Ok(Q) => Ok(( fst(Q), array.concat(snd(P), snd(Q)) )) ]) ]).

def tick.subscriber_run :: app_state -> timestamp -> command_id -> result(pair(app_state, array(effect)), str).
tick.subscriber_run(State, Now, Requester) :=
    array.fold(tick.fold_step(tick.now(State, Now), Requester), Ok(( tick.timers_state(State, Now), tick.no_effects )), array.range(0, 4)).

def tick.subscriber_failed :: app_state -> timestamp -> command_id -> bool.
tick.subscriber_failed(State, Now, Requester) :=
    case(tick.subscriber_run(State, Now, Requester), [ Err(_) => true, Ok(_) => false ]).

def tick.subscriber_error :: app_state -> timestamp -> command_id -> str.
tick.subscriber_error(State, Now, Requester) :=
    case(tick.subscriber_run(State, Now, Requester), [ Err(E) => E, Ok(_) => "" ]).

def tick.subscriber_effects :: app_state -> timestamp -> command_id -> array(effect).
tick.subscriber_effects(State, Now, Requester) :=
    case(tick.subscriber_run(State, Now, Requester), [ Ok(P) => snd(P), Err(_) => tick.no_effects ]).

def tick.state :: app_state -> timestamp -> command_id -> app_state.
tick.state(State, Now, Requester) :=
    case(tick.subscriber_run(State, Now, Requester), [ Ok(P) => tick.expire(fst(P), tick.now(State, Now)), Err(_) => State ]).

def tick.record_expired :: u32 -> timestamp -> closed_document_record -> bool.
tick.record_expired(Retention, NowC, R) :=
    ( Retention == 0 or ui.ts(NowC) - ui.ts(closed_at(R)) >= Retention * 60000 ).

def tick.record_kept :: u32 -> timestamp -> closed_document_record -> bool.
tick.record_kept(Retention, NowC, R) := \+ tick.record_expired(Retention, NowC, R).

def tick.release_cursor :: map(u64, undo_cursor) -> closed_document_record -> map(u64, undo_cursor).
tick.release_cursor(Cursors, R) := map.remove(Cursors, serial(R)).

def tick.expire :: app_state -> timestamp -> app_state.
tick.expire(State, NowC) :=
    S is session(State),
    Retention is closed_retention_min(S),
    Records is records(closed_documents(S)),
    Expired is array.filter(tick.record_expired(Retention, NowC), Records),
    Kept is array.filter(tick.record_kept(Retention, NowC), Records),
    Cursors is array.fold(tick.release_cursor, closed_undo(persistence(S)), Expired),
    S2 is session_state.with_closed_documents(S, ClosedDocuments(Kept, next_serial(closed_documents(S)))),
    app_state.with_session(State, session_state.with_persistence(S2, persistence_session.with_closed_undo(persistence(S2), Cursors))).
```

Algorithm (E3 for the transition form):
1. Let `prev = last_tick`. `now' = max(now, prev)` when `prev` is `Some`, otherwise `now`. Set `last_tick := now'`. A clock that moves backwards is clamped, not an error.
2. Let `due = [key for (key, t) in timers if t <= now']` in key order (`OrdMap` iteration order).
3. For each `key` in `due`: remove it from `timers` and append `Effect::Emit(DomainEvent::TimerFired { key })`.
4. For each `TickSubscriber` of `TICK_SUBSCRIBERS` in name order (ADR-0116), call `on_tick(state, now')` with the state returned by the previous subscriber, take the new state it returns and append its effects in that order; an `Err` from `on_tick` fails the transition (state-model §2.4) (the registry and its dispatch by name are fixed by ADR-0116 and ADR-0149). The registered subscribers are `anim`, `sim`, `ui.nudge_burst` and `ui.pending_eval` (state-model §2.4). Owners' playback advances here. The live physics sandbox converts `now'` into an owed step count, `steps_owed = f(now', prev, step_rate)` with `f` defined by PHY, and steps its simulation by that count, as core logic (rulings-r1 R2.5, ADR-0122). Only the count is stored in a recording.
4a. Expire closed documents (REQ-ASE-801, state-model S17): let `limit = session.closed_retention_min * 60_000` (milliseconds). Remove from `session.closed_documents.records` every record with `now' - closed_at >= limit` (all records when `closed_retention_min` is 0), and release the retained undo information of each removed record through PER's `UndoStack` release of that document. The step reads only `now'` and state, never `issued_at` or a wall clock, and it emits no effect.
5. The wake time is recomputed by finalisation (transition.md §2.3 step 1), which emits `Effect::Timer(TimerRequest::WakeAt(e))` or `Cancel` when it changed (runtime.md §5).

### cmd:app.timer_set — Schedule a keyed timer

- **Satisfies:** REQ-ARCH-033
- **Gating:** REQ-ARCH-033, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** none
- **Limits:** limit.arch_timers_max
- **Payload:** `{ key: TimerKey, due: Timestamp }`.
- **Result:** `()`. Replaces an existing timer with the same key.
- **Errors:** `err:app.timer_key_invalid` (details: `key`), `err:app.timer_limit` (details: `limit` = 256, `actual`).
- **Undo:** None.
- **Surfaces:** UI: none (owners of playback and autosave issue it); MCP: `app_timer_set`; CLI: none.

A `due` in the past is accepted; the timer fires on the next `Tick`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ timer.key_valid(Key)` | `err:app.timer_key_invalid` | `REQ-ARCH-033` |
| 2 | `\+ map.has(timers(session(State)), Key) and map.size(timers(session(State))) >= limit.arch_timers_max` | `err:app.timer_limit` | `REQ-ARCH-033` |
| 3 | `true` | `ok(timer.set_state(State, Key, Due), unit(), [])` | `REQ-ARCH-033`, `AC-ARCH-033.1` |

`timer.key_valid(Key)` holds when the text of `Key` matches the pattern of `type:TimerKey`, `[a-z0-9][a-z0-9._-]{0,63}`. `timer.set_state(State, Key, Due)` is `State` with `Key` mapped to `Due` in `timers`, replacing an earlier due time of that key; a `Due` in the past is accepted and fires on the next tick. The limit counts the keys of `timers`, which state-model S5 bounds by the same value; a replacement adds no key, so it is never refused: the code is returned only for a new key while `timers` already holds `limit.arch_timers_max` keys.

### cmd:app.timer_clear — Cancel a keyed timer

- **Satisfies:** REQ-ARCH-033
- **Gating:** REQ-ARCH-033, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** none
- **Limits:** none
- **Payload:** `{ key: TimerKey }`.
- **Result:** `()`. Clearing a missing key is not an error.
- **Errors:** `err:app.timer_key_invalid`.
- **Undo:** None.
- **Surfaces:** UI: none (owners clear their own timers, and no panel edits them); MCP: `app_timer_clear`; CLI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ timer.key_valid(Key)` | `err:app.timer_key_invalid` | `REQ-ARCH-033` |
| 2 | `true` | `ok(timer.clear_state(State, Key), unit(), [])` | `REQ-ARCH-033` |

`timer.key_valid(Key)` holds when the text of `Key` matches `[a-z0-9][a-z0-9._-]{0,63}`, the pattern of `type:TimerKey`. `timer.clear_state(State, Key)` is `State` with `Key` removed from `timers`; a missing key leaves `timers` unchanged and is not an error.

## 6. The txn namespace

### cmd:txn.apply — Apply commands atomically in order

- **Satisfies:** REQ-ARCH-031, REQ-ARCH-032
- **Gating:** REQ-ARCH-031, REQ-ARCH-032, REQ-ARCH-040, REQ-ARCH-043, REQ-ARCH-047, REQ-SEC-002
- **Effects:** eff:Effect
- **Limits:** limit.arch_txn_commands_max
- **Generator:** gen.TxnApply
- **Payload:** `{ commands: Vec<Command> }`, length 0 to 4096 inclusive, total canonical encoding at most 4 MiB.
- **Result:** `()`. The effects of the sub-commands are concatenated in order (transition.md §2).
- **Errors:** `err:txn.too_many_commands` (details: `limit` = 4096, `actual`), `err:txn.nested_transaction` (path: `[Index(i)]` of the nested `txn.apply`), `err:txn.command_not_allowed` (path: `[Index(i)]` of a `sim.step`, ADR-1170), and every error of a sub-command, returned unchanged with path prefixed by `Index(i)` for its index `i` in `commands` (row 3, `pass`).
- **Undo:** One undo step covers the whole transaction, because PER records one revision per successfully applied top-level command (PER rule history-grouping).
- **Surfaces:** UI: none (used by batch operations and by panels that need several commands as one step); MCP: `txn_apply` and the generic batch tool named in ADR-0010; CLI: `eidovra batch <file>`.

Nested transactions are forbidden (ADR-0101). A transaction may not contain `txn.apply` at any depth. A transaction may not contain `sim.step` either (ADR-1170): the id of a `Step` job is derived from the position of its `Job` effect in the list of the top-level command (`effects-jobs.md` section 3.1), which the command's own table cannot know inside a transaction, so `sim.step` is issued on its own.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_txn_commands_max` | `4096` | commands | `REQ-ARCH-032` |

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(Commands) > limit.arch_txn_commands_max` | `err:txn.too_many_commands` | `REQ-ARCH-032`, `AC-ARCH-032.2` |
| 2 | `txn.has_nested(Commands)` | `err:txn.nested_transaction` | `REQ-ARCH-032`, `AC-ARCH-032.1` |
| 3 | `txn.has_sim_step(Commands)` | `err:txn.command_not_allowed` | `REQ-ARCH-032`, `AC-ARCH-032.3` |
| 4 | `txn.failed(State, Commands)` | `pass(txn.first_error(State, Commands))` | `REQ-ARCH-031`, `REQ-ARCH-043`, `AC-ARCH-031.1` |
| 5 | `\+ txn.changes_project(State, Commands)` | `ok(txn.final_state(State, Commands), unit(), [each(txn.effects(State, Commands), E, Effect(E))])` | `REQ-ARCH-031`, `REQ-ARCH-043` |
| 6 | `true` | `ok(txn.final_state(State, Commands), unit(), [each(txn.effects(State, Commands), E, Effect(E))])` | `REQ-ARCH-031`, `REQ-ARCH-043` |

Helper atoms of the table, each a pure function of its arguments (transition.md §4.1 states the same behaviour in prose). Rows 1 to 3 are the rejections that run before any sub-command is dispatched (transition.md §4.2), the length first and then one pass over the elements for the first `Command::Transaction` (row 2) and one for the first `Command::Sim(SimCommand::Step(..))` (row 3), whose index `i` is the path `[Index(i)]`; none reads `State`. `txn.has_sim_step` is defined by the block `txn.sim_step` below. `txn.run(State, Commands)` applies the sub-commands in index order, each through `dispatch` with its own handler's rules and the outer command's context, on the working state that the previous sub-command returned, and stops at the first error; sub-commands are not individually envelope-checked and do not advance `last_command_per_actor` or `epoch`. `txn.failed(State, Commands)` holds when that run stopped at an error, and `txn.first_error(State, Commands)` is that error with its path prefixed by `Index(i)` for the index `i` of the failing sub-command, its other fields unchanged (rule E4); the input state is kept and no effect is produced (REQ-ARCH-031: all or nothing). `txn.final_state(State, Commands)` is the working state after the last sub-command, and `txn.effects(State, Commands)` is the concatenation of the effect lists of the sub-commands in index order. The transaction is one top-level command, so the transition appends one history entry per document in its `changes`, not one per sub-command (transition.md section 2.2, ADR-1171 decision D1). `txn.changes_project(State, Commands)` holds when the project value of `txn.final_state` differs from that of `State` (the empty transaction and a transaction of commands that change no project do not), and `txn.project(State, Commands)` is the project whose value changed. Row 5 appends no history effect: the transition appends the transaction's history entries after the last sub-command, from its `changes` (PER rule history-grouping; ADR-1171 decisions D1 and D4). The finalisation effects and the one `CommandApplied` event are added once, after the last sub-command (transition.md §2.3, §4.1). `Effect(E)` is the effect `E` exactly as the sub-command returned it (the head `eff:Effect` of `contracts.md` section 5).

The generator of AC-ARCH-031.1 and AC-ARCH-043.1 draws the length, the index of the one failing sub-command and, for each index, the sub-seed from which the test's command generator draws that sub-command (an applying command at every index but the failing one).

```noema txn.sim_step
def txn.is_sim_step :: command -> bool.
txn.is_sim_step(C) := ( C == Sim(S) and S == Step(_) ).

def txn.has_sim_step :: array(command) -> bool.
txn.has_sim_step(Commands) := array.any(Commands, txn.is_sim_step).
```

```noema gen.TxnApply
def gen.TxnApply :: u64 -> u64 -> txn_case.
gen.TxnApply(Seed, Case) :=
    N is rand.range(seed.derive(Seed, "length"), Case, 1, 50),
    TxnCase(N,
            rand.range(seed.derive(Seed, "failing_index"), Case, 0, N - 1),
            array.tabulate(N, I, seed.derive(seed.derive(Seed, "command", I), "case", Case))).
```

## 7. Requirements

The requirements REQ-ARCH-020 to REQ-ARCH-036 and their acceptance criteria are in [commands-requirements.md](commands-requirements.md).

## 8. Invariants

### INV-ARCH-006 — Command identifier and variant agree
- **Statement:** For every `Command` value, `name(c)` (derived by the macro) is a `cmd:` identifier of the registry, and `Command::from_name(name(c))` gives a value equal to `c` for every payload.
- **Verification:** round-trip (TEST-ARCH-021)

```test
kind := round_trip.
given := [every_command_value()].
forward := command.name(every_command_value()).
backward := command.from_name(command.name(every_command_value())).
expect := [registry.is_cmd_id(command.name(every_command_value())), command.from_name(command.name(every_command_value())) == every_command_value()].
```

## 9. Platform, security and testing

- Platform: JSON is the same on all platforms (no platform-dependent field).
- Security: payload size limits: envelope JSON at most 4 MiB; a single string field at most 1 MiB; a list at most 65 536 elements. Violations are `err:app.invalid_payload` with details `limit`.
- Command size (rulings-r1 R2.11, DEF-PER-R1-044): one command envelope, and so the canonical encoding of one command, is at most 4 MiB. A stored revision record that holds several commands is at most 16 MiB (PER `REVISION_COMMAND_MAX_BYTES` bounds the record, not one command). A command larger than 4 MiB is refused by the envelope limit before it can reach a revision.
- Testing: TEST-ARCH-020 to TEST-ARCH-022, TEST-ARCH-030 to TEST-ARCH-033 in [tests.md](tests.md).

## 10. Interaction behaviour

The UI and MCP never build `Command` values by hand from strings. They use the generated constructors of the payload enums. The host applies a command in the order submitted (runtime.md §2).

## 11. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-020 to REQ-ARCH-036 in §7.
