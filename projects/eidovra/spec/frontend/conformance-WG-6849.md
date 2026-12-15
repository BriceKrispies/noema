# Conformance checklist for new workspace and panel files (WG-6849)

Owner: UI agent `uia` (WG-6849). Readers: `uib`, the architecture agent and every slice agent that adds a frontend file. This file defines no requirement, command or panel. It states the bar that a new workspace document, panel document or mockup meets before it is called complete, and it names the best existing example of each item. Item ids (`CL-...`) are checklist labels, not specification identifiers.

The bar is derived from the existing documents, not invented: `workspaces/index.md` and `workspaces/shared-rules.md` (shared rules), `workspaces/pixel-edit.md` and `workspaces/animation.md` (complete workspace documents), `panels/common.md` and `panels/common-requirements.md` (shared panel model), `panels/animation-curves.md`, `panels/skin-weights.md` and `panels/generator-graph.md` (complete panel documents), `application-shell/workspaces-presets.md` (default trees), `application-shell/panel-registry.md` (panel ids), `design-system/` (tokens), `interactions/` and `accessibility/` (input and access), `mockups/index.md` and `mockups/pixel-edit.svg` (mockups).

## 0. Ownership and identifier allocation

| Item | Rule |
|---|---|
| CL-0.1 | A new frontend file is created only under `workspaces/` or `panels/` with the slice prefix (`anim-`, `edit-`, `gen-`, `scene-`). Existing frontend files belong to the architecture agent; a needed change to one is a change request in `tools/eidovra-spec/requests-WG-6849-<prefix>.md` (file, what, why). |
| CL-0.2 | Identifiers are allocated by block so parallel authors never collide. `REQ-UI-`, `AC-UI-` and `TEST-UI-` numbers share one number space (a `TEST-UI-n` verifies the `AC-UI-n.k` of `REQ-UI-n`). Used today: 010 to 876 (with gaps). Allocation for WG-6849: `uia` 900 to 1099, `uib` 1100 to 1299, the architecture agent 877 to 899 and 782 to 799. Before using a number, grep it. Ids are never reused or renumbered. Proposal pending coordinator confirmation (ledger-WG-6849-uia, OQ-uia-01). |
| CL-0.3 | ADR numbers come only from the range the coordinator assigned. A choice that is hard to reverse (a public interaction contract, a persisted layout or preference format, a panel id that presets store) is an owner question in the ledger with options and a recommendation. A reversible choice is taken and recorded in the same ledger. |
| CL-0.4 | One authoritative definition per concept. A panel, command, term or invariant that exists elsewhere is referenced, never restated (example: `animation.md` section 6.1 cites `animation/time.md` and states no rule of its own). |
| CL-0.5 | Time and effort estimates never appear. |

## 1. A workspace document (reference: `workspaces/pixel-edit.md`, `workspaces/animation.md`)

The file is `workspaces/<prefix>-<name>.md` only for a workspace that has no existing document. A new capability of an existing workspace is added to that workspace's document by its owner in phase B; before that it is a panel document that the workspace document will list.

Required parts, in this order, each a numbered section:

