# Ledger WG-6751: the active selection of a document (ADR-1163, item 3)

Owner decision 3 of ADR-1163 applied: `SessionState.active: OrdMap<Id<Document>, ActiveSelection>`, with `ActiveSelection { sprite, layer, frame }` (`architecture/state-model.md` sections 2, 2.3 and 10; rule S23). Each reading below was taken from the literal text of the specification or of ADR-1163. Each can be changed by editing the block that states it. Hard-to-reverse points are under "Questions for the coordinator".

## Readings taken

| # | Point | Reading | Source |
|---|---|---|---|
| A1 | Which target of `cmd:selection.set` writes `active` | For `Replace`, `Add` and `Toggle`, the last target of `Targets`, the one that becomes the anchor; for `Range { to }`, `to`; for `Subtract`, nothing. Writes happen only when the actor is `user`. | ADR-1163 item 4 ("selection.* on a layer or a cel"); selection-commands.md `cmd:selection.set` (anchor rule); `active.after_set` |
| A2 | Which target of `cmd:selection.set_primary` writes `active` | The primary `Target` when it is `Some` and the actor is `user`; `None` writes nothing. | ADR-1163 item 4; selection-commands.md `cmd:selection.set_primary` |
| A3 | What a selected item writes | A layer sets `layer`; a frame sets `frame`; a cel sets `layer` and `frame`; any other kind leaves the entry unchanged. | `active.with_target` (state-model section 2.3); `SelectionTarget` variants (selection-commands.md section 1) |
| A4 | Whether a selected layer or frame also sets `sprite` | No. The `sprite` field is kept, and no lookup of the sprite that holds the item is made. The panels offer only items of the active sprite, so the item is in it. Items of another sprite of the same document are not checked (see question Q2). | `active.with_layer`, `active.with_frame` (state-model section 2.3) |
| A5 | `cmd:selection.clear`, `prune`, `remove_missing`, `select_all` | No write. They select no single layer, cel or frame. `select_all` has no single item to take. | ADR-1163 item 4 names the commands that select a layer or a cel; these do not |
| A6 | `cmd:frame.seek` (the frame-number click of the timeline) | For `user`, `active[D].frame` is set to the frame shown; `sprite` and `layer` are unchanged. `cmd:frame.play` and `cmd:frame.stop` write nothing. | ADR-1163 item 4 ("the timeline frame commands"); playback.md `cmd:frame.seek` row 5, `active.after_seek` |
| A7 | `cmd:frame.create`, `duplicate`, `move`, `delete`, `reverse`, `set_duration` and the layer and cel commands | No write. None of them is a selection, and the specification states no rule that they select the new item. | ADR-1163 item 4 names the selection and frame-show commands only |
| A8 | Scope of the writes of open and activate | `cmd:document.open` and `cmd:document.activate` set the entry whatever the actor, as step 3 of the task states. Only the selection and frame-show writes are restricted to `user`. | WG-6751 step 3 and step 4 |
| A9 | Initial value of an absent entry (`active.initial_for`) | First sprite in id order; its top layer, the last of `root_layers`; its first frame, the first of `frame_order`; `None` for a missing one. | ADR-1163 item 3 is silent on the initial value, so the reading of WG-6736 Q3 and the owner's instruction are taken literally; `editor/pixel-editor/structure/types.md` section 3; `structure/layers.md` section 1 |
| A10 | Document value that `active.initial_for` reads on open | The value read through the view chain (`view.branch_document`), as `view.open_document` reads it. `document.open` says the document value is the head of the checked-out branch; the two are the same only when the registry document is the head. | persistence/commands-project-document.md `cmd:document.open`; view-models.md `view.branch_document` |
| A11 | Closing a document | Its `active` entry is removed in the same transition as its `documents` entry (rule S10, and the closing text of `cmd:document.close`); a project close removes them too (rule S23). | ADR-1163 item 3; state-model.md section 7 edge case (S1, S10, S11, S23) |
| A12 | Position of the field in `SessionState` | After `selection`, before `tool`, so that every positional constructor and the setters list it in one place. Every constructor of section 10, the edge case of section 7 and the two constructors of `colour.md` carry `active(S)` or `map.empty()` at that position. | ADR-1161 pattern; ADR-1163 item 3 |
| A13 | `view.active_sprite` for a dangling id | `None`: the view checks that the sprite is in the document (`view.active_sprite_of`). | view-models.md `view.active_sprite`; the defensive reading of Q1 |
| A14 | Panel bodies | No panel body block named "the first sprite in id order" other than `view.active_sprite` itself (grep of `frontend/panels/` and `view-models.md`). Panel bodies already read `view.active_sprite`, so they follow the change through it. | grep, WG-6751 step 5 |
| A15 | Playback default sprite | `editor/pixel-editor/timeline/playback.md` section 2 gives the default `SpritePlayback.sprite` as "the document's first sprite". It is not a panel body and not `view.active_sprite`, so it is not changed here (see question Q4). | playback.md section 2 |
| A16 | Section number in ADR-1163 consequences | ADR-1163 consequence (3) says "`state-model.md` section 1 lists the field `active`". The `SessionState` struct is in section 2 of that file, so the field is listed there; section 1 holds `AppState` only. | architecture/state-model.md sections 1 and 2 |

## Questions for the coordinator

