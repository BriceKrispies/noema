# State model

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §3, rulings-r1 R4.1, R4.2,
R4.4, R10.1. Decisions: [ADR-0114](../decisions/ADR-0114.md) (branch heads and `OpenDocument`, superseded in part by ADR-0090),
[ADR-0116](../decisions/ADR-0116.md) (wake sources), [ADR-0121](../decisions/ADR-0121.md) (wake requests are
derived from state), [ADR-0124](../decisions/ADR-0124.md) (session fields, document view, branch binding),
[ADR-0148](../decisions/ADR-0148.md) (selection per actor and document, the `animation` and `sim` session fields),
[ADR-0149](../decisions/ADR-0149.md) (owner-named wake contributions and tick dispatch),
[ADR-0090](../decisions/ADR-0090.md) (open-project set, heads, undo cursor home; it supersedes the head and `undo` items of ADR-0114),
[ADR-0094](../decisions/ADR-0094.md) (start-up input, actor eviction, job running time).

Every piece of application state is one immutable value, `AppState`. The core never mutates it in
place: `transition` returns a new value and the caller keeps the old one until it is replaced.
Persistent immutable collections (`imbl::OrdMap`, `imbl::OrdSet`, `imbl::Vector`, ADR-0009) make
the new value share every unchanged node with the old one.

Under ADR-0015 this file describes the shape of the Noema definitions that are emitted as Rust. The
field list and its rules are the contract the emitted code must satisfy; the Rust block is its printed
form.

## 1. Layers

### type:AppState

- **Owner:** ARCH

```rust
pub struct AppState {
    pub project: ProjectState,   // eidovra-data; lifecycle and revisions by eidovra-store (PER)
    pub session: SessionState,   // this document, section 2
    pub ui: UiState,             // eidovra-ui-model (UI); UI types only
    pub derived: DerivedStore,   // this document, section 3
}
```

| Layer | Holds | Persisted | Undoable | Owner of the type |
|---|---|---|---|---|
| `project` | Projects, documents, shared libraries, export profiles, id counters, branch definitions (`BranchTable`, definitions only; no head) | Yes, object store | Yes, by revision | DATA (`ProjectState`), PER (`BranchTable`, revisions) |
| `session` | Open projects, open documents, branch bindings, selection per actor and document, tool and colour state, view state, playback, the live simulation per actor, pose edit, jobs, in-flight effects, timers, agent sessions, permissions, the persistence session with the branch heads (`PersistenceSession.heads`, read by `head_of`) | Tool settings and recent files as preferences only | No (the undo cursors are PER's `PersistenceSession.undo`, section 2) | ARCH (layout); each field's type by its owner |
| `ui` | Workspace layouts, dock trees, panel state, viewport cameras, theme | Layouts and preferences only | No | UI |
| `derived` | Content-addressed cache of derived outputs; the canvas composite of each open document's active sprite (section 3.1) | Optional cache files; never source; the composites never | Never | ARCH |

The four fields are the only fields of `AppState`. Adding a field requires an ADR because every
persisted and replayed value depends on this shape.

## 2. SessionState

### type:SessionState

- **Owner:** ARCH

```rust
pub struct SessionState {
    pub open_projects: OrdSet<Id<Project>>,                    // the one source of "this project is open" (ADR-0090); written by PER's project commands; Project is DATA's
    pub documents: OrdMap<Id<Document>, OpenDocument>,
    pub active_document: Option<Id<Document>>,
    pub branch_bindings: OrdMap<BranchBindingKey, BranchId>,   // PER type; section 2.2 (R4.2)
    pub selection: OrdMap<SelectionKey, SelectionSet>,         // UI type (selection-commands.md §1); per (actor, document) (R10.1, ADR-0148)
    pub active: OrdMap<Id<Document>, ActiveSelection>,         // ARCH (section 2.3, ADR-1163); active sprite, layer and frame per open document; closed with its document (S10, S23)
    pub tool: ToolState,                                       // ASE (colour.md section 3, ADR-1161); active tool, previous tool of a temporary switch, session symmetry
    pub tool_settings: OrdMap<ToolId, ToolSettings>,           // ASE; one entry per ToolId
    pub colour: ColorState,                                    // ASE; foreground and background as PixelValue (RAS)
    pub animation: OrdMap<Id<Document>, AnimPlayback>,         // ANI; playback per open document (contracts §3 amendment, ADR-0148)
    pub anim_authoring: OrdMap<Id<Document>, AuthoringSession>, // ANI; auto-key, key defaults, snapping (animation/easing-tweening.md §8); not undoable, not persisted
    pub anim_audio: OrdMap<Id<Document>, AudioSession>,         // ANI; audio sync, scrub, master gain, mute (animation/markers-audio.md §6)
    pub anim_paint_advance: OrdMap<Id<Document>, PaintAdvance>, // ANI; the paint-advance settings of a document (animation/paint-timelapse.md §2)
    pub active_timelapse: OrdMap<Id<Document>, Id<Timelapse>>,  // ANI; the recording timelapse of a document, at most one; absence means none
    pub outfit_preview: OrdMap<Id<Document>, OutfitPreview>,    // RIG; the previewed skin set per asset (rigging/outfits.md); never in a bake or export
    pub skin_locks: OrdMap<Id<Document>, SkinLocks>,            // RIG; locked bones of weight painting (rigging/skinning.md); session only
    pub sim: OrdMap<ActorId, SimSession>,                      // PHY (physics/commands.md §1.3); the live sandbox of each actor; absence means Stopped (ADR-0148)
    pub closed_documents: ClosedDocuments,                     // ASE (parity-gaps/session-help.md section 2.1); newest first, at most 16 records (REQ-ASE-801)
    pub closed_retention_min: u32,                             // ASE preference files.closed_retention_min, 0..=1440, default 15; the limit of the tick expiry (S17)
    pub tiled_mode: OrdMap<TiledKey, TiledMode>,               // ASE tool settings family (parity-gaps/view.md section 3.1, REQ-ASE-809); absence means Off
    pub pose_edit: Option<PoseEdit>,                           // RIG
    pub jobs: OrdMap<JobId, JobRecord>,
    pub effects_in_flight: OrdMap<EffectId, InFlightEffect>,
    pub cancelled_effects: Vector<EffectId>,                   // FIFO, at most CANCELLED_EFFECTS_MAX = 1024
    pub last_command_per_actor: OrdMap<ActorId, CommandId>,    // at most ACTORS_MAX = 1024 keys
    pub agent_sessions: OrdMap<ActorId, AgentSession>,         // MCP type in eidovra-agent; at most AGENT_SESSIONS_MAX = 64
    pub permissions: PermissionState,                          // SEC; grants, not persisted
    pub persistence: PersistenceSession,                       // PER; per-project persistence state
    pub recovery: RecoveryList,                                // PER (persistence/autosave-recovery.md §4.1); stores a crash left, filled by cmd:autosave.probe; locations only, excluded from the state hash (S19)
    pub timers: OrdMap<TimerKey, Timestamp>,                   // due time per key
    pub armed_wake: Option<Timestamp>,                         // last WakeAt requested from the host (S7)
    pub last_tick: Option<Timestamp>,
    pub gpu_timings: Option<PassTimings>,                      // REN; timings of the last Presented frame; excluded from the state hash (ADR-0140)
    pub quit_requested: bool,
    pub diag: DiagRing,                                        // diagnostics.md
    pub startup: RuntimeStartup,                               // runtime.md section 1.3; set once by AppState::initial; excluded from the state hash (S22, ADR-0094)
    pub epoch: u64,                                            // incremented per successful top-level command
}
```

The six session fields of ANI and RIG after `animation` (`anim_authoring`, `anim_audio`, `anim_paint_advance`, `active_timelapse`, `outfit_preview`, `skin_locks`; WG-6849 animation request C-3, applied 2026-12-12) are session state of the open document, closed with it (rule S23), never persisted and not undoable; their commands record no history entry and their values are in no `RenderRequest`, bake hash or derived-store key.

`tool` replaces the former `active_tool: ToolId`, whose value is `tool.active` (ADR-1161), so the active tool has one holder. `cmd:tool.select` and `cmd:tool.restore` write `tool.active` and `tool.previous`, `cmd:tool.set_symmetry` writes `tool.symmetry`, and `qry:tool.state` reads the three (`editor/pixel-editor/colour.md` section 6; ADR-0472).

`active` is the one holder of the active sprite, layer and frame of each open document (ADR-1163, item 3): `active[D]` is the `ActiveSelection` of `D` (section 2.3), its key is a key of `documents` (rule S23), it is written by the commands of `persistence/commands-project-document.md` (`cmd:document.open`, `cmd:document.close`), `persistence/commands-document-activate-revert.md` (`cmd:document.activate`), `frontend/interactions/selection-commands.md` (`cmd:selection.set`, `cmd:selection.set_primary`) and `editor/pixel-editor/timeline/playback.md` (`cmd:frame.seek`), and it is read by `view.active_sprite` (`frontend/application-shell/view-models.md`). It is session state: never persisted and not undoable.

`TiledKey` is the pair `(Id<Document>, Id<Sprite>)`, a private ARCH key shape like `SelectionKey`; its value type `TiledMode`
and the types `ClosedDocuments` and `ClosedDocumentRecord` are ASE's.

`SelectionKey` is the pair `(ActorId, Id<Document>)`, as `BranchBindingKey` is (section 2.2). It is a private
ARCH key shape and not a separate identifier; the value type `SelectionSet` is UI's.

`SessionState` holds no store handle. A store binding is boundary data and lives in `eidovra-runtime`
(ADR-0114, CI-PER-02). `SessionState` is the only place where the session fields of rulings R4.1 are
stored; no other struct may carry session data.

### type:BranchBindingKey

- **Owner:** ARCH

`BranchBindingKey` is `(ActorId, Id<Document>)` (section 2.2): the key of `SessionState.branch_bindings`. It is a private ARCH key
shape and not a separate identifier.

```rust
pub struct BranchBindingKey(pub ActorId, pub Id<Document>);   // (actor, document)
```

### type:SelectionKey

- **Owner:** ARCH

`SelectionKey` is `(ActorId, Id<Document>)`, the key of `SessionState.selection` (ADR-0148); the value type `SelectionSet` is UI's.

```rust
pub struct SelectionKey(pub ActorId, pub Id<Document>);   // (actor, document)
```

### type:TiledKey

- **Owner:** ARCH

`TiledKey` is `(Id<Document>, Id<Sprite>)`, the key of `SessionState.tiled_mode`; its value type `TiledMode` is ASE's.

```rust
pub struct TiledKey(pub Id<Document>, pub Id<Sprite>);   // (document, sprite)
```

### type:OpenDocument

- **Owner:** ARCH

Field types follow PER: `BranchId`, `RevisionId` and `RevisionRef` are PER types. `OpenDocument` holds no undo cursor: the only cursor of a document is `PersistenceSession.undo[document]` (PER, `persistence/revisions-branches.md` section 12; ADR-0090 item 4).

```rust
pub struct OpenDocument {
    pub id: Id<Document>,
    pub branch: BranchId,                              // PER: the branch the document was opened on; the default binding and the branch `is_dirty` compares
    pub saved_at: Option<RevisionId>,                  // PER: head revision at last save
    pub view: DocumentView,                            // view state of this document, section 2.3
}

impl OpenDocument {
    /// dirty = the id of the head revision of `branch` differs from `saved_at`. The caller obtains `head` with
    /// `head_of(&state.session.persistence, self.branch)` (PER, ADR-0090 item 3); this function performs no lookup.
    pub fn is_dirty(&self, head: Option<RevisionRef>) -> bool { head.map(|r| r.id) != self.saved_at }
}
```

### type:DocumentView

- **Owner:** ARCH

View state that ASE and UI read for an open document. It is session state: it is not undoable, not part of
any revision and not persisted in the document (DEF-ARCH-R1-400, ADR-0124).

```rust
pub struct DocumentView {
    pub onion: OnionSettings,                          // ASE (timeline/onion-skin.md §2)
    pub sprite_playback: SpritePlayback,               // ASE (timeline/playback.md §2); the one stored sprite playback record (ADR-0140)
    pub preview: PreviewState,                         // ASE (timeline/playback.md §4); its playback is read from sprite_playback, never copied
    pub tile_edit: TileEditMode,                       // ASE (tilemaps/tilesets.md)
    pub tileset_edit: TilesetEditMode,                 // ASE (tilemaps/tilesets.md)
}
```

Two playback records exist, and each has one store (ADR-0140). `DocumentView.sprite_playback` is the sprite
timeline's record (ASE, `timeline/playback.md` §2), written by `cmd:frame.play`, `cmd:frame.stop` and
`cmd:frame.seek`. `SessionState.animation[document]` holds ANI's `AnimPlayback` for animation documents (ANI keeper
of `type:PlaybackState`, rulings-r1 R8 keeper table). `PreviewState` holds no playback copy; the preview reads
`sprite_playback`.

