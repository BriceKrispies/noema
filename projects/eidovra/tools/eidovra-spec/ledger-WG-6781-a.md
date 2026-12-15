# Ledger WG-6781 agent A: project.new, document.create, document.activate

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | Replica type of the allocation helpers | `alloc.counter`, `alloc.exhausted`, `alloc.advance` and the id builders take `replica_id`, the type of the context variable `Replica`; the `Id` is built from `replica.value(R)` | mechanical-forms.md section 3.2 context table (`Replica` is `ReplicaId`); `id_counters` is keyed by `ReplicaId` (project-document.md section 1) |
| 2 | Count of ids of `cmd:project.new` | Two authored ids: the project id, then the id of its `project` branch (counter + 1). Row 3 is `alloc.exhausted(State, Replica, 2)` | Step 1 allocates one id, but `BranchDef` is keyed by `BranchId = Id<Branch>`, which revisions-branches.md section 4 says is `alloc_authored`; the text names no other source |
| 3 | Count of ids of `cmd:document.create` | Two authored ids: the document id, then the id of its `main` branch (counter + 1). Row 6 is `alloc.exhausted(State, Replica, 2)` | Same reasoning as row 2; the `main` branch has `BranchId` per revisions-branches.md section 4 |
| 4 | Row 4 of `cmd:project.new` and row 7 of `cmd:document.create` | The created-state functions take the command envelope `Envelope` (replica, actor, `issued_at`) instead of `Replica`; the `Store` values keep their shape | The created state needs `created_at` (`issued_at`), `created_by` (actor) and the revision's replica, actor and time; the payload has no time. transition.md (introduction) says `Timestamp` values come from `envelope.issued_at` |
| 5 | `created_at` source conflicts with the table rule | Taken as `issued_at` of the envelope, as row 4 says. mechanical-forms.md section 3.2 and transition.md section 2.2 say no table reads `issued_at` | Only the envelope carries a time for these commands. See question 3 |
| 6 | Accessor `projects(State)` | The rows read `projects(project(State))`. The `projects` accessor on the project layer is a field of `ProjectState`, and `projects(State)` on `AppState` has no field to read. Same meaning as the prose | The notation already used by view-models.md section 1 and colour.md (`projects(project(State))`); a `projects` definition would shadow the field accessor the other files use |
| 7 | `documents_of`, `document_exists`, `project.has_document` | `documents_of(S, P)` reads the registry map of `P`; `document_exists(S, D)` searches every project of `projects(project(S))` for `D`, as the prose says | commands-project-document.md section 3 and commands-document-activate-revert.md |
| 8 | Name grammar | `name.text_ok` checks 1 to 128 bytes (literal, `MAX_NAME_BYTES` of project-document.md section 4 is not in the limits table), `str.is_nfc`, no Unicode `Cc` character (U+0000 to U+001F, U+007F to U+009F; the two-byte form C2 80 to C2 9F is detected on bytes), and no leading or trailing White_Space character (the list of White_Space code points, checked on the UTF-8 bytes of the first and last character) | project-document.md section 4 "Name grammar" items 1 to 3 |
| 9 | Description rule (`str.has_control`) | A control character other than U+000A, as the prose of `cmd:document.create` says. The name grammar forbids U+000A too, so `str.control_from(S, I, Lf)` takes a flag: `Lf` true for names, false for `str.has_control` | commands-project-document.md section 3 (the `str.has_control` clause); project-document.md section 4 item 2 |
| 10 | `project_name.of_index` | `ProjectName(int.to_text(K))` | commands-project-document.md section 2 (the paragraph under the table) |
| 11 | Setters | Added `app_state.with_project`; `session_state.with_open_projects`, `with_documents`, `with_active_document`; `project_state.with_projects`, `with_id_counters`, `with_branches`; `persistence_session.with_heads`, `with_revisions`. Each is the field-setter convention of state-model.md section 10 | WG-6739 row 18 convention |
| 12 | `alloc.advance` | `alloc.advance(S, R, N)` returns the app state with the counter of `R` set to `next + N`. sprite.md `sprite.created_state` already calls it with this shape | sprite.md section 3, `sprite.created_state`; identity.md section 4.1 |
| 13 | `project.created_state` | Inserts the project in `projects`, the `project` branch (name `project`, `document` None, `owner` None, `base` None, `created_at` = issued_at) in `branches.defs`, the project id in `open_projects`, the head and the Baseline revision (`moved = [project (previous None)]`, `parents = []`, `undoable = false`, `pre_root` the empty project root). Label `"project.new"`, message `""`, affected `None`, no inputs. The `Project` has empty libraries, empty export profiles and the art direction `art_direction.initial()` (a gap, question 2) | commands-project-document.md section 2 step 2 to 4; revisions-branches.md section 5 |
| 14 | `document.created_state` | Adds the document (`document.new_record`: kind, name, description, empty content maps, `art_direction` None, `export_profiles` empty, `metadata` with `created_at = modified_at = issued_at` and `created_by = actor`) to the project. Adds the `main` branch (`base` None). Opens it in the session with branch `main`, `saved_at = Some(baseline id)` (a new document is clean), and the view `document_view.initial()` (gap). `active_document` and `active` are not changed. The Baseline has `moved` sorted by branch id, `parents` the previous head of the project branch, `pre_root` the project root before the command and `root` the project root after it | commands-project-document.md section 3 (Result and prose); revisions-branches.md section 5 |
| 15 | Label of the Baseline revision | `"project.new"` and `"document.create"`, the command names | No label is stated for the baseline. The label is 1..=64 bytes (revisions-branches.md section 2), so the command name is used |
| 16 | `changes` of the Baseline | `project.new`: one `ProjectScope` change (before None, after the scope hash). `document.create`: one `Document` change (before None, after the document hash). The registry change is not listed | revisions-branches.md section 3 step 2 lists the registry fields among the compared objects, but `EntityKey` has only `ProjectScope` and `Document` (revisions-branches.md section 2). See question 7 |
| 17 | Project branch of a document | `project.registry_branch(S, P)` finds the branch definition whose `document` is `None` and whose `project` is `P`; its head is the document's parent | revisions-branches.md section 4, `BranchDef::document` (`None` only for the reserved `project` branch) |
| 18 | `active.set` | `active.set(S, D)` = `S` with `active` set to `active.ensure(S, D)` and `active_document` = `Some(D)`, in that order | commands-document-activate-revert.md section 1 (the paragraph under the table) |
| 19 | `history_append` and `create` | Store shorthands are defined as calls of store request constructors that PER has not written (`store_request.append_history`, `store_request.create`). `project.scratch_location(P)` names the scratch location, `store_location.scratch(P)`. The row of `cmd:project.new` names its location: `Store(create(project.scratch_location(project.new_id(State, Replica))))`. The `Store` values otherwise keep their text | Brief: the `ok` rows keep their effect values unless they hold holes; `scratch` was an unbound name |
| 20 | Table rows of `cmd:document.create` and `cmd:project.new` | Only the rows named above change: `projects(project(State))` (rows 1), the `alloc.exhausted` count (rows 3 and 6), the created-state argument (row 4 and row 7), and the scratch location | minimal change |
| 21 | `project.new` and the concepts text | Follows the command: the new project has no documents | domain/concepts.md line 88 says a new project starts with one empty `Mixed` document. See question 5 |

