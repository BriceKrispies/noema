# Reference scenes

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-838 to REQ-UI-839. The reference scenes REF-01 to REF-03 and their
golden images are ART's (`rendering/art-direction/reference-scenes.md`, `reference-golden.md`; `cmd:artdir.golden_regenerate`,
`cmd:artdir.check_render`, `qry:artdir.report`). Golden regeneration is explicit and never implicit (REQ-UI-423). The
registry row `ui:panel.reference_scenes` is in `application-shell/panel-registry.md` §1.

## Reference scenes panel (`ui:panel.reference_scenes`)

Lists the reference scenes of the art direction, shows each scene's golden status (current, stale or missing), and lets the
user check a scene's render or regenerate its goldens. Regeneration overwrites the golden images, so it sits behind a
confirmation that names the scene and the views it will replace.

### Layout (px)

```
+-- Reference scenes -------------------------- [check all] [regenerate] --+ 24
| Scene     Views   Golden        Last check                               | 20
| REF-01    3       current       pass                                      | 20
| REF-02    2       stale         fail (hue drift)                          | 20
| REF-03    4       missing       not run                                   | 20
+----------------------------------------------------------------------------+
| 3 scenes · 1 stale · 1 missing                                              | 20
+----------------------------------------------------------------------------+
```

### Data source

- `qry:artdir.report` for the golden summary and the check state of each scene.
- The scene table of `rendering/art-direction/reference-scenes.md` (the scene ids and view lists) as a fixed list.

### Controls

| Control | Command |
|---|---|
| Check (per scene) | `cmd:artdir.check_render` for that scene |
| Check all | One `cmd:artdir.check_render` per scene |
| Regenerate (per scene) | `cmd:artdir.golden_regenerate` for the scene, after the confirmation of REQ-UI-839 |

### Selection

The focused scene is panel-local focus. The panel writes no selection.

### States

| State | Text |
|---|---|
| No art direction | "Set an art direction before checking reference scenes." |
| Golden missing | "No golden yet. Regenerate to create it." |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Check; Regenerate (with confirmation); Show report in art metrics (`ui:panel.art_metrics`).

### Keyboard

Listbox model; Enter runs Check on the focused scene.

### Accessibility

Each row name reads the scene, the golden status and the last check, for example "REF-02, stale golden, last check failed".

### Native and browser

Identical.

### REQ-UI-838 — Check is read and render only
- **Statement:** Check sends one `cmd:artdir.check_render` per scene and never writes a golden image.
- **Priority:** must

#### AC-UI-838.1 — Check writes no golden
- **Criterion:** Check all on three scenes sends exactly three `cmd:artdir.check_render` envelopes and no `cmd:artdir.golden_regenerate`, and the golden status of each scene is unchanged, with zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scenes(3), golden_status_before()].
do := [click("Check all")].
expect := [check_render_envelopes == 3, golden_regenerate_envelopes == 0, golden_status_after == golden_status_before, differences == 0].
```

### REQ-UI-839 — Regenerate needs confirmation
- **Statement:** Regenerate sends `cmd:artdir.golden_regenerate` only after a confirmation that names the scene and its view list; Cancel sends nothing.
- **Priority:** must

#### AC-UI-839.1 — Confirmed regeneration
- **Criterion:** Regenerate followed by Cancel sends zero envelopes; Regenerate followed by Confirm sends exactly one `cmd:artdir.golden_regenerate` for that scene.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene(), regenerate_confirmation()].
do := [click("Regenerate"), click("Cancel"), click("Regenerate"), click("Confirm")].
expect := [envelopes_after_cancel == 0, envelopes_after_confirm == 1, envelope == cmd:artdir.golden_regenerate(scene())].
```

### TEST-UI-838 — Check only
- **Verifies:** AC-UI-838.1
- **Method:** ui-interaction

### TEST-UI-839 — Regenerate confirmation
- **Verifies:** AC-UI-839.1
- **Method:** ui-interaction
