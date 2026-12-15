# Ledger WG-6836: closing every pixel editor coverage gap

Branches merged into this ledger: slots a1, a2, a3 (tools, options, brushes, symmetry, tiled mode), b1, b2 (images, filters, paste, files, timeline, input), c (panels), d1 (formats, CLI), d2 (scripting and extensions), e (sweep of exclusions the first audit missed). Each slot's own ledger follows, unedited, under its heading: it holds the owner questions (with options and a recommendation), the reversible decisions taken, and the items that wait.

## Owner decisions (hard to reverse; all 27 decided by the owner on 2026-12-12: "owner: as recommended")

The owner decided every question below as recommended. The spec states each decided choice as a rule; the per-slot sections that follow keep the options and reasoning as the record of the decision.

| Id | Subject | Class | Decision (2026-12-12, owner: as recommended) |
|---|---|---|---|
| WG-6836-d2-1 | Scripting engine (Lua 5.4 binding, Rust Lua-compatible engine, Lua 5.4 in WASM, WASM without Lua, SDK only) | security, interface | Lua 5.4 compiled to WASM (decided) |
| WG-6836-d2-2 | Script permission model | security | grants for extensions, prompt for loose scripts, all denied when headless (decided) |
| WG-6836-d2-3 | What scripts may touch (files, network, processes, documents, registry, limits) | security | closed list in the ledger of slot d2 (decided) |
| WG-6836-d2-4 | Extension package format and stored form | saved format | ZIP as import plus a native stored form, local install only, SHA-256 recorded (decided) |
| WG-6836-d2-5 | Public scripting API names and apiVersion | interface | pixel editor names in version 1 (decided) |
| WG-6836-d2-6 | Exposure of script.* and extension.install to agents and the SDK | interface, security | CLI and SDK may; agents only by grant (decided) |
| WG-6836-d2-7 | Font files in theme packages | security | no (decided) |
| WG-6836-a1-1 | Font source for the Text tool | security, platform | bundled plus project-embedded fonts; user fonts imported explicitly (decided) |
| WG-6836-a1-2 | Text engine | dependency | vendored pure-Rust fixed-point rasteriser (decided) |
| WG-6836-a1-3 | Keeping text source for re-editing and its saved form | saved format | pixels only, nothing stored (decided) |
| WG-6836-a2-1 | Rebinding the selection action modifiers | persisted state | persisted map in the keymap preferences once an extension point is approved (decided) |
| WG-6836-a3-1 | Default of `tiled` for API callers that omit it | interface | Off (decided) |
| WG-6836-a3-2 | Where brush slots persist | persisted state | user preferences (decided) |
| WG-6836-a3-3 | Keymap form of the Space-letter brush gesture | persisted state | fixed gesture now, rebindable form if wanted (decided) |
| WG-6836-a3-4 | Whether the View > Show toggles persist | persisted state | preference keys view.show_* (decided) |
| WG-6836-b1-1 | Reference image above the 3 MiB payload limit | interface | keep the limit (decided) |
| WG-6836-b1-2 | Where user convolution matrices persist | persisted state | per-user library (decided) |
| WG-6836-b2-1 | Lua input in Run Command | follows d2-1 | follow d2-1 (decided) |
| WG-6836-b2-2 | Repeat Last Export destination retention | security | retain the destination token where the host allows, dialog as fallback (decided) |
| WG-6836-b2-3 | Stored tag groups | persisted state | derived groups (as specified) (decided) |
| WG-6836-b2-4 | Staging of files dropped on the timeline | security | treat a drop as a user pick and stage the bytes (decided) |
| WG-6836-b2-5 | Stored spelling of the mouse X1/X2 chords | persisted state | MouseBack and MouseForward (decided) |
| WG-6836-c-1 | Colour picking outside the app window | security, platform | native hosts only, behind a preference that defaults to off (decided) |
| WG-6836-c-2 | Palette preset files from a user folder | security | project palette library only for now (decided) |
| WG-6836-d1-1 | Lossy WebP encoder | dependency | pure deterministic encoder written in Noema (decided) |
| WG-6836-e-1 | Where ICC profile bytes are stored | saved format | reserved sprite key written to the ICC chunk and PNG iCCP (decided) |
| WG-6836-e-2 | Colour-management library for LUT, Lab and CMYK profiles | dependency | in-tree matrix/TRC evaluator only (decided) |
| WG-6836-e-3 | Byte layout of selection files | saved format | the pixel editor's .msk exactly (decided) |

## Second round: eight questions raised after the decisions, all decided by the owner 2026-12-12 ("owner: as recommended")

Raised while closing the rows the independent check found uncovered, and while writing out the decided questions. The owner decided all eight as recommended on 2026-12-12 and the spec states each as a rule. Decided: g-1 `ink_opacity` is a `u8` 0..=255; g-2 one global stabilizer pair; g-3 the sprite grid `snap` defaults to false (`structure/grid-guides.md` §1.2); f33-1 a `wheel` list in the keymap record plus `action` on `DragValueSetup` (`parity-gaps/wheel-actions.md` §7); f33-2 a session-only `bg_tile`; e-4 `PropertyValue::Blob`, length-prefixed in the canonical encoding (ADR-1272); d2-8 wasmi pinned =2.0.6 (ADR-1237); d2-9 the `.eidx` file, `scripts.grants`, `--script-grant` and `--grant`, and the `eidovra.host_call` and `eidovra.tick` imports kept (ADR-1239). The `Effect` enum gained `SampleWindowPixel` and `SampleDesktopPixel` (ADR-1273), which closes the request to ARCH.

| Id | Subject | Class | Recommendation (decided as recommended) |
|---|---|---|---|
| WG-6836-g-1 | Shape of the public `ToolSettings.ink_opacity` field (C15, ADR-1263): `u8` 0..=255, `u8` percent 0..=100, or `f64`; and whether Eraser, Blur and Jumble also take opacity | interface | `u8` 0..=255, shown as percent; Eraser, Blur and Jumble excluded (the pixel editor docs are silent) |
| WG-6836-g-2 | Stabilizer scope (C19, ADR-1260): one global pair of preferences `editor.stabilizer` and `editor.stabilizer_factor`, or one pair per tool as a map-valued preference | persisted state | one global pair |
| WG-6836-g-3 | Default of the sprite grid `snap` (C34, ADR-1261): `structure/grid-guides.md` section 1.2 defaults it to true, pixel editor to off, and brush snapping now follows it | persisted state, interface | false (a one-line change of the default) |
| WG-6836-f33-1 | Storage of wheel and Drag Value rebinding (F33, ADR-1271): `wheel` list in `Keymap` plus an `action` on `DragValueSetup`, a `Wheel` pseudo-key in the chord grammar, or no rebinding | persisted state, interface | a `wheel: Vec<WheelBinding>` list in `Keymap` |
| WG-6836-f33-2 | Background tile target of the wheel action `BgTile` (F33): the session keeps one tile selection | core state shape | a session-only `bg_tile` beside the tile picker selection; the action does nothing until decided |
| WG-6836-e-4 | `PropertyValue::Blob(Vec<u8>)` (a fifth variant, 1 to 4,194,304 bytes, allowed only under `eidovra.colour_profile.icc`) added to `structure/types.md` so decision e-1 can store ICC bytes; changes the canonical postcard encoding | core state shape, saved format | keep the variant; the alternative, base64 `Text`, is 33 percent larger and over the 4096-byte `Text` limit |
| WG-6836-d2-8 | WebAssembly runtime crate: `wasmi =2.0.6` pinned in `platforms/technology-baseline.md` with a boundary crate `eidovra-script-host`, versus wasmtime or the browser API only | dependency | wasmi |
| WG-6836-d2-9 | Details written out under decision d2-4 and d2-2: stored extension file `extensions/<publisher>/<name>.eidx` (magic `EIDX`, version byte 1, postcard `StoredExtension`, 32-byte BLAKE3 trailer), the `scripts.grants` preference, the CLI flags `--script-grant` and `--grant`, the module imports `eidovra.host_call` and `eidovra.tick` | saved format, interface | as written in `parity-gaps/extensions.md` and `scripting.md` |

Details chosen while writing out decided questions, reversible and listed for the owner's review: `FontRef::Embedded(ContentHash)`, the project library field `Libraries.fonts` and its limits (4 MiB a file, 16 fonts), the commands `cmd:text.font_import`, `cmd:text.font_remove`, `qry:text.fonts`; the `modifiers` field of the keymap record and `cmd:prefs.modifier_bind`; the preference `brush.slots`; the six `view.show_*` preference keys; the preference `color.pick_desktop` (spelled with `color`, as the neighbouring group), `CAP-PLAT-DESKTOP-PICK` and `Effect::SampleDesktopPixel` (added to the `Effect` enum by ADR-1273); `filters.user_convolution_matrices` with `cmd:prefs.convolution_matrix_save`, `cmd:prefs.convolution_matrix_delete`, `qry:prefs.convolution_matrices`; `FileDropEvent`; the `.msk` and lossy VP8 parameters; the text-engine constants (bold S/48 pixel, italic 3/16 shear). AC-ASE-835.1 is pinned by BLAKE3 hashes of goldens that are generated once by `eidovra-text-golden --write` and reviewed (the golden bytes cannot be produced without running the engine).

## Reversible decisions added by the coordinator

- `ColorSlot` (slot a2) and `ColourSlot` (slot c) were the same enum: one type, `ColourSlot`, defined in `parity-gaps/colour-ui.md`.
- `cmd:frame.play` gains the `Playhead` scope variant (slot e follow-up): additive, reversible.
- The work-package requirement and gate-test counts and the requirement total in `implementation/dependency-graph.md` were recomputed after the merge.


---

## Slot a1

### Ledger WG-6836-a1

Task WG-6836, slot a1. Rows closed: T10, T12, T22, T23, T26, T28, T29, M28 of `docs/pixel-editor-coverage.md`, and the audit of its section 7.
Numbers used: REQ-ASE-830 to 838, TEST-ASE-830 to 838, ADR-1181 to ADR-1184.

## Owner decisions (decided 2026-12-12, owner: as recommended)

### owner question WG-6836-a1-1: where Text tool fonts come from

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

