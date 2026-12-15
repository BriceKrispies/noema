# Parity gaps: same ink in all tools, used and unused palette entries, other-layers opacity, layer stepping, scroll to centre and copy path

Owner: PXL (area PXL, parity gap files); the rows and the view are rendered by UI. Identifiers: REQ-PXL-1076 to REQ-PXL-1079 and TEST-PXL-1076 to TEST-PXL-1079. Decision: ADR-1252.
Found by the WG-6836 sweep of the command ids of the pixel editor's `data/gui.xml` against the spec.

Sources, read 2026-12-12 from https://github.com/pixel-editor/pixel-editor: `data/gui.xml`, `data/pref.xml`, `data/strings/en.ini`, `src/app/commands/cmd_set_same_ink.cpp`, `cmd_select_palette.cpp`, `toggle_other_layers_opacity.cpp`, `cmd_goto_layer.cpp`, `cmd_scroll_center.cpp`, `copy_path.cpp`. The official pages do not describe these commands; the behaviour is read from the source and written here in other words.

## 1. Same ink in all tools (REQ-PXL-1076)

the pixel editor's ink options popup has "Same in all Tools" (the command Set Same Ink). It is a shared preference `shared.share_ink` (default off, `pref.xml`). Rules:

- Turning it on copies the active tool's ink and opacity into the settings of every other tool; from then on the ink and the opacity are one shared value, so setting either on any tool sets it on every tool (`cmd:tool.set_settings` writes the ink and the opacity of all tools while the flag is on; the opacity is `ToolSettings.ink_opacity`, `tools/ink-modes.md` §2.6).
- Turning it off keeps each tool's current values; they then diverge independently.
- The flag is session state with the preferences (key `tools.share_ink`, a boolean, default off); it is not part of any document.

### REQ-PXL-1076 — Same ink in all tools

- **Statement:** While the flag is on every tool's ink and opacity are equal, enabling copies the active tool's values to all, and disabling leaves the values and separates them.
- **Priority:** must

#### AC-PXL-1076.1 — Shared ink

- **Criterion:** For 500 generated sequences of enable, disable, set ink and set opacity on random tools, the settings equal the reference after every step, and while the flag is on all tools agree. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_share_ink_sequence,
        holds(tools.after_sequence(S) == tools.reference_after_sequence(S))).
evidence := sampled(gen.ShareInkSequence, 500).
```

## 2. Select used and unused palette entries and tiles (REQ-PXL-1077)

The palette's context menu has "Select Used Colors", "Select Unused Colors", "Select Used Tiles" and "Select Unused Tiles" (the command Select Palette Colors with a modifier). They set the palette panel's selected entries; they change no document data. A pure query gives the set:

```noema palette.used
def palette.used_entries :: sprite -> scope -> array(int).
palette.used_entries(Sprite, Scope) :=
    array.filter(array.range(0, palette.size(Sprite)),
        I => array.any(palette.scope_cels(Sprite, Scope), C => palette.cel_uses_entry(Sprite, C, I))).

def palette.cel_uses_entry :: sprite -> cel -> int -> bool.
palette.cel_uses_entry(Sprite, Cel, I) :=
    case(cel.mode(Sprite, Cel), [ Indexed() => array.any(cel.indices(Cel), V => V == I),
                                  _ => array.any(cel.pixels_rgba(Sprite, Cel),
                                                 P => rgba.alpha(P) > 0 and P == palette.entry(Sprite, I)) ]).
