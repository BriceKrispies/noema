# Mesh, weights, constraints and outfits: extension of `ui:ws.skeletal_rigging`

Area `UI`. Index: [index.md](index.md). Identifier range REQ-UI-1360..1361. Slice WG-6849 (ANI/RIG expansion). This file extends [skeletal-rigging.md](skeletal-rigging.md): the separate `anim_mesh_weights` workspace is merged into `ui:ws.skeletal_rigging` as the modes Mesh edit and Weight paint and the tabs Bone constraints, Sprite mesh and Slots and skin sets (ADR-1509, decision D-uia-08). The tabs are merged into `preset(skeletal_rigging)`.

## 1. Purpose

Deform pixel art with a skeleton: generate and edit a sprite mesh over a cel, bind it to bones, paint weights, add bone constraints, try the result on the timeline and assign slots and skin sets. Rigid skeleton work and these tasks share `ui:ws.skeletal_rigging`; this file describes the 2D mesh, painting and outfit tasks (ADR-1307, ADR-1308).

## 2. Default panel arrangement

The tree is `preset(skeletal_rigging)` and the rectangles are those of [skeletal-rigging.md](skeletal-rigging.md) section 2; this file defines no second arrangement. The sprite mesh, weight painting, bone constraint and slot panels are tabs of its groups: `ui:panel.anim_constraints` in the left lower group with `ui:panel.ik_targets`; `ui:panel.anim_weight_paint`, `ui:panel.anim_mesh` and `ui:panel.anim_outfits` in the right lower group with `ui:panel.skin_weights`. Primary panel: `ui:panel.viewport`. Pose testing on the timeline uses the shared timeline views (`ui:control.timeline.dopesheet_view`).

## 3. Toolbar contents

- **Tool-options bar** (modes of the rigging workspace): Generate mesh (`cmd:rig.sprite_mesh_generate`), Auto weights (`cmd:skin.auto_weights`), Brush mode, Mirror, Bake (opens `ui:panel.anim_bake`).
- **Tool strip:** Select, Vertex, Edge, Weight brush, Bone rotate (session pose), Pan, Zoom.
- **Status bar:** vertex and triangle counts, validation result, brush mode.

## 4. Components

```
MeshWeightsWorkspace
├─ ToolOptionsBar
├─ ToolStrip
├─ DockArea: the groups of preset(skeletal_rigging)
└─ StatusBar
```

## 5. Event to command mapping

| Event | Command | Undo |
|---|---|---|
| Generate mesh | `cmd:rig.sprite_mesh_generate` | one entry |
| Mesh gesture release | `cmd:rig.sprite_mesh_edit` | one entry |
| Weight stroke release | `cmd:skin.paint_stroke` | one entry |
| Smooth, Mirror | `cmd:skin.smooth_all`, `cmd:skin.mirror_weights` | one entry each (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Pose test | `cmd:pose.set_bone` | none (session pose) |
| Key a bone | `cmd:key.insert` | one entry |
| Validate | `qry:rig.validate` | not applicable |

## 6. Focus and keyboard

Opening the workspace focuses the viewport. W selects the weight brush, V the vertex tool; the keys of each panel apply when it has focus. Tab moves between regions in the order of section 2.

## 7. Responsive behaviour

As `skeletal-rigging.md` section 10: at 1024×640 the second group of each dock is a 24-point rail and the diagnostics group is 120 high; 1366×768 has no collapse step.

## 8. Native and browser

Identical. Auto weights and bakes run on the job pools.

## 9. Requirements and acceptance criteria

### REQ-UI-1360 — Default arrangement is the rigging preset

- **Statement:** The workspace opens with `preset(skeletal_rigging)` and the rectangles of `skeletal-rigging.md` section 2 at 1920×1080, 1366×768 and 1024×640; the mesh, weight, constraint and slot panels are tabs of that tree.
- **Priority:** must

#### AC-UI-1360.1 — Rectangles

- **Criterion:** Each region's rectangle equals `skeletal-rigging.md` section 2 with tolerance 0 points on every edge at all three sizes, with each of the four added tabs active.
- **Verification:** ui-interaction
- **Class:** exact

### REQ-UI-1361 — Painting leaves the pose alone

- **Statement:** Weight strokes and mesh edits change the document through their commands; pose test edits change the session pose only.

- **Priority:** must

#### AC-UI-1361.1 — Session pose

- **Criterion:** After 100 `cmd:pose.set_bone` calls the history head and canonical encoding are unchanged, and one weight stroke afterwards adds exactly one history entry.
- **Verification:** integration
- **Class:** exact

### TEST-UI-1360 — Mesh and weights workspace
- **Verifies:** AC-UI-1360.1, AC-UI-1361.1
- **Method:** ui-interaction
