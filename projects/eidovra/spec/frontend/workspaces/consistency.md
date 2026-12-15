# Cross-workspace consistency of the technical workspaces

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-990..991. Slice WG-6849 (agent `uia`). Shared rules: [shared-rules.md](shared-rules.md). This file states the rules that the workspaces `ui:ws.pixel_edit`, `ui:ws.animation`, `ui:ws.skeletal_rigging`, `ui:ws.procedural_synthesis` and `ui:ws.three_d` share, so that the same object, panel and key behave the same in all of them. The workspace system, catalog and inspector convention are in `application-shell/arch-workspace-system.md`; this file adds no second catalog.

## 1. What is shared

| Concern | Rule | Source |
|---|---|---|
| Switching | `cmd:workspace.activate` changes the layout only; the open document, the selection, the undo history, the playhead and the running jobs are untouched | `application-shell/commands-queries.md` |
| One panel id per concept | A panel appears once in a tree, and a view of a panel (dope sheet, graph tools, state graph, node library drawer, free and pixel view) is a control of that panel, never a second panel | `application-shell/panel-registry.md` |
| Inspector | `ui:panel.properties` is the one inspector in all five workspaces; their object sections follow the order of `arch-workspace-system.md` section 4 | `arch-workspace-system.md` |
| Keys | Chords that only one workspace needs bind in the keymap context `Workspace:<id>` and chords that only one panel needs bind in `Panel:<id>` (ADR-1515); a workspace chord never shadows a drawing chord | REQ-UI-2207 |
| Time | The timeline of `pixel_edit`, the dope sheet of `animation` and the timeline tab of `three_d` are views of one timeline | `ui:control.timeline.dopesheet_view` |
| Jobs | Every workspace follows the job policy of `shared-rules.md`; the status bar shows the job state | `shared-rules.md` |
| MCP | Every command a control sends has an MCP tool of the same operation, and every query a panel reads has a read tool | REQ-UI-2209 |

## 2. Requirements

### REQ-UI-990 — Switching workspaces changes the layout and nothing else

- **Statement:** Activating any of the five workspaces from any other keeps the open document, the selection, the history head, the playhead and every running job unchanged; only the dock tree, the tool-options bar and the menu emphasis change.
- **Priority:** must

#### AC-UI-990.1 — Twenty switches

- **Criterion:** After the 20 ordered pairs of the five workspaces are activated in turn with a document open, a 6-object selection, a playhead at 12 500 microseconds and one running job, the document canonical encoding, the selection set, the history head, the playhead and the job state are each equal to their values before the first switch.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("project with a posed model, a clip and a running job"), selection(6), playhead_us(12500)].
do := [activate_each_ordered_pair(["ws.pixel_edit", "ws.animation", "ws.skeletal_rigging", "ws.procedural_synthesis", "ws.three_d"])].
expect := [canonical_encoding_after == canonical_encoding_before, selection_after == selection_before, history_head_after == history_head_before, playhead_us_after == 12500, job_state_after == job_state_before].
```

### REQ-UI-991 — Every panel of the five trees is one registry row

- **Statement:** Every panel id in the five trees is a row of `application-shell/panel-registry.md`, appears in exactly one group of its tree, and the preset trees contain no panel for a view that is a control of another panel.
- **Priority:** must

#### AC-UI-991.1 — Registry audit

- **Criterion:** For the trees of the 5 workspaces, the count of panel ids absent from the registry is 0 and the count of ids in more than one group of one tree is 0.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(W, ["pixel_edit", "animation", "skeletal_rigging", "procedural_synthesis", "three_d"], holds(ui.tree_panels_in_registry(W) and ui.tree_panels_unique(W))).
evidence := static("panel ids of the five dock trees against the registry").
```

### TEST-UI-990 — Switching keeps state
- **Verifies:** AC-UI-990.1
- **Method:** ui-interaction

### TEST-UI-991 — Tree audit
- **Verifies:** AC-UI-991.1
- **Method:** static-analysis
