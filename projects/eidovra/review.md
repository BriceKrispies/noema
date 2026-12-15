# WG-7007: adversarial review of the Timeline panel

Scope: `ui:panel.timeline` in the pixel-edit workspace, as specified on master (149aa1e9) and as rendered by the
WG-6997 build. Line numbers are master's unless a line says `wg-6997:`. No spec file is changed by this review.

Evidence:

- The owner's crop: `scratchpad/play-1214/owner-timeline.jpg`.
- The full window: `scratchpad/wg-6997/shots3/startup-1920x1080.png` (1920 x 1080, timeline group 365, 816, 1250 x 240).
- The pixel editor reference: `scratchpad/wg7007-ase/pixel-editor-timeline-crop-2x.png` (2 layers x 3 frames) and
  `scratchpad/wg7007-ase/pixel-editor-empty-timeline-2x.png` (new sprite). The full windows are next to them.
- The annotated current-against-proposed sheet: `review-images/timeline-current-vs-proposed.png`.

![current and proposed](review-images/timeline-current-vs-proposed.png)

## 0. What the owner is looking at

The panel's body draws three rows: `Timeline: Sprite`, then an empty 16 px strip, then `Layers` with a `1` to its
right, then two blank squares and `Layer 1`. The `1` is not a layer count. It is the label of **frame 1**: the frame
number of the header row, drawn small and secondary over a 16 px column at x 144 (wg-6997) or 128 (master), with
no cell, fill or line around it. With no grid drawn, nothing ties it to a column, so it reads as "Layers: 1". The
two squares are the eye and lock buttons with an empty text face. The blue one is the eye in its "selected"
(visible) state. The crossing of Layer 1 and frame 1 holds no cel, because a new transparent sprite has none
(`editor/pixel-editor/structure/sprite.md:39-40`). The only mark there is a 1-point dot in `divider` on `panel`, which
the screenshot shows to be invisible. So the panel is a frame grid with every part of the grid missing.

## 1. Findings

`S` is a spec defect: the spec says it, or contradicts itself. `R` is a rendering defect: the build differs from
the spec. Almost everything is `S`. The view definitions of section 7 are the spec, and the build draws what
they say.

### 1.1 Structure

