# WG-6849 adversarial review

Scope: the merged expansion (master 259d522). Method: mechanical sweeps over the spec registry (cmd/qry Undo and Surfaces fields, stated counts, stored types against `persistence/evolution.md`), plus three read-only area sweeps (destructive interactions, determinism, UI to command signatures) whose findings were verified by reading before use. Fixed in place unless marked owner question (OQ) or open.

## Fixed findings

| Id | Category | Files | What was wrong | Fix |
|---|---|---|---|---|
| R-01 | Contradiction (count) | `architecture/gates-requirements.md`, `effects-jobs-requirements.md` | `JobKind` stated as 14 variants; it has 20 | 20 / nineteen |
| R-02 | Missing (perf) | `performance/techniques-incremental.md`, `tests.md`, `expanded-workloads.md` | the six new job kinds had no counted unit, reference input or AC coverage; "fourteen of 14" literals | six unit rows, three workloads (`WL-EXP-PEAKS`, `-TIMELAPSE`, `-HASH`), counts 20 of 20 |
| R-03 | Undo/history | `persistence/history-undo.md`, `dependency-graph.md`, `asset-history.md` | `dep.repair` said revision kind `Repair`, `asset_restore` kind `Restore`; `RevisionKind` has neither; class table did not list the project-wide commands | kinds corrected to `Transaction` / `Edit`; class table rows added for `project.batch_apply`, `dep.repair`, `scene.override_promote`, `revision.asset_restore` |
| R-04 | Saved format | `data-model/project-document.md`, `persistence/evolution.md` | `Project.export_naming: ExportNaming` was an undefined type; no default or migration; `FontRef::Bitmap` and the 6 appended `ChannelTarget` variants had no stored-additions row; `Clip`/`Skeleton` had no migration row; Document/Project rows said "four maps" (five and nine) | type is `NamingConvention` with a stated identity default; rows and counts fixed |
| R-05 | Contradiction | `editor/pixel-editor/tools/text-tool.md` | `FontRef` lacked the `Bitmap` variant that `pt-fonts.md` relies on | variant index 2 added |
| R-06 | MCP discovery | `mcp/expanded-surface.md` | 32 namespaces (fx, smart, vector, tilelayer, lighting, model, catalog, ...) had no `CapabilityDomain`, which the registry lint requires | one assignment table |
| R-07 | Contradiction (count) | frontend `testing.md`, `testing-coverage.md`, `types.md`, `workspaces/criteria.md` | 12 / 13 presets stated where there are 15; REQ-UI-651 title | fifteen |
| R-08 | Determinism | `rendering/pixel-3d.md` vs `rasterization.md` | opposite depth tie rule (earlier vs later object wins) | later in `object_order`, as the canonical rasteriser |
| R-09 | Determinism | `synthesis/procedural/catalog-image.md` | `palette_quantise` in OKLab f64, against the integer Q12 rule of contracts and `colour-modes.md` | integer Q12 squared distance, ties to lowest index |
| R-10 | Destructive | `animation/pixel-bake.md` C6 | painting silently accepted a Drifted frame, against `derived-content.md` 6.3 | accept_drift is the only way back, or an explicit listed accept |
| R-11 | Destructive (class) | `architecture/derived-content.md` 6.7 | see design smell S-2 | one destructive-command guard rule |

## Owner questions (both decided 2026-12-13)

- **OQ-1 resolved.** Project-scope tables and libraries are class `ProjectEdit`: ordinary undoable `Edit` revisions on the project, on a per-actor-session `ProjectUndoStack` separate from document stacks (`history.undo/redo/goto` take `document: null` for it), with the new refusal H9 `err:history.project_conflict`. `Registry` shrinks to project scope, branch definitions, the document list and pins. Agents use the normal permission profiles (`err:branch.library_scope` removed). One definition: `persistence/history-undo.md` 2.1 and the class table; ADR-1560 supersedes ADR-0873; every affected command Undo line, capability and test text was made consistent.
- **OQ-2 resolved.** The CPU result is canonical; a GPU path is exact only when it is the integer-only ADR-0016 stage with a conformance row of zero differing bytes, otherwise a preview labelled approximate (`term:gpu-preview`). One rule: `architecture/contracts.md` 13, ADR-1561. Perspective, shader noise and the other equal-bytes claims were restated against it.

## Resolution of the open findings