Hard to reverse because it fixes what a saved project may contain and what the app loads (security, file size, determinism).

Options:
- A. Bundled fonts only (the four of `FontKey` in `E/tools/text-tool.md` section 7).
- B. A, plus fonts embedded in the project file by an explicit import.
- C. System fonts read through the host.
- D. Font files chosen by the user and read at draw time.

Recommendation: B. C and D make output depend on the machine and feed an untrusted font file to the rasteriser; B keeps output reproducible, and a user font is imported once (a host font port, size-limited, parsed by the engine in WG-6836-a1-2) and then travels with the project.

Specified up to it: `FontRef` has one variant, `Bundled(FontKey)`; an unresolvable font returns `err:draw.font_unavailable` and is never substituted. Waiting: REQ-ASE-835 (AC-ASE-835.1 golden image, which needs the bundled font bytes), REQ-ASE-838 (AC-ASE-838.1).

### owner question WG-6836-a1-2: the text engine (shaping and rasterising)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

Hard to reverse because it is a dependency and fixes the pixels of every text a project stores.

Options: (A) a pure-Rust fixed-point rasteriser written for the project and vendored (no shaping beyond ligatures of the bundled fonts); (B) an existing outline-font crate used as is; (C) the host's text stack.

Recommendation: A for determinism (the same pixels on every platform, the rule of REQ-ASE-835) and for the supply-chain surface; limits on glyph count, outline points and table sizes are `limit.text_*` of `text-tool.md` section 1 and the font rules of section 7. Synthetic bold and italic, hinting and ligatures are specified as settings; their exact algorithms wait on this answer.

Waiting: AC-ASE-835.1 (golden pixels), AC-ASE-835.3 (antialias coverage values) as far as they name an engine rule.

### owner question WG-6836-a1-3: is the text source kept for re-editing, and in which saved form

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

the pixel editor's own pages document no re-edit of text on a cel (verified: https://www.pixel-editor.org/docs/text-tool/ and release 1.3.11-beta1), so the spec writes pixels only.

Options: (A) pixels only, text is not stored; (B) the text source kept in the project store beside the cel; (C) B, and also in `.pixel-editor` user data.

Recommendation: A (matches pixel editor as documented; no new saved bytes). B and C add persisted core state and, for C, a file-format byte layout.

Waiting: nothing in the current rules; any choice other than A adds a stored record and a re-edit gesture to `text-tool.md` section 5.

## Reversible decisions taken

1. Contour and Polygon fill by default (`ToolSettings.shape_filled`, true), interior by the even-odd centre test on ADR-0480-snapped vertices, interior pass first then outline pass, symmetry copies in order original, H, V, HV; a degenerate path has an empty interior and is not an error; `shape_filled=false` is the old outline (ADR-1182). pixel editor has no separate filled tools (verified in `data/gui.xml`: both are `fill="always"`).
2. Corner radius: `u16`, any value valid, effective radius `min(r, a, b)`; filled rule `ex^2 + ey^2 <= rr^2 + 1e-9`; outline of four quarter arcs of `max(2, ceil(2 rr))` segments each (`limit.corner_radius_arc_min` = 2); rotation applied after rounding; `corner_radius` ignored by other tools. First slice refuses a non-zero radius with `unreachable("draw.slice.rectangle-corner-radius")`.
3. Marquee rounding uses a new command `cmd:mask.select_rounded_rect` (so the payload of `cmd:mask.select_rect` is unchanged) and an exact doubled-coordinate integer rule (`shapes-and-wand.md` section 2.4); `MaskShape::RoundedRect` added.
4. `C` held during a drag sets the radius as `max(0, r_c + floor(x - x_c))`; it is a drag modifier, not a row of the default table.
5. Keys adopted from the pixel editor's `data/gui.xml`: EllipticalMarquee `Shift+M`, Lasso `Q`, PolygonalLasso `Shift+Q`, MagicWand `W`, Text `T`, Spray `Shift+B`, PaintBucket `G`, Gradient `Shift+G`, Blur `R` (second press Jumble). No Global chord conflicts were found; `Mod+Q` stays the application's.
6. ToolId variants appended at the end (`elliptical_marquee`, `polygonal_lasso`, `text`, indices 24 to 26), so existing indices do not move. The tool strip keeps 23 slots: the Ellipse select slot is EllipticalMarquee, and the selection slot formerly named Polygon is PolygonalLasso (it selected the drawing Polygon tool, a mismatch); the drawing Polygon tool and Text have no slot.
7. Icons: three reserved rows in `icons.md` section 5 (`ui:icon.tool.select_ellipse`, `ui:icon.tool.select_polygon`, `ui:icon.tool.text`, 16 px) whose mask is that of `ui:icon.missing` until `tools/eidovra-icon/icons/<name>.script` is drawn; `style.md` lists metaphors as suggestions only.
8. Text: one command `cmd:draw.text` and one query `qry:draw.text_preview` in the `draw` namespace; ink always Simple with a8 = coverage; fill pass then stroke pass; antialias off thresholds coverage at 128; stroke colour is the foreground colour when fill is off, else the background colour; no brush, dynamics or symmetry; no selection change. Edit session is UI only: `Mod+Enter` commits, Escape cancels, an outside click or non-temporary tool switch commits. Limits: 1 to 4096 characters, size 1 to 512, stroke width 1 to 64, area 4,194,304 px, box 65,536.
9. Insert Text is a ParameterForm of `cmd:draw.text` at the viewport centre (anchor Centre), Edit-menu id 2090, no shortcut; no new ModalKind.
10. MCP and CLI names `draw_text`, `draw_text_preview`, `mask_select_rounded_rect`, `eidovra draw text` follow neighbouring patterns.

## Observations for the coordinator

- `spec/implementation/dependency-graph.md`: Requirement total changed from 2069 to 2078 and the WP-22 row from 44/65 to 51/72 and WP-23 from 33/24 to 35/26. Other agents will touch the same lines; recount after merge. `work-packages-2.md` WP-22 and WP-23 Requirements and Completion gate lines got appended ids.
- Edit-menu item count became 18 (`tabulate(18, ...)`), Tool submenu 27 (`tabulate(27, ...)`, ids 14025 to 14027); another agent adding Edit items will collide on those lines.
- `docs/pixel-editor-coverage.md` section 7 and the "24" statements in its header and section 7 were not edited (coordinator's sections).
- The tool-options "overflow menu" for PolygonalLasso/Text is described in `pixel-edit.md` through the existing AC-UI-661.1 rule (strip plus overflow equals `qry:tool.list`).


---

## Slot a2

### Ledger WG-6836-a2: tool options (Eyedropper, Move, Paint Bucket, Gradient) and the selection drop mode and modifiers

Files: `spec/editor/pixel-editor/parity-gaps/tool-options.md` (REQ-ASE-850 to 857, TEST-ASE-850 to 855) and `spec/editor/pixel-editor/selection/drop-and-modifiers.md` (REQ-ASE-858 to 863, TEST-ASE-856 to 861). ADRs 1189 to 1194 (1195 and 1196 unused).

## Owner decisions (decided 2026-12-12, owner: as recommended)

### WG-6836-a2-1: can the user rebind the selection Action Modifiers?

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- **Question:** The pixel editor Selecting page says that the Add, Subtract and Intersect keys (and the other Action Modifiers: translate, scale, rotate, Auto Select Layer) can be changed under Edit, Keyboard Shortcuts, Action Modifiers. Should Eidovra offer that?
- **Why it is the owner's:** it needs a persisted preference record (the shape of a key-to-action map in the user's preferences), which is a persisted state shape that is hard to reverse once files exist.
- **Options:** (A) fixed defaults only, as specified in `selection/drop-and-modifiers.md` section 4; (B) a persisted map from `ModifierAction` to a held-modifier set, stored with the keymap preferences, with a conflict check against the press rule of section 5.
- **Recommendation:** B, after the keymap preference record of `shortcuts/` has an owner-approved extension point; ship A until then.
- **Waits on it:** only the rebinding part of F32; every default mapping is specified (REQ-ASE-860 to REQ-ASE-863).

## Reversible decisions taken

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | Pick mode effect | The assigned pixel does not depend on the pick mode; the mode decides the stored `ColourModel` (hue kept for HSV and HSL). Docs are silent on alpha and stored form | ADR-1189 |
| 2 | Separate `PickSource` | A new type rather than new `SampleSource` variants, so the wand and bucket are untouched | ADR-1189 |
| 3 | First Reference Layer | Lowest reference layer in bottom-to-top depth-first order, raw cel pixel; none falls back to All Layers (pixel editor issue 5685) | ADR-1189 |
| 4 | Current Layer read | Raw cel pixel, no opacity or blend (page: blend modes ignored) | ADR-1189 |
| 5 | Auto Select pick | Topmost visible non-reference image layer with a non-transparent pixel; locked layers are picked and the move refused; the Ctrl switch always runs with it on | ADR-1192 |
| 6 | Multi-cel set | A cel selection of two or more cels that includes the pressed cel moves all, atomically (`cmd:cel.translate`); any locked or Background cel refuses the whole set | ADR-1192 |
| 7 | Stop at grid | In effect when the setting, Contiguous and the visible grid are all on (the page says "grid enabled") | ADR-1191 |
| 8 | Gradient and bucket options | The Gradient tool does not read the connectivity, stop-at-grid or layer-reference options (the page shows them on its context bar and describes no effect on gradients) | ADR-1191 |
| 9 | Gradient dithering rule | Two-colour ordered rule with the RAS Bayer threshold, canvas-anchored, any colour mode | ADR-1190 |
| 10 | Drop defaults | `SelectionDrop` is Transparent, no colour, automatic on; Opaque on a Background layer when automatic | ADR-1193 |
| 11 | Background clear | Moving from a Background layer fills vacated cells with the session background colour passed in the payload | ADR-1193 |
| 12 | Copy semantics | `copy` keeps the source and unions the cel bounds; the mask follows the copy | ADR-1193 |
| 13 | Press rule | Exact-chord rule for the three selection tools; secondary button Subtract and Shift-secondary Intersect kept from ADR-0018 | ADR-1194 |
| 14 | Translate arithmetic | Fine is a quarter, lock axis zeroes the smaller component (dy on a tie), snap goes to the nearest grid line (ties to the larger coordinate), applied in that order | ADR-1194 |
| 15 | Scale and rotate arithmetic | Fine factor a quarter distance from 1.0, aspect lock uses the factor farther from 1.0, centre pivot with Alt, angle snap 15 degrees, ties to even | ADR-1194 |
| 16 | New command names | `color.pick`, `cel_translate`, `tool.set_drop`, `transform_move_drop`, `transform_apply_drop` (MCP) and their CLI forms are additive and not yet marked stable | all |
| 17 | New error codes | `err:cel.translate_count`, `err:cel.background_immovable`, `err:transform.drop_colour_mismatch` | tool-options.md, drop-and-modifiers.md |