| # | Finding | Kind | Reference |
|---|---|---|---|
| F1 | **There is no visible grid.** The definition draws no column lines, no row lines, no header fill and no cell boxes. A cel is a `GlyphButton` whose glyph is a 1 x 1 transparent pixel (`Glyph(1, 1, array.tabulate(1, Q, 0))`), with no fill or border, so a cel that exists is just as invisible as one that does not. An empty crossing is a 1-point `divider` dot. Metrics says "1 px border" for a cel (line 43); the definition draws none. | S | `animation-timeline.md:43-44`, `:987-988`, `:1041-1045` |
| F2 | **The panel's controls are specified, then withheld.** Playback, loop, onion, Configure and Zoom (layout line 17, Controls table 67-87) and the footer (line 26) are "not drawn (ledger of WG-6736)". The only interactive parts left are the eye, the lock and the name cell. The States row "Sprite with one frame: the playback buttons are disabled with the reason 'One frame'" (line 134) describes buttons that do not exist. `pixel-edit.md:368` lists `OnionControls` and `PlaybackControls` as children of the timeline. | S | `animation-timeline.md:17, 26, 67-87, 134, 983, 989`; `pixel-edit.md:368` |
| F3 | **No layer or frame creation in the panel.** New frame (Alt+N) and New layer (Shift+N) are in the Controls table (73-74) but only as keys. Nothing visible says how to get a second frame, so the panel's whole point (frames) is undiscoverable at start-up. | S | `animation-timeline.md:73-74, 156` |
| F4 | **The tag band is reserved when there are no tags.** The 16 px band at y 24 to 40 is always there. With no tags it is a blank strip between the title and the header, the gap the owner sees. pixel editor shows no tag band until a tag exists. | S | `animation-timeline.md:35, 978, 984` |
| F5 | **A title row repeats the tab.** `Timeline: <sprite name>` (line 983, def 1073) is a body row under a tab that already says "Timeline". The sprite name is already in the document tab, the window title and the layers panel's `Sprite: Sprite` selector. The same pattern appears in other panels (Properties under a Properties tab), but here it costs one of the panel's nine row slots. | S | `animation-timeline.md:983, 1073` |
| F6 | **No playback head at start-up.** It is drawn only when `view.active_frame` is not `None` (line 989). The start-up shot has none, so nothing marks the current frame either. pixel editor highlights the current frame's header cell and column. | S, possibly R | `animation-timeline.md:989`; check `view.active_frame` at start-up |
| F7 | **A new sprite has no cel, unlike pixel editor.** the pixel editor's new transparent sprite shows a cel at (Layer 1, frame 1): a filled dot in the reference shot. Eidovra's `cmd:sprite.create` makes none (`sprite.md:39-40`), and part C records no deliberate difference (`parity/part-c.md:23` says "specified"). This is the root of "even the empty state looks strange": the one crossing is empty. Either match pixel editor (an empty transparent cel; ADR-1089's note that layer insertion "creates no cel" is unaffected) or record the difference and draw the empty crossing visibly (F1). | S (parity) | `structure/sprite.md:39-40`; `parity/part-c.md:23` |

### 1.2 Hierarchy and labelling

| # | Finding | Kind | Reference |
|---|---|---|---|
| F8 | **The eye and lock have no icon.** The timeline's eye and lock are `Button(..., Text("", ...), ...)`, so they are blank squares. The layers panel draws the same two controls with `view.face_icon(view.pic("ui:glyph.eye", ...))`. Both panels have them disabled (WG-6872), and only the selection fill tells "visible" (blue) from "unlocked" (grey). | S | `animation-timeline.md:1054-1059`; `layer-hierarchy.md:987` |
| F9 | **The `Layers` label names the wrong thing.** It labels the name column and sits on the frame-number row (def 1074), so it is the header of the row whose only other content is the frame numbers. Read left to right, that row says "Layers 1". There is no "Frame" header, no header fill and no divider under the header. | S | `animation-timeline.md:984, 1074-1078` |
| F10 | **Frame numbers are unreadable as numbers at the default zoom.** At `column_w` 16 the label step is `ceil(24/16) = 2` (REQ-UI-401, def 1013-1014), so frames 2, 4, 6 have no number. A two-frame sprite shows "1" and a blank. pixel editor numbers every frame in a boxed header cell. | S | `animation-timeline.md:50, 227-238, 1013-1014` |
| F11 | **The layer mode indicator is specified but not drawn.** Section 8 (REQ-UI-2427) puts an icon button at the right end of each image row. Section 7 does not draw it, and its three icons are "requested as inventory rows", that is, not in `icons.md`. pixel editor shows the continuous/linked mark in its own column on every row and in the header. | S | `animation-timeline.md:46, 1105`; `design-system/icons.md` |
| F12 | **The tab icon is the picture glyph.** The tab uses `ui:glyph.image`, "a picture frame with a hill and a sun", the same icon as the sprite selector. A timeline wants a film-strip or frames glyph. | S | `design-system/icons.md:491` |
| F13 | **Icons are missing from the inventory.** There is no glyph for first, previous, next or last frame, loop, unlocked, or the three layer modes. `ui:icon.cmd.play/pause/stop`, `ui:icon.cmd.view_onion`, `ui:icon.frame.add/delete/duplicate/link`, `ui:icon.layer.add/delete/duplicate/visible/hidden/locked` and `ui:icon.settings` exist. | S | `design-system/icons.md` |

### 1.3 Geometry: the spec disagrees with itself

| # | Finding | Kind | Reference |
|---|---|---|---|
| F14 | **Row and header heights.** The layout diagram has 20 px rows and header (lines 18-23). Metrics has 24 (36, 42). REQ-UI-400's statement has "header 20 px, layer rows 20 px" (177). The tokens give `timeline_row_h` as 20 Compact / 24 Standard (tokens 341), while the panel hard-codes 24 and ignores density. | S | `animation-timeline.md:18-23, 36, 42, 177`; `tokens.md:341` |
| F15 | **The cel's y position.** AC-UI-400.1 puts the first cel at y 62. Metrics gives row top + 2 = 66 (`GRID_TOP_Y` 64). The definition uses row top + 4 = 68. That is three values for one rectangle, and a golden test that cannot pass against the other two. | S | `animation-timeline.md:37, 43, 181, 190, 988, 1041` |
| F16 | **The name column and the eye and lock.** Metrics: name column 128, eye and lock 20 px each in the left 40 (38, 40). AC-UI-2427.4 computes the name width from `128 − 40 − 20`. The definition uses 24-point buttons (48 points). wg-6997 makes the column 144 (`view.timeline_head_w`) and leaves the metrics, the hit-test criteria (AC-UI-400.2, 2429.1/2) and AC-UI-2427.4 at 128. | S | `animation-timeline.md:38, 40, 194, 496-504`; `wg-6997: :980, :1008-1012` |
| F17 | **Cell width and hit rule.** Tokens §5.2 class E2 says a timeline cell is "12 pt wide". The panel's default column is 16, with steps from 8. A 16 x 16 cel at 14 px wide is too small to read as a cell or to hit comfortably at the default zoom. the pixel editor's default cells are square at row height. | S | `tokens.md:391`; `animation-timeline.md:41, 43` |
| F18 | **Panel height.** Tokens §6 says "bottom panel default height 200, timeline and log default". The pixel-edit preset gives the timeline 240. | S | `tokens.md:416`; `pixel-edit.md:11, 25` |
| F19 | **The mockup is a different panel.** `mockups/pixel-edit.svg:278-317` draws transport buttons, an "Auto-advance" toggle, a "Frame" row label, name-only layer rows (no eye or lock) and 44 x 20 boxed cells. None of that matches the panel spec (16 px columns, eye and lock, `Layers` label, no transport drawn). The mockup is closer to a usable timeline than the spec. | S | `mockups/pixel-edit.svg:278-317` |

### 1.4 Keyboard contradictions found on the way

| # | Finding | Kind | Reference |
|---|---|---|---|
| F20 | **Tab means three things.** Line 161 says "Tab is focus movement (`common.md` §7)" and moves the show or hide toggle to Ctrl+Alt+T. Line 174 and AC-UI-2425.4 (424-433) say Tab in the timeline toggles the panel. `timeline/index.md` §3 gives Tab as Show or hide the timeline (pixel editor). | S | `animation-timeline.md:153, 161, 174, 424-433`; `editor/pixel-editor/timeline/index.md` §3 |

### 1.5 Empty state and use of space

| # | Finding | Kind | Reference |
|---|---|---|---|
| F21 | **The only empty state specified is "no sprite".** States has no row for the actual start-up case: a sprite with one layer, one frame and no cel. Nothing in the panel says what the panel is for or how to add a frame. | S | `animation-timeline.md:129-136`, REQ-UI-2683 |
| F22 | **The space is wasted.** The body is 1250 x 216. The drawn content (title, band, header, one row) fills about 160 x 88 at the top-left. The remaining 216 - 88 = 128 points of height and about 1090 points of width hold nothing: no grid edge, no affordance, no hint. | S | `pixel-edit.md:25`; section 7 |
| F23 | **The same row appears twice on screen.** The left dock spends 320 x 600 on one layer row with a "1 layers" footer, and the timeline repeats that row with fewer controls. Section 2 covers this. | S | `pixel-edit.md:11`; `layer-hierarchy.md:9-10` |

## 2. Layers in two places

**What each panel is for, per the spec.**

- `ui:panel.layer_hierarchy` (`layer-hierarchy.md:1-10`) is the layer tree of the active sprite. It edits
  visibility, lock, opacity, blend and the reference flag. It has New, Group, Duplicate and Delete buttons
  (38-53), the `bg` and `ref` marks, a thumbnail and a count footer.
- `ui:panel.timeline` (`animation-timeline.md:9-12`) has "layers as rows (the same tree as
  `ui:panel.layer_hierarchy`, flattened in display order)". Each row has the eye, the lock, the name, which selects
  the layer exactly as the layers panel's row does (line 109, AC-UI-329.6), and the layer mode indicator. A
  layer row's context menu is "the layer panel's menu" (142).
