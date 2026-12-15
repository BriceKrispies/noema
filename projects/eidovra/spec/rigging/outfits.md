# Slots, attachments, skin sets, equipment and retargeting compatibility

Owner: RIG. Index: [index.md](index.md). Sockets are [data-structures.md](data-structures.md) §6; retarget maps are [retarget-locomotion.md](retarget-locomotion.md) §1; the animation of an active attachment is ANI
([../animation/unified-timeline.md](../animation/unified-timeline.md) §4, target `SlotAttachment`); instancing of assets in scenes is ENV; asset renders are REN.

A character is a body plus things that change: a sword in the hand, a helmet, a different jacket, a face. This file defines them once, as swappable **attachments** in **slots**, grouped into named **skin sets** (outfits), with weapons and armour built on the same mechanism
(ADR-1308). It adds no second hierarchy: a slot is a socket with a draw order and a list of things that can sit in it.

## 1. Terms

- **Slot** (`term:rig-slot`): A named place on a skeleton, defined by a socket, with a draw order and the attachments that may occupy it.
- **Attachment** (`term:rig-attachment`): One thing that can occupy a slot: a node of the asset, or another asset mounted on the socket.
- **Skin set** (`term:skin-set`): A named assignment of one attachment (or none) per slot; sets compose, so a base outfit and overlays make a character. Not to be confused with skin weights.
- **Equipment** (`term:rig-equipment`): An attachment that is another asset, such as a weapon or armour with its own geometry, clips and, when it deforms with the body, its own skin bound to the host's skeleton.
- **Compatibility report** (`term:retarget-report`): The verdict and the list of unmapped bones, chains and slots when one skeleton is retargeted onto another.

## 2. Types

```rust
/// Payload of `Component::Slots` (DATA, requested): at most one per asset, on the node that carries the Skeleton.
pub struct Slots {
    pub slots: OrdMap<Id<Slot>, Slot>,                     // at most RIG_MAX_SLOTS (128)
    pub sets: OrdMap<Id<SkinSet>, SkinSet>,                // at most RIG_MAX_SKIN_SETS (256)
    pub default_set: Option<Id<SkinSet>>,                  // the set used when an instance names none
}

pub struct Slot {
    pub id: Id<Slot>,                                      // prefix slt_
    pub name: RigName,                                     // unique among slots
    pub socket: Id<Socket>,                                // a socket of the same asset (data-structures.md §6.1)
    pub draw_order: i32,                                   // -10,000 ..= 10,000; lower draws first (behind); ties by slot id
    pub attachments: OrdMap<u32, Attachment>,              // key = ordinal, never reused within the slot; at most RIG_MAX_ATTACHMENTS_PER_SLOT (64)
    pub next_ordinal: u32,                                 // the ordinal the next attachment takes
    pub default: Option<u32>,                              // ordinal shown when no set or clip chooses; None: empty
}

pub struct Attachment {
    pub name: RigName,                                     // unique in the slot
    pub kind: AttachmentKind,
}

pub enum AttachmentKind {
    /// A node of the asset (a sprite mesh node, a Mesh3 node or any node). Shown only while attached; a node with its own Skin bound to this skeleton deforms with it, an unskinned node is carried rigidly at the socket frame.
    Node(Id<Node>),
    /// Another asset mounted on the socket. `bind` decides whether its skin follows the host skeleton.
    Asset { asset: Id<Asset>, bind: EquipmentBind },
}

pub enum EquipmentBind {
    Rigid,                                                 // the asset's root frame is placed at the socket frame; it animates by its own clips only
    FollowSkeleton { missing: MissingBones },              // the asset's skin bones are driven by the host bones with the same (role, side, ordinal) key
}
pub enum MissingBones { UseRest, FollowNearestMapped }     // unmapped equipment bone: stays at rest relative to its parent, or follows the nearest mapped ancestor

pub struct SkinSet {
    pub id: Id<SkinSet>,                                   // prefix oft_
    pub name: RigName,                                     // unique among sets
    pub includes: Vec<Id<SkinSet>>,                        // applied first, in order; at most 8; acyclic (INV-RIG-006)
    pub assign: OrdMap<Id<Slot>, SlotChoice>,             // applied after the includes
}
pub enum SlotChoice { Attachment(u32), Empty }              // Empty hides the slot; an ordinal must exist in the slot
pub struct OutfitPreview {                                     // AppState.outfit_preview (state-model.md): the value of cmd:rig.outfit_preview, session state
    pub asset: Id<Asset>,
    pub set: Option<Id<SkinSet>>,
    pub overrides: Vec<(Id<Slot>, SlotChoice)>,
}
```

