# Queries

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: contracts §4 (`query`), §9.1,
§16.

`query` reads state. It never changes state, never returns effects, and has no `ExecutionMode`.
It is the read side used by the UI (to draw), by MCP (`*_get`, `*_list` tools) and by the CLI.

```rust
pub fn query(state: &AppState, envelope: &QueryEnvelope) -> Result<QueryResult, QueryError>;
```

### type:QueryEnvelope

- **Owner:** ARCH

```rust
pub struct QueryEnvelope {
    pub actor: ActorId,              // the caller; selects the branch binding (state-model §2.2) and the selection set (state-model §2.3), and is authorized
    pub request: QueryRequest,
}
```

`query` authorizes the envelope as data before it reads: `authorize_query(state, &envelope)` (ADR-0130,
rulings-r1 R2.2) runs first, with the same rules as `authorize` of transition.md §2.4, and a refusal returns
`err:permission.denied` with nothing else disclosed. `QueryEnvelope` values are not stored, so the actor is
carried only for the authorization, the branch selection and the selection set of the caller (rulings-r1 R10.1: `qry:selection.get` answers with the caller's `SelectionSet`).

**Decode refusal.** A query envelope that exceeds `COMMAND_JSON_DEPTH` or `PARSE_FUEL_MAX`, or breaks the rules J1 to J7 of commands.md §2, never reaches `query`: the decoder returns a `QueryError` with `err:app.invalid_payload` (details `field`, `limit`; the row is in transition.md §7), as it does for a command (ADR-0092 item 2). The refusal precedes `authorize_query` because a payload that cannot be decoded names no query to authorize. Each query that is dispatched is authorized as the first step of `query`; `authorize_query(&AppState, &QueryEnvelope) -> Result<(), QueryError>` is the signature of SEC (`security/grants.md` §5), and it is not a step of `transition`.

## 1. Types

### type:QueryRequest

- **Owner:** ARCH

The enum has one variant per namespace of contracts §9.1 that has at least one `qry:` identifier in the
workspace specifications (67 namespaces at this revision). The set is checked by ARCH-LINT-019 against the
`qry:` registry. Each variant wraps the payload enum `<Pascal(ns)>Query` that its owner defines. ARCH defines
the enum shape and the three ARCH payload enums (`AppQuery`, `JobQuery`, `DiagQuery`).

```rust
pub enum QueryRequest {
    Agent(AgentQuery),                 // qry:agent.*        MCP (eidovra-agent)
    Anim(AnimQuery),                   // qry:anim.*         ANI
    Animstate(AnimstateQuery),         // qry:animstate.*    ANI
    App(AppQuery),                     // qry:app.*          ARCH (this document)
    Artdir(ArtdirQuery),               // qry:artdir.*       ART
    Asset(AssetQuery),                 // qry:asset.*        DATA
    Autosave(AutosaveQuery),           // qry:autosave.*     PER
    Bake(BakeQuery),                   // qry:bake.*         EDIT
    Biome(BiomeQuery),                 // qry:biome.*        ENV
    Branch(BranchQuery),               // qry:branch.*       PER
    Brush(BrushQuery),                 // qry:brush.*        ASE
    Camera(CameraQuery),               // qry:camera.*       REN
    Cel(CelQuery),                     // qry:cel.*          ASE
    Clip(ClipQuery),                   // qry:clip.*         ANI
    Clipboard(ClipboardQuery),         // qry:clipboard.*    ASE
    Color(ColorQuery),                 // qry:color.*        ASE
    Component(ComponentQuery),         // qry:component.*    DATA
    Conflict(ConflictQuery),           // qry:conflict.*     EDIT
    Curve(CurveQuery),                 // qry:curve.*        ANI
    Diag(DiagQuery),                   // qry:diag.*         ARCH (diagnostics.md)
    Document(DocumentQuery),           // qry:document.*     PER
    Draw(DrawQuery),                   // qry:draw.*         ASE
    Embed(EmbedQuery),                 // qry:embed.*        PLAT
    Export(ExportQuery),               // qry:export.*       EXP
    Frame(FrameQuery),                 // qry:frame.*        ASE
    Generator(GeneratorQuery),         // qry:generator.*    SYN
    Geometry(GeometryQuery),           // qry:geometry.*     GEO
    Grid(GridQuery),                   // qry:grid.*         ASE
    Guide(GuideQuery),                 // qry:guide.*        ASE
    History(HistoryQuery),             // qry:history.*      PER
    Job(JobQuery),                     // qry:job.*          ARCH (this document)
    Key(KeyQuery),                     // qry:key.*          ANI
    Layer(LayerQuery),                 // qry:layer.*        ASE
    Mask(MaskQuery),                   // qry:mask.*         ASE
    Material(MaterialQuery),           // qry:material.*     ART
    Node(NodeQuery),                   // qry:node.*         DATA
    Onion(OnionQuery),                 // qry:onion.*        ASE
    Override(OverrideQuery),           // qry:override.*     EDIT
    Palette(PaletteQuery),             // qry:palette.*      RAS
    Panel(PanelQuery),                 // qry:panel.*        UI
    Permission(PermissionQuery),       // qry:permission.*   SEC
    Physics(PhysicsQuery),             // qry:physics.*      PHY
    Pose(PoseQuery),                   // qry:pose.*         RIG
    Prefs(PrefsQuery),                 // qry:prefs.*        UI
    Project(ProjectQuery),             // qry:project.*      PER
    Render(RenderQuery),               // qry:render.*       REN
    Revision(RevisionQuery),           // qry:revision.*     PER
    Rig(RigQuery),                     // qry:rig.*          RIG
    Scatter(ScatterQuery),             // qry:scatter.*      ENV
    Scene(SceneQuery),                 // qry:scene.*        ENV
    Selection(SelectionQuery),         // qry:selection.*    UI
    Sheet(SheetQuery),                 // qry:sheet.*        ASE
    Sim(SimQuery),                     // qry:sim.*          PHY
    Skin(SkinQuery),                   // qry:skin.*         RIG
    Slice(SliceQuery),                 // qry:slice.*        ASE
    Sprite(SpriteQuery),               // qry:sprite.*       ASE
    Tag(TagQuery),                     // qry:tag.*          ASE
    Terrain(TerrainQuery),             // qry:terrain.*      ENV
    Tilemap(TilemapQuery),             // qry:tilemap.*      ASE
    Tileset(TilesetQuery),             // qry:tileset.*      ASE
    Tool(ToolQuery),                   // qry:tool.*         ASE
    Transform(TransformQuery),         // qry:transform.*    ASE
    Ui(UiQuery),                       // qry:ui.*           UI
    Validate(ValidateQuery),           // qry:validate.*     DATA
    Variation(VariationQuery),         // qry:variation.*    SYN
    Viewport(ViewportQuery),           // qry:viewport.*     UI
    Workspace(WorkspaceQuery),         // qry:workspace.*    UI
}
```

The pure functions that answer every `qry:ui.*` query (palette search, `derive_menu_context`, menu state, status bar, notifications, modal stack, canvas cursor) are the module `ui_queries` of `eidovra-core` (ADR-0022 item 2, crate-graph §2.1). `query` calls them, and the `view_*` functions of `eidovra-view` call the same functions, so a panel and a `qry:ui.*` query give equal answers.

`qry:<ns>.<noun>` maps mechanically to `QueryRequest::<Pascal(ns)>(<Pascal(ns)>Query::<Pascal(noun)>)`,
the same rule as commands.md §1.1. The JSON shape is `{"query": "job.get", "args": {...}}`, with the
same rules J1–J7 of commands.md §2 applied to the `args` object.

### type:QueryResult

- **Owner:** ARCH

One variant per `QueryRequest` variant, in the same order. Each wraps `<Pascal(ns)>QueryResult`, which its
owner defines. ARCH defines `AppQueryResult`, `JobQueryResult` and `DiagQueryResult` (diagnostics.md).

```rust
pub enum QueryResult {
    Agent(AgentQueryResult),
    Anim(AnimQueryResult),
    Animstate(AnimstateQueryResult),
    App(AppQueryResult),
    Artdir(ArtdirQueryResult),
    Asset(AssetQueryResult),
    Autosave(AutosaveQueryResult),
    Bake(BakeQueryResult),
    Biome(BiomeQueryResult),
    Branch(BranchQueryResult),
    Brush(BrushQueryResult),
    Camera(CameraQueryResult),
    Cel(CelQueryResult),
    Clip(ClipQueryResult),
    Clipboard(ClipboardQueryResult),
    Color(ColorQueryResult),
    Component(ComponentQueryResult),
    Conflict(ConflictQueryResult),
    Curve(CurveQueryResult),
    Diag(DiagQueryResult),
    Document(DocumentQueryResult),
    Draw(DrawQueryResult),
    Embed(EmbedQueryResult),
    Export(ExportQueryResult),
    Frame(FrameQueryResult),
    Generator(GeneratorQueryResult),
    Geometry(GeometryQueryResult),
    Grid(GridQueryResult),
    Guide(GuideQueryResult),
    History(HistoryQueryResult),
    Job(JobQueryResult),
    Key(KeyQueryResult),
    Layer(LayerQueryResult),
    Mask(MaskQueryResult),
    Material(MaterialQueryResult),
    Node(NodeQueryResult),
    Onion(OnionQueryResult),
    Override(OverrideQueryResult),
    Palette(PaletteQueryResult),
    Panel(PanelQueryResult),
    Permission(PermissionQueryResult),
    Physics(PhysicsQueryResult),
    Pose(PoseQueryResult),
    Prefs(PrefsQueryResult),
    Project(ProjectQueryResult),
    Render(RenderQueryResult),
    Revision(RevisionQueryResult),
    Rig(RigQueryResult),
    Scatter(ScatterQueryResult),
    Scene(SceneQueryResult),
    Selection(SelectionQueryResult),
    Sheet(SheetQueryResult),
    Sim(SimQueryResult),
    Skin(SkinQueryResult),
    Slice(SliceQueryResult),
    Sprite(SpriteQueryResult),
    Tag(TagQueryResult),
    Terrain(TerrainQueryResult),
    Tilemap(TilemapQueryResult),
    Tileset(TilesetQueryResult),
    Tool(ToolQueryResult),
    Transform(TransformQueryResult),
    Ui(UiQueryResult),
    Validate(ValidateQueryResult),
    Variation(VariationQueryResult),
    Viewport(ViewportQueryResult),
    Workspace(WorkspaceQueryResult),
}
```

### type:QueryError

- **Owner:** ARCH (crate `eidovra-model`, ADR-0107)

```rust
pub struct QueryError {
    pub code: ErrorCode,            // err:<ns>.<code>; owned by the query's namespace owner
    pub message: String,
    pub path: Vec<PathSegment>,
    pub details: ErrorDetails,      // commands.md §4
}
```

`QueryError` has the same shape as `CommandError` (commands.md §4) so MCP can return both through one
error schema. Rule Q1: every query error code is an `err:` identifier of the query's namespace owner.

### type:AppQuery

- **Owner:** ARCH

```rust
pub enum AppQuery {
    Status,                         // qry:app.status
}
```

### type:AppQueryResult

- **Owner:** ARCH

```rust
pub enum AppQueryResult {
    Status(AppStatus),              // qry:app.status
}

pub struct AppStatus {
    pub quit_requested: bool,
    pub epoch: u64,
    pub documents_open: u32,
    pub active_document: Option<Id<Document>>,
    pub dirty_documents: Vec<Id<Document>>,   // sorted by id; at most DOCUMENTS_PER_SESSION_MAX (state-model §5)
    pub armed_wake: Option<Timestamp>,
    pub last_tick: Option<Timestamp>,
    pub jobs_active: u32,                     // Queued and Running jobs
    pub derived_bytes: u64,
    pub derived_budget_bytes: u64,            // DerivedStore.policy.max_bytes (ADR-0117)
}
```

### type:JobQuery

- **Owner:** ARCH

```rust
pub enum JobQuery {
    Get { job: JobId },                              // qry:job.get
    List { status: Option<JobStatus>, limit: u32 },  // qry:job.list
}
```

### type:JobQueryResult

- **Owner:** ARCH

```rust
pub enum JobQueryResult {
    Get(JobRecord),                 // state-model §2
    List(Vec<JobRecord>),           // ascending JobId order; each record carries running_since (ADR-0094)
}
```

## 2. The ARCH queries

### qry:app.status — Application status

- **Satisfies:** REQ-ARCH-050
- **Gating:** REQ-ARCH-050
- **Limits:** none
- **Parameters:** none.
- **Result:** `AppStatus` (type above). `dirty_documents` is sorted by id. `jobs_active` counts `Queued` and `Running` jobs.
- **Errors:** none; the query is total.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(app.status_of(State))` | `REQ-ARCH-050` |

```noema app.status
def app.status_of :: app_state -> app_status.
app.status_of(State) :=
    AppStatus(quit_requested(session(State)), epoch(session(State)),
              map.size(documents(session(State))), active_document(session(State)),
              array.sort(array.filter(document_is_dirty(State), map.keys(documents(session(State))))),
              armed_wake(session(State)), last_tick(session(State)),
              array.len(array.filter(job_is_active, map.values(jobs(session(State))))),
              derived_bytes(State), derived_budget_bytes(State)).

def job_is_active :: job_record -> bool.
job_is_active(J) := status(J) == Queued() or status(J) == Running().
```

`document_is_dirty(State, D)` is `doc.is_dirty(head_of(persistence(session(State)), branch(D)))` (`commands.md` §5, ADR-0090 item 3), `array.sort` orders by id, and `derived_budget_bytes` is `DerivedStore.policy.max_bytes` (ADR-0117).
- **Surfaces:** UI: status bar (`ui:statusbar.app`); MCP: `app_status`; CLI: `eidovra app status`.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_job_list_max` | `1000` | records | `REQ-ARCH-051` |

### qry:job.get — One job record

- **Satisfies:** REQ-ARCH-051
- **Gating:** REQ-ARCH-050, REQ-ARCH-051, REQ-ARCH-052
- **Limits:** none
- **Parameters:** `{ job: JobId }`.
- **Result:** `JobQueryResult::Get(JobRecord)` with `status`, `progress`, `kind` and `running_since`.
- **Errors:** `err:job.not_found` (details: `job`).
- **Surfaces:** UI: job list panel (`ui:panel.jobs`); MCP: `job_get`; CLI: `eidovra job get <id>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ job.exists(State, Job)` | `err:job.not_found` | `REQ-ARCH-051` |
| 2 | `true` | `ok(job.get_result(State, Job))` | `REQ-ARCH-051`, `AC-ARCH-051.1` |

`job.exists(State, Job)` holds when the job records of `State` have an entry for `Job`; a finished job stays until the eviction of REQ-ARCH-012 (state-model). `job.get_result(State, Job)` is `Get(record)`, the `JobQueryResult::Get` of that entry with `status`, `progress`, `kind` and `running_since`.

### qry:job.list — Job records

- **Satisfies:** REQ-ARCH-051
- **Gating:** REQ-ARCH-050, REQ-ARCH-051, REQ-ARCH-052
- **Limits:** limit.arch_job_list_max
- **Parameters:** `{ status: Option<JobStatus>, limit: u32 }`; `limit` in `1..=1000`, else
  `err:job.invalid_limit`.
- **Result:** `JobQueryResult::List` of up to `limit` records in ascending `JobId` order, filtered by `status` when present. Every record carries `running_since: Option<Timestamp>` (`None` while `Queued`), which the shell's progress rule reads (ADR-0022 item 6).
- **Errors:** `err:job.invalid_limit` (details: `limit`, `max = 1000`).
- **Surfaces:** UI: `ui:panel.jobs`; MCP: `job_list`; CLI: `eidovra job list`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit < 1 or Limit > limit.arch_job_list_max` | `err:job.invalid_limit` | `REQ-ARCH-051`, `AC-ARCH-051.2` |
| 2 | `true` | `ok(job.list_result(State, Status, Limit))` | `REQ-ARCH-051`, `AC-ARCH-051.2` |

`job.list_result(State, Status, Limit)` is `List(records)`: up to `Limit` job records in ascending `JobId` order, filtered to `Status` when `Status` is `Some(_)`. Every record carries `running_since`, which is `None()` while the job is `Queued`.

## 3. Requirements

### REQ-ARCH-050 — query is pure and total on valid requests
- **Statement:** `query` never changes its input, returns no effects, and returns a `QueryResult` or `QueryError` for every `QueryRequest`. The host-answered class of section 7 is outside `QueryRequest` and outside this statement.
- **Priority:** must

#### AC-ARCH-050.1 — Query leaves state unchanged
- **Criterion:** For 10 000 random (state, request) pairs the canonical hash of the state is identical before and after `query`. Zero violations.
- **Verification:** property (TEST-ARCH-050)
- **Class:** exact

```formal
statement := all(P, state_request_pair,
        holds(app_state.canonical_hash(state(P)) == app_state.canonical_hash(query.state_after(state(P), request(P))))).
evidence := sampled(gen.StateRequestPair, 10000).
```

#### AC-ARCH-050.2 — Status reflects the state
- **Criterion:** After `cmd:app.quit` on a session with no dirty document the status returns `quit_requested == true`; and on a session with one dirty open document `dirty_documents` equals `[that id]`. Checked on 100 generated states.
- **Verification:** unit (TEST-ARCH-051)
- **Class:** exact
- **Formal:** ? The second sentence ("on a session with one dirty open document `dirty_documents` equals `[that id]`") does not say whether the status is read after `cmd:app.quit`, as the first sentence is, or on the state before it. Reading (a): the status after `cmd:app.quit`, as in the first sentence. Reading (b): the state as it is, with no quit. It also does not say whether "open" restricts `dirty_documents` to open documents. Which reading is meant?

### REQ-ARCH-051 — Job queries answer for finished jobs
- **Statement:** `job.get` returns the record of any job that was ever issued, including finished jobs, until the record is evicted by state-model REQ-ARCH-012.
- **Priority:** must

#### AC-ARCH-051.1 — Finished jobs are answered
- **Criterion:** After a job completes, `job.get` returns status `Done` with `progress.done == progress.total`; for 100 completed jobs, zero not-found results.
- **Verification:** integration (TEST-ARCH-052)
- **Class:** exact

```test
kind := integration.
given := [completed_jobs(100)].
do := [job_get_each].
expect := [status == Done(), progress_done == progress_total, not_found_results == 0].
```

#### AC-ARCH-051.2 — List limit enforced
- **Criterion:** `job.list` with `limit` 0 and 1001 returns `err:job.invalid_limit`; with 1 and 1000 it returns at most that many records in ascending id order. Zero violations.
- **Verification:** unit (TEST-ARCH-052)
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(qry:job.list(S, None(), 0) == Err("job.invalid_limit")
              and qry:job.list(S, None(), 1001) == Err("job.invalid_limit")
              and array.length(job.records(qry:job.list(S, None(), 1))) =< 1
              and array.length(job.records(qry:job.list(S, None(), 1000))) =< 1000
              and job.ids_ascending(job.records(qry:job.list(S, None(), 1)))
              and job.ids_ascending(job.records(qry:job.list(S, None(), 1000))))).
evidence := universal.
```

### REQ-ARCH-052 — Query errors reuse the command error shape
- **Statement:** Query errors have the fields and details rules of commands.md §4 and E3.
- **Priority:** must

#### AC-ARCH-052.1 — Error shape
- **Criterion:** Every query error serialized to JSON has exactly the keys `code`, `message`, `path`, `details`. Zero exceptions over all error codes in this document.
- **Verification:** round-trip (TEST-ARCH-053)
- **Class:** exact

```test
kind := round_trip.
given := [error_codes("architecture/queries.md")].
forward := [query_error_to_json()].
backward := [query_error_from_json()].
expect := [same_key_set(serialized_keys, ["code", "message", "path", "details"]), exceptions == 0].
```

### REQ-ARCH-053 — The query enum covers every query identifier
- **Statement:** Every `qry:` identifier of the workspace specifications that is not in `HOST_ANSWERED_QUERIES` (section 7) has a variant of `QueryRequest` in the namespace enum of its owner, and no variant lacks an identifier.
- **Priority:** must

#### AC-ARCH-053.1 — Registry equality
- **Criterion:** The set of mapped `qry:` names of `QueryRequest` equals the set of `qry:` identifiers in `spec/traceability/registry.json` minus the names of `HOST_ANSWERED_QUERIES`, zero differences, checked on the stack tip.
- **Verification:** static-analysis (TEST-ARCH-054; archlint ARCH-LINT-019)
- **Class:** exact

```formal
statement := holds(query.mapped_qry_names() == set.difference(registry.qry_names(), host_answered_queries())).
evidence := static("ARCH-LINT-019").
```

## 4. Invariants

### INV-ARCH-008 — Query results are a function of the state
- **Statement:** Two equal `AppState` values give equal `QueryResult` values for equal requests.
- **Verification:** property (TEST-ARCH-050)

```formal
statement := all(P, query_equality_case,
        holds(state_a(P) == state_b(P)) => holds(query.result(state_a(P), request(P)) == query.result(state_b(P), request(P)))).
evidence := universal.
```

## 4.1 Error codes

| Code | Condition | Details keys |
|---|---|---|
| `err:job.invalid_limit` | `limit` outside `1..=1000` in `qry:job.list` | `limit`, `max` |

## 5. Platform, security, testing

- Platform: identical results on all targets (REQ-ARCH-046 applies to `query` too).
- Security: `qry:app.status` never returns a secret. Agent sessions and permissions are read through MCP-owned and SEC-owned queries. `query` authorizes every `QueryEnvelope` as data through `authorize_query` (ADR-0130, ADR-1000, rulings-r1 R2.2); the host edge does not authorize queries separately.
- Testing: TEST-ARCH-050 to TEST-ARCH-054 in [tests.md](tests.md).

## 6. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-050 to REQ-ARCH-053 in §3.

## 7. Host-answered queries

A few `qry:` identifiers are answered by the host from host state and not by the core `query` function (ADR-0092 item 1). The static list `HOST_ANSWERED_QUERIES: &[&str]`, sorted and without duplicates, names them by `<ns>.<noun>`. At this revision it holds two entries, in this sorted order: `agent.audit` (`qry:agent.audit`, MCP, `mcp/agent-sessions.md` §10; result `AuditPage`, a host type; right `read.agent`) and `agent.bridge` (`qry:agent.bridge`, MCP, `mcp/hosting.md` §8; result `BridgeState`, a host type; right `host.user`, `mcp/security.md` M-12).

| Rule | Statement |
|---|---|
| H1 | A host-answered query is a registered `qry:` identifier of its namespace owner, and has no variant in `QueryRequest` or `QueryResult`. No core type names its result. |
| H2 | The core `query` is total over `QueryRequest` (REQ-ARCH-050) and never sees a host-answered request. Totality, purity and the equality of REQ-ARCH-053 are stated without the class. |
| H3 | Authorization comes first. Before the host reads its data it evaluates the `Read` right of the namespace for the calling actor with SEC's grant evaluation (`has_right`, `security/grants.md` §4) on a snapshot of the current `AppState`, and a refusal is `err:permission.denied` with nothing else disclosed. The right is named by the owner of the query: `read.agent` for `qry:agent.audit`, and `host.user` (Host and Human base rights, SEC section 3) for `qry:agent.bridge`, which no agent session holds. |
| H4 | The host reads only host-held data and the snapshot. It changes no `AppState` value and issues no command. |
| H5 | The decode of the request follows the rules of the query envelope, including the decode refusal of §1, and its errors are the owner's `err:` codes (`err:agent.unknown_session`, `err:agent.invalid_limit`). |

The requirement and the test of the class are REQ-ARCH-164 and TEST-ARCH-164 in [gates-requirements.md](gates-requirements.md).
