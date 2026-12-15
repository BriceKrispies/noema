# Selection commands

Owner: UI. The `selection` namespace holds the commands that change what is selected in the active document. The
selection set is session state (rulings-r1 R10.1, ADR-0148): `SessionState.selection` holds one `SelectionSet` per
`(actor, document)`, so an agent's selection never disturbs the human's, and a command or MCP tool acts on the set of its
envelope's actor. `UiState` holds only the presentation of it: `UiState.selection_primary` (the primary item shown in
inspectors, that of the interactive actor only, ADR-0027), hover and the marquee in progress. The selection is not undoable and is never an input to a canonical render
(contracts.md §3). Pixel selections (`mask.*`) are ASE data and are
separate (`editor/pixel-editor/selection/commands.md`).

## 1. Types

Placement: `SelectionTarget` and `SelectionScope` are defined in the crate `eidovra-ui-model` (`architecture/crate-graph.md`, ADR-0022 item 1). `eidovra-core` holds them only as the values of `SessionState.selection` and does not define them, so the crate graph has no edge from `eidovra-ui-model` to `eidovra-core`.

### type:SelectionTarget

- **Owner:** UI

```rust
pub enum SelectionTarget {
    Node(Id<Node>),
    Bone(Id<Bone>),
    Chain(Id<IkChain>),
    Socket(Id<Socket>),                // RIG
    Body(BodyId),                      // PHY `BodyId` (physics/sandbox-control.md §2)
    Collider(ColliderId),              // PHY `ColliderId` (physics/sandbox-control.md §2.1)
    Constraint(Id<Constraint>),        // PHY
    KeyLight,                          // the art direction's key light, ART `LightConvention` (ADR-0417; CI-UI-14); not a scene object
    SceneObject(Id<SceneObject>),      // ENV scene objects, including point and spot lights (`SceneObjectKind::Light`, rulings-r1 R9.1)
    Layer(Id<Layer>),                  // ASE
    Frame(Id<Frame>),                  // ASE; a frame is a stored selection item (ADR-0148 item 2)
    Cel { layer: Id<Layer>, frame: Id<Frame> },
    Guide(Id<Guide>),
    Tag(Id<Tag>),                      // ASE; frame tags (frame-cel-management panel)
    Tileset(Id<Tileset>),              // ASE
    Tile(TileCoord),                   // RAS `type:TileCoord` (raster/pixel-buffer.md); a tile of the active tileset view
    PaletteEntry(u8),                  // RAS; the palette index of the document's active palette
    Asset(Id<Asset>),                  // DATA
    Material(Id<Material>),            // ART
    Key(Id<Keyframe>),                 // ANI
    GenNode(GenNodeKey),               // SYN `type:GenNodeKey` (synthesis/language/graph-model.md)
    TileLayer(Id<TileLayer>),          // ENV (environments/tile-layers.md; WG-6849, scene request CR-UI-scene-1)
    TileCell { layer: Id<TileLayer>, cell: CellCoord }, // ENV: one cell of a tile layer's grid
}
```

### type:CellCoord

- **Owner:** UI

```rust
pub struct CellCoord { pub c: i32, pub r: i32 }   // column and row of a tile layer's grid (environments/tile-layers.md section 2)
```

#### type:SelectionTargetKind

- **Owner:** UI

The variant name of `SelectionTarget` without its payload (`cmd:selection.select_all`), in the order of `SelectionTarget`.

```rust
pub enum SelectionTargetKind {
    Node,
    Bone,
    Chain,
    Socket,
    Body,
    Collider,
    Constraint,
    KeyLight,
    SceneObject,
    Layer,
    Frame,
    Cel,
    Guide,
    Tag,
    Tileset,
    Tile,
    PaletteEntry,
    Asset,
    Material,
    Key,
    GenNode,
    TileLayer,
    TileCell,
}
```

#### The table of variants (DEF-UI-R3-121, DEF-UI-R3-660)

This is the one table of `SelectionTarget` variants. A panel that selects a kind uses that variant of `selection.items`; no panel
keeps a local selection (the local mechanism of `panels/common.md` §5.4 and §5.5 is removed by the panels owner in the change that
accepts this table, as `panels/_interfaces.md` CR-2 states). The list order is the order in which `Range` and `select_all` walk
the kind. The derived order of the enum (contracts.md §6.1) orders items of different kinds by the variant order below.

| Variant | Id type | Owner | List order of the kind |
|---|---|---|---|
| `Node` | `Id<Node>` | DATA | node tree order of the asset (`data-model/`) |
| `Bone` | `Id<Bone>` | RIG | skeleton hierarchy order |
| `Chain` | `Id<IkChain>` | RIG | chain order of the skeleton |
| `Socket` | `Id<Socket>` | RIG | socket order of the skeleton |
| `Body` | `BodyId` | PHY | `BodyId` order (derived `Ord`) |
| `Collider` | `ColliderId` | PHY | `ColliderId` order |
| `Constraint` | `Id<Constraint>` | PHY | constraint order of the asset |
| `KeyLight` | none | ART | single item |
| `SceneObject` | `Id<SceneObject>` | ENV | `Scene` object order; point and spot lights are scene objects (ADR-0138, rulings-r1 R9.1) |
| `Layer` | `Id<Layer>` | ASE | document order of `structure/layers.md` |
| `Frame` | `Id<Frame>` | ASE | frame order of the sprite |
| `Cel` | `{ layer, frame }` | ASE | layer order, then frame order |
| `Guide` | `Id<Guide>` | ASE | guide creation order |
| `Tag` | `Id<Tag>` | ASE | tag order of the sprite |
| `Tileset` | `Id<Tileset>` | ASE | tileset order of the sprite |
| `Tile` | `TileCoord` | RAS | row-major order of tile coordinates |
| `PaletteEntry` | `u8` | RAS | palette index order |
| `Asset` | `Id<Asset>` | DATA | asset list order of the project |
| `Material` | `Id<Material>` | ART | material order of `ArtDirection` |
| `Key` | `Id<Keyframe>` | ANI | time order within the channel, then channel order |
| `GenNode` | `GenNodeKey` | SYN | graph node order of the generator |

