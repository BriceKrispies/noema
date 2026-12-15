# Workspace error codes (UI-WS)

Area `UI`. Index: [index.md](index.md). This file lists every error that a workspace surface shows. Two field-level codes are defined here. All `err:workspace.*` codes for workspace commands are defined by the application shell (`../application-shell/commands-queries.md` section 6) and are only referenced here, with the same triggers and surfaces. Errors of other owners are listed in section 3 by description, and their codes are named in [_interfaces.md](_interfaces.md) §1.

No error in this file is shown in a modal dialog (index section 13).

## 1. Shell codes used by workspace commands (defined by the shell)

| Trigger | Code | Command | Surface |
|---|---|---|---|
| The workspace id is not one of the fifteen `ui:ws.*` templates | `err:workspace.unknown` | `cmd:workspace.activate` | Window menu row disabled; MCP returns the code |
| The command needs a built-in workspace and the target is a user workspace | `err:workspace.not_builtin` | `cmd:workspace.reset_layout` | Not reachable from the UI |
| A built-in workspace is deleted or renamed | `err:workspace.builtin_readonly` | `cmd:workspace.delete_preset` | Not reachable from the UI |
| A preset name after trimming is empty, longer than 40 scalar values, or contains a control character | `err:workspace.name_invalid` | `cmd:workspace.save_preset` | Inline on the name field |
| A preset name equals another workspace's name, or a built-in title | `err:workspace.name_taken` | `cmd:workspace.save_preset` | Inline on the name field |
| Saving would exceed `PRESETS_TOTAL_MAX` (32) user workspaces, or `PRESETS_PER_WORKSPACE_MAX` (8) for one built-in workspace | `err:workspace.limit_reached` | `cmd:workspace.save_preset` | Inline on the Save button |
| A tree or imported layout fails schema validation (index section 9, steps 2 to 4) | `err:workspace.layout_invalid` | `cmd:workspace.save_preset`, `cmd:workspace.dock_move`, `cmd:workspace.resize_split` | Diagnostic on load (default tree applied); refused on submit |
| An encoded layout exceeds `PRESET_RECORD_MAX_BYTES` (16384 bytes; index section 15, ADR-0994) | `err:workspace.layout_too_large` | `cmd:workspace.save_preset` | Inline on the Save button |
| The drop target is not valid for the source | `err:workspace.invalid_target` | `cmd:workspace.dock_move` | Drop indicator is not shown; no change |
| The would-be tree exceeds `DOCK_MAX_NODES` (256) | `err:workspace.tree_limit_exceeded` | `cmd:workspace.dock_move` | Drop indicator is not shown; no change |
| A split ratio is outside 50 to 950 permille (user-dragged ratio splits only) | `err:workspace.ratio_out_of_range` | `cmd:workspace.resize_split` | Splitter stops at the limit |

Each row's code is an identifier of the shell's table; the shell's document is the definition. Panels cannot raise workspace codes.

## 2. Field-level codes (defined here)

These are pre-checks of a workspace field. They are raised before any command is built, so no command, undo entry or state change follows. Each row's first cell is the identifier, so each row is its definition (identifiers.md §3.2). The "Workspace" column names where the code is raised.

| Code | Trigger and surface | Workspace |
|---|---|---|
| `err:workspace.uv_out_of_range` | A corner UV component is outside `[0, 1]`. Inline on the UV field; no command built. | `ui:ws.geometry_editing` |
| `err:workspace.invalid_transform` | A scale component of a scene object is zero or negative. Inline on the scale field; no command built. | `ui:ws.scene_composition` |

## 3. Errors of other owners named by workspace surfaces

Workspace documents do not cite these by identifier. Each surface shows the owner's error with the owner's text, and the owner's identifier is listed in [_interfaces.md](_interfaces.md) §1 for the owner to define.

| Condition | Owner | Surface |
|---|---|---|
| Palette index already in use by a move or remap | Raster palette (RAS) | Remap panel, inline row |
| Palette is at its 256-entry capacity | Raster palette (RAS) | Inline on the Add entry control |
| Key already exists at the playhead | Animation (ANI) | Inline on the key row |
| Simulation is running and the requested change needs it stopped | Physics (PHY) | Inline in the physics status row |
| Generator text cannot be parsed | Synthesis (SYN) | Inline under the parameter field |
| Variation already materialized at that index | Synthesis (SYN) | Inline in the variation sheet |
| Pixels per metre is outside the ART range `[1, 256]`, or is not finite | Art direction (ART) | Inline on the pixels-per-metre field |
| Export destination exists and overwrite is not chosen | Export (EXP) | Inline in the Write row (section 7.2 of `export-compilation.md`) |
| Source is not accepted and the actor lacks the capability | Export (EXP) | Inline in the Compile row (`export-compilation.md` section 7.3) |
| Branch head is not an ancestor of the source | Persistence (PER) | Inline in the Promote row of `mcp-activity.md` |
| Capability denied for an agent action | Security (SEC) | Inline in the Permissions row |

## 4. Rule

An error that a workspace shows always has the surface named in its row. A surface that needs the user to choose (for example Keep skin fixed, or the export overwrite choice) is an inline control of the same panel, never a modal dialog.
