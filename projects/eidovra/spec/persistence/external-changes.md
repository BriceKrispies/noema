# External links and detection of external modification

Owner: PER. Namespace `external` (PER request CR-PER-1). Decisions: ADR-1469 (observation, hashing and reload are three separate steps; only the first two are effects), ADR-1470 (an external file is never read or written by the core).
Requirements: REQ-PER-180 to REQ-PER-185. Used by: linked smart objects and linked images (EDIT), imported 3D models and their textures (3D), audio tracks (ANI), reference images (UI), imported fonts and palettes files, and the output side of engine sync (`export/engine-sync.md`).

## 1. Purpose and terms

Some content is not held in the project: a smart object that stays linked to a PSD-like or `.pixel-editor` file, a 3D model on disk, an audio file, a reference photo. The artist edits those files in other tools. This file defines how Eidovra notices, decides and resolves, with no ambient file access in the core (ADR-1470).

- **External link** (`term:external-link`): A stored record of a file outside the project, with the content hash the project last accepted.
- **Link state** (`term:link-state`): Synced, Modified, Missing or Unreadable; session state derived from observations, never stored.
- **Observation** (`term:link-observation`): A host-reported fact about a link's file: whether it exists and its size and modification time.

## 2. The record

### type:ExternalLink

- **Owner:** PER

```rust
/// Entity prefix `ext`. Stored in `Document::external_links` (DATA request CR-PER-2): document content, branched and versioned with the holder.
pub struct ExternalLink {
    pub id: Id<ExternalLink>,
    pub kind: ExternalKind,
    pub location: ExternalLocation,
    pub accepted_hash: Option<ContentHash>,   // BLAKE3-256 of the file bytes the project last accepted; None before the first accept
    pub accepted_size: u64,
    pub policy: ChangePolicy,
}

pub enum ExternalKind { LinkedImage, SmartObject, Model3d, Audio, ReferenceImage, Font, PaletteFile, EngineProject }

/// Where the file is, in terms the host can resolve. The core never opens it.
pub enum ExternalLocation {
    /// A path relative to the project's directory, `/` separated, no `..` segment, at most 512 bytes.
    ProjectRelative(SmolStr),
    /// An absolute path chosen by the user (native only). Stored as given; it is user-authored text.
    Absolute(SmolStr),
    /// A host file handle the user granted (browser): an opaque token the host maps to a handle; `label` is the file name for display.
    HostHandle { token: SmolStr, label: SmolStr },
}

pub enum ChangePolicy {
    /// Mark the link Modified and tell the user; change nothing (default).
    Ask,
    /// Reload as soon as the new content is hashed and read.
    AutoReload,
    /// Mark Modified but raise no notification.
    Silent,
}
```

Holders refer to a link by `Id<ExternalLink>` (reference row R54: target `ExternalLink`, same document, `Reject`, `Remap`). Deleting a link that a holder names is refused. At most `limit.per_external_links_max` = 1,000 links per document and 4,000 per project; each linked file at most
`limit.per_external_file_max_bytes` = 268,435,456 (256 MiB). [checks: PC-C4-2, AC-PER-180.2, AC-PER-180.3]

## 3. Detection protocol

Three steps, with the effects at the boundary:

1. **Observe (host).** The host watches the files of the open project's links: native uses the platform's file change notification, debounced to 250 ms and coalesced per file; the browser polls handles granted by the user every 2,000 ms while the page is visible and once at each focus; where a platform offers
   neither, the user presses Check now. An observation is `{ link, exists, size, mtime_ms }`. The host sends it as `cmd:external.observe`. An observation changes only the session state: if it is not `exists` the link becomes Missing; if `size != accepted_size` or the `mtime_ms` differs from the last observation, it is **Suspect**.
2. **Hash (job).** A Suspect link starts a hash job (`JobKind::HashExternal`, cancelable, at most 2 at once, reading in 1 MiB chunks) that returns the BLAKE3-256 of the file. The result is applied by the job's completion step: equal to `accepted_hash` makes the link Synced (a touched file with equal bytes is not a change); different makes it Modified
   and emits the domain event `external.modified` (ARCH request CR-PER-4); a read error makes it Unreadable.
3. **Resolve (user or policy).** A Modified link is resolved by `cmd:external.resolve` (§4). With `AutoReload` the runtime issues `Reload` itself for every link that becomes Modified; with `Ask` the panels show the banner and nothing changes; with `Silent` only the badge shows.
[checks: PC-C4-3, AC-PER-181.4, AC-PER-181.5, AC-PER-181.6, AC-PER-181.7, AC-PER-181.8, AC-PER-184.2, AC-PER-181.9, AC-PER-181.10, AC-PER-182.4, AC-PER-183.2, AC-PER-183.3]

Detection never changes a document. The state of a link is derived from `(accepted_hash, last observation, last hash result)` and is part of `SessionState`, so it is not versioned, not undone, and not saved. At open, every link of the open documents is observed once. [checks: AC-PER-181.11, AC-PER-181.12, AC-PER-181.13, AC-PER-181.1]

## 4. Commands

### type:ExternalCommand — Payload enum of the `external` namespace

- **Owner:** PER

```rust
pub enum ExternalCommand {
    LinkSet     { project: Id<Project>, document: Id<Document>, link: Option<Id<ExternalLink>>, kind: ExternalKind, location: ExternalLocation, policy: ChangePolicy },
    LinkRemove  { project: Id<Project>, document: Id<Document>, link: Id<ExternalLink> },
    Observe     { project: Id<Project>, observations: Vec<ExternalObservation> },
    Check       { project: Id<Project>, links: Vec<Id<ExternalLink>> },
    Resolve     { project: Id<Project>, document: Id<Document>, link: Id<ExternalLink>, resolution: ExternalResolution },
}

pub struct ExternalObservation { pub link: Id<ExternalLink>, pub exists: bool, pub size: u64, pub mtime_ms: i64 }

pub enum ExternalResolution {
    /// Read the file again and let the holder's owner replace its content; `accepted_hash` becomes the new hash. One undo step restores the previous content and hash.
    Reload,
    /// Keep the project's content; `accepted_hash` becomes the file's current hash, so the link is Synced and the file's difference is acknowledged.
    KeepProject,
    /// Point the link at another location and treat it as Modified until resolved with Reload or KeepProject.
    Relink(ExternalLocation),
    /// Remove the link; the holder keeps its embedded content and becomes unlinked (the owner's detach command).
    Detach,
}
```

