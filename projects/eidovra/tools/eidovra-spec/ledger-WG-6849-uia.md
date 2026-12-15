# Ledger WG-6849, UI agent `uia` (phase A)

Task-ID: WG-6849. Scope: brief section 11 (professional frontend and user experience) for the drawing, animation, rigging, procedural graph and 3D workspaces. Files of this phase: `spec/frontend/conformance-WG-6849.md` (checklist), `spec/frontend/mockups/x-*.svg` and `mockups/x-index.md` (five mockups with arrangements, rectangles and callouts), this ledger, and `tools/eidovra-spec/requests-WG-6849-uia.md` (change requests to the architecture agent). Owner questions are `OQ-uia-nn`; reversible decisions are `D-uia-nn`.

## 1. Decisions taken (reversible)

| # | Decision | Recommendation taken and why |
|---|---|---|
| D-uia-01 | Drawing workspace (`pixel_edit`) keeps its tree, its 23-tool strip and its order | New non-drawing capabilities enter it only as tool-options items for the active tool, badges on layer rows, sections of Properties, tabs of existing groups, menu rows and status segments (checklist CL-W-23). Keeps traditional drawing as direct as today. |
| D-uia-02 | The effect stack, masks, clipping and source link of the active layer are sections of `Properties`, not a new panel and not a new group | One context-sensitive inspector (brief section 11) and no new group in the drawing preset. A dedicated effects panel stays possible later inside the same group. |
| D-uia-03 | Dither pattern, auto-advance and pressure curve are tool-options items shown only for tools that use them | The bar stays short for tools that do not. |
| D-uia-04 | The reference board is a floating dockable panel opened from the Window menu, absent from every default tree | Several images stay visible while drawing without taking a group. Where its data is stored is OQ-uia-07. |
| D-uia-05 | Timeline has two views in one panel (Frames and Dope sheet); the view is a panel-local value, not two panels | One time axis for cels and keys (brief section 1: frame-by-frame and advanced techniques coexist in one timeline). Graph editor stays `Animation curves`. Switching view is not history. |
| D-uia-06 | Audio, events, markers and parameter lanes are lanes of the dope sheet; motion paths are a viewport overlay plus a Path tool in the strip | No new panel; the same selection and snap rules as keys (`animation-curves.md` REQ-UI-406). |
| D-uia-07 | The state machine editor is `Animation states` (existing group); a larger view is that panel floated (existing float mechanism), not a new editor-tab type | Avoids a new tab kind in the DOC group, which holds documents only (`workspaces-presets.md` section 2.0). |
| D-uia-08 | Rigging keeps its tree; modes Mesh edit and Weight paint join Rest edit and Pose test; new tabs: Constraints (left lower), Sprite mesh and Skins and equipment (right lower) | The right lower group already has 655 points at 1920×1080. |
| D-uia-09 | Procedural synthesis changes two fixed sizes: generator group 300 (was 260) and first right group 520 (was 600); adds Node library and Graph debugger tabs | The graph needs height; the viewport at 1366×768 stays above 320 (359). No step applies at 1366×768. |
| D-uia-10 | A thirteenth built-in workspace, working name `three_d` (title "3D"), with its own tree (x-index.md section 5) | Pixel-resolution rendering, directional sets and a two-up viewport are a task of their own; geometry editing and scene composition stay as they are. Hard-to-reverse parts are in OQ-uia-02. |
| D-uia-11 | The shell menu bar gains a **3D** menu between Geometry and Rig | The menu rows are the surface of the 3D workspace (CL-X-17). Request R-uia-05. |
| D-uia-12 | Two-up and quad layouts of the Document viewport reuse the synchronized view groups of `viewport/` (REQ-UI-517); the layout is a `ui` preference, not document data | No second multi-view mechanism. |
| D-uia-13 | Identifier blocks (checklist CL-0.2): `uia` REQ-UI/AC-UI/TEST-UI 900 to 1099, `uib` 1100 to 1299, architecture 877 to 899 and 782 to 799. Sub-blocks of `uia`: 900 to 909 drawing, 910 to 929 animation, 930 to 949 rigging, 950 to 969 procedural, 970 to 989 3D, 990 to 1009 cross-workspace consistency, 1010 to 1099 panels | Free numbers checked against the whole spec on 2026-12-12 (highest used: 876). Needs the coordinator's confirmation (OQ-uia-01). |
| D-uia-14 | All new frontend text with conditions uses the text-table form of `traceability/mechanical-forms.md` section 4 | Matches the converted panels and keeps the strings checkable. |