Removing a slot, attachment, node or asset that something references is refused with the referrers (DATA reference rule Reject). Attachment ordinals are the stable key that clips and sets store, so reordering or renaming attachments never changes a clip.

## 3. Resolution

`resolve(slots, set, clip_values) -> Vec<ResolvedSlot>` is a pure function (`qry:rig.outfit_resolve`). For each slot, the occupant is chosen by this precedence, highest first:

| # | Source | Rule |
|---|---|---|
| 1 | an enabled `SlotAttachment { slot }` channel of the evaluated animation | its `Int` value: an ordinal that exists in the slot selects that attachment; `−1` selects empty; any other value is ignored (the next source applies) and reported as a warning `anim.slot_ordinal_missing` |
| 2 | the instance override | an instance (scene object, render binding) may name a skin set and per-slot choices (requested of ENV and REN); per-slot choices beat the instance's set |
| 3 | the active skin set | resolved as: the set's `includes` applied in list order, each recursively, then its own `assign`; a later assignment replaces an earlier one |
| 4 | the slot `default` | |
| 5 | nothing | the slot is empty |

The result lists, for each non-empty slot in ascending `(draw_order, slot id)`, `ResolvedSlot { slot, attachment: ordinal, kind, socket_frame: Transform (the evaluated world frame of the socket, transform-fk.md §4), draw_order }`. The renderer draws attachments in that order, over the body parts as the asset's own node order already places them
(a slot's `draw_order` is relative to other slots and to the asset body at order 0). Equipment assets contribute their own resolved slots recursively with the host socket frame as their root frame; the nesting depth is at most `RIG_MAX_EQUIPMENT_DEPTH` (4) and an asset never mounts itself (INV-RIG-006).

**Equipment skin binding.** `FollowSkeleton`: for each bone `e` of the equipment's skeleton, let `h` be the host bone with the same key `(role, side, ordinal)` (retarget-locomotion.md §1.1). The equipment bone's pose is the host bone's pose transferred by the retarget rule (retarget-locomotion.md §2.1) with the equipment-to-host `RetargetMap`; a bone without
a counterpart takes `MissingBones`: `UseRest` keeps its pose at identity, `FollowNearestMapped` copies the pose of its nearest mapped ancestor. The equipment's skin then deforms by LBS as usual, so armour bends with the wearer.

## 4. Commands (namespace `rig`)

All commands take `{ project, document, asset, node }` naming the skeleton's node, and are refused with `err:rig.no_skeleton` when the asset has none; those fields are written `Target` below.

### cmd:rig.slot_create — Create a slot

- **Satisfies:** REQ-RIG-120
- **Payload:** `RigCommand::SlotCreate` — `{ target: Target, name: RigName, socket: Id<Socket>, draw_order: i32 }`.
- **Result:** `Id<Slot>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:bone.name_invalid`, `err:rig.slot_name_taken`, `err:socket.not_found`, `err:rig.slot_invalid` (`field`), `err:rig.slot_limit_exceeded`.
- **Undo:** One step removes the slot.
- **Surfaces:** MCP `rig_slot_create`; CLI `eidovra rig slot create`; UI `ui:panel.anim_outfits` ("Add slot").

### cmd:rig.slot_update — Rename, re-seat or re-order a slot

- **Satisfies:** REQ-RIG-120
- **Payload:** `RigCommand::SlotUpdate` — `{ target: Target, slot: Id<Slot>, name: Option<RigName>, socket: Option<Id<Socket>>, draw_order: Option<i32>, default: Option<Option<u32>> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.slot_not_found`, `err:bone.name_invalid`, `err:rig.slot_name_taken`, `err:socket.not_found`, `err:rig.attachment_not_found`, `err:rig.slot_invalid`.
- **Undo:** One step restores the previous slot.
- **Surfaces:** MCP `rig_slot_update`; CLI `eidovra rig slot update`; UI `ui:panel.anim_outfits` (slot fields, drag to reorder draw order).

### cmd:rig.slot_remove — Remove a slot

- **Satisfies:** REQ-RIG-120
- **Payload:** `RigCommand::SlotRemove` — `{ target: Target, slot: Id<Slot> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.slot_not_found`, `err:rig.slot_in_use` (a skin set assigns it or a clip channel targets it; referrers listed).
- **Undo:** One step restores the slot with its attachments.
- **Surfaces:** MCP `rig_slot_remove`; CLI `eidovra rig slot remove`; UI `ui:panel.anim_outfits` (Delete).

### cmd:rig.attachment_add — Add an attachment to a slot

- **Satisfies:** REQ-RIG-121
- **Payload:** `RigCommand::AttachmentAdd` — `{ target: Target, slot: Id<Slot>, name: RigName, kind: AttachmentKind }`.
- **Result:** `u32`, the new ordinal.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.slot_not_found`, `err:bone.name_invalid`, `err:rig.attachment_name_taken`, `err:node.not_found`, `err:asset.not_found`, `err:rig.attachment_invalid` (`reason`: `self_mount`, `cycle`, `depth`, `skin_other_skeleton`), `err:rig.attachment_limit_exceeded`.
- **Undo:** One step removes the attachment (the ordinal counter is restored).
- **Surfaces:** MCP `rig_attachment_add`; CLI `eidovra rig attachment add`; UI `ui:panel.anim_outfits` ("Add attachment", drop of a node or asset on a slot).

### cmd:rig.attachment_update — Rename or replace an attachment

- **Satisfies:** REQ-RIG-121
- **Payload:** `RigCommand::AttachmentUpdate` — `{ target: Target, slot: Id<Slot>, ordinal: u32, name: Option<RigName>, kind: Option<AttachmentKind> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.slot_not_found`, `err:rig.attachment_not_found`, `err:bone.name_invalid`, `err:rig.attachment_name_taken`, `err:rig.attachment_invalid`.
- **Undo:** One step restores the previous attachment.
- **Surfaces:** MCP `rig_attachment_update`; CLI `eidovra rig attachment update`; UI `ui:panel.anim_outfits` (attachment fields).

### cmd:rig.attachment_remove — Remove an attachment

- **Satisfies:** REQ-RIG-121
- **Payload:** `RigCommand::AttachmentRemove` — `{ target: Target, slot: Id<Slot>, ordinal: u32 }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.slot_not_found`, `err:rig.attachment_not_found`, `err:rig.attachment_in_use` (a set assigns it, it is the slot default, or a key of a clip channel holds its ordinal; referrers listed).
- **Undo:** One step restores it at the same ordinal.
- **Surfaces:** MCP `rig_attachment_remove`; CLI `eidovra rig attachment remove`; UI `ui:panel.anim_outfits` (Delete).

### cmd:rig.outfit_create — Create a skin set

- **Satisfies:** REQ-RIG-122
- **Payload:** `RigCommand::OutfitCreate` — `{ target: Target, name: RigName, includes: Vec<Id<SkinSet>>, assign: Vec<(Id<Slot>, SlotChoice)> }`.
- **Result:** `Id<SkinSet>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:bone.name_invalid`, `err:rig.outfit_name_taken`, `err:rig.outfit_not_found`, `err:rig.outfit_cycle`, `err:rig.slot_not_found`, `err:rig.attachment_not_found`, `err:rig.outfit_limit_exceeded`.
- **Undo:** One step removes the set.
- **Surfaces:** MCP `rig_outfit_create`; CLI `eidovra rig outfit create`; UI `ui:panel.anim_outfits` ("New skin set", "Duplicate").

### cmd:rig.outfit_set — Replace a skin set's name, includes and assignments

- **Satisfies:** REQ-RIG-122
- **Payload:** `RigCommand::OutfitSet` — `{ target: Target, set: Id<SkinSet>, name: Option<RigName>, includes: Option<Vec<Id<SkinSet>>>, assign: Option<Vec<(Id<Slot>, Option<SlotChoice>)>> }` (an assign entry with `None` removes the assignment; entries not mentioned are unchanged).
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.outfit_not_found`, `err:bone.name_invalid`, `err:rig.outfit_name_taken`, `err:rig.outfit_cycle`, `err:rig.slot_not_found`, `err:rig.attachment_not_found`.
- **Undo:** One step restores the previous set.
- **Surfaces:** MCP `rig_outfit_set`; CLI `eidovra rig outfit set`; UI `ui:panel.anim_outfits` (assignment cells), `ui:panel.viewport` (equip by drop).

### cmd:rig.outfit_delete — Delete a skin set

- **Satisfies:** REQ-RIG-122
- **Payload:** `RigCommand::OutfitDelete` — `{ target: Target, set: Id<SkinSet> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.outfit_not_found`, `err:rig.outfit_in_use` (another set includes it, it is the default, or an instance names it).
- **Undo:** One step restores the set.
- **Surfaces:** MCP `rig_outfit_delete`; CLI `eidovra rig outfit delete`; UI `ui:panel.anim_outfits` (Delete).

### cmd:rig.outfit_set_default — Choose the default skin set

- **Satisfies:** REQ-RIG-122
- **Payload:** `RigCommand::OutfitSetDefault` — `{ target: Target, set: Option<Id<SkinSet>> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:rig.outfit_not_found`.
- **Undo:** One step restores the previous default.
- **Surfaces:** MCP `rig_outfit_set_default`; CLI `eidovra rig outfit default`; UI `ui:panel.anim_outfits` (context menu "Make default").

### cmd:rig.outfit_preview — Preview a skin set in the viewport

- **Satisfies:** REQ-RIG-122
- **Payload:** `RigCommand::OutfitPreview` — `{ document: Id<Document>, asset: Id<Asset>, set: Option<Id<SkinSet>>, overrides: Vec<(Id<Slot>, SlotChoice)> }`.
- **Result:** `()`.
- **Errors:** err:document.not_found, err:document.not_open, err:asset.not_found, `err:rig.outfit_not_found`, `err:rig.slot_not_found`, `err:rig.attachment_not_found`.
- **Undo:** none: session state beside `PoseEdit`, never in history, never persisted.
- **Surfaces:** MCP `rig_outfit_preview`; CLI `eidovra rig outfit preview`; UI `ui:panel.anim_outfits` (selecting a set row), `ui:panel.viewport`.

The preview takes the place of rows 2 and 3 of §3 for the viewport of that asset only; the document and every bake and export are unaffected.

### qry:rig.outfit_resolve — Which attachment occupies each slot

- **Satisfies:** REQ-RIG-122
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, set: Option<Id<SkinSet>>, overrides: Vec<(Id<Slot>, SlotChoice)>, clip: Option<Id<Clip>>, time: Option<TimeUs> }`.
- **Result:** `ResolvedOutfit { slots: Vec<ResolvedSlot>, warnings: Vec<ResolveWarning> }` as §3.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, `err:rig.no_skeleton`, `err:rig.outfit_not_found`, `err:clip.not_found`.

### qry:rig.outfit_list — Slots, attachments and sets of an asset

- **Satisfies:** REQ-RIG-120, REQ-RIG-122
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset> }`.
- **Result:** `Slots` (§2) with each attachment's referrer count.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, `err:rig.no_skeleton`.

## 5. Retargeting compatibility

`RetargetMap::new` already pairs bones by key and refuses `zero_height` and `no_pairs` (retarget-locomotion.md §1.2). Authors need a verdict before they retarget a clip or mount equipment, so the pairing is reported as a value.

### qry:rig.retarget_report — Compare two skeletons for retargeting

- **Satisfies:** REQ-RIG-123
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, source_asset: Id<Asset>, source_node: Id<Node>, destination_asset: Id<Asset>, destination_node: Id<Node> }`.
- **Result:** `RetargetReport { verdict: CompatVerdict, mapped_bones: u32, source_bones: u32, unmapped_source: Vec<Id<Bone>>, unmapped_destination: Vec<Id<Bone>>, unmapped_chains: Vec<RigName>, unmapped_slots: Vec<RigName>, scale: f64, rest_delta_max_angle: f64, warnings: Vec<CompatWarning> }`, with `CompatVerdict { Full, Partial, Incompatible }` and `CompatWarning { ProportionRatio { ratio: f64 }, RestPoseDiffers { bone: Id<Bone>, angle: f64 }, JointLimitNarrower { bone: Id<Bone> } }`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`.

