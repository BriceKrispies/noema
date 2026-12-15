# Shared workspace rules (UI-WS)

Area `UI`. Index: [index.md](index.md). This file holds the parts of the shared rules that `index.md` points to: the job policy and the accessibility rules of its section 18, the layout notation of its section 21 and the decisions D-1 to D-6. It defines no identifier of its own. References in the workspace documents to "index section 18 (Job policy)", "index section 21" or "index D-n" mean the text of this file.

## Job policy

Workspace jobs are procedural evaluation (`cmd:generator.evaluate`), asset-variation generation (`cmd:variation.generate`) and golden regeneration (`cmd:artdir.golden_regenerate`), and any other job a workspace issues, including the two jobs of `cmd:artdir.check_render`. Each is an `Effect::Job` request of contracts §14. This policy decides which requests a workspace issues; it is stated here once and the workspace documents refer to it.

- **Target.** A job target is one generator instance, one variation set, the golden set of one document, or the render hash of one check. A target has at most one running job and at most one pending input.
- **Commit while running.** A committed input while a job runs does not cancel that job. The state becomes `Dirty` and the input is held as the target's pending input (`pending_eval`). A running job's result is applied only when its input hash equals the current input hash (REQ-UI-672).
- **Supersession.** When the pending input becomes due (the Evaluate or Generate press, or the auto-evaluate `Command::Tick` of `procedural-synthesis.md` section 7), the workspace first issues `cmd:job.cancel` for the target's running job, if there is one, and then the evaluation command of the target (`cmd:generator.evaluate`, or `cmd:variation.generate` in the asset-variations workspace), whose `Effect::Job` starts the pending input. The boundary issues these as its own envelopes after the Tick that set `eval_due` (`procedural-synthesis.md` section 7). A cancelled job's result is ignored (contracts §14).
- **Queue depth.** At most one request is queued per target. A second pending input replaces the first, so the queue never holds more than one request per target. Across all targets of all open workspaces, at most `WS_JOBS_IN_FLIGHT_MAX` = 4 jobs are in flight; further due requests wait in workspace state in the order they became due and are issued as jobs finish.
- **Unchanged input.** A due request whose input hash equals the input hash of the target's last applied result is not issued.
- **Run control.** While a target has a running job its run control is disabled. Cancel issues `cmd:job.cancel` and returns the target to `Idle`, or to `Dirty` when a pending input exists.

## Accessibility

- **Names and roles.** Every control has an accessible name equal to its visible label, and the role the shell's component owner gives it (`frontend/accessibility/`). Icon-only controls carry the name of their command's menu entry.
- **Native accessibility tree.** Every control of every workspace is exposed in the native accessibility tree with the name the naming rule above gives it. The node-builder check AC-UI-602.3 (`frontend/accessibility/requirements.md`) covers all twelve workspaces (DEF-UI-R1-542), and manual inspection samples the pixel-edit and physics-experimentation workspaces.
- **Browser screen reader.** Browser screen reader support is `Degraded` (ADR-0979; rulings-r1 R7.11; capability `CAP-PLAT-SCREEN-READER` in `platforms/capability-matrix.md`) until PLAT pins an egui/eframe version with a verified AccessKit web adapter. Accessible names and roles are the same in both hosts; only the browser's announcement path is degraded.
- **Focus visibility.** The focus ring is the design-system `focus_ring` token, drawn outside the control's bounds, at every size and in every workspace.
- **Contrast.** Text and icons in workspaces meet the contrast references of `frontend/design-system/color.md`.
- **Reduced motion.** Workspace changes never animate; rail overlays and floating-panel moves are instant when the reduced-motion preference is set (`frontend/accessibility/reduced-motion.md`).
- **Pointer, touch and trackpad.** Pointer targets are at least 24 × 24 points (ADR-0952; list rows are the stated exception). Touch: a tab is dragged after 8 points of movement; the splitter's hit area is 24 points on touch and `ShellMetrics::splitter_hit` (8 points) with a pointer. Trackpad: two-finger horizontal scroll over a tab strip moves through its tabs. Stylus pressure is used only where a workspace states it (pixel editing, section 11 of `pixel-edit.md`).
- **Per-workspace differences** are stated in each workspace document under "Accessibility" with their acceptance criteria.

