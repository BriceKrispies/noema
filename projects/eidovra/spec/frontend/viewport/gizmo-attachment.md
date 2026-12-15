# Gizmo attachment: from the selection to a gizmo target

Owner: UI. `manipulation.md` §4.1 says the gizmo is attached to `selection.items`. This file is the total mapping from every `SelectionTarget` variant
(`interactions/selection-commands.md` §1) to a `ManipulationTarget` (`manipulation.md` §1), and the rule that turns the mapped items into a
`GizmoAttachment` (DEF-UI-R11-587). It is a pure function in `eidovra-view`.

## 1. Mapping of one item

`gizmo_target(document: &Document, item: &SelectionTarget) -> Option<ManipulationTarget>` has one row per variant of `SelectionTarget`. `None` means the
item is not spatial in the viewport: it has no gizmo. No row is an error.

| `SelectionTarget` variant | Result | Notes |
|---|---|---|
| `Node(n)` | `Some(StoredNode { asset, node })` when `n` is in `Asset.nodes`, `Some(GeneratedNode { asset, node })` when it exists only in the effective tree of a generator instance | the choice of `manipulation.md` §1; `asset` is the asset that owns `n` in `document` |
| `Bone(b)` | `Some(BoneRotation { asset, node, bone })` | `asset` and `node` are those of the skeleton that owns `b` (RIG) |
| `Chain(_)` | `None` | the IK handles are hit targets drawn by the overlay (`manipulation.md` §2.2), not a gizmo |
| `Socket(_)` | `None` | no transform command in this area |
| `Body(_)` | `None` | a body is dragged by its handle (`PhysicsBody`, §3.1), not by a gizmo |
| `Collider(c)` | `Some(PhysicsCollider { collider: c })` | `manipulation.md` §3.4 |
| `Constraint(_)` | `None` | |
| `KeyLight` | `Some(KeyLight)` | |
| `SceneObject(o)` | `Some(SceneObject { scene, object: o })` | `scene` is the scene that owns `o`; point and spot lights are scene objects |
| `Guide(g)` | `Some(Guide { sprite, guide: g })` | `sprite` is the active sprite |
| `Layer(_)`, `Frame(_)`, `Cel { .. }`, `Tag(_)`, `Tileset(_)`, `Tile(_)`, `PaletteEntry(_)` | `None` | structure of the sprite, not spatial |
| `Asset(_)`, `Material(_)`, `Key(_)`, `GenNode(_)` | `None` | `GenNode` is a graph node of a generator, not a node of the effective tree |

A "kind" in this file is the variant of `ManipulationTarget`, not of `SelectionTarget`: a `Node` that is stored and a `Node` that is generated are two kinds.

## 2. Attachment of the selection

`gizmo_attachment(document, items) -> (GizmoAttachment, Option<ViewportWarning>)`, with `m_i = gizmo_target(document, item_i)` for the items in order:

1. `items` is empty: if the active sprite has a non-empty pixel selection the result is `Single(PixelSelection { sprite })`, otherwise `None`; no warning. A
   non-empty `items` takes precedence over the pixel selection.
2. Every `m_i` is `None`: `None`, no warning. The gizmo is hidden and the status line is unchanged (a selection of layers, frames or palette entries is not an error).
3. Some `m_i` are `Some` and some are `None`, or the `Some` values are of more than one kind: `None` and the warning `GizmoMixedSelection`.
4. Every `m_i` is `Some` and all are of one kind: `Single(m)` for one item, `Multi(ms)` for two or more, in the order of `items`; no warning.

The release of a `Multi` is one `Command::Transaction` (`manipulation.md` §4.6).