Verdict: `Incompatible` when `RetargetMap::new` fails (no pairs or zero height) or fewer than half of the source bones are mapped; `Full` when every source bone with a role other than `Other` is mapped and every source chain has a destination chain (M3) and every source slot has a destination slot of the same name;
`Partial` otherwise. `ProportionRatio` is reported when `scale` is outside `[0.25, 4]`; `RestPoseDiffers` for each mapped bone whose `rest_delta` angle exceeds 0.35 rad (about 20 degrees), listed by decreasing angle; `JointLimitNarrower` where the destination's limit range is strictly inside the source's.
`rest_delta_max_angle` is the largest `rest_delta` angle. The report is a pure function of the two skeletons and never blocks `cmd:clip.retarget` or `cmd:pose.retarget`; those commands apply their `unmapped` policy and report what they dropped.

## 6. Limits

| Name | Value | Unit | Enforced by | Error |
|---|---|---|---|---|
| `RIG_MAX_SLOTS` | 128 | slots per asset | `rig.slot_create` | `err:rig.slot_limit_exceeded` |
| `RIG_MAX_ATTACHMENTS_PER_SLOT` | 64 | attachments | `rig.attachment_add` | `err:rig.attachment_limit_exceeded` |
| `RIG_MAX_SKIN_SETS` | 256 | sets per asset | `rig.outfit_create` | `err:rig.outfit_limit_exceeded` |
| `RIG_MAX_EQUIPMENT_DEPTH` | 4 | levels | `rig.attachment_add`, `rig.attachment_update` | `err:rig.attachment_invalid` (`depth`) |

