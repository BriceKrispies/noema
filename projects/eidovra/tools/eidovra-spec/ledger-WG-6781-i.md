# WG-6781 ledger, agent i (owner decisions E1 to E4 and the project.new Create request)

Decided by the owner on 2026-12-12 and recorded in `spec/decisions/ADR-1172.md`: E1 (command encoder), E2 (ObjectRef image),
E3 (StoreLocation::Scratch), E4 (optional playback sprite). Item 6 of the brief (store_request.create) is the coordinator's reversible
acceptance and is not in the ADR.

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | ADR number | ADR-1172: the highest ADR-11xx was ADR-1170; ADR-1171 is left for the parallel agent H. Row added to `spec/decisions/README.md` after ADR-1170 (H may add its row in the same place). | brief item 1; ADR-1170 format |
| 2 | E1: baselines pass the command | `project.baseline` and `document.baseline` call `command.bytes(command(Env))` (the envelope's `command`, the accessor used by `effects-jobs.md` section 3.1). `command.bytes(C)` is left as a call: no encoder is written by hand. revisions-branches.md section 2.2 gets the sentence "`command.bytes(C)` is the derived encoder of type `Command` (serialization.md section 2, derived)". | brief item 2; revisions-branches.md section 2.2 |
| 3 | E2: ObjectRef image | `pub struct ObjectRef<T> { pub hash: ContentHash }`, the `PhantomData` field and its `use` line removed, `T` documentation only. The translator accepts a type parameter with no field (`$'ObjectRef'(T)` is declared with `Mk(hash)`), so `T` is kept. The `hash(...)` accessor of G's root blocks translates as the field. | brief item 3; translation checked in the scratch tree |
| 4 | ProjectRoot, StoredDocument, root.* | `$'ProjectRoot'`, `$'StoredDocument'`, `$root.document_entry`, `$root.branch_entry`, `$root.counter_entry`, `$root.pin_bytes` translate with no hole. `$project_root.bytes` still holds on `tr.type-mismatch:array.map` because `pins` is an `OrdSet` (std.Set) and the translator has no set-to-array operation (see questions 1). `$project_root.object_hash` holds through it. | brief item 3 |
| 5 | E3: Scratch location | `StoreLocation` gets `Scratch { project: Id<Project> }` (store-api.md section 2) with a sentence on the boundary resolution; layouts.md section 3.4 says the core names the store by project and the boundary resolves the path or draft file. `store_location.scratch(P) := Scratch(P)` is a block beside the type. `project.scratch_location` (already a block) now resolves. | brief item 4 |
| 6 | E4: optional sprite | `SpritePlayback.sprite: Option<Id<Sprite>>` (playback.md section 2) with the default `None`. The default sentence says the first `cmd:frame.play` sets it (already the text's rule). Rows that read it: `cmd:frame.stop` and `cmd:frame.seek` row 2 is `\+ playback_sprite_known(State, Document)` (err:sprite.not_found, the error the row already had), the rows after it read `playback_sprite_id(State, Document)`. `cmd:frame.play` rows 6 to 8 write `Some(Sprite)`. The helper names are the existing undefined helpers of those tables, now with the option stated in text. | brief item 5 |
| 7 | E4: DocumentView defaults | `sprite_playback.initial` takes no argument and is `SpritePlayback(None(), Whole(), false, Paused(), Timestamp(0), 0)`. `document_view.initial` is `DocumentView(onion_settings.default(), sprite_playback.initial(), preview_state.default(), tile_edit_mode.default(), tileset_edit_mode.default())`, in the G block of state-model.md section 2.3. `document.created_state` now resolves through it. | brief item 5 |
| 8 | store_request.create for project.new | The row 4 cell is `Store(store_request.create(State, Envelope, Name))`. `store_request.create(State, Env, Name)` (commands-project-document.md, beside cmd:project.new) recomputes the baseline ids and revision as `project.created_state` does, then builds `Create(store_location.scratch(P), Pack(), P, issued_at(Env), initial, Append(P, Some(revision.id_of(Hash))))`. `initial` is the five records of the text: `Object` of the ProjectRoot (`project_root.object_hash`, `object.bytes(1, ...)`), `Object` of the Project value (`hash_object` of `object.bytes(2, canon.encode.project(...))`), `Object` of the Baseline revision (`object.bytes(16, revision.bytes(...))`, the hash `revision.object_hash`), `RefUpdate` of the project head with reason `Create` and expected_old None, and `Checkpoint` of kind `Save` with heads `{B: Ref}` and no open documents. | brief item 6; store-api.md section 1 (Create fields); commands-project-document.md cmd:project.new algorithm step 4 |
| 9 | document.create has no Create | cmd:document.create's only Store row is `Store(history_append(...))` (row 7), which is agent H's row and is untouched. A document is added to an existing project store, so no Create request is emitted. Item 6's cell change does not apply to it. | brief "Do not touch" list; commands-project-document.md cmd:document.create |
| 10 | Holes behind store_request.create | The definition holds on its first unknown, `project_root.registry` (question 2). The body also calls `canon.encode.project` (allowed, derived encoder of the Project value, the only `canon.encode.*` call of this work) and `map.empty()` inside `map.insert` (see question 3). The translator reports one hole per definition, so these do not change the total count. | translation experiment in a scratch copy |
| 11 | Hole total | 8731 before, 8722 after (ObjectRef, Scratch and E4 each close holes; the new definitions add none to the total). | `holes.json` count |

## Reach, before and after

| Root | Before | After |
|---|---|---|
| `$app.step` | reached 1371, holding 6 | reached 1385, holding 5 |
| `cmd:project.new` | reached 83, holding 3 | reached 82, holding 2 |
| `cmd:document.create` | reached 26, holding 2 | reached 94, holding 2 |

The reach of `cmd:document.create` grows because `document_view.initial` now resolves and its closure is reached; no new hold appears in it.
`$app.step` no longer holds on `$project.scratch_location`; its holds are `store_request.create`, `project.baseline`,
`document.baseline`, `history_append` (H) and `ui:panel.palette_remap` (not mine).

## canon.encode.* names called by the new blocks

- `canon.encode.project` (in `store_request.create`, argument: `map.get(projects(project(S1)), P)`, the Project value of the new
  project). Its Document body is not needed here: document.create emits no Create.
- `command.bytes` is still called (`command.bytes(command(Env))` in `project.baseline` and `document.baseline`) and is unknown, as
  the derived encoder of `Command` does not exist yet. It is not a `canon.encode.*` name; it is the derivation's `command.bytes`.

## Questions for the coordinator

1. **Set to array (`pins`).** `ProjectRoot.pins` is `OrdSet<ObjectRef<BakedChannels>>`, which the translator types as `std.Set`. The
   spec has no operation that lists a set's elements in order (`set.has`, `set.insert`, `set.remove`, `set.size` only;
   `mechanical-forms.md` section 8 gives the image of `OrdSet` as an array). `project_root.bytes` therefore holds on
   `tr.type-mismatch:array.map`. Options: (a) the translator gains a set-elements operation (`set.elements(S)`, the ordered array of
   `S`), which the spec then uses; (b) the pins are listed as an `OrdMap` or `Vec` in the type (a shape change, owner PER). Recommendation:
   (a), a translator operation that agrees with the stated image. Not changed here (translate.py is not in my scope).
2. **`project_root.registry(S, P)` (Question 9 of ledger WG-6781-g).** The ProjectRoot value of project `P` after the create is what
   `store_request.create` and `project_root.hash` both need. Its projection is still undefined (the `ProjectState` id counters are
   global, `pins` is not a field). Owner PER to state it. Left as a hole.
3. **`map.empty()` inside `map.insert` (translator).** `map.insert(map.empty(), B, Ref)` fails with
   `tr.cannot-infer-type-arguments:map.empty` even when the enclosing definition declares the map type; `map.empty()` as a constructor
   argument with a known expected type works. Needed for a one-entry heads map in the Checkpoint. Option: the translator propagates the
   expected type into the first argument of `map.insert`, or the spec writes a single-entry map constructor. Not changed.
4. **E4 reading for stop and seek.** With the sprite `None`, `cmd:frame.stop` and `cmd:frame.seek` answer `err:sprite.not_found`
   (their row 2 already named that error). The alternative is a no-op for stop on a never-played document. I took the first, as the
   existing error row reads. Owner ASE to confirm.
5. **SCN-04 conflicts with E4.** `spec/reference-scenarios/SCN-04-traditional-pixel-art-3.md` (step 29) says the default
   `SpritePlayback` of an open document has sprite `spr_01HZZ4Q2B6G8YP4VM9TK3XN7RD`. With the default now `None`, that seek needs an
   earlier `cmd:frame.play` in the scenario. The scenario is not a block and is not changed here. Owner ASE to update the scenario.
6. **Canonical text of `Scratch`.** `domain-events.md` and `persistence/_interfaces.md` use the canonical text of `StoreLocation` in
   `evt:project.open_failed`. No text is given for the `Scratch` variant. Owner PER to state it (a `scratch:<project-text>` form is one
   option, not chosen here).
7. **Item 6 is reversible.** `store_request.create` is my reading of store-api.md section 1 and the project.new algorithm; it is
   listed here for the coordinator's acceptance, as the brief said.
8. **ADR-1171 and the README.** I added the ADR-1172 row directly after the ADR-1170 row of `spec/decisions/README.md`. Agent H may
   add the ADR-1171 row in the same place; a merge conflict there is for the coordinator.
9. **`command(Env)` accessor.** The baselines use `command(Env)`, the envelope's field accessor as `effects-jobs.md` section 3.1 uses it.
   I did not check that the translator defines this accessor for `CommandEnvelope`; the reach shows no hold on it.

## Holes that remain

Reach over the three roots after this work (translation of this worktree, `reach.py` first unknown per definition):

- `$app.step` (reached 1385, holding 5): `$store_request.create` (`project_root.registry`, question 2); `$document.baseline`
  (`project_root.hash`, Question 9 of WG-6781-g, and `command.bytes`, derivation); `$history_append`
  (`store_request.append_history`, agent H); `$project.baseline` (`project_root.hash`); `ui:panel.palette_remap`
  (`spec.view-model-variable-undeclared:Usage`, not in this work).
- `cmd:project.new` (reached 82, holding 2): `$project.baseline` (`project_root.hash`, WG-6781-g Question 9); `$store_request.create` (`project_root.registry`, question 2). Behind these: `canon.encode.project` (derivation),
  `map.empty` inference (question 3), `project_root.bytes` (question 1), `command.bytes` (derivation).
- `cmd:document.create` (reached 94, holding 2): `$document.baseline` (`project_root.hash`, as above); `$history_append`
  (`store_request.append_history`, agent H, row 7 untouched).
- Not in these roots but changed here: `$project_root.bytes` (`tr.type-mismatch:array.map`, question 1); `$project_root.object_hash`
  holds through it.
