# Commands: project.* and document.*

Owner: PER. Namespaces `project` and `document` (contracts §9.1). Mapping rules: ARCH `commands.md` §1 (`Command::Project`
wraps `ProjectCommand`, `Command::Document` wraps `DocumentCommand`). Shared rules: §1 of this file. Storage
mechanics: `store-api.md`, `layouts.md`. Revision and branch commands are in `commands-history-revision-branch.md`.

## 1. Shared rules

1. **Gates.** `SessionState.open_projects` is the one source of the fact that a project is open (ADR-0090 item 1; rule S20 of
   `state-model.md`, INV-DATA-030). The member is inserted by the transition that completes `cmd:project.new`, and by the transition that applies the `History` step of `cmd:project.open`, `cmd:project.import` and `cmd:autosave.recover` (`store-api.md` §4); it is removed by the transition of `cmd:project.close`. The project gate of ARCH `transition.md` §3.1 runs before dispatch for a command whose payload names a project, except the `project` and `autosave` namespaces: a project that is not a key of `ProjectState.projects` is `err:project.not_found`, a key that is not in `open_projects` is `err:validate.project_not_open`. The gate never returns `err:project.opening`; only the commands that open or load a location do, for a location whose pipeline is running. A command of the `project` namespace is exempt from the gate and checks `err:project.not_found` and `err:validate.project_not_open` itself where its `Errors` field lists them. A command that names a document checks that the document is in its project
   (`err:document.not_found`) and, for document-scoped edits, that the document is open (`err:document.not_open`).
2. **Degraded projects.** A command that would create a revision or a store record is refused with `err:project.degraded`
   when the project is degraded (`layouts.md` §5). `project.save_as` and `project.close` are the only exceptions.
3. **Confirmation.** A command that deletes stored data or discards unsaved work carries `confirmed: bool`, and there is no
   other way to discard unsaved work (ADR-0869). A discard without `confirmed` is refused with
   `err:project.unsaved_changes` or `err:document.unsaved_changes`; a store delete without it is refused with
   `err:store.confirmation_required` (`store-api.md` §8). Only a Human-trust actor (the UI after its dialog) or a Host-trust
   actor may set `confirmed`. A command whose payload carries `confirmed: true` needs the capability `destructive.confirm`
   (`DestructiveConfirm`, ADR-1017) on each of its targets, in addition to its own rights (`security/capabilities.md` §4.2).
   An agent envelope that sets `confirmed` without that capability is refused by authorization, before any other envelope
   check (contracts R2.3). The name `permission.confirm_destructive` of earlier drafts is withdrawn.
4. **Effects.** A command that touches stored data returns the `Effect::Store` of `store-api.md` and completes; its result
   is applied later by `apply_store_output` (`store-api.md` §3). Such a command's own result says that the operation has
   started, and the completion is announced by `Effect::Emit(DomainEvent::Owned { … })` of an event row of `_interfaces.md` (Owned events; ARCH domain-events §7.2).
5. **Undo.** The `Undo` field of each command states its class (`history-undo.md` §2).
6. **Locations.** Every store request names its location from the binding or from the user's explicit location argument;
   a command never reads a location from another project's binding (`store-api.md` §8).
7. **Check order.** Where a section does not state the order of its checks, its decision table follows the order of its `Errors` field (the owner's convention for decision tables, ADR-1116). The project gate of rule 1 is the first rows of a command whose payload names a project and whose `Errors` field lists the gate's codes.
8. **Adapter-reported codes.** A code that the store adapter reports for a location or a project (`store-api.md` §6: `store.locked`, `store.corrupt`, `store.not_found`, `store.write_failed`, `store.compaction_failed`, `store.compaction_unsupported`, `platform.storage_quota_exceeded`, `platform.storage_unavailable`) is a row guarded by `store.reports(Code, Target)`: the adapter's report, made before dispatch, that the code holds for `Target`. A transition performs no I/O (contracts section 5), so the report is an input and never a read of the store. A code that only the write can detect, `store.write_failed` and `store.compaction_failed`, is not reported before dispatch: it is announced by the store output path of `store-api.md` section 3 and never returned by a call.
[checks: PC-C3-74, PC-C3-75, PC-C3-76, PC-C3-77, PC-C3-78, AC-PER-580.1, AC-PER-580.2, AC-PER-580.3, AC-PER-580.4, AC-PER-580.5, AC-PER-581.1, AC-PER-581.2, AC-PER-581.3, AC-PER-581.4, AC-PER-581.5, AC-PER-580.6, AC-PER-580.7, AC-PER-580.8]

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.per_projects_per_state_max` | `64` | projects | `REQ-PER-050` |
| `limit.per_documents_per_project_max` | `1024` | documents | `INV-DATA-031` |
| `limit.per_open_documents_max` | `64` | documents | `AC-PER-059.1` |
| `limit.per_doc_description_bytes_max` | `4096` | bytes | `AC-PER-059.3` |
| `limit.per_wait_lock_ms_max` | `60000` | milliseconds | `REQ-PER-051` |
[checks: AC-PER-050.9, AC-PER-059.4, AC-PER-051.11]

## 2. project.*

### type:ProjectCommand — Payload enum of the project namespace

- **Owner:** PER

```rust
pub enum ProjectCommand {
    New { name: ProjectName },
    Open { location: StoreLocation, mode: OpenMode, wait_lock_ms: u32 },
    Save { project: Id<Project> },
    SaveAs { project: Id<Project>, location: StoreLocation, layout: StoreLayout, force: bool },
    Export { project: Id<Project>, location: StoreLayoutTarget },
    Import { source: StoreLocation, mode: ImportMode },
    Close { project: Id<Project>, discard_scratch: bool, confirmed: bool },
    Compact { project: Id<Project> },
    DiscardRecovery { project: Id<Project>, confirmed: bool },
}

pub struct StoreLayoutTarget { pub location: StoreLocation, pub layout: StoreLayout }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ImportMode { Copy, KeepIds }   // import-export.md §2
```

### cmd:project.new — Create an empty project

- **Satisfies:** REQ-PER-050
- **Gating:** REQ-PER-030, REQ-PER-032, REQ-PER-050, REQ-PER-100
- **Effects:** eff:Store
- **Limits:** limit.per_projects_per_state_max
- **Generator:** gen.ProjectNew
- **Payload:** `{ name: ProjectName }` (DATA name grammar).
- **Result:** `ProjectCreated { project: Id<Project> }` (type in section 4.1). The project is added to `projects` and to `open_projects`; a scratch store is
  created with the initial batch.
- **Errors:** `err:project.limit_exceeded` (details `limit` = `MAX_PROJECTS_PER_STATE` = 64), `err:validate.invalid_name`,
  `err:validate.id_exhausted`.
- **Undo:** `Baseline`. Creating a project is not an undo step; it is closed by `project.close`.
- **Surfaces:** menu File > New project; MCP `project_new`; CLI `eidovra-headless project new --name <n> --out <path>`.
[checks: PC-C3-79, AC-PER-050.3, AC-PER-050.2, AC-PER-050.4]

Algorithm:
1. Check the project limit. Allocate the id with `alloc_authored` (DATA REQ-DATA-004).
2. Build the empty `Project` value (scope: name, `created_at = issued_at`, empty libraries, default art direction from
   the art direction preset of ART, empty export profiles), the empty registry, and the `project` branch definition.
3. Build the `Baseline` revision of `revisions-branches.md` §5 with `pre_root` of the empty state and the `root` of step 2.
4. Insert the project and add it to `open_projects`. Emit `Store(Create { location: scratch, initial, purpose: Append })`
   where `initial` is the `Object` records of the `ProjectRoot`, the `Project` value and the `Revision`, the `RefUpdate`
   of the `project` head, and the matching `Checkpoint` of kind `Save` with `open_documents` empty. The adapter closes the
   batch with its `Commit`. [checks: AC-PER-050.5, AC-PER-050.6, AC-PER-050.7, AC-PER-050.8]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `map.len(projects(project(State))) >= limit.per_projects_per_state_max` | `err:project.limit_exceeded` | `AC-PER-050.1` |
| 2 | `\+ project_name.valid(Name)` | `err:validate.invalid_name` | `REQ-DATA-010` |
| 3 | `alloc.exhausted(State, Replica, 2)` | `err:validate.id_exhausted` | `REQ-DATA-004` |
| 4 | `true` | `ok(project.created_state(State, Envelope, Name), ProjectCreated(project.new_id(State, Replica)), [Store(store_request.create(State, Envelope, Name))])` | `REQ-PER-050`, `REQ-PER-032` |

`State` is the application state before the command and `Replica` the replica of the command envelope. The rows follow the order of the `Errors` field (rule 7 of section 1). `project_name.valid(N)` holds when `N` satisfies the DATA grammar of `project-document.md` section 4 for a `ProjectName`. `project_name.of_index(K)` is the `ProjectName` whose text is the decimal digits of `K`, which that grammar accepts. `alloc.exhausted(S, R, N)` holds when the `N` ids of the command cannot all be allocated from the counter of replica `R` (`identity.md` section 4.1). Step 1 allocates two authored ids: the project id, which `project.new_id(S, R)` gives, and the id of the `project` branch, which `project.branch_id(S, R)` gives next (`N` is 2; the step does not state the branch id, so the next counter is taken, see the ledger). `project.created_state(S, E, N)` is the state after steps 2 to 4, where `E` is the command envelope (its replica, actor and `issued_at`; the `created_at` of step 2 is `issued_at`, the time source that `transition.md` gives for `Timestamp` values): the project is a key of `projects`, a member of `open_projects`, and has its `project` branch and its `Baseline` revision. `ProjectCreated(P)` is the Result `{ project: P }`. `Store(store_request.create(State, Envelope, Name))` is the `Create` request of step 4 (`store-api.md` section 1): the location is `store_location.scratch(P)` (`project.scratch_location`), the layout `Pack` (`layouts.md` section 3.4 names a pack), `created_at` is `issued_at`, the initial records are the `Object` records of the `ProjectRoot`, the `Project` value and the `Baseline` revision, the `RefUpdate` of the `project` head with reason `Create`, and the `Save` checkpoint with no open documents, and the purpose is `Append` of the baseline revision.

```noema project.created_state
def project.new_id :: app_state -> replica_id -> id(project).
project.new_id(State, Replica) := Id(replica_id.value(Replica), alloc.counter(project(State), Replica)).

def project.branch_id :: app_state -> replica_id -> id(branch).
project.branch_id(State, Replica) := Id(replica_id.value(Replica), alloc.counter(project(State), Replica) + 1).

def project.new_record :: id(project) -> project_name -> timestamp -> project.
project.new_record(P, Name, Now) :=
    Project(P, Name, map.empty(),
            Libraries(map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty()),
            art_direction.initial(), map.empty(), Now, map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), naming_convention.identity, map.empty(), map.empty()).

def project.new_branch :: id(project) -> timestamp -> branch_def.
project.new_branch(P, Now) := BranchDef(BranchName("project"), P, None(), None(), None(), Now).

def project.scope_hash :: project -> content_hash.
project.scope_hash(Pr) := project_scope.hash(Pr).

def project.scope_hash_at :: app_state -> id(project) -> content_hash.
project.scope_hash_at(State, P) :=
    case(project.lookup(State, P), [ None() => project_root.empty_hash(P), Some(Pr) => project.scope_hash(Pr) ]).

def project.baseline :: app_state -> id(project) -> id(branch) -> command_envelope -> revision.
project.baseline(After, P, B, Env) :=
    Revision(P, Baseline(), project_root.empty_hash(P), project_root.hash(After, P),
             [BranchMove(B, None())], [], [],
             [EntityChange(ProjectScope(), None(), Some(project.scope_hash_at(After, P)))],
             CommandRecord(command.bytes(command(Env))), actor(Env), replica(Env), issued_at(Env),
             "project.new", "", None(), false).

def project.created_state :: app_state -> command_envelope -> project_name -> app_state.
project.created_state(State, Env, Name) :=
    P is project.new_id(State, replica(Env)),
    B is project.branch_id(State, replica(Env)),
    Counted is alloc.advance(State, replica(Env), 2),
    Ps is project_state.with_branches(
              project_state.with_projects(project(Counted),
                  map.insert(projects(project(Counted)), P, project.new_record(P, Name, issued_at(Env)))),
              BranchTable(map.insert(defs(branches(project(Counted))), B, project.new_branch(P, issued_at(Env))))),
    S1 is app_state.with_project(Counted, Ps),
    Rev is project.baseline(S1, P, B, Env),
    Hash is revision.object_hash(Rev),
    Ref is RevisionRef(revision.id_of(Hash), Hash),
    S2 is app_state.with_session(S1, session_state.with_open_projects(session(S1), set.insert(open_projects(session(S1)), P))),
    S3 is app_state.with_session(S2, session_state.with_persistence(session(S2),
              persistence_session.with_heads(persistence(session(S2)), map.insert(heads(persistence(session(S2))), B, Ref)))),
    app_state.with_session(S3, session_state.with_persistence(session(S3),
              persistence_session.with_revisions(persistence(session(S3)),
                  RevisionIndex(map.insert(revisions(revisions(persistence(session(S3)))), revision.id_of(Hash), Rev),
                                documents(revisions(persistence(session(S3)))))))).

def project_name.of_index :: u64 -> project_name.
project_name.of_index(K) := ProjectName(int.to_text(K)).

def project.scratch_location :: id(project) -> store_location.
project.scratch_location(P) := store_location.scratch(P).

def project.body_bytes :: app_state -> id(project) -> array(u8).
project.body_bytes(State, P) :=
    case(project.lookup(State, P), [ None() => array.empty(), Some(Pr) => object.bytes(2, object.project_body(Pr)) ]).

def store_request.create :: app_state -> command_envelope -> project_name -> store_request.
store_request.create(State, Env, Name) :=
    P is project.new_id(State, replica(Env)),
    B is project.branch_id(State, replica(Env)),
    Counted is alloc.advance(State, replica(Env), 2),
    S1 is project.created_state(State, Env, Name),
    Rev is project.baseline(S1, P, B, Env),
    Hash is revision.object_hash(Rev),
    Ref is RevisionRef(revision.id_of(Hash), Hash),
    R is project_root.registry(S1, P),
    ProjectBody is project.body_bytes(S1, P),
    Create(store_location.scratch(P), Pack(), P, issued_at(Env),
           [ Object(project_root.object_hash(R), object.bytes(1, project_root.bytes(R))),
             Object(hash_object(ProjectBody), ProjectBody),
             Object(Hash, object.bytes(16, revision.bytes(Rev))),
             RefUpdate(RefUpdate(B, Some(Ref), None(), Create())),
             Checkpoint(CheckpointRecord(Save(), P, map.singleton(B, Ref), map.empty(), None(), None(), None(), issued_at(Env))) ],
           Append(P, Some(revision.id_of(Hash)))).