### cmd:external.link_set — Create or update a link

- **Satisfies:** REQ-PER-180
- **Payload:** `{ project, document, link: Option<Id<ExternalLink>>, kind, location, policy }`
- **Result:** `Id<ExternalLink>`; a new authored id when `link` is `None`.
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:external.link_not_found`, `err:external.location_invalid`, `err:external.limit_exceeded`, `err:validate.id_exhausted`
- **Undo:** One step restores the previous link or removes the new one.
- **Surfaces:** MCP tool `external_link_set`; CLI `eidovra external link-set`; UI: `ui:panel.scene_external_changes` "Add link" and the link field of each holder's inspector.
[checks: PC-C4-4, PC-C4-5, AC-PER-180.4, AC-PER-180.5, AC-PER-180.6, AC-PER-180.7, AC-PER-180.8, AC-PER-180.9, AC-PER-180.10, PC-C4-6, PC-C4-7, AC-PER-180.13, AC-PER-180.14, AC-PER-180.15, AC-PER-180.16, AC-PER-180.17]

A new link has `accepted_hash = None` until the first `Reload` or `KeepProject` accepts a file; a holder that creates a link calls this command in its own transaction. [checks: AC-PER-180.11, AC-PER-180.12]

### cmd:external.link_remove — Remove a link

- **Satisfies:** REQ-PER-180
- **Payload:** `{ project, document, link }`
- **Result:** `()`
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:external.link_not_found`, `err:external.link_in_use`
- **Undo:** One step restores the link.
- **Surfaces:** MCP tool `external_link_remove`; CLI `eidovra external link-remove`; UI: `ui:panel.scene_external_changes` context menu "Remove link".

### cmd:external.observe — Report what the host saw (host-issued)

- **Satisfies:** REQ-PER-181
- **Payload:** `{ project, observations: Vec<ExternalObservation> }` (at most 1,024)
- **Result:** `u32`, the number of links that became Suspect or Missing.
- **Errors:** `err:project.not_found`, `err:external.link_not_found`, `err:external.limit_exceeded`, `err:permission.denied`
- **Undo:** None (session state).
- **Surfaces:** MCP: none (host-issued, not an agent tool); CLI: none; UI: none (the host adapter sends it).
[checks: PC-C4-8, PC-C4-9, PC-C4-10, AC-PER-181.14, AC-PER-181.15, AC-PER-181.16, AC-PER-181.17, PC-C4-11, PC-C4-12, AC-PER-181.19, AC-PER-181.20, AC-PER-181.21, AC-PER-181.22, AC-PER-181.23, AC-PER-181.29]

Accepted only from the Host trust class (as `autosave.run`); an agent cannot forge an observation. The command changes session state and starts hash jobs (`eff:Job`). [checks: AC-PER-181.18, AC-PER-181.3]

### cmd:external.check — Check now

- **Satisfies:** REQ-PER-181
- **Payload:** `{ project, links: Vec<Id<ExternalLink>> }` (empty = every link of the open documents)
- **Result:** `u32`, the number of links queued for observation.
- **Errors:** `err:project.not_found`, `err:external.link_not_found`
- **Undo:** None (session state).
- **Surfaces:** MCP tool `external_check`; CLI `eidovra external check`; UI: `ui:panel.scene_external_changes` "Check now".
[checks: AC-PER-181.29]

It asks the host (an `eff:Notify`-free host request through the boundary) to observe the named files immediately and re-hash them regardless of size and modification time (the platform without notifications works through this command). [checks: AC-PER-181.24]

### cmd:external.resolve — Decide what to do with a changed file