- There is no `Light` variant: ADR-0138 and rulings-r1 R9.1 make additional lights scene objects, and the key light is `KeyLight`
  (ADR-0417).
- `Frame` and `Cel` are selection items, stored in `SelectionSet.items` in `SessionState.selection` like every other variant. They
  are not `UiState` and not UI-transient timeline state (ADR-0148 item 2, CI-UI-05).
- The variants of other owners carry only ids of their owner's types (ADR-0148 item 2); each is pruned by the membership rule
  SR-2 of §4.
- `Frame` and `Cel` are added because the viewport and timeline need to select them; ARCH accepts every variant that UI
  defines (ADR-0148 item 2). Point and spot lights are selected as `SceneObject` (rulings-r1 R9.1); `KeyLight` is the one
  light that is not a scene object.

### type:SelectionSet

- **Owner:** UI

```rust
pub struct SelectionSet {
    pub actor: ActorId,                // with `document`, the `SelectionKey` of the set in `SessionState.selection` (ADR-0148): one set per (actor, document)
    pub document: Id<Document>,
    pub items: OrdSet<SelectionTarget>,// ordered by SelectionTarget's derived order (contracts.md §6.1)
    pub anchor: Option<SelectionTarget>,  // the item the range extends from (Shift+click, Shift+Arrow)
    pub primary: Option<SelectionTarget>, // the primary item, the one the inspectors show; a member of `items` or None
}
```

- `primary` is presentation (rulings-r1 R10.1, R4.3). It is not stored in `SessionState.selection`: the stored value has
  `primary = None`. **Whose primary (DEF-UI-R11-582, ADR-0027).** `UiState.selection_primary` is the primary of the interactive actor only (the actor the shell
  stamps on envelopes built from UI input), because it is what the human's Inspector shows. A command that returns a `SelectionSet`, and
  `qry:selection.get`, fill `primary` for a set whose `actor` is the interactive actor from `UiState.selection_primary` of `document`. For a set of any other
  actor they derive it: the last item of `items` in list order, `None` when `items` is empty; that value is never stored. So a panel reads the set and its
  primary item from the one value `SelectionSet` (there is no separate `SelectionView` type), and an agent reads its own primary, never the human's.
  `cmd:selection.set_primary` from the interactive actor writes `UiState.selection_primary`; from any other actor it stores nothing.
- `items` is an ordered set, so the order is deterministic for Multi gizmos (`viewport/manipulation.md` §4.6).
- The selection is per actor and per document (ADR-0148). Switching documents switches the key; there is no shared selection
  across documents or actors.

### type:SelectionMode

- **Owner:** UI

```rust
pub enum SelectionMode {
    Replace,           // the selection becomes exactly the given items
    Add,               // union with the current items
    Toggle,            // symmetric difference with the current items
    Subtract,          // difference
    Range { to: SelectionTarget },  // every item between the anchor and `to`, in the list order of the target kind
}
```

### type:SelectionScope

- **Owner:** UI

```rust
pub enum SelectionScope {
    AllLights,   // every SceneObject of the active scene whose kind is `SceneObjectKind::Light` (rulings-r1 R9.1, ADR-0138)
}
```

- `AllLights` resolves to the list of `SelectionTarget::SceneObject` values of the light scene objects of the active scene,
  in the list order of ENV's `Scene` objects. It is resolved in the command that uses it, so the set is the one at that
  transition. It is never stored as a scope.

### type:SelectionError

- **Owner:** UI

```rust
pub enum SelectionError {
    NotInDocument { target: SelectionTarget },
    DocumentNotOpen { document: Id<Document> },
    RangeWithoutAnchor,
    RangeNotInList { target: SelectionTarget },
    LimitExceeded { what: SelectionLimit },
}
pub enum SelectionLimit { Items }  // SELECTION_ITEMS_MAX = 4096
```

- `SelectionError` is the typed error of §2 (contracts.md §16). Codes: `err:selection.not_in_document`,
  `err:selection.document_not_open`, `err:selection.range_without_anchor`, `err:selection.range_not_in_list`,
  `err:selection.limit_exceeded`.

## 2. Commands

### type:SelectionCommand — Payload enum of the `selection` namespace

- **Owner:** UI

One variant per `cmd:selection.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SelectionCommand {
    Set { document: Id<Document>, mode: SelectionMode, targets: Vec<SelectionTarget>, scope: Option<SelectionScope> },
    Clear { document: Id<Document> },
    Prune { document: Id<Document> },
    SetPrimary { document: Id<Document>, target: Option<SelectionTarget> },
    SelectAll { document: Id<Document>, kind: SelectionTargetKind },
    RemoveMissing { document: Id<Document> },
}
```

### cmd:selection.set — Change the selection

- **Satisfies:** REQ-UI-560, REQ-UI-561
- **Gating:** REQ-UI-560, REQ-UI-561
- **Effects:** none
- **Limits:** limit.ui_sel_items_max
- **Generator:** gen.SelectionSet
- **Payload:** `{ document: Id<Document>, mode: SelectionMode, targets: Vec<SelectionTarget>, scope: Option<SelectionScope> }`. For `Range`, `targets` is empty and `to` carries the end point. When `scope` is `Some(AllLights)`, the targets are the resolved light scene objects of §1 (`targets` is empty) and `mode` applies to them.
- **Result:** `SelectionSet` after the change.
- **Errors:** `err:selection.document_not_open`, `err:selection.not_in_document`, `err:selection.range_without_anchor`, `err:selection.range_not_in_list`, `err:selection.limit_exceeded`.
- **Undo:** None (UI).
- **Behaviour:**
  - `Replace`, `Add`, `Toggle`, `Subtract` act on `targets`. The anchor is set to the last target of `Replace`, `Add` and `Toggle`.
  - `Range { to }` takes the anchor and `to`, and selects every item of the same `SelectionTarget` kind between them in the list order of that kind (for layers and frames, the document order of `structure/layers.md`). The Range is applied as one `Replace` of the full range (DEF-UI-R1-553): the range never leaves a previous range partly selected.
  - Shift+Up and Shift+Down in the Layers and Timeline panels issue `Range` of one step, applied as `Replace` of the full range from the anchor (DEF-UI-R1-553). The range is recomputed from the anchor and the new focused item at every step, so a range that shrinks or reverses direction leaves no item behind.
  - **Anchor without Shift (DEF-UI-R1-553).** A plain arrow moves item focus only: it issues no selection command and does not change the anchor. The anchor is changed only by `Replace`, `Add` and `Toggle` (a click, Ctrl-click or Space). So after a click on row 3, Shift+Down twice selects rows 3 to 5 and a plain arrow followed by Shift+Up still extends from row 3.