Destructive (S-2; one rule and one table in `architecture/derived-content.md` 6.7; each row command carries `confirm_lose`, `err:destructive.confirm_mismatch` and a `Guard` field; UI rows name the dry run): resolved for `skin.auto_weights`, `skin.mirror_weights`, `channel.generate`, `channel.remove`, `anim.correction_transfer` (now anchored by source time), `generator.bake_unlink`, `fx.correction_resolve`, `fx.crop_commit`, `clip.remove_channel`, `scene.overrides_prune`, `scatter.rule_delete` (a holder delete is destructive, INV-ARCH-025 text clarified), `terrain.delete`, `tilelayer.delete`, `dep.repair` (plan hash covers held content), `model.reimport` (Model3d reload wording), `bone.remove` (IK chains, contacts and pose entries cascade; a skin reference stays the R08 refusal `err:bone.in_use`) and `animation/pixel-bake.md` anchoring. `export.sync_resolve Keep`: guarded and a kept marker is stated on the session sync ledger, but see Still open.

Determinism (S-4; one definition each): stream-key grammar, composition, reuse and per-pixel draws are `architecture/seeds.md` 0 (the others are sub-grammars used as one segment; `custom-nodes.md` `hash(px, stream)` now has a formula); palette hue sort uses the integer `hue_key` of `raster/colour-modes.md` 8.4a (no run-time `atan2`); the vfx rate is `rate_milli: u32` with one rounding; the slerp parallel epsilon is `limit.geo_slerp_parallel_eps` (1e-12) in curves, limits, IK and ADR-0654; the depth channel decodes by `material-lighting.md` 2.3 and quantises by `raster.depth_units`; the env-hash field count is a derived marker; `art_hash` has one rule in `procedural/model.md` referenced from the run key and the node text. The OKLab Q12 and depth quantum definitions already had one owner (`colour-modes.md` 8.4, `rasterization.md` 1.2); the stragglers that restated them now point there.

UI to command signatures (S-5; checks below): fixed `tool.set_settings` and `prefs.set` rows (`ToolSettings.fill_tolerance/fill_contiguous`, `prefs.set { change: ToolDefault }` key `slices.transform`), Feather removed and Grow/Shrink become Expand/Contract with the registry range 1..=64, brush size range referenced from `limit.brush_dim_min/max` (256), Surfaces back references (`dither.fill_region`, `dep.explain`, `export.profile_get`, and the modal-dialog commands as "via the form it opens"), `Remove companion` and Hide/Isolate stated as local state that never writes a command.

## Counts

Fixed: 13 earlier, plus the 51 open findings resolved above (destructive 17, determinism 21 through the 8 canonical definitions, UI 13). Owner questions 2, both resolved. Still open: 3 (below).

## Still open

1. `export.sync_resolve Keep` has no undo step (session state) and the kept marker is not a stored field, so it does not survive a restart. Persisting it needs a stored field (a kept-hash list on `SyncTarget`), a saved-format change with a migration; not decided here, owner to confirm.
2. `clip.remove_channel`, `channel.remove` and `generator.bake_unlink` have no acceptance criterion of their own; the guard is covered by the generic lint and the 6.7 criterion only.
3. `bone.remove` no longer cascades skin influence; if the owner prefers cascade over the R08 refusal, R08 in `rigging/data-structures.md` changes.

## Checks added (all in `tools/specval_checks.py`, run by `tools/specval.py`; `python tools/specval_checks.py --selftest`)

- **Counts (S-1):** `<!--n:variants|fields|defs:SUBJECT-->N` markers are validated against the definitions; a wrong literal is an error and `python tools/specval.py --fix-counts` rewrites them.
- **Destructive (S-2):** every row of the 6.7 table must carry `confirm_lose`, the mismatch error and a `Guard` field; a guard on a command outside the table, or a UI row sending a classified command without naming its dry run, is an error.
- **UI payloads (S-5):** `cmd:ID { field }` in prose or UI rows may only name fields of the registry Payload; `Type.field` must exist; a command Surfaces entry for a UI element must be answered by that element or be written "via".

## Design smells

- **S-1** counts as prose: fixed by markers and the count check. **S-2** per-command guards: one table, one rule, lint. **S-3** project storage without an undo model: OQ-1 above. **S-4** determinism per file: one definition each, uses reference it. **S-5** UI payloads by hand: payload and Surfaces lints.

## Judged clean

Limit constants (no `limit.*` or const with two values); command Surfaces (every command except one host query has an MCP tool); derived-content 6.1 to 6.5 as a model; owner decisions S1 to S24, I1 to I14 applied as written; ADR-1517 perspective amendment of contracts 7.3; menu count (18); `PanelKind` count 114; id collisions (specval 0 errors).
