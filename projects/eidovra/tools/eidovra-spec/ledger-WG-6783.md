# Ledger WG-6783: the pressed look of a held button

The owner asked (2026-12-12) that a held button look physically pushed in, within the rule of `chrome.md` section 2 (elevation by surface tone and 1 pt borders, never a shadow). The look is a reversible spec choice; the owner reviews the before/after images.

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | Parts of the look | fill `pressed`, a 1 pt inset edge (top and left `pressed_edge_dark`, bottom and right `pressed_edge_light`), content moved 1 point right and 1 point down; no shadow | owner request; `chrome.md` section 2 (no shadow); `color.md` section 3 (`pressed` fill) |
| 2 | New tokens | `pressed_edge_dark` dark `#16181C` (the `sunken` tone), light `#7A808B` (the light `control_border` tone); `pressed_edge_light` dark `#4B525D` (one step above `pressed` `#343A43`), light `#FFFFFF` (the light `raised` tone) | reuse of existing tones where one fits; the dark-theme light edge is a new value, the lightest tone that still reads as a lit edge on `pressed` without matching `control_border` |
| 3 | Corners | the dark edge takes the top-right and bottom-left corners | the classic inset bevel: the top-left half is the shadow side of the recess |
| 4 | Precedence | disabled, then held, then selected or checked, then hovered, then rest; the focus ring over all | `color.md` section 3; a disabled button cannot be pressed; held wins over selected so that a press of the active tool is still seen |
| 5 | Held while the pointer leaves | the look stays until release; only a release on the button activates it | egui's pointer capture of a pressed widget; `components/` press rules |
| 6 | Other scales | edge and offset `round_half_even(s)` physical pixels, at least 1 | the 1 pt rule of `chrome.md` section 2 at any scale |
| 7 | Who draws it | the host, from a `pressed` record of the style (design note `docs/design/std-ui-icon-pressed.md` of Noema, option B1, owner decision pending); until then AC-DS-028.1 fails | "held" is pointer state inside one frame that no `std.app` event reports |