- **Surfaces:** UI: element `panel.layers.item` (click, Ctrl-click for Toggle, Shift-click for Range), element `panel.viewport.select`; keyboard `Shift+Up`, `Shift+Down` (Layers and Timeline focus); MCP tool `selection_set`; CLI `eidovra selection set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-560` |
| 2 | `\+ selection.targets_in_document(State, Document, selection.resolved(State, Document, Targets, Scope))` | `err:selection.not_in_document` | `REQ-UI-560`, `AC-UI-560.2` |
| 3 | `mode.is_range(Mode) and selection.anchor(State, Actor, Document) == None()` | `err:selection.range_without_anchor` | `INV-UI-561`, `REQ-UI-560` |
| 4 | `mode.is_range(Mode) and \+ selection.range_end_in_anchor_list(State, Actor, Document, Mode)` | `err:selection.range_not_in_list` | `REQ-UI-560` |
| 5 | `array.len(selection.set_items(State, Actor, Document, Mode, Targets, Scope)) > limit.ui_sel_items_max` | `err:selection.limit_exceeded` | `REQ-UI-561`, `AC-UI-561.2` |
| 6 | `true` | `ok(active.after_set(selection.set_state(State, Actor, Document, Mode, Targets, Scope), Actor, Document, Mode, Targets), selection.view(selection.set_state(State, Actor, Document, Mode, Targets, Scope), Actor, Document), [])` | `REQ-UI-560`, `AC-UI-560.1`, `AC-UI-560.3`, ADR-1163 |

The payload fields are the variables `Document`, `Mode`, `Targets` and `Scope`; `State` is the application state before the command and `Actor` the actor of the command
envelope. The rows are tested in the order of the `Errors` field; the document check is first, since membership is defined on an open document, so a closed document is refused before any target is read.
Helpers: `selection_of(session(S), A, D)` is the `SelectionSet` of actor `A` for document `D` (ADR-0148; empty when absent, WG-6877). `selection.layer_walk(Sp, Ids, I)` lists the layers of the sprite from the sibling list `Ids` from index `I` in depth-first order by an explicit stack (`selection.layer_walk_go`, a tail call, a loop in the build) that stops when the stack is empty; the layer tree is acyclic (INV-ASE-401) and holds at most `limit.layer_count_max` (`structure/layers.md`), so the walk takes at most that many steps, and a layer id the sprite does not hold reads as `layer.vacant`, which has no children (WG-6877). `selection.resolved(S, D, Ts, Sc)` is `Ts` when `Sc` is
`None()`, and when `Sc` is `Some(AllLights())` it is the `SceneObject` targets of the light scene objects of the active scene of `D`, in ENV's list order (section 1).
`selection.targets_in_document(S, D, Ts)` holds when every target of `Ts` is an item of `D` of its kind. `selection.in_list(S, D, T)` holds when `T` is an item of the list of its kind
in `D` (section 1 list order). `selection.range_end_in_anchor_list(S, A, D, M)` holds when `mode.range_end(M)` is an item of the list of the kind of `selection.anchor(S, A, D)` in `D`
(section 1 list order): a Range whose end is of another kind than its anchor is therefore refused with `range_not_in_list`, since the end is not in the anchor's list. `mode.is_range(M)` holds when `M` is `Range { to }`; `mode.range_end(M)` is `to`. `selection.anchor(S, A, D)` is the `anchor` of
`selection_of(session(S), A, D)`, `None()` when absent. `selection.set_items(S, A, D, M, Ts, Sc)` is the ordered item list of the set after `M` is applied to the resolved targets:
the set operation of `Replace`, `Add`, `Toggle` and `Subtract`, and for `Range` one `Replace` of the list items from the anchor to `to`. `selection.set_state(S, A, D, M, Ts, Sc)` is `S`
with the set of `A` for `D` holding `selection.set_items(...)`, its anchor set to the last target of `Replace`, `Add` and `Toggle` (unchanged otherwise), and its stored `primary` `None`;
when `A` is the interactive actor, `UiState.selection_primary` of `D` follows the rule of `cmd:selection.set_primary`. `selection.view(S, A, D)` is the `SelectionSet` of `A` for `D` with
`primary` derived as section 1 states.

**The helpers as definitions (WG-6784).** The block below states the helpers of the paragraph above. The list of a kind (`selection.kind_list`) follows the table of section 1 for the kinds whose items the document holds directly: `Layer` (pre-order of `root_layers` and each group's `children`, over the sprites of the document in key order), `Frame` (`frame_order`), `Cel` (layer order, then frame order, the pairs that have a cel), `Guide`, `Tag` and `Tileset` (key order, which is the order of creation for allocated ids), `PaletteEntry` (indices `0` to the length of the palette of the document's active sprite, minus one), `Asset` (key order), `SceneObject` (each scene of the document in key order, its `object_order`) and `KeyLight` (the single item). The other kinds (`Node`, `Bone`, `Chain`, `Socket`, `Body`, `Collider`, `Constraint`, `Tile`, `Material`, `Key`, `GenNode`) have an empty list in this version, so a target of those kinds is refused with `err:selection.not_in_document` until their lists are stated (ledger WG-6784; WG-6832). The document has no active scene in the state, so `AllLights` resolves to the light objects of every scene of the document in that order (ledger WG-6784). After the set, an anchor that is no longer an item is `None()` (INV-UI-561), and the "last item" of the primary rule is the last of the set's items in their stored order. A `Replace` of the interactive actor while the document has no primary makes the first item of the new set the primary, so the first click on an item gives the inspectors and editors an item to show; the rule of `cmd:selection.set_primary` covers only a primary that is removed and does not forbid it (ledger WG-6784, row 14).

