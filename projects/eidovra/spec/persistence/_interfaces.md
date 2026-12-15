# PER interfaces

Owner: PER. Lists what PER consumes from other areas, what it provides, and the contract issues found while writing PER.
Each contract issue names the other area that must act; PER does not edit those areas.

## Consumes

| From | Item | Used in |
|---|---|---|
| DATA | `Id<T>`, `Id::derived`, `DerivationKey`, `alloc_authored`, `Project`, `Document`, `Sprite`, `Asset`, `PixelTile`, `ProjectState::id_counters`, `ProjectState::branches` (CI-PER-01), command envelope, `ProjectName`, `DocumentName`, `DocumentKind`, `NodeKind`, order fields, canonical encoding, validators | `object-model.md`, `revisions-branches.md`, `import-export.md`, `diff-merge.md` §1 |
| DATA | error codes `err:validate.project_not_open`, `err:validate.invalid_name`, `err:validate.id_exhausted`, `err:validate.import_invalid` | `errors.md` §8, `commands-project-document.md` §1, `import-export.md` §3 |
| ARCH | `transition`, `Effect::Store`, `Effect::Emit`, `apply_store_output`, `Precondition::DocumentHead`, `DomainEvent::TimerFired`, `DomainEvent::Owned` (the six PER events of the Owned events table), `app.timer_set`, `JobRequest` (kind `RevisionRenderDiff`), `SessionState` | `store-api.md`, `revisions-branches.md`, `commands-*.md`, `diff-merge.md` §4 |
| REN | `RenderRequest`, `RenderOutput`, `ViewSpec`, canonical encoded pixels, render bindings of a document | `diff-merge.md` §4, `dependencies-cache-gc.md` §4 |
| SEC | capabilities `host.clock` (`HostClock`, Host only), `branch.promote` (`BranchPromote`, `branch.fast_forward`), `history.rewrite` (`HistoryRewrite`, the verbs `revert`, `delete`, `discard` and others), `write.branch` (`Write(branch)`, merge) | `autosave-recovery.md` §8, `commands-project-document.md` §1, `history-undo.md` §5, `diff-merge.md` §9 |
| MCP | agent branch ownership (`owner`), `agent.open`, `promote` (composes `branch.fast_forward`), document precondition | `revisions-branches.md` §4, `commands-history-revision-branch.md` §3 |
| PLAT | `BrowserHandle`, `Download` location adapters, OPFS sync access handles, `move` and handover | `layouts.md` §3, `store-api.md` §6, `import-export.md` §1 |
| ASE | operation classes, undo limit 100, non-linear mode (`part-d-session.md` §4) | `history-undo.md` |
| ART | default art direction preset (`project.new`) | `commands-project-document.md` §2 |
| EXP | compiled exports are not PER's (`import-export.md` §1); derivation id 3 is EXP's | `import-export.md`, `dependencies-cache-gc.md` §4.1 |

## Provides

| To | Item | Defined in |
|---|---|---|
| ARCH | `RevisionId`, `Revision`, `RevisionRef`, `Branch`, `BranchId`, `BranchTable`, `head_of`, `PersistenceSession`, `UndoCursor`, `StoreRequest`, `StoreOutput`, `StorePurpose` (17 variants), `StoreBinding`, `ScanSummary` | `revisions-branches.md` §2, §12; `history-undo.md` §3; `store-api.md` §1 to §4 |
| ARCH, MCP | commands `project.*`, `document.*`, `history.*`, `revision.*`, `branch.*`, `autosave.*` and queries listed in `commands-*.md` | `commands-project-document.md`, `commands-history-revision-branch.md` |
| DATA | object kinds 16 (Revision), 17 (Checkpoint), 18 (PixelTile), 19 (DerivedArtifact), 20 (Sprite), 21 (MigrationMap) | `object-model.md` §4 |
| SEC | `owner_of(&ProjectState, AnyId) -> Option<OwnerRef>` and `owner_of_with(&ProjectState, &OwnerIndexSet, AnyId)`, `project_of(&ProjectState, AnyId) -> Option<Id<Project>>` and `project_of_with`, `project_of_library(&ProjectState, AnyId) -> Option<Id<Project>>`, `AnyId`, `OwnerRef`, `OwnerIndex`, `OwnerIndexSet` (rulings R13.3, REQ-PER-130; the index set is an explicit argument, no function reads `DerivedStore`) | `target-resolution.md` |
| EXP, MCP | `ProjectRoot` and `Document` hashes for export and replay identity | `object-model.md` §3 |
| REN | derivation id 2 (`DERIVATION_REVISION_RENDER_DIFF`) and `RenderDiff` body | `diff-merge.md` §4, `dependencies-cache-gc.md` §4.1 |

