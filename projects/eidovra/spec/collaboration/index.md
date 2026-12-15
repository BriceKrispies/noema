# Live editing: rooms, the ordered command relay, presence and convergence

Owner: COL. Decisions: ADR-1600 (hosted platform scope, areas COL and SVC), ADR-1601 (account and replica identity), ADR-1602
(the sync effect and the remote store location), ADR-1603 (this model), ADR-1610 (the `editor` profile). Contract basis: ADR-0102
(one runtime owns the state; `apply` is the only writer), `persistence/replay-determinism.md` (REQ-PER-096: replay of a stored
revision from its `pre_root` reproduces its `root`), `persistence/revisions-branches.md` (revisions, heads, bindings),
`persistence/diff-merge.md` §3 (the three-way table that live undo reuses), `security/capabilities.md` (authorization inside
`transition`). Per-actor undo: [live-undo.md](live-undo.md). Requirements: [requirements.md](requirements.md). Errors:
[errors.md](errors.md). The service side (accounts, the server store and sync, sharing and roles) is `service/`.

## 1. Model in one paragraph

A **room** is one server-side runtime per hosted project that has at least one live participant. It is the single writer of the
project's **shared branches** (one per document, and the `project` branch) while it is open. Clients send **proposals** (a
command, with the proposer's actor and replica) to the room. The room applies each proposal with the ordinary `transition`, in
the order it takes them from its inbox, and gives every accepted proposal that changed the project the next **sequence number**
`seq`. Each sequenced command is one ordinary revision on the shared branches it moved. The room makes the revision durable
first, then broadcasts it. Every client keeps a **confirmed state** (the project after the last `seq` it has applied) and applies
each sequenced revision to it by replay, the procedure of `persistence/replay-determinism.md` §3, so that every client reaches the
same `ProjectRoot` hash as the room after every `seq`. On top of the confirmed state the client shows a **predicted state**: its
own proposals that the room has not yet sequenced, applied locally. Undo is per actor and selective: it undoes one revision the
actor authored, as a new revision computed by the three-way table of `diff-merge.md` §3, and refuses when a later change by
anyone makes that impossible ([live-undo.md](live-undo.md)). Cursors, selections, viewports and in-progress gestures are
**presence**: a separate channel that never enters `AppState`'s project layer, never enters history and is never stored.

## 2. Rules

| Rule | Statement |
|---|---|
| L1 | One room per hosted project. While a room is open it is the only writer of the project's shared branches and of the `project` branch; the sync service refuses a push to any of them (`err:sync.branch_live`, `service/sync.md`). |
| L2 | The room totally orders proposals. `seq` starts at 1 for a project and increases by exactly 1 for each accepted proposal that changed the project. It never repeats and never goes backwards, across room restarts included (§6). |
| L3 | The room runs `transition` (ARCH) on its own state with the authenticated actor of the connection. A client's own authority is never trusted by the room (§10). |
| L4 | A proposal is evaluated against the room's state at the moment it is sequenced, not against the state the proposer saw. A command whose target changed or disappeared meanwhile is decided by its own decision table (§8). |
| L5 | Every sequenced command produces exactly one revision (one revision per successful top-level command, `revisions-branches.md` §1). Its `actor` and `replica` are the proposer's; its `issued_at` is the room's stamp (§5.3). |
| L6 | The room makes a sequenced revision durable in the server store before any client receives it (§6). A client never applies a `seq` that a room restart could lose. |
| L7 | A client applies sequenced revisions in `seq` order, each exactly once, by replay from its confirmed state, or by loading the revision's `root` when replay is impossible (§7.2). The room's revision is authoritative. |
| L8 | Every client's confirmed `ProjectRoot` hash after `seq = n` equals the room's (convergence, §9). A difference is a desync, detected at the `seq` where it occurs and repaired by loading the room's root (§9.2). |
| L9 | The predicted state is a view. It is never stored, never sent and never compared. It is rebuilt from the confirmed state and the pending proposals after every sequenced revision (§7.1). |
| L10 | Undo and redo on a shared branch are the commands `live.undo` and `live.redo`. They create revisions. `history.undo`, `history.redo`, `history.goto`, `branch.checkout`, `branch.fast_forward` onto a shared branch and `document.revert` of a shared branch are refused in a room (`err:live.not_in_room`, §4). |
| L11 | Presence is not project data, not session data of the core and not history. It travels on its own channel, is held by the boundary, and reaches the interface through `HostSnapshot` (ADR-0026) (§11). |
| L12 | Agents never join a room. An agent works on its own branch (ADR-0867, `mcp/agent-sessions.md`); its work reaches a shared branch only through a `branch.merge` that a human member proposes (§10.3). |
| L13 | Every connection of a room runs the same core build as the room (§5.4). A client of another build is refused at join and reloads. |
| L14 | A replica is used by at most one open room connection at a time, and a replica is reused across connections only when the client holds no id allocation the room has not sequenced (§5.2, ADR-1601). |
| L15 | Offline work is a queue of commands, not of revisions. On rejoin it is proposed again in order, or saved to a branch by the user's choice (§12). |
| L16 | What a member receives (sequenced revisions, objects, presence, member lists, errors) is filtered by the member's view rights at project or document scope, and a change of role or view takes effect at its inbox position, not when the connection closes (§10.1, §10.2). |
| L17 | Every actor the room holds is bound to the shared branches (§5.1), so the view of every sequenced command is the shared view and `root` of every revision is the room's root. Work on a private branch is never sequenced: the client applies it to its own runtime and it reaches a shared branch only through a `branch.merge` proposal (§4, §12). |
| L18 | A proposal is identified by its origin (replica and number, §5), which a retry keeps. A proposal whose origin is already in the room log is answered from the log and never applied twice (§6.1 row 7). |

## 3. Terms

- **Room** (`term:live-room`): The server-side runtime that orders and applies the proposals of one hosted project's live participants and is the single writer of its shared branches while open.
- **Shared branch** (`term:shared-branch`): The branch of a document that every live participant of a room is bound to; one per document, chosen by the project's `live_branch` setting (default `main`), and the `project` branch.
- **Sequence number** (`term:room-seq`): The position of an accepted, project-changing proposal in a project's total order; gapless and strictly increasing per project.
- **Proposal** (`term:live-proposal`): A command sent by a client to a room for sequencing, with the client's own correlation number.
- **Confirmed state** (`term:confirmed-state`): A client's project state after the last sequence number it has applied; it equals the room's state at that number.
- **Predicted state** (`term:predicted-state`): The confirmed state with the client's pending proposals applied locally; a view that is never stored or compared.
- **Presence** (`term:presence`): The ephemeral cursor, selection, viewport and gesture-preview data of a room connection, relayed outside the project layer and outside history.