## 7. Requirements

### REQ-RIG-120 — Slots are sockets with a draw order

- **Statement:** A slot references an existing socket, has a unique name and a bounded draw order, keeps stable attachment ordinals that are never reused, and cannot be removed while a set or clip refers to it.
- **Priority:** must

#### AC-RIG-120.1 — Ordinals are stable

- **Criterion:** After adding attachments 0, 1, 2 to a slot, removing 1 and adding another, the new attachment has ordinal 3 (not 1); renaming attachment 2 leaves its ordinal and every set and clip key unchanged; undo of the add restores `next_ordinal` to 3.
- **Verification:** unit
- **Class:** exact

#### AC-RIG-120.2 — Gates

- **Criterion:** `cmd:rig.slot_create` is refused with `err:socket.not_found` for a socket of another asset, with `err:rig.slot_name_taken` for a duplicate name, with `err:rig.slot_invalid` for `draw_order` 10,001, and with `err:rig.slot_limit_exceeded` for the 129th; `cmd:rig.slot_remove` of a slot assigned by a set is refused with `err:rig.slot_in_use`; in each case the document is unchanged.
- **Verification:** unit
- **Class:** exact

### REQ-RIG-121 — Attachments are nodes or mounted assets and cannot form cycles

- **Statement:** An attachment is a node of the asset or an asset mounted with a bind mode; an asset never mounts itself directly or through equipment, nesting is at most 4 deep, and a node with a skin bound to another skeleton is refused.
- **Priority:** must

