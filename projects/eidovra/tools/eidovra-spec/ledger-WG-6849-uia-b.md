# Ledger WG-6849, uia phase B (technical workspaces)

Branch `wg-6849-uia-b`. Phase A ledger: `ledger-WG-6849-uia.md`. Requests: `requests-WG-6849-uia-b.md`.

## 1. Decisions

| Id | Decision | Reason |
|---|---|---|
| D-uia-b-01 | `preset(procedural_synthesis)` changed: generator group 300 (was 260), first right group 520 (was 600), tabs `gen_shader_editor`, `gen_bake`, `gen_graph_inspector`, `jobs` added; the node library is a drawer of `ui:panel.generator_graph`, not a panel | One panel id per concept; viewport at 1366x768 stays 359 high |
| D-uia-b-02 | `preset(skeletal_rigging)` sizes unchanged; tabs `anim_constraints` (left lower) and `anim_weight_paint`, `anim_mesh`, `anim_outfits` (right lower) added | Tabs share a group, no rectangle moves |
| D-uia-b-03 | `preset(animation)` sizes unchanged; tabs `anim_audio`, `anim_timelapse` (timeline group), `anim_motion_paths`, `anim_paint` (first right group), `anim_bake` (lower right group) added | Same |
| D-uia-b-04 | `preset(three_d)` gains `gen_model_import` as a tab of the scene group | Import is the first task of the workspace |
| D-uia-b-05 | `preset(pixel_edit)` unchanged; expansion panels open as tabs or floating (REQ-UI-900, 901) | REQ-UI-2203 freezes its seven panels |
| D-uia-b-06 | Perspective is a camera preset kind and a camera projection family in the camera presets panel; the free view's perspective toggle stays session state (REQ-UI-971) | Owner decision 2026-12-12 |
| D-uia-b-07 | Five mockups merged under their workspace names, `three-d.svg` new, phase A `x-` files of uia removed, notes in `mockups/callouts-technical-workspaces.md` | Phase B merge step |
| D-uia-b-08 | Every slice panel of the five workspaces has a text table with the six states, a `Panel:<id>` keymap context line and its home rectangle at three sizes | Checklist CL-P-07, CL-P-04 |

## 2. New requirements (block 900 to 1099 of uia)

| Block | REQ ids |
|---|---|
| Drawing | 900, 901 |
| Animation | 910, 911, 912 |
| Rigging | 930, 931 |
| Procedural | 950, 951, 952 |
| 3D | 970, 971, 972 |
| Cross-workspace | 990, 991 |

Work package bookkeeping: all fifteen are in WP-62 with their TEST ids; `implementation/dependency-graph.md` totals updated (WP-62 118 requirements, 106 gate tests, total 2612).

## 3. Coverage table (brief section 11, status after phase B)

| Brief bullet | Where it is specified | Frontend behaviour | Status |
|---|---|---|---|
| Drawing workspace | `workspaces/pixel-edit.md` | REQ-UI-660 to 669, 900, 901 | done |
| Animation workspace | `workspaces/animation.md`, `panels/anim-*.md` | REQ-UI-710 to 719, 910 to 912 | done |
| Rigging workspace | `workspaces/skeletal-rigging.md`, `skeletal-rigging-mesh-weights.md` | REQ-UI-700 to 709, 930, 931, 1360, 1361 | done |
| Procedural graph workspace | `workspaces/procedural-synthesis.md`, `procedural-synthesis-images.md` | REQ-UI-670 to 679, 950 to 952, 1411 | done |
| 3D workspace | `workspaces/three-d.md` | REQ-UI-970 to 972, 1412 | done |
| Context-sensitive inspectors | `application-shell/arch-workspace-system.md` section 4 | REQ-UI-2202 | arch |
| Advanced timelines, curves | `panels/anim-dopesheet.md`, `anim-graph-tools.md` | REQ-UI-1300s | done |
| Node graph editors | `panels/gen-graph-editor.md`, `gen-graph-inspector.md`, `gen-shader-editor.md` | REQ-UI-1400 to 1403 | done |
| Switching and consistency | `workspaces/consistency.md` | REQ-UI-990, 991 | done |
| Keyboard shortcuts | Keymap context line in every panel; chords of workspaces in `Workspace:<id>` | REQ-UI-2207 | done for uia panels |
| Progress and cancel | job policy `shared-rules.md`; REQ-UI-952, 972 | | done |

## 4. Not done in phase B

- Older panels used by the rigging and animation trees (`skeleton-hierarchy`, `ik-targets`, `joint-constraints`, `skin-weights`, `animation-timeline`, `animation-curves`, `animation-layers`, `animation-states`) keep their phase A form; they lack the text tables and `Panel:` context lines (request R-b-04).
- `gen-lighting` and `gen-material-channels` belong to `material_lighting` (uib).
- Golden screenshots are not stored in the repository; the mockups are the golden references.