## 2. Owner questions (hard to reverse)

| OQ | Question | Options | Recommendation |
|---|---|---|---|
| OQ-uia-01 | Who confirms the identifier blocks of D-uia-13 across `uia`, `uib`, the architecture agent and the slice agents? | (a) blocks as in D-uia-13; (b) each file takes the next free number at merge time | (a). Ids are never renumbered once merged, so the blocks avoid collisions between five parallel branches. |
| OQ-uia-02 | Adding `three_d` makes `REQ-UI-050`, `REQ-UI-651`, `INV-UI-651` and the `WorkspaceTemplate` text say "twelve" wrong, adds a key to `Preferences::builtin_layouts` and a row to `qry:workspace.list`. Add a thirteenth built-in workspace, or fold the 3D surface into geometry editing and scene composition? | (a) thirteenth workspace `three_d`; (b) fold into the two existing ones; (c) a user preset only | (a). Stored layouts are keyed by workspace id and unknown ids are dropped with a warning (`workspaces/index.md` section 9), so adding is backward compatible while removing a shipped built-in later is not. |
| OQ-uia-03 | Panel ids are persisted in stored layouts and presets (`PanelId` text). The provisional panels of section 3 get their ids in phase B. Freeze the id spelling of every panel the moment it merges? | (a) freeze at merge, rename only with a layout migration; (b) allow renames while unreleased | (a). A saved layout that names a removed id is repaired with a warning, but a silent rename loses the user's arrangement. |
| OQ-uia-04 | The layout of the Document viewport (1, 2-up, quad; which view kind per cell) is a persisted interaction contract. Where is it stored and what does `qry:viewport.*` report? | (a) a field of the viewport group in `Preferences`/`UiState`, keyed by workspace; (b) per document in the project | (a): a layout is a view of the document, not part of it, like dock layouts (`workspaces-presets.md` section 5). The viewport owner (REQ-UI-517) must state the field and its limit. |
| OQ-uia-05 | The 3D menu id and its rows become public names (command palette paths, keymap profile, MCP menu discovery). Accept the menu name "3D" and the position between Geometry and Rig? | (a) "3D" after Geometry; (b) rows added to the Geometry and Scene menus instead | (a). Menu ids are static data (ADR-0985) and a later move is a keymap migration. |
| OQ-uia-06 | Default chords of the new commands are a public contract once users save keymaps. Proposed defaults will be listed in phase B (W, E and R stay the gizmo keys of `shared-rules.md`; `K` and the bracket keys keep their animation meanings). Is phase B's list reviewed before merge? | (a) the owner reviews the list; (b) the agent decides | (a), because rebinding after release breaks saved profiles. |
| OQ-uia-07 | Where do reference boards live (floating panel contents, image set, positions, organisation)? | (a) document data (saved with the sprite, undoable edits); (b) project data shared by documents; (c) session only | (b) with a per-document pin list, so one board serves several documents and survives closing; the data model is the editing slice's (`edit-` files). The panel binds to `cmd:`/`qry:` ids that slice defines. |
| OQ-uia-08 | Timelapse recording: is it a separate recording stream with its own file, or derived from the history journal? | (a) derived from history (no extra storage; steps equal committed commands); (b) separate frame capture | (a). Playback is deterministic from the journal and cannot drift; the persistence owner confirms the journal keeps enough pixels. |

## 3. Provisional panels (no registry row yet)

Each needs a registry row (title, default side, `requires_document`, owner directory) and a panel document that meets the checklist. The slice agent that owns the data is the proposed panel author; `uia` completes or reviews in phase B.