## Viewport gizmo keys

The viewport gizmo modes are one mapping for every workspace that shows the gizmo (`viewport/commands.md`, element `panel.viewport.gizmo_mode`; ADR-0976): `W` sets the gizmo mode to Move, `E` to Rotate and `R` to Scale. The mode is the session value `gizmo_mode`, and the tool strip buttons of a workspace set the same value. The keys set the mode only while the active tool is a selection or navigation tool (Select, Pan or Zoom); while a drawing tool is active the letter keeps its tool meaning. A workspace document cites this mapping and does not define its own. No gizmo mode is bound to `Q` or `G`.

## Glossary of layout notation

The notation below is the one of `application-shell/workspaces-presets.md` section 2.0a, where the fifteen trees are written. The workspace documents use it only to name a split (for example `H[a=260, b=*]`) when they explain a rectangle; it is documentation of the `DockTree` value, not a second representation.

- `H[a=260, b=*](A, B)`: horizontal split; first child `A` is 260 points wide, which is `SplitSize::FirstFixed(260)`; `B` takes the rest. `*` marks the child that takes the remainder.
- `V[a=*, b=240](A, B)`: vertical split; second child `B` is 240 points high, which is `SplitSize::SecondFixed(240)`; `A` takes the rest.
- `Tabs(active=i)[p1, p2, …]`: tab group with panel ids in tab order; `active` is the zero-based index of the shown tab.
- Panel ids are written in full (`ui:panel.layer_hierarchy`). The viewport leaf is written `ui:panel.viewport`.
- A **fixed size** is written `a=N` or `b=N` and is the shell's `SplitSize::FirstFixed(N)` or `SplitSize::SecondFixed(N)` (`application-shell/docking.md` section 1; ADR-0998 names the same concept `Fixed`). Decision D-2 (ADR-0998): a permille ratio cannot reproduce every table exactly (for example 122 points of an 1875-point extent is not produced by `floor(1875 × p / 1000)` for any integer `p`, because `p = 65` gives 121 and `p = 66` gives 123), so the presets use fixed sizes and permille applies only to user drags.
- The **DOC group** (the Document group) is the tab group of a preset that holds `ui:panel.viewport` (`application-shell/workspaces-presets.md` section 2.0). Every preset contains it and never closes it (rulings-r1 R10.3). It is written `DOC[ui:panel.viewport, ...]` in the shell's trees. This area writes no tree: each workspace document names the groups of `preset(id)` in tree order and gives their rectangles (decisions D-1 and D-6).

## Decisions recorded by the index

- **D-1 (commands and default trees):** the shell's `workspace`, `panel` and `ui` names are used (`index.md` section 7). The single source of the default tree of each workspace is `preset(id)` in `application-shell/workspaces-presets.md` section 2.0b (rulings-r1 R10.3), which defines all twelve trees. This area cites it and annotates it (group names, rectangles, task tools) and defines no second tree. The shell states the same source once (its section 2 opening) and this decision states it once for this area; on any difference the shell's tree governs.
- **D-2 (split representation):** fixed sizes are exact points (ADR-0998).
- **D-3 (shared metrics):** the values in `index.md` section 15 are the shell's values read by name (`ShellLimits`, `ShellMetrics`) by the reference metric set (`application-shell/types.md` section 9.1a); this area states no value of its own.
- **D-4 (preset limits and errors):** user workspaces are limited by ADR-0994 (32 in total, 8 per built-in workspace, names of 40 scalar values, records of 16384 bytes); error codes are the shell's `err:workspace.*` codes. Workspace documents use no other preset error code.
- **D-5 (commit rule):** arrow nudges commit per burst with a 500 ms timer request (`index.md` section 18).
- **D-6 (DOC group):** the DOC group is the tab group that holds `ui:panel.viewport` (`workspaces-presets.md` section 2.0). Every preset contains it, it is never closed, and it is never a separate empty leaf (rulings-r1 R10.3). The rectangle tables of the twelve workspace documents list the DOC group (strip included) and the viewport (the body below the 24-point strip) as separate rows, computed from the reference metrics of `types.md` section 9.1a (`index.md` section 11).