- `ui:panel.properties` has a third copy: a Layer sheet with name, visibility, lock, opacity, blend, reference
  and group child (`properties-inspector.md:44`).
- `ui:panel.frames_cels` (`frame-cel-management.md:1-5`) is the table form of frames and cels "for keyboard and
  screen-reader use".

**Is "layer" a different meaning in the timeline?** No. Both panels read `qry:layer.tree`, both select
`SelectionTarget::Layer`, and AC-UI-325.2 requires "the same layers in the same order". The timeline's rows are
exactly the layers panel's rows. A different meaning of layer does exist elsewhere: `ui:panel.animation_layers`
(the ANI blend stack of an animation binding, `animation-layers.md`) and `ui:panel.depth_layers` (ENV parallax
bands). Neither is in the pixel-edit workspace. The timeline's bare `Layers` label invites that confusion.

**Is the split coherent?** No.

1. Visibility and lock live in three places: the layers panel, the timeline and Properties. Opacity and blend
   live in two: the layers panel and Properties.
2. The two lists must stay identical (AC-UI-325.2). They live in different docks with different row heights
   (layers row 32 in the build, timeline row 24) and different scroll positions, so a row on the left never
   lines up with its cels at the bottom. That makes the left list useless for reading the cel grid, which is
   the only reason to have layer rows next to frames.