## Contract issues

- **CI-PER-01** (ARCH `state-model.md`): `ProjectState` needs `branches: BranchTable`, and `SessionState` needs
  `persistence: PersistenceSession` (`revisions-branches.md` §12). `head_of(&state.session.persistence, branch)` reads the session heads (`revisions-branches.md` §4); `branches` holds definitions only. Owner: ARCH.
- **CI-PER-02** (ARCH `state-model.md`, `OpenDocument`): add `branch: BranchId` and `saved_at: RevisionId`. The undo cursor is not an
  `OpenDocument` field: it lives in `PersistenceSession.undo` (`revisions-branches.md` §12, `history-undo.md` §3). Owner: ARCH.
- **CI-PER-03** (DATA `prefixes.md`, object kinds): kinds 16 to 21 are registered by PER (`object-model.md` §4, including 20
  Sprite and 21 MigrationMap). Owner: DATA to confirm the numbers.
- **CI-PER-04** (MCP `generic-tools.md`): the MCP user and main branch naming must use `main`; `user` is not a branch name.
  Owner: MCP.
- **CI-PER-05** (ARCH `errors.md`): the `err:store.*` namespace and the `err:*` codes of `errors.md` must be registered in the
  error catalogue. Owner: ARCH.
- **CI-PER-06** (ARCH `transition.md` §3): `Precondition::DocumentHead` is checked with `head_of(&state.session.persistence, branch)`, the branch
  being the binding of the envelope's actor for the document (ADR-0867), not the branch checked out at check time. Owner: ARCH.
- **CI-PER-07** (DATA `project-document.md`): the stored form of `Project` omits its documents (`ProjectScope`,
  `object-model.md` §3). **Closed (round 3):** ADR-0216 item 2 decides it, and `object-model.md` S2 lists the stored fields.
- **CI-PER-08** (ASE `part-d-session.md` §4.1): ASE classes "Import (new document)" as `NoEntry`; PER records creation as a
  `Baseline` revision that is not undoable. Owner: ASE to confirm the behaviour is unchanged.
- **CI-PER-09** (PLAT): `BrowserHandle` and `Download` locations and their adapter behaviour (`layouts.md` §3,
  `import-export.md` §1). Owner: PLAT. A handle that is lost mid-operation is reported as `err:store.write_failed` with
  `reason` `handle_lost`; PLAT to confirm this reason.
- **CI-PER-10** (MCP `agent-sessions.md`): agent sessions use `branch.checkout` as their first envelope step
  (`mcp/agent-sessions.md` §5.1). Owner: MCP to confirm.
- **CI-PER-11** (SEC): the capabilities `host.clock`, `destructive.confirm` and `branch.merge` must exist in the SEC
  capability list. **Closed (round 3):** ADR-1017 adds `BranchMerge` and `DestructiveConfirm` to the SEC list and replaces
  `permission.confirm_destructive` with `destructive.confirm`. PER cites them in `commands-project-document.md` §1 rule 3
  and `diff-merge.md` §9; `commands-project-document.md` and `diff-merge.md` no longer use the old name.