| # | Question | Why it is not decided here |
|---|---|---|
| Q1 | When the active sprite, layer or frame is deleted (`cmd:sprite.delete`, `cmd:layer.delete`, `cmd:frame.delete`, `cmd:layer.group` and `cmd:layer.ungroup` where ids move), should the entry be re-pointed, cleared to `None`, or left dangling? Ids are never reused (types.md section 2), so a dangling id is harmless but the state then holds ids the document no longer has. | Changes the outcome of several delete commands and a rule of the state shape. Hard to reverse once persisted into any state hash. Left as is: reads return `None` (A13), the commands are unchanged. |
| Q2 | Should `cmd:selection.set` and `cmd:selection.set_primary` check that a layer or frame target belongs to the active sprite, and move `sprite` when it belongs to another sprite of the document (the `sprite` lookup of A4)? | The spec has no function that finds the sprite holding a layer; adding one is a new accessor and a rule about cross-sprite selection. Reading used: the `sprite` field is kept (A4). |
| Q3 | Should the panels and the status bar read `active.layer` and `active.frame` (the layers panel marking, the timeline head, the footer frame number)? Only `view.active_sprite` reads `active` in this change. | WG-6751 step 5 asks for the sprite only, for the panel bodies. Defining `view.active_layer` and `view.active_frame` and their panel rows is a new view surface. |
| Q4 | Should `SpritePlayback.sprite` (playback.md section 2, "the document's first sprite") default to `active.sprite` instead? | Playback is session state with its own sprite field, and its default is not a panel body. The ADR does not say. |
| Q5 | Which document value does the initial entry use on open (A10): the head of the checked-out branch, as `cmd:document.open` states, or the registry document, as the view chain reads? | The two are the same only for a document whose head is its registry value. Choosing the head would need a function that reads the head from `PersistenceSession`, which the spec defines (`head_of`), but the view chain does not use. |

## Coordinator answers (WG-6710, 2026-12-12)

`active` is session state: it is never persisted and is in no stored hash (ADR-1163 item 3), so each point below is reversible and is taken as a reading.

| # | Answer |
|---|---|
| Q1 | Cleared, never dangling: a command that deletes the active sprite, layer or frame sets that component to `None` in the same transition (and deleting the active sprite also clears `layer` and `frame`). A group or ungroup that keeps the layer's id leaves it unchanged. |
| Q2 | Yes: a layer or frame target of `cmd:selection.set` / `set_primary` from `user` also sets `sprite` to the sprite of the document that holds it, through one accessor over `Document.sprites` (`sprite.holding_layer`, `sprite.holding_frame`). |
| Q3 | Yes: `view.active_layer` and `view.active_frame` read `active`, and the layer panel marking, the timeline head and the footer frame number use them (view-models.md section 3.2 lists `layer_selected` and `frame_selected` as the session's selections). |
| Q4 | No change: playback keeps its own default, "the document's first sprite" (playback.md section 2), as written. |
| Q5 | The head of the checked-out branch, as `cmd:document.open` states (`head_of`); the spec's command text wins over the view chain's reading. |

## Readings taken for the coordinator answers (follow-up)

| # | Point | Reading | Source |
|---|---|---|---|
| F1 | Q1, clearing on delete | `cmd:sprite.delete` clears the entry when the deleted sprite is `active.sprite` (and then layer and frame too). `cmd:layer.delete` clears `layer` when the active layer is the deleted layer or one of its descendants (`removed` of the receipt). `cmd:frame.delete` clears `frame` when the active frame is removed. Other components are kept. Group and ungroup keep the layer id, so nothing changes. | state-model.md section 2.3 (`active.after_delete_*`); sprite.md, layers.md, frames.md decision tables |
| F2 | Q2, sprite of a selected item | `sprite.holding_layer` and `sprite.holding_frame` find the sprite of the document whose `layers` or `frames` holds the id (`Document.sprites`, first in id order when several match). When no sprite holds it, `sprite` keeps its value. | state-model.md section 2.3 (`sprite.holding_*`, `active.sprite_or`) |
| F3 | Q2/Q5, document value for the holder lookup | The head of the entry's branch, read by `active.head_document` from `RevisionIndex.documents` (persistence section 12). Writes and the initial value use the same reading. The view functions use the registry document of `view.branch_document`, as before. The two readings differ only when the head is not the registry value (see A10); this is recorded as an open point, not decided. | state-model.md section 2.3; persistence/revisions-branches.md section 12 |
| F4 | Q5, initial value on open | `active.ensure` reads the head through `head_of` and the document value of that revision. An absent entry on activate is set the same way, though an open document always has its entry. | persistence/commands-project-document.md `cmd:document.open`; architecture/commands.md section 5 (`head_of`) |
| F5 | Q3, layer marking | The layer row fill marks `view.active_layer`, through `view.active_target` in `view.layers_row_node`. The multi-selection marks (`selection.items`) are unchanged. | view-models.md section 1; layer-hierarchy.md section 7 |
| F6 | Q3, timeline head | The column of `view.active_frame` carries the 2-point playback-colour line; the moving playback head is still not drawn. | animation-timeline.md section 7 ("With a sprite") |
| F7 | Q3, footer frame number | `ui:statusbar.document` shows `frame <n> of <m>` with `n` the 1-based index of `view.active_frame` in `frame_order`, omitted when `None`. | panel-registry.md section 2 |
| F8 | Q4 | No change. | playback.md section 2 |

Holes: the new definitions (`active.*`, `sprite.holding_*`, `view.active_entry`, `view.active_layer`, `view.active_frame`, `view.active_target`, `view.active_sprite_of`) translate without a hole. Command rows that now call the new helpers keep the holes they had: the helpers that the spec never defines (`removed_ids` of frames, `layer.removed_receipt`, `layer.removed_state` and the other `*_state` functions, `selection.set_state`, `playback.seeked_state`, `active.set`).