| Item | Part | What it contains | Best example |
|---|---|---|---|
| CL-W-01 | Header | Area code `UI`, index link, identifier block, mockup link (the `x-` file until merged) | `animation.md` line 3 |
| CL-W-02 | 1. Purpose | The task, the document kinds and brief scenarios it serves, what it never does (no domain state, no second definition) | `procedural-synthesis.md` section 1 |
| CL-W-03 | 2. Default panel arrangement | Cites `preset(id)` of `application-shell/workspaces-presets.md` section 2.0b as the single tree; names the groups in tree order in the notation of `workspaces/shared-rules.md`; names the primary panel (receives focus on open); names the panels that exist but are opened with `cmd:panel.open` | `animation.md` section 2 |
| CL-W-04 | Rectangles | A table of x, y, width, height in points at 1920×1080, 1366×768 and 1024×640 for every group, the DOC group (strip included) and the viewport as separate rows, with the arithmetic of `workspaces/index.md` section 11 written out beside the table; the floor rule (viewport at least 480×320) checked; rails at compact width | `animation.md` section 2 |
| CL-W-05 | 3. Toolbar contents | Tool-options bar items left to right, each with its `cmd:` or session effect; tool strip; status bar segments; nothing outside the registry of `application-shell/panel-registry.md` section 2 | `skeletal-rigging.md` section 3 |
| CL-W-06 | 4. Task-specific tools | Each tool with the command it issues on release and its preview rule; modes shown as session state | `skeletal-rigging.md` section 4 |
| CL-W-07 | 5. Components | The component tree of the workspace | `animation.md` section 5 |
| CL-W-08 | 6. Interaction state diagram | The main task as states and transitions; the gesture states (`Idle`, `Dragging`, `Committed`); Escape behaviour; what is session and what is document | `animation.md` section 6 |
| CL-W-09 | 8. Event to command mapping | A table: event, command or query, undo effect (one entry, none, session). Every row names an existing `cmd:` or `qry:` (CL-X-02) | `animation.md` section 8 |
| CL-W-10 | 9. Focus and keyboard | Every chord, tab order, focus region order; the native chord and the browser profile binding for every chord reserved in the browser | `workspaces/index.md` section 18 |
| CL-W-11 | 10. Responsive behaviour | The collapse steps of `workspaces/index.md` section 10 applied to this workspace; the floor rule; which group becomes a rail | `animation.md` section 10 |
| CL-W-12 | 11. Native and browser | Differences, or "Identical" with the reason | `animation.md` section 11 |
| CL-W-13 | 12. End-to-end walkthrough | Numbered steps through the main task that name each command and need no unspecified behaviour | `animation.md` section 12 |
| CL-W-14 | 13. Requirements and acceptance criteria | See CL-V-01 to CL-V-06. Minimum blocks: default arrangement at all three sizes (exact rectangles and golden), one command per gesture, session controls leave history unchanged, keyboard reach, layout floors at breakpoints, plus one block per behaviour that is specific to the workspace | `animation.md` section 13 |
| CL-W-15 | 14. Errors | Each error with its surface (inline field, row or status item). No error in a modal dialog; a choice is an inline control (`workspaces/errors.md` section 4) | `workspaces/errors.md` |
| CL-W-16 | 15. Accessibility | Names and roles, announcements (on state change, not per tick), reduced-motion behaviour, non-colour cues | `animation.md` section 15 |
| CL-W-17 | 16. Test identifiers | `TEST-UI-n` blocks with Verifies and Method | `animation.md` section 16 |

Workspace-level rules that every new or changed workspace follows:

| Item | Rule |
|---|---|
| CL-W-20 | A workspace is a `WorkspaceTemplate` value (`workspaces/index.md` section 6) whose default tree is `preset(id)`. A new workspace id, its tree and its row in the Window menu are change requests to the shell (CL-0.1); the request carries the tree in the notation of section 2.0a, the primary panel and the `document_kind_hint`. |
| CL-W-21 | A workspace arranges panels that exist in the registry (INV-UI-652). A panel the workspace needs and that has no row is a request for a registry row (title, default side, `requires_document`, owner directory) plus a panel document. |
| CL-W-22 | Switching workspace changes only the `ui` layer (INV-UI-650). Selection, pose, playhead, tool, active document and foreground colour are session state and survive the switch. A workspace never keeps a selection of its own. |
| CL-W-23 | The default drawing workspace stays uncluttered (brief section 11). A capability that is not a drawing task enters `ui:ws.pixel_edit` only as (a) a section inside an existing panel, (b) a tab in an existing group, (c) a menu row, or (d) a tool-options item that appears only while its tool is active. No new group, no new fixed toolbar button and no change to the 23-tool strip order (`pixel-edit.md` REQ-UI-661) is made for it. Its own workspace carries the full surface. |
| CL-W-24 | Common vocabulary: the same word names the same thing in every workspace and panel (glossary terms: layer, cel, clip, key, bone, node, instance, bake). A new term is a request to `glossary.md`. |
| CL-W-25 | Cross-workspace hand-off is explicit: a control that belongs to another workspace is a link that activates that workspace with the same selection (`cmd:workspace.activate`), never a duplicate editor. Example: `skeletal-rigging.md` stores a pose only through `anim.key_pose` in the animation workspace. |
| CL-W-26 | Each workspace states which panels are shared with others and which sections it opens by default in a shared panel (Properties, Transform, Asset browser), so the inspector is context-sensitive and consistent. |

## 2. A panel document (reference: `panels/animation-curves.md`, `panels/skin-weights.md`, `panels/generator-graph.md`; shared model: `panels/common.md`)