## Not closed, and conflicts noticed outside this slot

- Picking a colour from outside the window is P23 (another slot).
- The pixel editor Action Modifiers also list freehand (Straight Line from Last Point, Angle Snap from Last Point) and shape modifiers (Square Aspect, Draw From Center, Rotate Shape, Move Origin). They are not in this slot's rows. `tools/navigation-picking.md` section 5.3 and `shortcuts/index.md` section 3.4 say that Shift does not draw a straight line with the Pencil and that no modifier rotates a shape, which sits badly with audit rows C30 and C39 marked Covered. Someone should check those rows.
- Generated case types and helper names used by the criteria (`gen.*`, `ase.*` references) are holes by rule 6; they need definitions when the verification kit is written.


---

## Slot a3

### Ledger WG-6836 slot a3

Rows closed: C07, C09, C18, C36, C38, M113, M114. Numbers used: REQ, AC and TEST-ASE 870 to 877; ADR-1197 to ADR-1202. No ToolId was added or edited.

## Coverage

| Row | Where | Ids | State |
|---|---|---|---|
| C07 | `spec/editor/pixel-editor/parity-gaps/brush-slots.md` | REQ-ASE-872, AC-ASE-872.1 to 872.4, TEST-ASE-872, ADR-1199 | specified up to owner question WG-6836-a3-2 |
| C09 | `spec/editor/pixel-editor/parity-gaps/brush-slots.md` §4, `shortcuts/index.md` §3.1 and §5 | REQ-ASE-873, AC-ASE-873.1 to 873.3, TEST-ASE-873, ADR-1200 | specified up to owner question WG-6836-a3-3 |
| C18 | `spec/editor/pixel-editor/tools/symmetry-dynamics.md` §3.7, `colour.md`, `stroke-model.md` | REQ-ASE-871, AC-ASE-871.1 to 871.3, TEST-ASE-871, ADR-1198 | covered |
| C36 | `spec/editor/pixel-editor/tools/symmetry-dynamics.md` §2.2.1 | REQ-ASE-870, AC-ASE-870.1 to 870.7, TEST-ASE-870, ADR-1197 | covered |
| C38 | `spec/editor/pixel-editor/parity-gaps/tiled-drawing.md`, `view.md` §3, `tools/stroke-model.md` step 9, `selection/commands.md`, `selection/clipboard.md`, `transform/transform.md` | REQ-ASE-874 to 876, AC-ASE-874.1 to 876.3, TEST-ASE-874 to 876, ADR-1201 (supersedes ADR-0489, ADR-1152, ADR-1158) | specified up to owner question WG-6836-a3-1 |
| M113, M114 | `spec/editor/pixel-editor/parity-gaps/view.md` §3.3; `frontend/application-shell/` menu rows 3026 to 3031, predicates, `menu.route`; `shortcuts/index.md` | REQ-ASE-877, AC-ASE-877.1 to 877.3, TEST-ASE-877, ADR-1202 | specified up to owner question WG-6836-a3-4 |

New commands and queries: `cmd:tool.set_show`; `cmd:brush.save_slot`, `cmd:brush.set_slot_lock`, `cmd:brush.apply_slot`, `cmd:brush.delete_slot`, `cmd:brush.transform`; `qry:brush.slots`. New error codes: `err:brush.slot_not_found`, `err:brush.slot_full`, `err:brush.slot_all_locked`. Session fields added to `ToolState`: `show`, `brush_session`. Payload fields added: `tiled` (StrokeInput, FillInput, GradientInput), `colour_end` (StrokeInput); `SymmetrySettings` gains `right_diagonal` and `left_diagonal`; `DynamicsSettings` gains a fourth row `gradient`.

## Owner decisions (decided 2026-12-12, owner: as recommended)

### WG-6836-a3-1 — Default of the `tiled` field for callers that omit it (public interface)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

The three draw payloads carry a `tiled` snapshot of the sprite's Tiled Mode. The UI boundary fills it from the session. For an MCP, CLI or SDK caller that omits the field:
- Option A: `Off`. The payload is self-contained and a replay never depends on session state.
- Option B: the session value of the sprite. Convenient for a scripted client that wants the user's mode, but then the same payload gives different pixels in different sessions.
- Recommendation: A.
- Waits on it: the wording of REQ-ASE-874 to REQ-ASE-876 §3.1 in `tiled-drawing.md` (the rest of the rule does not depend on the answer).

### WG-6836-a3-2 — Where brush slots persist (persisted state shape)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

pixel editor does not say. The spec holds the slots as session state, `ToolState.brush_session.slots`.
- Option A: session only (current).
- Option B: in the project's libraries beside the custom brush library, so they travel with the project and are undoable like the library.
- Option C: in user preferences, so they follow the user across projects.
- Recommendation: C, because the pixel editor's slots belong to the user's brush bar and not to a document; this needs a preference-store row and a stored shape for `BrushSlot`.
- Waits on it: persistence of REQ-ASE-872; every other rule of REQ-ASE-872 stands.

### WG-6836-a3-3 — Keymap form of the Space-letter brush transform (keymap grammar, shortcut bytes)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

Space is a hold key and never a chord modifier in `shortcuts/index.md` §1, and an earlier decision left every Space chord unbound.
- Option A: a new keymap context `Canvas` plus hold state `Hold:Space`, so the user can rebind each letter (needs the keymap grammar to allow a hold key plus a key).
- Option B: a fixed, non-rebindable viewport gesture (current).
- Option C: allow Space as a chord modifier, which reopens the Space+Tab, Space+1..3 and Space+N rows.
- Recommendation: B for now, A if rebinding is wanted.
- Waits on it: rebinding of the gesture; `cmd:brush.transform` and its tests do not depend on it.

### WG-6836-a3-4 — Persistence of the View > Show toggles (preference keys)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

The six toggles are session state. pixel editor keeps them across runs.
- Option A: session only (current).
- Option B: preferences `view.show_extras`, `view.show_layer_edges`, `view.show_selection_edges`, `view.show_auto_guides`, `view.show_brush_preview`, `view.show_brush_preview_in_preview`, replacing `cursors.brush_preview` as the source of the brush preview value.
- Recommendation: B.
- Waits on it: persistence in REQ-ASE-877.

## Reversible decisions taken

- Diagonal geometry: both diagonals pass through the crossing of the two axes; the group of the enabled reflections has at most 8 elements; fixed copy order; cell mirror by the image of the cell centre (ADR-1197).
- Gradient dynamic is `mix(colour, colour_end, g)` with the background as `colour_end`; Indexed picks the start colour below 0.5; it applies to inks that read the stroke colour on built-in brushes only (ADR-1198).
- Ink opacity in a brush slot is the alpha of the saved colour; slots are at most 64, keys 0 to 63; saving never changes the live pixel-perfect flag; locking saves the live value, unlocking drops it; after Save Brush Here all four parameters are locked (ADR-1199).
- Rotate is 90 degrees clockwise; the transform composes after the previous one in tile-flag form; Reset on a brush source change; built-in brushes are not transformed; DrawTiles gestures carry the flags and a diagonal on a non-square tileset reuses `err:tilemap.non_square_transform` (ADR-1200).
- Tiled: Euclidean fold per wrapped axis; geometry on the unbounded plane and the fold at step 9; later visit acts on the earlier value; reads fold; Pattern `Source` alignment uses the folded cell; gradient takes the nearest image to the start point; draw commands carry `tiled`, non-draw commands read the session value; flip, quarter rotation, filters, crop and resize are not wrapped; export and canonical render stay independent of the mode (ADR-1201).
- Show options: Show Extras is a master switch that keeps the stored values; auto guides are lines to the edges of other visible cels while a move is in progress; defaults extras on, layer edges off, selection edges on, auto guides on, brush preview on, brush preview in Preview window off; no `OverlayKind` variant was added (ADR-1202).
- `ink_alpha` stays an Eidovra row of the dynamics settings beside the new gradient row.

## Not closed

Nothing is left open apart from the four owner questions above. The shared counters (`implementation/work-packages-2.md` requirement and gate lists, the requirement total and the WP rows of `implementation/dependency-graph.md`) were changed on lines that other slots also change and need reconciling when the slots are merged.


---

## Slot b1

### Ledger WG-6836 slot b1

## Rows closed