```

```noema gen.ProjectNew
def gen.ProjectNew :: u64 -> u64 -> project_command.
gen.ProjectNew(Seed, Case) := New(project_name.of_index(rand.range(Seed, Case, 1, 99999))).
```

### cmd:project.open — Open a stored project

- **Satisfies:** REQ-PER-051, REQ-PER-028
- **Gating:** REQ-PER-028, REQ-PER-029, REQ-PER-051
- **Effects:** eff:Store
- **Limits:** limit.per_projects_per_state_max, limit.per_wait_lock_ms_max
- **Payload:** `{ location: StoreLocation, mode: OpenMode, wait_lock_ms: u32 }`. `wait_lock_ms` ≤ `limit.per_wait_lock_ms_max`.
- **Result:** `()` when the pipeline starts. The completion is announced as `evt:project.opened` or
  `evt:project.open_failed` (`_interfaces.md`, Owned events, through `Effect::Emit`). The project is inserted into `open_projects` only by the
  transition that applies the `History` step, immediately before it emits `evt:project.opened` (rule S20 of `state-model.md`); a failed open
  inserts nothing.
- **Errors:** `err:validate.wait_lock_ms_too_large`, `err:project.limit_exceeded`, `err:project.opening` (the same location is already being opened in this session), `err:project.already_open` (the location is bound to an open project), `err:store.location_invalid` (the location kind is not supported by the adapter), `err:store.not_found`, `err:store.locked` (another writer holds the lock), `err:store.corrupt` (the pack or an object is damaged).
- **Announced errors:** in `evt:project.open_failed`, never returned by the call: `err:store.unsupported_format`, `err:project.already_open` (the id in the file is open under another location), `err:platform.file_handle_expired` (a `BrowserHandle` token the adapter does not hold; `store-requests-io.md` §3).
- **Undo:** `NoEntry`.
- **Surfaces:** menu File > Open project; MCP `project_open`; CLI `eidovra-headless --project <path>` (automation/cli.md §2).
[checks: AC-PER-051.2, AC-PER-051.3, AC-PER-051.4, AC-PER-051.5]

Algorithm: the command records the location in `StoreBinding.opening` and emits `Store(Open { location, mode,
wait_lock_ms, purpose: OpenStep { Scan } })`. Steps `Heads`, `Roots`, `Documents` and `History` follow (`store-api.md` §4).
The open is the same in `ReadWrite` and `ReadOnly` mode, except that a `ReadOnly` open never writes. The documents that
were open at the latest `Save` checkpoint are opened again, each on the branch recorded in `open_documents`, with an
empty undo cursor rebuilt by `history-undo.md` §6. When the scan reports `TailState::UncommittedTruncated`, the writer
reports `store.tail_truncated` as a diagnostic. `recovery_pending` is set when the restored heads differ from the save
heads (`autosave-recovery.md` §4). [checks: AC-PER-051.6, AC-PER-051.7, AC-PER-051.8, AC-PER-051.9, AC-PER-051.10]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `wait_lock_ms > limit.per_wait_lock_ms_max` | `err:validate.wait_lock_ms_too_large` | `REQ-PER-051` |
| 2 | `set.has(opening(session(State)), Location)` | `err:project.opening` | `REQ-PER-051` |
| 3 | `bound_open(State, Location)` | `err:project.already_open` | `REQ-PER-051` |
| 4 | `\+ store.kind_supported(Location)` | `err:store.location_invalid` | `REQ-PER-051` |
| 5 | `map.len(projects(State)) >= limit.per_projects_per_state_max` | `err:project.limit_exceeded` | `REQ-PER-051` |
| 6 | `store.reports(store.not_found, Location)` | `err:store.not_found` | `REQ-PER-051` |
| 7 | `store.reports(store.locked, Location)` | `err:store.locked` | `REQ-PER-051`, `REQ-PER-022` |
| 8 | `store.reports(store.corrupt, Location)` | `err:store.corrupt` | `REQ-PER-029` |
| 9 | `true` | `ok(open.started(State, Location), none(), [Store(open(Location))])` | `REQ-PER-051`, `REQ-PER-028` |

The rows follow the order of the `Errors` field (rule 7 of section 1), with the payload check of `wait_lock_ms` first: a value above `limit.per_wait_lock_ms_max` (60,000) is refused before any lookup. `opening(session(S))` is the set of locations recorded in `StoreBinding.opening`. `bound_open(S, L)` holds when a project of `open_projects(session(S))` is bound to `L`. `store.kind_supported(L)` holds when the adapter supports the kind of `L` (`store-api.md` section 2). `open.started(S, L)` is `S` with `L` recorded in `StoreBinding.opening`, the first step of the algorithm. `Store(open(Location))` is the `Open` request with `Location` flattened to its path or token text (D12).

### cmd:project.save — Save the project

- **Satisfies:** REQ-PER-052
- **Gating:** REQ-PER-025, REQ-PER-051, REQ-PER-052
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project> }`.
- **Result:** `()`. `saved_heads` of the binding and each open document's `saved_at` are set to the current heads when the
  save batch is durable.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:project.no_location` (the project has no
  file: use save-as), `err:store.read_only`, `err:project.degraded`.
- **Undo:** `NoEntry`. Saving does not clear history (H8).
- **Surfaces:** menu File > Save; shortcut `Mod+S`; MCP `project_save`; CLI `eidovra-headless project save`.
[checks: AC-PER-052.2, AC-PER-052.3, AC-PER-052.4]

Algorithm: emit `Store(Append { location, sync: Flushed, records: [Checkpoint(Save { heads, open_documents, at = issued_at })],
purpose: Save })`. The saved heads are not set in the transition; they are set by the `Save` handler when the append is
durable (`store-api.md` §3). A failing `Save` result degrades the project and leaves `saved_heads` as they were. [checks: AC-PER-052.5, AC-PER-052.6, AC-PER-052.7]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-052` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-052` |
| 3 | `\+ binding.has_location(State, Project)` | `err:project.no_location` | `REQ-PER-052` |
| 4 | `binding.read_only(State, Project)` | `err:store.read_only` | `REQ-PER-051` |
| 5 | `binding.degraded(State, Project)` | `err:project.degraded` | `REQ-PER-052` |
| 6 | `true` | `ok(State, none(), [Store(append_save(Project))])` | `REQ-PER-052`, `REQ-PER-025` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `binding.has_location(S, P)`, `binding.read_only(S, P)` and `binding.degraded(S, P)` hold when the `StoreBinding` of `P` has a file location, was opened read-only, or is degraded (`layouts.md` section 5). `Store(append_save(Project))` is the `Append` of the `Save` checkpoint with the heads and open documents of `P` flattened to their ids (D12). The state is unchanged: `saved_heads` are set by the `Save` handler when the append is durable (`store-api.md` section 3).

### cmd:project.save_as — Write the project to a new location

- **Satisfies:** REQ-PER-052, REQ-PER-053
- **Gating:** REQ-PER-022, REQ-PER-029, REQ-PER-052, REQ-PER-053
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project>, location: StoreLocation, layout: StoreLayout, force: bool }`.
- **Result:** `()`. On completion the binding is rebound to `location` and `layout`, the pending batch is cleared, and the
  project is no longer degraded.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:project.target_exists` (unless `force`),
  `err:store.corrupt` (source damaged), `err:store.location_invalid`, and three codes that the
  browser host can return (`store-api.md` §6):
  - `err:store.locked`: the target is held by another tab or process that has the writer lock (`layouts.md` §4); with
    `force` the replace still needs the lock. Nothing is written, the binding and `saved_heads` are unchanged, the source
    store is unchanged.
  - `err:platform.storage_quota_exceeded` (PLAT, `platforms/errors.md`): the estimated remaining quota is below the size of
    the batch (`platforms/browser-host.md` §5). It is returned before any byte of the batch is written; the binding and
    `saved_heads` are unchanged, the project keeps its pending batch, and the same command succeeds after the quota is raised.
  - `err:platform.storage_unavailable` (PLAT): the origin-private store is denied (for example in a private browsing mode that
    rejects `navigator.storage.getDirectory()`). Nothing is written, the binding and `saved_heads` are unchanged, and the host
    offers download-on-save as a separate `StoreLocation::Download` (`store-api.md` §2), never as a silent fallback.
- **Announced errors:** in the failure event of the command, never returned by the call: `err:store.write_failed` (the copy or the save batch failed; `store-api.md` section 3).
- **Undo:** `NoEntry`.
- **Surfaces:** menu File > Save as; MCP `project_save_as`; CLI `eidovra-headless project save-as <path>`.
[checks: AC-PER-053.2, AC-PER-053.3, AC-PER-053.4, AC-PER-053.5, AC-PER-053.6, AC-PER-053.7]

Algorithm (ADR-0865): emit `Store(CopyClosure { location: source, roots, extra_records: pending, target: location, layout,
purpose: SaveAs { target } })`, where `roots` are the hashes listed in `store-api.md` §2 and `extra_records` are the
records of the pending batch (empty when the project is not degraded). When the copy is durable, the `SaveAs` handler
rebinds the project and emits `Append(Save)` to the new location, so the new store records the saved heads. The original
store is not modified. [checks: AC-PER-053.8, AC-PER-053.9, AC-PER-053.10]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-052` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-052` |
| 3 | `binding.target_exists(Location) and Force == false` | `err:project.target_exists` | `REQ-PER-053` |
| 4 | `store.reports(store.corrupt, Project)` | `err:store.corrupt` | `REQ-PER-029` |
| 5 | `\+ store.kind_supported(Location)` | `err:store.location_invalid` | `REQ-PER-053` |
| 6 | `store.reports(store.locked, Location)` | `err:store.locked` | `REQ-PER-022` |
| 7 | `store.reports(platform.storage_quota_exceeded, Location)` | `err:platform.storage_quota_exceeded` | `REQ-PER-029` |
| 8 | `store.reports(platform.storage_unavailable, Location)` | `err:platform.storage_unavailable` | `REQ-PER-029` |
| 9 | `true` | `ok(State, none(), [Store(copy_closure(Project))])` | `REQ-PER-053`, `ADR-0865` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `binding.target_exists(L)` holds when a store already exists at `L`. `store.reports(C, T)` is the adapter report of rule 8 of section 1. `store.kind_supported(L)` is as in `cmd:project.open`. `Store(copy_closure(Project))` is the `CopyClosure` request with the roots of `store-api.md` section 2 flattened to the project id (D12). The state is unchanged: the binding is rebound when the copy is durable, by the `SaveAs` handler.

### cmd:project.export — Copy without rebinding

- **Satisfies:** REQ-PER-054
- **Gating:** REQ-PER-029, REQ-PER-054
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project>, location: StoreLayoutTarget }`.
- **Result:** `()`. The export is a complete store at the target; the binding is unchanged; no checkpoint is written.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:project.target_exists`,
  `err:store.location_invalid`.
- **Announced errors:** in the failure event of the command, never returned by the call: `err:store.write_failed` (the export write failed; `store-api.md` section 3).
- **Undo:** `NoEntry`.
- **Surfaces:** menu File > Export project; MCP `project_export`; CLI `eidovra-headless project export`. Export of content for
  engines is EXP's and is not this command (EXP `export/` owns compiled exports).
[checks: PC-C3-80, PC-C3-81, AC-PER-054.2, AC-PER-054.3, AC-PER-054.4]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-054` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-054` |
| 3 | `binding.target_exists(Location)` | `err:project.target_exists` | `REQ-PER-054` |
| 4 | `\+ store.kind_supported(Location)` | `err:store.location_invalid` | `REQ-PER-054` |
| 5 | `true` | `ok(State, none(), [Store(export(Project))])` | `REQ-PER-054` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `Target` is the `StoreLayoutTarget` of the payload. `binding.target_exists(T)` and `store.reports(C, T)` are as in `cmd:project.save_as`. `Store(export(Project))` is the export request of `store-api.md` section 2 flattened to the project id (D12). The binding, the heads and the saved state are unchanged, and no checkpoint is written.

### cmd:project.import — Import a stored project as a new project

- **Satisfies:** REQ-PER-055
- **Gating:** REQ-PER-051, REQ-PER-055
- **Effects:** eff:Store
- **Limits:** limit.per_projects_per_state_max
- **Payload:** `{ source: StoreLocation, mode: ImportMode }`.
- **Result:** `()` when the pipeline starts. Completion is announced as `evt:project.opened` with the new id,
  or as `evt:project.open_failed` (`_interfaces.md`, Owned events, through `Effect::Emit`), the same two events as
  `cmd:project.open`; the new project is inserted into `open_projects` by the transition that applies the `History` step, as for `cmd:project.open`. Algorithm and id rules: `import-export.md`. The copy is written to the scratch store of `import-export.md`
  §2.1; the project is unsaved until `project.save_as`.
- **Errors:** `err:project.limit_exceeded`, `err:store.location_invalid`.
- **Announced errors:** in `evt:project.open_failed`, never returned by the call, the same events as `cmd:project.open`: `err:validate.import_invalid` (DATA), `err:store.corrupt`, `err:store.unsupported_format`, `err:store.source_too_large`, `err:platform.file_handle_expired` (a `BrowserHandle` source whose token the adapter does not hold; `store-requests-io.md` §3), `err:store.locked` (the source is an `Opfs` store whose file another tab holds under an exclusive access handle; nothing is read or written, and the source is unchanged) and `err:platform.storage_quota_exceeded` (the copy into the scratch store of `import-export.md` §2.1 does not fit the estimated remaining quota; no project is created and the source is unchanged). Details kept from the earlier text: the browser refuses the read-only read of an `Opfs` source held by another tab (`layouts.md` §4), and a native source or a `BrowserHandle` pick never returns `err:store.locked`, because a read-only open takes no lock; `err:platform.storage_quota_exceeded` (PLAT) is returned before any byte of the batch is written and the scratch store is not created.
- **Undo:** `Baseline` for each imported document.
- **Surfaces:** menu File > Import project; MCP `project_import`; CLI `eidovra-headless project import <path>`.
[checks: PC-C3-82, PC-C3-83, AC-PER-055.2, AC-PER-055.3, AC-PER-055.4, AC-PER-055.5, AC-PER-055.6]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `map.len(projects(State)) >= limit.per_projects_per_state_max` | `err:project.limit_exceeded` | `REQ-PER-055` |
| 2 | `\+ store.kind_supported(Source)` | `err:store.location_invalid` | `REQ-PER-055` |
| 3 | `true` | `ok(State, none(), [Store(copy_to_scratch(Source))])` | `REQ-PER-055`, `REQ-PER-051` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `store.kind_supported(S)` is as in `cmd:project.open`. `Store(copy_to_scratch(Source))` is the copy of `import-export.md` section 2.1 with the source location flattened to its path or token text (D12). The state is unchanged: the new project enters `open_projects` only when the `History` step is applied.

### cmd:project.close — Close a project

- **Satisfies:** REQ-PER-056
- **Gating:** REQ-PER-056
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project>, discard_scratch: bool, confirmed: bool }` (ADR-0869: no `force` flag).
- **Result:** `()`. The transition of this command removes the project from `open_projects` (rule S20 of `state-model.md`: no member of `open_projects` is left without its `ProjectState.projects` entry and no document of the project stays in `documents`); its open documents are closed (their `active` entries are removed too, rule S23 of `state-model.md`); its bindings are removed.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:project.unsaved_changes` (details `documents`,
  when a document is dirty and `confirmed` is false), `err:store.confirmation_required` (when `discard_scratch` is true and
  `confirmed` is false), `err:project.in_use` (an agent session is open on the project; close the session first).
- **Undo:** `NoEntry`.
- **Surfaces:** menu File > Close project; MCP `project_close`; CLI `eidovra-headless project close <path>` (headless: closes the
  project's store after its last command).
[checks: PC-C3-84, AC-PER-056.3, AC-PER-056.4, AC-PER-056.5]

Algorithm: dirty documents are those whose checked-out head differs from `saved_at`. Without `confirmed`, any dirty document
refuses the close. With `confirmed`, each dirty head is first reset to its saved head (a `RefUpdate` of reason `Recovery`
in an `Append` batch, as `project.discard_recovery` does), and undo stacks are dropped. The command then emits
`Store(Sync { location, purpose: Close })` followed by `Store(Close { location, purpose: Close })`: the sync is first, so
the loss bound of `autosave-recovery.md` §3 holds at close. With `discard_scratch` it also emits `Store(Delete)` of the
scratch location. A closed project with a scratch store and no discard keeps its scratch for recovery (`layouts.md` §3.4). Closing the project closes its
documents without retaining them: every `ClosedDocumentRecord` of the project and its cursor in `closed_undo` is removed (`closed-documents.md` rule 3). [checks: AC-PER-056.6, AC-PER-056.7, AC-PER-056.8, AC-PER-056.9]

**Shell close paths (ADR-0869, REQ-PER-056).** No PER command has a `force` flag, and no other path discards unsaved work. A shell
action that quits, closes a window or closes a project with a dirty document runs one of two paths only. The first is the
refusal: the close is issued without `confirmed`, returns `err:project.unsaved_changes` or `err:document.unsaved_changes`, and the
shell shows its confirmation dialog. The second is the discard: after the user chooses Discard in that dialog, the shell issues the
same close with `confirmed: true` (a Human-trust actor, §1 rule 3), and the persistence rule of REQ-PER-056 applies. The shell
cites ADR-0869 and REQ-PER-056 for both paths and defines no third path. This holds for every panel and menu that closes one
document (for example Project Explorer Close and Discard): each issues `cmd:document.close { document, confirmed }`, with
`confirmed` absent or false for the refusal path and `true` only for Discard after the dialog, and none sends a `force` field. [checks: AC-PER-056.10, AC-PER-056.11, AC-PER-056.12, AC-PER-056.13, AC-PER-056.14]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-056` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-056` |
| 3 | `has_dirty(State, Project) and Confirmed == false` | `err:project.unsaved_changes` | `AC-PER-056.1` |
| 4 | `DiscardScratch == true and Confirmed == false` | `err:store.confirmation_required` | `REQ-PER-056`, `ADR-0869` |
| 5 | `agent_session_open(State, Project)` | `err:project.in_use` | `REQ-PER-056` |
| 6 | `Confirmed == true and has_dirty(State, Project) and DiscardScratch == true` | `ok(project.closed_state(State, Project), none(), [Store(reset_recovery(Project)), Store(sync(Project)), Store(close(Project)), Store(delete_scratch(Project))])` | `AC-PER-056.2`, `REQ-PER-056`, `ADR-0869` |
| 7 | `Confirmed == true and has_dirty(State, Project)` | `ok(project.closed_state(State, Project), none(), [Store(reset_recovery(Project)), Store(sync(Project)), Store(close(Project))])` | `AC-PER-056.2`, `REQ-PER-056` |
| 8 | `DiscardScratch == true` | `ok(project.closed_state(State, Project), none(), [Store(sync(Project)), Store(close(Project)), Store(delete_scratch(Project))])` | `AC-PER-056.1`, `REQ-PER-056` |
| 9 | `true` | `ok(project.closed_state(State, Project), none(), [Store(sync(Project)), Store(close(Project))])` | `AC-PER-056.1`, `REQ-PER-056` |

The rows follow the order of the `Errors` field (rule 7 of section 1), and the effects follow the order of the algorithm: the reset of the dirty heads first, then the `Sync` before the `Close`, then the deletion of the scratch store. `has_dirty(S, P)` holds when an open document of `P` has a checked-out head different from its `saved_at` head. `agent_session_open(S, P)` holds when an agent session is open on `P`. `project.closed_state(S, P)` removes `P` from `open_projects`, closes its documents without retaining them (`closed-documents.md` rule 3), removes its bindings, and drops the undo stacks of the reset documents. Each `Store(...)` is the request of the same name in `store-api.md` section 2, with its project id flattened (D12).

### cmd:project.compact — Rewrite the store

- **Satisfies:** REQ-PER-057
- **Gating:** REQ-PER-051, REQ-PER-057
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project> }`.
- **Result:** `()`. Completion reports the bytes before and after.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:store.read_only`,
  `err:store.compaction_unsupported`, `err:project.degraded`.
- **Announced errors:** in the failure event of the command, never returned by the call: `err:store.compaction_failed` (the rewrite failed before the replacement; the old generation is kept; `store-api.md` section 3).
- **Undo:** `NoEntry`.
- **Surfaces:** menu File > Clean up storage; MCP `project_compact`; CLI `eidovra-headless project compact`.
[checks: PC-C3-85, AC-PER-057.2, AC-PER-057.3, AC-PER-057.4]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-057` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-057` |
| 3 | `binding.read_only(State, Project)` | `err:store.read_only` | `REQ-PER-051` |
| 4 | `store.reports(store.compaction_unsupported, Project)` | `err:store.compaction_unsupported` | `REQ-PER-057` |
| 5 | `binding.degraded(State, Project)` | `err:project.degraded` | `REQ-PER-057` |
| 6 | `true` | `ok(State, none(), [Store(compact(Project))])` | `REQ-PER-057` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `binding.read_only` and `binding.degraded` are as in `cmd:project.save`. `store.reports(C, P)` is the adapter report of rule 8 of section 1. `Store(compact(Project))` is the rewrite of `pack-format.md` section 6 flattened to the project id (D12). The completion reports the bytes before and after, and the state is unchanged.

### cmd:project.discard_recovery — Discard unsaved recovered work

- **Satisfies:** REQ-PER-058
- **Gating:** REQ-PER-056, REQ-PER-058
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project>, confirmed: bool }`.
- **Result:** `()`. Every branch head is reset to the head recorded by the latest `Save` checkpoint (`RefUpdate` reason
  `Recovery`). A branch that is not in the save heads is reset to its `base` revision, the revision it was created from
  (`revisions-branches.md` §4), so that every branch keeps a head. A document created after the save has no save head, and its `main`
  branch has no `base` (`revisions-branches.md` §5). That document is removed instead: its document entry, its branches and its
  registry entry leave the project in one `Registry` revision on the `project` branch (`undoable = false`, ADR-0866 clause 3).
  Undo stacks are cleared. Apart from that one registry revision, no revision is created.
