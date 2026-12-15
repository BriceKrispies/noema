# Sync: exchanging objects and heads with the service

Owner: SVC. Decisions: ADR-1602 (`eff:Sync`, `StoreLocation::Remote`), ADR-1601 items 3 and 4 (actors and replicas of pushed
revisions), ADR-1607 (schema cut-over). Basis: `persistence/pack-format.md`, `persistence/replay-determinism.md`,
`persistence/revisions-branches.md` §9 (fast-forward), `collaboration/index.md` (rooms own the shared branches while open).

## 1. Model

Sync is git-like. The client asks for the heads, fetches the objects it lacks by hash, and pushes objects and head moves with the
heads it expects. The server verifies every pushed revision by replay before it moves a head. Sync is used for: opening a hosted
project (fetch), asynchronous work on private branches (push and fetch), agent branches written by hosted agents, uploading a local
project, and the snapshot and catch-up objects of a room join (`collaboration/index.md` §7.3). While a room is open, the shared
branches and the `project` branch move only through the room (L1 of `collaboration/index.md`).

## 2. The effect

### type:SyncRequest

- **Owner:** SVC

```rust
pub enum SyncRequest {
    Heads { project: Id<Project> },
    Fetch { project: Id<Project>, want: Vec<ContentHash> },                 // at most limit.svc_fetch_objects_max hashes
    FetchDocument { project: Id<Project>, document: Id<Document>, at: Option<RevisionRef> },  // document-scoped members (§3)
    Push { project: Id<Project>, objects: Vec<ObjectBlob>, updates: Vec<HeadUpdate> },
    Upload { name: String, objects: Vec<ObjectBlob>, heads: Vec<(BranchId, RevisionRef)> },  // a local project becomes hosted
}

pub struct HeadUpdate { pub branch: BranchId, pub expected_old: Option<RevisionRef>, pub new: RevisionRef, pub reason: RefReason }
pub struct ObjectBlob { pub hash: ContentHash, pub bytes: Arc<[u8]> }       // the canonical object bytes; at most OBJECT_BYTES_MAX

pub enum SyncOutput {
    Heads { heads: Vec<(BranchId, RevisionRef)>, live: bool, schema: SchemaVersion },
    Objects { objects: Vec<ObjectBlob>, missing: Vec<ContentHash> },
    Pushed { heads: Vec<(BranchId, RevisionRef)> },
    Uploaded { project: Id<Project> },
}
```

`Effect::Sync` results re-enter the core as `cmd:effect.result` with `SyncOutput` or a failure whose code is one of §8. A large
push or fetch is split by the boundary into requests of at most `limit.svc_push_bytes_max` bytes; each part is atomic, and a push's
head updates are applied only in its last part, after every object of the push is stored and verified.

## 3. Fetch

**Service table: sync.fetch.** Payload `{ project: Id<Project>, want: Vec<ContentHash> }`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ svc.project_visible(State, Principal, Project)` | `err:sync.not_found` | `REQ-SVC-008` |
| 2 | `svc.view_scope(State, Principal, Project) \== WholeProject()` | `err:sync.document_scope` | `REQ-SVC-008` |
| 3 | `array.len(Want) > limit.svc_fetch_objects_max` | `err:sync.too_many_objects` | `REQ-SVC-008` |
| 4 | `true` | `ok(State, svc.fetched(State, Project, Want), [Objects(svc.get_objects(Project, Want))])` | `REQ-SVC-008` |

`svc.project_visible` holds when `effective(Principal, Project, _)` (`sharing.md` §4) gives any role on the project or on one of its
documents and the project is `Active`; a project that is not visible and a project that does not exist give the same code, so
existence is not revealed. A document-scoped member never fetches by hash (row 2): it uses `FetchDocument`, which returns the
closure of one document value and of the project-scope tables (`persistence/library-scope.md`) at a head or a revision it may see,
walked by the server; it never returns a `Revision` or `ProjectRoot` object (`collaboration/index.md` §10.2).

## 4. Push

**Service table: sync.push.** Payload `{ project: Id<Project>, objects: Vec<ObjectBlob>, updates: Vec<HeadUpdate> }`. `Pusher` is the
account of `Principal`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ svc.project_visible(State, Principal, Project)` | `err:sync.not_found` | `REQ-SVC-009` |
| 2 | `\+ svc.objects_hash_match(Objects)` | `err:sync.object_corrupt` | `REQ-SVC-009` |
| 3 | `svc.new_revisions_by_other(Objects, Pusher)` | `err:sync.foreign_actor` | `REQ-SVC-009` |
| 4 | `svc.replica_of_other_account(State, Objects, Pusher)` | `err:sync.foreign_replica` | `REQ-SVC-009` |
| 5 | `svc.schema_differs(State, Project, Objects)` | `err:sync.schema_mismatch` | `REQ-SVC-012` |
| 6 | `svc.room_open(State, Project) and svc.updates_touch_live(State, Project, Updates)` | `err:sync.branch_live` | `REQ-SVC-009` |
| 7 | `svc.updates_not_permitted(State, Pusher, Project, Updates)` | `err:permission.denied` | `REQ-SVC-009` |
| 8 | `svc.expected_heads_stale(State, Project, Updates)` | `err:sync.head_moved` | `REQ-SVC-009` |
| 9 | `svc.not_fast_forward(State, Project, Updates)` | `err:branch.not_fast_forward` | `REQ-SVC-009` |
| 10 | `array.len(svc.new_revisions(State, Project, Objects)) > limit.svc_push_revisions_max` | `err:sync.push_too_large` | `REQ-SVC-009` |
| 11 | `svc.quota_exceeded(State, Pusher, Project, Objects)` | `err:svc.quota_exceeded` | `REQ-SVC-013` |
| 12 | `svc.verify(State, Pusher, Project, Objects) == Mismatch(R)` | `err:sync.replay_mismatch` | `REQ-SVC-010` |
| 13 | `svc.verify(State, Pusher, Project, Objects) == Unauthorized(R)` | `err:sync.unauthorized_revision` | `REQ-SVC-010` |
| 14 | `true` | `ok(svc.pushed_state(State, Project, Objects, Updates), svc.pushed_result(State, Project, Updates), [Objects(svc.put_objects(Project, Objects)), Refs(svc.cas_heads(Project, Updates)), Audit(svc.audit_push(Pusher, Project, Updates, Now))])` | `REQ-SVC-009`, `REQ-SVC-010` |