```noema selection.set
def selection.no_items :: set(selection_target).
selection.no_items := set.empty().

def selection.no_targets :: array(selection_target).
selection.no_targets := array.empty().

def selection.empty_set :: actor_id -> id(document) -> selection_set.
selection.empty_set(A, D) := SelectionSet(A, D, selection.no_items, None(), None()).

def selection_of :: session_state -> actor_id -> id(document) -> selection_set.
selection_of(Ss, A, D) :=
    case(map.find(selection(Ss), SelectionKey(A, D)), [ Some(X) => X, None() => selection.empty_set(A, D) ]).

def selection.layer_record :: sprite -> id(layer) -> layer.
selection.layer_record(Sp, L) := case(map.find(layers(Sp), L), [ Some(Ly) => Ly, None() => layer.vacant(L) ]).

def selection.rev_ids :: array(id(layer)) -> int -> array(id(layer)).
selection.rev_ids(Ids, I) := array.tabulate(max(0, array.len(Ids) - I), K, array.at(Ids, array.len(Ids) - 1 - K)).

def selection.no_layers :: array(id(layer)).
selection.no_layers := array.empty().

def selection.insert_step :: set(selection_target) -> selection_target -> set(selection_target).
selection.insert_step(Acc, X) := set.insert(Acc, X).

def selection.remove_step :: set(selection_target) -> selection_target -> set(selection_target).
selection.remove_step(Acc, X) := set.remove(Acc, X).

def selection.toggle_step :: set(selection_target) -> selection_target -> set(selection_target).
selection.toggle_step(Acc, X) := ( set.has(Acc, X) -> set.remove(Acc, X) ; set.insert(Acc, X) ).

def selection.set_of :: array(selection_target) -> set(selection_target).
selection.set_of(Xs) := array.fold(Xs, selection.no_items, selection.insert_step).

def mode.is_range :: selection_mode -> bool.
mode.is_range(M) := case(M, [ Range(_) => true, _ => false ]).

def selection.anchor :: app_state -> actor_id -> id(document) -> option(selection_target).
selection.anchor(S, A, D) := anchor(selection_of(session(S), A, D)).

def selection.layer_walk_step :: sprite -> (array(id(layer)), array(id(layer))) -> int -> (array(id(layer)), array(id(layer))).
selection.layer_walk_step(Sp, Acc, J) :=
    Stack is fst(Acc),
    Out is snd(Acc),
    ( array.len(Stack) == 0 -> Acc
    ; Top is array.at(Stack, array.len(Stack) - 1),
      Rest is array.tabulate(array.len(Stack) - 1, K, array.at(Stack, K)),
      ( array.concat(Rest, selection.rev_ids(children(selection.layer_record(Sp, Top)), 0)), array.push(Out, Top) ) ).

def selection.layer_walk_go :: sprite -> (array(id(layer)), array(id(layer))) -> array(id(layer)).
selection.layer_walk_go(Sp, Acc) :=
    ( array.len(fst(Acc)) == 0 -> snd(Acc) ; selection.layer_walk_go(Sp, selection.layer_walk_step(Sp, Acc, 0)) ).

def selection.layer_walk :: sprite -> array(id(layer)) -> int -> array(id(layer)).
selection.layer_walk(Sp, Ids, I) := selection.layer_walk_go(Sp, (selection.rev_ids(Ids, I), selection.no_layers)).


def selection.has_cel :: sprite -> id(layer) -> id(frame) -> bool.
selection.has_cel(Sp, L, F) := array.any(map.values(cels(Sp)), C => layer(C) == L and frame(C) == F).

def selection.layer_cel_items :: sprite -> id(layer) -> array(selection_target).
selection.layer_cel_items(Sp, L) := array.map(array.filter(frame_order(Sp), F => selection.has_cel(Sp, L, F)), F => selection.cel_target(L, F)).

def selection.cel_step :: sprite -> array(id(layer)) -> array(selection_target) -> int -> array(selection_target).
selection.cel_step(Sp, Ls, Acc, J) := array.concat(Acc, selection.layer_cel_items(Sp, array.at(Ls, J))).

def selection.cel_items :: sprite -> array(id(layer)) -> int -> array(selection_target).
selection.cel_items(Sp, Ls, I) :=
    array.fold(selection.cel_step(Sp, Ls), selection.no_targets, array.tabulate(max(0, array.len(Ls) - I), J, I + J)).

def selection.sprite_items :: sprite -> selection_target -> array(selection_target).
selection.sprite_items(Sp, T) :=
    case(T, [ Layer(_) => array.map(selection.layer_walk(Sp, root_layers(Sp), 0), L => selection.layer_target(L))
            , Frame(_) => array.map(frame_order(Sp), F => selection.frame_target(F))
            , Cel(_, _) => selection.cel_items(Sp, selection.layer_walk(Sp, root_layers(Sp), 0), 0)
            , Guide(_) => array.map(map.keys(guides(Sp)), G => selection.guide_target(G))
            , Tag(_) => array.map(map.keys(tags(Sp)), G => selection.tag_target(G))
            , Tileset(_) => array.map(map.keys(tilesets(Sp)), G => selection.tileset_target(G))
            , _ => selection.no_targets ]).

def selection.sprites_step :: array(sprite) -> selection_target -> array(selection_target) -> int -> array(selection_target).
selection.sprites_step(Sps, T, Acc, J) := array.concat(Acc, selection.sprite_items(array.at(Sps, J), T)).

def selection.sprites_from :: array(sprite) -> selection_target -> int -> array(selection_target).
selection.sprites_from(Sps, T, I) :=
    array.fold(selection.sprites_step(Sps, T), selection.no_targets, array.tabulate(max(0, array.len(Sps) - I), J, I + J)).

def selection.sprites_items :: app_state -> id(document) -> selection_target -> array(selection_target).
selection.sprites_items(S, D, T) := selection.sprites_from(map.values(sprites(document_of(S, D))), T, 0).

def selection.palette_items :: app_state -> id(document) -> array(selection_target).
selection.palette_items(S, D) :=
    case(map.find(active(session(S)), D),
         [ None() => selection.no_targets
         , Some(Ac) => case(sprite(Ac),
                            [ None() => selection.no_targets
                            , Some(Sp) => array.tabulate(array.len(entries(palette(sprite_of(S, D, Sp)))), I, selection.palette_target(I)) ]) ]).

def selection.is_light :: scene_object -> bool.
selection.is_light(O) := case(kind(O), [ Light(_) => true, _ => false ]).

def selection.object_is_light :: scene -> id(scene_object) -> bool.
selection.object_is_light(Sc, O) := case(map.find(objects(Sc), O), [ Some(Ob) => selection.is_light(Ob), None() => false ]).

def selection.scene_targets :: scene -> bool -> array(selection_target).
selection.scene_targets(Sc, LightsOnly) :=
    array.map(array.filter(object_order(Sc), O => (\+ LightsOnly) or selection.object_is_light(Sc, O)), O => selection.scene_object_target(O)).

def selection.scenes_step :: array(scene) -> bool -> array(selection_target) -> int -> array(selection_target).
selection.scenes_step(Scs, LightsOnly, Acc, J) := array.concat(Acc, selection.scene_targets(array.at(Scs, J), LightsOnly)).

def selection.scenes_from :: array(scene) -> bool -> int -> array(selection_target).
selection.scenes_from(Scs, LightsOnly, I) :=
    array.fold(selection.scenes_step(Scs, LightsOnly), selection.no_targets, array.tabulate(max(0, array.len(Scs) - I), J, I + J)).

def selection.scene_items :: app_state -> id(document) -> bool -> array(selection_target).
selection.scene_items(S, D, LightsOnly) := selection.scenes_from(map.values(scenes(document_of(S, D))), LightsOnly, 0).

def selection.layer_target :: id(layer) -> selection_target.
selection.layer_target(X) := Layer(X).

def selection.frame_target :: id(frame) -> selection_target.
selection.frame_target(X) := Frame(X).

def selection.cel_target :: id(layer) -> id(frame) -> selection_target.
selection.cel_target(L, F) := Cel(L, F).

def selection.guide_target :: id(guide) -> selection_target.
selection.guide_target(X) := Guide(X).

def selection.tag_target :: id(tag) -> selection_target.
selection.tag_target(X) := Tag(X).

def selection.tileset_target :: id(tileset) -> selection_target.
selection.tileset_target(X) := Tileset(X).

def selection.palette_target :: int -> selection_target.
selection.palette_target(I) := PaletteEntry(I).

def selection.scene_object_target :: id(scene_object) -> selection_target.
selection.scene_object_target(X) := SceneObject(X).

def selection.asset_target :: id(asset) -> selection_target.
selection.asset_target(X) := Asset(X).

def selection.kind_list :: app_state -> id(document) -> selection_target -> array(selection_target).
selection.kind_list(S, D, T) :=
    case(T, [ PaletteEntry(_) => selection.palette_items(S, D)
            , Asset(_) => array.map(map.keys(assets(document_of(S, D))), X => selection.asset_target(X))
            , SceneObject(_) => selection.scene_items(S, D, false)
            , KeyLight() => [KeyLight()]
            , Layer(_) => selection.sprites_items(S, D, T)
            , Frame(_) => selection.sprites_items(S, D, T)
            , Cel(_, _) => selection.sprites_items(S, D, T)
            , Guide(_) => selection.sprites_items(S, D, T)
            , Tag(_) => selection.sprites_items(S, D, T)
            , Tileset(_) => selection.sprites_items(S, D, T)
            , _ => selection.no_targets ]).

def selection.index_in :: array(selection_target) -> selection_target -> int -> int.
selection.index_in(L, T, I) := ( I >= array.len(L) -> 0 - 1 ; array.at(L, I) == T -> I ; selection.index_in(L, T, I + 1) ).

def selection.in_list :: app_state -> id(document) -> selection_target -> bool.
selection.in_list(S, D, T) := selection.index_in(selection.kind_list(S, D, T), T, 0) >= 0.

def selection.targets_in_document :: app_state -> id(document) -> array(selection_target) -> bool.
selection.targets_in_document(S, D, Ts) := array.all(Ts, T => selection.in_list(S, D, T)).

def selection.resolved :: app_state -> id(document) -> array(selection_target) -> option(selection_scope) -> array(selection_target).
selection.resolved(S, D, Ts, Sc) := case(Sc, [ None() => Ts, Some(_) => selection.scene_items(S, D, true) ]).

def selection.range_end_in_anchor_list :: app_state -> actor_id -> id(document) -> selection_mode -> bool.
selection.range_end_in_anchor_list(S, A, D, M) :=
    case(selection.anchor(S, A, D),
         [ None() => false
         , Some(An) => case(M, [ Range(To) => selection.index_in(selection.kind_list(S, D, An), To, 0) >= 0, _ => false ]) ]).

def selection.range_items :: app_state -> actor_id -> id(document) -> selection_target -> array(selection_target).
selection.range_items(S, A, D, To) :=
    case(selection.anchor(S, A, D),
         [ None() => selection.no_targets
         , Some(An) => ( L is selection.kind_list(S, D, An),
                         I is selection.index_in(L, An, 0),
                         J is selection.index_in(L, To, 0),
                         ( I < 0 or J < 0 -> selection.no_targets
                         ; array.map(array.range(( I < J -> I ; J ), ( I < J -> J ; I ) + 1), K => array.at(L, K)) ) ) ]).

def selection.set_items :: app_state -> actor_id -> id(document) -> selection_mode -> array(selection_target) -> option(selection_scope) -> array(selection_target).
selection.set_items(S, A, D, M, Ts, Sc) :=
    Cur is items(selection_of(session(S), A, D)),
    R is selection.resolved(S, D, Ts, Sc),
    set.elements(case(M,
        [ Replace() => selection.set_of(R)
        , Add() => array.fold(R, Cur, selection.insert_step)
        , Toggle() => array.fold(set.elements(selection.set_of(R)), Cur, selection.toggle_step)
        , Subtract() => array.fold(R, Cur, selection.remove_step)
        , Range(To) => selection.set_of(selection.range_items(S, A, D, To)) ])).

def session_state.with_selection :: session_state -> map(selection_key, selection_set) -> session_state.
session_state.with_selection(S, Value) :=
    SessionState(open_projects(S), documents(S), active_document(S), branch_bindings(S), Value, active(S), tool(S), tool_settings(S), colour(S), animation(S), anim_authoring(S), anim_audio(S), anim_paint_advance(S), active_timelapse(S), outfit_preview(S), skin_locks(S), sim(S), closed_documents(S), closed_retention_min(S), tiled_mode(S), pose_edit(S), jobs(S), effects_in_flight(S), cancelled_effects(S), last_command_per_actor(S), agent_sessions(S), permissions(S), persistence(S), recovery(S), timers(S), armed_wake(S), last_tick(S), gpu_timings(S), quit_requested(S), diag(S), startup(S), epoch(S)).

def ui_state.with_selection_primary :: ui_state -> map(id(document), selection_target) -> ui_state.
ui_state.with_selection_primary(U, Value) :=
    UiState(workspace(U), layouts(U), panel_states(U), focus(U), fullscreen(U), palette(U), modals(U), notifications(U), next_notification_id(U), next_modal_id(U), recent_commands(U), clock_seen(U), canvas_cursor(U), viewports(U), sync_groups(U), outline_epochs(U), Value, sampler_paused(U), pending_export(U), interaction(U), rail_overlay(U), keyboard_modality(U), nudge_burst(U), nudge_due(U), pending_eval(U), eval_due(U), prefs(U)).

def selection.primary_after :: app_state -> id(document) -> selection_mode -> array(selection_target) -> app_state.
selection.primary_after(S, D, M, Items) :=
    Prim is selection_primary(ui(S)),
    case(map.find(Prim, D),
         [ Some(P) => ( array.any(Items, X => X == P)
                        -> S
                        ; app_state.with_ui(S, ui_state.with_selection_primary(ui(S),
                              ( array.len(Items) > 0 -> map.insert(Prim, D, array.at(Items, array.len(Items) - 1)) ; map.remove(Prim, D) ))) )
         , None() => ( M == Replace() and array.len(Items) > 0
                       -> app_state.with_ui(S, ui_state.with_selection_primary(ui(S), map.insert(Prim, D, array.at(Items, 0))))
                       ; S ) ]).

def selection.anchor_after :: selection_mode -> array(selection_target) -> option(selection_target) -> array(selection_target) -> option(selection_target).
selection.anchor_after(M, R, Old, Items) :=
    A is case(M, [ Subtract() => Old, Range(_) => Old, _ => ( array.len(R) > 0 -> Some(array.at(R, array.len(R) - 1)) ; Old ) ]),
    case(A, [ None() => None(), Some(X) => ( array.any(Items, Y => Y == X) -> Some(X) ; None() ) ]).

def selection.set_state :: app_state -> actor_id -> id(document) -> selection_mode -> array(selection_target) -> option(selection_scope) -> app_state.
selection.set_state(S, A, D, M, Ts, Sc) :=
    Items is selection.set_items(S, A, D, M, Ts, Sc),
    Anchor is selection.anchor_after(M, selection.resolved(S, D, Ts, Sc), anchor(selection_of(session(S), A, D)), Items),
    S2 is app_state.with_session(S, session_state.with_selection(session(S),
              map.insert(selection(session(S)), SelectionKey(A, D), SelectionSet(A, D, selection.set_of(Items), Anchor, None())))),
    ( actor.is_user(A) -> selection.primary_after(S2, D, M, Items) ; S2 ).

def selection.view :: app_state -> actor_id -> id(document) -> selection_set.
selection.view(S, A, D) :=
    Set is selection_of(session(S), A, D),
    Els is set.elements(items(Set)),
    SelectionSet(A, D, items(Set), anchor(Set),
                 ( actor.is_user(A)
                   -> map.find(selection_primary(ui(S)), D)
                   ; ( array.len(Els) > 0 -> Some(array.at(Els, array.len(Els) - 1)) ; None() ) )).
```