| Provisional title | Workspace | Side | Document needed | Data owner (slice) | Notes |
|---|---|---|---|---|---|
| Constraints (bone constraint stack) | rigging | left | yes | anim/rig | stack order, per-constraint enable and weight, target pickers |
| Sprite mesh | rigging | right | yes | anim/rig | vertex tools, grid and automatic triangulation, pins; mesh edit mode |
| Skins and equipment | rigging | right | yes | anim/rig | skin sets, equipment slots and sockets, retarget section |
| Node library | procedural | left | no | gen | categories, search, custom nodes and groups, shared libraries |
| Graph debugger | procedural | right | yes | gen | intermediate outputs per node, step, run to node, breakpoint, probe values |
| Modifiers | 3D | left | yes | scene or gen | geometry modifier stack |
| Camera | 3D | right | yes | scene or gen | projection, isometric presets, camera presets |
| Pixel render | 3D | right | yes | scene or gen | resolution, palette lock, bands, dither, outline, bake target, reference layer |
| Direction sets | 3D | bottom | yes | scene or gen | 4, 8 and custom directions, animation list, sheet layout, corrections review |
| Reference board | drawing | right (floating by default) | no | edit | several images, organisation (OQ-uia-07) |

Existing panels reused: Properties (effect stack section), Palettes, Brushes, Ramps, Patterns (dither pattern library; the `edit-` slice confirms), Timeline (dope sheet view), Animation curves (graph editor), Animation states (state machine), Asset browser (clip library), Skin weights (weight painting), Materials (channel list), Lights, Preview.

## 4. Requests to other owners

In `tools/eidovra-spec/requests-WG-6849-uia.md`: registry rows, the 3D preset and menu, the changed procedural preset, the "twelve" wording, mockup index callouts, and the Window menu rows (reference board, timelapse).

## 5. Coverage of brief section 11

Columns: authoritative spec (existing, or `phase B` where uia writes it), frontend behaviour id (existing id, or the reserved sub-block of D-uia-13), MCP command or query, acceptance. A UI action with no command is a defect (CL-X-02); the MCP column is checked again in phase B.

