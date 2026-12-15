# Review ledger of WG-6695: the mechanical forms and the first-slice closure

Owner decision D11 of WG-6688 (2026-12-11): the specification is edited only to make behaviour mechanical, with its meaning preserved, and each edit cites its
`REQ-` or `AC-` id. This ledger is the review surface: one row per edit, then the owner questions. Branch `wg-6695` of this repository, base `12aee48`.
The forms are defined in `spec/traceability/mechanical-forms.md` (ADR-1116); `python tools/specval.py --check` validates them.

How to read a row. **Kind** is `restate` (the edit writes down what the cited text already decides, so the meaning is the same by construction), `derive` (it writes a
consequence of cited text that the text does not spell out), `add` (a new field or table whose content is copied from cited text) or `OQ` (the text leaves a choice open; the
row carries the marker `OQ-6695-<n>` in the spec and the question is in the second table). Nothing in an `OQ` row is decided. To refuse an edit, revert the row's lines; no
other row depends on it except where the "Why" cell says so.

## 1. Edits to the specification

Rows 1 to 32 describe the edits as committed in `5050481`. Where a row names an `OQ` marker or a text that the owner decision of 2026-12-11 changed, section 3 gives the resolution and supersedes the row (rows 7, 9, 16, 18, 21 to 23, 26, 27 and 29).