- **Errors:** `err:project.no_recovery` (the project has no pending recovery), `err:store.confirmation_required`.
- **Undo:** `NoEntry`. Discarding is final: the discarded revisions remain in the store until compaction.
- **Surfaces:** dialog after recovery; MCP `project_discard_recovery`; CLI `eidovra-headless project discard-recovery`.
[checks: PC-C3-86, AC-PER-058.2, AC-PER-058.3, AC-PER-058.4, AC-PER-058.1]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ recovery_pending(session(State), Project)` | `err:project.no_recovery` | `REQ-PER-058` |
| 2 | `Confirmed == false` | `err:store.confirmation_required` | `REQ-PER-058`, `ADR-0869` |
| 3 | `true` | `ok(project.discarded_state(State, Project), none(), [Store(append_recovery(Project))])` | `REQ-PER-058` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `recovery_pending(S, P)` is the `recovery_pending` flag of the `AutosaveState` of `P` (`autosave-recovery.md` section 4). `project.discarded_state(S, P)` resets every head to its save head, or to the `base` of a branch created after the save, removes a document created after the save with its branches and registry entry, and clears the undo stacks. `Store(append_recovery(Project))` is the `Append` batch of the `RefUpdate` records of reason `Recovery`, with the project id flattened (D12).

## 3. document.*

### type:DocumentCommand — Payload enum of the document namespace

- **Owner:** PER

```rust
pub enum DocumentCommand {
    Create { project: Id<Project>, name: DocumentName, kind: DocumentKind, description: String },
    Open { project: Id<Project>, document: Id<Document> },
    Close { document: Id<Document>, confirmed: bool },
    Activate { document: Id<Document> },
    Revert { document: Id<Document>, confirmed: bool },
    Rename { document: Id<Document>, name: DocumentName },
    SetKind { document: Id<Document>, kind: DocumentKind },
    SetDescription { document: Id<Document>, description: String },
    Delete { document: Id<Document>, confirmed: bool },
}
```

### cmd:document.create — Create a document

- **Satisfies:** REQ-PER-059, REQ-PER-032
- **Gating:** REQ-DATA-010, REQ-PER-030, REQ-PER-032, REQ-PER-040, REQ-PER-059
- **Effects:** none
- **Limits:** limit.per_documents_per_project_max, limit.per_open_documents_max, limit.per_doc_description_bytes_max
- **Payload:** `{ project: Id<Project>, name: DocumentName, kind: DocumentKind, description: String }`. `description` ≤ `MAX_DOC_DESCRIPTION_BYTES` (DATA limits); a description that breaks the limit or its NFC and control-character rules is `err:validate.invalid_name` with field `description` (listed below).
- **Result:** `DocumentCreated { document: Id<Document> }` (type in section 4.1). The document is added to the project, its `main` branch is created, and it is
  opened in the session with branch `main`. It does not change `SessionState.active_document`: the shell issues
  `cmd:document.activate` for the new tab (ADR-0022 item 4).
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:document.limit_exceeded` (details `limit` =
  `MAX_DOCUMENTS_PER_PROJECT` = 1024), `err:document.too_many_open` (details `limit` = 64),
  `err:validate.invalid_name`, `err:validate.id_exhausted`.
- **Undo:** `Baseline`.
- **Surfaces:** menu File > New document; MCP `document_create`; CLI `eidovra-headless document create`.
[checks: PC-C3-87, PC-C3-88, AC-PER-059.5, AC-PER-059.6, AC-PER-059.7, AC-PER-059.3]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-059` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-059` |
| 3 | `map.len(documents_of(State, Project)) >= limit.per_documents_per_project_max` | `err:document.limit_exceeded` | `INV-DATA-031` |
| 4 | `map.len(documents(session(State))) >= limit.per_open_documents_max` | `err:document.too_many_open` | `AC-PER-059.1` |
| 5 | `(\+ document_name.valid(Name)) or str.byte_len(Description) > limit.per_doc_description_bytes_max or (\+ str.is_nfc(Description)) or str.has_control(Description)` | `err:validate.invalid_name` | `AC-PER-059.3`, `REQ-DATA-010` |
| 6 | `alloc.exhausted(State, Replica, 2)` | `err:validate.id_exhausted` | `REQ-DATA-004` |
| 7 | `true` | `ok(document.created_state(State, Envelope, Project, Name, Kind, Description), DocumentCreated(document.new_id(State, Replica)), [])` | `REQ-PER-059`, `REQ-PER-032` |

The rows follow the order of the `Errors` field (rule 7 of section 1), and the two project rows are the project gate of rule 1, which runs before dispatch. `documents_of(S, P)` is the map of the documents of `P` in the registry; an absent project has no documents and an empty registry. `documents(session(S))` is the map of open documents of the session. `document_name.valid(N)` is the DATA name grammar of `project-document.md` for a `DocumentName`. `str.is_nfc(D)` and `str.has_control(D)` (a control character other than U+000A) are the rules of the description field of `DocumentMetadata` in `project-document.md`; `str.byte_len(D)` is its length in bytes. `alloc.exhausted` is as in `cmd:project.new`. `document.new_id(S, R)` is the id allocated by `alloc_authored`. `document.created_state(S, E, P, N, K, D)` adds the document to `P` with its `main` branch and its `Baseline` revision, and opens it in the session on branch `main` without changing `active_document` (ADR-0022 item 4); `E` is the command envelope, whose replica, actor and `issued_at` give the ids, the `created_by` and the `created_at` and `modified_at` of the document (`DocumentMetadata`, `project-document.md` section 2.3). `DocumentCreated(D)` is the Result `{ document: D }`.

```noema document.created_state
def document.new_id :: app_state -> replica_id -> id(document).
document.new_id(State, Replica) := Id(replica_id.value(Replica), alloc.counter(project(State), Replica)).

def document.branch_id :: app_state -> replica_id -> id(branch).
document.branch_id(State, Replica) := Id(replica_id.value(Replica), alloc.counter(project(State), Replica) + 1).

def documents_of :: app_state -> id(project) -> map(id(document), document).
documents_of(State, P) :=
    case(project.lookup(State, P), [ None() => map.empty(), Some(Pr) => documents(Pr) ]).

def project.has_document :: id(document) -> project -> bool.
project.has_document(D, Pr) := map.has(documents(Pr), D).

def document_exists :: app_state -> id(document) -> bool.
document_exists(State, D) := array.any(map.values(projects(project(State))), project.has_document(D)).

def project.with_documents :: project -> map(id(document), document) -> project.
project.with_documents(Pr, Value) :=
    Project(id(Pr), name(Pr), Value, libraries(Pr), art_direction(Pr), export_profiles(Pr), created_at(Pr), fx_presets(Pr), bitmap_fonts(Pr), reference_boards(Pr), dither_tiles(Pr), hw_profiles(Pr), library_catalog(Pr), export_pipelines(Pr), export_naming(Pr), atlas_sets(Pr), engine_sync_targets(Pr)).

def document.new_record :: id(document) -> document_kind -> document_name -> str -> actor_id -> timestamp -> document.
document.new_record(D, Kind, Name, Description, Actor, Now) :=
    Document(D, Kind, map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(), map.empty(),
             None(), map.empty(), DocumentMetadata(Name, Description, Now, Now, Actor), map.empty(), map.empty(), map.empty(), map.empty(), map.empty()).

def document.main_branch :: id(project) -> id(document) -> timestamp -> branch_def.
document.main_branch(P, D, Now) := BranchDef(BranchName("main"), P, Some(D), None(), None(), Now).

def project.def_is_registry_of :: branch_def -> id(project) -> bool.
project.def_is_registry_of(Def, P) :=
    case(Def, [BranchDef(_, Pr, Doc, _, _, _) => Pr == P and option.is_none(Doc)]).

def project.is_registry_branch_of :: app_state -> id(project) -> id(branch) -> bool.
project.is_registry_branch_of(State, P, B) :=
    case(map.find(defs(branches(project(State))), B), [ None() => false, Some(Def) => project.def_is_registry_of(Def, P) ]).

def project.registry_branch :: app_state -> id(project) -> id(branch).
project.registry_branch(State, P) :=
    array.at(array.filter(project.is_registry_branch_of(State, P), map.keys(defs(branches(project(State))))), 0).

def document.projects_after :: app_state -> id(project) -> id(document) -> document -> map(id(project), project).
document.projects_after(State, P, D, Doc) :=
    case(project.lookup(State, P), [
        None() => projects(project(State)),
        Some(Pr) => map.insert(projects(project(State)), P, project.with_documents(Pr, map.insert(documents(Pr), D, Doc))) ]).

def document.object_hash :: app_state -> id(project) -> document -> content_hash.
document.object_hash(S, P, Doc) := document_object.hash(S, P, Doc).

def document.baseline :: app_state -> app_state -> id(project) -> id(document) -> document -> id(branch) -> id(branch) -> option(revision_ref) -> command_envelope -> revision.
document.baseline(Before, After, P, D, Doc, Reg, M, Prev, Env) :=
    Revision(P, Baseline(), project_root.hash(Before, P), project_root.hash(After, P),
             array.sort([BranchMove(Reg, Prev), BranchMove(M, None())]), 
             case(Prev, [None() => [], Some(H) => [H]]), [],
             [EntityChange(Document(D), None(), Some(document.object_hash(After, P, Doc)))],
             CommandRecord(command.bytes(command(Env))), actor(Env), replica(Env), issued_at(Env),
             "document.create", "", None(), false).

def document.created_state :: app_state -> command_envelope -> id(project) -> document_name -> document_kind -> str -> app_state.
document.created_state(State, Env, P, Name, Kind, Description) :=
    D is document.new_id(State, replica(Env)),
    M is document.branch_id(State, replica(Env)),
    Reg is project.registry_branch(State, P),
    Prev is head_of(persistence(session(State)), Reg),
    Counted is alloc.advance(State, replica(Env), 2),
    Doc is document.new_record(D, Kind, Name, Description, actor(Env), issued_at(Env)),
    Ps is project_state.with_branches(
              project_state.with_projects(project(Counted), document.projects_after(Counted, P, D, Doc)),
              BranchTable(map.insert(defs(branches(project(Counted))), M, document.main_branch(P, D, issued_at(Env))))),
    S1 is app_state.with_project(Counted, Ps),
    Rev is document.baseline(State, S1, P, D, Doc, Reg, M, Prev, Env),
    Hash is revision.object_hash(Rev),
    Ref is RevisionRef(revision.id_of(Hash), Hash),
    S2 is app_state.with_session(S1, session_state.with_documents(session(S1),
              map.insert(documents(session(S1)), D, OpenDocument(D, M, Some(id(Ref)), document_view.initial())))),
    S3 is app_state.with_session(S2, session_state.with_persistence(session(S2),
              persistence_session.with_heads(persistence(session(S2)),
                  map.insert(map.insert(heads(persistence(session(S2))), Reg, Ref), M, Ref)))),
    app_state.with_session(S3, session_state.with_persistence(session(S3),
              persistence_session.with_revisions(persistence(session(S3)),
                  RevisionIndex(map.insert(revisions(revisions(persistence(session(S3)))), id(Ref), Rev),
                                documents(revisions(persistence(session(S3)))))))).

```

The kind-3 body is the `Document` value in the field order of `serialization.md` section 4.1, with the sprites held by reference
(`ObjectRef`, the content hash of the kind-20 object of each sprite, PER row S5) and the derived `outgoing` set last (`object-model.md` section 3.1).
Every other field is its derived encoder, or for an `OrdMap` the list of its pairs in key order, as `canon.encode.Project` states the rule in §2.5.
The derived `outgoing` set is the set of documents `H(a)` other than the document, over the assets and scenes `a` that the document names.

The assets and scenes a document names are those of the rows R17, R21, R33 and R35 of `data-model/references.md`, walked over the
content of the document (`document.named_assets`, `document.named_scenes`): the asset of every scene object placement of kind `Asset`
(R17), the asset of every member of kind `Asset` of every scatter rule of a scene (R33), the asset of the `content` of every object
override of a scene that has one of kind `Asset` (R35), and the assets and scenes of the `sources` of every export profile of the
document (R21). A placement or override of kind `Generated` and a light name no asset. `H(a)` is the document of the project that
holds `a` (`asset_locator.holder`, `asset_locator.scene_holder`): the one document whose `assets` (or `scenes`) has the key, which is
the answer of `locate` (`locate_scene`) over the `AssetLocator` of `data-model/project-document.md` §1.3, unique by INV-DATA-024. A
named asset or scene that no document holds is a dangling reference, which every row refuses (`Reject`), so it does not occur in a
stored document. `asset_locator.holder` and `asset_locator.scene_holder` are `None()` for such an asset or scene, which adds no outgoing edge.

```noema document_object.named
def document.no_ids :: array(id(asset)).
document.no_ids := [].

def document.content_asset :: object_content -> array(id(asset)).
document.content_asset(C) := case(C, [ Asset(R, _, _) => [asset(R)], Generated(_) => [] ]).

def document.add_object_assets :: array(id(asset)) -> scene_object -> array(id(asset)).
document.add_object_assets(Acc, O) :=
    case(kind(O), [ Placement(C) => array.concat(Acc, document.content_asset(C)), Light(_) => Acc, Group() => Acc, Nested(_, _) => Acc ]).

def document.add_member_assets :: array(id(asset)) -> member -> array(id(asset)).
document.add_member_assets(Acc, M) := array.concat(Acc, document.content_asset(content(M))).

def document.add_rule_assets :: array(id(asset)) -> scatter_rule -> array(id(asset)).
document.add_rule_assets(Acc, R) := array.fold(document.add_member_assets, Acc, members(R)).

def document.add_override_assets :: array(id(asset)) -> object_override -> array(id(asset)).
document.add_override_assets(Acc, V) :=
    case(content(V), [ None() => Acc, Some(C) => array.concat(Acc, document.content_asset(C)) ]).

def document.add_scene_assets :: array(id(asset)) -> scene -> array(id(asset)).
document.add_scene_assets(Acc, Sc) :=
    array.fold(document.add_override_assets,
               array.fold(document.add_rule_assets,
                          array.fold(document.add_object_assets, Acc, map.values(objects(Sc))),
                          map.values(scatter_rules(Sc))),
               map.values(overrides(Sc))).

def document.add_profile_assets :: array(id(asset)) -> export_profile -> array(id(asset)).
document.add_profile_assets(Acc, E) := array.concat(Acc, assets(sources(E))).

def document.add_profile_scenes :: array(id(scene)) -> export_profile -> array(id(scene)).
document.add_profile_scenes(Acc, E) := array.concat(Acc, scenes(sources(E))).

def document.named_assets :: document -> array(id(asset)).
document.named_assets(Doc) :=
    array.fold(document.add_profile_assets,
               array.fold(document.add_scene_assets, document.no_ids, map.values(scenes(Doc))),
               map.values(export_profiles(Doc))).

def document.named_scenes :: document -> array(id(scene)).
document.named_scenes(Doc) := array.fold(document.add_profile_scenes, document.no_ids, map.values(export_profiles(Doc))).

def asset_locator.first_step :: option(id(document)) -> id(document) -> option(id(document)).
asset_locator.first_step(Acc, D) := case(Acc, [ None() => Some(D), Some(First) => Some(First) ]).

def asset_locator.first :: array(id(document)) -> option(id(document)).
asset_locator.first(Ds) := array.fold(asset_locator.first_step, None(), Ds).

def asset_locator.holds_asset :: app_state -> id(project) -> id(asset) -> id(document) -> bool.
asset_locator.holds_asset(S, P, A, D) :=
    case(map.find(documents_of(S, P), D), [ None() => false, Some(Doc) => map.has(assets(Doc), A) ]).

def asset_locator.holds_scene :: app_state -> id(project) -> id(scene) -> id(document) -> bool.
asset_locator.holds_scene(S, P, Sc, D) :=
    case(map.find(documents_of(S, P), D), [ None() => false, Some(Doc) => map.has(scenes(Doc), Sc) ]).

def asset_locator.holder :: app_state -> id(project) -> id(asset) -> option(id(document)).
asset_locator.holder(S, P, A) :=
    asset_locator.first(array.filter(asset_locator.holds_asset(S, P, A), map.keys(documents_of(S, P)))).

def asset_locator.scene_holder :: app_state -> id(project) -> id(scene) -> option(id(document)).
asset_locator.scene_holder(S, P, Sc) :=
    asset_locator.first(array.filter(asset_locator.holds_scene(S, P, Sc), map.keys(documents_of(S, P)))).
```