3. The split costs the most valuable dock (320 x 600, top-left) to show what the timeline already shows.
4. The spec never states a division of roles. Everything the timeline row does, the layers panel row also
   does.

**How pixel editor does it** (reference shot `pixel-editor-timeline-crop-2x.png`). The timeline is the layer list.
There is no layers panel; the left column is the palette and colour. Each row has eye, lock, a continuous/linked
mark and the name, and the cels sit on the same row. The header row carries the same three column icons
(toggle for all layers) plus timeline settings and onion skin, then one boxed cell per frame number. Transport
buttons sit above the grid. Cels are filled dots, empty crossings are faint rings, and the grid has lines on
every cell edge and ends after the last frame. The current frame's header cell and column are highlighted, and
so is the active layer's row. Opacity and blend live in Layer Properties (double-click a layer, Shift+P), not in
the row. A new sprite already shows one cel at (Layer 1, frame 1).

## 3. Options for the owner: where layers live

### Option A: the timeline is the layer list; no separate layers panel in pixel-edit

- **What changes.** `ui:panel.layer_hierarchy` leaves `preset(pixel_edit)`. Its row controls fold into the
  timeline row (eye, lock, mode, name, group disclosure and indent). New, Group, Duplicate and Delete join the
  timeline toolbar. Opacity, blend and reference are edited in the Properties Layer sheet, which already has
  them (`properties-inspector.md:44`), and in a Layer Properties dialog (Shift+P, pixel editor). Tilesets moves to
  the palettes group.
- **Gains.** pixel editor parity, so an pixel editor user finds layers where they expect. One list, so there is
  nothing to keep in sync and AC-UI-325.2 goes away. Each layer row sits on the same line as its cels. The left
  dock returns to palette and brushes at full height.
- **Costs.** Hiding the timeline (Tab / Ctrl+Alt+T) hides layer editing, exactly as in pixel editor; the preset
  must keep the timeline open by default. At 1024 x 640 the timeline is 120 high, so it shows about two layer
  rows with a scroll (pixel editor has the same limit). Opacity and blend are no longer one click from the row.
- **Hard to reverse.** It removes a panel from the default workspace and re-homes its routes: `34000 + R`
  layer clicks, the `20000` to `20003` buttons, and the e2e scenarios `layer-row-select.yaml` and
  `layer-row-toggle.yaml`. It also rewrites REQ-UI-325 to 329, 2430, 2432 and 2684 for the timeline.
- **Unaffected.** The registry row stays for workspaces with no timeline: material-lighting opens
  `ui:panel.layer_hierarchy` on demand (`material-lighting.md:15`).

### Option B: both, with a stated division of roles

- **Roles.** The layers panel is *structure*: the tree, thumbnails, opacity, blend, reference, `bg` and `ref`
  marks, and grouping. The timeline is *time*: a compact name-only row header (as the mockup already draws)
  plus the cel grid, with no eye or lock. Selection stays shared.
- **Gains.** It keeps the current preset and requirements and the large-thumbnail layer view. It is the
  smaller spec change.
- **Costs.** There are still two lists of the same layers, and the left one still does not line up with the
  cels. The owner's confusion ("is it a different layer?") stays, because the same names appear twice. The top-left
  dock still holds one row at start-up. It departs from pixel editor, where eye and lock sit beside the cels. Every
  structural action has two entry points to keep consistent.

### Option C: the separate panel only

- **What changes.** The timeline drops its layer rows and becomes a frame strip: frame header, durations, tags,
  playhead and the active layer's cels only.