| # | File | Id | Kind | Before | After | Why the meaning is the same, or the question |
|---|---|---|---|---|---|---|
| 1 | `traceability/mechanical-forms.md` (new) | ADR-1116 | add | forms not defined | decision table, text table, formula block, Gating, Effects, Limits, Generator, four kernel images, term grammar, validator rules | defines notation only; every example uses ids that the file declares as examples |
| 2 | `decisions/ADR-1116.md` (new) | D11 of WG-6688 | add | none | the decision to adopt the forms, introduced unit by unit | records the owner's D11; adds no requirement, so no work-package count changes |
| 3 | `traceability/identifiers.md` section 9 | ADR-1116 | add | no pointer | one pointer to the forms document | none |
| 4 | `editor/pixel-editor/structure/sprite.md` section 1, Limits table | REQ-ASE-498, REQ-ASE-499, REQ-ASE-404 | restate | limits in prose (65535, 16,777,216, 128 bytes, ratio at least 1, 67,108,864) | one named row each | every value is copied from `types.md` 3.1 and REQ-ASE-498/499 |
| 5 | `sprite.md` `cmd:sprite.create`, Satisfies | REQ-ASE-497, 498, 499 | derive | `REQ-ASE-400, 401, 404` | adds 497, 498, 499 | gap of the consolidated list: `parity/part-c.md` already maps REQ-ASE-497 and 498 to this command and the ACs of 497, 498 and 499 constrain it (AC-ASE-497.1, 498.2, 499.1) |
| 6 | `sprite.md` `cmd:sprite.create`, Gating | REQ-ASE-400, 401, 404, 422, 497, 498, 499, 510, RAS-020 | derive | none | the requirements whose ACs name or constrain creation | 422 (background layer rules, AC-ASE-422.1), 510 (AC-ASE-510.1: a new sprite has the default grid) and REQ-RAS-020 (AC-RAS-020.4 names `cmd:sprite.create`) constrain the created value without being in `Satisfies` |
| 7 | `sprite.md` `cmd:sprite.create`, Effects | SCN-04 step 3 | OQ | none | `eff:Store` | OQ-6695-7: the only evidence is SCN-04 step 3 |
| 8 | `sprite.md` `cmd:sprite.create`, Limits | REQ-ASE-498/499/404, ADR-0201 | restate | none | the six limits the table uses | names only |
| 9 | `sprite.md` `cmd:sprite.create`, Generator, block `gen.SpriteCreate` | AC-ASE-497.1 | OQ | "300 random creates", no generator | a generator of valid payloads (width and height at most 4096, so the area is within REQ-ASE-498) | any generator of valid payloads satisfies "random creates"; the reduction of a draw is OQ-6695-9 |
| 10 | `sprite.md` `cmd:sprite.create`, Result | type `SpriteReceipt` | restate | `SpriteReceipt { sprite, frame, layer }` | `frame: Some(first frame), layer: Some(first layer)` | the type declares `frame` and `layer` as `Option` ("the first frame of a created sprite"); the line now says which variant |
| 11 | `sprite.md` `cmd:sprite.create`, Errors | ADR-0201, `identity.md` 4.1 | derive | five codes | adds `err:validate.id_exhausted` | `alloc_authored` returns it when a counter is at its maximum (`identity.md` 4.1, AseError `IdExhausted`); a creating command allocates, so it can return it. Additive; revert if the owner treats exhaustion as a dispatch error |
| 12 | `sprite.md` decision row 1 | AC-ASE-497.2 | restate | err:document.not_found listed | row 1: the document is not an open document | AC-ASE-497.2 states it for every part C command |
| 13 | `sprite.md` decision row 2 | AC-ASE-498.1, REQ-ASE-498 | restate | prose bounds | width and height in `1..=65535`, area at most 16,777,216 | the boundary cases of AC-ASE-498.1 hold: (65535, 256) accepted, (4097, 4096) and (65536, 1) refused. Position among checks: OQ-6695-1 |
| 14 | `sprite.md` decision row 3 | REQ-ASE-404, `types.md` 3.1 | restate | 1..=128 bytes, no control characters | length 1..=128 and no byte at most 31 or equal to 127 | a byte below 0x20 or equal to 0x7F is a control character exactly, and no byte of a multibyte UTF-8 sequence is below 0x80, so the byte scan equals the character rule. Position: OQ-6695-1 |
| 15 | `sprite.md` decision row 4 | REQ-ASE-404, `types.md` 3.1 | restate | both at least 1, 0 invalid | `x < 1 or y < 1` | the same condition. Position: OQ-6695-1 |
| 16 | `sprite.md` decision row 5 | AC-ASE-499.1 | OQ | err:sprite.pixel_budget_exceeded listed, unreachable | row 5 with the budget guard | OQ-6695-3: the row can never match (cel area at most 16,777,216 against a budget of 67,108,864), so it changes no behaviour |
| 17 | `sprite.md` decision row 6 | REQ-ASE-401, ADR-0201 | derive | not stated for create | id exhaustion refused after the five checks, before any allocation | `pure-functions.md` 1: "every check runs before any allocation, so a refused call allocates nothing" |
| 18 | `sprite.md` decision row 7, blocks `sprite.create`, prose after the table | REQ-ASE-497, ADR-0152, `layers.md` 3, `pure-functions.md` 3 | OQ | Semantics paragraph | the success outcome: one frame of 100 ms, one layer, default palette, id allocation | rows of the Semantics paragraph kept verbatim above; allocation order OQ-6695-2, background colour OQ-6695-4, defaults of new fields OQ-6695-5, history effect OQ-6695-7 |
| 19 | `data-model/identity.md` 4.1 | ADR-0201, REQ-DATA-004 | derive | the algorithm in a comment | two bullets (exhaustion condition, n consecutive allocations) and the `limit.id_counter_max` row | follows from the code of `alloc_authored` in the same section: fails when `next == u64::MAX`, else `next + 1` |
| 20 | `raster/palette.md` `type:PaletteName`, Limits table | INV-RAS-020, REQ-RAS-020 | restate | 64 bytes, 256, 1 in prose | `limit.palette_name_max`, `limit.palette_max_entries`, `limit.palette_min_entries` | values copied |
| 21 | `palette.md` `type:PaletteName`, block `palette.name_ok` | AC-RAS-020.2, INV-RAS-020 | OQ | validity in prose | the predicate as a clause | the whitespace set is OQ-6695-6 (the block calls `char.is_whitespace`); ASCII whitespace other than space is control and already refused |
| 22 | `palette.md` `type:PaletteName`, Generator, block `gen.PaletteName` | AC-RAS-020.2 | OQ | "10 000 random strings each of these classes" | five generator classes (valid, empty, too long, control, edge space) | the classes are the criterion's own; the edge-space class uses U+0020 only, which every reading of OQ-6695-6 treats as whitespace |
| 23 | `palette.md` `type:PaletteEntry`, Generator, block `gen.PaletteEntry` | AC-RAS-020.3 | OQ | "random entries with `rgba.a == 0`" | entries with alpha 0 one case in three | the criterion's own case; reduction OQ-6695-9 |
| 24 | `palette.md` `type:Palette`, block `palette.new` | AC-RAS-020.1, INV-RAS-010 | restate | `Palette::new` in a doc comment | the clause: min_size below 1, size_limit above 256, canonicalise each entry | exactly the comment ("`palette.min_size` for 0 entries, `palette.size_limit` above 256") and the sentence "Canonicalises every entry's rgba"; the privacy of the Rust field is replaced by the statement that INV-RAS-020 holds of reachable states (kernel has no visibility, decision D13) |
| 25 | `palette.md` 8.8, block `palette.default` | AC-RAS-020.4 | restate | the grey ramp in prose | the clause | the cases of AC-RAS-020.4: entries `17*i`, entry `t` transparent for `t` at most 15, no change for `t` at least 16 |
| 26 | `frontend/application-shell/panel-registry.md` 2, text table `ui:statusbar.app` | REQ-UI-122 | OQ | four texts, no precedence, no source for `Saving…` | four rows | the texts are verbatim; precedence OQ-6695-10 and the `Saving…` source OQ-6695-11; the dirty condition is `project_dirty` of `view-models.md` 3.2 ("the project's dirty flag" of the row) |
| 27 | `frontend/panels/palette-remap.md`, text table `ui:panel.palette_remap` | REQ-UI-824 | OQ | "Index 6 "bark dark" is used by 14 pixels in 3 cels." | three rows with the plural rule `en-1` | the sentence and the not-used text are verbatim; the cel count has no source and the unnamed-entry form is not written: OQ-6695-12 |
| 28 | `architecture/transition.md` 2.3, block `transition.wake` | AC-ARCH-045.1, ADR-0116, ADR-0149 | restate | step 1 in prose | the clause | the minimum over timers and `WAKE_SOURCES`, compare with `armed_wake`, `WakeAt` or `Cancel`; an equal-time tie-break needs none because the result is a time (stated beside the block) |
| 29 | `sprite.md` `cmd:sprite.delete` | REQ-ASE-400, REQ-ASE-401, AC-ASE-497.2 | restate | prose fields | Gating, Effects (OQ-6695-7), Limits, a 3 row table | document then sprite checks in the order of the Errors line (OQ-6695-1 applies); receipt `Some`/`None` per the type; counters unchanged per ADR-0152 |
| 30 | `sprite.md` `qry:sprite.info` | REQ-ASE-400 | restate | prose fields | Gating, Limits, a 2 row table, block `sprite.info` | each count is the size of the map of the same name; the duration is the sum over the frames |
| 31 | `architecture/queries.md` `qry:app.status` | REQ-ARCH-050 | restate | prose | Gating, Limits, a total one row table, block `app.status` | each field is the one the type comment names; the dirty list is sorted by id and `jobs_active` counts `Queued` and `Running`, as the Result line says |
| 32 | `tools/specval.py`, `tools/noema_forms.py` (new), `tools/eidovra-spec/census.py` and `closure-first-slice.json` (new) | ADR-1116 | tooling | no form rules | the `form:` rules, a census of holes | tooling only |