The field defaults of `DocumentView`, each taken from the text of its owner (WG-6781). `OnionSettings` defaults are the `Defaults` line of `editor/pixel-editor/timeline/onion-skin.md` section 1.1. `SpritePlayback` takes the default of `editor/pixel-editor/timeline/playback.md` section 2 (`sprite`, then `scope` Whole, `once` false, `state` Paused, `origin` 0, `paused_offset_ms` 0); its `sprite` is `None()`, because a new document has no sprite and the field is set only by the first `cmd:frame.play` (ADR-1172 item 4). `PreviewState` has the one field `show_onion`, false in every preview. `TilesetEditMode` defaults to `Auto` (`tilesets.md` section 4.2). `TileEditMode` states no default; the reading taken is `DrawPixels`, the first variant (ledger WG-6781-g).

```noema document_view.defaults
def onion_settings.default :: onion_settings.
onion_settings.default :=
    OnionSettings(false, 1, 0, 128, Normal(), Some(Rgba8(255, 0, 0, 255)), Some(Rgba8(0, 0, 255, 255)), WholeSprite()).

def sprite_playback.initial :: sprite_playback.
sprite_playback.initial := SpritePlayback(None(), Whole(), false, Paused(), Timestamp(0), 0).

def document_view.initial :: document_view.
document_view.initial := DocumentView(onion_settings.default(), sprite_playback.initial(), preview_state.default(), tile_edit_mode.default(), tileset_edit_mode.default()).

def preview_state.default :: preview_state.
preview_state.default := PreviewState(false).

def tile_edit_mode.default :: tile_edit_mode.
tile_edit_mode.default := DrawPixels().

def tileset_edit_mode.default :: tileset_edit_mode.
tileset_edit_mode.default := Auto().
```

### 2.1 Session rules

