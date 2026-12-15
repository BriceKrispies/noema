# Ledger WG-6827: review of the entity-query adoption

## Gate row for document-scoped edits

Authority: `persistence/commands-project-document.md` section 1 rule 1 says a command that names a document checks that the
document is in its project (`err:document.not_found`) and, for document-scoped edits, that the document is open
(`err:document.not_open`). The derived members `asset.exists`, `clip.exists`, `override_layer.exists` and the rest read the open
view of the document (`document.view`), so a stored document that is not open would have answered `err:asset.not_found` or
`err:clip.not_found`. Each `cmd:` table below named the stored-document row `document.stored.exists(State, Project, Document)` and then
a document-keyed derived member, and had no open row. A row `\+ open_document.exists(State, Document)` with outcome
`err:document.not_open` now follows the stored-document row; later rows are renumbered by one, the `Errors` field lists
`err:document.not_open` after `err:document.not_found`, and the two row references in `animation/clip-commands.md`
(`curve.set_tangents`, `curve.simplify`) follow the renumbering. Queries (`qry:`) are not edits and are unchanged.

- `animation/anim-commands.md`: `cmd:cmd:anim.bind`, `cmd:cmd:anim.unbind`, `cmd:cmd:anim.layer_add`, `cmd:cmd:anim.layer_remove`, `cmd:cmd:anim.layer_set`, `cmd:cmd:anim.layer_reorder`, `cmd:cmd:anim.key_pose`, `cmd:cmd:anim.bake`, `cmd:cmd:anim.bake_commit`, `cmd:cmd:animstate.create`, `cmd:cmd:animstate.delete`, `cmd:cmd:animstate.set_base`, `cmd:cmd:animstate.clear_base`, `cmd:cmd:animstate.add_state`, `cmd:cmd:animstate.remove_state`, `cmd:cmd:animstate.set_state`, `cmd:cmd:animstate.add_param`, `cmd:cmd:animstate.remove_param`, `cmd:cmd:animstate.set_transition`, `cmd:cmd:animstate.remove_transition`
- `animation/clip-commands.md`: `cmd:cmd:clip.import_baked`, `cmd:cmd:clip.delete`, `cmd:cmd:clip.rename`, `cmd:cmd:clip.set_timing`, `cmd:cmd:clip.add_channel`, `cmd:cmd:clip.remove_channel`, `cmd:cmd:clip.set_channel_enabled`, `cmd:cmd:clip.set_driver`, `cmd:cmd:clip.add_event`, `cmd:cmd:clip.remove_event`, `cmd:cmd:clip.set_event`, `cmd:cmd:clip.retarget`, `cmd:cmd:clip.duplicate`, `cmd:cmd:key.insert`, `cmd:cmd:key.delete`, `cmd:cmd:key.move`, `cmd:cmd:key.set_value`, `cmd:cmd:key.set_curve`, `cmd:cmd:curve.set_tangents`, `cmd:cmd:curve.simplify`, `cmd:cmd:curve.simplify_commit`, `cmd:cmd:curve.scale_time`
- `editor/non-destructive/bake.md`: `cmd:cmd:bake.node`, `cmd:cmd:bake.layer`, `cmd:cmd:bake.raster_detach`
- `editor/non-destructive/conflicts-commands.md`: `cmd:cmd:conflict.keep`, `cmd:cmd:conflict.reanchor`, `cmd:cmd:conflict.discard`, `cmd:cmd:conflict.bake`
- `editor/non-destructive/overrides-commands.md`: `cmd:cmd:override.layer_rename`, `cmd:cmd:override.layer_set_enabled`, `cmd:cmd:override.layer_delete`, `cmd:cmd:override.entry_add`, `cmd:cmd:override.entry_set`, `cmd:cmd:override.entry_remove`, `cmd:cmd:override.pixel_paint`
- `physics/commands.md`: `cmd:cmd:physics.body_set`, `cmd:cmd:physics.body_remove`, `cmd:cmd:physics.collider_add`, `cmd:cmd:physics.collider_set`, `cmd:cmd:physics.collider_remove`, `cmd:cmd:physics.constraint_add`, `cmd:cmd:physics.constraint_set`, `cmd:cmd:physics.constraint_remove`

## Arity corrections

- `qry:physics.check` row 2: `asset.exists(State, Asset)` is `asset.exists(State, Document, Asset)`; `CheckArgs` carries the document.
- `cmd:sim.init` rows 1 and 2 and the criteria in `physics/requirements-extensions.md`: the scope names an asset or a scene with no
  project or document, so no derived member applies. They call `scope.asset_exists` and `scope.scene_exists`, described in the prose
  after the table (the holder is found through the asset locator of the open projects). Open question for the owner: whether the
  scope should name its document, which would let the derived members apply.
- `qry:export.profile_list` row 1: `document.exists(State, Document)` passed an `Option`; it is `document.exists(State,
  option.value(Document))`. The meaning stays the open view, which is what the `doc` home of `export_profile` reads.

## Dead definitions removed

`env.has_scene` (`environments/commands-scene.md`) and the declaration `render.binding_exists` (`rendering/commands.md`); both are
replaced by `scene.exists` and `render_binding.exists`.

## Other changes of the review

- `qry:sprite.info` outcome reads `option.value(sprite.find(State, Sprite))`, since the derived `sprite.get` takes the document.
- The note on `unique(sprite)` states that INV-DATA-029 holds within one project and that the cross-project part is open (ADR-0152).