```noema document_object.hash
def document_object.outgoing_add :: app_state -> id(project) -> id(document) -> set(id(document)) -> id(asset) -> set(id(document)).
document_object.outgoing_add(S, P, D, Acc, A) :=
    case(asset_locator.holder(S, P, A), [ None() => Acc, Some(H) => ( H == D -> Acc ; set.insert(Acc, H) ) ]).

def document_object.outgoing_scene_add :: app_state -> id(project) -> id(document) -> set(id(document)) -> id(scene) -> set(id(document)).
document_object.outgoing_scene_add(S, P, D, Acc, Sc) :=
    case(asset_locator.scene_holder(S, P, Sc), [ None() => Acc, Some(H) => ( H == D -> Acc ; set.insert(Acc, H) ) ]).

def document_object.outgoing :: app_state -> id(project) -> document -> set(id(document)).
document_object.outgoing(S, P, Doc) :=
    array.fold(document_object.outgoing_scene_add(S, P, id(Doc)),
               array.fold(document_object.outgoing_add(S, P, id(Doc)), set.empty(), document.named_assets(Doc)),
               document.named_scenes(Doc)).

def document_object.body :: app_state -> id(project) -> document -> array(u8).
document_object.body(S, P, Doc) :=
    case(Doc, [ Document(Did, Kind, Assets, Sprites, Gens, Scenes, Clips, Binds, Overs, Confs, Art, Exports, Meta, Lapses, Catalog, Lineages, Links, Kits) =>
        canon.join([ canon.id(Did), canon.encode.DocumentKind(Kind),
            canon.list(array.tabulate(map.size(Assets), K,
                canon.join([canon.id(array.at(map.keys(Assets), K)), canon.encode.Asset(array.at(map.values(Assets), K))]))),
            canon.list(array.tabulate(map.size(Sprites), K,
                canon.join([canon.id(array.at(map.keys(Sprites), K)), canon.hash(sprite.object_hash(array.at(map.values(Sprites), K)))]))),
            canon.list(array.tabulate(map.size(Gens), K,
                canon.join([canon.id(array.at(map.keys(Gens), K)), canon.encode.GeneratorInstance(array.at(map.values(Gens), K))]))),
            canon.list(array.tabulate(map.size(Scenes), K,
                canon.join([canon.id(array.at(map.keys(Scenes), K)), canon.encode.Scene(array.at(map.values(Scenes), K))]))),
            canon.list(array.tabulate(map.size(Clips), K,
                canon.join([canon.id(array.at(map.keys(Clips), K)), canon.encode.Clip(array.at(map.values(Clips), K))]))),
            canon.list(array.tabulate(map.size(Binds), K,
                canon.join([canon.id(array.at(map.keys(Binds), K)), canon.encode.RenderBinding(array.at(map.values(Binds), K))]))),
            canon.list(array.tabulate(map.size(Overs), K,
                canon.join([canon.id(array.at(map.keys(Overs), K)), canon.encode.OverrideLayer(array.at(map.values(Overs), K))]))),
            canon.list(array.tabulate(map.size(Confs), K,
                canon.join([canon.id(array.at(map.keys(Confs), K)), canon.encode.Conflict(array.at(map.values(Confs), K))]))),
            case(Art, [ None() => canon.varint(0), Some(A) => canon.join([canon.varint(1), canon.encode.ArtDirection(A)]) ]),
            canon.list(array.tabulate(map.size(Exports), K,
                canon.join([canon.id(array.at(map.keys(Exports), K)), canon.encode.ExportProfile(array.at(map.values(Exports), K))]))),
            canon.encode.DocumentMetadata(Meta),
            canon.list(array.map(canon.id, set.elements(document_object.outgoing(S, P, Doc)))),
            canon.tag_when(map.size(Lapses) > 0, 1,
                canon.list(array.tabulate(map.size(Lapses), K,
                    canon.join([ canon.id(array.at(map.keys(Lapses), K)), canon.encode.Timelapse(array.at(map.values(Lapses), K)) ])))),
            canon.tag_when(map.size(Catalog) > 0, 2,
                canon.list(array.tabulate(map.size(Catalog), K,
                    canon.join([ canon.encode.AnyId(array.at(map.keys(Catalog), K)), canon.encode.CatalogInfo(array.at(map.values(Catalog), K)) ])))),
            canon.tag_when(map.size(Lineages) > 0, 3,
                canon.list(array.tabulate(map.size(Lineages), K,
                    canon.join([ canon.id(array.at(map.keys(Lineages), K)), canon.encode.Lineage(array.at(map.values(Lineages), K)) ])))),
            canon.tag_when(map.size(Links) > 0, 4,
                canon.list(array.tabulate(map.size(Links), K,
                    canon.join([ canon.id(array.at(map.keys(Links), K)), canon.encode.ExternalLink(array.at(map.values(Links), K)) ])))),
            canon.tag_when(map.size(Kits) > 0, 5,
                canon.list(array.tabulate(map.size(Kits), K,
                    canon.join([ canon.id(array.at(map.keys(Kits), K)), canon.encode.TileKit(array.at(map.values(Kits), K)) ])))) ]) ]).

def document_object.hash :: app_state -> id(project) -> document -> content_hash.
document_object.hash(S, P, Doc) := hash_object(object.bytes(3, document_object.body(S, P, Doc))).
```


### cmd:document.open — Open a document of a project in the session

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-PER-035, REQ-PER-059, REQ-PER-109
- **Effects:** none
- **Limits:** limit.per_open_documents_max
- **Payload:** `{ project: Id<Project>, document: Id<Document> }`.
- **Result:** `()`. An `OpenDocument` with the checked-out branch of the last `Save` record for that document (its
  `open_documents` entry), or `main` when there is none, and an empty `UndoCursor` is added to `PersistenceSession.undo` under the document id. The document
  value is the head of that branch. It does not change `SessionState.active_document`; the shell issues
  `cmd:document.activate` after it (ADR-0022 item 4). It also sets `SessionState.active[D]` to `active.initial_for` of the head of the checked-out branch, read by `head_of` (`state-model.md` section 2.3, `active.ensure`), because the entry of a document that is not open is absent (ADR-1163, item 3; WG-6751 follow-up Q5).
- **Errors:** `err:document.not_found`, `err:document.already_open`, `err:document.too_many_open`, `err:validate.project_not_open`,
  `err:branch.not_resident` when the head is not loaded (`branch.load` then retry).
- **Undo:** `NoEntry`.
- **Surfaces:** tab open; MCP `document_open`; CLI `eidovra-headless --document <id>`.
[checks: PC-C3-89, AC-PER-059.8, AC-PER-059.9, AC-PER-059.10, AC-PER-059.11, AC-PER-059.12, PC-C3-93, AC-PER-059.23, AC-PER-059.3]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-059` |
| 2 | `\+ map.has(documents_of(State, Project), Document)` | `err:document.not_found` | `REQ-PER-059` |
| 3 | `open_document.exists(State, Document)` | `err:document.already_open` | `REQ-PER-059` |
| 4 | `map.len(documents(session(State))) >= limit.per_open_documents_max` | `err:document.too_many_open` | `AC-PER-059.1` |
| 5 | `\+ head_resident(State, Document)` | `err:branch.not_resident` | `REQ-PER-035` |
| 6 | `true` | `ok(document.opened_state(State, Project, Document), none(), [])` | `REQ-PER-059`, `REQ-PER-035` |

The first row is the project gate of rule 1, which runs before dispatch; the other rows follow the order of the `Errors` field (rule 7 of section 1). `documents_of(S, P)` and `documents(session(S))` are as in `cmd:document.create`. `head_resident(S, D)` holds when the head of the branch that opening checks out is loaded: the branch recorded by the last `Save` for `D`, or `main`. `document.opened_state(S, P, D)` adds an `OpenDocument` for `D` with that branch and an empty `UndoCursor` under the document id, and does not change `active_document`. It sets `active` to `active.ensure(S', D)`, where `S'` is the state with that `OpenDocument` added (`state-model.md` section 2.3; ADR-1163, item 3). No store request is emitted: the head is resident, so the open reads nothing.

### cmd:document.close — Close a document in the session

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-PER-059, REQ-PER-121
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ document: Id<Document>, confirmed: bool }` (ADR-0869: no `force` flag).
- **Result:** `()`. The `OpenDocument`, the resident values of its branches (except those of open agent sessions) and its entry of
  `SessionState.active` (ADR-1163, item 3; `state-model.md` rule S10) are removed. When the closed document is `SessionState.active_document`, the same transition sets `active_document` to `None` (rule S1 of ARCH `state-model.md`); a close of another document leaves it unchanged. With `confirmed`, a dirty checked-out head is first reset to its saved head (`RefUpdate` reason `Recovery`), as in
  `project.close`. The close then retains the document for reopening (`closed-documents.md`) only when the preference
  `files.closed_retention_min` (ASE) is greater than 0: it then appends one `ClosedDocumentRecord` (type of ASE,
  `editor/pixel-editor/parity-gaps/session-help.md` §2.1) to `SessionState::closed_documents` and moves the document's `UndoCursor`
  into the session of its project under the record's `serial`, so the undo stack is not dropped while the record exists. With
  `files.closed_retention_min` equal to 0 the close appends no record, drops the `UndoCursor` and creates no `closed_undo` entry
  (AC-PER-121.1).
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:document.unsaved_changes` (when the document is dirty
  and `confirmed` is false), `err:document.in_use` (an agent session holds a branch of the document).
- **Undo:** `NoEntry`.
- **Surfaces:** tab close; MCP `document_close`; CLI `eidovra-headless documents close <id>`.
[checks: PC-C3-90, AC-PER-059.13, AC-PER-059.14, AC-PER-059.15, AC-PER-059.16, AC-PER-059.17, AC-PER-059.18]

The retention of the closed document, its record and its undo cursor are specified in `closed-documents.md` (REQ-PER-121). `cmd:document.activate` and `cmd:document.revert` are defined in `commands-document-activate-revert.md`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-059` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 3 | `dirty(State, Document) and Confirmed == false` | `err:document.unsaved_changes` | `REQ-PER-059`, `ADR-0869` |
| 4 | `agent_holds(State, Document)` | `err:document.in_use` | `REQ-PER-059` |
| 5 | `dirty(State, Document)` | `ok(document.closed_state(State, Document), none(), [Store(reset_recovery(Document))])` | `REQ-PER-059`, `ADR-0869` |
| 6 | `true` | `ok(document.closed_state(State, Document), none(), [])` | `REQ-PER-121`, `REQ-PER-059` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `document_exists(S, D)` holds when `D` is a document of a project in `projects(S)`. `dirty(S, D)` holds when the checked-out head of `D` differs from its saved head. `agent_holds(S, D)` holds when an agent session holds a branch of `D`. `document.closed_state(S, D)` removes the `OpenDocument` of `D` and its resident values, except those of open agent sessions, removes the entry of `D` in `active` (rule S10 of `state-model.md`, ADR-1163), and clears `active_document` when it is `D` (rule S1 of `state-model.md`). It then retains the document only when the preference `files.closed_retention_min` is greater than 0: one `ClosedDocumentRecord` is appended and the undo cursor moves into the session under its serial; otherwise the cursor is dropped (REQ-PER-121, `closed-documents.md`). `Store(reset_recovery(Document))` is the `RefUpdate` of reason `Recovery` that resets the dirty head, written in an `Append` batch (D12).

### cmd:document.rename — Rename a document

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-DATA-010, REQ-PER-030, REQ-PER-040, REQ-PER-059
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, name: DocumentName }`.
- **Result:** `()`. The name changes and `modified_at` is set from `issued_at`; the id does not change (DATA REQ-DATA-010).
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:validate.invalid_name`.
- **Undo:** `Edit`.
- **Surfaces:** Document Properties dialog; MCP `document_rename`; CLI `eidovra-headless document rename`.
[checks: PC-C3-91, AC-PER-059.19, AC-PER-059.20]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-059` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 3 | `\+ document_name.valid(Name)` | `err:validate.invalid_name` | `REQ-DATA-010` |
| 4 | `true` | `ok(document.renamed_state(State, Document, Name), none(), [])` | `REQ-PER-040`, `REQ-PER-030` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `document_exists` and `document_name.valid` are as in `cmd:document.create` and `cmd:document.open`. `document.renamed_state(S, D, N)` sets the name of `D` to `N` and its `modified_at` to `issued_at`; the id does not change (DATA REQ-DATA-010). The transition appends the history entry of the `Edit` undo class (D12) (ADR-1171, decision D1).

### cmd:document.set_kind — Change the content hint

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-DATA-008, REQ-PER-030, REQ-PER-040, REQ-PER-059
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, kind: DocumentKind }`.
- **Result:** `()`. The hint changes; no validation depends on it (DATA REQ-DATA-008).
- **Errors:** `err:document.not_found`, `err:document.not_open`.
- **Undo:** `Edit`.
- **Surfaces:** Document Properties dialog; MCP `document_set_kind`; CLI `eidovra-headless document set-kind`.
[checks: PC-C3-92, AC-PER-059.21, AC-PER-059.22]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-059` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 3 | `true` | `ok(document.kind_set_state(State, Document, Kind), none(), [])` | `REQ-DATA-008`, `REQ-PER-040` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `document_exists(S, D)` is as in `cmd:document.close`. `document.kind_set_state(S, D, K)` sets the content hint of `D` to `K`; no validation depends on it (DATA REQ-DATA-008).

### cmd:document.set_description — Change the description

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-DATA-010, REQ-PER-030, REQ-PER-040, REQ-PER-059
- **Effects:** none
- **Limits:** limit.per_doc_description_bytes_max
- **Generator:** gen.DocumentSetDescription
- **Payload:** `{ document: Id<Document>, description: String }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:validate.invalid_name` (details `field` = `description`, `reason` = `too_long`, `not_nfc` or `control_character`; DATA `errors.md`, AC-PER-059.3).
- **Undo:** `Edit`.
- **Surfaces:** Document Properties dialog; MCP `document_set_description`; CLI `eidovra-headless document set-description`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-059` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 3 | `str.byte_len(Description) > limit.per_doc_description_bytes_max or (\+ str.is_nfc(Description)) or str.has_control(Description)` | `err:validate.invalid_name` | `AC-PER-059.3` |
| 4 | `true` | `ok(document.description_set_state(State, Document, Description), none(), [])` | `REQ-PER-059`, `REQ-PER-040` |

The rows follow the order of the `Errors` field (rule 7 of section 1). The refusal of row 3 carries the detail `field` = `description` and `reason` = `too_long`, `not_nfc` or `control_character` (DATA `errors.md`, AC-PER-059.3); the reason is the first of the three that holds, in that order. `str.is_nfc`, `str.has_control` and `str.byte_len` are as in `cmd:document.create`. `document.description_set_state(S, D, X)` sets the description of `D` to `X`.

`document.of_index(K)` is the id of the open document whose index in the session is `K`, and `description.of_length(N)` is the description of `N` bytes made of U+0061, which is NFC and holds no control character. The generated descriptions run from 0 to 4,097 bytes, so both the accepted and the refused lengths of AC-PER-059.3 are drawn.

```noema gen.DocumentSetDescription
def gen.DocumentSetDescription :: u64 -> u64 -> document_command.
gen.DocumentSetDescription(Seed, Case) := SetDescription(document.of_index(rand.range(Seed, Case, 1, 1024)), description.of_length(rand.range(seed.derive(Seed, "length"), Case, 0, 4097))).
```

### cmd:document.delete — Delete a document

- **Satisfies:** REQ-PER-060
- **Gating:** REQ-PER-030, REQ-PER-046, REQ-PER-060
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ document: Id<Document>, confirmed: bool }`.
- **Result:** `()`. The document is removed from the registry (a `Registry` revision on the `project` branch); its branches
  are deleted with it; its open session state is closed.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:store.confirmation_required`, `err:document.referenced`
  (details `referrers`: the documents whose `outgoing` set contains this document; computed by `dependencies-cache-gc.md`
  §1.2 through a `Referrers` round, so an unloaded project is first loaded by the boundary), `err:document.in_use` (an
  agent session holds a branch).
- **Asset rule.** Project-level references are in no document's `outgoing` set, so the referrer list alone is not enough.
  Before it removes the document, the transition applies the asset rule of `cmd:asset.delete` (DATA `commands-asset.md`,
  step 2: the rows R17, R21, R33 and R35 of DATA `references.md`, in that order) to each asset of the document, including
  the rows held by `Project::export_profiles`. A reference from any holder refuses the deletion with
  `err:document.referenced`; the detail `referrers` lists the holder documents and the detail `project_holders` lists the
  project-level rows (`R21`) that name an asset of the document, each empty when it does not apply.
- **Undo:** `Registry`: not undoable (`undoable = false`). Restoring a deleted document is `project.import` of its revision
  history, or `branch.checkout` of a branch of another document; both are explicit commands.
- **Surfaces:** Documents panel, Delete; MCP `document_delete`; CLI `eidovra-headless document delete`.
[checks: PC-C3-94, AC-PER-060.3, AC-PER-060.4, AC-PER-060.5]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-060` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-060` |
| 3 | `Confirmed == false` | `err:store.confirmation_required` | `REQ-PER-060`, `ADR-0869` |
| 4 | `asset_referenced(State, Document)` | `err:document.referenced` | `AC-PER-060.1`, `AC-PER-060.2` |
| 5 | `agent_holds(State, Document)` | `err:document.in_use` | `REQ-PER-060` |
| 6 | `true` | `ok(document.deleted_state(State, Document), none(), [])` | `REQ-PER-060`, `REQ-PER-046` |

The rows follow the order of the `Errors` field (rule 7 of section 1). `document_exists`, `documents` and `agent_holds` are as in `cmd:document.close`. `asset_referenced(S, D)` holds when `referrers(S, D)` is non-empty (the documents whose `outgoing` set contains `D`, `dependencies-cache-gc.md` section 1.2) or when a project-level row of the asset rule of `cmd:asset.delete` (DATA `references.md`, rows R17, R21, R33 and R35) names an asset of `D`, including the `Project::export_profiles` entries (R21). `document.deleted_state(S, D)` removes `D` from the registry with its branches and its open session state. `Store(registry_revision(Document))` is the `Registry` revision on the `project` branch (D12); it is not an undo entry.

## 4. Requirements

### REQ-PER-050 — Project creation

- **Statement:** `project.new` creates exactly one project with a fresh authored id, one baseline revision and one open entry, or fails with the code for the first failing check.
- **Priority:** must

#### AC-PER-050.1 — Creation

- **Criterion:** For 1,000 generated creations (including the 64th project and the 65th refused), the project count and `open_projects` grow by one, the new id is unused, and the refusals return `err:project.limit_exceeded` with no state change, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, project_create_case,
        (holds(map.len(projects(state(C))) < limit.per_projects_per_state_max)
            => (holds(project_count(after_new(C)) == project_count(state(C)) + 1
                    and open_projects_count(after_new(C)) == open_projects_count(state(C)) + 1
                    and (\+ map.has(projects(state(C)), project.new_id(state(C), replica(C)))))))
        & (holds(map.len(projects(state(C))) >= limit.per_projects_per_state_max)
            => (holds(cmd:project.new(C) == Err("project.limit_exceeded")) & (after_new(C) ~~ state(C))))).
evidence := sampled(gen.ProjectCreateCase, 1000).
```

#### AC-PER-050.2 — Id exhaustion refused

- **Criterion:** For each project creation case in which the replica counter cannot allocate the two authored ids (`alloc.exhausted(State, Replica, 2)`), with a valid project name and fewer than `limit.per_projects_per_state_max` projects, `project.new` returns `err:validate.id_exhausted`. Fails when such a case returns any other result or creates a project.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_new_case,
        holds(alloc.exhausted(state(C), replica(C), 2) and project_name.valid(new_name(C))
            and map.len(projects(state(C))) < limit.per_projects_per_state_max)
        => holds(cmd:project.new(C) == Err("validate.id_exhausted"))).
evidence := universal.
```

#### AC-PER-050.3 — Creation adds the project to both sets and creates its scratch store

- **Criterion:** After a `project.new` that succeeds, the new project is a key of `projects`, a member of `open_projects`, and a scratch store is created with the initial batch. Fails when either membership is missing or no scratch store is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("empty-session")].
do := [cmd("project.new", name("Scratch"))].
expect := [project_in_projects(field(result(1), "project")), project_in_open_projects(field(result(1), "project")), scratch_store_created(field(result(1), "project"), "initial_batch")].
```

#### AC-PER-050.4 — Creation creates no undo entry

- **Criterion:** A successful `project.new` adds no entry to the undo history, because its undo class is `Baseline`. Fails when the undo entry count after the command differs from the count before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("empty-session")].
do := [cmd("project.new", name("Scratch"))].
expect := [at(1, undo_entry_count()) == at(0, undo_entry_count())].
```

#### AC-PER-050.5 — Project id comes from the authored allocation and the limit is checked