## 4. Command classes in a room

Each command keeps its class of `persistence/history-undo.md` §2. The room class is a function of that class and of the command,
stated once here (`live.room_class` below):

| Room class | Commands | In a room |
|---|---|---|
| `Shared` | every command of the classes `Edit`, `Transaction`, `ProjectEdit`, `Registry`, `Revert`, and `Baseline` of `document.create`, when the issuing client's binding for every document the command addresses is the shared branch; `branch.merge` whose target is a shared branch; `live.undo`, `live.redo` | proposed to the room, sequenced, one revision each |
| `Private` | a command of the classes `Edit` or `Transaction` whose addressed documents are all bound by the issuing client to a branch other than the shared branch (`live.bind`) | applied by the client's own runtime to that private branch, by the envelope of the client's private replica (§5.2 row 4); never proposed; a `Private` command that is proposed anyway is applied by the room to the shared branch it is bound to (L17) and the client's core refuses to send it |
| `Local` | the class `NoEntry` except the rows below: `app.*`, `diag.*`, `selection.*`, `prefs.*`, `ui.*`, `workspace.*`, `panel.*`, `viewport.*`, `tool.*`, `color.*`, view and onion commands, `revision.load`, `revision.compare`, `branch.load`, `branch.unload`, `branch.load_history`, `live.bind`, exports, sheets; and a `txn.apply` that holds any `Local` sub-command, any `live.*` command, or any command whose revision carries `inputs` (`branch.merge`, `revision.revert`, ADR-0868), or that addresses both a shared and a privately bound document | applied by the client only; never proposed; the room refuses one with `err:live.not_shareable` |
| `Refused` | `history.undo`, `history.redo`, `history.goto`, `history.configure` of a shared branch; `branch.checkout` of a live document; `branch.fast_forward` whose target is a shared branch; `document.revert` of a shared branch; `project.new`, `project.open`, `project.close`, `project.save*`, `project.import`, `autosave.*` of the live project | refused by the client's core and by the room with `err:live.not_in_room`; the interface offers the live equivalent (Edit > Undo sends `live.undo`) |
| `Promote` | `branch.fast_forward` whose target is not a shared branch | `Local` when its source and target are private branches of the proposer; otherwise `Refused` |

`project.save*` is refused because a hosted project is saved by the room's write-through (L6); the client's local pack is a cache
(`service/sync.md`). The table is total: a command not named in a row has the room class of its history class. A transaction takes the strictest
class of its sub-commands, in the order `Refused`, `Local`, `Shared`: a transaction is one revision whose `inputs` are empty
(`persistence/replay-determinism.md` §2), so a sub-command that reads revisions outside the state (`live.undo`, `live.redo`,
`branch.merge`, `revision.revert`) could not be replayed by a client and is therefore not shareable inside one, and a `Local`
sub-command would run in the room's session and in no client's replay.

```noema live.room_class
def live.room_class :: app_state -> command -> live.room_class.
live.room_class(State, C) :=
    ( live.is_refused_in_room(State, C) -> Refused()
    ; live.is_local_class(C) -> Local()
    ; live.is_private_work(State, C) -> Private()
    ; Shared() ).
```

## 5. Types

### type:RoomSeq — A sequence number

- **Owner:** COL

```rust
/// Position in a project's total order of sequenced proposals (L2). 0 is the state before the first sequenced proposal.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct RoomSeq(pub u64);
```

### type:CoreBuildId — The identity of the core a runtime runs

- **Owner:** COL

```rust
/// BLAKE3 derive-key ("eidovra.core-build.v1") of the canonical bytes of the emitted core: the Noema store root of the
/// definitions the core was emitted from (ADR-0015) and the emitter version. Two runtimes with equal ids compute equal
/// transitions (contracts §10).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct CoreBuildId(pub [u8; 32]);
```

### type:Proposal — A command sent to a room

- **Owner:** COL

```rust
pub struct Proposal {
    pub client_seq: u64,                 // strictly increasing per connection, starting at 1; correlation only
    pub origin: ProposalOrigin,          // the identity of the proposal across retries and reconnects (L18)
    pub base_seq: RoomSeq,               // the confirmed seq of the client when it proposed; diagnostics and the offline rule of §12
    pub actor: ActorId,                  // must equal the connection's authenticated actor (§10.1)
    pub replica: ReplicaId,              // must equal the connection's registered replica (§5.2)
    pub precondition: Option<Precondition>, // evaluated by the room at sequencing time (§8)
    pub command: Command,                // canonical encoding at most 4 MiB (commands.md §5)
}
```

### type:ClientToRoom — Messages from a client to its room

- **Owner:** COL

```rust
pub enum ClientToRoom {
    Join { project: Id<Project>, build: CoreBuildId, confirmed: RoomSeq, confirmed_root: Option<ContentHash>,
           replica: Option<ReplicaLease> },  // confirmed = 0 and None for a client with no local replica of the project
    Propose(Proposal),
    Presence(PresenceUpdate),            // §11
    DesyncReport(DesyncReport),          // §9.2
    Leave,
}

/// A replica the client asks to reuse (§5.2). `counters[j]` is the counter of `replica` in the client's predicted state after its
/// first j pending proposals, so `counters[0]` is the counter in its confirmed state; `private_allocations` is true when the
/// client allocated any id of `replica` outside the shared branch or outside a room (a private branch, async work).
pub struct ReplicaLease { pub replica: ReplicaId, pub counters: Vec<u64>, pub private_allocations: bool }

/// The first identity of a proposal: the replica of the connection that first sent it and a number that is strictly increasing
/// per replica across connections and is persisted with the client's pending list and offline queue. A retry sends the same origin.
pub struct ProposalOrigin { pub replica: ReplicaId, pub number: u64 }
```

### type:RoomToClient — Messages from a room to a client

- **Owner:** COL

