# Diagnostics (pen and host capabilities)

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-814 to REQ-UI-815. The capability matrix and the pen rows are
PLAT's (`platforms/capability-matrix.md`, rows `CAP-PLAT-PEN`, `CAP-PLAT-PEN-TILT` and `CAP-PLAT-PEN-ERASER`); the host
status reaches the UI through the `HostSnapshot` channel (`_interfaces.md` C-21, C-28 and CR-6). This panel is distinct from
`ui:panel.log`, which lists diagnostic records (`diagnostics.md` in this directory). The registry row
`ui:panel.diagnostics` is in `application-shell/panel-registry.md` §1.

## Diagnostics panel (`ui:panel.diagnostics`)

Shows the state of the three pen capabilities of the running host, so a user can see why pressure, tilt or the eraser end
is or is not working. Each row states the status, and where the status is `Degraded`, the fallback in effect. The status vocabulary is the one of `type:CapabilityState` (`Available`, `Degraded`, `Unavailable`, and `Pending` before the first frame). The panel
is read only and sends no command.

### Layout (px)

```
+-- Diagnostics: input capabilities -----------------------------------------+ 24
| Capability            Status      Fallback in effect                      | 20
| CAP-PLAT-PEN          Available   none                                    | 20
| CAP-PLAT-PEN-TILT     Degraded    tilt (0.0, 0.0) degrees                 | 20
| CAP-PLAT-PEN-ERASER   Degraded    eraser end not reported; tip paints     | 20
+--------------------------------------------------------------------------- +
| Host: native · source of the pointer binding                                       | 20
+----------------------------------------------------------------------------+
```

- The three rows are always shown, in this order, even when the host reports none of them.

### Data source

- The host status for each capability (its status and handling) and the pointer source of the host (`PointerSourceInfo`, PLAT) are read from the `HostSnapshot` the frame function receives (ADR-0026). `HostSnapshot` has no field for them at this revision; ARCH names it (DEF-ARCH-R11-931), and until then the panel reads the capability status of the snapshot field that request defines and no other path.

### Controls

None. The panel has no command. The row text is copyable.

### Selection

None. A row is panel-local focus.

### States

| State | Text |
|---|---|
| Host status not yet received | "Waiting for the host to report input capabilities." |
| Host not running | "The host is not running. Pen status is unknown." |

### Context menu

Copy row (text of the row).

### Keyboard

Listbox model; Ctrl+C copies the focused row.

### Accessibility

Each row name reads the capability, status and fallback, for example "CAP-PLAT-PEN-TILT, Degraded, tilt (0.0, 0.0) degrees".

### Native and browser

Native rows come from the native binding; the browser rows come from PointerEvent (`pressure`, `tiltX`, `tiltY`, and
`button == 5` or `pointerType` for the eraser end). A browser without the binding reports `Degraded` with the fallback of
`browser-host.md`.

### REQ-UI-814 — Three rows always shown
- **Statement:** The panel shows exactly three capability rows, `CAP-PLAT-PEN`, `CAP-PLAT-PEN-TILT` and `CAP-PLAT-PEN-ERASER`, in that order, with the status and fallback the host reports.
- **Priority:** must

#### AC-UI-814.1 — Row set
- **Criterion:** For each host report of the 27 combinations of Available, Degraded and Unavailable over the three capabilities, the panel shows three rows in the stated order with the reported status, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ui.capability_report, holds(array.len(ui.panel_rows(R)) == 3 and ui.row_capabilities(ui.panel_rows(R)) == ["CAP-PLAT-PEN", "CAP-PLAT-PEN-TILT", "CAP-PLAT-PEN-ERASER"] and ui.row_statuses(ui.panel_rows(R)) == ui.reported_statuses(R))).
evidence := exhaustive.
```

### REQ-UI-815 — Degraded fallback text
- **Statement:** A row whose status is `Degraded` shows the fallback message of the capability matrix: "Pen pressure is not available on this device; strokes use full pressure." for CAP-PLAT-PEN, "Pen tilt is not available on this device; strokes use no tilt." for CAP-PLAT-PEN-TILT and "The pen eraser end is not reported on this device; the eraser end acts as the pen tip." for CAP-PLAT-PEN-ERASER. A row whose status is not `Degraded` shows "none".
- **Priority:** must

#### AC-UI-815.1 — Fallback column
- **Criterion:** For a host reporting CAP-PLAT-PEN-TILT as Degraded, the tilt row shows the tilt fallback message; the pressure row, reported Available, shows "none"; zero differences over the 27 combinations of AC-UI-814.1.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ui.capability_report, holds(ui.row_fallbacks(ui.panel_rows(R)) == [ ( ui.status_of(R, "CAP-PLAT-PEN") == Degraded() -> "Pen pressure is not available on this device; strokes use full pressure." ; "none" ), ( ui.status_of(R, "CAP-PLAT-PEN-TILT") == Degraded() -> "Pen tilt is not available on this device; strokes use no tilt." ; "none" ), ( ui.status_of(R, "CAP-PLAT-PEN-ERASER") == Degraded() -> "The pen eraser end is not reported on this device; the eraser end acts as the pen tip." ; "none" ) ])).
evidence := exhaustive.
```

### TEST-UI-814 — Capability rows
- **Verifies:** AC-UI-814.1
- **Method:** unit

### TEST-UI-815 — Fallback text
- **Verifies:** AC-UI-815.1
- **Method:** unit
