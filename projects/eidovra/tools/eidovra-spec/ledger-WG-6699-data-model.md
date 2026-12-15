# Ledger of WG-6699, part data-model: mechanical forms for the DATA commands and queries

Task-ID: WG-6699 (parent WG-6695). Worktree `C:/dev/eidovra-wt/e2`, branch `wg-6695-e2`. Forms per `spec/traceability/mechanical-forms.md`
(ADR-1116). Files edited: `spec/data-model/commands-asset.md`, `commands-component.md`, `commands-node.md`, `operations.md`, `limits.md`.
Every edit is an insertion: the 23 sections keep their original prose, and the diff of the five files has no removed line.

## 1. Edits

Kind: `restate` (the form writes down what the cited text decides), `derive` (a consequence the text does not spell out), `add` (a field or table
whose content is copied from cited text), `flatten` (a payload reduced to the fields a generator draws), `OQ` (the text leaves a choice open).

| # | File | Id | Kind | Before | After | Why the meaning is the same, or the question |
|---|---|---|---|---|---|---|
| 1 | commands-asset.md | cmd:asset.create (REQ-DATA-029, REQ-DATA-011, REQ-DATA-017, REQ-DATA-018) | add | no Gating, Effects, Limits, table | Gating (adds REQ-DATA-034), Effects none, Limits assets-per-document, 9-row table, helper sentences, `gen.AssetCreate` | Rows are the Errors and algorithm steps 1 to 6 in order. Generator draws names and tags from the vocabulary of components.md 5.1 for AC-DATA-029.1 |
| 2 | commands-asset.md | cmd:asset.delete (REQ-DATA-029, REQ-DATA-021) | add | none | Gating, Effects, Limits none, 7-row table | Steps 1 to 5 in order; referrers sorted by rule then id as step 2 states |
| 3 | commands-asset.md | cmd:asset.delete, playback row | derive | step 2 says the playback check comes "before every other refusal" | playback row after the project and document gates, before the asset lookup | operations.md section 1 orders the gates first; "every other refusal" is read as covering the asset lookup and the reject rules |
| 4 | commands-asset.md | cmd:asset.duplicate (REQ-DATA-029, REQ-DATA-022) | add | none | Gating, Effects, Limits assets-per-document, 8-row table | Rows follow the Errors line; the copy's id count is the stored entity count (references.md 3) |
| 5 | commands-asset.md | cmd:asset.duplicate, rows 6 and 7 | derive | the text fixes neither the asset-limit row nor the id row against each other | asset limit before id exhaustion, as in asset.create | Same allocation check as asset.create; the node-limit code is not in Errors and cannot fire (the copy has the source's node count) |
| 6 | commands-asset.md | cmd:asset.rename (REQ-DATA-029, REQ-DATA-010) | add | none | Gating, Effects, Limits none, 6-row table | Rows 1 to 5 are the gates and the name check (INV-DATA-006); the same-name no-op is the `renamed_state` helper |
| 7 | commands-asset.md | cmd:asset.set_export_metadata (REQ-DATA-029, REQ-DATA-016, REQ-DATA-031) | add | none | Gating, Effects, Limits none, 8-row table; `export.too_large` marked OQ-6699-2 | Rows 5 and 6 are the owner validation and the size/count bound of the Errors line; the no-op row 7 is step 3 |
| 8 | commands-component.md | cmd:component.add (REQ-DATA-031, REQ-DATA-015, REQ-DATA-016, REQ-DATA-019) | add | none | Gating (adds REQ-DATA-034), Effects, Limits (extension payload, extensions per node), 14-row table | Rows follow the common checks and algorithm steps 1 to 7; the cross rule of step 7 is row 13 |
| 9 | commands-component.md | cmd:component.remove (REQ-DATA-031, REQ-DATA-021) | add | none | Gating, Effects, Limits none, 10-row table | Rows follow the gates, key settability, the presence check and the reject rules of step 3 |
| 10 | commands-component.md | cmd:component.set (REQ-DATA-031, REQ-DATA-015, REQ-DATA-016) | add | none | Gating, Effects, Limits (as add), 16-row table; row 12 marked OQ-6699-3 | Steps 1, 2, 4, 5 of add with the presence check replaced by row 8; the cross rule and the in-use reject rule are checked on the resulting state (algorithm, last paragraph) |
| 11 | commands-component.md | cmd:component.set, row 13 (no-op before the cross rules) | derive | "a replacement equal to the stored value is a no-op" is stated after the cross rules | no-op row before the cross rules | A stored state already satisfies the cross rules, so the two orders return the same outcome |
| 12 | commands-node.md | cmd:node.create (REQ-DATA-030, REQ-DATA-011, REQ-DATA-014) | add | none | Gating, Effects, Limits (children, nodes, depth, three transform bounds), 13-row table | Rows are algorithm steps 1 to 6 in order; `transform.invalid` includes the GEO rotation rule, which DATA does not name |
| 13 | commands-node.md | cmd:node.create, step 8 | restate | "Validation of the asset must report no error" | no row; the sentence after the table says the rule is operations.md section 1 step 5 | Step 5 of operations.md is the general validation rule, which has no decision row of its own |
| 14 | commands-node.md | cmd:node.delete (REQ-DATA-030, REQ-DATA-021) | add | none | Gating, Effects, Limits none, 9-row table | Steps 1 to 5; referrers sorted as step 3 states; overrides unchanged (step 4) |
| 15 | commands-node.md | cmd:node.reparent (REQ-DATA-030, REQ-DATA-011) | add | none | Gating, Effects, Limits (depth, children, nodes per asset), 13-row table, `gen.NodeReparent` | Rows are algorithm steps 1 to 7; the no-op of step 4 is row 9 |
| 16 | commands-node.md | cmd:node.reparent, `gen.NodeReparent` | derive | AC-DATA-030.1 draws random reparent commands on random trees | three draws in preorder index ranges; the fixture maps the indices to stored ids | The payload is a node id, a parent id and an index; the tree is the fixture, so the generator draws indices into it |
| 17 | commands-node.md | cmd:node.reorder (REQ-DATA-030, REQ-DATA-011) | add | none | Gating, Effects, Limits none, 10-row table | Sibling range `0 ..= len - 1` of the algorithm; no-op of an unchanged index |
| 18 | commands-node.md | cmd:node.rename (REQ-DATA-030, REQ-DATA-010) | add | none | Gating, Effects, Limits none, 8-row table | Rows are the gates and the name check; same-name no-op |
| 19 | commands-node.md | cmd:node.set_transform (REQ-DATA-030, REQ-DATA-013) | add | none | Gating, Effects, Limits (three transform bounds), 9-row table | Validation of INV-DATA-008, then the no-op of an unchanged transform |
| 20 | commands-node.md | cmd:node.set_semantic_tags (REQ-DATA-030, REQ-DATA-018) | add | none | Gating, Effects, Limits (tags per node), 11-row table; row 7 marked OQ-6699-4 | Steps 1 to 5 in order; `tags.unknown` is the SemanticTag::new refusal of step 2 |
| 21 | operations.md | qry:asset.list (REQ-DATA-033) | add | none | Gating, Limits none, 3-row table | Errors are the two gates; queries are answered on closed projects, so no project-open row (project-document.md 6) |
| 22 | operations.md | qry:asset.get (REQ-DATA-033) | add | none | Gating, Limits none, 4-row table | Errors in gate order |
| 23 | operations.md | qry:node.get (REQ-DATA-033) | add | none | Gating, Limits none, 5-row table | Errors in gate order |
| 24 | operations.md | qry:node.world_transforms (REQ-DATA-033, REQ-DATA-012) | add | none | Gating, Limits none, 7-row table with `walk.error` | Codes in the order the asset-node.md 4.1 walk produces them (step 0, then Enter steps); the walk itself is the restate source |
| 25 | operations.md | qry:component.get (REQ-DATA-033) | add | none | Gating, Limits none, 6-row table | Errors in gate order |
| 26 | operations.md | qry:validate.asset (REQ-DATA-032) | add | none | Gating (adds REQ-DATA-033, the read-only rule), Limits none, 4-row table | Errors in gate order |
| 27 | operations.md | qry:validate.document (REQ-DATA-032) | add | none | Gating (adds REQ-DATA-033), Limits none, 3-row table | Errors in gate order |
| 28 | operations.md | qry:validate.project (REQ-DATA-032) | add | none | Gating (adds REQ-DATA-033), Limits none, 2-row table | Only the project gate; the report content stays as the section states it |
| 29 | limits.md | REQ-DATA-030, REQ-DATA-011, REQ-DATA-018, REQ-DATA-019, INV-DATA-006, INV-DATA-008, INV-DATA-031 | add | MAX_* constants in section 1 only | **Limits table.** of 12 `limit.data_*` atoms; section 1 names unchanged | The values are copied from section 1. The counter bound is not declared here: the id-exhaustion rows use `limit.id_counter_max` of identity.md (see the cross-area notes) |

Count of decision tables: commands-asset.md 5, commands-component.md 3, commands-node.md 7, operations.md 8 (23 of 23 `cmd:` and `qry:`
sections). Every `Errors` code of these sections is the outcome of a row, and every row outcome is in `Errors` (the checker's `form:` rules 3 and 5 pass).

## 2. Owner questions

| Question | Ids | Question | Options | Recommendation |
|---|---|---|---|---|
| OQ-6699-1 | REQ-DATA-034, ADR-0210, operations.md 1 steps 1 and 2, project-document.md 1.2 | When the project id is unknown, which code do the DATA commands return: `project.not_found` or `validate.project_not_open`? The text says the ARCH check of open projects comes first and that an unknown project is `project.not_found`. | (a) `project.not_found` first, then `project_not_open` (row 1 of every command table); (b) `project_not_open` first, as the ARCH check is written, which makes `project.not_found` unreachable for the DATA commands | (a). It keeps the sentence "an unknown project is `project.not_found`" true; (b) makes that code dead in all 20 commands **Resolved (ledger recommendation, 2026-12-11):** Option (a) applied: project.not_found row first, project_not_open second, in all 15 DATA command tables of commands-asset, commands-component and commands-node; marker removed from Ref cells only. |
| OQ-6699-2 | REQ-DATA-016, ADR-0218, export/compile-pipeline.md | `asset.set_export_metadata` may return `err:component.limit_exceeded` for the size or count of the payload, but no limit in limits.md covers an `ExportMeta` payload. `limit.data_extension_payload_max` is for extensions only. | (a) reuse `limit.data_extension_payload_max` (1 MiB); (b) EXP declares its own size and count limit in its file, and DATA cites it; (c) drop the code and let EXP's validator refuse an oversized payload | (b). The bound belongs to the owner of the payload type, which is EXP **Resolved (ledger recommendation, 2026-12-11):** Option (b) applied: cmd:asset.set_export_metadata row 6 now tests limit.exp_meta_bytes_max and limit.exp_meta_tags_max, both declared in the EXP Limits table of compile-pipeline.md (4096 bytes and 16 tags, the tag count being the one type:ExportMeta already states); prose in commands-asset.md updated. |
| OQ-6699-3 | REQ-DATA-019, REQ-DATA-031, AC-DATA-031.1 | `component.set` on an extension of a node that already holds MAX_EXTENSIONS_PER_NODE extensions: step 5 of `component.add` says "fewer than", which refuses a replacement that adds no extension. | (a) the count check applies to `component.add` only; a replacement is refused by size and schema alone; (b) as stated, the replacement is refused at the maximum | (a). The limit counts extensions, and a replacement leaves the count unchanged **Resolved (ledger recommendation, 2026-12-11):** Option (a) applied: the extension-count row is removed from cmd:component.set (rows renumbered, Limits field drops limit.data_extensions_per_node_max there), since a replacement adds no extension. |
| OQ-6699-4 | REQ-DATA-018, components.md 5.1 | A tag longer than MAX_TAG_BYTES, or otherwise rejected by `SemanticTag::new`: the text names `err:component.unknown_tag` only for a vocabulary miss. The rows of `asset.create` and `node.set_semantic_tags` send every `SemanticTag::new` refusal to that code. | (a) `err:component.unknown_tag` for every `SemanticTag::new` refusal (as written); (b) `err:component.invalid_payload` for a length failure; (c) a new code `err:component.tag_too_long` | (a), the nearest reading. (c) is the cleaner option if the owner wants the length failure separate **Resolved (ledger recommendation, 2026-12-11):** Option (a) applied: every SemanticTag::new refusal, including a tag over the length bound, is err:component.unknown_tag in cmd:node.set_semantic_tags; prose states it, marker removed. |

## 3. Cross-area notes

- **limits.md** (DATA's file): the new **Limits table.** declares twelve `limit.data_*` atoms (name, tag bytes, tags per node, extension
  payload, extensions per node, nodes per asset, children per node, tree depth, assets per document, and the scale and translation bounds). The
  scale bounds are copied from section 1, where GEO owns them (ADR-0213). DATA has no atom for `GEO_EPS_UNIT` (DEF-DATA-R7-871); the rotation check sits
  in `transform.invalid`.
- **identity.md** Limits table declares `limit.id_counter_max` (`18446744073709551615`, with the rule "succeeds exactly when `c + n - 1 < limit.id_counter_max`").
  The DATA rows use that atom and declare no counter limit of their own. `spec/editor/pixel-editor/structure/sprite.md` uses the same atom.
- **ANI** (`animation/time.md` section 4): `playback.refers_to_asset` and `err:anim.in_use` in `asset.delete` row 4.
- **PER**: `err:project.not_found` and `err:document.not_found` are used as the Errors line of the DATA commands state them (OQ-6699-1 for the order).
- **EXP** (`export/compile-pipeline.md`): the `ExportMeta` owner validator and its size bound (OQ-6699-2).
- **Tooling, not in my files**: `tools/noema_forms.py` `section_of` raises `AttributeError` on `export/compile-pipeline.md:673` (a `**Limits table.**`
  marker whose definition line does not match a heading; the file also defines `cmd:export.profile_update` twice, at lines 734 and 741). The whole
  `specval.py --check` run stops there. Checked with a tolerant wrapper in the scratchpad (not committed), the data-model files give no finding.
  Also outside my files: `frontend/viewport/commands.md` (undeclared limits, a `gen.LayerIsolation` with no block, `ok` arity) and
  `persistence/commands-document-activate-revert.md`, `persistence/diff-merge.md` (no Gating/Limits).
- **Generators not added**, by the brief's rule (a generator is added where an AC draws N random commands of this command or its payload type):
  AC-DATA-031.1 (random `Component` payloads; needs the field structure of components.md), AC-DATA-030.5 (random `NodeTransform` variants; needs the
  structure in asset-node.md). AC-DATA-029.2, 029.5, 029.6, 030.2 draw random documents and states, which are fixtures, not payloads. Owner or the
  coordinator to decide whether these need a generator once the payload types are flattened.