No edit, with the reason.

| Gap of the consolidated list | Finding |
|---|---|
| `eff:WriteBlob` undefined | `eff:WriteBlob` occurs in `traceability/identifiers.md` 2.2 as the example identifier of the form, and in two resolved deficiency records. It is cited by no scenario or command. Nothing to define. |
| rounding rules `lin16`, `cbrt15`, `divr` | None is used by a unit of the closure (the palette model and the wake use exact integer arithmetic; `17 * i` is exact). They stay for the unit that uses them (colour modes, compositing). |
| byte payload field type, 13 effect payload types | Not in the closure: `StoreRequest` is opaque in the table (`Store(history_append(Document))`). The rule is the translator's `lower_effect` (decision D12), not specification text. |
| reason texts of `view-models.md` 3.3 | OQ-6695-13, below. Not edited. |

Not committed: the generated files `traceability/registry.json`, `commands.md`, `requirements-index.md` and `decisions/README.md`. A fresh `python tools/specval.py` rewrites them with about 16,000 changed lines
that exist at `12aee48` already (the committed copies are stale), so regenerating them here would bury this ledger. Run it when you are ready to take that diff.

## 2. Owner questions (all resolved by the owner decision of 2026-12-11; see section 3)

The table below is the question as asked. The owner accepted every recommendation as stated (owner decision 2026-12-11, relayed by the coordinator); section 3 lists the edit each resolution made. No `OQ-6695-n` marker remains in the specification.

Each question is marked `OQ-6695-<n>` in the specification where it affects a row. None is decided. "Recommendation" is the reading the nearest text supports; to adopt it, delete the marker.