- **Satisfies:** REQ-PER-182
- **Payload:** `{ project, document, link, resolution: ExternalResolution }`
- **Result:** `ResolveReport { new_hash: Option<ContentHash>, holder_command: Option<CommandId> }`
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:external.link_not_found`, `err:external.not_modified`, `err:external.unreadable`, `err:external.too_large`, `err:external.reload_failed`, `err:external.location_invalid`
- **Undo:** `Reload`, `Relink`, `Detach`: one step restores the previous content, link and hash (a transaction with the holder's own command). `KeepProject`: one step restores the previous `accepted_hash`.
- **Surfaces:** MCP tool `external_resolve`; CLI `eidovra external resolve`; UI: `ui:panel.scene_external_changes` Reload, Keep mine, Relink, Detach.
[checks: PC-C4-13, PC-C4-14, AC-PER-182.5, AC-PER-182.6, AC-PER-182.7, AC-PER-182.8, AC-PER-182.9, AC-PER-182.10, AC-PER-182.11, AC-PER-182.12]

`Reload` is a transaction of (a) reading the file through the host (`PickFile`-class read of the granted location; bytes arrive as the job's result), validating them with the holder kind's importer, and (b) the holder owner's reload command, registered per `ExternalKind` in the table of §5. The validation happens before any state change: a
file that does not import is `err:external.reload_failed` (details `kind`, `reason`) and the project is unchanged. The link is not Modified (`err:external.not_modified`) unless the resolution is `Relink` or `Detach`. [checks: AC-PER-182.13, AC-PER-182.14, AC-PER-182.15]

### qry:external.links — Links with their state

- **Satisfies:** REQ-PER-183
- **Parameters:** `{ project, documents: Vec<Id<Document>>, states: Vec<LinkState>, after: Option<Id<ExternalLink>>, limit: u32 }`
- **Result:** `Vec<LinkRow { document, link: ExternalLink, state: LinkState, holders: Vec<AnyId>, observed: Option<ExternalObservation>, current_hash: Option<ContentHash> }>` ordered by `(document, id)`.
- **Errors:** `err:project.not_found`
[checks: AC-PER-183.4, AC-PER-183.5]

## 5. Holders and their reload commands

| `ExternalKind` | Holder owner | Reload command (named by the owner; requested in CR-PER-5) | What is replaced |
|---|---|---|---|
| `SmartObject`, `LinkedImage` | EDIT | the smart-object reload command of `non-destructive/` | the embedded source pixels; effects and overrides stay |
| `Model3d` | the 3D workspace | the model reimport command | the model's geometry and animation; materials assigned by name are kept where the names persist, and the model reimport lists every assignment whose name no longer exists (`confirm_lose`, `architecture/derived-content.md` §6.7) before it drops it |
| `Audio` | ANI | the audio track relink command | the waveform source; markers stay |
| `ReferenceImage` | UI | the reference board reload command | the image |
| `Font`, `PaletteFile` | PXL and RAS | the library import commands (project-scope table edits, `history-undo.md` §2.1) | the entry's content |
| `EngineProject` | EXP | none: it is the destination of `export/engine-sync.md` | nothing is reloaded |

An owner that has not named a command makes `Reload` return `err:external.reload_failed` with `reason = "no_handler"`, and the table row is a gap listed in the ledger. The core of every kind keeps **source data never silently destroyed**: a reload replaces only the source the link names, never overrides, corrections or effects that sit on top of it. [checks: AC-PER-182.16]

## 6. Effects at the boundary

The core emits `Job(HashExternal)` and, for `Check`, a host request (an `Emit` to the boundary); it never opens a file. Its effects are of the kinds `Job`, `Emit`, `Notify` and `Store` only (AC-PER-185.1), and of these only two reach a file: the `Job(HashExternal)` and the host request; `Notify` is the user notification and `Store` the persisted link record (ADR-1643 item 32). The host reads at most `limit.per_external_file_max_bytes` and returns bytes in chunks as job steps. All hashing is BLAKE3-256 in the pure core on the chunks. The browser's handle permission may lapse; an observation then reports `exists = true, readable = false`
and the link becomes Unreadable (a permission prompt is the host's). Time in observations is host data (`mtime_ms`) and is never read by a pure function other than comparison with the previous observation. [checks: PC-C4-15, AC-PER-185.3, AC-PER-181.25, AC-PER-185.4, AC-PER-185.2]

## 7. Errors

| Code | Meaning | Details fields |
|---|---|---|
| `err:external.link_not_found` | The link id is not in the document. | `link` |
| `err:external.link_in_use` | A holder names the link. | `holders` |
| `err:external.location_invalid` | The location grammar of §2 is violated (a `..` segment, length, an absolute path on the browser). | `reason` |
| `err:external.limit_exceeded` | A count or size limit of §2 is exceeded. | `field`, `limit`, `value` |
| `err:external.not_modified` | The link is not Modified, so there is nothing to resolve. | `state` |
| `err:external.unreadable` | The file cannot be read (missing, denied, a lapsed handle). | `reason` |
| `err:external.too_large` | The file exceeds the size limit. | `size`, `limit` |
| `err:external.reload_failed` | The file does not import, or no handler exists for the kind. | `kind`, `reason` |

## 8. Requirements

### REQ-PER-180 — Links are document content
- **Statement:** External links are stored in their document, versioned and undone with it, with a validated location; deleting a link in use is refused; limits hold.
- **Priority:** must

#### AC-PER-180.1 — Location grammar and limits
- **Criterion:** `cmd:external.link_set` rejects a project-relative location with a `..` segment, one longer than 512 bytes and an absolute location on the browser build with `err:external.location_invalid`; the 1,001st link of a document returns `err:external.limit_exceeded`; `cmd:external.link_remove` of a held link returns `err:external.link_in_use`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_links(1000), holder_naming_link("l1")].
do := [link_set("../x.png"), link_set(long_path(513)), link_set_absolute_on_browser(), link_set_new(), link_remove("l1")].
expect := [error_codes_1_to_3_all("external.location_invalid"), error_code(4) == "external.limit_exceeded", error_code(5) == "external.link_in_use"].
```

#### AC-PER-180.2 — Project link limit of 4,000
- **Criterion:** The project holds at most 4,000 links: a link beyond 4,000 in the project is refused with err:external.limit_exceeded and the count stays at 4,000. Fails when a 4,001st link is accepted, refused with another code, or changes the count.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_links(4000)].
do := [link_set_new()].
expect := [error_code(1) == "external.limit_exceeded", project_link_count == 4000].
```

#### AC-PER-180.3 — Linked file size limit of 256 MiB
- **Criterion:** Each linked file is at most 268,435,456 bytes (256 MiB), the value of limit.per_external_file_max_bytes. Fails when the limit.per_external_file_max_bytes constant is not 268,435,456.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.per_external_file_max_bytes == 268435456).
evidence := concrete.
```

#### AC-PER-180.4 — link_set with no link returns a new authored id
- **Criterion:** cmd:external.link_set with link None returns a new authored id. Fails when the returned id is not a new authored id.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_d1()].
do := [link_set("d1", None(), "a.png")].
expect := [result_is_authored_id(1) == true].
```

#### AC-PER-180.5 — link_set on an unknown document
- **Criterion:** cmd:external.link_set naming an unknown document returns err:document.not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("p")].
do := [link_set("missing_document", None(), "a.png")].
expect := [error_code(1) == "document.not_found"].
```

#### AC-PER-180.6 — link_set with an unknown link id
- **Criterion:** cmd:external.link_set naming an unknown link id returns err:external.link_not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_link("l1")].
do := [link_set("d1", "missing_link", "a.png")].
expect := [error_code(1) == "external.link_not_found"].
```

#### AC-PER-180.7 — link_set cannot allocate an id
- **Criterion:** cmd:external.link_set that cannot allocate an authored id returns err:validate.id_exhausted. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_d1_with_exhausted_id_counter()].
do := [link_set("d1", None(), "a.png")].
expect := [error_code(1) == "validate.id_exhausted"].
```

#### AC-PER-180.8 — Undo of link_set
- **Criterion:** One undo step restores the previous link or removes the new one: an update is undone to the previous location and a create is removed. Fails when after the undo steps l1 does not have its previous location or the created link is still present.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_link("l1", "a.png")].
do := [link_set("d1", "l1", "b.png"), undo(), link_set("d1", None(), "c.png"), undo()].
expect := [location_of("l1") == "a.png", link_present(result(3)) == false].
```

#### AC-PER-180.9 — external_link_set via MCP
- **Criterion:** The MCP tool external_link_set sets the link as the command specifies. Fails when the stored link differs from the specified payload.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_session("a1"), project_with_document("d1")].
do := [external_link_set("d1", "LinkedImage", "a.png", "Ask")].
expect := [link_set_as_specified(1) == true].
```