| Item | Part | What it contains |
|---|---|---|
| CL-P-01 | Header | Owner, shared-rules link (`common.md`), requirement block, the owners of the domain data it edits |
| CL-P-02 | Identity | `## ui:panel.<name> — <Title>`; the registry row exists or is requested (CL-W-21); `requires_document`, dockable, singleton |
| CL-P-03 | Layout (px) | An ASCII wireframe with annotated sizes in points taken from `design-system/tokens.md` and `panels/common.md` section 9.1 (row heights, header 24, footer 20, hit rectangles of at least 24 for pointer targets, list rows excepted); a size is a token reference or a stated value, never a free literal |
| CL-P-04 | Data source | The `qry:` ids it reads and the epoch that keys them; no other data path (`common.md` section 4.1) |
| CL-P-05 | Controls | A table: control, command, enable rule. Numeric fields and drags follow `common.md` section 4.3: one envelope on release, Escape cancels with nothing sent |
| CL-P-06 | Selection | Which `SelectionTarget` kinds it shows and sets, read through `qry:selection.get`; what is panel-local view state |
| CL-P-07 | States | Empty, loading (after 150 ms), error (`code — message` with Retry), disabled (with the reason as description) and every panel-specific state, with the exact text. A user-visible string that depends on a condition is a text table (`traceability/mechanical-forms.md` section 4: precedence rows, last row `true`, `en-1` plural) |
| CL-P-08 | Context menu | Entries, each a `cmd:` id or a local action, with an availability rule (`common.md` section 6) |
| CL-P-09 | Keyboard | Every key the panel handles, on top of the shared keys of `common.md` section 7; keys unused by the shared keymap; browser-reserved chords listed with their alternative (ADR-0903) |
| CL-P-10 | Accessibility | Role and name of the canvas or list, announcement of the selected item, non-colour cues for every colour-coded state (`common.md` section 11) |
| CL-P-11 | Native and browser | Differences, or "Identical" |
| CL-P-12 | Requirements | `REQ-UI-n` blocks with AC, then `TEST-UI-n` blocks |
| CL-P-13 | Virtualization | A list or canvas that can exceed 200 rows or elements states its window (`common.md` section 9.2) and its limit (`common.md` section 9.3) |
| CL-P-14 | Interaction contract | Pan, zoom and view limits for a canvas panel (`generator-graph.md`); snap rules with exact arithmetic (`animation-curves.md` REQ-UI-406); drag lifecycle: preview, one command on release, Escape restores |

## 3. Cross-cutting rules (apply to workspaces and panels alike)

| Item | Rule | Source |
|---|---|---|
| CL-X-01 | A widget never mutates `AppState`; a frame is built from view models. Every persistent, observable or undoable change is one command envelope; a gesture commits once on release | `frontend/index.md` section 2 rules 1 to 3; REQ-UI-301; REQ-UI-555 |
| CL-X-02 | Every control, menu row, shortcut and context-menu entry binds to a `cmd:` or `qry:` that exists in a specification file (grep it) or is requested in the owning slice's requests file. A UI action with no command is a defect; a command with no UI path is listed in the MCP-only table of the workspace with the reason. The GUI has no privileged operation (brief section 9) | brief sections 9 and 11 |
| CL-X-03 | The effect on history is stated for every command: one entry, none (session), or a transaction. Playback, scrubbing, view, selection and mode controls leave the history head and the canonical document encoding unchanged (AC-UI-711.1 pattern) | `animation.md` REQ-UI-711 |
| CL-X-04 | Expensive work is a job with progress and cancel: the job policy of `workspaces/shared-rules.md` applies (one running job and one pending input per target, `WS_JOBS_IN_FLIGHT_MAX` = 4, unchanged input is not issued); the run control is disabled while running and the status bar shows state | `shared-rules.md` |
| CL-X-05 | Source data is never silently destroyed. A control that regenerates, rebakes or re-evaluates shows what manual corrections it keeps and what it refuses; a conflict is an inline choice in the panel that raised it, never a modal dialog | brief sections 3, 4, 10; `workspaces/errors.md` section 4 |
| CL-X-06 | Pixel fidelity: viewport output equals the canonical integer pipeline exactly (ADR-0016); zoom is integer for pixel-perfect output; overlays and previews are drawn from queries, not recomputed in the widget | `frontend/index.md` rule 6; REQ-UI-667 |
| CL-X-07 | Keyboard reach: every function is reachable without a pointer; chords do not collide inside a workspace; the `browser` profile binds none of the chords the browser reserves and states an alternative for each | REQ-UI-600; `workspaces/index.md` section 18 |
| CL-X-08 | Pointer: targets are at least 24 × 24 points (list rows excepted); pen, touch and trackpad behaviour follows `interactions/` (pen tap is a click, no hover selection, touch drag threshold 8 points); pressure is used only where a document states it | ADR-0952; `shared-rules.md` |
| CL-X-09 | Accessibility: every control has an accessible name equal to its visible label (icon-only controls take the menu-entry name of their command); focus ring is the `focus_ring` token drawn outside the bounds; colour is never the only cue; reduced motion removes easing and playhead glide; the browser screen reader state is `Degraded` | REQ-UI-601, 602, 604, 606; `shared-rules.md` |
| CL-X-10 | Design system: only token references (colour, spacing, type scale, radii 0 or 2, flat surfaces, no gradients, no shadows, no transitions). A literal colour or dimension that is not a token is a defect | REQ-DS-001, 004, 007, 008, 009 |
| CL-X-11 | Icons come from the icon inventory of `design-system/icons.md` section 5 (`ui:icon.<key>`); a new icon is a request to DS with its 16 px primitive description | `design-system/icons.md` |
| CL-X-12 | Density and scale: layout holds at Compact and Standard density and at UI scale 75 to 200 percent; minimum sizes scale, touch targets do not | REQ-UI-607 |
| CL-X-13 | Persisted view state (zoom, pan, tab, column widths, filters) is `PanelLocalState`, a `UiState` field or a preference, never document data; a new persisted field or preference key is an owner question when its format is read by later versions (CL-0.3) | `common.md` section 3; `workspaces-presets.md` section 5 |
| CL-X-14 | Large content: a timeline, graph, list or sheet states its size assumption and its bound (rows, keys, nodes, frames) and what is virtualized, with the frame budget the viewport and panels share | `common.md` section 9; brief section 12 |
| CL-X-15 | Command palette and search: every command a workspace adds appears in the palette with its title, area and chord; every panel is reachable from Window > Panels and `cmd:panel.open` | `application-shell/command-palette.md` |
| CL-X-16 | Customizable shortcuts: a chord is a default binding of a command, not a hard-wired key; the document lists the default and the conflict domain (the workspace, the panel) | `interactions/input-mapping.md` |
| CL-X-17 | Menus: a row added to the shell menus is a request to the shell owner with the `MenuContext` predicate that enables it | `application-shell/menus-predicates.md` |