## Questions for the coordinator

1. **Encoders and hashes (blocks the Baseline revisions and the heads).** A Revision carries `pre_root`, `root`, `changes`
   and `command` as hashes and canonical bytes, and `RevisionRef.object` and `RevisionId` are BLAKE3 hashes of the encoded
   revision (revisions-branches.md section 2.1; `revision_id_of`). The encoders are prose only: serialization.md sections 2 to 4,
   object-model.md sections 2 and 3. The gap names used are `project_root.hash`, `project_scope.hash`, `document_object.hash`,
   `command.bytes`, `revision.object_hash` and `revision.id_of`. Options: (a) write the encoders for ProjectRoot, Project,
   Document, Revision and CommandRecord as blocks in serialization.md (a separate task with many types); (b) state a different
   shape of `PersistenceSession.heads` and `revisions` that holds the store's object hash, which is a core type decision.
   Recommendation: (a), with the state shape unchanged. Until then `cmd:project.new` and `cmd:document.create` hold.
2. **Art direction preset.** `art_direction.initial()` (the default art direction of `project.new`) is the value that
   rendering/art-direction/preset.md section "Construction" defines (`ArtDirection::preset(ArtDirPreset::Initial)`). It needs
   the 50-entry palette, the ten ramps, the family map and about a dozen struct shapes from ART (model.md, shading, outline,
   dither) and RAS. It is left as a gap. Recommendation: a separate ART task that writes the preset as one block.