#### AC-PER-180.10 — link-set CLI command
- **Criterion:** The CLI command eidovra external link-set sets the link as the command specifies. Fails when the stored link differs from the specified payload.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_document("d1")].
do := [cli("eidovra external link-set", "d1", "a.png")].
expect := [link_set_as_specified(1) == true].
```

#### AC-PER-180.11 — A new link has no accepted hash
- **Criterion:** A new link has accepted_hash None until the first Reload or KeepProject accepts a file. Fails when the new link has an accepted_hash before that accept or still has None after the first Reload.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_d1(), file_on_disk("a.png")].
do := [link_set("d1", None(), "a.png"), resolve_reload(result(1))].
expect := [accepted_hash_after(1) == None(), accepted_hash_after(2) \== None()].
```

#### AC-PER-180.12 — A holder creating a link calls link_set in its own transaction
- **Criterion:** A holder that creates a link calls cmd:external.link_set in its own transaction. Fails when the call is made outside that transaction or is not made once.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_d1(), holder("m1")].
do := [holder_creates_link("m1", "a.png")].
expect := [link_set_calls_in_holder_transaction == 1, link_set_outside_holder_transaction == 0].
```

#### AC-PER-180.13 — link_remove on an unknown document
- **Criterion:** cmd:external.link_remove naming an unknown document returns err:document.not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("p")].
do := [link_remove("missing", "l1")].
expect := [error_code(1) == "document.not_found"].
```

#### AC-PER-180.14 — link_remove on an unknown link
- **Criterion:** cmd:external.link_remove naming an unknown link returns err:external.link_not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_link("l1")].
do := [link_remove("d1", "missing")].
expect := [error_code(1) == "external.link_not_found"].
```

#### AC-PER-180.15 — Undo of link_remove restores the link
- **Criterion:** One undo step restores the link removed by cmd:external.link_remove. Fails when l1 is absent after the undo.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_link("l1")].
do := [link_remove("l1"), undo()].
expect := [link_present_after(2, "l1") == true].
```

#### AC-PER-180.16 — external_link_remove via MCP
- **Criterion:** The MCP tool external_link_remove removes the link as the command specifies. Fails when the named link is not removed or another link is removed.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_session("a1"), document_with_link("l1")].
do := [external_link_remove("l1")].
expect := [link_removed_as_specified == true].
```

#### AC-PER-180.17 — link-remove CLI command
- **Criterion:** The CLI command eidovra external link-remove removes the link as the command specifies. Fails when the named link is not removed or another link is removed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_link("l1")].
do := [cli("eidovra external link-remove", "l1")].
expect := [link_removed_as_specified == true].
```

#### AC-PER-180.18 — Add link and the holder's link field create or change a link

- **Criterion:** Using "Add link" in `ui:panel.scene_external_changes` creates a link, and using the link field of a holder's inspector changes the holder's link. Fails when "Add link" leaves no new link, or the link field leaves the holder's link unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scene with holder A and no external link"), panel("ui:panel.scene_external_changes")].
do := [click("ui:panel.scene_external_changes", "Add link"), set_link_field("holder A", "assets/hero.png")].
expect := [links_of_holder_A_after_add == 1, link_of_holder_A_changed == true].
```

#### AC-PER-180.19 — Remove link in the context menu removes the link

- **Criterion:** Choosing "Remove link" from the context menu of link `l1` in `ui:panel.scene_external_changes` removes the link. Fails when `l1` is still in its document after the choice.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("scene with holder A linked by l1 to assets/hero.png"), panel("ui:panel.scene_external_changes")].
do := [context_menu("ui:panel.scene_external_changes", "l1", "Remove link")].
expect := [link_l1_exists == false].
```

### REQ-PER-181 — Detection by observation and hash
- **Statement:** A link is Modified only when the file's BLAKE3 hash differs from the accepted hash; a touched file with equal bytes stays Synced; a missing file is Missing; observation changes no document.
- **Priority:** must

#### AC-PER-181.1 — State machine
- **Criterion:** For 5,000 generated sequences of observations and hash results, the link state equals the reference machine (Synced, Suspect, Modified, Missing, Unreadable), the event `external.modified` is emitted exactly on each transition into Modified, and the document hash is unchanged by every observation.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, link_sequence_case, holds(per.link_state(S) == per.reference_link_state(S)) & holds(per.modified_events(S) == per.reference_modified_transitions(S)) & holds(per.document_hash_after(S) == per.document_hash_before(S))).
evidence := sampled(gen.LinkSequenceCase, 5000).
```

#### AC-PER-181.2 — Touch without change
- **Criterion:** An observation with a new `mtime_ms` and equal size starts one hash job, and when the hash equals `accepted_hash` the link ends Synced with no event and no notification.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [synced_link("l1")].
do := [observe_with_new_mtime("l1"), complete_hash_job_with_equal_hash()].
expect := [hash_jobs_started == 1, state_after(2) == "Synced", events_emitted == 0, notifications_emitted == 0].
```

#### AC-PER-181.3 — Observations are host-only
- **Criterion:** `cmd:external.observe` from an agent envelope returns `err:permission.denied` and changes no state; from the Host class it is accepted.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_session, host_session, project_with_link("l1")].
do := [observe_as_agent("l1"), observe_as_host("l1")].
expect := [error_code(1) == "permission.denied", state_unchanged_by(1), accepted(2)].
```

#### AC-PER-181.4 — Native change notifications are debounced per file
- **Criterion:** Platform change notifications are debounced to 250 ms and coalesced per file, so repeated changes of one file in that window send one observation. Fails when the changes send a number of observations other than one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_native_file("l1")].
do := [change_file("l1"), change_file("l1"), change_file("l1"), wait_quiet_ms(250)].
expect := [observations_sent_for_l1 == 1].
```

#### AC-PER-181.5 — Browser polls granted handles every 2,000 ms and at focus
- **Criterion:** The browser polls handles granted by the user every 2,000 ms while the page is visible and once at each focus. Fails when the poll count after 2,000 ms or at focus differs from one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_page_visible(), granted_handle("h1")].
do := [advance_clock_ms(2000), focus_page()].
expect := [polls_of_granted_handle == 1, polls_at_focus == 1].
```

#### AC-PER-181.6 — The host sends cmd:external.observe
- **Criterion:** The host sends an observation as cmd:external.observe. Fails when the command the host sends for an observation is not cmd:external.observe.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_session("h"), project_with_link("l1")].
do := [host_observes("l1")].
expect := [command_sent == "cmd:external.observe"].
```