| Id | Where | Question | Options | Recommendation |
|---|---|---|---|---|
| OQ-6695-1 | REQ-ASE-404, AC-ASE-404.1, `cmd:sprite.create` Errors | Which error is returned when several checks fail at once (a 0 x 0 sprite with an empty name)? | (a) the order of the `Errors` line: document, size, name, pixel ratio, budget; (b) the order of the payload fields: document, name, size, colour mode, pixel ratio; (c) leave the outcome unspecified and test only single failures | (a). The rows 1 to 5 are written that way, and `sprite.delete` follows its own Errors line |
| OQ-6695-2 | REQ-ASE-401, AC-ASE-401.1, ADR-0152, `types.md` 2 | In what order are the ids of a created sprite allocated? | (a) sprite, frame, layer, then cel (the order of the receipt, and the cel comes last because it names the other two); (b) sprite, layer, frame, then cel (the order of the fixed-id table of SCN-04, which says it does not claim the literal strings); (c) any order, the states compare equal up to id renaming | (a). The order is observable: states of the emitted Rust and the reference machine must be byte-equal |
| OQ-6695-3 | REQ-ASE-498, REQ-ASE-499, `cmd:sprite.create` Errors | `err:sprite.pixel_budget_exceeded` is listed for create and can never occur (at most 16,777,216 pixels against a budget of 67,108,864). | (a) remove the code from create's Errors and row 5; (b) keep it as a defensive row; (c) make the budget per document, which changes REQ-ASE-499 | (a). Row 5 is kept for now so that the table and the Errors line agree |
| OQ-6695-4 | ADR-0453, `sprite.md` Semantics | What does `background: Option<Rgba8>` mean when the mode is Grayscale or Indexed? The core receives an `Rgba8` yet "the core does not convert". | (a) the core stores `c` as the layer's `background_colour` and fills the cel with the RAS conversion of `c` (`colour-modes.md` 8.7); (b) the payload type becomes `Option<PixelValue>` of the sprite's mode and a mismatch is `err:draw.color_mode_mismatch`, as ADR-0453 says for drawing payloads; (c) `c` is an `Rgba8` that is already mode-correct (`r = g = b` for Grayscale, an exact palette colour for Indexed) and the core stores it unchanged | (b): it is the rule ADR-0453 already states for payloads, and INV-ASE-408 says the colour is in the sprite's mode. It changes the payload type, hence a question |
| OQ-6695-5 | REQ-ASE-422, `layers.md` 3, `types.md` | The fields of the new entities that no text fixes. | listed by the recommendation | background layer name `Background`; layer flags: `visible` true, every other flag false except `background` on the background layer; the new layer and the background layer `opacity` 255 and blend `Normal` (REQ-ASE-422 fixes these for the background); background cel `position` (0, 0), `opacity` 255, `z_index` 0; every `user_data` empty; frame user data empty; grid the default of `grid-guides.md` 1.2; all other collections empty |
| OQ-6695-6 | AC-RAS-020.2, `type:PaletteName` | Which characters count as whitespace at the ends of a name? ASCII whitespace other than space is control and refused already, so the question concerns space and the non-ASCII whitespace. | (a) U+0020 only; (b) the Unicode `White_Space` property (Rust `char::is_whitespace`, the characters `str::trim` removes) | (b) |
| OQ-6695-7 | `contracts.md` 5, SCN-04 step 3 | Which effects does a command emit? Only SCN-04 step 3 says `eff:Store` for `cmd:sprite.create`; the section does not. | (a) the command emits `Store(Append ...)` for its history entry, as recorded; (b) the finalisation appends the entry for every successful command and commands list `Effects: none`; (c) the host does | (a) until the owner of PER says otherwise. The same marker is on `cmd:sprite.delete` |
| OQ-6695-8 | `contracts.md` numerics, ADR-0015, `mechanical-forms.md` 8 | The kernel image of `usize` and `isize`. | (a) `u64` and `i64`, with every specified `usize` below 2^32 by its limit; (b) `u32` and `i32` (the wasm32 width) | (a), decision D13 asks for one width and none of the specified values exceeds 2^32 |
| OQ-6695-9 | `architecture/seeds.md`, `mechanical-forms.md` 7 | How is a draw reduced to a range (`rand.range`)? `seeds.md` has `draw_u64` and `draw_unit_f64` only. | (a) `Lo + draw_u64(S, K) rem (Hi - Lo + 1)`; (b) rejection sampling of `draw_u64`; (c) the high half of the 128-bit product of the draw and the range size | (a): the tests need coverage, not an exact distribution, and (a) is a total function |
| OQ-6695-10 | `panel-registry.md` 2 | Which of the four status texts wins when several conditions hold? | (a) Quitting, Saving, Unsaved changes, Ready; (b) another order | (a): an action in progress outranks a state |
| OQ-6695-11 | `panel-registry.md` 2, `queries.md` `qry:app.status` | `Saving…` has no source: `AppStatus` has no field that records a save in progress. | (a) add a field to `AppStatus`; (b) derive `saving(State)` from `session.effects_in_flight` (a `Store` effect of purpose Save in flight), with no new field; (c) drop the text | (b), if `InFlightEffect` records the purpose; otherwise (a) |
| OQ-6695-12 | `palette-remap.md` layout, REQ-UI-824 | "used by 14 pixels in 3 cels": `qry:palette.usage` returns pixel counts only, so the cel count has no source; and an unnamed entry has no sentence. | (a) add a cel count per index to the usage query; (b) compute it from `qry:cel.list` in the panel; (c) drop "in N cels"; for unnamed entries (i) omit the quoted name as row 3 does, (ii) use a placeholder name | cel count (a), unnamed entries (i) |
| OQ-6695-13 | `view-models.md` 3.3, AC-UI-027.1 | The reason table has 11 rows for the 53 predicates of `menus-predicates.md` 2; 41 have no row and are converted "to words", which no rule defines (`project_open` is not "needs an open project" by any conversion). A mechanical translation needs the 41 texts, and the texts are copy that nothing in the specification states. | (a) the owner supplies the texts; (b) a draft of the 41 texts is written for approval; (c) the rule becomes "predicates without a row show no reason" | (b). Not edited, so no marker in the specification |