## 4. Verification blocks (reference: `animation.md` section 13, `animation-curves.md`)

| Item | Rule |
|---|---|
| CL-V-01 | Each `REQ-UI-n` has Statement, Priority, and at least one `AC-UI-n.k` with Criterion, Verification (`ui-interaction`, `golden-image`, `integration`, `unit`, `property`, `replay`, `inspection`, `static-analysis`), Class (`exact` or `approximate`) and a `test` or `formal` block of the forms in `traceability/mechanical-forms.md` section 10 |
| CL-V-02 | A criterion states numbers, not adjectives: exact rectangles at tolerance 0, command counts, envelope counts after a drag and after Escape, microsecond or pixel values, byte equality of the canonical document encoding before and after |
| CL-V-03 | A golden image criterion names the stored file (`goldens/ui/workspace/<W>.<width>x<height>.png`), the three sizes, the tolerance (`pixel_share_over(0.5, max_channel_diff(2))` for chrome; viewport exact) and the mockup that is the design reference |
| CL-V-04 | Each `TEST-UI-n` lists Verifies and Method; every AC is verified by at least one test; no test id is shared by two files |
| CL-V-05 | A behaviour with an arithmetic rule (snap, scale, tolerance conversion, crossing rule) is a `formal` block with concrete cases, as in `animation-curves.md` REQ-UI-406 and REQ-UI-409 |
| CL-V-06 | Per-workspace invariants (INV-UI-n) only for properties that hold for every state (a panel id appears once, a switch is state-neutral); everything else is an AC |

## 5. Mockups (reference: `mockups/pixel-edit.svg`, `mockups/index.md`)

| Item | Rule |
|---|---|
| CL-M-01 | One SVG per workspace at `width="1920" height="1080"`; new ones are `mockups/x-<workspace>.svg` until phase B merges them into `<workspace>.svg` |
| CL-M-02 | Region edges equal the 1920×1080 rectangle table of the workspace document: menu bar 24 (y 0 to 24), tool-options bar 32 (y 24 to 56), tool strip 40 wide from y 56 to 1056, status bar 24 (y 1056 to 1080), work area 1880×1000 at (40, 56), splitters 5 |
| CL-M-03 | Chrome uses only the thirteen design-system values of `mockups/index.md` section 1; artwork, swatches, axis markers, meshes and sample paint are the only other fills (REQ-UI-781) |
| CL-M-04 | The menu bar lists the shell menus in order; the active tab has the accent bar on its top; the active tool is drawn with the selection fill; a disabled control is drawn with `panel` fill and `divider` stroke |
| CL-M-05 | Numbered callouts 1 to 10 in amber circles with `sunken` numerals; callout 1 is the primary command, callout 10 is the status bar; the callout list is written into `mockups/index.md` section 3 (a request to the architecture agent) |
| CL-M-06 | Sample text and numbers are plausible (units, counts, time in the format of the panel) and consistent with the states the panel document defines |

## 6. Completion review

A new file is complete when every item above is answered "met" or "not applicable, reason". The author attaches the answer table to the ledger (one row per item). Reviewers (`uib`, the architecture agent) check three things first, because they are the usual failures: (1) a control with no command, (2) a rectangle table with no arithmetic or with the viewport below the floor, (3) a state (empty, loading, error, disabled) with no text.
