# Document hierarchy

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-320 to REQ-UI-324 and REQ-UI-463.

## ui:panel.document_hierarchy — Document hierarchy

Shows the content of the active document as one tree: its assets (with their node trees), sprites,
generator instances, scenes, render bindings, override layers and export profiles. Unlike the
project explorer, it shows what is inside the document. Node-level structure of one asset is the
node tree of the properties and transform panels; this panel shows the containers.

### Layout (px)

```
+-- Document hierarchy: forest_scene -------------------------------------- [filter] --+  24
| v Assets (2)                                                                        |
|     v oak_tree                 Node "trunk"  Node "crown"                            |
|          > trunk   (geometry, material)                                             |
|     > fox                                                                           |
| v Sprites (1)                                                                       |
|     * fox_sprite               frames 8  layers 4                                   |
| > Generator instances (3)                                                           |
| > Scenes (1)                                                                        |
| > Override layers (2)                                                               |
| > Export profiles (1)                                                               |
+-------------------------------------------------------------------------------------+
```

Row height 20 px; indent 14 px. Counts appear in the group rows.

### Data source

- `qry:asset.get` and `qry:node.get` for the node tree of each asset (expansion only).
- `qry:sprite.info` for sprite summary; `qry:generator.list`; `qry:scene.get`; `qry:override.*` list query
  (EDIT); `qry:export.profile_list` with the document parameter.

### Controls

| Control | Action | Command |
|---|---|---|
| Row click | Select the container's node or layer (see Selection) | `selection.set` |
| F2 | Rename a node, asset, scene or instance | `cmd:node.rename`, `cmd:asset.rename`, `cmd:scene.rename`, the generator instance commands (rename not defined; instance rows are not renamable, shown as disabled with reason) |
| Drag a node onto another node | Reparent | `cmd:node.reparent` |
| Drag within a child list | Reorder | `cmd:node.reorder` |
| Context > Delete | Delete container or node | `cmd:node.delete`, `cmd:asset.delete`, `cmd:scene.delete` |
| Context > Bake node | Bake a generated node of the effective tree (control `ui:control.document_hierarchy.bake_node`) | `cmd:bake.node { project, document, asset, node }` (EDIT) |
| Context > Bake override layer | Materialize one override (control `ui:control.document_hierarchy.bake_layer`; disabled with the refusal of `qry:bake.plan` as tooltip) | `cmd:bake.layer { project, document, layer }` (EDIT) |

### Override layers group

The Override layers group, when expanded, shows one row per override layer of the active document, each with its entries nested below it. Every control of the group is defined in `application-shell/panel-registry-edit-controls.md` §1 and is cited here by its identifier; this document adds only the placement.

| Placement | Control (identifier in `panel-registry-edit-controls.md` §1) | Command |
|---|---|---|
| Group header row, button `New layer` | `ui:control.document_hierarchy.override_layer_new` | `cmd:override.layer_create { project, document, name, host }` |
| Name of a layer row, edited in place | `ui:control.document_hierarchy.override_layer_name` | `cmd:override.layer_rename { project, document, layer, name }` |
| Eye toggle of a layer row | `ui:control.document_hierarchy.override_layer_enabled` | `cmd:override.layer_set_enabled { project, document, layer, enabled }` |
| Button `Delete layer` of a layer row (behind `Confirm`) | `ui:control.document_hierarchy.override_layer_delete` | `cmd:override.layer_delete { project, document, layer }` |
| Delete action of an entry row in an expanded layer | `ui:control.document_hierarchy.override_entry_delete` | `cmd:override.entry_remove { project, document, layer, entry }` |