| Rule | Statement |
|---|---|
| S1 | `active_document`, when `Some`, is a key of `documents`. |
| S2 | `cancelled_effects` never holds more than 1024 entries; when a 1025th is appended the oldest is removed. |
| S3 | `effects_in_flight` holds exactly the effects whose result has not been applied and whose kind expects a result (effects-jobs §2.1). A cancelled job's effect is removed from it by `cmd:job.cancel` (effects-jobs §4.2). |
| S4 | `jobs` keys are the `JobId`s of every `Effect::Job` in a successful transition (finalisation step 2a of transition.md §2.3 inserts each record as `Queued`). A `JobRecord` stays until it is evicted under REQ-ARCH-012 (`JOB_RECORDS_MAX = 4096`, oldest finished record first), so `qry:job.get` answers for finished jobs until then. |
| S5 | `timers` contains at most `TIMERS_MAX = 256` keys. |
| S6 | `diag.records.len() <= diag.capacity` after every transition. |
| S7 | `armed_wake` equals the minimum of the `timers` values and of every `WakeSource.next_wake(state)` (ADR-0116, ADR-0121), or `None` when both are empty, after the transition completes. |
| S8 | `last_command_per_actor[a]` equals the `CommandId` of the last successfully applied top-level command issued by actor `a`. The actor `system` (ADR-0118) is recorded like any other actor. The only removal is `evict_actor` (section 2.5). |
| S9 | `effects_in_flight.len() <= EFFECTS_IN_FLIGHT_MAX = 4096`, and `documents.len() <= DOCUMENTS_PER_SESSION_MAX = 256`. |
| S10 | Every key of `branch_bindings` and of `selection` has a first component that is in `last_command_per_actor` or is `system`, and a second component that is a key of `documents`. Closing a document removes its bindings and its selections (of every actor), its `animation` entry, its `tiled_mode` entries, its `active` entry and its `documents` entry in the same transition. |
| S11 | The keys of `animation` are keys of `documents`. |
| S12 | A `WakeSource` contributes a wake only while its own state says so. No owner removes a wake by an effect; it changes the state it reads (ADR-0121, ADR-0149). |
| S13 | `DocumentView` changes only through the view commands of REQ-ARCH-015. A command of any other namespace leaves every `DocumentView` value unchanged. |
| S14 | `gpu_timings` is written only by the result of the presentation effect (ADR-0140), and is excluded from the conformance state hash. |
| S15 | Every key of `sim` is in `last_command_per_actor` or is `system`. A `SimSession` exists only between `cmd:sim.init` and `cmd:sim.stop` of its actor, and a session whose `SimRunMode` is `Paused` contributes no wake (section 2.4). |
| S16 | `closed_documents.records` holds at most 16 records, newest first, and `serial` strictly decreases along the list. It is part of the conformance state hash. |
| S17 | After `cmd:app.tick` with clamped time `now'`, no record of `closed_documents` has `now' - closed_at >= closed_retention_min * 60_000` (milliseconds), and with `closed_retention_min = 0` the list is empty. The release of an expired record's undo information is the step of commands.md section 5 step 4a (REQ-ASE-801). |
| S18 | Every first component of a `tiled_mode` key is a key of `documents`. `tiled_mode` is part of the conformance state hash and is read by no export, render or derived-cache input: it never enters a `DerivationKey`, an `ExportProfile` evaluation or a golden image (REQ-ASE-809). |
| S19 | `recovery` holds locations, names, timestamps and counts of stores that are not open, so no `PersistenceSession` exists for them. Only `cmd:autosave.probe`, `cmd:autosave.recover`, `cmd:project.save`, `cmd:project.discard_recovery` and `cmd:project.close` with `confirmed` change it. It is excluded from the conformance state hash. It has at most `RECOVERY_PROBE_MAX` (64) entries. |
| S20 | Every member of `open_projects` is a key of `ProjectState.projects` (INV-DATA-030). A member is inserted by the transition that completes `cmd:project.new` or `cmd:project.open` and removed by the transition that closes the project, which also removes the project's documents from `documents` (S1, S10). A project whose open pipeline is in progress is not a member. Commands of the namespaces `project` and `autosave` are the only writers. |
| S21 | `tool_settings` is written by the `tool.*` commands and by `cmd:brush.delete` only. `cmd:brush.delete` resets every `ToolSettings.brush` that names the deleted library brush in the same transition, and the reset is not part of the undo entry (contracts §6.4, ADR-0094). |
| S22 | `startup` is written only by `AppState::initial` and never by a command. It is excluded from the conformance state hash (ADR-0094). |
| S23 | Every key of `active` is a key of `documents` (ADR-1163). A key is inserted by `cmd:document.open` or `cmd:document.activate` (`active.ensure`, section 2.3) and removed by the transition that closes its document (S10) or the project that holds it (S20). |
| S24 | An open document is always stored in its branch's project: for every key `d` of `documents`, the branch `documents[d].branch` has a definition in `ProjectState.branches.defs`, the `project` of that definition is a member of `open_projects` (S20), and that project's `documents` holds `d`. Branch bindings (section 2.2) select the branch a command works on and do not move the document. `cmd:document.open` opens a document only on a branch of the project that holds it, and nothing re-homes a document or its branch to another project while it is open. |

The branch definition of an open document is `session.document_branch_def` (the `BranchDef` of `persistence/revisions-branches.md` section 4, whose `project` field names the project that stores the branch).

```noema session.document_branch_def
def session.document_branch_def :: app_state -> id(document) -> branch_def.
session.document_branch_def(State, D) := map.get(defs(branches(project(State))), branch(map.get(documents(session(State)), D))).
```

### 2.2 Branch binding

`BranchBindingKey` is `(ActorId, Id<Document>)`. The branch used by a command on document `d` from actor
`a` is `branch_bindings[(a, d)]` when present, and otherwise `documents[d].branch`. The envelope's actor
selects the branch, so agents work on several branches of one document at once without a
`branch.checkout` wrapper (rulings-r1 R4.2). `cmd:branch.checkout` (PER) sets the binding of its actor.

The lookup is the pure function

```rust
pub fn branch_for(session: &SessionState, actor: &ActorId, document: Id<Document>) -> Option<BranchId>
// Some(session.branch_bindings[(actor, document)]) when bound; otherwise the document's OpenDocument.branch when
// the document is open; otherwise None. It reads no other state and performs no lookup into the project.
```

The actor view of the bindings is the subset of `branch_bindings` whose first component is the envelope's actor
(ADR-0867). `DocumentHead` (transition.md §3) reads it with the envelope's actor, so a command from one actor never
reads a head that another actor bound.