- **Criterion:** `project.new` takes its project id from `alloc_authored` (DATA REQ-DATA-004) for the command's replica, and returns `err:project.limit_exceeded` when the state already holds `limit.per_projects_per_state_max` projects. Fails when the id differs from the `alloc_authored` allocation or a state at the limit does not return `err:project.limit_exceeded`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_new_case,
        holds(project.new_id(state(C), replica(C)) == alloc.authored_id(state(C), replica(C), project_kind()))
        & (holds(map.len(projects(state(C))) >= limit.per_projects_per_state_max)
            => holds(cmd:project.new(C) == Err("project.limit_exceeded")))).
evidence := universal.
```

#### AC-PER-050.6 — The empty project value and its branch are built with the listed fields

- **Criterion:** `project.new` builds the empty `Project` value with `name` equal to the command name, `created_at` equal to `issued_at`, empty libraries, the default art direction and empty export profiles, and builds the `project` branch definition of the new project. Fails when any of these fields or the branch definition differs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_new_case,
        holds(name(project.new_value(C)) == new_name(C)
            and created_at(project.new_value(C)) == issued_at(envelope(C))
            and libraries(project.new_value(C)) == libraries.empty()
            and art_direction(project.new_value(C)) == art_direction.initial()
            and export_profiles(project.new_value(C)) == map.empty())
        & holds(project.new_branch(project.new_id(state(C), replica(C)), issued_at(envelope(C)))
            == BranchDef(BranchName("project"), project.new_id(state(C), replica(C)), None(), None(), None(), issued_at(envelope(C))))).
evidence := universal.
```

#### AC-PER-050.7 — The creation baseline has the empty pre-root

- **Criterion:** The `Baseline` revision built by `project.new` has kind `Baseline` and `pre_root` equal to the empty project root hash of the new project. Fails when its kind is not `Baseline` or its `pre_root` is not `project_root.empty_hash` of the new project id.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_new_case,
        holds(kind(project.new_revision(C)) == Baseline()
            and pre_root(project.new_revision(C)) == project_root.empty_hash(project.new_id(state(C), replica(C))))).
evidence := universal.
```

#### AC-PER-050.8 — Creation emits the Create store request

- **Criterion:** A successful `project.new` inserts the project, adds it to `open_projects` and emits `Store(Create)` for its scratch location with purpose `Append`. Fails when that request is not emitted, or is emitted with another location or purpose.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("empty-session")].
do := [cmd("project.new", name("Scratch"))].
expect := [store_request_emitted(create(scratch_location(field(result(1), "project")), purpose("Append"))) == true].
```

#### AC-PER-050.9 — The project limit value

- **Criterion:** The limit `limit.per_projects_per_state_max` is 64 projects. Fails when its value in the limits table of this file is not 64.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.per_projects_per_state_max == 64).
evidence := concrete.
```

### REQ-PER-051 — Opening a stored project

- **Statement:** `project.open` completes only after the open pipeline, and a project opened read-only accepts no command that writes.
- **Priority:** must

#### AC-PER-051.1 — Read-only refusal

- **Criterion:** For 500 generated read-only opens, every write command returns `err:store.read_only` and no store effect is emitted, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, read_only_open)].
do := [each_write_command()].
expect := [every_write_result_is(Err("store.read_only")), store_effects_emitted() == array.empty()].
```

#### AC-PER-051.2 — Open returns unit and announces its completion

- **Criterion:** `project.open` returns `()` when its pipeline starts, and its completion is announced as `evt:project.opened` or `evt:project.open_failed`. Fails when the call returns an error, or the completion is announced by another event.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-project-location")].
do := [cmd("project.open", location("stored"), mode("ReadWrite"), wait_lock_ms(0))].
expect := [result(1) == Ok(unit()), completion_event() == "evt:project.opened" or completion_event() == "evt:project.open_failed"].
```

#### AC-PER-051.3 — Open inserts the project only at the History step

- **Criterion:** `project.open` inserts the project into `open_projects` only when the `History` step is applied, and a failed open inserts nothing. Fails when the project is a member of `open_projects` before the `History` step, or a failed open leaves any member added.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-project-location")].
do := [cmd("project.open", location("stored"), mode("ReadWrite"), wait_lock_ms(0)), apply_history_step_or_fail()].
expect := [at(1, project_in_open_projects(project_of_location("stored"))) == false, failed_open_inserts_nothing() == true].
```

#### AC-PER-051.4 — Opening a location already being opened

- **Criterion:** For a `project.open` whose `wait_lock_ms` is at most `limit.per_wait_lock_ms_max` and whose location is already recorded in `StoreBinding.opening` of this session, the result is `err:project.opening`. Fails when such a call returns any other result. The other codes of the `Errors` field are returned in the order of the decision table, each for a case that meets its condition and none of the earlier ones: `err:validate.wait_lock_ms_too_large` above `limit.per_wait_lock_ms_max`, `err:project.already_open` for a location bound to an open project, `err:store.location_invalid` for a kind the adapter does not support, `err:project.limit_exceeded` at `limit.per_projects_per_state_max` projects, and `err:store.not_found`, `err:store.locked`, `err:store.corrupt` as the adapter reports them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_open_case,
        (holds(wait_lock_ms(C) > limit.per_wait_lock_ms_max)
            => holds(cmd:project.open(C) == Err("validate.wait_lock_ms_too_large")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and set.has(opening(session(state(C))), location(C)))
            => holds(cmd:project.open(C) == Err("project.opening")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and (\+ set.has(opening(session(state(C))), location(C)))
                 and bound_open(state(C), location(C)))
            => holds(cmd:project.open(C) == Err("project.already_open")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and (\+ set.has(opening(session(state(C))), location(C)))
                 and (\+ bound_open(state(C), location(C)))
                 and (\+ store.kind_supported(location(C))))
            => holds(cmd:project.open(C) == Err("store.location_invalid")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and (\+ set.has(opening(session(state(C))), location(C)))
                 and (\+ bound_open(state(C), location(C)))
                 and store.kind_supported(location(C))
                 and map.len(projects(state(C))) >= limit.per_projects_per_state_max)
            => holds(cmd:project.open(C) == Err("project.limit_exceeded")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and (\+ set.has(opening(session(state(C))), location(C)))
                 and (\+ bound_open(state(C), location(C)))
                 and store.kind_supported(location(C))
                 and map.len(projects(state(C))) < limit.per_projects_per_state_max and store.reports(store.not_found, location(C)))
            => holds(cmd:project.open(C) == Err("store.not_found")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and (\+ set.has(opening(session(state(C))), location(C)))
                 and (\+ bound_open(state(C), location(C)))
                 and store.kind_supported(location(C))
                 and map.len(projects(state(C))) < limit.per_projects_per_state_max and (\+ store.reports(store.not_found, location(C)))
                 and store.reports(store.locked, location(C)))
            => holds(cmd:project.open(C) == Err("store.locked")))
        & (holds(wait_lock_ms(C) =< limit.per_wait_lock_ms_max
                 and (\+ set.has(opening(session(state(C))), location(C)))
                 and (\+ bound_open(state(C), location(C)))
                 and store.kind_supported(location(C))
                 and map.len(projects(state(C))) < limit.per_projects_per_state_max and (\+ store.reports(store.not_found, location(C)))
                 and (\+ store.reports(store.locked, location(C)))
                 and store.reports(store.corrupt, location(C)))
            => holds(cmd:project.open(C) == Err("store.corrupt")))).
evidence := universal.
```

#### AC-PER-051.5 — Unsupported file format is announced, not returned

- **Criterion:** A stored file whose format is unsupported makes `project.open` announce `err:store.unsupported_format` in `evt:project.open_failed`, and the call does not return that code. Fails when the call returns `err:store.unsupported_format`, or no `evt:project.open_failed` carries it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-file-unsupported-format")].
do := [cmd("project.open", location("unsupported"), mode("ReadWrite"), wait_lock_ms(0))].
expect := [event_code("evt:project.open_failed") == "store.unsupported_format", result(1) \== Err("store.unsupported_format")].
```

#### AC-PER-051.6 — Open records the location and emits the Open request

- **Criterion:** `project.open` records the location in `StoreBinding.opening` and emits `Store(Open)` with purpose `OpenStep` `Scan`. Fails when the location is absent from `StoreBinding.opening` or no such `Open` request is emitted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-project-location")].
do := [cmd("project.open", location("stored"), mode("ReadWrite"), wait_lock_ms(0))].
expect := [opening_contains(location("stored")) == true, store_request_emitted(open(location("stored"), open_step("Scan"))) == true].
```

#### AC-PER-051.7 — A read-only open never writes

- **Criterion:** A `project.open` in `ReadOnly` mode emits no store write. Fails when a `ReadOnly` open emits any write request.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-project-location")].
do := [cmd("project.open", location("stored"), mode("ReadOnly"), wait_lock_ms(0))].
expect := [store_writes_emitted() == array.empty()].
```

#### AC-PER-051.8 — Documents reopen on the branch recorded at the last Save

- **Criterion:** A document that was open at the latest `Save` checkpoint is opened again on the branch recorded for it in `open_documents`. Fails when the reopened document is checked out on any other branch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("saved-project-with-document-on-second-branch")].
do := [cmd("project.open", location("saved"), mode("ReadWrite"), wait_lock_ms(0))].
expect := [checked_out_branch(document("D")) == branch_in_open_documents(document("D"))].
```

#### AC-PER-051.9 — Uncommitted truncated tail is reported

- **Criterion:** When the scan reports `TailState::UncommittedTruncated`, the writer reports `store.tail_truncated` as a diagnostic. Fails when the scan reports that tail state and no `store.tail_truncated` diagnostic is reported.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-project-uncommitted-truncated-tail")].
do := [cmd("project.open", location("stored"), mode("ReadWrite"), wait_lock_ms(0))].
expect := [diagnostic_reported("store.tail_truncated") == true].
```

#### AC-PER-051.10 — Differing restored heads set recovery_pending

- **Criterion:** `recovery_pending` is set when the restored heads differ from the save heads. Fails when the restored heads differ from the save heads and `recovery_pending` is not set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("stored-project-restored-heads-differ-from-save")].
do := [cmd("project.open", location("stored"), mode("ReadWrite"), wait_lock_ms(0))].
expect := [recovery_pending(project_of_location("stored")) == true].
```

#### AC-PER-051.11 — The wait-lock limit value

- **Criterion:** The limit `limit.per_wait_lock_ms_max` is 60000 milliseconds. Fails when its value in the limits table of this file is not 60000.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.per_wait_lock_ms_max == 60000).
evidence := concrete.
```

### REQ-PER-052 — Save makes the saved heads match the working heads

- **Statement:** After `project.save` and its durable completion, the saved heads equal the current heads for every branch; on failure the saved heads are unchanged and the project is degraded.
- **Priority:** must

#### AC-PER-052.1 — Save and dirty flags

- **Criterion:** For 1,000 generated edit and save sequences, `is_dirty` of every open document equals (checked-out head ≠ saved head) after each step, with zero differences; a save with an injected sync failure leaves `saved_heads` unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, edit_save_sequence,
        all(St, edit_save_step,
            holds(array.any(steps(Q), Same(St)))
            => ((all(D, document_id,
                    holds(array.any(open_documents(after(St)), Same(D)))
                    => holds(document_is_dirty(after(St), D) == (checked_out_head(after(St), D) \== saved_head(after(St), D)))))
                & (holds(injected_sync_failure(St)) => holds(saved_heads(after(St)) == saved_heads(before(St))))))).
evidence := sampled(gen.EditSaveSequence, 1000).
```

#### AC-PER-052.2 — Durable save sets the saved heads to the current heads

- **Criterion:** When the save batch is durable, `project.save` sets `saved_heads` of the binding and each open document's `saved_at` to the current heads. Fails when, after durable completion, either differs from the current heads.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unsaved-heads")].
do := [cmd("project.save", project("P")), await_durable_completion()].
expect := [saved_heads(binding_of(project("P"))) == current_heads(project("P")), saved_at_of_open_documents(project("P")) == current_heads_of_open_documents(project("P"))].
```

#### AC-PER-052.3 — Save refusals return the listed codes

- **Criterion:** `project.save` returns `err:project.not_found` for an unknown project, `err:validate.project_not_open` for a project not in `open_projects`, `err:project.no_location` for a project with no file, `err:store.read_only` for a read-only binding and `err:project.degraded` for a degraded binding, each for a case that meets its condition and none of the earlier conditions. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_save_case,
        (holds((\+ map.has(projects(state(C)), project(C)))) => holds(cmd:project.save(C) == Err("project.not_found")))
        & (holds(map.has(projects(state(C)), project(C)) and (\+ set.has(open_projects(session(state(C))), project(C))))
            => holds(cmd:project.save(C) == Err("validate.project_not_open")))
        & (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and (\+ binding.has_location(state(C), project(C))))
            => holds(cmd:project.save(C) == Err("project.no_location")))
        & (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and binding.has_location(state(C), project(C)) and binding.read_only(state(C), project(C)))
            => holds(cmd:project.save(C) == Err("store.read_only")))
        & (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and binding.has_location(state(C), project(C)) and (\+ binding.read_only(state(C), project(C)))
            and binding.degraded(state(C), project(C)))
            => holds(cmd:project.save(C) == Err("project.degraded")))).
evidence := universal.
```

#### AC-PER-052.4 — Save clears no undo history

- **Criterion:** `project.save` clears no undo history. Fails when the undo history after the command differs from the history before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-undo-history")].
do := [cmd("project.save", project("P"))].
expect := [at(1, undo_history(project("P"))) == at(0, undo_history(project("P")))].
```

#### AC-PER-052.5 — Save appends a Save checkpoint with a flushed sync

- **Criterion:** `project.save` emits `Store(Append)` with `sync` `Flushed` and a `Save` checkpoint carrying the heads and the open documents, with purpose `Save`. Fails when the emitted request has another sync mode, or its checkpoint lacks the heads or the open documents.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unsaved-heads")].
do := [cmd("project.save", project("P"))].
expect := [store_request_emitted(append(sync("Flushed"), checkpoint("Save", heads(project("P")), open_documents(project("P"))), purpose("Save"))) == true].
```

#### AC-PER-052.6 — Saved heads change only when the append is durable

- **Criterion:** `project.save` sets the saved heads only when its append is durable, so `saved_heads` is unchanged before durable completion. Fails when `saved_heads` differs from its prior value before durable completion, or differs from the current heads after it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unsaved-heads")].
do := [cmd("project.save", project("P")), before_durable_completion(), await_durable_completion()].
expect := [at(2, saved_heads(binding_of(project("P")))) == at(0, saved_heads(binding_of(project("P")))), at(3, saved_heads(binding_of(project("P")))) == at(0, current_heads(project("P")))].
```

#### AC-PER-052.7 — A failing Save append degrades the project

- **Criterion:** When the `Save` append fails, the project becomes degraded and `saved_heads` keeps its prior value. Fails when the project is not degraded afterwards or `saved_heads` changed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-failing-save-append")].
do := [cmd("project.save", project("P")), await_store_output()].
expect := [degraded(project("P")) == true, saved_heads(binding_of(project("P"))) == at(0, saved_heads(binding_of(project("P"))))].
```

### REQ-PER-053 — Save-as writes a complete, reopenable store

- **Statement:** The store written by `project.save_as` reopens to the same heads, checkpoints and logical state as the working state at the command, including the pending batch of a degraded project.
- **Priority:** must

#### AC-PER-053.1 — Save-as round trip

- **Criterion:** For 500 generated states, save-as to each layout reopens to equal `ProjectState` values and equal branch heads, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, project_state)].
forward := [save_as(each_layout())].
backward := [reopen(saved_store)].
expect := [reopened_project_state == project_state, reopened_branch_heads == branch_heads].
samples := 500.
```

#### AC-PER-053.2 — Completed save-as rebinds the project

- **Criterion:** When `project.save_as` completes, the binding is rebound to the new location and layout, the pending batch is cleared and the project is no longer degraded. Fails when the binding names another location or layout, the pending batch remains, or the project stays degraded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("degraded-project-with-pending-batch")].
do := [cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false)), await_completion()].
expect := [binding_location(binding_of(project("P"))) == location("new-location"), binding_layout(binding_of(project("P"))) == payload_layout(), pending_batch(project("P")) == array.empty(), degraded(project("P")) == false].
```

#### AC-PER-053.3 — Existing save-as target is refused unless forced

- **Criterion:** For an open project whose target location already exists, `project.save_as` returns `err:project.target_exists` when `force` is false, and does not return that code when `force` is true. Fails when the first case returns another result, or the second case returns `err:project.target_exists`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, save_as_case,
        (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and binding.target_exists(target(C)) and force(C) == false))
        => holds(cmd:project.save_as(C) == Err("project.target_exists")))
    & all(C, save_as_case,
        (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and binding.target_exists(target(C)) and force(C) == true))
        => holds(cmd:project.save_as(C) \== Err("project.target_exists"))).
evidence := [universal, universal].
```

#### AC-PER-053.4 — Locked save-as target writes nothing

- **Criterion:** When the target is held by another writer, `project.save_as` returns `err:store.locked`, writes no byte, and leaves the binding, `saved_heads` and the source store unchanged. Fails when the result differs, any byte is written to the target, or the binding, `saved_heads` or source store changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("target-locked-by-other-tab")].
do := [cmd("project.save_as", project("P"), location("locked-target"), layout(payload_layout()), force(false))].
expect := [result(1) == Err("store.locked"), bytes_written_to_target() == 0, binding_of(project("P")) == at(0, binding_of(project("P"))), saved_heads(binding_of(project("P"))) == at(0, saved_heads(binding_of(project("P")))), source_store_unchanged() == true].
```

#### AC-PER-053.5 — Quota refusal before any write, then success after the quota is raised

- **Criterion:** When the estimated remaining quota is below the batch size, `project.save_as` returns `err:platform.storage_quota_exceeded` before any byte of the batch is written, and the same command returns `Ok` once the quota is raised. Fails when a byte is written before the refusal, the code differs, or the repeated command does not return `Ok`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("quota-below-batch-size")].
do := [cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false)), raise_quota(), cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false))].
expect := [result(1) == Err("platform.storage_quota_exceeded"), bytes_written_before_result(1) == 0, binding_of(project("P")) == at(0, binding_of(project("P"))), saved_heads(binding_of(project("P"))) == at(0, saved_heads(binding_of(project("P")))), result(3) == Ok(unit())].
```

#### AC-PER-053.6 — Denied origin-private store offers download separately