**Active layer and cel (ADR-1163, item 4).** The active selection of the document (`state-model.md` section 2.3, `ActiveSelection`) follows the selection of the interactive actor. `active.after_set` is the state after the set, with `active[Document]` written only when `Actor` is `user` (`security/capabilities.md` section 3.1): for `Replace`, `Add` and `Toggle` from the last target of `Targets`, which is the anchor that `selection.set_state` stores; for `Range { to }` from `to`; for `Subtract` not at all. A target that is a layer sets `layer`, a frame sets `frame`, a cel sets `layer` and `frame`, and any other target leaves the entry unchanged (`active.with_target`, `state-model.md` section 2.3). `Targets` of a `Range` is empty, so the write uses `to`.

**Active item of `cmd:selection.set_primary` (ADR-1163, item 4).** The same write follows the primary target of the interactive actor: `active.after_primary` writes `active[Document]` from `Target` when `Actor` is `user` and `Target` is `Some`; a `None` target writes nothing.

```noema selection.active
def active.after_set :: app_state -> actor_id -> id(document) -> selection_mode -> array(selection_target) -> app_state.
active.after_set(State, A, D, M, Ts) :=
    ( actor.is_user(A)
      -> case(M, [ Subtract() => State,
                   Range(To) => active.written_target(State, D, To),
                   _ => ( array.len(Ts) > 0 -> active.written_target(State, D, array.at(Ts, array.len(Ts) - 1)) ; State ) ])
      ; State ).

def active.after_primary :: app_state -> actor_id -> id(document) -> option(selection_target) -> app_state.
active.after_primary(State, A, D, T) :=
    ( actor.is_user(A) -> case(T, [ None() => State, Some(X) => active.written_target(State, D, X) ]) ; State ).
```