- **CI-PER-12** (ARCH `commands.md`): top-level command bytes are capped at 16 MiB for revisions
  (`REVISION_COMMAND_MAX_BYTES`), while the ARCH command size limit is 4 MiB. Owner: ARCH to state that 4 MiB is the command
  limit and 16 MiB is the stored bound, or lower the stored bound.
- **CI-PER-13** (ARCH `runtime.md` R3, `JobRequest`): the job kind `RevisionRenderDiff` must be registered; its completion event
  `evt:revision.compared` is a PER Owned event (Owned events table) and is emitted through `DomainEvent::Owned`; `runtime.md` R3 is cited by `diff-merge.md` §4. Owner: ARCH.
- **CI-PER-14** (DATA `project-document.md` §1.1): the wording of `id_counters` must state that the counters live in
  `ProjectRoot` and in `Commit` records (`pack-format.md` §4.4, ADR-0862). Owner: DATA.
- **CI-PER-15** (DATA ADR-0211, DEF-045): the registration of kinds 3 and 4 in the DATA object table is pending; DATA
  deficiency DEF-PER-R1-045 is open. Owner: DATA. (Round 3: kind 4 is reserved and never assigned, ADR-0211 and ADR-0216;
  the kind-3 body is the PER stored form S3, so DATA's registration of kind 3 must name that body; raised as DEF-DATA-R3-541.)
- **CI-PER-16** (DATA `serialization.md` §4, rulings R9.2, ADR-0872): kind 22 `CelBuffer` (body `StoredPixelBuffer`, a
  separate object that a sprite references by hash) must be registered in the DATA object table. Owner: DATA; raised as
  DEF-DATA-R3-541 with CI-PER-15.
- **CI-PER-17** (AUTO `headless.md`, ADR-1017 item 4): the headless binary issues `cmd:autosave.run` under Host trust, and
  the interactive CLI actor `cli` is refused. Owner: AUTO to confirm the trust class of `eidovra-headless`; raised as
  DEF-AUTO-R3-542.

## Owned events

PER emits these events as `DomainEvent::Owned { namespace, name, payload }` through `Effect::Emit` (ARCH `domain-events.md` §7.2).
Each row is the `evt:` definition of one event. `namespace` and `name` are the two parts of the identifier (for
`evt:project.opened`: namespace `project`, name `opened`). The `payload` is a `DetailValue::Map` (ARCH `commands.md` §4) whose
keys are the field names of the row, in the encoding stated in the row; the payload is a value and holds no reference to state.
Commands name an event by its identifier, never by a `DomainEvent::<variant>` that does not exist.

| Event | Payload | Emitted by |
|---|---|---|
| `evt:project.opened` | `project: Id` (the opened project, `DetailValue::Id`); `recovery_pending: Bool`; `id_map: List` of two-element `List` pairs `[source, target]`, each `DetailValue::Id`, in ascending source order, present (possibly empty) only for a `Copy` import and `Null` otherwise (`import-export.md` §3) | `cmd:project.new`, `cmd:project.open`, `cmd:project.import`, `cmd:autosave.recover` (`commands-project-document.md` §2, `store-api.md` §3) |
| `evt:project.open_failed` | `location: Text` (the canonical text of the `StoreLocation`); `code: Text` (the `err:` code text) | `cmd:project.open`, `cmd:project.import`, `cmd:autosave.recover` (asynchronous failures only) |
| `evt:revision.loaded` | `revision: Id` (the `RevisionId`) | `cmd:revision.load` (after the `Load` purpose has stored the revision) |
| `evt:branch.loaded` | `branch: Id` (the `BranchId`) | `cmd:branch.load` (after its three `Load` steps) |
| `evt:history.loaded` | `branch: Id`; `loaded: Int`, the number of revisions stored by the `LoadHistory` rounds | `cmd:branch.load_history` |
| `evt:revision.compared` | `key: Text`, the lookup key hash of the derived artifact in hexadecimal (`dependencies-cache-gc.md` §4.2) | `cmd:revision.compare` (the job's completion) |

## Round-2 status of the contract issues

Round-2 rulings (`architecture/rulings-r1.md`) and ADR-0866 to ADR-0871 settle the following. The owner named in each
item still has to make its own document match.

- CI-PER-01, CI-PER-02: `ProjectState::branches` and `PersistenceSession` as in `revisions-branches.md` §4 and §12; the
  per-actor bindings of ADR-0867 are added to `PersistenceSession`. ARCH's `state-model.md` must name the bindings and the
  actor view (raised to ARCH, DEF-ARCH-R2-733).
- CI-PER-10: withdrawn by rulings R4.2 and ADR-0867. MCP's `agent-sessions.md` §5.1 must drop the per-envelope checkout
  (raised to MCP, DEF-MCP-R2-734).
- CI-PER-11: PER uses the SEC names of `security/capabilities.md` (`history.rewrite`, `branch.promote`, `host.clock`,
  `write.branch`). SEC has no `permission.confirm_destructive` or `branch.merge`; the `confirmed` rule is a trust rule
  (`commands-project-document.md` §1), raised to SEC for confirmation (DEF-SEC-R2-735).
- CI-PER-12: ARCH's `commands.md` §5 states the 4 MiB command limit and the 16 MiB stored bound (rulings R2.11).
- CI-PER-13: `RevisionRenderDiff` and `evt:revision.compared` are used as named here; ARCH to confirm the
  registration (open with ARCH). The payload and the `evt:` row of `revision.compared` are in the Owned events table of this file (DEF-PER-R7-467).
- CI-PER-14: `ProjectRoot` holds `id_counters` (ADR-0866, ADR-0862); DATA's wording is raised (DEF-DATA-R2-732).
- CI-PER-15: DATA's registration of object kinds 3 and 4 (DATA item, open with DATA).

## Duplicate deficiency id

`spec/reviews/deficiencies/r1-data.yaml` contains an entry with id `DEF-PER-R1-001` (raised by review-r1-data, subsystem
PER, about `id_counters` not persisted). The same id is used by `spec/reviews/deficiencies/r1-per.yaml`. `specval` reports
`duplicate deficiency id DEF-PER-R1-001`. The file belongs to the DATA reviewer and is not edited by PER; the coordinator
must renumber one of the two entries. PER's resolution of the substance (counters in `ProjectRoot` and in `Commit`,
`revisions-branches.md` §2, `pack-format.md` §4.4) is recorded under the PER entry.

## Additions of the scene slice

**Provides (new).** Namespaces `catalog` (`asset-catalog.md`), `dep` (`dependency-graph.md`, shared with `architecture/derived-content.md` §8), `external` (`external-changes.md`); plan and apply of project operations (`project-operations.md`: `qry:project.batch_plan`, `cmd:project.batch_apply`); per-asset history, comparison and restore (`asset-history.md`); the evolution and view-mode policy (`evolution.md`); the derived kinds `DepEdges` and `Thumbnail`.

**Consumes (new).** ENV: `Overlay` and `Lineage` (`environments/composition.md`); EXP: `ExportPipeline` and `NamingConvention` mapping (`export/pipelines.md`); DATA: the reference rows and the `OwnerIndexSet`; ARCH: `JobKind::HashExternal`, the domain events `external.modified`, `export.destination_modified` and `export.pipeline_finished`.

**Contract issues (new).** CI-PER-S1: `Document::catalog`, `asset_lineages`, `external_links`, `tile_kits` and `Project::library_catalog`, `export_pipelines`, `export_naming`, `engine_sync_targets`, `atlas_sets` are stored additions (ledger Q-PER-1). CI-PER-S2: the `catalog`, `deps` and `external` namespaces must be added to `architecture/contracts.md` §9.1 (CR-PER-1).
