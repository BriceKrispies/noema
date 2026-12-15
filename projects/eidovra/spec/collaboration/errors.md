# Error codes of live editing

Owner: COL. Namespaces `live` (commands and queries, `architecture/contracts.md` §9.1) and `room` (the room boundary of
[index.md](index.md) §6 and §7.3; no command or query is in `room`). Details are the structured fields named in the raising file.

## 1. live.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:live.not_in_room` | the command is refused in a room (room class `Refused`), or a `live.*` command or query was issued outside a room | `index.md` §4, `live-undo.md` §2 |
| `err:live.not_shareable` | a command of room class `Local` was proposed to the room, among them `live.bind` and a `txn.apply` that holds a `Local` sub-command, a `live.*` command or a command with `inputs` | `index.md` §4, §6.1 row 5 |
| `err:live.undo_not_own` | the target revision's `actor` is not the caller | `live-undo.md` §2 |
| `err:live.undo_kind` | the target is not undoable, its kind is `Baseline` or `Registry`, or it is an `Undo` revision made by `live.undo` (it is reversed by `live.redo`); details `kind` | `live-undo.md` §2 |
| `err:live.redo_not_undo` | the target of `live.redo` is not a revision of kind `Undo` made by `live.undo` | `live-undo.md` §2 |
| `err:live.undo_not_on_branch` | the target did not move the shared branch of the named document (or the `project` branch), or the document is not one the target changed | `live-undo.md` §2 |
| `err:live.undo_target_gone` | a document the target changed is no longer in the project; details `documents` | `live-undo.md` §2 |
| `err:live.undo_conflict` | a later change makes the selective revert impossible; details `conflicts` (the `MergeConflict` list of `diff-merge.md` §5) | `live-undo.md` §1, §2 |
| `err:live.nothing_to_undo` | the selective revert of the target equals the current values (already undone, or overwritten identically) | `live-undo.md` §2 |
| `err:live.nothing_to_redo` | the selective revert of the undo revision equals the current values | `live-undo.md` §2 |
| `err:live.undo_invalid` | the merged project fails the DATA validators; details `issues` | `live-undo.md` §2 |
| `err:live.bind_not_owner` | `live.bind` names a branch whose owner is not the caller | `live-undo.md` §2 |

## 2. room.*

| Code | Meaning | Raised by |
|---|---|---|
| `err:room.identity_mismatch` | a proposal's actor or replica is not the connection's; the connection is closed | `index.md` §6.1 row 1 |
| `err:room.rate_limited` | the connection's token bucket is empty, or presence drops exceeded their limit; details `retry_after_ms` | `index.md` §6.1 row 3, §11 |
| `err:room.proposal_faulted` | the proposal made the room fault before and is quarantined | `index.md` §6.4 |
| `err:room.store_unavailable` | the durable append failed; the proposal was not sequenced | `index.md` §6.3 |
| `err:room.build_mismatch` | the client's core build differs from the room's; details `room_build`, `client_build` | `index.md` §5.4, §7.3 |
| `err:room.full` | the room's connection or editor cap is reached | `index.md` §7.3 |
| `err:room.replica_not_owned` | the replica named at join is registered to another account | `index.md` §5.2 |
| `err:room.agent_not_allowed` | an agent session tried to join a room | `index.md` §10.3 |
| `err:room.replaced` | a newer connection of the same account joined with this connection's replica (`index.md` §5.2 row 4); the connection is closed | `index.md` §5.2 |
| `err:room.revoked` | the member's access was revoked; the connection is closed | `index.md` §10.1 |
| `err:room.project_gone` | the project was deleted or purged while the client was away | `index.md` §12 |