```noema gen.SelectionSet
def gen.SelectionSet :: u64 -> u64 -> selection.payload.
gen.SelectionSet(Seed, Case) :=
    Payload(rand.range(seed.derive(Seed, "document"), Case, 0, 3),
            rand.pick(seed.derive(Seed, "mode"), Case, [Replace(), Add(), Toggle(), Subtract()]),
            rand.range(seed.derive(Seed, "count"), Case, 0, 16)).
```

The generator draws an index of the golden document set, a mode and a count of targets. The targets are flattened to the first `Count` items of that document's `Node` list (ledger, flatten).

### cmd:selection.clear — Empty the selection

- **Satisfies:** REQ-UI-560
- **Gating:** REQ-UI-560
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document> }`
- **Result:** `SelectionSet` (empty).
- **Errors:** `err:selection.document_not_open`.
- **Undo:** None (UI).
- **Surfaces:** UI: element `menu.edit.deselect`, shortcut `Ctrl+D` (element `shortcut.selection.deselect`); MCP tool `selection_clear`; CLI `eidovra selection clear`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-560` |
| 2 | `true` | `ok(selection.cleared(State, Actor, Document), selection.empty_set(Actor, Document), [])` | `REQ-UI-560`, `INV-UI-512` |

`State`, `Actor` and `Document` are as in `cmd:selection.set`. `selection.cleared(S, A, D)` is `S` with the set of `A` for `D` holding no items and no anchor; when `A` is the
interactive actor, `UiState.selection_primary` of `D` is `None()`, as the `cmd:selection.set_primary` rule gives for an empty set. `selection.empty_set(A, D)` is the empty
`SelectionSet` of `A` for `D` with `primary` `None()`.