Drag rules: a drop onto a node that is a descendant of the dragged node is refused with no envelope
(a cycle would violate DATA's child-list invariant). Dropping on a row of a different asset is refused.

Drop position (DEF-UI-R1-320). The pointer's y within the target row, in px from the row's top edge (`ROW_H = 20`):

| Pointer zone | Meaning | Command and `index` |
|---|---|---|
| y in [0, 5) | Insert before the target | Same parent as the dragged node: `cmd:node.reorder` with `index` = target's index, minus 1 when the dragged node is currently before the target in the same list (removal shifts the list). Other parent: `cmd:node.reparent` with `new_parent` = the target's parent and `index` = target's index |
| y in [5, 15] | Drop onto the node | `cmd:node.reparent` with `new_parent` = the target node and `index` = the number of its children (append) |
| y in (15, 20) | Insert after the target | As the top zone, with `index` = target's index + 1 (minus 1 for the same-list case when the dragged node is before the target) |

A zone is chosen from the pointer position only, so a drop has exactly one command. Dropping a node onto itself (same
row) is a zero-distance move and sends nothing.

### Selection

- Node rows select `SelectionTarget::Node`, scene rows select `SceneObject` only for instance rows, and
  layer rows of a sprite select `SelectionTarget::Layer`. Other containers are not selectable and show
  the Not applicable state in the properties panel.
- A selection change from this panel and from the viewport show here the same way (`common.md` §5).

### States

| State | Text |
|---|---|
| No active document | "No active document." |
| Document with no content | "This document is empty. Create an asset, sprite or scene." |
| Filtered out | "No item matches the filter." |
| Loading | 4 skeleton rows at 150 ms delay |
| Error | `code — message` with Retry |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Rename | per row kind (above) | renamable row |
| Delete | per row kind | removal allowed by DATA's reference policy; dry run lists referrers |
| Duplicate | Asset row: `cmd:asset.duplicate` `{ project, document, asset, name }` with `name` = "<name> copy". Node row: `cmd:node.create` `{ project, document, asset, parent, index, name, transform }` with `parent` = the node's parent, `index` = the node's index + 1, `name` = "<name> copy", `transform` = the node's transform (DEF-UI-R1-320). The node copy has no children and no components; DATA defines no subtree copy, so the entry for a node with children is disabled with the reason "Duplicate copies one node; this node has children" |
| Mount generator instance here… | `cmd:generator.instance_mount` `{ document, instance, asset, node }` with `node` the focused node row and `asset` its asset; the instance is chosen in a picker of the Generator instances group | one node row focused (every row of the stored node tree has provenance Authored or Baked, so no generated or override node is offered) and the document has a generator instance |
| Expand all, Collapse all | local | always |

### Keyboard

Tree model of `common.md` §11. Alt+Up and Alt+Down move the focused node within its sibling list
(`cmd:node.reorder` by one place) and are the keyboard form of drag reorder.

### Accessibility

Tree role; group rows announce their count; a refused drop announces "cannot move a node into its own
children" through the live region.

### Native and browser

Identical.

### REQ-UI-320 — Document content tree
- **Statement:** The hierarchy shows the groups Assets, Sprites, Generator instances, Scenes, Override layers and Export profiles of the active document, in that order, each with its count, and omits empty groups except Assets and Sprites.
- **Priority:** must

#### AC-UI-320.1 — Group order and counts
- **Criterion:** For a document with 2 assets, 1 sprite, 3 generator instances, 0 scenes, 2 override layers and 1 export profile, exactly five group rows are shown, in this order with these counts: Assets (2), Sprites (1), Generator instances (3), Override layers (2), Export profiles (1). The Scenes group is omitted because it is empty; Assets and Sprites are always shown.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.group_labels(ui.document_counts(2, 1, 3, 0, 2, 1)) == ["Assets", "Sprites", "Generator instances", "Override layers", "Export profiles"] and ui.group_counts(ui.document_counts(2, 1, 3, 0, 2, 1)) == [2, 1, 3, 2, 1]).
evidence := concrete.
```

### REQ-UI-321 — Reparent and reorder by drag
- **Statement:** A drag onto a node reparents it with one `cmd:node.reparent`, and a drag within a child list reorders it with one `cmd:node.reorder`; a cycle is refused with no envelope.
- **Priority:** must

#### AC-UI-321.1 — Cycle refused
- **Criterion:** Dragging a node onto one of its own descendants sends zero envelopes and shows the refusal text.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [node_with_descendant()].
do := [drag(node(), onto(descendant()))].
expect := [envelopes_sent == 0, refusal_text_shown == true].
```