3. **Time for `created_at` and `created_by`.** The payload of `cmd:project.new` and `cmd:document.create` has no time.
   transition.md says `Timestamp` values come from `envelope.issued_at`, but mechanical-forms section 3.2 and transition.md
   section 2.2 say no table reads it. Used here: `issued_at` of the envelope. Decide whether the envelope may be read by a table
   or whether the payload gains `now: Timestamp` (a public interface change, so not decided here).
4. **Id layout.** Two ids are allocated (project and its branch; document and its `main` branch), which the text does not state.
   Confirm, or name the source of the branch ids.
5. **New project content.** domain/concepts.md line 88 says a new project starts with one empty `Mixed` document; the command
   text (project.new step 2, "empty") says no document. Used here: no document.
6. **`history_append(D)` takes only the document.** The shorthand in ~30 rows across the spec has no state argument, yet the
   append batch is built from the revision in the transition (revisions-branches.md section 3 step 8). Decide its signature.
7. **Registry in `changes`.** revisions-branches.md section 3 step 2 compares the registry fields, but `EntityKey` has no
   registry variant. Decide whether `changes` gets a `Registry` key, or the registry change is carried by the `ProjectScope` key.
8. **Document view default.** `DocumentView` (state-model.md section 2) has no default constructor in the spec; its fields
   belong to ASE and other owners (`OnionSettings`, `SpritePlayback`, `PreviewState`, `TileEditMode`, `TilesetEditMode`).
   Used: `document_view.initial()` as a gap.
9. **sprite.md replica typing.** sprite.md's `sprite.created_state`, `sprite.created_ids` and `sprite.ids_exhausted` take `u64`
   for `Replica`, while the context variable is `ReplicaId`. Now that the allocation helpers take `ReplicaId`,
   `$sprite.created_state` reports `spec.ill-typed:u64-vs-adt-type:ReplicaId` (it held before). Owner of sprite.md to retype.

## Holes that remain

Reach over the roots (translation of this worktree):

- `cmd:document.activate`: holding 0 (reached 18).
- `cmd:project.new`: holding 3 (reached 20), each a definition whose body holds a gap:
  - `$project.created_state`: `revision.object_hash` (its body also calls `project.baseline`, `project.scope_hash`, `revision.id_of`,
    `command.bytes`, which are gaps, reported as their own definitions below). Question 1.
  - `$project.scratch_location`: `store_location.scratch` (the scratch path of layouts.md section 3.4 depends on the platform
    temporary directory). Question 1 (the Store request side).
  - `$create`: `store_request.create` (the Create request of store-api.md section 1 for an initial batch of encoded records).
    Question 1 and question 6.
  - Gap definitions beneath `$project.created_state`, listed so that each hole is named: `$project.baseline`
    (`project_root.hash`, `command.bytes`), `$project.scope_hash` (`project_scope.hash`), `$project.new_record`
    (`art_direction.initial`). Questions 1 and 2.
- `cmd:document.create`: holding 2 (reached 26):
  - `$document.created_state`: `revision.object_hash`; it also calls `document.baseline`, `document.object_hash`,
    `document_view.initial`, `revision.id_of`. Questions 1, 7 and 8.
  - `$history_append`: `store_request.append_history` (no state argument, question 6).
  - Gap definitions beneath `$document.created_state`: `$document.baseline` (`project_root.hash`, `command.bytes`),
    `$document.object_hash` (`document_object.hash`).
- Other definitions that changed reason but still hold (not in the roots): `$sprite.created_state` (question 9), and the
  `bake.*` rows whose first unknown is now `bake.*_new_id_count` instead of `alloc.exhausted`, which the bake owner defines.