#### AC-PER-181.7 — A file that does not exist makes the link Missing
- **Criterion:** If an observation is not exists, the link becomes Missing. Fails when an observation with exists false leaves the link in a state other than Missing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, observation_case, (holds(per.observed_exists(C) == false) => holds(per.link_state_after(C) == Missing()))).
evidence := universal.
```

#### AC-PER-181.8 — A size or mtime change makes the link Suspect
- **Criterion:** An observation whose size is not accepted_size, or whose mtime_ms differs from the last observation, makes the link Suspect. Fails when such an observation leaves the link in a state other than Suspect.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, observation_case, (holds(size(observation(C)) \== accepted_size(C) or mtime_ms(observation(C)) \== last_mtime_ms(C)) => holds(per.link_state_after(C) == Suspect()))).
evidence := universal.
```

#### AC-PER-181.9 — A different hash makes the link Modified and emits external.modified
- **Criterion:** A hash job that completes with a hash different from accepted_hash makes the link Modified and emits external.modified. Fails when such a result leaves the link in a state other than Modified or emits other events.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, hash_result_case, ((holds(per.hash_result(C) \== accepted_hash(C))) => (holds(per.link_state_after(C) == Modified()) & holds(per.emitted_event_names(C) == ["external.modified"])))).
evidence := universal.
```

#### AC-PER-181.10 — A read error makes the link Unreadable
- **Criterion:** A hash job that hits a read error makes the link Unreadable. Fails when a hash job with a read error leaves the link in another state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, hash_result_case, ((holds(per.hash_read_error(C))) => holds(per.link_state_after(C) == Unreadable()))).
evidence := universal.
```

#### AC-PER-181.11 — Link state is derived from its three inputs and is session state
- **Criterion:** The state of a link is derived from (accepted_hash, last observation, last hash result) and is part of SessionState. Fails when a link state differs from the state derived from those three inputs, or the state is not part of SessionState.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, link_state_case, holds(per.link_state(S) == per.state_from_inputs(accepted_hash(S), last_observation(S), last_hash_result(S))) & holds(per.in_session_state(S) == true)).
evidence := universal.
```

#### AC-PER-181.12 — Link state is not versioned, undone or saved
- **Criterion:** A link state is not versioned, not undone and not saved. Fails when undo restores another state or the state is written to the store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_link("l1")].
do := [observe_missing("l1"), undo(), save_project()].
expect := [state_after(2) == "Missing", undo_removed_link_state == false, state_in_store == false].
```

#### AC-PER-181.13 — Opening a project observes every link once
- **Criterion:** At open, every link of the open documents is observed once. Fails when a link of an open document is observed other than once.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_with_links(["l1", "l2"])].
do := [open_project()].
expect := [observations_per_link_at_open == 1, links_observed_at_open == open_document_links_count()].
```

#### AC-PER-181.14 — Observation list bounded at 1,024 entries
- **Criterion:** cmd:external.observe receives at most 1,024 observations, so the observation list is bounded at 1,024 entries. Fails when the accepted observation list has more than 1,024 entries.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, observation_batch_case, holds(array.len(per.accepted_observations(B)) =< 1024)).
evidence := universal.
```

#### AC-PER-181.15 — observe returns the count of links that became Suspect or Missing
- **Criterion:** cmd:external.observe returns the number of links that became Suspect or Missing. Fails when the returned count differs from that number.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [links_becoming_suspect_or_missing(), links_unchanged()].
do := [observe(observations_of_both)].
expect := [result(1) == links_became_suspect_or_missing_count()].
```

#### AC-PER-181.16 — observe with an unknown link
- **Criterion:** cmd:external.observe naming an unknown link returns err:external.link_not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_link("l1")].
do := [observe([observation("missing_link", true)])].
expect := [error_code(1) == "external.link_not_found"].
```

#### AC-PER-181.17 — More than 1,024 observations is refused
- **Criterion:** An observation list with more than 1,024 entries returns err:external.limit_exceeded. Fails when such a list is accepted or is refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, observation_batch_case, (holds(array.len(observations(B)) > 1024) => holds(cmd:external.observe(B) == Err("external.limit_exceeded")))).
evidence := universal.
```

#### AC-PER-181.18 — Host-accepted observe changes session state and starts hash jobs
- **Criterion:** The command cmd:external.observe, accepted from the Host, changes session state and starts hash jobs. Fails when the accepted observation leaves session state unchanged or starts no hash job.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_session("h"), project_with_link_changed_on_disk("l1")].
do := [command_observe_from_host("l1")].
expect := [session_state_changed == true, hash_jobs_started > 0].
```

#### AC-PER-181.19 — Check with an empty list queues every link of the open documents
- **Criterion:** cmd:external.check with an empty list queues every link of the open documents for observation. Fails when the queued set differs from all links of the open documents.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [open_documents_with_links(["l1", "l2"])].
do := [check([])].
expect := [queued_links == open_document_links()].
```

#### AC-PER-181.20 — check returns the count of links queued
- **Criterion:** cmd:external.check returns the number of links queued for observation. Fails when the returned count differs from the number of links queued.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [open_documents_with_links(["l1", "l2"])].
do := [check(["l1"])].
expect := [result(1) == array.len(queued_links(1))].
```

#### AC-PER-181.21 — check with an unknown link
- **Criterion:** cmd:external.check naming an unknown link returns err:external.link_not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_link("l1")].
do := [check(["missing"])].
expect := [error_code(1) == "external.link_not_found"].
```

#### AC-PER-181.22 — external_check via MCP
- **Criterion:** The MCP tool external_check checks links as the command specifies. Fails when the checked links differ from the named links.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_session("a1"), project_with_link("l1")].
do := [external_check(["l1"])].
expect := [queued_links == ["l1"], mcp_result == 1].
```

#### AC-PER-181.23 — check CLI command
- **Criterion:** The CLI command eidovra external check checks links as the command specifies. Fails when the checked links differ from the named links.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_link("l1")].
do := [cli("eidovra external check", "l1")].
expect := [links_checked_as_specified == true].
```

#### AC-PER-181.24 — check re-hashes regardless of size and mtime
- **Criterion:** cmd:external.check makes the host observe the named files and re-hash them regardless of size and modification time. Fails when a named file is not re-hashed while its size and mtime are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [synced_link("l1")].
do := [check(["l1"])].
expect := [hash_jobs_started_for("l1") == 1].
```