`Precondition::DocumentHead` and `app.quit` use `head_of(&state.session.persistence, branch) -> Option<RevisionRef>` with
the branch so selected (`head_of`, `BranchId` and `RevisionRef` are PER's, ADR-0090). A comparison against a `RevisionId`
uses the `id` field of the `RevisionRef`. The check `is_dirty` of `app.quit` uses `OpenDocument::branch`, the branch the
document was opened on.

### 2.3 Selection and tool types

`SelectionSet` and `SelectionTarget` are owned by UI (`frontend/interactions/selection-commands.md` §1), which lists
every selectable kind, including `Frame`, `Cel`, `KeyLight` and `SceneObject` (rulings-r1 R4.4). ARCH only stores them.

**Where the selection set lives** (rulings-r1 R10.1, ADR-0148). The selection set is session state, held per
`(actor, document)` in `SessionState.selection`. An agent's selection therefore never disturbs the human's, and a
command or MCP tool that acts on "the selection" acts on the set of its envelope's actor:
`selection_of(session, actor, document) -> Option<&SelectionSet>` is the pure lookup, and it returns `None` for a pair
that has no entry. `UiState` holds only presentation of the selection (the primary item shown in inspectors, hover and the
marquee in progress, rulings-r1 R4.3 `selection_primary`). Panels read the set through `qry:selection.get` (UI). Closing a
document removes the selections of every actor for it (S10), so a closed document leaves no selection key behind (SR-2 of
UI's selection file).

**Lights.** A light is selected as a scene object (ADR-0138, rulings-r1 R9.1): point and spot lights are
`SelectionTarget::SceneObject` values, `SelectionScope::AllLights` selects the light scene objects of the active scene,
and the one light that is not a scene object, the art direction's key light, is `SelectionTarget::KeyLight`
(ADR-0417). `SelectionTarget` has no `Light(Id<Light>)` variant, because the type `Light` is withdrawn
(DEF-ARCH-R1-500).

**What ARCH requires of a variant.** Whatever variants UI defines, each must be a plain value with a total order
(`SelectionSet.items` is an ordered set and is canonically encoded in that order), carry only ids of its owner's types, and
be removable by the document-membership prune of UI's rule SR-2. Panels keep no local highlight set (rulings-r1 R11.2): every selectable kind is a variant of `SelectionTarget`, and a panel reads the session selection through `qry:selection.get`. ARCH places no other restriction, so frame and cel
variants are ordinary items of `SelectionSet.items` and are not UI-transient timeline state (CI-UI-05, ADR-0148). The
number of items in one set is bounded by `SELECTION_ITEMS_MAX` (section 5, REQ-ARCH-012).

`ToolId`, `ToolSettings`, `ColorState`, `OnionSettings`, `SpritePlayback`, `PreviewState`, `TileEditMode` and
`TilesetEditMode` are ASE types. The colour state is `ColorState` with `PixelValue` (RAS); ARCH defines no
second colour type (contracts §17 rule 2).

### type:ActiveSelection

- **Owner:** ARCH

The active sprite, active layer and current frame of one open document (ADR-1163, item 3). `SessionState.active` maps each open document to its `ActiveSelection`, so `active[D]` is the record of document `D`. Each id is an id of `D`: `sprite` names a key of `D.sprites`, `layer` a key of that sprite's `layers`, `frame` a key of that sprite's `frames`. The frame's index is its position in `Sprite.frame_order` (`editor/pixel-editor/structure/types.md` section 3). The types `Id<Sprite>`, `Id<Layer>` and `Id<Frame>` are ASE's.

```rust
pub struct ActiveSelection {
    pub sprite: Option<Id<Sprite>>,    // the active sprite of the document
    pub layer: Option<Id<Layer>>,      // the active layer
    pub frame: Option<Id<Frame>>,      // the current frame
}
```

**Initial value.** `active.initial_for(D)` is the value of a document `D` whose entry is absent: `sprite` is the first sprite of `D` in id order (`sprites` is an `OrdMap`), `layer` is the top layer of that sprite, the last entry of `Sprite.root_layers`, which is bottom first (`editor/pixel-editor/structure/layers.md` section 1), and `frame` is the first entry of `Sprite.frame_order`. Each field is `None` when its source is missing. `active.ensure(S, D)` is `S`'s `active` map with the entry of `D` set to `active.initial_for(D)` when `D` has no entry, and unchanged otherwise. The document value is the head of the checked-out branch (ADR-1163 item 3; WG-6751 follow-up Q5): `head_of(persistence, B)` (`architecture/commands.md` section 5) gives the revision, and `RevisionIndex.documents` holds the document value of that revision for each document (`persistence/revisions-branches.md` section 12). The view chain of `frontend/application-shell/view-models.md` (`view.branch_document`) is not used here, because the spec text of `cmd:document.open` names the head.

**Total readers (WG-6877).** The application is refused at build time for any failure that `init`, `step` or `view` can reach, so a reader of the state has a value for every key, present or not. The rule is one for the whole specification: a lookup that can miss returns `option` (`map.find`, the derived `lookup`), and a reader that returns the entity itself reads an absent one as its *vacant* value, the entity with its id and every collection empty (`document.vacant`, `sprite.vacant`, `layer.vacant`, `scene.vacant`; a vacant document has no sprites, a vacant sprite has no layers and no cels). No command that succeeds reads a vacant value: every table that reads an entity refuses its absence first (`err:document.not_found`, `err:sprite.not_found`, `err:layer.not_found`, the rows `\+ document.exists(State, Document)` and the like, `frontend/interactions/selection-commands.md` section 1 rule 1 for example), and a command's `out` is applied only when no such row fired. A writer of an absent entity changes nothing (`app_state.with_document` of a document that is not open returns the state it was given). An entry that is absent from `active` reads as `active.initial_of` of the head document (`active.entry_of`), the value `active.ensure` would store.

```noema active.initial
def active.first_sprite :: document -> option(sprite).
active.first_sprite(D) := ( map.size(sprites(D)) > 0 -> Some(array.at(map.values(sprites(D)), 0)) ; None() ).

def active.top_layer :: sprite -> option(id(layer)).
active.top_layer(Sp) :=
    ( array.len(root_layers(Sp)) > 0 -> Some(array.at(root_layers(Sp), array.len(root_layers(Sp)) - 1)) ; None() ).

def active.first_frame :: sprite -> option(id(frame)).
active.first_frame(Sp) := ( array.len(frame_order(Sp)) > 0 -> Some(array.at(frame_order(Sp), 0)) ; None() ).

def active.initial_for :: document -> active_selection.
active.initial_for(D) :=
    case(active.first_sprite(D),
         [ None() => ActiveSelection(None(), None(), None())
         , Some(Sp) => ActiveSelection(Some(id(Sp)), active.top_layer(Sp), active.first_frame(Sp)) ]).

def active.initial_of :: option(document) -> active_selection.
active.initial_of(Doc) :=
    case(Doc, [ None() => ActiveSelection(None(), None(), None()), Some(X) => active.initial_for(X) ]).

def active.head_document :: persistence_session -> id(branch) -> id(document) -> option(document).
active.head_document(P, B, D) :=
    case(map.find(heads(P), B),
         [ None() => None()
         , Some(R) => map.find(documents(revisions(P)), (id(R), D)) ]).

def active.head_of_entry :: app_state -> id(document) -> option(document).
active.head_of_entry(State, D) :=
    case(open_document.lookup(State, D),
         [ None() => None()
         , Some(Od) => active.head_document(persistence(session(State)), branch(Od), D) ]).

def document_project :: app_state -> id(document) -> option(id(project)).
document_project(State, D) :=
    case(open_document.lookup(State, D),
         [ None() => None()
         , Some(Od) => case(map.find(defs(branches(project(State))), branch(Od)),
                            [ None() => None()
                            , Some(Bd) => Some(project(Bd)) ]) ]).

def document_of :: app_state -> id(document) -> document.
document_of(State, D) :=
    case(document.lookup(State, D), [ Some(X) => X, None() => document.vacant(D) ]).

def document.vacant :: id(document) -> document.
document.vacant(D) := document.new_record(D, Mixed(), DocumentName(""), "", ActorId("system"), Timestamp(0)).

def app_state.with_document :: app_state -> id(document) -> document -> app_state.
app_state.with_document(State, D, Doc) :=
    case(document_project(State, D),
         [ None() => State
         , Some(P) => case(map.find(projects(project(State)), P),
                           [ None() => State
                           , Some(Pr) => app_state.with_project(State, project_state.with_projects(project(State),
                                map.insert(projects(project(State)), P, project.with_documents(Pr, map.insert(documents(Pr), D, Doc))))) ]) ]).

def active.ensure :: app_state -> id(document) -> map(id(document), active_selection).
active.ensure(State, D) :=
    ( map.has(active(session(State)), D)
      -> active(session(State))
      ; map.insert(active(session(State)), D, active.initial_of(active.head_of_entry(State, D))) ).

```

**Writes by the selection commands (ADR-1163, item 4; WG-6751 follow-up Q2).** The commands write `active` only for the interactive actor, `user` (`security/capabilities.md` section 3.1, `NativeUi`). A selected layer sets `layer` and `sprite`, a selected frame sets `frame` and `sprite`, and a selected cel sets `layer`, `frame` and `sprite`; `sprite` is the sprite of the document that holds the item (`sprite.holding_layer`, `sprite.holding_frame`). When no sprite holds it, `sprite` keeps its value. The item is taken from the set's anchor (`selection-commands.md` section 2, `cmd:selection.set`), from the primary (`cmd:selection.set_primary`) or from the frame shown (`cmd:frame.seek`). The document value used for the holder lookup is the head (`active.head_of_entry`).

**Clearing on delete (WG-6751 follow-up Q1).** A command that deletes the active sprite sets `active[D]` to `ActiveSelection(None, None, None)`; a command that deletes the active layer (or a layer of its removed subtree) sets `layer` to `None`; a command that deletes the active frame sets `frame` to `None`. The other components keep their value. These are the same transition as the deletion (`active.after_delete_*` used by `cmd:sprite.delete`, `cmd:layer.delete` and `cmd:frame.delete`).

```noema active.write
def actor.is_user :: actor_id -> bool.
actor.is_user(A) := A == ActorId("user").

def active.put :: app_state -> id(document) -> active_selection -> app_state.
active.put(State, D, A) :=
    app_state.with_session(State, session_state.with_active(session(State),
        map.insert(active(session(State)), D, A))).

def sprite.has_layer :: id(layer) -> sprite -> bool.
sprite.has_layer(L, Sp) := map.has(layers(Sp), L).

def sprite.has_frame :: id(frame) -> sprite -> bool.
sprite.has_frame(F, Sp) := map.has(frames(Sp), F).

def sprite.holding_layer :: option(document) -> id(layer) -> option(id(sprite)).
sprite.holding_layer(DocOpt, L) :=
    case(DocOpt,
         [ None() => None()
         , Some(Doc) => ( array.len(array.filter(sprite.has_layer(L), map.values(sprites(Doc)))) > 0
                          -> Some(id(array.at(array.filter(sprite.has_layer(L), map.values(sprites(Doc))), 0)))
                          ; None() ) ]).

def sprite.holding_frame :: option(document) -> id(frame) -> option(id(sprite)).
sprite.holding_frame(DocOpt, F) :=
    case(DocOpt,
         [ None() => None()
         , Some(Doc) => ( array.len(array.filter(sprite.has_frame(F), map.values(sprites(Doc)))) > 0
                          -> Some(id(array.at(array.filter(sprite.has_frame(F), map.values(sprites(Doc))), 0)))
                          ; None() ) ]).

def active.sprite_or :: option(id(sprite)) -> active_selection -> option(id(sprite)).
active.sprite_or(H, A) := case(H, [ None() => sprite(A), Some(X) => Some(X) ]).

def active.with_layer :: active_selection -> option(id(sprite)) -> id(layer) -> active_selection.
active.with_layer(A, H, L) := ActiveSelection(active.sprite_or(H, A), Some(L), frame(A)).

def active.with_frame :: active_selection -> option(id(sprite)) -> id(frame) -> active_selection.
active.with_frame(A, H, F) := ActiveSelection(active.sprite_or(H, A), layer(A), Some(F)).

def active.with_cel :: active_selection -> option(id(sprite)) -> id(layer) -> id(frame) -> active_selection.
active.with_cel(A, H, L, F) := ActiveSelection(active.sprite_or(H, A), Some(L), Some(F)).

def active.with_target :: option(document) -> active_selection -> selection_target -> active_selection.
active.with_target(DocOpt, A, T) :=
    case(T, [ Layer(L) => active.with_layer(A, sprite.holding_layer(DocOpt, L), L),
              Frame(F) => active.with_frame(A, sprite.holding_frame(DocOpt, F), F),
              Cel(L, F) => active.with_cel(A, sprite.holding_layer(DocOpt, L), L, F),
              _ => A ]).

def active.written_target :: app_state -> id(document) -> selection_target -> app_state.
active.written_target(State, D, T) :=
    active.put(State, D, active.with_target(active.head_of_entry(State, D), active.entry_of(State, D), T)).

def active.entry_of :: app_state -> id(document) -> active_selection.
active.entry_of(State, D) :=
    case(map.find(active(session(State)), D), [ Some(A) => A, None() => active.initial_of(active.head_of_entry(State, D)) ]).

def active.written_frame :: app_state -> id(document) -> id(frame) -> app_state.
active.written_frame(State, D, F) :=
    active.put(State, D, active.with_frame(active.entry_of(State, D),
                                           sprite.holding_frame(active.head_of_entry(State, D), F), F)).

def active.same_layer :: id(layer) -> id(layer) -> bool.
active.same_layer(X, Y) := X == Y.

def active.same_frame :: id(frame) -> id(frame) -> bool.
active.same_frame(X, Y) := X == Y.

def active.after_delete_sprite :: app_state -> id(document) -> id(sprite) -> app_state.
active.after_delete_sprite(State, D, Sp) :=
    ( sprite(map.get(active(session(State)), D)) == Some(Sp)
      -> active.put(State, D, ActiveSelection(None(), None(), None()))
      ; State ).

def active.after_delete_layers :: app_state -> id(document) -> array(id(layer)) -> app_state.
active.after_delete_layers(State, D, Removed) :=
    case(layer(map.get(active(session(State)), D)),
         [ None() => State
         , Some(X) => ( array.any(active.same_layer(X), Removed)
                        -> active.put(State, D, ActiveSelection(sprite(map.get(active(session(State)), D)), None(),
                                                                frame(map.get(active(session(State)), D))))
                        ; State ) ]).

def active.after_delete_frames :: app_state -> id(document) -> array(id(frame)) -> app_state.
active.after_delete_frames(State, D, Removed) :=
    case(frame(map.get(active(session(State)), D)),
         [ None() => State
         , Some(X) => ( array.any(active.same_frame(X), Removed)
                        -> active.put(State, D, ActiveSelection(sprite(map.get(active(session(State)), D)),
                                                                layer(map.get(active(session(State)), D)), None()))
                        ; State ) ]).
```

### 2.4 Wake sources and tick subscribers (ADR-0149)

Owners contribute to the wake through the static registry `WAKE_SOURCES` of `WakeSource { name, next_wake:
fn(&AppState) -> Option<Timestamp> }` (ADR-0116). `name` is owner-prefixed (for example `anim`) and unique, and the
registry is sorted by name. A contribution is keyed by its name. The armed wake is the minimum over the timer due
times and over every `next_wake(state)` (transition.md §2.3 step 1).

- An owner withdraws its contribution by changing the state that its `next_wake` reads, so that it returns `None` or
  a later time. An owner never emits `Effect::Timer` to withdraw a contribution, and no owner emits `Cancel` for
  another owner's contribution.
- `TICK_SUBSCRIBERS` is dispatched by name on `cmd:app.tick` (commands.md §5 step 4). A subscriber's `on_tick`
  returns its effects in that order.
- `SessionState.animation` is the store that the `anim` subscriber and contribution read (ANI, `animation/time.md`), and `SessionState.sim` is the store that the `sim` subscriber and contribution read (PHY, physics/commands.md §1.3). Both fields are session state of contracts §3 (amended by ADR-0148).

#### type:TickSubscriber

- **Owner:** ARCH

One entry of the static registry `TICK_SUBSCRIBERS` (ADR-0116, ADR-0149 section 4). The registry is `&[TickSubscriber]`, sorted by `name` with no two equal names.

```rust
pub struct TickSubscriber {
    pub name: &'static str,   // owner-prefixed, unique, the dispatch order
    pub on_tick: fn(AppState, Timestamp) -> Result<(AppState, Vec<Effect>), CommandError>,   // Timestamp is the clamped now'
}
```

`on_tick` is pure, receives the state as left by the previous subscriber of the same `cmd:app.tick` and returns the new state and its effects. When it returns `Err(e)`, `cmd:app.tick` returns `Err(e)` and the whole transition fails: `transition` returns the input state unchanged (transition.md §2) and the effects of earlier subscribers are discarded, so a tick is all or nothing. A subscriber returns an error only with a code of its own namespace, defined by its owner. The `sim` subscriber is the one that keeps a failure of its own work out of the tick (ledger WG-6746, Q13): a `sim.step` that fails for an actor inside the tick fails only that actor's sim job. The subscriber leaves that actor's `SimSession` unchanged and records the error as an `Effect::Log` (`physics/commands.md` section 1.3, `sim_on_tick`), returns `Ok`, and so the tick succeeds: the keyed timers fire and the playbacks advance in the same tick, and the wake that armed the tick is armed again from the state the tick returned. The `anim` and UI subscribers have no such failure, so for them the rule above is unchanged.

#### type:WakeSource

- **Owner:** ARCH

One entry of the static registry `WAKE_SOURCES` (ADR-0116, ADR-0149 section 1). The registry is `&[WakeSource]`, sorted by
`name` with no two equal names (TEST-ARCH-130).

```rust
pub struct WakeSource {
    pub name: &'static str,                          // owner-prefixed, unique, for example "anim", "sim", "autosave"
    pub next_wake: fn(&AppState) -> Option<Timestamp>,   // a pure function of state; None means no wake
}
```

**Registered names.** The registry `TICK_SUBSCRIBERS` holds, in name order, `anim` (ANI), `sim` (PHY), `ui.nudge_burst` and `ui.pending_eval` (UI, `frontend/workspaces/index.md` section 18 and `frontend/workspaces/procedural-synthesis.md` section 7). The UI subscribers read and write only the `UiState` fields of their owner, and each starts its work when its own deadline field is at most the clamped `now'`. UI contributes no `WakeSource`, because its deadlines are keyed timers (`cmd:app.timer_set`) and the minimum over `timers` already arms the wake. The due time of such a timer is the `issued_at` of the committing envelope plus a fixed delay: that is scheduling under contracts §8 and never selects a generated, rendered or exported value. The registry `WAKE_SOURCES` holds `anim` and `sim`.

The ANI contribution `anim_next_wake` has the signature `fn(&AppState) -> Option<Timestamp>` and is registered with the
name `anim`; `animation/time.md` section 8 cites this definition.

### type:JobRecord

- **Owner:** ARCH

```rust
pub struct JobRecord {
    pub job: JobId,                                    // derived from `effect` (ADR-0113)
    pub effect: EffectId,                              // the Effect::Job that created the record
    pub kind: JobKind,
    pub requested_by: CommandId,
    pub submitted_at: Timestamp,                       // envelope issued_at of the requesting command (metadata)
    pub running_since: Option<Timestamp>,              // None while Queued; the issued_at of the cmd:job.progress that moved the job to Running (row L2, ADR-0094); metadata
    pub show_progress: bool,                           // from JobRequest; the UI shows progress when true (DEF-UI-R1-615)
    pub status: JobStatus,                             // domain-events.md
    pub progress: Progress,                            // effects-jobs.md §3.3
    pub cache_key: ContentHash,
    pub input_ref: Option<ContentHash>,                // the hash of a ByHash input; pins that entry (incremental-computation.md §4.1)
    pub base: Option<BaseRevision>,                    // the base revision the commit is checked against (effects-jobs.md §3.1, ADR-0139)
}

// JobStatus: domain-events.md (type:JobStatus)

// Progress: effects-jobs.md §3.3
```

### type:InFlightEffect

- **Owner:** ARCH

```rust
pub struct InFlightEffect {
    pub kind: EffectKind,                              // section 2.1 of effects-jobs.md
    pub actor: ActorId,
    pub issued_by: CommandId,
}
```

### 2.5 Actor eviction and the open set

`evict_actor(session: SessionState, actor: &ActorId) -> SessionState` is a pure function of `eidovra-core` (ADR-0094). It removes `last_command_per_actor[actor]` and every entry of `branch_bindings`, `selection` and `sim` whose actor component is `actor`, so rules S10 and S15 hold afterwards. The `agent.open` handler of MCP calls it for the actor of each closed session record that it removes from `agent_sessions` (`mcp/agent-sessions.md` section 3.4). No other code evicts an actor, and the actor of the envelope being applied is never evicted.

Replay guard for a returning actor: an actor without an entry has no check 4 on its first envelope (transition.md §2.1), and the entry is set by the first successful command. An envelope of a session that is not open is refused by `authorize` before check 4 (ADR-1000), so the removal of an entry never lets a stale envelope of a closed session apply. Agent actors are derived from the token record (`mcp/agent-sessions.md` section 2.1), so a reopened session reuses its actor name and starts a new replay window, with ids that the host counter keeps increasing.

The set `open_projects` is read by the project gate (transition.md §3.1). PER's `StoreBinding.opening` never makes a project a member, so the membership test never depends on a pipeline in progress (ADR-0090 item 1).

## 3. DerivedStore

### type:DerivedStore

- **Owner:** ARCH

```rust
pub struct DerivedStore {
    pub entries: OrdMap<ContentHash, DerivedEntry>,
    pub total_bytes: u64,                              // sum of entries[..].bytes
    pub policy: EvictionPolicy,                        // incremental-computation.md section 4
    pub epoch: u64,                                    // equals SessionState::epoch after every transition: copied in transition.md §2 step 6
    pub composites: OrdMap<CompositeKey, SpriteComposite>, // the canvas composite of each open document's active sprite, section 3.1 (ADR-1089)
    pub composite_revision: u64,                       // the last revision given to a composite; 0 before the first
}
```

### type:DerivedEntry

- **Owner:** ARCH

```rust
pub struct DerivedEntry {
    pub kind: DerivedKind,
    pub value: Arc<DerivedValue>,                      // immutable; Arc is allowed (no interior mutability)
    pub bytes: u64,                                    // estimated resident size, canonical bytes length or value estimate
    pub output_hash: ContentHash,                      // blake3::hash of the output bytes (ADR-0207, ADR-0871); computed by the writer, verified by every lookup
    pub last_used_epoch: u64,
}
```

**Output hash** (DEF-ARCH-R3-540, ADR-0871). `output_hash` is `blake3::hash` (plain content hash, ADR-0207) of the output bytes: the
bytes of `DerivedValue::Bytes`, or for `DerivedValue::Spilled(h)` the hash `h` itself. The writer of the entry computes it when it
inserts the entry (incremental-computation.md §2); no other code sets it. Every lookup verifies it (incremental-computation.md §3): it
recomputes the hash of the stored bytes and compares it with `output_hash`. A mismatch is a miss and never an error: the entry is
discarded, the caller recomputes, a `DiagRecord` with source `store` and the code `store.derived_corrupt` in its details is
appended, and no head, revision or document value changes (REQ-ARCH-127).

`DerivedValue`, `DerivedKind`, the memo framework and the eviction policy are specified in
[incremental-computation.md](incremental-computation.md). The store is keyed by `ContentHash` of the
request (contracts §3 "content hash"), so two identical requests share one entry.

Invariants of the store are INV-ARCH-004 and INV-ARCH-005 (section 6).

The store of a freshly started process holds no entry and no composite, `total_bytes` is the empty sum, `policy` is the `derived_policy` of the start-up value (runtime.md section 1.3), `epoch` equals `session.epoch`, which is 0 (section 7), and `composite_revision` is 0.

```noema derived_store.initial
def derived_store.initial :: eviction_policy -> derived_store.
derived_store.initial(Policy) := DerivedStore(map.empty(), 0, Policy, 0, map.empty(), 0).
```

### 3.1 The canvas composites (WG-6837, ADR-1089)

`composites` holds, for each open document whose active selection names a sprite and a frame of it, the composite of that
frame: the straight-alpha RGBA pixels of `raster/compositing.md` section 8.4 that the viewport shows (`frontend/viewport/state.md`
section 10), packed for the host. It is derived state in the sense of this section: never persisted, never undoable, a
function of the project layer and the active selections, and rebuilt from them when absent. It is not an entry of `entries`:
an entry is immutable and keyed by the content hash of its request (INV-ARCH-004), while a composite is replaced tile by tile
as the sprite changes, so it lives in its own map, keyed by document and sprite. The functions that keep it are in
`incremental-computation.md` section 11; the rule that keeps it equal to the full recomposition is REQ-PERF-067
(`performance/techniques-incremental.md` section 15). Its size is bounded by the open documents: one entry per open
document at most, of `4 * width * height` bytes of pixels each, and an entry is dropped with its document, its sprite or
its active selection.

### type:CompositeKey

- **Owner:** ARCH

```rust
pub struct CompositeKey {
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
}
```

### type:SpriteComposite

- **Owner:** ARCH

```rust
pub struct SpriteComposite {
    pub branch: BranchId,                 // the branch the document was read on (OpenDocument.branch)
    pub frame: Id<Frame>,                 // the frame composed: the document's active frame
    pub size: SpriteSize,                 // the sprite size the pixels were composed at
    pub pixels: Vec<u32>,                 // width * height packed pixels, row-major from the top left
    pub dirty: OrdSet<TileCoord>,         // 64 x 64 tiles marked since the last refresh (RAS TileCoord)
    pub revision: u64,                    // the std.ui.Canvas revision of these pixels, unique in the store
    pub damage: RasterRect,               // the pixels that may differ from revision - 1 of this composite
}
```

The pixel of a layer at `(x, y)` is found through the cel index of the sprite (`CelIndex.by_crossing`, ASE
`structure/types.md` section 7.1), built once per refresh by one pass over the cels, so the composition looks up the
cel of each (layer, frame) by key and never scans the cels per pixel. The index is not stored: it is rebuilt with every
recomposition, so it never has to be kept in step with the cels.

Every write of a sprite marks the 64 x 64 tiles (ADR-1057) whose composite it can change: `sprite.with_sprite` marks every
tile of that sprite's composite, and `sprite.with_sprite_in` and `sprite.with_cel_written` (`editor/pixel-editor/structure/sprite.md`
section 5) mark only the tiles of the rectangle the change touches. Every other write of the project layer goes through
`app_state.with_project`, which drops every composite, so a writer that names no rectangle can only cost a rebuild, never a
stale pixel. `app_state.with_project_kept` writes the project and keeps the composites; it is for a write that changes
nothing a composite reads (the id counters of `alloc.advance`). Step 5d of `transition` (`transition.md` section 2) and the
end of `app.step` (`runtime.md` section 2.2) call `composite.refresh`, which recomposes the marked tiles of every composite
and nothing else, and builds the composite of a document whose active sprite, active frame, branch or sprite size changed.


A simulation recording that project data references is project data, not derived data: it is pinned and is never
evicted while a reference exists (ANI `animation/drivers.md` §2, CI-ANI-07). A recording that no project data
references is derived and follows the eviction policy. The principal records this in `contracts.md` §3 (CI-ARCH-08).

## 4. Command-independent state rules

- The four layers are pure data; they contain no closures, no trait objects, no file handles, no
  `Rc`/`RefCell`, no raw pointers. `Arc<T>` is allowed only for immutable shared values (`DerivedEntry::value`
  and large immutable buffers from ADR-0009).
- Every `AppState` value, with every field of every layer, is canonically serializable (`eidovra-base`
  canonical encoder). Job records are plain enums and integers, so they are included. Serialization of
  the whole `AppState` is used only for tests and for replay logs; it is not a persistence format (PER
  persists the project layer only).
- `DerivedStore.policy` is part of the state (ADR-0117); the boundary profile sets it.
- Session values that are timestamps (`armed_wake`, `last_tick`, `submitted_at`, `running_since`, timer due times) are
  replayable state, because they are inputs of `Tick` commands and of metadata. They never determine a
  generated, rendered, simulated or exported result (contracts §8, rulings-r1 R2.5). Session playback state is a
function of the recorded tick sequence and is not a result (ADR-0136).

## 5. Requirements

REQ-ARCH-010 to REQ-ARCH-012 (the four layers, the session fields and the collection bounds, with their constants) and REQ-ARCH-013 to REQ-ARCH-015, REQ-ARCH-126, REQ-ARCH-128 and REQ-ARCH-129 are in [state-model-requirements.md](state-model-requirements.md). The constants are named in the table of REQ-ARCH-012 there and cited in this document as "section 5".

## 6. Invariants

### INV-ARCH-002 — Layers never alias mutable state
- **Statement:** No value reachable from `AppState` contains a mutable cell, a lock, an atomic, a channel endpoint, a file handle or a closure.
- **Verification:** static-analysis (archlint rules ARCH-LINT-004, ARCH-LINT-005 on all field types of the layer structs)

```formal
statement := holds(arch.app_state_reachable_forbidden_kinds(["mutable_cell", "lock", "atomic", "channel_endpoint", "file_handle", "closure"]) == []).
evidence := static("archlint rules ARCH-LINT-004 and ARCH-LINT-005 on all field types of the layer structs").
```

### INV-ARCH-003 — Canonical encoding of AppState is deterministic
- **Statement:** Encoding the same `AppState` value twice gives identical bytes, and two equal values have identical encodings.
- **Verification:** round-trip (TEST-ARCH-015)

```test
kind := round_trip.
given := [arch.app_state_samples()].
forward := canon.encode_app_state().
backward := canon.decode_app_state().
expect := [bytes_equal(canon.encode_app_state(S), canon.encode_app_state(canon.second_evaluation(S))), all_equal_value_pairs_have_equal_encodings == true, bytes_equal(canon.encode_app_state(canon.decode_app_state(canon.encode_app_state(S))), canon.encode_app_state(S))].
```

### INV-ARCH-004 — Derived entries are immutable
- **Statement:** A `DerivedEntry` is never modified after insertion; re-insertion with the same key replaces nothing and returns `AlreadyPresent`.
- **Verification:** property (TEST-ARCH-014)

```formal
statement := all(I, arch.store_insert_case,
        holds(arch.reinsert_outcome(I) == AlreadyPresent()) & holds(canon.encode(arch.entry_after_reinsert(I)) == canon.encode(arch.entry_after_insert(I)))).
evidence := universal.
```

### INV-ARCH-005 — Derived store size is the sum of its entries
- **Statement:** `derived.total_bytes` equals the sum of `bytes` over `entries` after every operation, on every store reached by operations from the empty store `derived_store.initial`.
- **Verification:** property (TEST-ARCH-012)

```formal
statement := all(Q, derived_store_operation_sequence, all(I, u64,
        (holds(I < array.len(steps(Q)))
            => holds(derived_store.total_bytes(derived.store_after_step(Q, I)) == array.sum(derived.entry_bytes(derived.store_after_step(Q, I))))))).
evidence := sampled(gen.DerivedStoreOperationSequence, 10000).
```

## 7. Interaction, errors, edge cases

- Errors: the state layers themselves have no error values. Bound violations are reported by the command that caused them (section 5).
- Edge case: the `SessionState` of a freshly started process is built by `AppState::initial(&RuntimeStartup)` (runtime.md §1.3): all collections empty, `startup` set, `epoch = 0`, `tool` the default `ToolState` of ASE (active tool `Pencil`), `diag.min_level = Info`, `quit_requested = false`.

The edge case restated. Every collection is empty and every optional field is `None`. `tool` is the default `ToolState` of `editor/pixel-editor/colour.md` section 4 (active `Pencil`, no previous tool, every symmetry axis off), `tool_settings` holds the default settings of every `ToolId` (`colour.md` section 3, "one entry for every `ToolId`"; `reference-scenarios/SCN-06-cross-platform.md` item 4), `colour` is the default black and white, `closed_retention_min` is the preference default 15 (the field comment above), `permissions`, `persistence`, `recovery` and `diag` are the values of their owners, `startup` is the argument and `epoch` is 0.

```noema session_state.initial
def session_state.initial :: runtime_startup -> session_state.
session_state.initial(Startup) :=
    SessionState(set.empty(), map.empty(), None(), map.empty(), map.empty(), map.empty(),
                 tool_state.default, tool_settings.initial, colour_state.default,
                 map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), closed_documents.empty, 15, map.empty(), None(),
                 map.empty(), map.empty(), array.empty(), map.empty(), map.empty(),
                 permission_state.initial, persistence_session.initial, recovery_list.empty,
                 map.empty(), None(), None(), None(), false, diag_ring.initial, Startup, 0).
```

- Edge case: a document removed from the project while open is closed by the command that removed it (PER rule); `documents`, `active_document`, `branch_bindings`, `selection`, `animation` and `active` are updated in that same transition (S1, S10, S11); so is `active`, whose entry of that document is removed (S10, S23).

## 8. Platform, security, testing

- Platform: the layer types compile for `wasm32-unknown-unknown` with no target-specific code (REQ-ARCH-004).
- Security: `session.agent_sessions` holds capability references only; grants are in SEC. A session record never carries secrets.
- Testing: TEST-ARCH-010 to TEST-ARCH-015 ([tests.md](tests.md)).

## 9. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-010 to REQ-ARCH-012 in section 5 and of REQ-ARCH-013 to REQ-ARCH-015, REQ-ARCH-126, REQ-ARCH-128 and REQ-ARCH-129 in [state-model-requirements.md](state-model-requirements.md).

## 10. Field setters (WG-6739)

The transition and the owners' reducers state a new state as "`State` with the field `f` set to `V`". The blocks of this section and of `frontend/application-shell/types.md` section 1.1 are that phrase as definitions: `<type>.with_<field>(Record, Value)` is `Record` with the field `<field>` replaced by `Value` and every other field unchanged, for the fields the specification's reducers name (a field no reducer names has no setter yet). The setters of the three layers of `AppState` are `app_state.with_session`, `app_state.with_ui` and `app_state.with_derived`. `app_state.with_project` sets the project layer and also drops the canvas composites of `derived` (section 3.1), because a project write that names no rectangle may change any of them; `app_state.with_project_kept` sets the project layer only and is for a write that changes nothing a composite reads (ADR-1089).

```noema app_state.setters
def app_state.with_session :: app_state -> session_state -> app_state.
app_state.with_session(State, Value) := AppState(project(State), Value, ui(State), derived(State)).

def app_state.with_project :: app_state -> project_state -> app_state.
app_state.with_project(State, Value) := AppState(Value, session(State), ui(State), composite.dropped(derived(State))).

def app_state.with_project_kept :: app_state -> project_state -> app_state.
app_state.with_project_kept(State, Value) := AppState(Value, session(State), ui(State), derived(State)).

def app_state.with_ui :: app_state -> ui_state -> app_state.
app_state.with_ui(State, Value) := AppState(project(State), session(State), Value, derived(State)).

def app_state.with_derived :: app_state -> derived_store -> app_state.
app_state.with_derived(State, Value) := AppState(project(State), session(State), ui(State), Value).

def session_state.with_epoch :: session_state -> u64 -> session_state.
session_state.with_epoch(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), Value).

def session_state.with_active :: session_state -> map(id(document), active_selection) -> session_state.
session_state.with_active(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), Value, tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_armed_wake :: session_state -> option(timestamp) -> session_state.
session_state.with_armed_wake(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), Value, last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_quit_requested :: session_state -> bool -> session_state.
session_state.with_quit_requested(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), Value, diag(S), startup(S), epoch(S)).

def session_state.with_animation :: session_state -> map(id(document), anim_playback) -> session_state.
session_state.with_animation(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), Value, anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_sim :: session_state -> map(actor_id, sim_session) -> session_state.
session_state.with_sim(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), Value, closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_last_command_per_actor :: session_state -> map(actor_id, command_id) -> session_state.
session_state.with_last_command_per_actor(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), Value, agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_closed_documents :: session_state -> closed_documents -> session_state.
session_state.with_closed_documents(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), Value, closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_persistence :: session_state -> persistence_session -> session_state.
session_state.with_persistence(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), Value, recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_timers :: session_state -> map(timer_key, timestamp) -> session_state.
session_state.with_timers(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), Value, armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_last_tick :: session_state -> option(timestamp) -> session_state.
session_state.with_last_tick(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), Value, gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_open_projects :: session_state -> set(id(project)) -> session_state.
session_state.with_open_projects(S, Value) :=
    SessionState(Value, documents(S), active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_documents :: session_state -> map(id(document), open_document) -> session_state.
session_state.with_documents(S, Value) :=
    SessionState(open_projects(S), Value, active_document(S), branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def session_state.with_active_document :: session_state -> option(id(document)) -> session_state.
session_state.with_active_document(S, Value) :=
    SessionState(open_projects(S), documents(S), Value, branch_bindings(S), selection(S), active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def derived_store.with_epoch :: derived_store -> u64 -> derived_store.
derived_store.with_epoch(D, Value) :=
    DerivedStore(entries(D), total_bytes(D), policy(D), Value, composites(D), composite_revision(D)).

def derived_store.with_composites :: derived_store -> map(composite_key, sprite_composite) -> u64 -> derived_store.
derived_store.with_composites(D, Value, Revision) :=
    DerivedStore(entries(D), total_bytes(D), policy(D), epoch(D), Value, Revision).
```

## 11. Entity declarations

Where an entity lives in `AppState` is stated once, as data, by an `entity` clause (Noema, `docs/design/entity-queries.md`), in the
section of the type that owns the container. The members `w.lookup`, `w.exists`, `w.get`, `w.check`, `w.ids`, `w.all` and `w.count`
(and `w.find`, `w.known`, `w.owner`, `w.path` under `unique(..)`, `w.ordered` and `w.index` under `order(..)`) are derived from the
clause and take the application state first, then the full key path: `sprite.exists(State, Document, Sprite)`, `layer.count(State,
Document, Sprite)`. Key-alone lookups are `find`, `known`, `owner` and `path`: `sprite.known(State, Sprite)`. A formal block or a
table calls them as any definition and does not invent an accessor under another spelling.

The session layer's entities are declared here, rooted at `app_state`:

```noema session.entities
entity open_document :: [of(open_document), in(app_state, [session, documents]), code("document.not_found")].
entity active_selection :: [of(active_selection), in(app_state, [session, active]), code("document.not_open")].
entity job :: [of(job_record), in(app_state, [session, jobs]), code("job.not_found")].
entity sim_session :: [of(sim_session), in(app_state, [session, sim]), code("sim.not_initialised")].
```

`sim_session` has no key when the actor has not started a simulation: absence means Stopped (ADR-0148), which is why its code is
`sim.not_initialised`.

The other areas declare theirs next to the type that owns the container:

| Block | File | Entities |
|---|---|---|
| `data.project_entities` | `data-model/project-document.md` section 1.2 | `project` (and its `open` home) |
| `data.document_entities` | `data-model/project-document.md` section 2.1 | `document` (resolver `document.view`, homes `stored` and `head`), the libraries, `export_profile`, `asset`, `sprite`, `generator_instance`, `scene`, `clip`, `render_binding`, `override_layer`, `conflict` |
| `data.node_entities` | `data-model/asset-node.md` | `node`, `component`, `skeleton`, `skin`, `geometry` |
| `rig.entities` | `rigging/data-structures.md` | `bone` |
| `ase.entities` | `editor/pixel-editor/structure/types.md` | `frame`, `layer`, `cel`, `tag`, `slice`, `tileset`, `tilemap`, `guide` |
| `persistence.entities` | `persistence/revisions-branches.md` | `head` |
| `ui.entities` | `frontend/application-shell/types.md` | `viewport` |