| Row | Where now |
|---|---|
| M24 | parity-gaps/paste-reference.md REQ-ASE-900, ADR-1205 |
| M25 | parity-gaps/paste-reference.md REQ-ASE-901, ADR-1206 |
| M62 | parity-gaps/paste-reference.md REQ-ASE-902, REQ-ASE-903, ADR-1206 |
| M103 | Not an pixel editor feature (https://www.pixel-editor.org/api/command/ModifySelection lists border, expand, contract) |
| M43 | parity-gaps/resize-rotate.md REQ-ASE-904, REQ-ASE-905, ADR-1207 |
| C29 | parity-gaps/resize-rotate.md REQ-ASE-906, ADR-1208 |
| M34 | parity-gaps/filters-indexed.md REQ-ASE-907, REQ-ASE-908, ADR-1209 (stored list waits on WG-6836-b1-2) |
| quantisation useRange | REQ-ASE-909, ADR-1210 |
| adjustments on indexed | REQ-ASE-910, REQ-ASE-911, REQ-ASE-261 rewritten, ADR-1211 |

## Owner decisions (decided 2026-12-12, owner: as recommended)

- **WG-6836-b1-1:** a reference image larger than the 3 MiB payload limit. Options: (A) keep the limit; (B) a blob or streaming route; (C) a downscale step. Recommend A now. **Decided 2026-12-12: owner: as recommended (A).**
- **WG-6836-b1-2:** where user convolution matrices live between sessions. Options: (A) none, payload plus text import only (as specified); (B) a persisted per-user library in the preferences or project store; (C) a scanned user folder (reads outside the sandbox). Recommend B. **Decided 2026-12-12: owner: as recommended (B).** Commands to save, list and delete matrices are specified.

## Reversible decisions taken

- Paste session is `SessionState.paste_session`; document-changing commands are refused while open; commit and cancel on Enter and Escape.
- Reference layers show in every frame through linked cels; reference image limit 3 MiB.
- Bilinear is alpha-weighted, exact integer, round half up; RotSprite resize limits 256 source, 512 destination side, work limit.
- RotSprite for a general matrix uses Scale2x x3 and the 8x8 vote; mask goes through it with ties to 0; destination box limit 512.
- `selection.rotation_algorithm` preference, default fast.
- Convolution: side limit 17, value limit 65535, Auto divisor = sum (1 if zero), Auto bias = 128 on zero sum, outside reads 0, no transparent-neighbour renormalisation, ties to even.
- Colour curve gets a palette form (the pixel editor source shows a pixel path only).
- `index` channel added to `ChannelSet`; unchanged colour keeps its own index.

## Shared lines likely to conflict

`spec/implementation/work-packages-2.md` (WP-23, WP-24 Requirements and Completion gate), `spec/implementation/dependency-graph.md` (WP rows 23 and 24, Requirement total 2081).


---

## Slot b2

### Ledger WG-6836 slot b2

Rows: M09, M14, M17, M38, M70, M81, M91, M92, M93, F34, F35. Files: `spec/editor/pixel-editor/parity-gaps/file-commands.md`, `frame-layer-tag-commands.md`, `input-run-command.md`. Numbers used: REQ, AC and TEST-ASE 930 to 941; ADR-1215 and ADR-1216.

## Owner decisions (decided 2026-12-12, owner: as recommended)

### WG-6836-b2-1 — Lua input of the Run Command window

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- **Question:** The pixel editor Run Command window runs inline Lua after a leading `@`. Does Eidovra have an embedded scripting host (ADR-0011 left automation to the SDK, the CLI and MCP)? This is the same question as the scripting question of slot d2; it is recorded here because the palette row depends on it.
- **Options:** (A) no scripting host: the `@` row stays reserved and disabled with `err:ui.palette_script_unavailable`. (B) a sandboxed host, the row runs a line with the grants of the user actor and keeps globals for the session. (C) the row runs a line of the Noema-native language of WG-6688 instead of Lua.
- **Recommendation:** follow the answer to slot d2's question; until then A, which is what the spec says.
- **Waits:** REQ-ASE-939 and its AC-ASE-939.1 (specified for A); audit row M38 (Lua part). Everything else of REQ-ASE-938 holds for every option.

### WG-6836-b2-2 — Retained destination of Repeat Last Export

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- **Question:** Repeat Last Export writes the same file again without a dialog in pixel editor. Eidovra's commands never name a path (`contracts.md` §2 rule 5) and a `FileToken` lasts one session. May the host retain the destination token chosen at the last export and write to it again with no dialog (a write outside the project, so a security matter)?
- **Options:** (A) retain the token for the session, write directly; on the web only where the browser file handle keeps its permission. (B) never retain: Repeat Last Export re-opens the save dialog with the remembered file name and the remembered options.
- **Recommendation:** A where the host supports it, with B as the fallback on any host that cannot (this is what the spec's effect list already allows: `PickFile` then `WriteFiles`, answered from the retained token or by the dialog).
- **Waits:** the `destination` field of `LastExport` and the no-dialog behaviour in `file-commands.md` §3; the options, refusals and record lifetime of REQ-ASE-931 hold for both.

### WG-6836-b2-3 — Stored tag groups

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- **Question:** The pixel editor sources say only that tags are separated into groups in the timeline (v1.3.18); none says whether a group is stored. Does Eidovra store a group assignment on a tag (a new field of `Tag`, persisted state)?
- **Options:** (A) groups are derived from the tag ranges, nothing stored (what the spec says). (B) `Tag.group: Option<TagGroupId>` plus a list of named groups, saved with the sprite (needs an extension of the tag chunk or a user-data convention in the `.pixel-editor` format). (C) A, plus a stored display order of rows per group.
- **Recommendation:** A. It changes no stored state or format and covers what the sources show; B needs a format decision for files that pixel editor also reads.
- **Waits:** a stored assignment only. REQ-ASE-936 and its criteria are specified for A.

### WG-6836-b2-4 — How a dropped file becomes data

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- **Question:** A file dropped on the timeline is read from outside the sandbox. May the host turn a drop into a staged blob the way a file picked in the open dialog is turned into one (user-initiated, same size and format limits, same capability `file.read`)? And what does a drop outside the timeline do (pixel editor opens an image from another application as a new document)?
- **Options:** (A) a drop is the same user grant as a pick: PLAT stages the bytes, the UI issues `cmd:sprite.import_drop` for the timeline and `cmd:sprite.import` per file elsewhere. (B) drops are accepted on native hosts only. (C) as A, with a confirmation modal for more than 4 files or any file above 16 MiB.
- **Recommendation:** A, with C's confirmation for large drops if the owner wants a guard.
- **Waits:** the platform event and effect that stage the bytes (not specified; the command takes the staged `ContentHash`es) and the outside-the-timeline rule; the zone rules, refusals and one undo entry of REQ-ASE-937 hold for every option.

### WG-6836-b2-5 — Stored spelling of pointer-key chords

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- **Question:** The keymap records of `shortcuts/index.md` §2.3 are saved preferences. The two new chord keys need a stored spelling. Which?
- **Options:** (A) `MouseBack` and `MouseForward` (recommended, as the spec writes them). (B) `Mouse4` and `Mouse5`. (C) `MouseX1` and `MouseX2`.
- **Recommendation:** A: it names the function, and pixel editor shows Back and Forward in its own dialog.
- **Waits:** the canonical text in `shortcuts/index.md` §1 and the `KeyCode` names; the behaviour of REQ-ASE-940 holds for every spelling. The change is a rename of two names before the first keymap with such a binding is saved.

## Reversible decisions taken

1. Save Copy As is not a separate command: it is `cmd:sprite.export_file`, with no new chord (`Mod+E` already binds it). Verified: the application's menu file shows `SaveFileCopyAs` is the Export As entry.
2. `LastExport` is session state per document, replaced by every successful file or sheet export, removed at close, not saved. Chord `Mod+Shift+X` (the pixel editor's Ctrl+Shift+X).
3. Close All is atomic (every open document or none) and takes `confirmed` as `cmd:document.close` does; chord `Mod+Shift+W`, dropped on the web where `Mod+Shift+W` is reserved. It lives in the `sprite` namespace so the PER `document` namespace is untouched.
4. Solo Layer is undoable (the pixel editor's reportedly is not), has no default chord (the sources name none), and toggles back by showing every layer. The sources are silent on the second call; showing every layer is the rule that needs no stored memory.
5. New Empty Frame is its own command, `cmd:frame.create_empty`, with chord `Alt+B` (the pixel editor's), creating no cel at all. The audit's "background fill" has no basis: the pixel editor's empty frame adds no cel and its docs describe no fill. `AC-ASE-701.4` of the shortcuts requirements gained `Alt+B`.
6. Constant Frame Rate is `cmd:frame.set_duration` over every frame plus a menu row; no new command.
7. Tag groups: derived (connected components of overlapping tag ranges, rows by greedy interval partitioning), nothing stored (option A of question 3).
8. Timeline drop: three zones named by their result (`AsLayers`, `AsFrames`, `OnCel`), built on `cmd:sprite.transfer` and the import decoders; at most 16 files; one undo entry; the dropped sprite is converted to the target colour mode by the clipboard rule. The sources describe the drop places inconsistently, so zones are named by what they create.
9. Run Command: second chord `Mod+Space` (dropped on macOS), one palette entry per keymap row with arguments, `=` math rows through the pure query `qry:ui.palette_expression` (grammar, constants and functions from the pixel editor page; `ln` and `log` are both natural; NaN for invalid text; Enter on the math row does nothing), `@` reserved for the script row.
10. Mouse X1 and X2: chord keys with no default rows, a new platform event `PointerAuxEvent` (not a field of `PointerSample`), capability `CAP-PLAT-POINTER-AUX`, press resolves like a key and a release ends a `Hold:` binding.
11. Simulated mouse button: `cmd:tool.simulate_button` on a `Hold:<chord>` binding in the Canvas context, session state `simulated_button`; a real press wins; no default chord (pixel editor declares both actions with no key).

## For the coordinator

- `shortcuts/index.md` §5 gained 7 rows (`cmd:frame.create_empty`, `cmd:layer.solo`, `cmd:sprite.close_all`, `cmd:sprite.import_drop`, `cmd:sprite.repeat_last_export` and two `cmd:tool.simulate_button` rows), and 6 new `cmd:` ids under `editor/pixel-editor/`. The counts "125 identifiers" and "136 identifiers" (`shortcuts/index.md` §5 and `AC-ASE-701.1`) were not changed here, so they need one bump after all slots are merged.
- All of this slot's requirements are listed in WP-27 (`implementation/work-packages-2.md`), the WP-27 row of `implementation/dependency-graph.md` was changed to 60 requirements and 59 gate tests, and the requirement total to 2081. These three numbers will conflict with every other slot and must be recomputed after the merge.
- The menu rows of the new commands are defined in a table in each new file (File menu, Layer menu, Sprite menu) and not merged into the numbered menu tables, because their `noema` definitions give each entry its id by position. The UI owner merges them.
- `spec/traceability/commands.md`, `registry.json` and the decisions README are generated and were not edited.


---

## Slot c

### Ledger WG-6836 slot c: colour selector and palette tools, slices, timeline marks

Rows of `docs/pixel-editor-coverage.md` closed here: P02, P07, P12, P13, P16, P17, P19, P22, P23, P27, P28. Files: `spec/editor/pixel-editor/parity-gaps/colour-ui.md`, `slice-ops.md`, `timeline-marks.md`; ADR-1223, ADR-1224, ADR-1225. Numbers used: REQ-ASE-960 to 966, 970 to 975; AC and TEST with the same numbers.

## Verification against pixel editor (fetched 2026-12-12)

| Row | Result | Source |
|---|---|---|
| P02 | pixel editor feature (the continuous icon marks a layer's cel preference; linked cels are shown in the timeline). Pages describe no icon in words; icons are Eidovra decisions. | https://www.pixel-editor.org/docs/continuous-layers/ , /docs/linked-cels/ |
| P07 | pixel editor feature: v1.3-beta1 "Added support to resize tags with drag & drop". The Tags page does not describe it. | https://www.pixel-editor.org/release-notes/ |
| P12 | pixel editor feature: RGB and HSB sliders on the Color Bar page; color wheel (v1.3-rc1), HSL from the application's tabs and community forum. Gray and Index tabs are decisions. | /docs/color-bar/ , release notes |
| P13 | pixel editor feature: Color Bar page, "a warning icon appears when the color isn't in the palette; clicking adds it". | /docs/color-bar/ |
| P16 | pixel editor feature: v1.3-beta1 "Added HSL palette gradients" (RGB gradient not named by the notes, kept: the audit row says RGB or HSL). | release notes |
| P17 | pixel editor feature: v1.3.3 "New button to reload palette presets", v1.3.14 "Added pin icon to the Palette presets". | release notes |
| P19 | pixel editor feature: v1.3.3 "Copy palette colors as hex values into native clipboard". | release notes |
| P22 | The Color Bar and Palette pages are silent (the Palette page answers 404); the preferences option "Draw palette separation" exists (S-PREFS). Swatch size and separation ranges are decisions. | /docs/color-bar/ , preferences |
| P23 | pixel editor feature: v1.3-beta1 "Added support to pick colors from the desktop", v1.3.6 fix. | release notes |
| P27 | pixel editor feature: v1.3.15.1 (the blog lists v1.3.15) "Added slices copy & paste and duplication". | release notes, blog |
| P28 | pixel editor feature: v1.3.11-beta1 "Added "Transform" checkbox to move slices with its content" (slice tool context bar). | release notes |

None of the eleven items is "Not an pixel editor feature". No existing ADR excluded any of them, so no ADR is superseded.

## Owner decisions (decided 2026-12-12, owner: as recommended)

### owner question WG-6836-c-1 — Picking a colour from the desktop outside the application window (P23)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

Security and platform capability. Options:
- (a) Never: only the in-app window pick (`ScreenSource::AppWindow`), which reads a pixel of the application's own presented frame and needs no permission.
- (b) Allowed on native desktop hosts when the operating system grants a screen-capture permission, on a user gesture (the user presses the pick button and clicks), never in the browser build, never by an agent (no MCP tool, no CLI command).
- (c) As (b) but behind a user preference `colour.pick_desktop`, default off.
Recommendation: (c), because the feature exists in pixel editor, the read is one pixel per user click and the preference keeps the default safe. `AppWindow` ships either way.
Waiting on it: `colour.desktop_pick_allowed(State)` in `colour-ui.md` §9 (false until decided, so a `Desktop` sample is refused with `err:color.screen_source_unavailable`), the `Desktop` branch of `ui:control.colour.pick_screen`, a PLAT capability row for the screen read, and whether `Effect::SampleWindowPixel` is joined by `Effect::SampleDesktopPixel`. Specified up to it in `colour-ui.md` §9, AC-ASE-966.1 to AC-ASE-966.3, `frontend/panels/colour.md` §8.

### owner question WG-6836-c-2 — Palette presets from a user folder (P17)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

Filesystem outside the project sandbox. the pixel editor's presets are palette files in a user folder that Reload rescans. Options:
- (a) Presets are only the project's palette library; Reload re-reads the library (specified).
- (b) Additionally list `.gpl .pal .act .hex .ase` palette files of one user-chosen folder, read through the existing `Effect::PickFile` grant, parsed by `cmd:palette.import`'s parsers.
- (c) As (b) with the folder fixed by the platform (an application data folder).
Recommendation: (a) now and (b) later if the owner wants file presets, because (b) needs a folder grant and a directory-list effect that the specification does not have.
Waiting on it: the file part of the list of `ui:control.palettes.presets` and the meaning of Reload for files. Everything else of REQ-ASE-963 holds for every option.

## Reversible decisions taken

| # | Decision | Where | Alternative |
|---|---|---|---|
| 1 | Selector models `Rgb`, `Hsv`, `Hsl`, plus `Gray` for Grayscale and `Index` for Indexed sprites; Indexed sprites get only `Index`. Hue stored in the selector state so a grey keeps its hue. | colour-ui.md §3 | Edit the palette entry from the popup on Indexed sprites |
| 2 | Conversion formulas on IEEE doubles, round half up to 8 bits; exact round trip required for all 8-bit colours. | colour-ui.md §3, AC-ASE-960.1 | Integer fixed point |
| 3 | Warning icon compares all four channels exactly, Gray as `(v, v, v, a)`; click is `cmd:palette.add` with `at: None`. | §4 | Ignore alpha |
| 4 | Gradient: endpoints either order, interior only, names kept, span below 2 refused; RGB integer round half up; HSL shortest hue arc, ties increasing, a grey endpoint takes the other hue; the UI uses the smallest and largest selected index. | §5 | Names cleared; a span of 1 a no-op |
| 5 | A preset is a library palette; `cmd:palette.apply_library` is `cmd:palette.import` with library entries; the pin is the user preference `general.pinned_palette_presets`, not a field of `LibraryPalette`, so the project store encoding is untouched; Reload repeats `qry:palette.library`. | §6 | A `pinned` flag in `LibraryPalette` (core state shape persisted in the store: would be an owner question) |
| 6 | Copy hex text: one `panel.hex_text` per selected entry, ascending index, line feed separated, `Mod+C` in the grid. Paste of several lines is not added. | §7 | Space or comma separated; multi-line paste |
| 7 | View options: size 8, 12, 16, 24, 32 (default 16), separation 0 to 8 (default 2), 16 columns kept, new preferences `general.palette_swatch_size`, `general.palette_separation_px`. | §8 | Columns follow the panel width |
| 8 | Slice clipboard separate from the pixel clipboard (`SliceClipboardState`), keys resolved at the copy frame, paste in place at the current frame, names `<name> copy`, `<name> copy 2`, ..., one history entry. | slice-ops.md §3, §4 | A `ClipboardContent` enum |
| 9 | Duplicate copies every key, default offset (0, 0), no default chord. | §4 | Offset by one pixel |
| 10 | `cmd:slice.move` content rule: lift all rectangles first, clear, draw in payload order, non-transparent pixels over the destination, active layer only. | §5 | All visible layers; replace including transparent pixels |
| 11 | The Transform checkbox is the preference `slices.transform` (default off) and the UI builds `content_layer`; no `ToolSettings` field, no session field. | §6 | A `ToolSettings` field (touches every constructor) |
| 12 | Slice selection stays tool state (`SliceToolSelection`); no `SelectionTarget::Slice` added; keymap context `Timeline:slice`. | §6 | Add the variant (UI owner) |
| 13 | One layer mode indicator for the two flags (Linked wins over Continuous), click cycles Normal, Continuous, Linked, Normal; allowed on a locked layer; not drawn on group and tilemap rows. | timeline-marks.md §2 | Two buttons |
| 14 | Tag handles are the 4 px inside each end; ends clamp and never cross; one command on release; keyboard Left and Right on a focused handle. | §3 | Wider handles; allow crossing by swapping |
| 15 | Names of the new MCP tools and CLI commands follow the existing mapping (`palette.gradient`, `palette.apply_library`, `slice_copy`, `slice_paste`, `slice_duplicate`, `slice_move`; CLI `eidovra palette gradient`, `eidovra palette apply-library`, `eidovra slice copy|paste|duplicate|move`); `cmd:color.pick_screen` has none. Treated as reversible because the surfaces are new and not yet published. | command sections | Ask before publishing |
| 16 | The ids of the implementation plan: REQ-ASE-960 to 966 in WP-24, 970 to 973 in WP-20, 974 to 975 in WP-21; counts and the requirement total of `implementation/dependency-graph.md` raised by 7, 4 and 2 (total 2069 to 2082). | implementation/ | Other packages |

## Raised to other owners (deficiencies, not yet filed as `reviews/` rows)

- ARCH: add `slice_clipboard: SliceClipboardState` to `SessionState` (the constructors of `session_state.with_*` list every field).
- PLAT: add `Effect::SampleWindowPixel` (a pixel of the application's presented frame); the desktop variant waits on WG-6836-c-1.
- UI: icon rows for the three layer modes in `design-system/icons.md`; the Slice rows of the menus (`ui:menu.slice.copy`, `paste`, `duplicate`) are appended to `menu.sprite.items`; `qry:palette.library` and the pin preference need the preferences registry rows (added in `part-d-preferences.md`).

## Not closed

Nothing is left unspecified except the two owner questions above.


---

## Slot d1

### Ledger WG-6836 slot d1: formats, sheets, CLI (audit rows F05 to F09, F14, F20, F24)

Task: WG-6836. Identifiers used: REQ-ASE-980 to 990, AC-ASE-980.1 onward, TEST-ASE-980 to 990, ADR-1229 to 1233.
New decisions superseding exclusions: ADR-1229 (supersedes ADR-0493 for the format set), ADR-1231 (supersedes ADR-0481), ADR-1230 (replaces the unnumbered PD-FMT-08 exclusion), ADR-1232 (new option), ADR-1233 (SVG options).

## Verification summary

| Audit row | Finding (sources read 2026-12-12) | Result |
|---|---|---|
| F05 FLI/FLC export | `fli_format.cpp` has `FILE_SUPPORT_SAVE`; encoder (pixel-editor/flic `encoder.cpp`) always writes an FLC header | specified: `formats/modern-formats.md` §5, REQ-ASE-984 |
| F06 SVG import | `svg_format.cpp` `onLoad` returns false | Not an pixel editor feature (https://github.com/pixel-editor/pixel-editor/blob/main/src/app/file/svg_format.cpp); SVG export options specified (ADR-1233, REQ-ASE-985) |
| F07 QOI | `qoi_format.cpp` load and save; release notes 1.3-rc1 | specified: §2, REQ-ASE-980 |
| F08 WebP | `webp_format.cpp`, `webp_options.h`; release notes 1.3-rc3, 1.3-rc5, 1.3.9 | specified: §3, REQ-ASE-981, 982; lossy encoder waits on WG-6836-d1-1 |
| F09 CSS | `css_format.cpp` save only; not in release notes | specified: §4, REQ-ASE-983 (export only; pixel editor has no CSS import) |
| F14 Export for Twitter | docs page names the option only; effect read in `gif_format.cpp`, `png_format.cpp`, `export_file_window.cpp` | specified: §7, REQ-ASE-986 |
| F20 power-of-two sheet | release notes 1.3.18-beta2 (CLI `--power-of-two-size`) and 1.3.18 (UI); `doc_exporter.cpp` rounds with `nextPowerOf2` | specified: `sheets/index.md` §2.9, REQ-ASE-987 |
| F24 `--noinapp` | CLI page: no Steam connection, no "in game", no playtime; 1.3.5; 1.3.15.5 `-batch` same effect | specified as accepted no-op: ADR-1231, REQ-ASE-988 |

## Owner decisions (decided 2026-12-12, owner: as recommended)

### Owner question WG-6836-d1-1: which encoder writes lossy WebP

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

The spec specifies the lossy WebP type (`WebpKind::Lossy`, quality 0 to 100, preset) as pixel editor has it. The platform baseline pins pure-Rust codecs only, and the product JPEG codec is not a pinned crate either. A lossless WebP encoder and a WebP decoder (VP8, VP8L, animation) are within that baseline and need no decision. A lossy (VP8) encoder is a large piece of codec work, or a native dependency.

- Option A: write the VP8 lossy encoder in Noema (emitted Rust), deterministic, pure; the largest piece of work; keeps one toolchain and the wasm32 build.
- Option B: a pinned third-party crate or the C library libwebp (also the conformance reference); adds a native dependency to the core (against the "no I/O, pure codec" boundary of `formats/index.md`) and a supply-chain and wasm32 build question, which is a security-and-platform decision.
- Option C: lossy export refused with a named error until A or B lands; this is an exclusion and is not acceptable under the owner rule, listed for completeness.
- Recommendation: A, with the lossy criteria of AC-ASE-982.2 (PSNR of at least 40 dB at quality 100, exact alpha) as the acceptance bar.
- Waiting on it: the implementation of `WebpKind::Lossy` only. Every criterion (AC-ASE-981.1 to 982.4) holds for every option, because they compare decoded pixels and container fields and not bytes, so nothing in the spec changes with the answer.

No other item of this slot touches a stored byte format of the project, an MCP tool name, a CLI flag that the spec already marks stable, or security.

## Reversible decisions taken

1. **Format options travel in `ExportOptions`.** New fields `pixel_scale`, `css_gutter`, `css_with_variables`, `css_generate_html`, `webp`, `for_twitter`, all optional with defaults, are additive to a command payload (`formats/types.md` §2). Recommendation taken: additive payload fields. The CLI gets no new flag for them, as the pixel editor's CLI has none; `--save-as` uses the defaults. Option names for the MCP payload follow the field names.
2. **Format options are session-remembered, not stored.** The export dialog keeps the values per format in the remembered export options of `SessionState`; there is no new preference key and no stored byte.
3. **QOI channel choice** is by pixel (4 channels when any alpha is below 255), where pixel editor decides from the layer structure. Reason: a deterministic rule that depends only on the exported pixels.
4. **QOI export of Indexed and Grayscale** writes composite colours, as the TGA rule does, where PCX, GIF and FLI refuse non-indexed sprites. Reason: QOI is a colour format, and no quantisation is needed.
5. **CSS translucent colours** are written with a valid CSS alpha (`a / 255`, six decimals); pixel editor writes the raw 0 to 255 integer, which a browser clamps to opaque. The golden comparison with pixel editor (AC-ASE-983.1) uses alpha 0 or 255 only.
6. **CSS HTML helper** names the CSS file by its file name only and escapes it, where pixel editor writes the full path. The second file is written in the same `cmd:export.write` request.
7. **CSS gutter** is exposed as `css_gutter` (default 0), because the pixel editor's code supports it while its dialog does not.
8. **WebP delays above 65,535 ms** are clamped with a warning (like GIF), not refused. WebP import ignores the loop count, as the pixel editor's loader does.
9. **Lossless WebP** writes RGB 0 under alpha 0 (libwebp's `exact` off, which pixel editor leaves off).
10. **FLC export**: non-Indexed sprites are refused with `err:sprite.export_colour_mode_unsupported` (the GIF and PCX precedent, ADR-0492), where pixel editor converts. Packet choice of the encoder is Eidovra's (criteria compare decoded frames). Both `Fli` and `Flc` write an FLC file, as the pixel editor's encoder does.
11. **SVG export** adopts the pixel editor's greedy rectangle merge and a pixel scale (ADR-1233); the document layout of `other-formats.md` §6 stays.
12. **Export for Twitter** on an output other than Png and Gif is refused (`err:sprite.export_option_unsupported`) instead of ignored.
13. **Power-of-two sheet** for `Packed` sets the atlas `pot`, so EXP's size search picks the sides, where pixel editor rounds the bounding box.
14. **`--noinapp`** is accepted in any position, with no effect and exit code 0, and logs one line under `--verbose`. `--batch` has the same effect. `--power-of-two-size` is added with the pixel editor's own name; both names are the pixel editor's, so no new name is invented.

## Not closed

- the pixel editor's FLI import merges identical frames and keeps a palette per frame, and caps the size at 10,000; the import rules of `other-formats.md` §5 (provisional until VER compares with pixel editor) are not changed by this slot.
- The coordinator edits: `docs/pixel-editor-coverage.md` sections 7 to 9 (the exclusion list rows for `--noinapp`, Export for Twitter, QOI/WebP/CSS and FLI/FLC export/SVG import are now closed or not exclusions), the generated `spec/decisions/README.md` and `spec/traceability/registry.json`, and the requirement counts of `implementation/dependency-graph.md` (WP-25 requirements 44 to 53 and gate tests 45 to 54, WP-26 25 to 26 and 25 to 26, WP-43 34 to 35 and 36 to 37, total 2069 to 2080), which will conflict when several slots add requirements.


---

## Slot d2

### Ledger of WG-6836, slot d2: scripting, extensions, custom formats, themes, language packs

Slot d2 closes the audit rows M18, F10, F23, F27, F28, F29 and F30 of `docs/pixel-editor-coverage.md`. Numbers used: REQ-ASE-1000 to 1039, AC-ASE-1000.n to 1039.n, TEST-ASE-1000 to 1039, ADR-1237 to ADR-1244.
Files: `spec/editor/pixel-editor/parity-gaps/scripting.md` (REQ-ASE-1000 to 1019) and `spec/editor/pixel-editor/parity-gaps/extensions.md` (REQ-ASE-1020 to 1039).

pixel editor sources read on 2026-12-12: https://www.pixel-editor.org/api/ (index of objects), the API repository pages raw.githubusercontent.com/pixel-editor/api/main/api/{app,sprite,layer,cel,image,dialog,plugin,timer,events,websocket,palette,selection,tileset,color,range,site,editor,tag,slice,frame,properties,graphicscontext,brush,app_command,app_fs,app_os,app_clipboard,app_theme,app_preferences,json}.md,
https://www.pixel-editor.org/docs/scripting/, /docs/extensions/, /docs/extensions/{themes,languages,palettes,dithering-matrices,keys}/, /docs/cli/ and https://www.pixel-editor.org/release-notes/.
Things the pages do not state are recorded in the spec as Eidovra decisions.

## 1. Owner decisions (decided 2026-12-12, owner: as recommended; hard to reverse: security, public interface)

The owner decided every item below as recommended on 2026-12-12. The specification states each decided choice as a rule; the options stay here as the record.

### Owner question WG-6836-d2-1: the scripting engine and language

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

pixel editor scripts are Lua 5.4 programs. The product must cover the whole pixel editor scripting surface (owner rule of 2026-12-12), so the choice is how scripts execute.

| Option | Meaning | For | Against |
|---|---|---|---|
| A | Lua 5.4 binding: the reference C Lua linked into the application (a Rust binding crate) | pixel editor scripts run unchanged; smallest surface to write | native code runs in the host process; the sandbox is only what the binding removes from the Lua standard library; not available in the browser build without a separate wasm build of C Lua |
| B | A Lua-compatible engine written in Rust and embedded | memory safety; builds for native and browser from one source; can be capped exactly | the compatibility with Lua 5.4 must be proven (a conformance suite); largest implementation |
| C | Lua 5.4 compiled to WebAssembly and hosted by a wasm runtime, host functions exposed as imports | pixel editor scripts run unchanged; the sandbox is the wasm sandbox (no ambient file, network or process access, fuel and memory limits); same artifact on native and browser | needs a wasm runtime in the native build (a dependency the technology baseline does not list yet); call overhead across the boundary |
| D | WebAssembly modules in any language, no Lua | strongest sandbox, language-neutral | no pixel editor script runs; fails the parity rule for scripts |
| E | SDK only (the state before this ledger) | nothing to build | no in-application scripts, no Scripts menu, no `--script`; fails the parity rule |

Recommendation: C. It is the only option that gives the pixel editor's script compatibility and a sandbox that does not depend on removing library functions one by one, and it works in the browser build. A is the fallback if a wasm runtime is refused; E conflicts with the owner rule.
Waits on it: REQ-ASE-1001 (the engine behind `cmd:script.run`), REQ-ASE-1016 (`--shell`), REQ-ASE-1017 (engine availability), REQ-ASE-1013 (plugin lifecycle code), REQ-ASE-1033 (handler code of custom file formats).
What holds for every option and is specified: the host session, the activation and its transaction, the error codes, the API surface (names and effects), the mapping to commands, the Scripts menu, the folder, the CLI flags and exit codes. `err:script.engine_unavailable` is the outcome when no engine exists (option E), so a build under any option conforms to the text.

### Owner question WG-6836-d2-2: the permission model for scripts

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

pixel editor asks the user before a script uses `io.popen`, `io.lines`, `io.input` and `io.output` (release 1.3.7) and fixed a case where one script inherited another's access (1.3.17); the pages do not describe the prompts further.

| Option | Meaning | For | Against |
|---|---|---|---|
| P0 | None: a script holds the rights of the actor that started it | simplest; what the audit row assumes | a downloaded extension has the full authority of the user, including files and network |
| P1 | Per-script capability grants, declared in the script header or the extension manifest, granted at install and stored; a script without a grant is refused | auditable; fits the capability model of `security/capabilities.md` (`Capability`, `CapabilityGrant`) | needs a manifest field, an install-time consent screen, and a rule for loose script files |
| P2 | Prompt on first use of each capability class (files outside the sandbox, network, processes), remembered per script, revocable | familiar from pixel editor; no manifest needed | prompts in headless runs have no one to answer; needs a default for `--batch` |
| P3 | P1 for extensions and P2 for loose files; in headless runs only grants given on the command line | covers both sources | two mechanisms |

Recommendation: P3, with every capability denied by default in headless runs unless the run passes it explicitly.
Waits on it: REQ-ASE-1003 (the order of checks and the code `err:script.permission_denied` are specified; which capabilities exist and how they are granted is open), REQ-ASE-1014, REQ-ASE-1035.
Holds for every option: a script never holds more authority than the actor that started it (REQ-ASE-1003), every refused call raises a script error with `err:script.permission_denied` and `details.capability`, and a refusal changes no state.

### Owner question WG-6836-d2-3: what a script may touch

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

| Surface | Question | Options | Recommendation |
|---|---|---|---|
| Files | outside the project sandbox (`filesystem-scope.md`) | none; the scripts folder and the project only; any path the user's grants allow; any path | the scripts folder, the extension's own folder and files the user picked in a dialog (`app.fs` and `io` limited to them); any other path needs a grant |
| Network | `WebSocket` | none; grant per host; any | grant per host name, none in headless runs |
| Processes | `os.execute`, `io.popen` | none; grant; any | none (not offered to scripts; the one place where parity is deliberately not met would need an owner decision; this question asks for it) |
| Other documents | a script reads or edits documents it did not start in | only the active document; any open document of the project | any open document of the project (the pixel editor's `app.sprites`) |
| Command registry | which `cmd:` a script may issue through `app.command` and the object API | all that the actor may; all except `permission.*`, `agent.*`, `project.*` and host-only commands; a fixed list | all except `permission.*`, `agent.*` and host-only commands; the actor's own grants still apply |
| Resources | run time, memory, command count, output | limits with owner-set numbers; none | limits (numbers in REQ-ASE-1019 are the starting values and are reversible) |

Waits on it: REQ-ASE-1007 (the set of commands `app.command` may run is the table of section 5.3 minus the answer here), REQ-ASE-1014, REQ-ASE-1019.

### Owner question WG-6836-d2-4: the extension package format, trust and updates

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

pixel editor packages are ZIP archives named `.pixel-editor-extension` with a `package.json` (page: docs/extensions). The product needs a package container for code and data.

| Option | Meaning | For | Against |
|---|---|---|---|
| K1 | the pixel editor's format byte for byte: ZIP with `package.json` (name, displayName, publisher, version, description, categories, contributes) | existing extensions install unchanged | ZIP parsing in the trust path (path traversal, bombs) and the `package.json` fields are only partly documented |
| K2 | An Eidovra container (a single-file archive with a manifest in the stored encoding of `persistence/`) | one format with its own digest and limits | no existing extension installs |
| K3 | K1 as the import format and K2 as the stored format: an installed extension is the K2 form, produced by validating a K1 package | compatibility and a controlled stored form | two formats |

Trust: install from a local file only; or a signed package (publisher key); or a catalogue. Recommendation: K3, install from a local file only in version 1, no signing (pixel editor has none), and every package recorded with its SHA-256 and source path in the extension store. Updates: install over the same id with a higher version replaces; equal or lower is refused (REQ-ASE-1038).
Stored form and placement: the specification places installed extensions in a user-level store beside the scripts folder, never in a project or document (so a shared project installs nothing on a recipient); the stored encoding of that store is part of this question and is persisted state that is hard to reverse.
Waits on it: REQ-ASE-1038 (the container and its decoder), REQ-ASE-1021 (the decode step before the logical manifest is validated), the stored encoding of the extension store (`extensions.md` §3.1). The logical manifest of REQ-ASE-1020 and every data schema are specified and hold for each option.

### Owner question WG-6836-d2-5: the public API names and versioning

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

The script API is a public interface. The spec lists the pixel editor objects, properties and functions as the vocabulary and maps each to commands and queries; what is exposed to the script language is the owner's choice.

| Option | Meaning | For | Against |
|---|---|---|---|
| N1 | pixel editor names exactly (`sprite:newLayer()`, `app.command.NewLayer`) with `app.apiVersion` equal to a stated pixel editor API level | scripts unchanged | the names are frozen once published; the pixel editor's quirks (deprecated aliases `activeSprite` and others) become ours |
| N2 | Eidovra names, with no compatibility layer | a cleaner surface | no pixel editor script runs |
| N3 | N1 as a compatibility module plus an Eidovra-native module over the same bindings | scripts unchanged now, a clean surface later | two surfaces to keep stable |

Recommendation: N1 for version 1 (the owner rule), the deprecated aliases omitted unless a script corpus needs them, `app.apiVersion` fixed by the owner when the surface is frozen.
Waits on it: the exact value of `app.apiVersion` and the stability promise (REQ-ASE-1017); the tables of §5 of `scripting.md` hold for N1 and N3 and define the semantics of the binding for N2.

### Owner question WG-6836-d2-6: exposure of script and extension commands to agent sessions and the SDK

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

`cmd:script.run` runs code and `cmd:extension.install` adds code to the application. `mcp/tool-generation.md` generates a tool for every command not listed as host-only.

| Option | Meaning |
|---|---|
| X1 | Host-only, like `autosave.probe`: no CLI actor, no SDK actor and no agent session can run `script.run` or install an extension (only the user, from the UI) |
| X2 | Ordinary commands of namespace `script` and `extension`, available to actors with `write.script` and `write.extension`; agents hold neither unless granted |
| X3 | X2 for the CLI and SDK actors (the CLI flags need it) and X1 for agent sessions |

Recommendation: X3. The CLI flag `--script` of REQ-ASE-1015 needs the `cli` actor to run scripts, and an agent must not run or install code unless a user grants it. Until the owner answers, the specification follows X3 by the existing rules: agent sessions hold no `write.script` or `write.extension` unless a user grants it (the tool list is filtered by grants, `mcp/tool-generation.md` §3), `cli` and `sdk` hold the Human base rights, and the two folder-reveal commands are host-only (`mcp/tool-generation.md` §8).
Waits on it: the Surfaces lines of the commands of both files, `mcp/tool-generation.md` §8.

### Owner question WG-6836-d2-7: fonts in theme packages

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

REQ-DS-002 says the application renders all UI text with the four bundled font files and no other font data. pixel editor themes can name fonts. Options: F1 a theme may only choose among the bundled fonts (recommended, the specification as it stands); F2 a package may carry font files, which relaxes REQ-DS-002 and puts font parsing (a native-code attack surface) in the trust path.
Waits on it: `ThemeContribution.fonts` (REQ-ASE-1025) is specified as F1.

## 2. Reversible decisions taken

| # | Decision | Where |
|---|---|---|
| R1 | One script activation (the main chunk, one event handler call, one timer tick, one dialog callback, one plugin command) changes each document through exactly one history entry; an activation that fails changes no document | REQ-ASE-1001, 1002; ADR-1238 |
| R2 | The script session works on a draft of the state; the activation commits per changed document as one `cmd:txn.apply`; the limit of 4096 commands of a transaction applies (`err:script.too_many_commands`); raising it is an ARCH request, not a script rule | REQ-ASE-1001 |
| R3 | Session-state commands (tool, colours, clipboard, viewport, preferences) are applied at once and are not rolled back by a failed activation | REQ-ASE-1002 |
| R4 | `app.transaction(label, fn)` inside an activation names the entry and rolls back to its start when `fn` raises; nested calls join the outer one | REQ-ASE-1001 |
| R5 | A script never holds more authority than the actor that started it | REQ-ASE-1003 |
| R6 | Scripts folder: the `scripts` directory of the user content store; File > Scripts submenu lists `.lua` files and subfolders (as submenus), Open Scripts Folder reveals it (native), Rescan Scripts Folder rereads it. Rescan is not on the fetched Scripts page; the entry is an Eidovra decision | REQ-ASE-1004 |
| R7 | `--script` and `--script-param` repeat; params are run-wide; a repeated name keeps the last value; scripts run in the order given, after the project is opened | REQ-ASE-1005, 1015 |
| R8 | CLI exit codes of a script run: 0 ok; 1 script not found or usage; 2 script raised an error or a command inside returned a typed error; 4 file I/O error of a script; 5 interrupted; 6 permission denied; 8 internal | REQ-ASE-1015 |
| R9 | `--shell` reads one chunk per line group from standard input; each chunk is one activation; an error prints and the session continues; end of input exits 0 | REQ-ASE-1016 |
| R10 | `app.command` is a closed table of pixel editor command names mapped to commands; an unknown name is `err:script.unknown_command` | REQ-ASE-1007 |
| R11 | Pixel writes of scripts go through the new `cmd:cel.write_image` | REQ-ASE-1009 |
| R12 | Script events are derived by the host from the commands applied (the domain events of ARCH have no sprite events), by the table of `scripting.md` §5.8; handlers run after the commit of the activation or user command that caused them | REQ-ASE-1012 |
| R13 | Extension ids are `publisher/name`; content kinds are themes, languages, palettes, dithering matrices, key sets (data) and scripts, file formats (code) | REQ-ASE-1020 |
| R14 | A package with any invalid content is refused whole; data-only content never runs code; installing a package with code content waits for owner questions 1 to 4 and returns `err:extension.code_unavailable` where no engine exists | REQ-ASE-1021, 1024 |
| R15 | A custom theme is a base theme (`Dark` or `Light`) plus colour, icon-palette, stroke, radius and metric overrides; no font files (owner question 7); contrast below INV-DS-001 yields warnings, not a refusal | REQ-ASE-1025, 1026 |
| R16 | A language pack maps string keys (`ui:` ids and text-table rows) to templates; missing keys fall back to English; placeholders must match; plural rule from a closed set | REQ-ASE-1027, 1028 |
| R17 | A palette contribution is a palette file the RAS importer reads; the extension palette id is `extension-id/palette-id` | REQ-ASE-1029 |
| R18 | A dithering matrix is a grid of 1 to 16 columns and rows of thresholds 0 to 255 (a PNG form is read as a grayscale image); ordered dithering runs on its rank matrix, so a Bayer-shaped matrix gives the Bayer result; RAS gains `DitherMode::OrderedMatrix` | REQ-ASE-1030 |
| R19 | A key set is a `Keymap` layered between the default table and the user records of `shortcuts/index.md` §2.3 | REQ-ASE-1031 |
| R20 | A custom file format registers extensions that no built-in format uses; detection is by extension, last in the order of the built-in detectors | REQ-ASE-1032 |
| R21 | Limits: 256 installed extensions, 64 MiB per package, 4 MiB per script source, 16 MiB per data contribution | REQ-ASE-1036 |
| R22 | Uninstalling keeps documents and stored extension properties; references to removed content degrade as stated | REQ-ASE-1037 |
| R23 | The two folder-reveal commands `script.open_folder` and `extension.open_folder` are host-only (capability `host.user`) | `mcp/tool-generation.md` §8, `automation/cli.md` §4.7 |
| R24 | Documents are never changed by installing, enabling, disabling or uninstalling an extension; no extension code or content is embedded in a project | REQ-ASE-1021, 1037 |
| R25 | Dispatch of custom file formats is by extension; the load handler's sprite is the document's first state with empty history; a handler gets bytes in and bytes out and no other file | REQ-ASE-1033 |
| R26 | Script writes into extension property namespaces: an extension's scripts write their own and the user namespace, loose scripts write any, all scripts read any | REQ-ASE-1034 |

## 3. Items not closed

None is left open for lack of an pixel editor page. Parity of byte-level script semantics (Lua standard library behaviour, for example `os.rename`, `string.format` details) depends on owner question 1 and is covered by the conformance AC of REQ-ASE-1017, not by a table.


---

## Slot e

### Ledger WG-6836-e: action modifiers, colour profiles, menu mnemonics, APNG and the sweep

Numbers: REQ-ASE-1040 to 1079, AC-ASE-1040.n to 1079.n, TEST-ASE-1040 to 1079, ADR-1245 to ADR-1252.

## Owner decisions (decided 2026-12-12, owner: as recommended)

### WG-6836-e-1: where the bytes of an ICC profile are stored (hard to reverse: persisted state and file bytes)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- Option A: not stored. An ICC profile lives in the open document only; a save writes `0x2007` type 0 with warning `IccProfileDropped` (today's behaviour).
- Option B: a reserved sprite key `eidovra.colour_profile.icc` (Blob) holds the bytes; the `.pixel-editor` `0x2007` chunk of type 2 round-trips them; PNG `iCCP` is written from them.
- Option C: B plus a project-level profile library shared by sprites.
- Recommendation: B (pixel editor keeps the bytes in the file; the cost is one reserved key and a Blob property type check).
- Waits: AC-ASE-1054.3, the stored-form clauses of `parity-gaps/colour-management.md` section 2, `formats/ase-chunks.md` rows 0x2007 and `eidovra.colour_profile`, REQ-ASE-609 clause on ICC, `formats/types.md` mapping row. Everything else specified holds for every option.

### WG-6836-e-2: a colour-management library for lookup-table profiles (security and supply chain: new dependency)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- Option A: no library; the in-tree matrix and tone-curve evaluator only (what the pixel editor's Skia path evaluates in practice); lookup-table, Lab and CMYK profiles are kept, assigned and shown by name, and conversion to or from them changes no pixel (warning `ProfileNotEvaluable`).
- Option B: vendor a colour-management library (for example a CMM) to evaluate lookup-table profiles; costs a pinned dependency with audit.
- Recommendation: A.
- Waits: nothing; section 3 of `colour-management.md` is complete under A. B would add an evaluator class and its tolerance.


### WG-6836-e-3: the byte layout of selection files (hard to reverse: a file format the project writes)

**Decided 2026-12-12: owner: as recommended.** The recommendation below is the decision; the spec states it as a rule.

- Option A: exactly the pixel editor's `.msk` (Animator Pro mask: 64-byte header, one-bit block), so files interchange; the old 8,000-byte Animator format is read.
- Option B: an Eidovra format (a one-bit PNG of the mask) with import of the pixel editor layout.
- Recommendation: A.
- Waits: AC-ASE-1074.2 only (the byte layout); commands, query, errors and AC-ASE-1074.1 hold for both.

## Reversible decisions taken

### Item 1: freehand and shape action modifiers (`parity-gaps/action-modifiers.md`, ADR-1245 to ADR-1247)

1. The freehand straight line applies to Pencil, Eraser, Spray, Contour, Blur and Jumble (pixel editor: freehand controller with a paint ink). Source: `data/gui.xml`, `editor.cpp` (`startStraightLineWithFreehandTool`).
2. A Shift press without a last point is an ordinary stroke (pixel editor: the press is a plain stroke). Shift with Ctrl and no last point is also plain and never the temporary Move (the rule of ADR-1194 that a chord with Shift is never a switch).
3. Shift and Ctrl at the press give one two-sample segment that follows the pointer through the drag; Shift alone gives the segment to the press cell and then a freehand continuation. Source: `LineFreehandController` of `controllers.h`.
4. The angle snap is the pixel editor's five directions with thresholds 18, 36, 54 and 72 degrees (source `controllers.h`), replacing the multiple-of-45 rule of the Line tool; Gradient uses it too (its intertwine snaps by angle).
5. Square Aspect takes the smaller extent (source), replacing the larger-extent rule.
6. The last drawing point is boundary state per document with undo and redo tracking; cleared on a tiled-mode change instead of shifting by the main-tile move.
7. `editor.preview_straight_line` defaults to on (pixel editor `data/pref.xml`); the audit and the earlier spec had off.
8. The payload carries cell centres only when a modifier was effective in the gesture; otherwise the continuous positions of before, so no golden changes.
9. Alt rotation: the angle is the absolute `atan2` of the pointer from the pivot (source); the symmetric-about-pivot shape after a rotation is the source's behaviour; the session option `shape_rotation` is the starting angle and is not written back.
10. A rotated marquee is a polygon selection built from the outline of the drawing shape (no new command); an ellipse polygon is capped at 10,000 vertices by the `select_polygon` limit.
11. The five selection tools (not three) now take the exact-chord rule of ADR-1194: the Elliptical Marquee and Polygonal Lasso of ADR-1181 were missed there. AC counts changed (5 tools, 320 cases; 22 other tools, 704 cases).
12. Rebinding of these modifiers waits on the existing owner question WG-6836-a2-1.

### Item 2: colour profiles (`parity-gaps/colour-management.md`, ADR-1248)

1. The six pixel editor colour preferences with pixel editor defaults (management on, working sRGB, embedded, assign, monitor), replacing `color.colour_management` default off.
2. Convert also converts tile images (pixel editor skips them); gamma-to-gamma rounds once.
3. A convert involving a non-evaluable profile assigns it with warning `ProfileNotEvaluable` (the pixel editor's behaviour); `err:sprite.profile_conversion_unsupported` removed.
4. History labels "Assign Color Profile" and "Convert Color Profile".
5. cHRM synthesises a deterministic minimal v2.4 matrix profile named `PNG cHRM`; gAMA alone gives sRGB with gamma 65536/g.
6. The host port gains `host.colour_profiles`, `host.colour_profile_bytes`, `host.display_profile`; the browser host returns none and `monitor` falls back to sRGB.
7. Invalid embedded profiles in files are dropped with warning `IccProfileInvalid`, never an open failure.

### Item 3: menu mnemonics (`parity-gaps/menu-mnemonics.md`, ADR-1249)

1. Letters are derived by a pure first-free-letter rule, pinned to the pixel editor's letters where the menu exists there (File F, Edit E, View V, Layer L, Select t, Sprite S, Help H; New N, Open O); the other ten Eidovra menus get distinct pinned letters.
2. Browser profile: mnemonics only after F10 or a bar click (Alt chords belong to the browser).

### Item 4: APNG

No change to behaviour. APNG is not an pixel editor feature (source tree, docs pages, release notes, open issues 246 and 5472), so the earlier "excluded" wording became "Not an pixel editor feature" with evidence; Eidovra's APNG export stays as an extra.

### Item 5: sweep (`parity-gaps/view-frame-mask-gaps.md`, ADR-1250, ADR-1251, `tools/fill-gradient-effects.md`)

1. Blur and Jumble now work on Indexed sprites (the pixel editor's Indexed ink forms): Blur averages palette colours, blends, maps to the nearest entry by the Q12 OKLab rule (alpha under 128 gives the transparent index); Jumble copies the neighbour's index.
2. Frame navigation by tag, Go to Frame, Duplicate View and Full Screen Preview are specified as pure target choices and UI behaviours over existing commands; chords `,` `.` `Alt+G` `F8`.
3. `.msk` load reads the origin as signed (pixel editor reads it unsigned), and a selection wider than 9,999 is refused at save (pixel editor writes a file it cannot read).
4. The debugger is specified as a state table over the scripting engine of owner question WG-6836-d2-1.
5. Same ink: a boolean session flag `tools.share_ink` (default off); other-layers opacity values `view.other_layers_opacity` and `view.preview_other_layers_opacity` (0..=255, default 255); new query `qry:palette.used_entries`; chords Up, Down, Shift+Z, Shift+F7, `,`, `.`, Alt+G, F8.
6. Not closed: the pixel editor playback modes (Play All, Play Subtags, loop of the tag at the playhead). the pixel editor's `doc::Playback` is a nested-tag state machine of about 600 lines; Eidovra plays an explicit scope. This is audit row X75 (Partly) and must become its own task.