#### AC-PER-181.25 — All hashing is BLAKE3-256 in the pure core
- **Criterion:** All hashing is BLAKE3-256 computed in the pure core over the chunks. Fails when a hash computation of a link uses another algorithm or is computed outside the pure core.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(H, hash_computation, holds(per.hash_algorithm(H) == "BLAKE3-256") & holds(per.computed_in_pure_core(H) == true)).
evidence := static("the hashing functions of the pure core").
```

#### AC-PER-181.26 — Check now observes the files where no change notification exists

- **Criterion:** On a platform that offers no change notification, pressing Check now in `ui:panel.scene_external_changes` makes the host observe the file of each link of the open documents. Fails when the file of an open link is not observed after the press.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("platform without change notification, open document with links l1 and l2"), panel("ui:panel.scene_external_changes")].
do := [click("ui:panel.scene_external_changes", "Check now")].
expect := [observed_links == ["l1", "l2"]].
```

#### AC-PER-181.27 — Check now re-hashes the file of the selected link

- **Criterion:** Pressing Check now in `ui:panel.scene_external_changes` with link `l1` selected makes the host observe the file of `l1` and re-hash it regardless of its size and modification time. Fails when the file of `l1` is not re-hashed while its size and modification time are unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("Synced link l1 whose file has unchanged size and mtime"), panel("ui:panel.scene_external_changes")].
do := [select_link("l1"), click("ui:panel.scene_external_changes", "Check now")].
expect := [hash_jobs_started_for("l1") == 1].
```

#### AC-PER-181.28 — A lapsed browser handle makes the link Unreadable

- **Criterion:** When the browser handle permission of link `l1` lapses, an observation reports `exists = true, readable = false` and the link becomes Unreadable. Fails when the observation reports `readable = true` or `exists = false`, or the link is not Unreadable after the observation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("browser link l1 Synced with a granted file handle")].
do := [handle_permission_lapses("l1"), observe("l1")].
expect := [observation_exists == true, observation_readable == false, link_state_after_observe == "Unreadable"].
```

#### AC-PER-181.29 — observe and check on an unknown project

- **Criterion:** `cmd:external.observe` and `cmd:external.check` given a project that does not exist return `err:project.not_found`. Fails when either command succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [no_project("missing")].
do := [observe("missing", [observation("l1", true)]), check("missing", [])].
expect := [error_code(1) == "project.not_found", error_code(2) == "project.not_found"].
```

### REQ-PER-182 — Resolution never destroys what is on top of the source
- **Statement:** Reload replaces the linked source only; overrides, corrections and effects stay; a file that does not import changes nothing; the resolution is one undoable step; KeepProject acknowledges the file without reading it into the project.
- **Priority:** must

#### AC-PER-182.1 — Reload keeps the layers above
- **Criterion:** After `Reload` of a linked smart object with a per-pixel correction layer, 3 effects and an overlay entry, the correction layer, effects and entry are byte-identical to before, the source pixels equal the new file's, and one undo restores the previous source and hash.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_smart_object_with_correction_effects_and_overlay, modified_file("new.png")].
do := [resolve_reload("l1"), undo()].
expect := [layers_above_bytes_unchanged_by(1), source_pixels_equal_file_after(1), source_and_hash_restored_after(2)].
```

#### AC-PER-182.2 — A bad file changes nothing
- **Criterion:** `Reload` of a file that fails the importer returns `err:external.reload_failed` and the document hash, the link's `accepted_hash` and the history are unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_image("l1"), corrupt_file_on_disk("l1")].
do := [resolve_reload("l1")].
expect := [error_code(1) == "external.reload_failed", document_hash_unchanged, accepted_hash_unchanged, history_unchanged].
```

#### AC-PER-182.3 — Keep and relink
- **Criterion:** `KeepProject` sets `accepted_hash` to the file's current hash, leaves the document content unchanged and leaves the link Synced; `Relink` to another file leaves the link Modified until a further resolution; one undo of each restores the previous record.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1"), other_file("b.png")].
do := [resolve_keep("l1"), undo(), resolve_relink("l1", "b.png"), undo()].
expect := [state_after(1) == "Synced", content_unchanged_by(1), accepted_hash_restored_after(2), state_after(3) == "Modified", record_restored_after(4)].
```

#### AC-PER-182.4 — A Modified link is resolved by cmd:external.resolve
- **Criterion:** A Modified link is resolved by cmd:external.resolve. Fails when another command resolves it or it remains Modified after the resolution.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1")].
do := [resolve("d1", "l1", Reload())].
expect := [command_used == "cmd:external.resolve", link_modified_after == false].
```

#### AC-PER-182.5 — resolve on an unknown document
- **Criterion:** cmd:external.resolve naming an unknown document returns err:document.not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_link("l1")].
do := [resolve("missing", "l1", KeepProject())].
expect := [error_code(1) == "document.not_found"].
```

#### AC-PER-182.6 — resolve with an unknown link
- **Criterion:** cmd:external.resolve naming an unknown link returns err:external.link_not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_d1()].
do := [resolve("d1", "missing", KeepProject())].
expect := [error_code(1) == "external.link_not_found"].
```

#### AC-PER-182.7 — resolve of an unreadable file
- **Criterion:** cmd:external.resolve reading an unreadable file returns err:external.unreadable. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1"), file_unreadable("l1")].
do := [resolve("d1", "l1", Reload())].
expect := [error_code(1) == "external.unreadable"].
```

#### AC-PER-182.8 — resolve of a file above the size limit
- **Criterion:** cmd:external.resolve reading a file above the size limit returns err:external.too_large. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1"), file_larger_than_limit("l1")].
do := [resolve("d1", "l1", Reload())].
expect := [error_code(1) == "external.too_large"].
```

#### AC-PER-182.9 — resolve with an invalid relink location
- **Criterion:** cmd:external.resolve with an invalid relink location returns err:external.location_invalid. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1")].
do := [resolve("d1", "l1", Relink(ProjectRelative("../x.png")))].
expect := [error_code(1) == "external.location_invalid"].
```

#### AC-PER-182.10 — Undo of Reload, Relink and Detach
- **Criterion:** One undo step restores the previous content, link and hash after Reload, Relink or Detach. Fails when after the undo the content, link or hash differs from its previous value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1")].
do := [resolve_reload("l1"), undo(), resolve_relink("l1", "b.png"), undo(), resolve_detach("l1"), undo()].
expect := [state_restored_after(2) == true, state_restored_after(4) == true, state_restored_after(6) == true].
```

#### AC-PER-182.11 — external_resolve via MCP
- **Criterion:** The MCP tool external_resolve applies the resolution as the command specifies. Fails when the applied resolution differs from the specified one.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [agent_session("a1"), modified_link("l1")].
do := [external_resolve("d1", "l1", KeepProject())].
expect := [resolution_applied_as_specified == true].
```