| Brief bullet | Authoritative spec | Frontend behaviour | MCP | Acceptance |
|---|---|---|---|---|
| Dedicated drawing workspace | `workspaces/pixel-edit.md` | REQ-UI-660 to 669; additions 900 to 909 | `cmd:workspace.activate` | AC-UI-660.1; 900 block |
| Dedicated animation workspace | `workspaces/animation.md` | REQ-UI-710 to 719; additions 910 to 929 | `cmd:workspace.activate` | AC-UI-710.1; 910 block |
| Dedicated rigging workspace | `workspaces/skeletal-rigging.md` | REQ-UI-700 to 709; additions 930 to 949 | `cmd:workspace.activate` | AC-UI-700 block; 930 block |
| Dedicated procedural graph workspace | `workspaces/procedural-synthesis.md` | REQ-UI-670 to 679; additions 950 to 969 | `cmd:workspace.activate` | AC-UI-670 block; 950 block |
| Dedicated 3D workspace | phase B (`workspaces/` new file, preset request R-uia-02) | 970 to 989 | `cmd:workspace.activate` | 970 block |
| Dedicated material workspace | `workspaces/material-palette.md` (`uib`) | REQ-UI-730 to 739 | `cmd:workspace.activate` | `uib` |
| Dedicated scene composition workspace | `workspaces/scene-composition.md` (`uib`) | REQ-UI-740 to 749 | `cmd:workspace.activate` | `uib` |
| Dedicated asset management workspace | `uib` | `uib` block | `cmd:workspace.activate` | `uib` |
| Dockable and resizable panels | `application-shell/docking.md`, `docking-requirements.md` | REQ-UI-030 to 039 | `cmd:workspace.dock_move`, `cmd:workspace.resize_split` | AC-UI-030 to 039 |
| Multiple simultaneous viewport types | `viewport/` (synchronized views) | REQ-UI-517; 3D two-up in 970 block | `qry:viewport.*`, `cmd:viewport.*` | AC-UI-517.1; 970 block |
| Tabbed documents and editors | `documents-and-fullscreen.md`, `docking.md` | REQ-UI-038, 040; D-uia-07 | `cmd:document.*`, `cmd:workspace.select_tab` | AC-UI-040 |
| Context-sensitive property inspectors | `panels/properties-inspector.md`, `selection-properties.md` | REQ-UI-308; 900 block (effects), 910 block (key), 930 block (bone) | `qry:selection.get` | 900, 910, 930 blocks |
| Hierarchical object and layer browsers | `panels/layer-hierarchy.md`, `document-hierarchy.md`, `scene-hierarchy.md`, `skeleton-hierarchy.md` | REQ-UI-300 to 309 | `qry:selection.get`, domain queries | AC-UI-300 to 309; 900 block (badges) |
| Advanced timelines | `panels/animation-timeline.md` | REQ-UI-400 to 404; 910 block (dope sheet) | `cmd:anim.*`, `cmd:key.*`, `cmd:clip.*` | AC-UI-400 to 404; 910 block |
| Animation curve editors | `panels/animation-curves.md` | REQ-UI-405 to 409 | `cmd:key.*`, `cmd:curve.*` | AC-UI-405 to 409 |
| Node graph editors | `panels/generator-graph.md` | REQ-UI-335 to 339; 950 block | `cmd:generator.*` | AC-UI-335 to 339; 950 block |
| Asset browsers | `panels/asset-browser.md`, `project-explorer.md` | `uib` | asset queries (checked in phase B) | `uib` |
| Material channel inspectors | `panels/materials.md` | `uib`; 3D channel list in 970 block | `qry:material.get` | `uib` |
| Lighting controls | `panels/lights.md` | `uib`; 3D lights tab in 970 block | `cmd:artdir.set_light`, `cmd:scene.object_*` | `uib` |
| Global search and command palette | `application-shell/command-palette.md` | REQ-UI-060 to 065; CL-X-15 | the palette runs any canonical command | AC-UI-064 |
| Customizable keyboard shortcuts | `interactions/input-mapping.md`, `menus-predicates.md` | REQ-UI-023, 097; OQ-uia-06; 990 block | `cmd:prefs.*` | AC-UI-023; 990 block |
| Configurable workspace layouts | `application-shell/workspaces-presets.md` | REQ-UI-050 to 055 | `cmd:workspace.save_preset`, `cmd:workspace.delete_preset`, `cmd:workspace.reset_layout` | AC-UI-050 to 055 |
| Persistent workspace preferences | `workspaces-presets.md` section 5 | REQ-UI-052, 054; OQ-uia-03, 04 | `cmd:prefs.*` | AC-UI-052 |
| Context menus | `panels/common.md` section 6 | REQ-UI-306, 124; every new panel (CL-P-08) | the menu entry's command | AC-UI-306 |
| Tool settings | `workspaces/*` tool-options bars | REQ-UI-123; 900 block (dither, auto-advance, pressure) | the tool's `cmd:` | AC-UI-123 |
| Visual operation feedback | `interactions/requirements.md` | REQ-UI-555, 556, 558; every gesture in the 9xx blocks | none (session state) | AC-UI-555 |
| Progress and cancellation controls | `dialogs-notifications-progress.md`, `workspaces/shared-rules.md` | REQ-UI-082, 083; CL-X-04; 950 and 970 blocks | `cmd:job.cancel`, `qry:job.*` | AC-UI-083 |
| Accessible diagnostics and error presentation | `workspaces/errors.md`, `accessibility/` | REQ-UI-600 to 609; CL-X-09 | `cmd:diag.record`, `qry:diag.*` | AC-UI-602.3 |
| Restrained, consistent aesthetic | `design-system/` | REQ-DS-001 to 009; CL-X-10 | none | TEST-DS-010 to 015 |
| Default drawing workspace not overloaded | `pixel-edit.md`, D-uia-01 | CL-W-23; 900 block | none | AC-UI-661.1 (tool strip order unchanged); 900 block |
| Traditional drawing stays accessible | `pixel-edit.md` REQ-UI-661 to 668 | REQ-UI-662, 667, 668 | `cmd:draw.*` | AC-UI-662.1 |
| Desktop and browser parity | `application-shell/window-and-chrome.md` | REQ-UI-011, 140, 457 | none | AC-UI-457.1 |

Bullets that name a workspace owned by `uib` are mapped to `uib`'s files and are checked in phase B.