```

- **Scope:** the selected cels (the layers and frames of the timeline range) when a range is selected, otherwise every cel of the sprite. For a tilemap cel, the pixels read are those of the tiles that the cel references, found by tile content (pixel editor looks each tile up in the tileset), not the tile index image.
- **Used colours:** an Indexed sprite: the indices that occur (the transparent index counts when it occurs). RGBA and Grayscale: the palette entries whose colour equals, exactly, the colour of some pixel with alpha above 0 (Grayscale pixels are compared as their gray colour). **Unused colours** is the complement over `0..size`.
- **Used tiles:** the tile indices of the active tileset referenced by a tilemap cel of the scope, over the tilemap layers that use that tileset; with no active tileset nothing happens. **Unused tiles** is the complement.
- The four rows of the palette panel's context menu call the query below and set the panel selection to its result:

| Row | Label | Calls | Enabled |
|---|---|---|---|
| `ui:menu.palette_panel.select_used_colours` | Used colors | `qry:palette.used_entries` kind `UsedColours` | `sprite_active` |
| `ui:menu.palette_panel.select_unused_colours` | Unused colors | `qry:palette.used_entries` kind `UnusedColours` | `sprite_active` |
| `ui:menu.palette_panel.select_used_tiles` | Used tiles | `qry:palette.used_entries` kind `UsedTiles` | a tileset is active |
| `ui:menu.palette_panel.select_unused_tiles` | Unused tiles | `qry:palette.used_entries` kind `UnusedTiles` | a tileset is active |

### qry:palette.used_entries — Palette entries or tiles used by the scope

- **Satisfies:** REQ-PXL-1077
- **Gating:** REQ-PXL-1077
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, sprite: Id<Sprite>, scope: Option<Vec<CelTarget>>, kind: UsedKind }` where `scope` `None` is every cel of the sprite and `UsedKind` is one of `UsedColours`, `UnusedColours`, `UsedTiles`, `UnusedTiles`.
- **Result:** the sorted indices, `Vec<u32>`.
- **Errors:** err:sprite.not_found
- **Surfaces:** UI palette context menu; MCP tool `palette_used_entries`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-1077` |
| 2 | `true` | `ok(palette.used_entries(sprite.get(State, Document, Sprite), Scope))` | `REQ-PXL-1077` |

### REQ-PXL-1077 — Select used and unused entries

- **Statement:** The four selections of the palette menu equal `qry:palette.used_entries` over the scope, change no document data, and have the exact-colour rule above.
- **Priority:** must

#### AC-PXL-1077.1 — Used entries

- **Criterion:** For 1,000 generated sprites of each colour mode (including tilemap layers and cel ranges), the four results equal the reference, used and unused are disjoint and together cover the palette, and the document hash is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_used_entries_case,
        holds(palette.used_entries(sprite(C), scope(C)) == palette.reference_used_entries(sprite(C), scope(C)))
        & holds(document.object_hash(document_after_query(C)) == document.object_hash(document_before_query(C)))).
evidence := sampled(gen.UsedEntriesCase, 1000).
```

## 3. Other layers' opacity (REQ-PXL-1078)

View has "Toggle Other Layers Opacity" and, under View > Preview, "Hide Other Layers". The editor and the preview window each have a value `nonactive_layers_opacity` (0 to 255, default 255, `pref.xml`; the preview's own default is 255). While it is below 255 every layer other than the active layer (and the active layer's own group chain stays at its own opacity) is drawn with its opacity multiplied by `value / 255`; with 0 the other layers are hidden in that view. Rules:

- The command with no parameter toggles the value between 0 and 255 (any value other than 0 becomes 0; the pixel editor's `option() == 0 ? 255 : 0`); with an `opacity` parameter it sets that value. The Preview form acts on the preview window's value; when the preview window is hidden, it shows the window with its value 0 (other layers hidden).
- The menu rows are checked while the corresponding value is 0.
- The value is a view setting, stored with the other view preferences (`view.other_layers_opacity` and `view.preview_other_layers_opacity`, integers 0..=255, default 255); it never changes the document, an export or a hash, and the rendering is display-only. Default chords: `Shift+F7` for the preview form; the editor form has none.

### REQ-PXL-1078 — Other layers' opacity

- **Statement:** The two toggles set the two view values by the rules above, the display scales other layers' opacity by `value / 255` with round-half-even on the 8-bit alpha, and nothing but the display changes.
- **Priority:** must

#### AC-PXL-1078.1 — Toggle and display

- **Criterion:** For 500 generated sequences of toggles and set-opacity calls, the two values equal the reference; for 1,000 random composites with values 0, 1 to 254 and 255 the drawn pixels equal the reference composite with each non-active layer's opacity multiplied by `value / 255`, and the document hash and every export are identical with the value at 0 and at 255. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_other_opacity_sequence,
        holds(view.other_opacity_after(S) == view.reference_other_opacity_after(S)))
    & all(C, pxl_other_opacity_composite,
        holds(view.drawn_composite(C) == view.reference_drawn_composite(C))
        & holds(document.object_hash(document_of(C)) == document.object_hash(document_after_display(C)))).