#### AC-PER-182.12 — resolve CLI command
- **Criterion:** The CLI command eidovra external resolve applies the resolution as the command specifies. Fails when the applied resolution differs from the specified one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [modified_link("l1")].
do := [cli("eidovra external resolve", "l1", "keep-project")].
expect := [resolution_applied_as_specified == true].
```

#### AC-PER-182.13 — Reload reads, validates and calls the holder reload command
- **Criterion:** Reload is a transaction of reading the file through the host, validating it with the holder kind's importer, and calling the holder owner's reload command. Fails when any of the three steps is not performed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_smart_object("l1"), modified_file("new.png")].
do := [resolve_reload("l1")].
expect := [file_read_through_host == true, file_validated_with_holder_importer == true, holder_owner_reload_command_called == true].
```

#### AC-PER-182.14 — Reload of a file that does not import changes nothing
- **Criterion:** Reload of a file that does not import returns err:external.reload_failed with details kind and reason, and the project is unchanged. Fails when the code, details or unchanged project differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_image("l1"), corrupt_file_on_disk("l1")].
do := [resolve_reload("l1")].
expect := [error_code(1) == "external.reload_failed", detail(1, "kind") == "LinkedImage", detail_present(1, "reason") == true, project_unchanged == true].
```

#### AC-PER-182.15 — Reload of a link that is not Modified is refused
- **Criterion:** Reload of a link that is not Modified returns err:external.not_modified, unless the resolution is Relink or Detach. Fails when Reload returns another result or a Detach is refused with err:external.not_modified.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [synced_link("l1")].
do := [resolve_reload("l1"), resolve_detach("l1")].
expect := [error_code(1) == "external.not_modified", refused_with(2, "external.not_modified") == false].
```

#### AC-PER-182.16 — Reload with no owner handler
- **Criterion:** Reload for a kind with no registered owner handler returns err:external.reload_failed with reason no_handler. Fails when the code or the reason differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_kind_without_registered_handler("l1")].
do := [resolve_reload("l1")].
expect := [error_code(1) == "external.reload_failed", detail(1, "reason") == "no_handler"].
```

#### AC-PER-182.17 — A chosen resolution is applied to its link

- **Criterion:** Each of the four resolution buttons of `ui:panel.scene_external_changes` applies its resolution to the Modified link selected with it: Reload gives `Reload`, Keep mine gives `KeepProject`, Relink gives `Relink` and Detach gives `Detach`. Fails when a button applies another resolution, or none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("four Modified links l1, l2, l3 and l4 in ui:panel.scene_external_changes")].
do := [select_link("l1"), click("ui:panel.scene_external_changes", "Reload"), select_link("l2"), click("ui:panel.scene_external_changes", "Keep mine"), select_link("l3"), click("ui:panel.scene_external_changes", "Relink"), select_link("l4"), click("ui:panel.scene_external_changes", "Detach")].
expect := [resolution_applied("l1") == "Reload", resolution_applied("l2") == "KeepProject", resolution_applied("l3") == "Relink", resolution_applied("l4") == "Detach"].
```

### REQ-PER-183 — Link listing and policies
- **Statement:** `qry:external.links` lists links with state, holders and observation; `AutoReload` reloads without asking and `Ask` and `Silent` do not; the policy is stored with the link.
- **Priority:** must

#### AC-PER-183.1 — Policy behaviour
- **Criterion:** A changed file produces: with `Ask`, one banner state and no command; with `Silent`, a badge only; with `AutoReload`, one `cmd:external.resolve` with `Reload` issued by the runtime and one history entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [three_links_with_policies(["Ask", "Silent", "AutoReload"]), all_files_modified].
do := [complete_hash_jobs()].
expect := [banners == 1, badges == 2, commands_issued == 1, history_entries_added == 1].
```

#### AC-PER-183.2 — AutoReload issues Reload itself
- **Criterion:** With AutoReload the runtime issues Reload itself for every link that becomes Modified. Fails when a Modified link under AutoReload is not reloaded by the runtime.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [link_with_policy("l1", "AutoReload"), file_changed_on_disk("l1")].
do := [complete_hash_job("l1")].
expect := [reloads_issued_by_runtime == links_became_modified_count()].
```

#### AC-PER-183.3 — Silent shows only the badge
- **Criterion:** With Silent only the badge shows. Fails when the badge is absent or a banner is shown for that link.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [link_with_policy("l1", "Silent"), file_changed_on_disk("l1")].
do := [complete_hash_job("l1")].
expect := [badge_shown_for("l1") == true, banner_shown_for("l1") == false].
```

#### AC-PER-183.4 — qry:external.links orders rows by document and id
- **Criterion:** qry:external.links returns rows ordered by (document, id). Fails when a result has rows not ordered by (document, id).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, links_query_case, holds(per.row_order_is_document_then_id(Q))).
evidence := universal.
```

#### AC-PER-183.5 — qry:external.links with an unknown project
- **Criterion:** qry:external.links given an unknown project returns err:project.not_found. Fails when it returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [no_project("missing")].
do := [qry:external.links("missing")].
expect := [error_code(1) == "project.not_found"].
```

### REQ-PER-184 — Bounded detection
- **Statement:** Detection of 1,000 links reads only files that are Suspect, hashes at most 2 at once, is cancelable, and completes for 1,000 unchanged files within a bounded time without hashing any of them.
- **Priority:** should

#### AC-PER-184.1 — Idle cost
- **Criterion:** With 1,000 unchanged linked files, one observation round starts 0 hash jobs and costs at most 20 ms of core time at the 95th percentile of 50 rounds on HW-A.
- **Verification:** perf-regression
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-EXT-L".
hardware := "HW-A".
percentile := 95.
threshold := 20.
runs := 50.
```