#### AC-RIG-121.1 — Cycles and depth

- **Criterion:** Mounting asset A on A, mounting B on A when A is mounted on B (directly or through up to 3 levels), and a fifth level are each refused with `err:rig.attachment_invalid` (`reason` `self_mount`, `cycle`, `depth`); 1,000 generated mount graphs never store a cycle.
- **Verification:** property
- **Class:** exact

#### AC-RIG-121.2 — Equipment follows the wearer

- **Criterion:** An armour asset with a skin bound to a skeleton whose bones match the host's keys, mounted with `FollowSkeleton`, has bone poses equal (within 1.0e-12) to the retargeted host poses for 200 generated poses; an armour bone with no counterpart stays at identity under `UseRest` and copies its nearest mapped ancestor's pose under `FollowNearestMapped`.
- **Verification:** property
- **Class:** approximate

### REQ-RIG-122 — Skin sets resolve by one fixed precedence

- **Statement:** The occupant of every slot is decided by the precedence table of §3 (animated attachment channel, instance override, active set with includes, slot default, empty), deterministically, and includes are acyclic.
- **Priority:** must

#### AC-RIG-122.1 — Precedence

- **Criterion:** With a slot default 0, a set assigning 1 and a clip channel keyed to 2 at time T: the resolution is 2 at T, 1 when the channel is disabled, and 0 when no set is active; an animated value of `−1` resolves to empty; an animated ordinal that does not exist resolves to the next source and reports the warning `anim.slot_ordinal_missing`.
- **Verification:** unit
- **Class:** exact