evidence := [sampled(gen.OtherOpacitySequence, 500), sampled(gen.OtherOpacityComposite, 1000)].
```

## 4. Go to next and previous layer, Scroll to centre and Copy Path (REQ-PXL-1079)

- **Go to Next Layer and Go to Previous Layer** (default chords `Up` and `Down` in the canvas context; with the timeline shown they follow the layer order of the timeline, so `Up` is the layer above): the active layer becomes the next layer in browse order, wrapping from the last to the first (Next) and from the first to the last (Previous); the browse order is the order of the layer list as displayed with each group's children after the group and collapsed groups' children skipped. The status bar shows for one second "Layer 'name' selected" (or "Group"), and the layer row flashes briefly. The command only changes the active layer (session state).
- **Scroll to Center of Canvas** (`Shift+Z`): sets the view's scroll so the centre of the sprite is the centre of the view, keeping the zoom (`cmd:viewport.pan` to the centred value; no other change).
- **Copy Path** (the document tab's context menu): copies the full path of the document's file to the clipboard as text; disabled for a document that was never saved. `Open in Folder` and `Open with OS` of the same menu are the shell's file operations (`frontend/application-shell/documents-and-fullscreen.md`).
- Rows: `ui:menu.layer.go_to_next` and `ui:menu.layer.go_to_previous` (Layer menu), `ui:menu.view.scroll_to_centre` (View menu) and `ui:tab.menu.copy_path` (tab context menu), all defined in the menu tables of `frontend/application-shell/menus-file-edit-view-image-layer-select.md`.

```noema layer.browse
def layer.go_target :: sprite -> id(layer) -> int -> id(layer).
layer.go_target(Sprite, Active, Offset) :=
    Order is layer.browse_order(Sprite),
    N is array.len(Order),
    array.get(Order, int.mod(array.index_of(Order, Active) + Offset, N)).
```

### REQ-PXL-1079 — Layer stepping, scroll to centre and copy path

- **Statement:** The two layer commands choose the layer of `layer.go_target` with wrap-around and change only the active layer; Scroll to Center centres the view on the sprite keeping the zoom; Copy Path puts the file path on the clipboard.
- **Priority:** must

#### AC-PXL-1079.1 — Layer target

- **Criterion:** For 1,000 generated layer trees (groups, collapsed groups, a single layer) and offsets +1 and -1, the chosen layer equals the reference, wraps at the ends, and the document hash is unchanged. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_layer_step_case,
        holds(layer.go_target(sprite(C), active(C), offset(C)) == layer.reference_go_target(sprite(C), active(C), offset(C)))).
evidence := sampled(gen.LayerStepCase, 1000).
```

#### AC-PXL-1079.2 — Scroll to centre and copy path

- **Criterion:** In the application, after panning away from the sprite at zoom 300 percent, `Shift+Z` puts the sprite centre at the view centre with zoom still 300; Copy Path on a saved document puts exactly its path on the clipboard and is disabled on an unsaved one. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("saved sprite, zoom 300, panned away"), fixture("unsaved sprite")].
do := [key("Shift+Z"), invoke("ui:tab.menu.copy_path")].
expect := [sprite_centre_equals_view_centre == true, zoom_after == 300, clipboard_equals_path == true, copy_path_disabled_when_unsaved == true].
```

### TEST-PXL-1076 — Verification of same ink

- **Verifies:** AC-PXL-1076.1
- **Method:** property test of the tool settings over generated sequences.

### TEST-PXL-1077 — Verification of used entries

- **Verifies:** AC-PXL-1077.1
- **Method:** property test against a reference that scans every pixel.

### TEST-PXL-1078 — Verification of other layers' opacity

- **Verifies:** AC-PXL-1078.1
- **Method:** property test of the toggle and a composite comparison.

### TEST-PXL-1079 — Verification of layer stepping and scroll

- **Verifies:** AC-PXL-1079.1, AC-PXL-1079.2
- **Method:** property test of the layer target; scripted interaction test.