- **Criterion:** When the origin-private store is denied, `project.save_as` returns `err:platform.storage_unavailable`, writes nothing, leaves the binding and `saved_heads` unchanged, and the host offers download-on-save as a separate `StoreLocation::Download`. Fails when the code differs, any byte is written, the binding or `saved_heads` changes, or no separate download location is offered.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("origin-private-store-denied")].
do := [cmd("project.save_as", project("P"), location("origin-private"), layout(payload_layout()), force(false))].
expect := [result(1) == Err("platform.storage_unavailable"), bytes_written() == 0, binding_of(project("P")) == at(0, binding_of(project("P"))), saved_heads(binding_of(project("P"))) == at(0, saved_heads(binding_of(project("P")))), download_offered_as_separate_location() == true].
```

#### AC-PER-053.7 — Save-as copy failure is announced, not returned

- **Criterion:** When the copy or the save batch fails, `err:store.write_failed` is announced in the failure event of the command and the call does not return it. Fails when the call returns `err:store.write_failed`, or the failure event does not carry it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("save-as-copy-write-fails")].
do := [cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false)), await_completion()].
expect := [failure_event_code() == "store.write_failed", result(1) \== Err("store.write_failed")].
```

#### AC-PER-053.8 — Save-as emits CopyClosure with roots and pending records

- **Criterion:** `project.save_as` emits a `CopyClosure` request whose roots are those of `store-api.md` §2 and whose extra records are the records of the pending batch. Fails when no `CopyClosure` request is emitted, or its roots or extra records differ.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("degraded-project-with-pending-batch")].
do := [cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false))].
expect := [store_request_emitted(copy_closure(roots(project("P")), extra_records(pending_batch(project("P"))))) == true].
```

#### AC-PER-053.9 — Durable copy rebinds the project and appends a Save record

- **Criterion:** When the copy is durable, the project is rebound to the new location and a `Save` record is appended to the new location. Fails when the binding still names the old location, or no `Save` record is appended to the new location.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("saved-project-with-roots")].
do := [cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false)), await_copy_durable()].
expect := [binding_location(binding_of(project("P"))) == location("new-location"), save_record_appended(location("new-location")) == true].
```

#### AC-PER-053.10 — Save-as leaves the original store unmodified

- **Criterion:** `project.save_as` does not modify the original store. Fails when any byte of the source store differs after the command completes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("save-as-source-store")].
do := [cmd("project.save_as", project("P"), location("new-location"), layout(payload_layout()), force(false)), await_completion()].
expect := [source_store_bytes() == at(0, source_store_bytes())].
```

### REQ-PER-054 — Export copies without changing the binding

- **Statement:** `project.export` writes a complete store and leaves the binding, the heads and the saved state unchanged.
- **Priority:** must

#### AC-PER-054.1 — Binding unchanged

- **Criterion:** For 500 generated exports, the binding and all heads are byte-identical before and after, and the exported store reopens to the same state, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, export_request)].
forward := [project.export(export_request)].
backward := [reopen(exported_store)].
expect := [binding_bytes_before == binding_bytes_after, heads_bytes_before == heads_bytes_after, reopened_state == exported_state].
samples := 500.
```

#### AC-PER-054.2 — Export writes a complete store and changes nothing else

- **Criterion:** `project.export` writes a complete store at the target, leaves the binding unchanged and writes no checkpoint record. Fails when the target is not a complete store, the binding changes, or a checkpoint record is written.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("exportable-project")].
do := [cmd("project.export", project("P"), target(location("export-target"), layout(payload_layout())))].
expect := [target_store_complete("export-target") == true, binding_of(project("P")) == at(0, binding_of(project("P"))), checkpoint_records_written() == 0].
```

#### AC-PER-054.3 — Export to an existing target is refused

- **Criterion:** For an open project, `project.export` to a target location that already exists returns `err:project.target_exists`. Fails when such a call returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, export_case,
        holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and binding.target_exists(target(C)))
        => holds(cmd:project.export(C) == Err("project.target_exists"))).
evidence := universal.
```

#### AC-PER-054.4 — Export write failure is announced, not returned

- **Criterion:** When the export write fails, `err:store.write_failed` is announced in the failure event and the call does not return it. Fails when the call returns that code, or the failure event does not carry it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("export-target-write-fails")].
do := [cmd("project.export", project("P"), target(location("export-target"), layout(payload_layout()))), await_completion()].
expect := [failure_event_code() == "store.write_failed", result(1) \== Err("store.write_failed")].
```

### REQ-PER-055 — Import creates a new project

- **Statement:** `project.import` creates a new project whose documents are baselines and whose ids follow the rules of `import-export.md` §3.
- **Priority:** must

#### AC-PER-055.1 — Import result

- **Criterion:** For 500 generated source stores, the imported project's logical content equals the source content under the id mapping of `import-export.md` §3, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, source_store)].
forward := [project.import(source_store)].
backward := [logical_content_of_imported_project()].
expect := [imported_logical_content == id_mapped(source_logical_content, import_export_id_mapping)].
samples := 500.
```

#### AC-PER-055.2 — Import completion is announced with the new id or as a failure

- **Criterion:** `project.import` announces its completion as `evt:project.opened` carrying the new project id, or as `evt:project.open_failed`. Fails when the completion is announced by neither event, or `evt:project.opened` carries an id other than the new one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("importable-store")].
do := [cmd("project.import", source(location("source")), mode("Copy")), await_completion()].
expect := [completion_event() == "evt:project.opened" and opened_id() == new_project_id() or completion_event() == "evt:project.open_failed"].
```

#### AC-PER-055.3 — Imported project is unsaved until saved as

- **Criterion:** An imported project is unsaved until `project.save_as` is applied to it. Fails when the imported project is reported as saved before any `project.save_as`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("importable-store")].
do := [cmd("project.import", source(location("source")), mode("Copy")), await_completion()].
expect := [project_is_unsaved(imported_project()) == true].
```

#### AC-PER-055.4 — Import refusals return the listed codes

- **Criterion:** `project.import` returns `err:project.limit_exceeded` when the state already holds `limit.per_projects_per_state_max` projects, and returns `err:store.location_invalid` for a source of a kind the adapter does not support when the limit is not reached. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, import_case,
        (holds(map.len(projects(state(C))) >= limit.per_projects_per_state_max)
            => holds(cmd:project.import(C) == Err("project.limit_exceeded")))
        & (holds(map.len(projects(state(C))) < limit.per_projects_per_state_max and (\+ store.kind_supported(source(C))))
            => holds(cmd:project.import(C) == Err("store.location_invalid")))).
evidence := universal.
```

#### AC-PER-055.5 — Invalid import is announced, not returned

- **Criterion:** When the import source is invalid, `err:validate.import_invalid` is announced in `evt:project.open_failed` and the call does not return it. Fails when the call returns that code, or the failure event does not carry it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("import-source-invalid")].
do := [cmd("project.import", source(location("source")), mode("Copy")), await_completion()].
expect := [event_code("evt:project.open_failed") == "validate.import_invalid", result(1) \== Err("validate.import_invalid")].
```

#### AC-PER-055.6 — Import that does not fit the quota creates nothing

- **Criterion:** When the copy does not fit the estimated remaining quota, `project.import` creates no project and leaves the source unchanged. Fails when a project is created or any source byte changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("import-copy-exceeds-quota")].
do := [cmd("project.import", source(location("source")), mode("Copy")), await_completion()].
expect := [project_created() == false, source_unchanged() == true].
```

#### AC-PER-055.7 — Import does not follow references outside the source store

- **Criterion:** `project.import` does not follow references to objects outside the source store. Fails when any object outside the source store is read or copied into the imported project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("import-source-with-external-references")].
do := [cmd("project.import", source(location("source")), mode("Copy")), await_completion()].
expect := [external_references_followed() == array.empty()].
```

### REQ-PER-056 — Close refuses unsaved work and syncs before it closes

- **Statement:** `project.close` without `confirmed` refuses with `err:project.unsaved_changes` when any open document is dirty, and a close with `confirmed` discards the unsaved work as ADR-0869 states; every close makes every committed batch durable before it releases the store. No close has a force flag (ADR-0869).
- **Priority:** must

#### AC-PER-056.1 — Close gate

- **Criterion:** For 1,000 generated states with random dirty flags, the close without `confirmed` returns `err:project.unsaved_changes` exactly when a dirty document exists, and every close emits the `Sync` effect before the `Close` effect, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_close_case,
        (holds(confirmed(C) == false)
            => holds((cmd:project.close(C) == Err("project.unsaved_changes")) == has_dirty(state(C), project(C))))
        & (holds(cmd:project.close(C) == Ok())
            => holds(array.index_of(store_effects(cmd:project.close(C)), sync(project(C)))
                < array.index_of(store_effects(cmd:project.close(C)), close(project(C)))))).
evidence := sampled(gen.ProjectCloseCase, 1000).
```

#### AC-PER-056.2 — Crash during close

- **Criterion:** For 1,000 generated runs that kill the process after the `Sync` output and before the `Close` output, and after the `Close` output, the reopened project equals the state of the last committed batch before the close command, and no batch whose `Append` reported success before the close is lost, in 100% of runs.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Run, close_kill_run,
        holds(reopened_state(Run) == last_committed_state_before_close(Run)
            and lost_batches(Run) == array.empty())).
evidence := sampled(gen.CloseKillRun, 1000).
```

#### AC-PER-056.3 — Completed close removes the project from the session

- **Criterion:** When `project.close` completes, the project is removed from `open_projects`, its documents are closed and its bindings are removed. Fails when any of the three remains after the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-document-no-dirty")].
do := [cmd("project.close", project("P"), discard_scratch(false), confirmed(false))].
expect := [project_in_open_projects(project("P")) == false, open_documents_of(project("P")) == array.empty(), bindings_of(project("P")) == array.empty()].
```

#### AC-PER-056.4 — Close with discard_scratch and no confirmation

- **Criterion:** For an open project with no dirty document, `project.close` with `discard_scratch` true and `confirmed` false returns `err:store.confirmation_required`. Fails when such a call returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, close_case,
        (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and (\+ has_dirty(state(C), project(C))) and discard_scratch(C) == true and confirmed(C) == false))
        => holds(cmd:project.close(C) == Err("store.confirmation_required"))).
evidence := universal.
```

#### AC-PER-056.5 — Close with an agent session open returns project.in_use

- **Criterion:** For an open project with an agent session open on it, `project.close` returns `err:project.in_use` when no earlier refusal applies, that is when `confirmed` is true or when the project has no dirty document and `discard_scratch` is false. Fails when such a call returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, close_case,
        (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and (confirmed(C) == true or ((\+ has_dirty(state(C), project(C))) and discard_scratch(C) == false))
            and agent_session_open(state(C), project(C))))
        => holds(cmd:project.close(C) == Err("project.in_use"))).
evidence := universal.
```

#### AC-PER-056.6 — Confirmed close resets dirty heads and drops undo stacks

- **Criterion:** `project.close` with `confirmed` true resets each dirty head to its saved head as a `RefUpdate` of reason `Recovery` in an `Append` batch, and drops the undo stacks. Fails when a dirty head differs from its saved head afterwards, the reset is not a `Recovery` `RefUpdate` in an `Append` batch, or an undo stack remains.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-dirty-heads")].
do := [cmd("project.close", project("P"), discard_scratch(false), confirmed(true))].
expect := [dirty_heads_reset_to_saved() == true, reset_records_are("RefUpdate", reason("Recovery"), batch("Append")) == true, all_undo_stacks_empty(project("P")) == true].
```

#### AC-PER-056.7 — Close with discard_scratch emits the scratch Delete

- **Criterion:** With `discard_scratch` true and `confirmed` true, `project.close` emits `Store(Delete)` of the scratch location. Fails when no `Delete` of the scratch location is emitted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-scratch-store")].
do := [cmd("project.close", project("P"), discard_scratch(true), confirmed(true))].
expect := [store_request_emitted(delete(scratch_location(project("P")))) == true].
```

#### AC-PER-056.8 — Close without discard_scratch keeps the scratch store

- **Criterion:** With `discard_scratch` false, `project.close` keeps the scratch store for recovery. Fails when a `Delete` of the scratch location is emitted or the scratch store is removed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-scratch-store")].
do := [cmd("project.close", project("P"), discard_scratch(false), confirmed(true))].
expect := [store_request_emitted(delete(scratch_location(project("P")))) == false, scratch_store_exists(project("P")) == true].
```

#### AC-PER-056.9 — Close removes the project's closed-document records and cursors

- **Criterion:** `project.close` removes every `ClosedDocumentRecord` of the project and its cursor in `closed_undo`. Fails when any such record or cursor of the project remains.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-closed-document-records")].
do := [cmd("project.close", project("P"), discard_scratch(false), confirmed(true))].
expect := [closed_document_records_of(project("P")) == array.empty(), closed_undo_cursors_of(project("P")) == array.empty()].
```

#### AC-PER-056.10 — No force field and no third unsaved-work discard path

- **Criterion:** No PER command payload has a `force` field, and the shell defines no close path that discards unsaved work other than the refusal path and the Discard path. Fails when a PER command payload has a `force` field, or a shell close path discards unsaved work other than those two.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(Cmd, per_command,
        holds((\+ array.any(payload_fields(Cmd), F => F == "force"))))
    & all(Path, shell_close_path,
        holds(discards_unsaved_work(Path) => (path_kind(Path) == Refusal() or path_kind(Path) == Discard()))).
evidence := [static("payload enums of commands-project-document.md sections 2 and 3"), static("shell close paths of ADR-0869 and REQ-PER-056")].
```

#### AC-PER-056.11 — Refused shell close shows the dialog and keeps the project open

- **Criterion:** A shell close without `confirmed` on a project with a dirty document returns `err:project.unsaved_changes` or `err:document.unsaved_changes`, shows the confirmation dialog and leaves the project in `open_projects`. Fails when the call succeeds, the dialog is not shown, or the project is removed from `open_projects`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-dirty-document")].
do := [shell_close("project", confirmed_absent())].
expect := [result(1) == Err("project.unsaved_changes") or result(1) == Err("document.unsaved_changes"), dialog_shown() == true, project_in_open_projects(project("P")) == true].
```

#### AC-PER-056.12 — Discard issues the same close with confirmed true

- **Criterion:** When the user chooses Discard, the shell issues the same close as the refused one with `confirmed` true. Fails when the Discard issues a close with `confirmed` absent or false, or its other arguments differ from the refused close.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-dirty-document")].
do := [shell_close("project", confirmed_absent()), choose_dialog("Discard")].
expect := [discard_command_confirmed() == true, discard_command_arguments() == refused_command_arguments()].
```

#### AC-PER-056.13 — Panels and menus close with confirmed false or true and never send force

- **Criterion:** Each panel or menu that closes one document issues `cmd:document.close` with `confirmed` absent or false for the refusal path, and with `confirmed` true only for Discard after the dialog, and sends no `force` field. Fails when a close command sends a `force` field, or the refusal path sends `confirmed` true.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("dirty-document"), panel("Project Explorer")].
do := [click("Project Explorer Close"), click("Discard")].
expect := [refusal_confirmed_absent_or_false() == true, discard_confirmed_true() == true, force_field_sent() == false].
```

#### AC-PER-056.14 — Exactly two close paths discard unsaved work

- **Criterion:** The shell defines exactly two close paths that touch unsaved work, the refusal and the Discard. Fails when the shell defines any other close path that discards unsaved work.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("shell-with-unsaved-work")].
do := [enumerate_close_paths()].
expect := [close_paths_discarding_unsaved_work() == ["refusal", "discard"]].
```

### REQ-PER-057 — Compaction keeps every reachable object

- **Statement:** `project.compact` produces a store whose object set equals the reachable set of `dependencies-cache-gc.md` §2.
- **Priority:** must

#### AC-PER-057.1 — Reachability

- **Criterion:** For 500 generated histories, the object set after compaction equals the independently computed reachable set, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history,
        holds(compacted_object_set(H) == reachable_object_set(H))).
evidence := sampled(gen.StoreHistory, 500).
```

#### AC-PER-057.2 — Compaction reports the bytes before and after

- **Criterion:** `project.compact` completes by reporting the bytes before and after the rewrite. Fails when the completion does not report both sizes, or a reported size differs from the store size before or after the rewrite.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-compactable-store")].
do := [cmd("project.compact", project("P")), await_completion()].
expect := [reported_bytes_before() == at(0, store_bytes(project("P"))), reported_bytes_after() == store_bytes(project("P"))].
```

#### AC-PER-057.3 — Compaction refusals return the listed codes

- **Criterion:** `project.compact` returns `err:project.not_found` for an unknown project, `err:validate.project_not_open` for a project not in `open_projects`, `err:store.read_only` for a read-only binding, `err:store.compaction_unsupported` when the adapter reports it and `err:project.degraded` for a degraded binding, each for a case that meets its condition and none of the earlier ones. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, compact_case,
        (holds((\+ map.has(projects(state(C)), project(C))))
            => holds(cmd:project.compact(C) == Err("project.not_found")))
        & (holds(map.has(projects(state(C)), project(C)) and (\+ set.has(open_projects(session(state(C))), project(C))))
            => holds(cmd:project.compact(C) == Err("validate.project_not_open")))
        & (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and binding.read_only(state(C), project(C)))
            => holds(cmd:project.compact(C) == Err("store.read_only")))
        & (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and (\+ binding.read_only(state(C), project(C)))
            and store.reports("store.compaction_unsupported", project(C)))
            => holds(cmd:project.compact(C) == Err("store.compaction_unsupported")))
        & (holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and (\+ binding.read_only(state(C), project(C)))
            and (\+ store.reports("store.compaction_unsupported", project(C)))
            and binding.degraded(state(C), project(C)))
            => holds(cmd:project.compact(C) == Err("project.degraded")))).
evidence := universal.
```

#### AC-PER-057.4 — Failed compaction rewrite is announced and keeps the old generation

- **Criterion:** When the rewrite fails before the replacement, `err:store.compaction_failed` is announced in the failure event, the old generation is kept, and the call does not return that code. Fails when the call returns that code, the failure event does not carry it, or the old generation is removed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("compaction-rewrite-fails")].
do := [cmd("project.compact", project("P")), await_completion()].
expect := [failure_event_code() == "store.compaction_failed", result(1) \== Err("store.compaction_failed"), old_generation_kept() == true].
```

### REQ-PER-058 — Discarding recovery restores the saved heads

- **Statement:** `project.discard_recovery` sets every head to the saved head, or to the branch's `base` when the branch was created after the save; a document created after the save is removed by one `Registry` revision; it clears the undo stacks and creates no other revision.
- **Priority:** must

#### AC-PER-058.1 — Discard