- **Costs.** There is no frames x layers grid, so cel drag between layers, linked-cel reading across layers and
  "which layers have a cel at frame 7" are all lost. That breaks parity rows REQ-ASE-550 to 552 (timeline
  selection and drag) in spirit. It fails this task's own acceptance criterion: "a recognizable frames x layers
  grid".
- **Not recommended.**

### Recommendation: Option A

Make the timeline the layer list in the pixel-edit workspace, as pixel editor does. Remove the layers panel from
`preset(pixel_edit)` but keep its registry row for workspaces with no timeline. Edit opacity, blend and the
reference flag in the Properties Layer sheet and a Shift+P Layer Properties dialog.

This changes the default workspace and moves many routes and criteria, so it is the owner's call before
implementation (see the acceptance criteria). The redesign below is written for A. Sections 4.1 to 4.3 apply
unchanged under B, except that the eye, lock and mode columns leave the rows.

## 4. Redesign for Option A

The geometry is in points at the Standard density. The group is 1250 x 240 at 1920 x 1080. The body is 1250 x 216
under the 24-point tab strip. The sheet above draws it.

### 4.1 What the panel shows at start-up (new 64 x 64 sprite, 1 layer, 1 frame)

1. **Tab.** A film-strip glyph (new inventory row) and "Timeline". The body has no title row (F5).
2. **Toolbar band** at body y 0 to 32. From the left:
   - transport: First, Previous, Play/Stop, Next and Last frame;
   - structure: New frame (Alt+N), New layer (Shift+N), New group, Duplicate and Delete;
   - onion: the Onion skin toggle (F3) and the `Loop: off` drop-down.

   Right-aligned, in order: the readout `Frame 1 of 1 · 100 ms`, the Zoom drop-down (`24 px`), and Configure
   (`ui:icon.settings`). Every button is an icon button with a tooltip and an accessible name that gives the
   action and its key ("New frame (Alt+N)"). Transport is disabled with the reason "One frame" while the sprite
   has one frame. That makes the States row at line 134 true.
3. **Tag band.** Drawn only when the sprite has tags (16 high, or 20 so that it is a row-slot fraction). With no tags it takes 0.
4. **Header row**, 24 high, filled `raised`, from the row inset to the grid's right end:
   - the eye, lock and mode column icons in `text_secondary`, above the row toggles (a click toggles that column
     for all layers, as in pixel editor);
   - `Layer` over the names (not `Layers`);
   - then one 24 x 24 cell per frame, every frame numbered. The current frame's cell is filled `selection_bg`
     with its number in `text_primary`.
5. **Layer rows**, `timeline_row_h` high (24 Standard, 20 Compact; F14). Each row has eye, lock and layer mode
   as icon buttons (`ui:icon.layer.visible/hidden`, `ui:icon.layer.locked` and a new unlocked glyph, and the three
   mode glyphs of section 8), then the group disclosure and the name, indented `indent` per level. The active
   layer's row is filled `selection_bg` in the name column and a quieter tint across the grid.
6. **Cel grid.** 24 x 24 cells, square at the default zoom:
   - 1-point `divider` lines on every cell edge, the grid's left edge on the name column's right edge, and
     nothing past the last frame or below the last row;
   - a cel is a filled dot (8 points, `text_primary`); an empty crossing is a ring (6 points, `text_disabled`),
     so it is visible in both themes; a linked cel keeps the 2-point `accent` stripe;
   - the active cel (active layer x current frame) is outlined in `accent`;
   - the current frame's column is tinted;
   - the playback head is 2 points of `accent` at the left edge of the current frame's column, over header and
     rows. It is always drawn when a sprite is active, because the current frame always exists (F6).
7. **Empty state, a sprite that has one frame.** One `Hint` line in `text_secondary`, one row slot below the grid
   on the body content line: "One frame. Alt+N adds a frame, Shift+N adds a layer. Each dot is a cel; a ring is
   an empty crossing." It disappears when a second frame exists. With pixel editor parity (F7), the first crossing
   shows a dot. Without it, it shows a ring, and the hint explains the ring.
8. **No sprite.** The States row's text centred in the body; the toolbar is drawn, all disabled (REQ-UI-2683
   keeps its text; the header text changes because there is no title row).
9. **No footer row.** The frame readout moves into the toolbar. The selection counts ("2 cels selected") join
   the readout when the selection is not empty. At 1024 x 640 the body is 96 high. Toolbar 32 + header 24 + one
   row 24 = 80 fits; a footer would not (32 + 24 + 24 + 24 = 104).