Definitions:

- `svc.new_revisions_by_other(Objects, Pusher)` holds when a `Revision` object of the push that the server does not hold names an
  `actor` other than `Pusher` (ADR-1601 item 3). Revisions of an agent session the pusher opened are pushed by the service itself
  (`hosted-mcp.md` §3), never by a client.
- `svc.replica_of_other_account` holds when such a revision names a replica registered to another account. A replica the server
  has not seen is registered to `Pusher` for this project by the step (`accounts.md` §5).
- `svc.updates_touch_live` holds when an update names a shared branch of the project (`ProjectRecord.live_branch`) or the `project`
  branch.
- `svc.updates_not_permitted` holds when an update moves a branch that is neither owned by `Pusher` (`BranchDef.owner`, ADR-1610
  item 3) nor, with no room open, a shared or `project` branch on which `Pusher` holds `Write` at the branch's scope (an editor or
  the owner); or when an update has reason `Undo`, `Redo` or `GoTo` on a branch `Pusher` does not own.
- `svc.not_fast_forward` holds when an update of reason `Commit` or `FastForward` names a `new` revision whose ancestry does not
  contain `expected_old` (`revisions-branches.md` §9 walk, bounded by `limit.per_dag_walk_max`).
- `svc.verify` runs as a `Verify` job in the sandbox of `security-abuse.md` §6: for each new revision, in an order that respects
  `parents`, it replays the revision (`replay-determinism.md` §3) and compares the root (`Mismatch(R)` names the first failing
  revision), and it runs `authorize` for the revision's command with `Pusher`'s grants at the share scope (not the replay session's
  universal grant) (`Unauthorized(R)`). A revision of a `project.import` baseline is accepted only in an `Upload`.

**Upload.** `Upload` creates a project owned by the uploader, with `ProjectRecord.uploaded` recording the uploader and the heads. Its
revisions may carry `actor = "user"` and any replica (ADR-1601 item 4); they are verified by replay like a push, except the
`project.import` baselines, which are checked by the import validators (`persistence/import-export.md` §3). From then on, the
ordinary push rules apply.

## 5. Local replicas and the offline queue

A hosted project opened by a client is a `StoreLocation::Remote` whose cache pack is the client's local replica (ADR-1602 item 2):
the desktop application's cache directory or the browser's OPFS. The client's offline queue (`collaboration/index.md` §12) is stored
in that pack as records of kind `Command` appended after each queued command.

| Member's rights | Local replica |
|---|---|
| `download_full` held | kept between sessions; the person may also save the project as a file |
| `download_full` not held | kept only while the account has a role on the project and is signed in on that device; deleted at sign-out, at revocation (on the client's next contact) and when the share ends. Offline editing works for the session in which the project was opened and for the queue; it does not survive sign-out. This is a product control: a modified client can keep the data (ADR-1605 item 4) |

## 6. Version skew

- Each client build and each room states the schema range it reads and the schema it writes (`persistence/evolution.md`, ADR-1471).
  A project's `schema` is its current schema. A push or a room join from a build that writes another schema is refused
  (`err:sync.schema_mismatch`, `err:room.build_mismatch`); the client offers its update.
- A hosted project moves to a newer schema only by the owner's `svc.project_migrate` request after a build with that schema is
  deployed; it runs the migration of `persistence/migration.md` on the server, as a new history of the project's objects through
  the migration map, and older builds can then open the project read-only (ADR-1471). No migration happens implicitly.
- After the cut-over of ADR-1607 every schema change follows this section.

## 7. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.svc_fetch_objects_max` | `4096` | object hashes per fetch request | `REQ-SVC-008` |
| `limit.svc_push_bytes_max` | `268435456` | bytes per push part (256 MiB) | `REQ-SVC-009` |
| `limit.svc_push_revisions_max` | `4096` | new revisions per push | `REQ-SVC-009` |

## 8. Errors

The codes of this file are in [errors.md](errors.md) §4.