- **Criterion:** For 500 generated recovered projects, after discard every head equals the latest `Save` head or the `base` of its branch, every document created after the save is absent and its branches are removed, the revision count increases by at most one (one `Registry` revision, and only when such a document exists), and every undo stack is empty, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, recovered_project,
        (all(B, branch_id,
            holds(array.any(branches_of(R), Same(B)))
            => holds(head_after_discard(R, B) == latest_save_head(R, B)
                or head_after_discard(R, B) == base_of(R, B)) & holds(undo_stack_after_discard(R, B) == array.empty())))
        & (all(D, document_id,
            holds(array.any(documents_created_after_save(R), Same(D)))
            => holds((\+ document_exists(after_discard(R), D)) and array.len(branches_of_document(after_discard(R), D)) == 0)))
        & holds(revision_count_increase(R) =< 1)
        & (holds(revision_count_increase(R) == 1) => holds(array.len(documents_created_after_save(R)) > 0))).
evidence := sampled(gen.RecoveredProject, 500).
```

#### AC-PER-058.2 — Discard clears every undo stack

- **Criterion:** `project.discard_recovery` clears every undo stack of the project. Fails when any undo stack of the project is non-empty afterwards.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("recovered-project-with-undo-stacks")].
do := [cmd("project.discard_recovery", project("P"), confirmed(true))].
expect := [all_undo_stacks_empty(project("P")) == true].
```

#### AC-PER-058.3 — Discard without pending recovery

- **Criterion:** `project.discard_recovery` returns `err:project.no_recovery` for a project with no pending recovery, whatever `confirmed` is. Fails when such a project returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, discard_recovery_case,
        holds((\+ recovery_pending(session(state(C)), project(C))))
        => holds(cmd:project.discard_recovery(C) == Err("project.no_recovery"))).
evidence := universal.
```

#### AC-PER-058.4 — Discarded revisions stay in the store until compaction

- **Criterion:** `project.discard_recovery` leaves the discarded revisions in the store until `project.compact` runs. Fails when a revision discarded by the command is absent from the store after the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("recovered-project-with-discardable-revisions")].
do := [cmd("project.discard_recovery", project("P"), confirmed(true))].
expect := [discarded_revisions_in_store() == at(0, discarded_revisions_in_store())].
```

### REQ-PER-059 — Document lifecycle commands keep the session and the project consistent

- **Statement:** Document commands change the project or the session as §3 states, and the open-document count never exceeds 64.
- **Priority:** must

#### AC-PER-059.1 — Open limit

- **Criterion:** For 500 generated sessions reaching 64 open documents, the 65th `document.open` or `document.create` returns `err:document.too_many_open` and the open list is unchanged, in 100% of cases. The limit `limit.per_open_documents_max` is 64 documents in the limits table of this file.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, session_at_open_document_limit,
        holds(cmd:document.open(R) == Err("document.too_many_open")
            and open_list(next(R, cmd:document.open(R))) == open_list(R))
        & holds(cmd:document.create(R) == Err("document.too_many_open")
            and open_list(next(R, cmd:document.create(R))) == open_list(R)))
    & holds(limit.per_open_documents_max == 64).
evidence := [sampled(gen.SessionAtOpenDocumentLimit, 500), concrete].
```

#### AC-PER-059.3 — Description limit

- **Criterion:** For 1,000 generated descriptions, `document.create` and `document.set_description` accept a description of at most `MAX_DOC_DESCRIPTION_BYTES` (4,096) bytes that is NFC and has no control character, and refuse each description of 4,097 bytes with `err:validate.invalid_name` (details `field` = `description`, `reason` = `too_long`), a non-NFC description with `reason` = `not_nfc` and a description with a control character with `reason` = `control_character`, with no state change, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, description_case,
        (holds(str.byte_len(description(C)) =< limit.per_doc_description_bytes_max and str.is_nfc(description(C)) and (\+ str.has_control(description(C))))
            => holds(not_err(cmd:document.create(C), "validate.invalid_name") and not_err(cmd:document.set_description(C), "validate.invalid_name")))
        & (holds(str.byte_len(description(C)) == 4097)
            => holds(cmd:document.create(C) == Err("validate.invalid_name")
                and cmd:document.set_description(C) == Err("validate.invalid_name")
                and error_detail(cmd:document.create(C), "field") == "description"
                and error_detail(cmd:document.create(C), "reason") == "too_long"
                and error_detail(cmd:document.set_description(C), "reason") == "too_long"
                and (next(C, cmd:document.create(C)) ~~ C)
                and (next(C, cmd:document.set_description(C)) ~~ C)))
        & (holds((\+ str.is_nfc(description(C))))
            => holds(error_detail(cmd:document.create(C), "reason") == "not_nfc"
                and error_detail(cmd:document.set_description(C), "reason") == "not_nfc"
                and (next(C, cmd:document.create(C)) ~~ C)
                and (next(C, cmd:document.set_description(C)) ~~ C)))
        & (holds(str.has_control(description(C)))
            => holds(error_detail(cmd:document.create(C), "reason") == "control_character"
                and error_detail(cmd:document.set_description(C), "reason") == "control_character"
                and (next(C, cmd:document.create(C)) ~~ C)
                and (next(C, cmd:document.set_description(C)) ~~ C)))).
evidence := sampled(gen.DocumentDescription, 1000).
```

#### AC-PER-059.4 — The documents-per-project limit value

- **Criterion:** The limit `limit.per_documents_per_project_max` is 1024 documents. Fails when its value in the limits table of this file is not 1024.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.per_documents_per_project_max == 1024).
evidence := concrete.
```

#### AC-PER-059.5 — Successful create adds the document with a main branch and opens it on main

- **Criterion:** A successful `document.create` adds the document to the project with a `main` branch and opens it in the session on branch `main`. Fails when the document is not in the project, has no `main` branch, or is not open on `main`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-empty")].
do := [cmd("document.create", project("P"), name("Sheet"), description(""))].
expect := [document_in_project(field(result(1), "document")) == true, branch_exists(field(result(1), "document"), "main") == true, open_document_branch(field(result(1), "document")) == "main"].
```

#### AC-PER-059.6 — Create leaves the active document unchanged

- **Criterion:** `document.create` leaves `active_document` unchanged. Fails when `active_document` after the command differs from its value before the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-active-document")].
do := [cmd("document.create", project("P"), name("Sheet"), description(""))].
expect := [at(1, active_document()) == at(0, active_document())].
```

#### AC-PER-059.7 — Create beyond the documents-per-project limit

- **Criterion:** For an open project that already holds `limit.per_documents_per_project_max` documents, `document.create` returns `err:document.limit_exceeded`. Fails when such a call returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_create_case,
        holds(map.has(projects(state(C)), project(C)) and set.has(open_projects(session(state(C))), project(C))
            and map.len(documents_of(state(C), project(C))) >= limit.per_documents_per_project_max)
        => holds(cmd:document.create(C) == Err("document.limit_exceeded"))).
evidence := universal.
```

#### AC-PER-059.8 — Open adds an OpenDocument on the checked-out branch with an empty cursor

- **Criterion:** `document.open` adds an `OpenDocument` for the document with its checked-out branch and an empty `UndoCursor`. Fails when the entry names another branch or its undo cursor is not empty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-closed-document")].
do := [cmd("document.open", project("P"), document("D"))].
expect := [open_document_branch(document("D")) == checked_out_branch(document("D")), undo_cursor_of(document("D")) == empty_undo_cursor()].
```

#### AC-PER-059.9 — Open sets the document value to the branch head

- **Criterion:** After `document.open`, the document value is the head of the checked-out branch. Fails when the document value differs from that head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-closed-document")].
do := [cmd("document.open", project("P"), document("D"))].
expect := [document_value(document("D")) == head_of(checked_out_branch(document("D")))].
```

#### AC-PER-059.10 — Open initialises the active entry from the branch head

- **Criterion:** `document.open` sets `SessionState.active[D]` to `active.initial_for` of the head of the checked-out branch. Fails when the entry is absent or differs from that value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-closed-document")].
do := [cmd("document.open", project("P"), document("D"))].
expect := [active_entry(document("D")) == active_initial_for(head_of(checked_out_branch(document("D"))))].
```

#### AC-PER-059.11 — Open refusals return the listed codes

- **Criterion:** `document.open` returns `err:validate.project_not_open`, `err:document.not_found`, `err:document.already_open`, `err:document.too_many_open` and `err:branch.not_resident` for the cases of its decision table, each meeting its condition and none of the earlier ones. The too-many-open case is a document that is not open while the session already holds `limit.per_open_documents_max` open documents. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_open_case,
        (holds((\+ set.has(open_projects(session(state(C))), project(C))))
            => holds(cmd:document.open(C) == Err("validate.project_not_open")))
        & (holds(set.has(open_projects(session(state(C))), project(C))
            and (\+ map.has(documents_of(state(C), project(C)), target_document(C))))
            => holds(cmd:document.open(C) == Err("document.not_found")))
        & (holds(set.has(open_projects(session(state(C))), project(C))
            and map.has(documents_of(state(C), project(C)), target_document(C))
            and open_document_exists(state(C), target_document(C)))
            => holds(cmd:document.open(C) == Err("document.already_open")))
        & (holds(set.has(open_projects(session(state(C))), project(C))
            and map.has(documents_of(state(C), project(C)), target_document(C))
            and (\+ open_document_exists(state(C), target_document(C)))
            and map.len(documents(session(state(C)))) >= limit.per_open_documents_max)
            => holds(cmd:document.open(C) == Err("document.too_many_open")))
        & (holds(set.has(open_projects(session(state(C))), project(C))
            and map.has(documents_of(state(C), project(C)), target_document(C))
            and (\+ open_document_exists(state(C), target_document(C)))
            and map.len(documents(session(state(C)))) < limit.per_open_documents_max
            and (\+ head_resident(state(C), target_document(C))))
            => holds(cmd:document.open(C) == Err("branch.not_resident")))).
evidence := universal.
```

#### AC-PER-059.12 — Open of a document with an unloaded head

- **Criterion:** `document.open` of a document whose head is not loaded returns `err:branch.not_resident`. Fails when the call returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-document-with-unloaded-head")].
do := [cmd("document.open", project("P"), document("D"))].
expect := [result(1) == Err("branch.not_resident")].
```

#### AC-PER-059.13 — Close removes the open document, its resident values and its active entry

- **Criterion:** `document.close` removes the `OpenDocument`, the resident values of its branches and its entry of `active`. Fails when any of the three remains after the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-open-document")].
do := [cmd("document.close", document("D"), confirmed(false))].
expect := [open_document_exists(document("D")) == false, resident_branch_values(document("D")) == array.empty(), active_entry(document("D")) == none()].
```

#### AC-PER-059.14 — Closing the active document clears active_document

- **Criterion:** Closing the active document sets `active_document` to `None`, and closing another document leaves `active_document` unchanged. Fails when closing a non-active document changes `active_document`, or closing the active document leaves it set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-open-documents-with-document-A-active")].
do := [cmd("document.close", document("B"), confirmed(false)), cmd("document.close", document("A"), confirmed(false))].
expect := [at(1, active_document()) == at(0, active_document()), at(2, active_document()) == none()].
```

#### AC-PER-059.15 — Confirmed close resets a dirty head

- **Criterion:** `document.close` with `confirmed` true resets a dirty checked-out head to its saved head as a `RefUpdate` of reason `Recovery`. Fails when the head differs from its saved head afterwards or the reset is not a `Recovery` `RefUpdate`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-document-with-dirty-head")].
do := [cmd("document.close", document("D"), confirmed(true))].
expect := [head_after_close_equals_saved_head(document("D")) == true, reset_reason() == "Recovery"].
```

#### AC-PER-059.16 — Close with retention above zero keeps a record and the cursor

- **Criterion:** With `files.closed_retention_min` above 0, `document.close` appends one `ClosedDocumentRecord` to `closed_documents` and moves the document's `UndoCursor` into the session of its project. Fails when no record is appended, more than one is appended, or the undo cursor is not moved.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-document-with-retention-preference-above-zero")].
do := [cmd("document.close", document("D"), confirmed(false))].
expect := [closed_document_records_appended() == 1, undo_cursor_moved_into_session(project("P")) == true].
```

#### AC-PER-059.17 — Close refusals for unknown, unopened and dirty documents

- **Criterion:** `document.close` returns `err:document.not_found` for an unknown document, `err:document.not_open` for a known document that is not open, and `err:document.unsaved_changes` for an open dirty document when `confirmed` is false, each for a case that meets its condition and none of the earlier ones. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_close_case,
        (holds((\+ document_exists(state(C), target_document(C))))
            => holds(cmd:document.close(C) == Err("document.not_found")))
        & (holds(document_exists(state(C), target_document(C)) and (\+ open_document_exists(state(C), target_document(C))))
            => holds(cmd:document.close(C) == Err("document.not_open")))
        & (holds(document_exists(state(C), target_document(C)) and open_document_exists(state(C), target_document(C))
            and dirty(state(C), target_document(C)) and confirmed(C) == false))
            => holds(cmd:document.close(C) == Err("document.unsaved_changes"))).
evidence := universal.
```

#### AC-PER-059.18 — Close of a document held by an agent session

- **Criterion:** `document.close` returns `err:document.in_use` for an open document held by an agent session when no earlier refusal applies, that is when the document is not dirty or `confirmed` is true. Fails when such a call returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_close_case,
        (holds(document_exists(state(C), target_document(C)) and open_document_exists(state(C), target_document(C))
            and ((\+ dirty(state(C), target_document(C))) or confirmed(C) == true)
            and agent_holds(state(C), target_document(C))))
        => holds(cmd:document.close(C) == Err("document.in_use"))).
evidence := universal.
```

#### AC-PER-059.19 — Rename changes the name and keeps the id

- **Criterion:** `document.rename` changes the document's name, sets `modified_at` to `issued_at` and keeps the document id. Fails when the name is not the new name, `modified_at` differs from the command's `issued_at`, or the id changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-document-named-Sheet")].
do := [cmd("document.rename", document("D"), name("Renamed"))].
expect := [document_name(document("D")) == "Renamed", modified_at(document("D")) == issued_at_of_command(), document_id_of_result() == document("D")].
```

#### AC-PER-059.20 — Rename to an invalid name

- **Criterion:** `document.rename` returns `err:document.not_found` for an unknown document, `err:document.not_open` for a known document that is not open, and `err:validate.invalid_name` for an open document when the name fails `document_name.valid`, each for a case that meets its condition and none of the earlier ones. Fails when such a call returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_rename_case,
        (holds((\+ document_exists(state(C), target_document(C))))
            => holds(cmd:document.rename(C) == Err("document.not_found")))
        & (holds(document_exists(state(C), target_document(C)) and (\+ open_document_exists(state(C), target_document(C))))
            => holds(cmd:document.rename(C) == Err("document.not_open")))
        & (holds(document_exists(state(C), target_document(C)) and open_document_exists(state(C), target_document(C))
                 and (\+ document_name.valid(new_name(C))))
            => holds(cmd:document.rename(C) == Err("validate.invalid_name")))).
evidence := universal.
```

#### AC-PER-059.21 — Set_kind changes the hint and no validation

- **Criterion:** `document.set_kind` changes the content hint, and no validation result changes. Fails when the kind is not the kind set, or any validation result differs from its value before the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-document-with-validation-results")].
do := [cmd("document.set_kind", document("D"), kind("payload-kind"))].
expect := [document_kind(document("D")) == kind("payload-kind"), at(1, validation_results()) == at(0, validation_results())].
```

#### AC-PER-059.22 — Set_kind refusals for unknown and unopened documents

- **Criterion:** `document.set_kind` returns `err:document.not_found` for an unknown document and `err:document.not_open` for a known document that is not open, each for a case that meets its condition and none of the earlier ones. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_set_kind_case,
        (holds((\+ document_exists(state(C), target_document(C))))
            => holds(cmd:document.set_kind(C) == Err("document.not_found")))
        & (holds(document_exists(state(C), target_document(C)) and (\+ open_document_exists(state(C), target_document(C))))
            => holds(cmd:document.set_kind(C) == Err("document.not_open")))).
evidence := universal.
```

#### AC-PER-059.23 — Set_description refusals

- **Criterion:** `document.set_description` returns `err:document.not_found` for an unknown document, `err:document.not_open` for a known document that is not open, and `err:validate.invalid_name` for an open document whose description is longer than `limit.per_doc_description_bytes_max` bytes, is not NFC, or contains a control character, each for a case that meets its condition and none of the earlier ones. Fails when such a case returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_set_description_case,
        (holds((\+ document_exists(state(C), target_document(C))))
            => holds(cmd:document.set_description(C) == Err("document.not_found")))
        & (holds(document_exists(state(C), target_document(C)) and (\+ open_document_exists(state(C), target_document(C))))
            => holds(cmd:document.set_description(C) == Err("document.not_open")))
        & (holds(document_exists(state(C), target_document(C)) and open_document_exists(state(C), target_document(C))
            and (str.byte_len(description(C)) > limit.per_doc_description_bytes_max
                or (\+ str.is_nfc(description(C))) or str.has_control(description(C))))
            => holds(cmd:document.set_description(C) == Err("validate.invalid_name")))).
evidence := universal.
```

### REQ-PER-060 — Deletion refuses referenced documents

- **Statement:** `document.delete` refuses when another document of the project names an entity of the document, and deletes it otherwise as one `Registry` revision that is not undoable.
- **Priority:** must

#### AC-PER-060.1 — Referrer check

- **Criterion:** For 2,000 generated projects with cross-document references, deletion is refused with `err:document.referenced` exactly when a referrer exists, the `referrers` detail equals the set of documents whose `outgoing` set contains the document, and no successful deletion creates an undo entry, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, cross_reference_project,
        all(D, document_id,
            holds(array.any(documents_of(P), Same(D)))
            => ((holds((cmd:document.delete(P, D) == Err("document.referenced")) == (array.len(referrers(P, D)) > 0)))
                & (holds(cmd:document.delete(P, D) == Err("document.referenced"))
                    => holds(error_detail(cmd:document.delete(P, D), "referrers") == documents_with_outgoing(P, D)))
                & (holds(cmd:document.delete(P, D) == Ok())
                    => holds(undo_entry_count(next(P, cmd:document.delete(P, D))) == undo_entry_count(P)))))).