#### AC-RIG-122.2 — Includes

- **Criterion:** A set that includes base B (assigning slots head and body) and assigns body itself resolves head from B and body from itself; a set including itself, or two sets including each other, is refused with `err:rig.outfit_cycle`; 1,000 generated include graphs never store a cycle.
- **Verification:** property
- **Class:** exact

#### AC-RIG-122.3 — Preview is session only

- **Criterion:** 100 `cmd:rig.outfit_preview` commands leave the undo count and revision unchanged and a bake request hash unchanged; `qry:rig.outfit_resolve` with the same arguments as the preview equals what the viewport resolves.
- **Verification:** integration
- **Class:** exact

### REQ-RIG-123 — A compatibility report precedes retargeting

- **Statement:** `qry:rig.retarget_report` returns the verdict and the unmapped sets by the stated thresholds and is a pure function of the two skeletons.
- **Priority:** should

#### AC-RIG-123.1 — Verdicts

- **Criterion:** Two identical skeletons give `Full` with no unmapped entries and scale 1.0; a destination missing one non-`Other` source bone gives `Partial` listing it; a destination with no matching key gives `Incompatible`; a destination 5 times taller gives a `ProportionRatio` warning of 5.0.
- **Verification:** unit
- **Class:** exact

### INV-RIG-006 — Include and mount graphs are acyclic

- **Statement:** For every stored asset set, the include graph of skin sets has no cycle, and the mount graph over assets (an edge from an asset to each asset mounted in its slots) has no cycle and no path longer than `RIG_MAX_EQUIPMENT_DEPTH` assets.
- **Verification:** property

### TEST-RIG-120 — Slots and attachments
- **Verifies:** AC-RIG-120.1, AC-RIG-120.2, AC-RIG-121.1, AC-RIG-121.2
- **Method:** property

### TEST-RIG-122 — Skin sets and resolution
- **Verifies:** AC-RIG-122.1, AC-RIG-122.2, AC-RIG-122.3, INV-RIG-006
- **Method:** property

### TEST-RIG-123 — Retarget report
- **Verifies:** AC-RIG-123.1
- **Method:** unit

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:rig.slot_not_found` | No slot with that id. | `slot` | REQ-RIG-120 |
| `err:rig.slot_name_taken` | Another slot has that name. | `name` | REQ-RIG-120 |
| `err:rig.slot_invalid` | A slot field is out of range. | `field` | REQ-RIG-120 |
| `err:rig.slot_limit_exceeded` | The asset holds `RIG_MAX_SLOTS` slots. | `limit` | REQ-RIG-120 |
| `err:rig.slot_in_use` | A skin set or clip refers to the slot. | `referrers` | REQ-RIG-120 |
| `err:rig.attachment_not_found` | No attachment with that ordinal in the slot. | `slot`, `ordinal` | REQ-RIG-121 |
| `err:rig.attachment_name_taken` | Another attachment of the slot has that name. | `name` | REQ-RIG-121 |
| `err:rig.attachment_invalid` | The attachment is a self-mount, forms a cycle, is too deep, or names a skin bound to another skeleton (`reason`). | `reason` | REQ-RIG-121 |
| `err:rig.attachment_limit_exceeded` | The slot holds `RIG_MAX_ATTACHMENTS_PER_SLOT` attachments. | `limit` | REQ-RIG-121 |
| `err:rig.attachment_in_use` | A set, the slot default or a clip key refers to the attachment. | `referrers` | REQ-RIG-121 |
| `err:rig.outfit_not_found` | No skin set with that id. | `set` | REQ-RIG-122 |
| `err:rig.outfit_name_taken` | Another skin set has that name. | `name` | REQ-RIG-122 |
| `err:rig.outfit_cycle` | The includes of the skin sets form a cycle. | `set` | REQ-RIG-122 |
| `err:rig.outfit_limit_exceeded` | The asset holds `RIG_MAX_SKIN_SETS` skin sets. | `limit` | REQ-RIG-122 |
| `err:rig.outfit_in_use` | Another set includes it, it is the default, or an instance names it. | `referrers` | REQ-RIG-122 |