```rust
pub enum RoomToClient {
    Welcome { epoch: u64, seq: RoomSeq, root: Option<ContentHash>, heads: Vec<(BranchId, RevisionRef)>,
              replica: ReplicaId, actor: ActorId, view: RoomView, members: Vec<MemberSummary> },
              // root: None for a document-scoped view; heads and members are filtered by the view (§10.2)
    CatchUp { from: RoomSeq },           // the Sequenced messages from `from` follow; sent instead of a snapshot (§7.3)
    Sequenced(Sequenced),
    Accepted { client_seq: u64, seq: Option<RoomSeq> },   // to the proposer only; None: accepted, changed nothing, not sequenced; Some(n) also answers a retry whose origin the log holds (§6.1 row 7)
    Rejected { client_seq: u64, error: CommandError },    // to the proposer only; no seq consumed
    DocumentAdvanced { seq: RoomSeq, document: Id<Document>, value: ContentHash },  // to document-scoped members (§10.2)
    ScopeAdvanced { seq: RoomSeq, tables: Vec<(String, ContentHash)> },  // to document-scoped members: (table name of `persistence/history-undo.md` §2.1, new value) for the project-scope tables their documents read (§10.2)
    PresenceRelay(Vec<PresenceState>),   // §11
    Members(Vec<MemberSummary>),
    Drain { reason: DrainReason },       // the room will close; the client keeps its pending queue (§6.3)
    Refused { error: CommandError },     // join refused, or the connection closed by the room (revocation, build, limits, replaced by a newer connection of the same replica)
}

pub struct Sequenced {
    pub seq: RoomSeq,
    pub actor: ActorId,
    pub replica: ReplicaId,
    pub issued_at: Timestamp,            // the room's stamp (§5.3)
    pub command: Command,                // the proposer's command, unchanged
    pub inputs: Vec<RevisionRef>,        // the revision's `inputs` (ADR-0868; live.undo: §3 of live-undo.md)
    pub revision: RevisionRef,           // the revision the room recorded
    pub pre_root: ContentHash,           // revision.pre_root; equals the root after seq - 1 (INV-COL-001)
    pub root: ContentHash,               // revision.root: the convergence token of §9
    pub proposer_client_seq: Option<u64>,// Some(c) only in the copy sent to the proposing connection
}

pub enum RoomView { Project, Documents(Vec<Id<Document>>) }   // §10.2
pub enum DrainReason { BuildRetired, Maintenance, ProjectDeleted, Idle }
pub struct MemberSummary { pub actor: ActorId, pub role: RoleName, pub connected: u32 }   // RoleName: service/sharing.md
```

### type:LiveSession — The live state of a client or room runtime

- **Owner:** COL

```rust
/// Session data (contracts §3): never in the project layer, never in state_hash, never stored. ARCH adds the field
/// `SessionState.live: Option<LiveSession>` (ADR-1603). None: the runtime is not in a room.
pub struct LiveSession {
    pub project: Id<Project>,
    pub role: LiveRole,                  // Room: this runtime is the room; Client: a participant
    pub confirmed: RoomSeq,
    pub shared: OrdMap<Id<Document>, BranchId>,  // the shared branch of each document of the project
}

pub enum LiveRole { Room, Client }
```

`live.is_shared_branch(State, Branch)` holds when `State.session.live` is `Some(L)` and `Branch` is a value of `L.shared` or the
`project` branch. `live.branch_is_live(State, Document)` holds when `State.session.live` is `Some(L)` and `Document` is a key of
`L.shared`. Both are false outside a room, so every rule of this file is inert in the desktop application and in async use.

### 5.1 Bindings in a room