### cmd:selection.prune — Drop selected items that no longer exist

- **Satisfies:** REQ-UI-561
- **Gating:** REQ-UI-561
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document> }`
- **Result:** `SelectionSet`.
- **Errors:** `err:selection.document_not_open`.
- **Undo:** None (UI).
- **Behaviour (DEF-UI-R1-552):** prune is not a separate state change. The document command that deletes items (for example `layer.delete`, `node.delete`, `frame.delete`) and the selection prune are one `Command::Transaction` (contracts.md §4), so the selection never names a missing item between two transitions. Standalone `selection.prune` is used only after a document load or a `Reset` event, where it drops items the loaded document does not contain.
- **Surfaces:** UI: none (internal, run by the shell after load); MCP tool `selection_prune`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-561` |
| 2 | `true` | `ok(selection.pruned(State, Actor, Document), selection.view(selection.pruned(State, Actor, Document), Actor, Document), [])` | `REQ-UI-561`, `INV-UI-560` |

`State`, `Actor` and `Document` are as in `cmd:selection.set`. `selection.pruned(S, A, D)` is `S` with the set of `A` for `D` keeping exactly the items that are in `D`
(`selection.targets_in_document(S, D, items)`), its anchor and primary following INV-UI-561 and INV-UI-512; for the interactive actor `UiState.selection_primary` is set as the
`cmd:selection.set_primary` rule states for a removal. `cmd:selection.prune` is the function that `cmd:selection.remove_missing` names as its alias (section 7).

### cmd:selection.set_primary — Set the primary selected item

- **Satisfies:** REQ-UI-560
- **Gating:** REQ-UI-560
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, target: Option<SelectionTarget> }`
- **Result:** `SelectionSet`.
- **Errors:** `err:selection.document_not_open`, `err:selection.not_in_document`.
- **Undo:** None (UI).
- **Behaviour:** the primary item is the one the Inspector shows. It must be a member of `items` or `None`. The command writes
  `UiState.selection_primary` of `document` (presentation, rulings-r1 R10.1) and changes nothing in `SessionState.selection`, when the envelope's actor is the interactive actor. From any other actor it
  writes nothing and returns the set with its derived primary (§1). A `cmd:selection.set`, `clear` or `prune` of the interactive actor's set that removes the primary item from `items`
  sets `selection_primary` to the last item of the resulting set in list order, or `None` when the set is empty (INV-UI-512). A command of another actor, and the prune of another actor's set, never read or write `selection_primary`.
- **Surfaces:** UI: element `panel.inspector.target`; MCP tool `selection_set_primary`; CLI `eidovra selection primary`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-560` |
| 2 | `\+ option.is_none(Target) and \+ set.has(selection.items(State, Actor, Document), option.value(Target))` | `err:selection.not_in_document` | `INV-UI-512` |
| 3 | `true` | `ok(active.after_primary(selection.with_primary(State, Actor, Document, Target), Actor, Document, Target), selection.view(selection.with_primary(State, Actor, Document, Target), Actor, Document), [])` | `REQ-UI-560`, `AC-UI-560.3`, `INV-UI-512`, ADR-1163 |

`State`, `Actor`, `Document` and `Target` (the `Option<SelectionTarget>` payload) are as in `cmd:selection.set`. `selection.items(S, A, D)` is the ordered item list of the set of `A`
for `D`. `selection.with_primary(S, A, D, T)` is `S` when `A` is not the interactive actor (nothing is stored), and otherwise `S` with `UiState.selection_primary` of `D` set to `T`
and the stored set unchanged. Row 1 is tested first, as in `cmd:selection.set`. Row 2 refuses a target that is not an item of the set, the membership that the command's text requires; the code is `not_in_document` as section 5 states.

## 3. Queries

### type:SelectionQuery — Payload enum of the `selection` namespace

- **Owner:** UI

One variant per `qry:selection.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SelectionQuery {
    Get { document: Id<Document> },
    Contains { document: Id<Document>, target: SelectionTarget },
}
```

### qry:selection.get — Read the selection

