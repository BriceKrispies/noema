# The service data model: projects, documents, objects, refs and deletion

Owner: SVC. Decisions: ADR-1600 item 2 (the server's store is the durable truth), ADR-1604 (encrypted at rest), ADR-1605 (sharing
unit), ADR-1606 (soft delete, grace, purge). Basis: `persistence/pack-format.md` (objects and `RefUpdate`),
`persistence/revisions-branches.md` (revisions, branches), `persistence/dependencies-cache-gc.md` §2 (reachability).

## 1. What the server stores

The server stores, per hosted project, exactly what a local pack stores (`persistence/pack-format.md`): content-addressed objects
(`ProjectRoot`, `Document`, `Revision` and their children) and the heads of branches. It adds service records that are not project
data: the project record, shares, the room log, upload records and the audit log. A project on the server and the same project in a
client's pack are the same objects under the same hashes, so moving a project between the desktop, the browser and the server
copies objects and never converts them.

## 2. Records

### type:ProjectRecord

- **Owner:** SVC

```rust
pub struct ProjectRecord {
    pub project: Id<Project>,              // the core project id; unique on the server
    pub owner: ActorId,                    // exactly one owner account (sharing.md §2)
    pub name: String,                      // a copy of the project's name for lists; the project root is the truth
    pub live_branch: OrdMap<Id<Document>, BranchId>,  // the shared branch of each document (collaboration/index.md §3); default the document's `main`
    pub schema: SchemaVersion,             // the project's schema (sync.md §6)
    pub state: ProjectLifecycle,
    pub created_at: Timestamp,
    pub uploaded: Option<UploadRecord>,    // set when the project came from a local pack
    pub bytes: u64,                        // stored object bytes of the namespace, for quotas
}

pub enum ProjectLifecycle {
    Active,
    Deleted { at: Timestamp, by: ActorId },     // soft-deleted; restorable until at + limit.svc_delete_grace_days
    Purged { at: Timestamp },                   // tombstone: objects, refs, logs removed and the data key destroyed
}

/// Who uploaded a project that existed locally before it was hosted; attributes its `actor = "user"` revisions (ADR-1601 item 4).
pub struct UploadRecord {
    pub by: ActorId,
    pub at: Timestamp,
    pub heads: Vec<(BranchId, RevisionRef)>,    // the heads at upload: every revision reachable from them with actor `user` is the uploader's
}
```

**Documents.** The document list, names and kinds are the project's own registry in its `ProjectRoot`
(`persistence/revisions-branches.md`); the service keeps no second list. It keeps, per document, only the shared branch
(`live_branch`) and the shares whose scope is that document (`sharing.md` §3).

**Assets.** An asset lives in its document (ADR-0211, ADR-1468). The service has no asset record; sharing an asset alone is
"copy into my project" (`project.import` with `Copy`, ADR-1605 item 1).

## 3. Objects and refs

- **Namespaces.** Objects are stored per project: the key of an object is `(project, ContentHash)`. The same content in two
  projects is stored twice. There is no global deduplication, so no request can learn whether another project holds an object
  (the existence oracle of gap analysis §5.4), and a purge never touches another project (ADR-1606 item 2).
- **Encryption.** Each object and ref is encrypted with the project's data key before it is written (ADR-1604; security-abuse.md §5).
- **Refs.** The head of each branch is a row `(project, branch) -> RevisionRef` changed only by compare-and-set with the expected
  old value (the `expected_old` of a `RefUpdate`, `pack-format.md` §4.2). A room appends its revision objects, ref updates and log
  record in one atomic batch (`collaboration/index.md` §6.3).
- **Room log.** `RoomLogRecord` rows per project (`collaboration/index.md` §6.3) are kept while any of the following holds: the record
  is within the last `limit.room_replay_window` records; or it names a revision reachable from a head. They are not project data and
  are deleted with the project.
- **Reachability.** The roots of a project are the heads of its branches, its pins (`ProjectRoot::pins`, ADR-0875) and the revisions
  named by its room log records. Objects not reachable from a root are removed by the service's compaction, which applies
  `persistence/dependencies-cache-gc.md` §2 per namespace.

## 4. History on the server

The server's history is the revision DAG the clients and rooms wrote. It is never rewritten: a verified push or a room append adds
objects and moves heads; nothing else changes an object. A head moves backwards only by a `RefUpdate` with reason `Undo` or `Redo`
pushed by the owner of a private branch (`history.undo` with `UndoOwnBranch`, ADR-1610), which the sync rules allow only on branches
the pusher owns (`sync.md` §4).

## 5. Deletion and purge

| # | Request | Allowed to | Outcome | Ref |
|---|---|---|---|---|
| 1 | `svc.project_delete { project, confirmed: true }` | the owner | `state := Deleted`; the project leaves every list; its room drains (`Drain { ProjectDeleted }`); syncs and MCP sessions on it are closed; links stop working; audit record | `REQ-SVC-007` |
| 2 | `svc.project_restore { project }` | the owner, while `Now` is before `at + limit.svc_delete_grace_days` days | `state := Active`; shares, links and the room log are as they were; audit record | `REQ-SVC-007` |
| 3 | the service's purge timer | `Service`, at the end of the grace period | objects, refs, room log, shares, links and invites of the project are deleted; the data key is destroyed (`Kms(Destroy)`); the record becomes the tombstone `Purged`; audit record kept | `REQ-SVC-007` |
| 4 | `svc.purge_document_history { project, document, confirmed: true }` | the owner | refused while a room is open (`err:svc.room_open`); otherwise a new project is created holding the current values of every document and no earlier history for `document` (a `project.import` with `Copy` semantics into a new project id); shares and links are copied; the old project is soft-deleted as row 1 | `REQ-SVC-007` |

Copies downloaded or cached on members' devices are not affected by any row (ADR-1605 item 4).

## 6. Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.svc_delete_grace_days` | `30` | days | `REQ-SVC-007` |
| `limit.svc_project_bytes_max` | `21474836480` | bytes of objects per project (20 GiB) | `REQ-SVC-013` |