When a runtime enters a room (`Welcome` on a client, room open on the server), for every document `d` of the project and every
member actor `a` of the room's view, `bindings[(a, d)] := shared(d)`, and the checked-out branch of `d` is `shared(d)`
(`revisions-branches.md` §6). Every member therefore edits the shared branch, `Precondition::DocumentHead` names the
shared head, and the view of every sequenced command (`persistence/revisions-branches.md` §6, ADR-0867: the registry and the
document values at the heads of the actor's bound branches) is the same shared view for every actor. That is why `pre_root` and
`root` of a revision are the room's roots (L17, INV-COL-001). A member joining later is bound when its `Welcome` is sent.
Agent actors never hold a room connection (L12), so no actor of the room has another binding.

A client may bind a document to a private branch of its own (`live.bind`, [live-undo.md](live-undo.md) §2). That binding exists
only in the client's runtime. The room never holds it, no `Proposal` carries a command issued under it, and the client's confirmed
state `C` stays the shared view: the private branch's value is a resident value of the client (`revisions-branches.md` §7) that the
interface reads through the binding. Commands issued under it are of room class `Private` (§4). Because the room's session binds
every actor to the shared branches, a client that bound a private branch and sent a command anyway would have it decided on the
shared branch (the room decides, L3); the client's core refuses to send it.

### 5.2 Replicas

Every authored id carries its writer's replica (contracts §6.2), and `id_counters` is part of the project state. The room
assigns the replica of a connection at `Join` (ADR-1601). The first row whose condition holds decides.

| # | Join carries | Room's counter for that replica | Outcome |
|---|---|---|---|
| 1 | `replica: None` | | a fresh replica: 63 random bits from the room's entropy, refused and redrawn while it is a key of `id_counters` or registered to another account in the service; registered to the account |
| 2 | `Some(ReplicaLease { replica: r, .. })`, `r` registered to another account | | `Refused { err:room.replica_not_owned }` |
| 3 | `Some(..)`, `private_allocations` is true | | a fresh replica, as row 1; `r` is never offered by this client again |
| 4 | `Some(ReplicaLease { replica: r, counters, .. })` | `id_counters[r]` (0 when `r` is absent) is an element of `counters` | `r` is reused; when `r` is in use by another open connection (which belongs to the same account, row 2), the room first closes that connection with `Refused { err:room.replaced }`, after every proposal it already holds in the inbox |
| 5 | any other `Some(..)` | | a fresh replica, as row 1; the client's local allocations of `r` beyond the room's counter are never sequenced |

A client allocates ids of a private branch (a `Private` command, a saved offline branch) from a second replica of its own, its
**private replica**, registered to the account like any replica and never used in a `Proposal`. When it saves queued commands
that were predicted with the connection's replica `r` to a branch (§12 row 3), their ids are those of `r`; the client then marks
`r` with `private_allocations` and joins with a fresh replica from the next `Join` on.

Row 5 is the reason L14 holds: a client that allocated ids of `r` outside the room (async edits that were never pushed) cannot
make the room allocate the same ids again for a different entity, because it says so (row 3) or because the counters differ
(row 5). A client that lies reaches at worst a `BothAdded` conflict when the private work is merged (`diff-merge.md` §3), never
two entities under one id in one branch. Row 4 is the reason that a pending queue survives a reconnect with its predicted ids:
`counters[j]` is the counter of `r` after the first `j` pending proposals, the room's counter is the counter after the prefix
that it already sequenced (the proposals whose `Accepted` was lost), the unsequenced remainder allocates in the room the ids it
allocated in the prediction (INV-COL-003), and the sequenced prefix is not applied again (L18). A replica's counter advances
only by that replica's own commands, which the room applies in the client's proposal order, so a pending command allocates in
the room the ids it allocated in the prediction, as long as every earlier pending command of the same connection was accepted.

### 5.3 The room's stamp

`issued_at` of a sequenced revision is `max(previous_issued_at, now_ms)` with `now_ms` the room host's clock in milliseconds
(the boundary reads it; the core does not, contracts §8). The proposer's own `issued_at` is not used. The stamp is metadata
(ADR-1171 D3): no outcome depends on it, and every client replays with the stamp of the `Sequenced` message.

### 5.4 The core build

The room records the `CoreBuildId` it runs. `Join` with another build is refused with `err:room.build_mismatch` (details:
`room_build`, `client_build`); the client reloads its page, or the desktop application offers its update. When the service
deploys a new core build, an open room keeps its build until it is empty or drained (`Drain { BuildRetired }`), and the next
room of the project starts on the new build (`service/sync.md` §6). Two builds never write one room.

## 6. Sequencing, durability and room restart

### 6.1 The room table: a proposal

The room reads one input at a time from its inbox (ADR-0102). The inbox serves the connections in turn, one waiting input per
connection per round and each connection's inputs in arrival order, so one connection that floods its queue delays the others by
at most one input per round; the total order of `seq` is the order in which the room takes the inputs. For `Propose(P)` from
connection `K` the first row whose condition holds decides. The checks before row 9 are the room boundary's; rows 9 to 11 are
`transition` itself.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `P.actor` is not the actor of `K`, or `P.replica` is not the replica of `K` | `Rejected { err:room.identity_mismatch }`; the connection is closed | `REQ-COL-006` |
| 2 | `K` is a view-only connection (its role holds no `Write` grant) | `Rejected { err:permission.denied }` | `REQ-COL-006` |
| 3 | the token bucket of §10.4 holds fewer tokens than the cost of `P` (`limit.room_proposals_per_second` sustained, `limit.room_proposal_burst` deep) | `Rejected { err:room.rate_limited }` (details `retry_after_ms`) | `REQ-COL-011` |
| 4 | the canonical encoding of `P.command` exceeds the 4 MiB of `commands.md` §5 | `Rejected { err:revision.command_too_large }` | `REQ-COL-011` |
| 5 | `live.room_class(State, P.command)` is `Local` | `Rejected { err:live.not_shareable }` | `REQ-COL-002` |
| 6 | `live.room_class(State, P.command)` is `Refused` | `Rejected { err:live.not_in_room }` | `REQ-COL-002` |
| 7 | the room log holds a record whose proposer actor is `P.actor` and whose origin is `P.origin` | `Accepted { client_seq, seq: Some(n) }` with `n` the record's number; nothing is evaluated, nothing is sequenced, no state changes | `REQ-COL-007` |
| 8 | `P` is quarantined, or the account of `K` caused `limit.room_faults_max` faults within `limit.room_fault_window_ms` (§6.4) | `Rejected { err:room.proposal_faulted }` | `REQ-COL-012` |
| 9 | `transition(State, E)` is `Err(e)`, with `E` the envelope of §6.2 | `Rejected { e }`; no state change, no seq | `REQ-COL-003` |
| 10 | `transition(State, E)` is `Ok` and the project layer is unchanged | `Accepted { client_seq, seq: None }`; the session changes of the transition are kept; no seq | `REQ-COL-003` |
| 11 | `true` | the revision `R` of the transition is appended durably (§6.3); then `Accepted { client_seq, seq: n }` to `K` and `Sequenced(n, ..)` to every connection whose view includes a document `R` moved (§10.2), with `seq = n = last + 1` | `REQ-COL-001`, `REQ-COL-003` |

### 6.2 The envelope of a sequenced proposal

The room builds `E = CommandEnvelope { id, actor: P.actor, replica: P.replica, issued_at: stamp (§5.3), precondition:
P.precondition, mode: Execute, command: P.command }`, with `id = last_command_per_actor[P.actor] + 1` of the room's session
(the proposer's ids are not used; `client_seq` correlates). The room's session holds the member grants of §10.1 and the
bindings of §5.1. No outcome of a `Shared` command depends on any other session datum (INV-COL-005), which is why a client's
replay session of §7.2 reaches the same root.

### 6.3 Durability and order of messages

For row 11 the room appends to the server store, in one atomic batch (`persistence/transactions.md` §3 applied by the server
store of `service/storage.md`): the objects of `R`, the `RefUpdate` of each moved branch, and the room log record
`RoomLogRecord { seq, revision: R, proposer: (actor, replica, client_seq, origin) }`. Only after the batch is durable does the room
send any message about `seq = n`. Sequenced messages are sent to each connection in `seq` order. If the append fails, the
room does not send `n`, rolls its state back to the state after `n - 1` (the state before the transition, which it kept), sends
`Rejected { err:room.store_unavailable }` to the proposer and stops accepting proposals until the store answers again
(`Drain { Maintenance }` after `limit.room_store_retry_ms`).

### 6.4 Restart, drain and faults

- **Restart.** A room that stops for any reason restarts from the durable state: the root of its last `RoomLogRecord`, the
  heads of its `RefUpdate`s and the `issued_at` of its last record, which is the floor of the stamp of §5.3. Its new `epoch` is
  the previous plus 1. Clients reconnect with `Join { confirmed }`; L6 guarantees that `confirmed` is at most the durable `seq`.
  A proposal whose record became durable before the stop and whose `Accepted` was lost is answered by row 7 when its client
  retries it, on the snapshot path as on the catch-up path.
- **Drain.** `Drain` stops new proposals, sequences nothing more, and closes after every connection acknowledged or after
  `limit.room_drain_ms`. Clients keep their pending proposals and propose them to the next room (§12).
- **Faults.** A `transition` that panics in the room is a defect. The room process ends (on wasm or native, contracts §10),
  nothing about the proposal was durable, and the restarted room marks the proposal's `(actor, replica, client_seq)` and its
  command hash as quarantined and records the fault against the proposer's account; a quarantined proposal is refused by row 8 and recorded in the service's defect log. A faulting
  proposal that differs from a quarantined one only slightly is a new proposal, so row 8 also counts faults per account: an
  account that caused `limit.room_faults_max` faults within `limit.room_fault_window_ms` has every further proposal refused by
  row 8 until the window passes, which bounds the restarts one member can force on the room.
- **Idle.** A room with no connection for `limit.room_idle_close_ms` closes. Nothing is lost: every sequenced revision is
  already durable.

## 7. The client

### 7.1 Confirmed and predicted state

A client holds the confirmed state `C` at `seq = c`, the list `Pending` of its proposals not yet answered, in `client_seq`
order, and the predicted state `V`. `V` is what the interface reads.

```noema live.predicted
def live.predicted :: app_state -> array(proposal) -> app_state.
live.predicted(C, Pending) := array.fold(live.predict_one, C, Pending).

def live.predict_one :: app_state -> proposal -> app_state.
live.predict_one(S, P) :=
    case(transition(S, live.local_envelope(S, P)), [ Ok(Next) => fst(Next), Err(_) => S ]).
```

A pending proposal that fails on the current predicted base is skipped in `V` and stays pending: the room decides it (L4). The
effects of a predicted transition are discarded except `Notify` and `Log`; prediction runs no job and writes no store
(§7.4).

| # | Message | Client action | Ref |
|---|---|---|---|
| 1 | `Sequenced(S)` with `S.seq != c + 1` | a gap or a repeat: `S.seq =< c` is dropped (a repeat after reconnect); `S.seq > c + 1` starts resync (§9.2) | `INV-COL-002` |
| 2 | `Sequenced(S)` with `S.pre_root` not the confirmed root | desync: resync (§9.2) | `REQ-COL-005` |
| 3 | `Sequenced(S)` otherwise | apply `S` to `C` by §7.2; `c := S.seq`; if `S.proposer_client_seq` is `Some(k)`, remove `k` from `Pending`; rebuild `V` | `REQ-COL-004` |
| 4 | `Accepted { client_seq: k, seq: None }` | remove `k` from `Pending`; rebuild `V` | `REQ-COL-003` |
| 5 | `Rejected { client_seq: k, error }` | remove `k` from `Pending`; rebuild `V`; show the error with the command's label (a live-editing notice of the interface) | `REQ-COL-003` |
| 6 | `Accepted { client_seq: k, seq: Some(n) }` | a project-scoped client: nothing, the `Sequenced` of `n` carries the removal (it follows or preceded on the same ordered channel), or, when `n =< c` (a retry the room answered from its log), remove `k` from `Pending` now. A document-scoped client receives no `Sequenced` (§10.2): it removes `k` from `Pending` when it has applied the `DocumentAdvanced` of every document `n` moved for it and the `ScopeAdvanced` of `n` when `n` changed a table its documents read, or at once when `n` moved none of its documents and changed none of those tables | `REQ-COL-004`, `REQ-COL-007` |

### 7.2 Applying a sequenced revision

The client applies `S` to its confirmed state by **replay** (`persistence/replay-determinism.md` §3): the replay session of §3.1
there, with `revision.actor`, `revision.replica` and `issued_at` from `S` and the inputs `S.inputs` loaded. The replay session
differs from §3.1 there in one place (ADR-1603): `session.live` is `Some` with `role` `Client` and with `shared` mapping
each document of `pre_root` to the branch `S` moved for it, or to its `main` branch when `S` moved none; the same holds for the
replay of any stored revision whose command is in the namespace `live`, in or out of a room, because without it `cmd:live.undo`
and `cmd:live.redo` would answer `err:live.not_in_room`. The bindings are those of §3.1 there (the revision's actor bound
to the branch it moved), which equal §5.1 for a room revision. No decision of a command reads anything that the revision does not
name (INV-COL-005): in particular no chain of revisions and no head other than those of `inputs`.
The client compares its resulting `ProjectRoot` hash with `S.root` (§9.2). When replay cannot run because an object of `pre_root` or of
`S.inputs` is not held, the client fetches the missing objects by sync (`service/sync.md` §3) and replays; when the client is
document-scoped (§10.2) it never replays and instead loads the document values the room names. Either way the confirmed state
after `S` is the state of root `S.root`.

### 7.3 Join and catch-up

| # | `Join` | Room answer | Ref |
|---|---|---|---|
| 1 | build differs | `Refused { err:room.build_mismatch }` | `REQ-COL-009` |
| 2 | the account has no view right on the project or on any document of it | `Refused { err:permission.denied }` | `REQ-COL-006` |
| 3 | the room's connection count is `limit.room_connections_max`, or its connections with a write role are `limit.room_editors_max` and this one has a write role | `Refused { err:room.full }` | `REQ-COL-011` |
| 4 | `confirmed = c` with `c > 0`, `confirmed_root` equal to the room's root at `c`, and `seq - c =< limit.room_replay_window` | `Welcome`, then `CatchUp { from: c + 1 }` and the sequenced messages `c + 1 ..= seq` from the room log | `REQ-COL-008` |
| 5 | `true` | `Welcome` with the room's `root` and heads; the client loads that root by sync (snapshot) and sets `C` to it | `REQ-COL-008` |

The room keeps the last `limit.room_replay_window` sequenced messages in memory and reads older ones from the room log for row 4
only within the window. The client's pending proposals survive a reconnect: after `Welcome` they are proposed again in order
with new `client_seq` values and with their **unchanged `origin`**. A proposal that the room had already sequenced (its
`Accepted` was lost with the old connection) is answered by §6.1 row 7 from the room log, on the catch-up path and on the
snapshot path alike, and is removed from `Pending` by §7.1 row 6; it is never applied twice. In a catch-up the copy of the
`Sequenced` message that carries `proposer_client_seq` is sent to the new connection when the record's origin replica is the
replica the connection holds or the lease it presented.

### 7.4 Effects in a room

| Effect of a sequenced transition | In the room | In a client's replay | In a client's prediction |
|---|---|---|---|
| `Store` | written to the server store (§6.3) | discarded (the room wrote it) | discarded |
| `Job`, `CancelJob` | run by the server's job pool; the result enters as `cmd:effect.result` of the actor `system`, sequenced like any proposal | discarded | discarded |
| `Emit` | delivered to the room's subscribers (the service audit, `service/security-abuse.md`) | discarded | discarded |
| `Log` | the room's log | discarded | kept (local log) |
| `Notify` | discarded | discarded | kept |
| `Gpu`, `Timer`, `Clipboard`, `WriteFiles`, `PickFile`, `OpenExternal`, `SampleWindowPixel`, `SampleDesktopPixel` | a `Shared` command never returns one: a command that does is a defect of its owner, recorded in the defect log, and the effect is not run | discarded | discarded |

A `cmd:effect.result` of a room job is sequenced with the actor `system` and the room's replica 0 is never used: the room
has its own registered replica for system allocations (ADR-1601). A job output larger than `JOB_OUTPUT_INLINE_MAX` is a
content-addressed blob (ADR-0113) that clients fetch by hash before replay.

## 8. Concurrent commands on the same entity

Every proposal is decided by its own decision table on the room's state when it is sequenced (L4). The table below is not a
second rule: it lists what that means for the cases that concurrency produces, so that tests and the interface can rely on
it. "First" and "second" are `seq` order.

| # | Case | Example | Outcome | Ref |
|---|---|---|---|---|
| 1 | different entities | A recolours layer 1, B moves layer 2 | both apply | `REQ-COL-003` |
| 2 | the same field set twice | A and B set the opacity of one layer | both apply; the second value stands; both revisions are in history; A's client shows an "overwritten by" notice when a sequenced revision of another actor changes a key that A's newest revision changed (§8.1) | `REQ-COL-003` |
| 3 | composing edits | A and B draw strokes on one cel | both apply, in `seq` order: the second stroke is drawn over the first | `REQ-COL-003` |
| 4 | edit after delete | A deletes a layer, then B's edit of it is sequenced | B is refused by its own code (`err:layer.not_found`) | `REQ-COL-003` |
| 5 | delete after edit | B edits a layer, then A deletes it | both apply; B's `live.undo` of the edit is then refused (`err:live.undo_conflict`, `ModifiedRemoved`); A's undo of the delete restores the layer with B's edit | `REQ-COL-015` |
| 6 | unique names | A and B both create a branch named `x` | the second is refused by `branch.create` (`err:branch.name_exists`) | `REQ-COL-003` |
| 7 | structure | A parents node P under Q, B parents Q under P | the second is refused by the cycle rule of its command | `REQ-COL-003` |
| 8 | expected heads | a proposal carries `Precondition::DocumentHead` | refused with `err:app.precondition_failed` when the shared head moved since; the interface sends this precondition only for merge and for commands the user confirmed on a reviewed state | `REQ-COL-003` |
| 9 | ids | A and B both create layers | no collision: different replicas (§5.2) | `INV-COL-003` |
| 10 | registry and content | A deletes a document while B edits it | the second is refused by its own code (`err:document.not_found` or `err:document.not_open`) | `REQ-COL-003` |

### 8.1 Overwrite notice

`live.overwritten(C, S, A)` holds when the sequenced revision `S` is not by `A`, and some `DiffKey` changed by `S` (by the
diff of `diff-merge.md` §1 between `pre_root` and `root` of `S`) is also changed by the newest revision of `A` on the same shared
branch that is newer than `A`'s last view of that key. It drives the notice only. It never changes an outcome.

## 9. Convergence

### 9.1 Statement and argument

For every room and every `n`, every client that has applied `seq = n` has the confirmed `ProjectRoot` hash `root(n)` of the room,
and therefore the same `state_hash` (ADR-1109: `ProjectRoot` is the content-addressed image of the project state, and equal roots
mean equal canonical encodings of every object named by them). The argument is induction on `n`:

1. `n = 0`: a client's confirmed state is loaded from the room's root (§7.3 row 5), or it is the state it confirmed for the
   same root (row 4, `confirmed_root` checked).
2. Step: the room records `R(n)` with `pre_root(n) = root(n - 1)` (INV-COL-001: nothing in a room changes the project
   without a revision, because the commands that would, undo, checkout, fast-forward onto shared branches and revert, are
   `Refused` by §4, a `Private` or `Local` command is never sequenced, and every actor of the room is bound to the shared
   branches, so `pre_root` and `root` are the room's roots and not the view of an actor on another branch, §5.1). The client holds `root(n - 1)` and checks `pre_root(n)` against it (§7.1 row 2). It replays `R(n)`
   from `pre_root(n)` with the stored envelope fields and inputs; REQ-PER-096 gives `root(n)`. Or it loads `root(n)`.
3. Order: every client applies `1, 2, ..., n` in order, each once (§7.1 row 1, INV-COL-002).

The predicted state does not take part (L9). Session data (bindings, undo cursors, selection, presence) is not part of the
statement: it is not in `ProjectRoot`. The step needs that no outcome depends on session data the client's replay session
does not have: the room's `last_command_per_actor`, its residency, its grants and its `session.live` are not read by any
`Shared` command's decision beyond what the revision names (INV-COL-005; the replay session of §7.2 carries `session.live`).

### 9.2 Desync detection and recovery

A **desync** is any of: the client's replay result differs from `S.root`; `S.pre_root` differs from the client's confirmed root;
a `seq` gap; replay fails with an error that the room did not have. The client then:

| # | Step | Ref |
|---|---|---|
| 1 | stops proposing; keeps `Pending` | `REQ-COL-005` |
| 2 | sends `DesyncReport { seq, expected: S.root, actual, build, command_hash }`; the room drops the report when `expected` is not the room's root at `seq`, and drops reports beyond `limit.desync_resyncs_max` per `limit.desync_window_ms` per account; the service records a kept report as an unverified determinism claim attributed to the account | `REQ-COL-005` |
| 3 | loads `S.root` (or, for a gap, the room's current root by a new `Join` with `confirmed = 0`) by sync and sets `C` to it | `REQ-COL-005` |
| 4 | rebuilds `V` from `C` and `Pending`; resumes proposing | `REQ-COL-005` |
| 5 | if this was the `limit.desync_resyncs_max`-th resync within `limit.desync_window_ms`, it instead leaves the room read-only and shows a stop notice ("This device keeps disagreeing with the shared project. Reload to continue editing."); the pending proposals are kept for §12 | `REQ-COL-005` |

The room never changes its state because of a client's report, and a report never reaches another client. A desync of the room against its own durable log (a restart
whose replay of the last record does not give its `root`) stops the room with `Drain { Maintenance }` and is a defect.

## 10. Authority and security in a room

### 10.1 Identity and grants

- The connection's actor is the account's `ActorId` (ADR-1601); the service authenticates the connection
  (`service/accounts.md`) and the room never takes an actor from a message (§6.1 row 1).
- The room's runtime holds, for each member actor, the permission entry the service installs as `Host` through
  `cmd:permission.apply_profile` with the profile of the member's role at the scope of the share (`service/sharing.md` §4;
  `editor`, `reviewer`). Members are `Agent`-trust actors with explicit grants (ADR-1610). Every `Shared` proposal is authorized
  inside `transition` (L3), so a role change or a revocation takes effect at the next proposal in inbox order.
- A revocation (`service/sharing.md` §7) reaches the room as an inbox input: the member's permission entry is removed, the
  actor is evicted from the room's `last_command_per_actor` (`evict_actor`, `architecture/state-model.md` §2.5) so that members
  that came and went never fill `ACTORS_MAX`, and its connections receive `Refused { err:room.revoked }` and are closed, within
  `limit.revocation_close_ms` of the service committing the revocation. From the input on, the room sends the member's
  connections nothing (no `Sequenced`, `DocumentAdvanced`, presence, member list or answer except the `Refused`), so the close
  delay is not a window in which data still flows. A proposal sequenced before the input stands; one after it is refused by
  authorization.
- A change of role or of share (a document share removed, a project share narrowed to documents) is also an inbox input. It
  recomputes the view of the member's connections and filters every later message by the new view; what the member already
  received stays with it, as it does after any permission change (`security/capabilities.md`). A member whose view loses a
  document stops receiving `DocumentAdvanced`, presence and errors about it from the input on.

### 10.2 What each member receives

| View of the connection | Receives | Never receives |
|---|---|---|
| `Project` (a project share) | every `Sequenced`, every object of the project by sync, presence of every document, every member | |
| `Documents(D)` (document shares only) | `Welcome` with `root` `None`, the heads of the branches of documents of `D` only, and the members who hold a share of a document of `D`; `DocumentAdvanced` for each sequenced revision that moved a document of `D`; `ScopeAdvanced` for each sequenced revision that changed a project-scope table that a document of `D` reads after that revision (the table's new value only, never the revision or the names of other tables);  the document values of `D` and the objects they reach; the project-scope tables (libraries) that the documents of `D` read (`service/sharing.md` §3); presence on documents of `D`; its own `Accepted` and `Rejected` | `Sequenced` (the command and the `ProjectRoot` name every document), `Revision` and `ProjectRoot` objects, the project root hash, heads of other documents' branches, presence on other documents, names of members of other documents' shares |

Three rules keep a document-scoped member from learning about documents outside `D`. (1) A proposal that addresses a document
outside `D`, or a document id that does not exist, is answered `err:permission.denied` with no detail, so existence is not
revealed (the `err:document.not_found` of the command's own table is never sent to such a connection for an id outside `D`).
(2) Every error detail sent to the connection (`conflicts` of an undo or merge, `issues` of a validator, `expected`/`actual` of a
precondition) is cut to keys, documents and heads inside `D`; a `Rejected` whose detail cannot be cut is answered `err:permission.denied`.
(3) A presence update names a document and ids: the room drops one whose document is outside the sender's own view, so presence
cannot be used to probe other documents (§11).

A document-scoped member applies `DocumentAdvanced` by loading the document value (§7.2) and compares its document hash with
the message: its convergence statement is per document (REQ-COL-004, AC-COL-004.3). Its proposals may address only documents
of `D` (authorization at Document scope refuses the rest); its undo is computed by the room (live-undo.md §4), and it shows
the result without a prediction.

### 10.3 Agents and other users' content

- Agents never hold a room connection (L12): the room refuses a connection whose account session is an agent session
  (`err:room.agent_not_allowed`). Presence is never sent to an agent and never readable by an MCP tool.
- An agent's branch, and a member's private branch (§12), is merged into a shared branch only by a member's `branch.merge`
  proposal, which the room authorizes with the member's `BranchMerge` grant (the `editor` profile does not hold it;
  `service/sharing.md` gives it to owners and to editors the owner allows). The registry check of the merge is the amended
  one of `persistence/diff-merge.md` §2 (ADR-1603 item 10): it compares only the project scope, the document list and the
  branch definitions that the source's history names, and the merged root keeps the target's registry with every
  `id_counters[r]` raised to the larger value of the two heads. The rule is the same in and out of a room, so a merge revision
  replays without any room state. Without it no private branch could ever be merged into a shared branch that kept moving.
- Content that one person wrote reaches another person's agent only through the hosted MCP rules of `service/hosted-mcp.md`
  (marked untrusted and attributed).

### 10.4 Rates and sizes

Each connection has a token bucket of `limit.room_proposal_burst` tokens refilled at `limit.room_proposals_per_second`. A
proposal takes `1 + ceil(bytes / limit.room_proposal_cost_bytes)` tokens, with `bytes` the canonical encoding of its command,
and `limit.room_heavy_cost` tokens when it is `live.undo`, `live.redo`, `branch.merge` or `revision.revert` (the commands that
walk or merge whole documents); so a stream of large or heavy commands is bounded in bytes broadcast and in room time, not only
in count. A proposal costs at most the per-command fuel of `security/resource-limits.md` §3 in the room. The inbox serves
connections in turn (§6.1). The presence rate is §11. Limits apply per connection and per account (the account's connections
share one bucket of twice the size).

## 11. Presence

### type:PresenceState — One connection's presence

- **Owner:** COL

```rust
pub struct PresenceState {
    pub actor: ActorId,
    pub connection: u32,                    // room-assigned, unique among the room's open connections
    pub document: Option<Id<Document>>,     // the document the person is looking at
    pub cursor: Option<PresencePoint>,      // in the document space of the active view (canvas pixels or scene units)
    pub selection: Vec<Id<Node>>,           // at most limit.presence_selection_max ids; existing ids only
    pub viewport: Option<PresenceRect>,
    pub tool: Option<ToolId>,
    pub gesture: Option<GesturePreview>,    // the in-progress stroke or drag, at most limit.presence_bytes_max encoded
    pub colour: u8,                          // index into the design system's presence palette, assigned by the room
}

pub struct PresenceUpdate { pub state: PresenceState }      // the room overwrites actor, connection and colour
pub struct PresencePoint { pub view: ViewKey, pub x: i64, pub y: i64 }
pub struct PresenceRect { pub view: ViewKey, pub x0: i64, pub y0: i64, pub x1: i64, pub y1: i64 }
pub enum GesturePreview { Stroke { points: Vec<(i32, i32)>, tool: ToolId }, Drag { nodes: Vec<Id<Node>>, dx: i64, dy: i64 } }
```

Rules:

- A client sends at most `limit.presence_rate_hz` updates per second; the room keeps the newest per connection and relays
  the changed ones at most `limit.presence_rate_hz` times per second to every connection whose view includes the document.
  Older updates are dropped, never queued.
- Presence never enters `AppState` (L11): the boundary keeps the newest `PresenceState` of each other connection and hands it to
  the interface in `HostSnapshot`. No command reads presence, and no command is ever issued because of it.
- An update whose `document` is outside the sender's view is dropped and counted, like an oversized one, and an id of
  `selection` or of a `Drag` that is not a node of that document is dropped from the update before it is relayed.
- An update larger than `limit.presence_bytes_max` or naming more than `limit.presence_selection_max` ids is dropped and counted;
  the room closes a connection after `limit.presence_drops_max` dropped updates in a minute (`err:room.rate_limited`).
- Presence of a connection is removed when it leaves or is closed. Nothing of it is stored or audited.
- A gesture preview is drawn by the receiving interface as an overlay; it never changes the project. When the gesture ends, the
  command (one per gesture: the stroke on release, the transform on drop) is proposed like any other.

## 12. Offline and rejoin

While a client has no room connection it keeps editing the predicted state: commands of class `Shared` are appended to
`Pending` (the **offline queue**), persisted in the client's local store after each append (`service/sync.md` §5), and
`Local` commands apply as usual.

| # | Situation at rejoin | Action | Ref |
|---|---|---|---|
| 1 | the queue holds at most `limit.offline_queue_max` commands and `limit.offline_queue_bytes_max` bytes | after `Welcome`, the commands are proposed again in order (§7.3), each with the `origin` it was first given and each decided by the room on the current state (L4). The first `Rejected` pauses the queue and the client shows the offline-conflict dialog with three choices: skip this command and continue; save the rest to a branch (row 3); discard the rest. Skipping a command also skips, and lists in the dialog before the choice is confirmed, every later queued command that names an id the skipped command allocated (the client knows them from its prediction), so a dependent command is not proposed to be refused one by one | `REQ-COL-010` |
| 2 | the queue exceeds a limit of row 1 | the client does not propose it; it offers only row 3 or discard | `REQ-COL-010` |
| 3 | save to a branch | the client proposes `branch.create { document, name: "offline/<n>", from: base }` for each document the remaining commands address, with `base` the shared head at the queue's `base_seq` (the smallest free `n`); when that is `Accepted` it binds each document to its branch with `cmd:live.bind` in its own runtime (a `Local` command, live-undo.md §2) and applies the remaining commands to the branch in its own runtime, from the state of `base`; they are `Private` commands and are never proposed (L17). The ids they allocate are those of the replica they were predicted with, so the client marks that replica `private_allocations` (§5.2), keeps the branch up to date by the pushes of its owner (`service/sync.md` §4), and binds the documents back to the shared branch with `cmd:live.bind { document, branch: None }`. The work is then an ordinary branch, merged by a `branch.merge` proposal, whose registry rule is §10.3 | `REQ-COL-010` |
| 4 | the room's root at the client's `confirmed` is no longer reachable (the project was deleted or purged) | `Refused { err:room.project_gone }`; the client offers to export the queue's predicted state as a new local project | `REQ-COL-010` |

A command in the queue that allocated ids allocates the same ids in the room when every earlier queued command was accepted
(§5.2 row 4: the lease carries the counters of the replica after each queued command), so later queued commands that name those
ids still apply, also when the room had already sequenced a prefix of the queue before the connection broke. After a refused
command, later commands that name its ids are refused by their own codes (`not_found`), which row 1 avoids proposing.

## 13. Mapping onto revisions, history, branches and determinism

| Concept | In a room |
|---|---|
| Revision | one per sequenced command; `actor`, `replica` of the proposer, `issued_at` of the room; `parents` the previous heads of the moved shared branches; the room is the only writer, so the chain of each shared branch is linear except for `branch.merge` (two parents) |
| Room log | service data (`RoomLogRecord`); maps `seq` to revision; not part of the project and not in any hash; the revision chain alone reproduces the project |
| Branches | shared branches as §5.1; private branches of members and agent branches are created by sequenced `branch.create` (a `Registry` revision on `project`) and moved by sync pushes of their owner (`service/sync.md`), never by the room; the revisions of a private branch are revisions of the owner's runtime, with the owner's view as `pre_root` and `root`, and are not part of the room's order (L17) |
| Undo | `live.undo`, `live.redo` (new revisions of kind `Undo`, live-undo.md); the per-branch `UndoCursor` of `history-undo.md` is not used for a shared branch while in a room; after the room, the rebuild of `history-undo.md` §6 skips revisions of other actors (live-undo.md §5) |
| Determinism contract | unchanged: `transition` is the same pure function (contracts §2, §10); the room adds an order, a stamp and a replica, all recorded in the revision, so replay of any sequenced revision is the ordinary replay of REQ-PER-096 |
| Async collaboration | unchanged: a member may work on a private branch without a room and merge later (`service/sync.md` §4) |

## 14. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.room_connections_max` | `200` | connections per room | `REQ-COL-011` |
| `limit.room_editors_max` | `50` | write-role connections per room | `REQ-COL-011` |
| `limit.room_replay_window` | `4096` | sequenced messages kept for catch-up | `REQ-COL-008` |
| `limit.room_proposals_per_second` | `30` | proposals per second per connection, sustained | `REQ-COL-011` |
| `limit.room_proposal_burst` | `120` | proposals, token-bucket size | `REQ-COL-011` |
| `limit.room_pending_max` | `256` | unanswered proposals per connection; beyond it the client holds new ones in the offline queue | `REQ-COL-011` |
| `limit.room_idle_close_ms` | `300000` | milliseconds | `REQ-COL-012` |
| `limit.room_drain_ms` | `30000` | milliseconds | `REQ-COL-012` |
| `limit.room_store_retry_ms` | `10000` | milliseconds | `REQ-COL-012` |
| `limit.revocation_close_ms` | `5000` | milliseconds | `REQ-COL-006` |
| `limit.offline_queue_max` | `10000` | commands | `REQ-COL-010` |
| `limit.offline_queue_bytes_max` | `67108864` | bytes (64 MiB) | `REQ-COL-010` |
| `limit.room_proposal_cost_bytes` | `65536` | command bytes per extra token (§10.4) | `REQ-COL-011` |
| `limit.room_heavy_cost` | `8` | tokens for `live.undo`, `live.redo`, `branch.merge`, `revision.revert` | `REQ-COL-011` |
| `limit.room_faults_max` | `3` | faults per account per window before its proposals are refused | `REQ-COL-012` |
| `limit.room_fault_window_ms` | `3600000` | milliseconds | `REQ-COL-012` |
| `limit.undo_status_max` | `64` | newest undo entries whose status the query computes | `REQ-COL-016` |
| `limit.presence_rate_hz` | `20` | updates per second per connection | `REQ-COL-013` |
| `limit.presence_bytes_max` | `4096` | bytes per encoded update | `REQ-COL-013` |
| `limit.presence_selection_max` | `256` | ids per update | `REQ-COL-013` |
| `limit.presence_drops_max` | `120` | dropped updates per minute before the connection is closed | `REQ-COL-013` |
| `limit.desync_resyncs_max` | `3` | resyncs per window before the client stops editing | `REQ-COL-005` |
| `limit.desync_window_ms` | `3600000` | milliseconds | `REQ-COL-005` |