- **Satisfies:** REQ-UI-560, REQ-UI-561
- **Gating:** REQ-UI-560, REQ-UI-561
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`
- **Result:** `SelectionSet` of the actor of the query envelope for `document`; its `primary` is that actor's (§1, ADR-0027)
- **Errors:** `err:selection.document_not_open`
- **Surfaces:** MCP tool `selection_get`; CLI `eidovra selection show`; UI: none (panels read state).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-560` |
| 2 | `true` | `ok(selection.view(State, Actor, Document))` | `REQ-UI-560`, `AC-UI-560.3` |

`Actor` is the actor of the query envelope; `selection.view` is as in `cmd:selection.set`, so an agent reads its own primary and never the interactive actor's.

## 4. Invariants

- **INV-UI-560:** every item of `SelectionSet.items` is a member of the document named by `document`, or the set is pruned
  in the same transition that removed it (§2 `prune`). Verified by TEST-UI-560.
- **SR-2 (membership prune):** a command that removes an item from the document and the `cmd:selection.prune` of that item are one
  `Command::Transaction`, for the selection of every actor of the document (`architecture/state-model.md` §2.3, S10).
- The primary item is a member of `items` (INV-UI-512, defined in `requirements.md`).
- **INV-UI-561:** `anchor`, if present, is a member of `items`. A `Range` without an anchor is refused (`range_without_anchor`).

## 5. Error codes

| Code | Raised when | Details |
|---|---|---|
| `err:selection.not_in_document` | A target is not in the document (`cmd:selection.set`), or is not an item of the actor's set (`cmd:selection.set_primary`) | `target` |
| `err:selection.document_not_open` | The document is not open | `document` |
| `err:selection.range_without_anchor` | Range with no anchor | none |
| `err:selection.range_not_in_list` | The range end is not in the list of the anchor's kind (an end of another kind than the anchor is refused) | `target` |
| `err:selection.limit_exceeded` | More than `SELECTION_ITEMS_MAX` items | `what` |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.ui_sel_items_max` | `4096` | items of one `SelectionSet` | `REQ-UI-561` |

The constant `SELECTION_ITEMS_MAX` of section 1 is this value; architecture records the same number (`architecture/index.md`), and declares no `limit.` atom.

## 6. Cross-area dependencies

- ARCH accepts `Frame` and `Cel` as stored items of `SelectionSet.items` (ADR-0148 item 2); nothing about them is open. Light selection follows rulings-r1 R9.1 (point and spot lights are `SceneObject`, and `KeyLight` is
  ART's key light); DEF-ARCH-R1-500 is answered by that ruling.
- The selection key `(actor, document)` is ARCH's `SelectionKey` (`architecture/state-model.md` §2.3, ADR-0148); the primary
  item is the shell's `UiState.selection_primary` (CI-UI-11). The panels' local selection of `panels/common.md` §5.4 and §5.5 is
  removed by the panels owner now that §1 has the variants (DEF-UI-R3-660).

## 7. Additional commands and queries

### cmd:selection.select_all — Select every item of a kind

- **Satisfies:** REQ-UI-560
- **Gating:** REQ-UI-560, REQ-UI-561
- **Effects:** none
- **Limits:** limit.ui_sel_items_max
- **Payload:** `{ document: Id<Document>, kind: SelectionTargetKind }`, where `SelectionTargetKind` is the variant name of `SelectionTarget` without its payload.
- **Result:** `SelectionSet`.
- **Errors:** `err:selection.document_not_open`, `err:selection.limit_exceeded`.
- **Undo:** None (UI).
- **Behaviour:** `Replace` with every item of `kind` in the document, in list order, up to `SELECTION_ITEMS_MAX`; beyond that, `err:selection.limit_exceeded`.
- **Surfaces:** UI: element `menu.edit.select_all`, shortcut `Ctrl+A`; MCP tool `selection_select_all`; CLI `eidovra selection all`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-560` |
| 2 | `array.len(selection.kind_items(State, Document, Kind)) > limit.ui_sel_items_max` | `err:selection.limit_exceeded` | `REQ-UI-561` |
| 3 | `true` | `ok(selection.replaced(State, Actor, Document, Kind), selection.view(selection.replaced(State, Actor, Document, Kind), Actor, Document), [])` | `REQ-UI-560`, `REQ-UI-561` |

The payload fields are `Document` and `Kind` (the `SelectionTargetKind`); `State` and `Actor` are as in `cmd:selection.set`. `selection.kind_items(S, D, K)` is the items of kind `K`
of `D` in the list order of section 1. `selection.replaced(S, A, D, K)` is the state of `cmd:selection.set` with `Mode` `Replace` and the targets `selection.kind_items(S, D, K)`, with
no range and no scope.

### cmd:selection.remove_missing — Drop items the document no longer contains

- **Satisfies:** REQ-UI-561
- **Gating:** REQ-UI-561
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document> }`
- **Result:** `SelectionSet`.
- **Errors:** `err:selection.document_not_open`.
- **Undo:** None (UI).
- **Behaviour:** the same rule as `cmd:selection.prune` (§2). It is the form used after a document load, and it is an alias that names the same operation.
- **Surfaces:** MCP tool `selection_remove_missing`; UI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-561` |
| 2 | `true` | `ok(selection.pruned(State, Actor, Document), selection.view(selection.pruned(State, Actor, Document), Actor, Document), [])` | `REQ-UI-561`, `INV-UI-560` |

This is the same rule as `cmd:selection.prune` (section 2), with the same outcomes; the variables and helpers are as stated there.

### qry:selection.contains — Test membership

- **Satisfies:** REQ-UI-560
- **Gating:** REQ-UI-560
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, target: SelectionTarget }`
- **Result:** `bool`
- **Errors:** `err:selection.document_not_open`.
- **Surfaces:** MCP tool `selection_contains`; CLI `eidovra selection contains`; UI: none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:selection.document_not_open` | `REQ-UI-560` |
| 2 | `true` | `ok(set.has(selection.items(State, Actor, Document), Target))` | `REQ-UI-560` |

`Actor` is the actor of the query envelope. `selection.items` is as in `cmd:selection.set_primary`, so the membership test is over that actor's set. The Result is a `bool`.