## 3. Resolutions applied (owner decision 2026-12-11)

| Question | Decision | Edit |
|---|---|---|
| OQ-6695-1 | order of the `Errors` line | markers removed from rows 2 to 4 of `cmd:sprite.create`; the table prose says the first failing row decides; the new `err:draw.color_mode_mismatch` row is placed after the pixel-ratio row, in the `Errors` line in that position (REQ-ASE-404) |
| OQ-6695-2 | sprite, frame, layer, cel | `sprite.md` prose and block `sprite.create`: `alloc.sequence` and `alloc.advance` defined, ids taken by position 0 to 3 (REQ-ASE-401, AC-ASE-401.1) |
| OQ-6695-3 | drop `err:sprite.pixel_budget_exceeded` from create | removed from the `Errors` field and the table (old row 5), the unused `sprite.authored_pixels` clause and `limit.authored_pixels_max` from the `Limits` field; the prose says why REQ-ASE-499 binds the other commands (REQ-ASE-499, AC-ASE-499.1). The code stays in `cmd:sprite.duplicate` |
| OQ-6695-4 | background holds a `PixelValue` of the sprite's mode | payload `background: Option<PixelValue>`; new row 5 `err:draw.color_mode_mismatch` (ADR-0453), added to `Errors`; cascade for coherence: `types.md` `Layer.background_colour: Option<PixelValue>` (INV-ASE-408), `layers.md` `Background { fill: PixelValue }` (type and the `cmd:layer.convert_background` payload line), `project-explorer.md` REQ-UI-318 payload text. Not edited, for the owner to see: the prose of `layers.md` and `cels.md` that says "fill"/"background colour" without a type, and `cmd:layer.convert_background` Errors, which does not list `err:draw.color_mode_mismatch` |
| OQ-6695-5 | the defaults of the ledger | block `sprite.create` (`sprite.layer_for`, `sprite.background_cel`, `sprite.created_sprite`) and the paragraph after it: new layer flags as `sprite_add_raster_layer`; background layer `Background`, visible, background flag only; opacity 255, `Normal`; cel (0, 0), 255, z-index 0; empty user data and collections; default grid (REQ-ASE-422, REQ-ASE-510) |
| OQ-6695-6 | Unicode `White_Space` | `palette.md` `type:PaletteName` prose and generator note (AC-RAS-020.2) |
| OQ-6695-7 | the command emits `eff:Store` | markers removed from `cmd:sprite.create` and `cmd:sprite.delete` (SCN-04 step 3) |
| OQ-6695-8 | `usize` is `u64` | `mechanical-forms.md` section 8 |
| OQ-6695-9 | modulo | `mechanical-forms.md` section 7 defines `rand.range` and `rand.pick` |
| OQ-6695-10 | Quitting, Saving, Unsaved changes, Ready | markers removed from the text table; prose says the row order is the precedence (REQ-UI-122) |
| OQ-6695-11 | Saving derived from `effects_in_flight` | block `ui.statusbar.saving` in `panel-registry.md`: `saving(State)` holds when an effect of kind `Store` is in flight. `InFlightEffect` records kind and not purpose, so an autosave append also shows `Saving…`; stated in the spec. For the owner: a purpose field on `InFlightEffect` would narrow it |
| OQ-6695-12 | cel count added to `qry:palette.usage`; unnamed entry omits the quoted name | new `type:PaletteUsage { pixels: [u64; 256], cels: [u32; 256] }`, `index_cels`, the `qry:palette.usage` result; consumers updated: `palette-criteria.md` AC-RAS-022.3, `palette-usage.md`, `palette-remap.md` data source and text table, `SCN-04-traditional-pixel-art-2.md` (AC text says `pixels`). `cels[i]` is the number of buffers holding at least one pixel of index `i`; that definition is mine and is for the owner to confirm (REQ-RAS-022, REQ-UI-824) |
| OQ-6695-13 | 41 reason texts drafted | `view-models.md` 3.3: 41 new rows `ui:reason.<predicate>`; the intro says every predicate except `always` has a row; `menus-predicates.md` section 3 says the reason is given by the table (AC-UI-027.1). The texts below are **drafted for owner approval** |