### 4.2 Spacing, by `design-system/tokens.md` §4.1 (wg-6997, lines 329 to 380)

| Rule (§4.1) | Where it applies | Value |
|---|---|---|
| Toolbar height = `ds.control_slot_h + 2 ds.bar_pad_y` | the toolbar band; controls 4 from its top and bottom | 32 |
| Body content line `ds.content_inset` | first toolbar control, row icons, header icons, hint, at x 8; the last right-aligned control ends at body width − 8 | 8 |
| Controls in a row `xs` | between transport buttons, structure buttons, eye/lock/mode in each row and in the header | 4 |
| Groups in a band `ds.group_gap` | transport, structure, onion, and the right group, with `view.bar_rule` at the centre of each gap | 16 |
| Label to its control `ds.label_gap` | `Loop:` and `Zoom` labels, if shown outside their drop-down | 4 |
| List row `ds.row_inset` | the active-row fill and header fill run from x 2 to width − 2; row content stays on the content line | 2 |
| Body content from the top | the toolbar starts at body y 0; its controls stand 4 down by the band rule | 4 |
| Fill, at least `xs` | the space right of the last frame column and below the hint; it grows with the panel | ≥ 4 |

The column positions follow from that. Eye at x 8, lock at 36, mode at 64, name at 92, so `NAME_COL_W` =
8 + 3 x (24 + 4) + 112 = **208** (resizable 160 to 320; the name area takes the change). Frame column `f` spans
`208 + 24 f` to `208 + 24 (f + 1)`. A cel dot stands 8 points into its cell on both axes. The hit-test formulas
of lines 52 to 54 keep their form with `NAME_COL_W` 208 and the default `column_w` 24. One constant
(`view.timeline_head_w`) must replace the literal 128 in the metrics, AC-UI-400.1 and .2, AC-UI-2427.4 and
AC-UI-2429.1 and .2 (F16). The default zoom step becomes 24 (index 3), so every frame is numbered (F10). Steps 8
to 16 remain for long sprites.

### 4.3 Spec changes this implies (for the implementing task, not made here)

1. `animation-timeline.md`:
   - reconcile the layout diagram, Metrics, REQ-UI-400 and AC-UI-400.1 to one set (24/20 by density, the cel
     rectangle, `NAME_COL_W` as a named constant);
   - remove the WG-6736 ledger omissions: draw the toolbar, playback head, onion band and layer mode indicator;
   - draw the grid lines, cel dot and empty ring;
   - drop the title row; make the tag band conditional; add the one-frame empty state;
   - settle Tab (F20).
2. `structure/sprite.md` and `parity/part-c.md`: decide F7.
3. `design-system/icons.md`: film-strip, first, previous, next and last frame, loop, unlocked, and the three
   layer-mode glyphs.
4. `tokens.md`: E2 cell width (F17) and bottom panel default (F18) made to agree with the timeline.
5. `mockups/pixel-edit.svg`: redraw the timeline to the chosen design (F19).
6. Option A only: `workspaces-presets.md` `preset(pixel_edit)`, `pixel-edit.md` sections 2 and 6, the
   `layer-hierarchy.md` requirements, `architecture/runtime.md` route rows `34000 + R` and `20000` to `20003`, and
   the e2e scenarios that click layer rows.

## 5. Owner question

> The timeline and the Layer hierarchy panel show the same layers. It is not a different meaning of "layer".
> Where should layers live in the pixel editor?
>
> - **A. Only in the timeline, as in pixel editor (recommended).** Each layer's eye, lock and name sit on the same row
>   as its cels. Opacity and blend move to the Properties panel and a Layer Properties dialog. The left dock goes
>   back to palette and brushes. Hiding the timeline hides layer editing, as in pixel editor.
> - **B. Both, with split roles.** The left panel keeps structure, opacity and blend; the timeline shows names and
>   cels only. Same layers listed twice, and the left list never lines up with the cels.
> - **C. Only the separate panel.** The timeline becomes a frame strip with no layer rows. This loses the frames x
>   layers grid; not recommended.
>
> Second, smaller question: a new transparent sprite in pixel editor starts with one empty cel on Layer 1, frame 1.
> Eidovra's starts with none. Match pixel editor?
