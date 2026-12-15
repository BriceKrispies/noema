# Shell commands: error codes and summary

Owner: UI. Continuation of [commands-queries.md](commands-queries.md), split for size. Sections 6 and 7 keep their numbers, so a citation of `commands-queries.md` section 6 or 7 names the section below.

## 6. Error codes

Each row is one error code. A command's `Errors` field lists these codes; the error text shown to the user is the notification of the row.

| Code | Meaning |
|---|---|
| `err:ui.palette_blocked_by_modal` | The palette cannot open while a modal dialog with `blocks_palette = true` is on the stack. |
| `err:ui.modal_stack_full` | Four modals are already open; the new one is refused and not queued. |
| `err:ui.modal_not_open` | The `ModalId` named by `cmd:ui.modal_close` is not on the stack. |
| `err:ui.notification_invalid` | The `message` is empty or over 512 bytes, the `detail` is over 2048 bytes, the `message` contains a Unicode control character, or the action label is over 32 characters. |
| `err:ui.focus_target_missing` | The region named by `cmd:ui.focus_set` has no focusable element in the current layout. |
| `err:ui.unknown_menu` | The `MenuId` is not one of the <!--n:variants:MenuId-->18 menus. |
| `err:ui.scale_out_of_range` | The interface scale is outside 75 % to 200 %. |
| `err:panel.unknown` | The `PanelId` is not a row of panel-registry.md §1. |
| `err:panel.not_dockable` | The panel is the viewport, which is the document region and not a tab. Refused by `cmd:panel.open`, `cmd:panel.close` and `cmd:workspace.dock_move`. |
| `err:panel.not_open` | The panel is not open in the current workspace. |
| `err:panel.not_in_layout` | The open panel has no tab in the tree; the layout is repaired by `cmd:panel.open`. |
| `err:workspace.unknown` | No workspace has the given `WorkspaceId`. |
| `err:workspace.not_builtin` | The command needs a built-in workspace and the target is a user preset. |
| `err:workspace.builtin_readonly` | A built-in workspace cannot be deleted, renamed or overwritten. |
| `err:workspace.name_taken` | The derived preset id already exists and `overwrite` is not set, or the name is a built-in name. |
| `err:workspace.name_invalid` | The name is empty after trimming, longer than `PRESET_NAME_MAX_SCALARS` (40) Unicode scalar values, or contains a control character. |
| `err:workspace.limit_reached` | A new user preset would exceed `PRESETS_PER_WORKSPACE_MAX` (8) for its built-in workspace or `PRESETS_TOTAL_MAX` (32) in all. The details name the full scope. |
| `err:workspace.layout_panel_unknown` | A stored or imported layout names a panel id that is not in the registry. The unknown id is removed from the tree, its tab group keeps its other tabs, a tab group left empty is removed, and this code is posted as a warning notification on load (workspaces/index.md §9 step 1, workspaces-presets.md §5.3 step 4a, ADR-0994). It is not a command failure. |
| `err:workspace.layout_invalid` | The imported layout fails schema validation (docking invariants, identifiers or sizes). |
| `err:workspace.layout_too_large` | The imported text exceeds `PRESET_RECORD_MAX_BYTES` (16384 bytes). |
| `err:workspace.layout_version_unsupported` | The imported layout has a schema version other than 1. |
| `err:workspace.tree_limit_exceeded` | The tree would exceed `ShellLimits::DOCK_MAX_NODES` (256). |
| `err:workspace.invalid_target` | The drop target is not valid for the source (for example, a document tab dropped on a panel group). |
| `err:workspace.node_not_found` | No node of the tree has the given `NodeId`. |
| `err:workspace.not_split` | The node is not a `Split`. |
| `err:workspace.not_tab_group` | The node is in the tree and is not a `Tabs` node (cmd:workspace.select_tab, cmd:panel.set_collapsed, cmd:panel.open placement, cmd:ui.rail_overlay_set). |
| `err:workspace.ratio_out_of_range` | The ratio is outside 50 to 950 permille. |
| `err:workspace.index_out_of_range` | The tab index is not less than the group's tab count. |
| `err:prefs.value_out_of_range` | The value is outside its stated range in `Preferences` (types.md §4), or a `RecentEntry.locator` is not one of its three forms. |
| `err:prefs.gpu_backend_unavailable` | The chosen GPU backend is not available on this host. |
| `err:prefs.unknown_command` | The `CommandRef` is not in the command registry. |
| `err:prefs.chord_reserved` | The chord is reserved by the browser on this host and has no alternative in the profile (menus-predicates.md §4.2). |
| `err:prefs.chord_conflict` | The chord is already bound to another command in the same profile and region (INV-UI-009). |

Codes owned by other areas that the shell reports (their rows are defined in their owners' files; the shell does not define them):

- `err:keymap.unsupported_key` (ASE, `keymap` namespace, rulings-r1 R7.8): returned by `cmd:prefs.keymap_bind` for a chord whose key is
  outside the key-name table of shortcuts/index.md section 1.
- `err:permission.path_refused` (SEC, rule F-SEC-08 of security/filesystem-scope.md; rulings-r1 R7.3): a path refused by the filesystem
  scope. The shell shows the notification `Refused: the location is outside the allowed folder.` and does not retry. It applies to the file
  pick and project open paths (`ui:menu.file.open`, `ui:menu.file.save_as`, `cmd:project.open`, `cmd:project.save_as`) and to the export
  write of section 5a (`cmd:export.write`, panels/export-settings.md). The error details hold the rule string `F-SEC-nn` only; the
  notification shows no path. The shell shows no token: the SEC token record and carriage rules (security/host-hardening.md, T2 to T7)
  are applied by the host before a payload is built, and a refusal notification never carries a token.

## 7. Command summary

Counts in this file: 31 commands (`cmd:ui.*` 13, `cmd:workspace.*` 10, `cmd:panel.*` 3, `cmd:prefs.*` 5), 13 queries
(`qry:ui.*` 8, `qry:workspace.*` 3, `qry:panel.*` 1, `qry:prefs.*` 1), 2 requirements, and the error rows of §6. Entries not listed here are owned by
other areas (_interfaces.md).
