# Requests of uia, phase B (WG-6849)

| Id | For | Request |
|---|---|---|
| R-b-01 | uib or integrator | `frontend/mockups/index.md`: add a section for `three-d.svg`, list the callout file `callouts-technical-workspaces.md`, and update the count in AC-UI-780.1 (thirteen workspaces drawn by this slice plus the others). The phase A `x-` files of uia no longer exist. |
| R-b-02 | uib | `panels/gen-lighting.md` and `panels/gen-material-channels.md` still list the generic rectangle 1580, 56, 340, 600; set their home rectangles from `preset(material_lighting)` and add the `Panel:` context line. |
| R-b-03 | decisions agent (contracts) | `ProjectionFamily::Perspective`: field names and units for field of view, near and far; a pure query for the perspective projection line (today only `qry:camera.iso_projection` exists); `cmd:camera.preset_create` payload must carry the perspective kind. `panels/gen-camera-presets.md` and `workspaces/three-d.md` assume a preset kind named Perspective. |
| R-b-04 | arch or anim owner | Older panel files (`skeleton-hierarchy`, `ik-targets`, `joint-constraints`, `skin-weights`, `animation-timeline`, `animation-curves`, `animation-layers`, `animation-states`) need a text table per CL-P-07 and a `Keymap context: Panel:<id>` line. |
| R-b-05 | integrator | Shared files edited by uia: `application-shell/workspaces-presets.md` (trees of procedural_synthesis, skeletal_rigging, animation, three_d), `implementation/work-packages-4.md` (WP-62 lists), `implementation/dependency-graph.md` (WP-62 row and total). Re-apply if another branch touched the same lines. |
| R-b-06 | arch | `ui:panel.jobs` is now a tab of the procedural lower right group; the registry row says bottom, which stays valid as a default side. |
| R-b-07 | arch | The animation timeline group is 120 high at 1366x768 and 1024x640 (floor rule); consider a "maximize group" gesture to read the dope sheet at those sizes. |