Drafted reason texts, drafted for owner approval (copy is not stated anywhere in the specification):

- `project_dirty`: no unsaved changes in the project
- `sprite_active`: needs an open sprite
- `layer_selected`: needs a selected layer
- `cel_selected`: needs a selected cel
- `frame_selected`: needs a selected frame
- `tag_selected`: needs a selected tag
- `closed_documents_available`: no recently closed document to reopen
- `tiled_off`: tiled mode is on
- `tiled_both`: needs tiled mode on both axes
- `tiled_x`: needs tiled mode on the x axis
- `tiled_y`: needs tiled mode on the y axis
- `render_binding_focused`: needs a focused render binding
- `transfer_source_available`: needs another open sprite with a selection
- `node_selected`: needs a selected node or an open scene
- `asset_selected`: needs a selected asset
- `bone_selected`: needs a selected bone
- `generator_selected`: needs a selected generator
- `scene_open`: needs an open scene
- `clip_selected`: needs a selected clip
- `simulation_idle`: needs a stopped or paused simulation
- `job_running`: no job is running
- `grid_visible`: the grid is hidden
- `rulers_visible`: the rulers are hidden
- `guides_visible`: the guides are hidden
- `onion_enabled`: onion skin is off
- `canvas_fullscreen`: the canvas is not full screen
- `window_fullscreen`: the window is not full screen
- `theme_system`: the theme is not the system theme
- `theme_light`: the theme is not light
- `theme_dark`: the theme is not dark
- `status_bar_shown`: the status bar is hidden
- `tool_strip_shown`: the tool strip is hidden
- `mcp_connected`: no MCP session is connected
- `level_trace`: the log level is not Trace
- `level_debug`: the log level is not Debug
- `level_info`: the log level is not Info
- `level_warn`: the log level is not Warn
- `level_error`: the log level is not Error
- `panel_open`: the panel is not open
- `tool_active`: the tool is not active
- `workspace_active`: the workspace is not active

## 4. Census and build

`python tools/eidovra-spec/census.py` counts holes of `closure-first-slice.json`: one for each required form that is missing and one for each open question marker.
Measured (first-slice closure), `python tools/eidovra-spec/census.py`: at `12aee48` 20 holes, all missing forms; at `5050481` 12 holes, all open owner questions; after the owner decision (this commit) 0 holes.
`python tools/eidovra-spec/build.py` on a fresh output directory: see the commit message and WG-6695 for the figures of the run after the decision. `python tools/specval.py --check` has one error before and after,
the existing `ADR-0520` missing `Consequences`, which also makes the fixture `r2/whole-tree-clean` fail (80 of 81 fixtures pass).
