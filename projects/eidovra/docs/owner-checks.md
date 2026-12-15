# Owner checks

Every question below was decided under owner delegation on 2026-12-14 (WG-6948) and recorded in `spec/decisions/ADR-1643.md`; each decision is a block or prose check in the spec. Nothing is open except the manual checklist at the end.

## Decided

| Row | Decision | ADR-1643 item | Check |
|---|---|---|---|
| `8261/11` | Rules 4, 6 and 9 of colour.md section 3 apply to a field the tool does not use; only rule 2 depends on the tool. | 1 | `AC-PXL-037.6` |
| `8267/1` | An Indexed session colour is stored only with a sprite; without one err:color.sprite_required. Prose follows the table. | 2 | `AC-PXL-035.3` |
| `16008/1` | errors.md says the same: a colour is stored in the mode given, an Indexed colour needs a sprite. | 2 | `AC-PXL-1420.6` |
| `16017/1` | The condition of an error code is the When of its row in the command's decision table; the first matching row decides. | 3 | `AC-PXL-1421.1` |
| `10234/7` | The three File menu rows are requested in WG-6967; the notes now reference it and are checked against Workgraph. | 4 | `PC-C1-40` |
| `10241/7` | Same task, WG-6967. | 4 | `PC-C1-46` |
| `10256/3` | Close All has its own modal, section 3.5 of documents-and-fullscreen.md: one list of dirty documents, Discard and close all, Cancel. | 5 | `AC-PXL-932.9` |
| `10307/1` | The candidate chords are every default chord of the keymap, pressed in turn. | 6 | `AC-PXL-1120.14` |
| `16036/1` | A fill seed outside the view raster of an Override target is refused with err:draw.point_out_of_canvas; row 2 has no is_cel guard. | 7 | `AC-PXL-014.5` |
| `16306/6` | The Zoom drag rectangle is in canvas pixels; the viewport shows it at the largest DISPLAY_ZOOM_STEPS level at which it fits, centred (viewport/state.md 3.5.1). | 8 | `AC-PXL-021.7` |
| `16340/4` | Space never changes a shape angle; Alt only as Rotate Shape on the six shape tools; on other tools neither does. | 9 | `AC-PXL-032.15` |
| `16905/5` | An Eraser on a non-RGBA sprite returns err:draw.not_supported (the slice gate); the Eraser itself works in every mode. | 10 | `AC-PXL-006.13` |
| `16922/1` | cmd:draw.stroke has the effect list [] for both targets and records one history entry; the Store is the transaction layer's. | 11 | `AC-PXL-1470.1` |
| `16954/2` | The largest admitted stroke (WL-STK-MAX) raises the working set by at most 512 MiB on HW-A and HW-B and 256 MiB on HW-C-GPU. | 12 | `AC-PXL-1473.4` |
| `17193/7` | An absent usWeightClass is 400; sxHeight U/2; sCapHeight 7U/10 rounded down. | 13 | `AC-PXL-1500.11` |
| `17271/3` | Parse of the largest font and the largest text command raise the working set by at most 128 MiB (WL-TEXT-MAX). | 14 | `AC-PXL-1500.16` |
| `28129/6` | Shift gestures send a Range envelope; the stored result is one Replace of the full range. | 15 | `AC-UI-2680.3` |
| `28129/7` | Frames and cels may mix through Ctrl-click; a Shift range stays in the anchor's kind, a cross-kind Shift-click is refused with err:selection.range_not_in_list. | 15 | `AC-UI-2680.4` |
| `30856/2` | The no-layers text is removed; the States row refers to REQ-UI-2432 and err:layer.last_layer. PC-C3-16 now passes. | 16 | `AC-UI-2689.2` |
| `30863/2` | L with focus in the canvas selects the Line tool; with focus in the layer panel it flips the lock of the focused layer. | 40 | `AC-UI-2686.6` |
| `30903/3` | With no active sprite the layers panel header controls are not drawn. | 17 | `AC-UI-2690.2` |
| `31201/2` | The footer shows the index while an entry is selected; with none selected it shows no index and each swatch still has an index in its accessible name. | 18 | `AC-UI-2647.4` |
| `31506/2` | The four transport buttons are Play preview, Pause, Step back, Step forward. | 19 | `AC-UI-2695.2` |
| `35587/3` | Choosing or configuring a tool sends only session commands and changes no document or history; only a canvas gesture draws. | 21 | `AC-UI-668.5` |
| `35601/6` | [ ] change the brush diameter by one pixel, Shift by ten, clamped to 1..256. | 20 | `AC-UI-2672.1` |
| `35606/1` | Pen acceptance is device-independent, by replay of a recorded PointerSample trace; one manual check with any Windows Ink pen. | 22 | `AC-UI-2438.5` |
| `35676/1` | The tool strip is a group named "Tools" of radio-role buttons, exactly one selected, arrow keys move within the group (tools are mutually exclusive). | 23 | `AC-UI-2675.2` |
| `35676/12` | The status bar shows the message of every Degraded pen row, in matrix order, and none for Available rows. | 24 | `AC-UI-2676.1` |
| `39896/4` | With sort key Modified the rows are newest first, ties by (kind, id) ascending. | 25 | `AC-PER-141.7` |
| `39897/2` | A shared rig is listed by Asset; a shared animation library by Document and its clips by Clip. | 26 | `AC-PER-141.9` |
| `39939/4` | Clearing the template flag of a base template succeeds and variants keep following it. | 27 | `AC-PER-145.4` |
| `40223/3` | not_found when the id is unknown to the project, not_open when known but not open, not_found first (cmd:revision.revert). | 28 | `AC-PER-565.3` |
| `40237/3` | The same for cmd:branch.create. | 28 | `AC-PER-567.3` |
| `40326/2` | The same for qry:document.head. | 28 | `AC-PER-576.8` |
| `40334/2` | The same for qry:history.list; all 13 identical row pairs of the file are corrected. | 28 | `AC-PER-577.2` |
| `40641/6` | qry:dep.unused returns err:catalog.query_invalid for a limit outside 1..=512 or an after id of a kind not in kinds; a decision table is added. | 29 | `AC-PER-152.7` |
| `40721/1` | branch.merge on a non-resident head returns err:branch.not_resident. | 30 | `AC-PER-607.1` |
| `40745/7` | The merge conflict surface is a block of the Revision history panel with Edit target and Discard source. | 31 | `AC-PER-608.10` |
| `40889/1` | The core's effects are Job, Emit, Notify, Store; only Job(HashExternal) and the host request reach a file. | 32 | `AC-PER-185.2` |
| `40946/3` | Such command = every ProjectEdit command (closed by section 2.1); its Undo field may name the class but not restate its rules. | 33 | `PC-C5-1` |
| `41028/1` | The undo memory bound is proportional to the changed sub-values; budgets are those of AC-PERF-023.1 and AC-PERF-023.2. | 34 | `AC-PERF-023.3` |
| `41176/5` | The carrier value wins in its own document; the library entry applies elsewhere. | 35 | `AC-PER-672.6` |
| `41297/4` | The decoded Document is bounded by eight named DATA limits; child ObjectRef lists by MAX_ASSETS_PER_DOCUMENT and MAX_CHILDREN_PER_NODE. | 36 | `AC-PER-685.4` |
| `41594/2` | Checkout time at a 10 times larger document is within 1.25 times (WL-CHK-S, WL-CHK-L). | 37 | `AC-PER-034.12` |
| `41655/2` | A store result is attributed by its EffectId in effects_in_flight; the purpose is the dispatch key and consistency check. | 38 | `AC-PER-025.2` |
| `41997/3` | One drag is one cmd:draw.stroke, one history entry; no time coalescing; txn.apply for multi-command operations. | 39 | `AC-PER-101.4` |

## Still open

None. Every question was settled by the decision rules recorded in ADR-1643.

## Owner manual checklist

These are confirmations on real hardware. They are not acceptance criteria; the criteria replay recorded traces and run without a device.

1. Pen: draw with any Windows Ink pen in the pixel-edit workspace and confirm that pressure changes the stroke width, tilt is accepted and the eraser end erases (ADR-1643 item 22; automated acceptance is AC-UI-2438.5).