evidence := sampled(gen.CrossReferenceProject, 2000).
```

#### AC-PER-060.2 — Outgoing sets and project-level references

- **Criterion:** For 10,000 generated projects with 2 to 10 documents, in which a scene placement (R17) of document F names an asset held by document T ≠ F, the stored `outgoing` set of F equals the derived set of INV-DATA-033 and contains T (AC-DATA-020.3), `cmd:document.delete` of T is refused with `err:document.referenced` whose `referrers` detail equals `{F}`, and the state is unchanged; for 2,000 generated projects in which only a `Project::export_profiles` entry (R21) names an asset of T, the deletion is refused with `project_holders` naming that entry and an empty `referrers`; and an opened project whose stored `outgoing` set was altered by one document id fails `project.open` with `err:store.corrupt` (`reason` `outgoing_mismatch`), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, scene_placement_project,
        all(F, document_id, all(T, document_id,
            holds(array.any(documents_of(P), Same(F)) and array.any(documents_of(P), Same(T))
                and (F \== T) and scene_placement_names_asset_held_by(P, F, T))
            => (holds(stored_outgoing(P, F) == derived_outgoing(P, F)
                    and array.any(stored_outgoing(P, F), Same(T))
                    and cmd:document.delete(P, T) == Err("document.referenced")
                    and error_detail(cmd:document.delete(P, T), "referrers") == set_of(F))
                & (next(P, cmd:document.delete(P, T)) ~~ P)))))
    & all(P, export_profile_project, all(T, document_id,
        holds(array.any(documents_of(P), Same(T)) and only_export_profile_names_asset_of(P, T))
        => holds(cmd:document.delete(P, T) == Err("document.referenced")
            and array.any(error_detail(cmd:document.delete(P, T), "project_holders"), Same(export_profile_entry(P, T)))
            and error_detail(cmd:document.delete(P, T), "referrers") == array.empty())))
    & all(P, outgoing_altered_project,
        holds(cmd:project.open(P) == Err("store.corrupt")
            and error_detail(cmd:project.open(P), "reason") == "outgoing_mismatch")).
evidence := [sampled(gen.ScenePlacementProject(2, 10), 10000), sampled(gen.ExportProfileProject, 2000), universal].
```

#### AC-PER-060.3 — Confirmed delete of an unreferenced document

- **Criterion:** A confirmed `document.delete` of an unreferenced document removes it from the registry in one `Registry` revision and deletes its branches. Fails when the document remains in the registry, any of its branches remains, or the registry revision count does not rise by exactly one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("unreferenced-document")].
do := [cmd("document.delete", document("D"), confirmed(true))].
expect := [document_in_registry(document("D")) == false, branches_of(document("D")) == array.empty(), at(1, registry_revision_count()) == at(0, registry_revision_count()) + 1].
```

#### AC-PER-060.4 — Delete refused by a project-level reference

- **Criterion:** `document.delete` of a document named by a project-level export profile entry (R21) returns `err:document.referenced` with the `project_holders` detail listing those R21 rows and an empty `referrers` detail. Fails when the result is another code, the `project_holders` detail does not list the R21 rows, or `referrers` is not empty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document-named-by-export-profile-source")].
do := [cmd("document.delete", document("D"), confirmed(true))].
expect := [result(1) == Err("document.referenced"), project_holders_are_r21_rows(result(1)) == true, error_detail(result(1), "referrers") == array.empty()].
```

#### AC-PER-060.5 — Successful delete creates no undo entry

- **Criterion:** A successful `document.delete` creates no undo entry. Fails when the undo entry count after the command differs from the count before it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("unreferenced-document")].
do := [cmd("document.delete", document("D"), confirmed(true))].
expect := [at(1, undo_entry_count()) == at(0, undo_entry_count())].
```

### REQ-PER-580 — Shared gates and effects of project and document commands

- **Statement:** Before dispatch, a command that names an unknown project is refused with `err:project.not_found`, and one that names a project not in `open_projects` with `err:validate.project_not_open`; the project gate never returns `err:project.opening`; a command that names a document checks that the document is in its project and, for a document-scoped edit, that it is open; a command that would create a revision or a store record is refused with `err:project.degraded` when its project is degraded, except `project.save_as` and `project.close`; a command that touches stored data returns `Effect::Store` and completes, its result applied later; and a store command reads a location only from its own project's binding.
- **Priority:** must

#### AC-PER-580.1 — Unknown project is refused by the gate

- **Criterion:** A gated command, meaning one that names a project in a namespace other than `project` and `autosave`, whose project is not a key of `ProjectState.projects` returns `err:project.not_found` from the project gate. Fails when such a command gets any other gate result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, gated_command_case,
        holds(gate.applies(C) and (\+ map.has(projects(state(C)), project(C))))
        => holds(project_gate.result(C) == Err("project.not_found"))).
evidence := universal.
```

#### AC-PER-580.2 — Unopened project is refused by the gate

- **Criterion:** A gated command whose project is a key of `ProjectState.projects` but not a member of `open_projects` returns `err:validate.project_not_open` from the project gate. Fails when such a command gets any other gate result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, gated_command_case,
        holds(gate.applies(C) and map.has(projects(state(C)), project(C))
            and (\+ set.has(open_projects(session(state(C))), project(C))))
        => holds(project_gate.result(C) == Err("validate.project_not_open"))).
evidence := universal.
```

#### AC-PER-580.3 — The gate never returns project.opening

- **Criterion:** The project gate of a gated command never returns `err:project.opening`. Fails when the gate result of a gated command is `err:project.opening`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, gated_command_case,
        holds(gate.applies(C))
        => holds(project_gate.result(C) \== Err("project.opening"))).
evidence := universal.
```

#### AC-PER-580.4 — Document gate: not in project, and not open for a document-scoped edit

- **Criterion:** A command that names a document returns `err:document.not_found` when the document is not in its project, and `err:document.not_open` for a document-scoped edit of a document that is in its project but not open. Fails when such a command returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_command_case,
        (holds((\+ document_in_project(C)))
            => holds(document_gate.result(C) == Err("document.not_found")))
        & (holds(document_in_project(C) and document_scoped_edit(C)
            and (\+ open_document_exists(state(C), target_document(C))))
            => holds(document_gate.result(C) == Err("document.not_open")))).
evidence := universal.
```

#### AC-PER-580.5 — Degraded project refuses writes except save_as and close

- **Criterion:** A command that would create a revision or a store record returns `err:project.degraded` when its project is degraded, except `project.save_as` and `project.close`. Fails when such a command on a degraded project returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, write_command_case,
        holds(writes_revision_or_record(C) and project_degraded(state(C), project(C))
            and (\+ save_as_or_close(C)))
        => holds(dispatch.result(C) == Err("project.degraded"))).
evidence := universal.
```

#### AC-PER-580.6 — Stored-data commands return Effect::Store and complete

- **Criterion:** Each command that touches stored data returns `Effect::Store` and completes, and its result is applied later by `apply_store_output`. Fails when such a command returns a result without `Effect::Store`, or does not complete before the store applies its result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-document")].
do := [each_stored_data_command()].
expect := [every_result_includes_effect("Store") == true, every_command_completed() == true, result_applied_by("apply_store_output") == true].
```

#### AC-PER-580.7 — Store commands read locations only from their own binding

- **Criterion:** A store command reads a location only from its own project's binding or from the user's explicit location argument, and never from another project's binding. Fails when a store command reads a location from the binding of a different project.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, store_command_case,
        holds(array.all(bindings_read(C), B => binding_project(B) == project(C)))).
evidence := universal.
```

#### AC-PER-580.8 — Store write failure is announced by the store output path

- **Criterion:** When a store write fails, `err:store.write_failed` is announced by the store output path and no call returns it. Fails when a call returns `err:store.write_failed`, or the store output path announces no such code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-failing-store-write")].
do := [cmd("project.save", project("P")), await_store_output()].
expect := [store_output_announces("store.write_failed") == true, result(1) \== Err("store.write_failed")].
```

#### AC-PER-580.9 — The core stores a location only in its own binding

- **Criterion:** The core stores a location only in the binding of its own project, and no command reads a path from another project's binding. Fails when a location of one project is stored in another project's binding, or a command reads a path from another project's binding.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two-open-projects-with-bindings")].
do := [cmd("project.save", project("P2"))].
expect := [location_stored_only_in_own_binding() == true, paths_read_from_other_bindings() == array.empty()].
```

### REQ-PER-581 — Confirmation, trust and capability for destructive commands

- **Statement:** A command that deletes stored data or discards unsaved work carries `confirmed` and is refused without it; only a Human-trust or Host-trust actor sets `confirmed`; a command whose payload carries `confirmed: true` needs `destructive.confirm` on each of its targets; an agent envelope that sets `confirmed` without that capability is refused by authorization before any other envelope check; and an agent cannot delete work without both the capability and the confirmation.
- **Priority:** must

#### AC-PER-581.1 — Discard without confirmed is refused by project and document close

- **Criterion:** `project.close` without `confirmed` on a project with a dirty document returns `err:project.unsaved_changes`, and `document.close` without `confirmed` on that dirty document returns `err:document.unsaved_changes`. Fails when either call returns another result or succeeds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open-project-with-dirty-document")].
do := [cmd("project.close", project("P"), discard_scratch(false), confirmed(false)), cmd("document.close", document("D"), confirmed(false))].
expect := [result(1) == Err("project.unsaved_changes"), result(2) == Err("document.unsaved_changes")].
```

#### AC-PER-581.2 — Store delete without confirmed is refused

- **Criterion:** A store delete issued without `confirmed` returns `err:store.confirmation_required`. Fails when such a delete succeeds or returns another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, store_delete_case,
        holds(confirmed(D) == false)
        => holds(store_result(D) == Err("store.confirmation_required"))).
evidence := universal.
```

#### AC-PER-581.3 — Only Human or Host trust sets confirmed

- **Criterion:** Every accepted command that sets `confirmed` is issued by an actor of Human trust or Host trust. Fails when an accepted command that sets `confirmed` comes from an actor of any other trust.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, command_case,
        holds(accepted(C) and sets_confirmed(C))
        => holds(actor_trust(actor(C)) == Human() or actor_trust(actor(C)) == Host())).
evidence := universal.
```

#### AC-PER-581.4 — Confirmed payload needs destructive.confirm on each target

- **Criterion:** Every accepted command whose payload carries `confirmed: true` has the capability `destructive.confirm` on each of its targets. Fails when an accepted such command has a target on which its actor lacks `destructive.confirm`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, command_case,
        holds(accepted(C) and confirmed_payload(C) == true)
        => holds(array.all(targets(C), T => has_capability(actor(C), T, "destructive.confirm")))).
evidence := universal.
```

#### AC-PER-581.5 — Agent envelope without the capability is refused first

- **Criterion:** An agent envelope that sets `confirmed` without `destructive.confirm` on each of its targets is refused by authorization before any other envelope check. Fails when such an envelope passes authorization, or another check refuses it first.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, agent_envelope_case,
        holds(is_agent(actor(E)) and confirmed_payload(E) == true
            and (\+ array.all(targets(E), T => has_capability(actor(E), T, "destructive.confirm"))))
        => holds(first_refusal(E) == authorization_refusal())).
evidence := universal.
```

#### AC-PER-581.6 — Agent deletion needs the capability and the confirmation

- **Criterion:** An agent deletion of work is refused unless the agent holds `destructive.confirm` on the target and the payload carries `confirmed: true`. Fails when an agent deletion lacking either the capability or the confirmation is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, agent_delete_case,
        holds((\+ has_capability(actor(E), target(E), "destructive.confirm")) or (confirmed_payload(E) == false))
        => holds(refused(E))).
evidence := universal.
```

### TEST-PER-580 — Shared gates, degraded refusal and store effects

- **Verifies:** AC-PER-580.1, AC-PER-580.2, AC-PER-580.3, AC-PER-580.4, AC-PER-580.5, AC-PER-580.6, AC-PER-580.7, AC-PER-580.8, AC-PER-580.9
- **Method:** property over generated gated, document and write commands for AC-PER-580.1 to 580.5 and 580.7; integration run of the stored-data commands, a failing store write and two open projects for AC-PER-580.6, 580.8 and 580.9

### TEST-PER-581 — Confirmation, trust and capability for destructive commands

- **Verifies:** AC-PER-581.1, AC-PER-581.2, AC-PER-581.3, AC-PER-581.4, AC-PER-581.5, AC-PER-581.6
- **Method:** integration for AC-PER-581.1; property over accepted commands, store deletes and agent envelopes for AC-PER-581.2 to 581.6

### TEST-PER-582 — Project creation (extends REQ-PER-050)

- **Verifies:** AC-PER-050.2, AC-PER-050.3, AC-PER-050.4, AC-PER-050.5, AC-PER-050.6, AC-PER-050.7, AC-PER-050.8, AC-PER-050.9
- **Method:** property for AC-PER-050.2, 050.5, 050.6 and 050.7; unit for AC-PER-050.9; integration for AC-PER-050.3, 050.4 and 050.8

### TEST-PER-583 — Opening a stored project (extends REQ-PER-051)

- **Verifies:** AC-PER-051.2, AC-PER-051.3, AC-PER-051.4, AC-PER-051.5, AC-PER-051.6, AC-PER-051.7, AC-PER-051.8, AC-PER-051.9, AC-PER-051.10, AC-PER-051.11
- **Method:** property for AC-PER-051.4; unit for AC-PER-051.11; integration for the others

### TEST-PER-584 — Saving the project (extends REQ-PER-052)

- **Verifies:** AC-PER-052.2, AC-PER-052.3, AC-PER-052.4, AC-PER-052.5, AC-PER-052.6, AC-PER-052.7
- **Method:** property for AC-PER-052.3; integration for the others

### TEST-PER-585 — Save-as (extends REQ-PER-053)

- **Verifies:** AC-PER-053.2, AC-PER-053.3, AC-PER-053.4, AC-PER-053.5, AC-PER-053.6, AC-PER-053.7, AC-PER-053.8, AC-PER-053.9, AC-PER-053.10
- **Method:** property for AC-PER-053.3; integration for the others

### TEST-PER-586 — Export and import (extends REQ-PER-054 and REQ-PER-055)

- **Verifies:** AC-PER-054.2, AC-PER-054.3, AC-PER-054.4, AC-PER-055.2, AC-PER-055.3, AC-PER-055.4, AC-PER-055.5, AC-PER-055.6, AC-PER-055.7
- **Method:** property for AC-PER-054.3 and 055.4; integration for the others

### TEST-PER-587 — Closing the project (extends REQ-PER-056)

- **Verifies:** AC-PER-056.3, AC-PER-056.4, AC-PER-056.5, AC-PER-056.6, AC-PER-056.7, AC-PER-056.8, AC-PER-056.9, AC-PER-056.10, AC-PER-056.11, AC-PER-056.12, AC-PER-056.13, AC-PER-056.14
- **Method:** property for AC-PER-056.4 and 056.5; static-analysis for AC-PER-056.10; ui-interaction for AC-PER-056.13; integration for the others

### TEST-PER-588 — Compaction and discarding recovery (extends REQ-PER-057 and REQ-PER-058)

- **Verifies:** AC-PER-057.2, AC-PER-057.3, AC-PER-057.4, AC-PER-058.2, AC-PER-058.3, AC-PER-058.4
- **Method:** property for AC-PER-057.3 and 058.3; integration for the others

### TEST-PER-589 — Document lifecycle commands (extends REQ-PER-059)

- **Verifies:** AC-PER-059.4, AC-PER-059.5, AC-PER-059.6, AC-PER-059.7, AC-PER-059.8, AC-PER-059.9, AC-PER-059.10, AC-PER-059.11, AC-PER-059.12, AC-PER-059.13, AC-PER-059.14, AC-PER-059.15, AC-PER-059.16, AC-PER-059.17, AC-PER-059.18, AC-PER-059.19, AC-PER-059.20, AC-PER-059.21, AC-PER-059.22, AC-PER-059.23
- **Method:** unit for AC-PER-059.4; property for AC-PER-059.7, 059.11, 059.17, 059.18, 059.20, 059.22 and 059.23; integration for the others

### TEST-PER-590 — Document delete (extends REQ-PER-060)

- **Verifies:** AC-PER-060.3, AC-PER-060.4, AC-PER-060.5
- **Method:** integration for all three

## 4.1 Result types of the creating commands

The Results of `cmd:project.new` and `cmd:document.create` as types. The decision tables already write them `ProjectCreated(P)` and
`DocumentCreated(D)`, and the text of each table says they are the Results `{ project: P }` and `{ document: D }`; this section declares
those two records so that the Result of the command can be named (`cmd:<id>.result`, WG-6982).

### type:ProjectCreated

- **Owner:** PER

```rust
pub struct ProjectCreated {
    pub project: Id<Project>,
}
```

### type:DocumentCreated

- **Owner:** PER

```rust
pub struct DocumentCreated {
    pub document: Id<Document>,
}
```

## 5. Errors

All codes are listed in `errors.md`. This file uses: `err:project.not_found`, `err:project.limit_exceeded`,
`err:project.already_open`, `err:project.opening`, `err:project.unsaved_changes`, `err:project.no_location`,
`err:project.target_exists`, `err:project.in_use`, `err:project.no_recovery`, `err:project.degraded`,
`err:document.not_found`, `err:document.not_open`, `err:document.already_open`, `err:document.limit_exceeded`,
`err:document.too_many_open`, `err:document.unsaved_changes`, `err:document.in_use`, `err:document.referenced`,
`err:store.confirmation_required`, `err:store.read_only`,
`err:store.compaction_failed`, `err:store.compaction_unsupported`, `err:store.location_invalid`,
`err:store.source_too_large`, `err:store.locked`, `err:platform.storage_quota_exceeded`, `err:platform.storage_unavailable`,
`err:branch.not_resident`.

## 6. Security considerations

- `StoreLocation` values come from the user or the host; the core stores them in the binding only. No command reads an
  arbitrary path from another project's binding.
- Destructive commands (`project.close` with `discard_scratch`, `project.discard_recovery`, `document.delete`) require
  `confirmed`, and a payload with `confirmed: true` requires `destructive.confirm` on its targets (ADR-1017), so an agent
  cannot delete work without the capability and the confirmation (SEC).
- Import never follows references outside the source store (`import-export.md` §4).
[checks: PC-C3-95, AC-PER-580.9, AC-PER-581.6, AC-PER-055.7]

## 7. Testing

TEST-PER-050 to TEST-PER-060 in `tests.md`.

## 8. Acceptance criteria

REQ-PER-050 to REQ-PER-060 (§4), and REQ-PER-121 (`closed-documents.md`).

## References

- ARCH `architecture/commands.md` for the command envelope and error model (this repository).
- pixel editor document commands and dirty behaviour, https://www.pixel-editor.org/docs/ (user behaviour; the parity matrix in
  `editor/pixel-editor/parity/part-d-session.md` §3 is normative for this specification).