#### AC-PER-184.2 — Hash jobs at most 2 at once, 1 MiB chunks, cancelable
- **Criterion:** At most 2 hash jobs run at once, reading in 1 MiB chunks, and a hash job is cancelable. Fails when more than 2 jobs run at once, the chunk size is not 1 MiB, or a job cannot be cancelled.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [suspect_links(["l1", "l2", "l3"])].
do := [start_hash_jobs(), cancel_hash_job("l1")].
expect := [max_concurrent_hash_jobs =< 2, chunk_size_bytes == 1048576, job_cancelled_for("l1") == true].
```

### REQ-PER-185 — No ambient file access
- **Statement:** No pure function reads or writes a file; the core emits only jobs and host requests, and the file bytes arrive as job results.
- **Priority:** must

#### AC-PER-185.1 — Static check
- **Criterion:** The architecture lint finds no import of a file or network API in the crates that implement `external.*`, and every `external.*` transition returns effects only of the kinds `Job`, `Emit`, `Notify` and `Store`.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, external_transition, holds(per.effects_within_allowed_kinds(F))).
evidence := static("archlint rule effects-at-boundary").
```

#### AC-PER-185.2 — The core opens no file and emits only job and host request effects
- **Criterion:** Every `external.*` transition opens no file, emits only effects of the kinds `Job`, `Emit`, `Notify` and `Store`, and of its effects only a `Job(HashExternal)` and the host request of `external.check` are directed at a file (ADR-1643 item 32). Fails when a transition opens a file, emits another kind, or directs another effect at a file.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, external_transition,
        holds((\+ per.opens_file(F)) and per.effects_within_allowed_kinds(F)
              and array.all(per.file_directed_effects(F), E => per.is_hash_external_job(E) or per.is_check_host_request(E)))).
evidence := static("archlint rule effects-at-boundary").
```

#### AC-PER-185.3 — The host reads at most the file limit in chunks
- **Criterion:** The host reads at most limit.per_external_file_max_bytes and returns the bytes in chunks as job steps. Fails when the host reads more than the limit or returns bytes outside job steps.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [linked_file_of_size_at_most_limit("l1")].
do := [host_reads_for_job("l1")].
expect := [bytes_read_per_step =< limit.per_external_file_max_bytes, bytes_returned_in_chunks == true, returned_as_job_steps == true].
```

#### AC-PER-185.4 — Time is read only to compare with the previous observation
- **Criterion:** Time in observations is never read by a pure function other than for comparison with the previous observation. Fails when a pure function reads time for another purpose.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(F, pure_external_function, holds(per.reads_time(F) == false or per.time_only_compares_previous_observation(F) == true)).
evidence := static("static search for time reads in the pure crates").
```

## 9. Tests

### TEST-PER-180 — Link record suite
- **Verifies:** AC-PER-180.1, AC-PER-180.18, AC-PER-180.19
- **Method:** integration tests of the location grammar, the limits and the in-use rule.

### TEST-PER-181 — Detection suite
- **Verifies:** AC-PER-181.1, AC-PER-181.2, AC-PER-181.3, AC-PER-184.1, AC-PER-181.26, AC-PER-181.27, AC-PER-181.28, AC-PER-181.29
- **Method:** property test of the state machine over generated observation and hash sequences; integration tests of the touch case; the MCP contract test of the host-only rule; the idle cost regression.

### TEST-PER-182 — Resolution suite
- **Verifies:** AC-PER-182.1, AC-PER-182.2, AC-PER-182.3, AC-PER-183.1, AC-PER-182.17
- **Method:** integration tests over a linked smart object fixture and the three policies.

### TEST-PER-185 — Boundary lint
- **Verifies:** AC-PER-185.1
- **Method:** the architecture lint run over the crates of the namespace.

### TEST-PER-624 — Link record surfaces
- **Verifies:** AC-PER-180.2, AC-PER-180.3, AC-PER-180.4, AC-PER-180.5, AC-PER-180.6, AC-PER-180.7, AC-PER-180.8, AC-PER-180.9, AC-PER-180.10, AC-PER-180.11, AC-PER-180.12, AC-PER-180.13, AC-PER-180.14, AC-PER-180.15, AC-PER-180.16, AC-PER-180.17
- **Method:** integration and MCP contract runs of link_set and link_remove: limits, refusals, undo and the agent and CLI surfaces.

### TEST-PER-625 — Detection and observation
- **Verifies:** AC-PER-181.4, AC-PER-181.5, AC-PER-181.6, AC-PER-181.7, AC-PER-181.8, AC-PER-181.9, AC-PER-181.10, AC-PER-181.11, AC-PER-181.12, AC-PER-181.13, AC-PER-181.14, AC-PER-181.15, AC-PER-181.16, AC-PER-181.17, AC-PER-181.18, AC-PER-181.19, AC-PER-181.20, AC-PER-181.21, AC-PER-181.22, AC-PER-181.23, AC-PER-181.24, AC-PER-181.25
- **Method:** integration runs of debounce, polling, host observation, check and observe; property statements over generated observation and hash sequences; a static check of the BLAKE3 use.

### TEST-PER-626 — Resolution refusals and undo
- **Verifies:** AC-PER-182.4, AC-PER-182.5, AC-PER-182.6, AC-PER-182.7, AC-PER-182.8, AC-PER-182.9, AC-PER-182.10, AC-PER-182.11, AC-PER-182.12, AC-PER-182.13, AC-PER-182.14, AC-PER-182.15, AC-PER-182.16
- **Method:** integration runs of resolve refusals, undo of Reload, Relink and Detach, and the Reload transaction; MCP contract and CLI runs.

### TEST-PER-627 — Policies and listing
- **Verifies:** AC-PER-183.2, AC-PER-183.3, AC-PER-183.4, AC-PER-183.5
- **Method:** integration runs of the AutoReload and Silent policies and of the qry:external.links order and unknown-project refusal.

### TEST-PER-628 — Bounded hash jobs
- **Verifies:** AC-PER-184.2
- **Method:** integration run of hash job concurrency, chunk size and cancellation.

### TEST-PER-629 — Boundary reads
- **Verifies:** AC-PER-185.2, AC-PER-185.3, AC-PER-185.4
- **Method:** integration run of the bounded host reads; the static search for time reads and file access in the pure crates.

## Owned event

| Event | Payload (`DetailValue::Map`) | Emitted by |
|---|---|---|
| `evt:external.modified` | `link: Id`; `state: Text`, the new link state; `document: Id` | `cmd:external.check` |

Emitted by `cmd:external.check` through `Effect::Emit` (ADR-0092 item 4); the host request "observe files" is the host's file watcher feeding that command (ADR-1510, pending OQ-int-E4). [checks: PC-C4-16]