#### AC-UI-321.2 — One envelope per drop
- **Criterion:** A valid reparent sends exactly one `node.reparent` envelope; the result has the node's new parent in the stored tree.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [valid_reparent_target()].
do := [drag(node(), onto(new_parent()))].
expect := [node_reparent_envelopes == 1, stored_parent_is_new_parent == true].
```

### REQ-UI-322 — Rename rules
- **Statement:** Rename is available only for rows whose owner defines a rename command, and it commits through that command.
- **Priority:** must

#### AC-UI-322.1 — Instances not renamable
- **Criterion:** F2 on a generator instance row does nothing and shows the disabled reason "Instances take their name from the generator" with zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generator_instance_row()].
do := [key("F2")].
expect := [rename_started == false, disabled_reason == "Instances take their name from the generator", envelopes_sent == 0].
```

### REQ-UI-323 — Delete with reference check
- **Statement:** Delete sends a dry run first and sends the real delete only when the referrer list is empty or the user confirms the cascade the owner's policy names.
- **Priority:** must

#### AC-UI-323.1 — Dry run first
- **Criterion:** Each delete produces exactly one dry-run envelope before any real envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [row_with_referrers(), row_without_referrers()].
do := [delete(row_with_referrers()), delete(row_without_referrers())].
expect := [dry_run_envelopes_per_delete == 1, dry_run_before_any_real_envelope == true].
```

### REQ-UI-324 — Selection mirrors the document
- **Statement:** A node or layer row shows as selected if and only if its target is in `selection.items`.
- **Priority:** must

#### AC-UI-324.1 — Two-way selection
- **Criterion:** A click here and a selection made in the viewport produce the same selected set in both, with zero differences over 200 scripted selections.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [hierarchy_and_viewport_open()].
do := [repeat(200, scripted_selection_in_either_panel())].
expect := [selected_set_differences == 0].
```

### REQ-UI-463 — Mount at a stored node
- **Statement:** The document hierarchy mounts a generator instance at the focused stored node only by one `cmd:generator.instance_mount`.
- **Priority:** must

#### AC-UI-463.1 — One mount envelope at the focused node
- **Criterion:** With node row `n7` of asset `a2` focused and instance `i3` chosen, exactly one envelope of kind `generator.instance_mount` with `asset` = `a2`, `node` = `n7` and `instance` = `i3` is sent; an asset row or a group row is not a node row, and the entry is disabled on it with zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [node_row("n7", asset("a2")), instance("i3")].
do := [activate(mount_entry()), focus(asset_row("a2")), activate(mount_entry()), focus(group_row()), activate(mount_entry())].
expect := [mount_envelopes == 1, mount_asset == "a2", mount_node == "n7", mount_instance == "i3", entry_disabled_on_asset_or_group_row == true, envelopes_on_asset_or_group_row == 0].
```

### TEST-UI-463 — Mount at a node
- **Verifies:** AC-UI-463.1
- **Method:** ui-interaction

### TEST-UI-320 — Groups
- **Verifies:** AC-UI-320.1
- **Method:** unit

### TEST-UI-321 — Reparent
- **Verifies:** AC-UI-321.1, AC-UI-321.2
- **Method:** integration

### TEST-UI-322 — Rename rules
- **Verifies:** AC-UI-322.1
- **Method:** ui-interaction

### TEST-UI-323 — Dry run
- **Verifies:** AC-UI-323.1
- **Method:** ui-interaction

### TEST-UI-324 — Selection mirror
- **Verifies:** AC-UI-324.1
- **Method:** integration

## 6. Data types

### type:DocumentGroup

- **Owner:** UI

```rust
pub enum DocumentGroup { Assets, Sprites, GeneratorInstances, Scenes, OverrideLayers, ExportProfiles }
```

### type:GroupRow

- **Owner:** UI

```rust
pub struct GroupRow { pub group: DocumentGroup, pub count: u32, pub children: Vec<RowKey> }
```
