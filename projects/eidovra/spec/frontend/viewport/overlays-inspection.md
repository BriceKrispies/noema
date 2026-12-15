# Overlays, rulers, inspection modes and selection outlines

Owner: UI. Overlays are drawn by the GPU viewport (`eidovra-gpu`, REN) or by the egui painter
over the canvas. Overlays never change canonical output, never enter an export, and never change a
document. Where an overlay shows a value that comes from the canonical renderer or from the domain,
the value is read through a query; the overlay itself computes only display geometry. Colours are
those of `accessibility/colour-blind.md` §2 and the cues are those of its §7.

## 1. Overlay set

### type:OverlayKind

- **Owner:** UI

```rust
pub enum OverlayKind {
    Grid,               // §2
    Rulers,             // §3.1
    Guides,             // §3.2 (document guides of ASE `guide.*`)
    SelectionOutline,   // §8
    GeometryEdges,      // §6.1
    GeometryVertices,   // §6.1
    GeometryNormals,    // §6.1
    Skeleton,           // §6.2
    IkReach,            // manipulation.md §2.3
    Sockets,            // §6.5: RIG socket points
    ContactPoints,      // §6.5: RIG contact points (foot contacts)
    Colliders,          // §6.3
    Constraints,        // §6.5: PHY constraints and springs
    Anchors,            // §6.5: PHY anchored structures (attachment anchors)
    Forces,             // §6.4
    Displacement,       // §6.5: PHY displacement fields
    LightGizmos,        // §7
    Gizmos,             // manipulation.md §4
}

/// One boolean per kind, stored as a bit set so that OverlaySet is Copy and canonical.
pub struct OverlaySet(pub u32);   // bit i = OverlayKind variant with discriminant i; 18 kinds, bits 0 to 17
```

- `PixelProbe` is not an overlay kind. The pixel readout switch is `ViewportState.pixel_probe` alone
  (`viewport/state.md` §1.1, `commands.md` `cmd:viewport.set_pixel_probe`). One representation holds the value.

Defaults (`ViewportPrefs.overlays`, `viewport/state.md` §1.3): `Guides`, `SelectionOutline` and `Gizmos` on; all
others off. `Gizmos` is shown only when there is a gizmo target (`manipulation.md` §4.1).

The default set, restated: bit 2 (`Guides`), bit 3 (`SelectionOutline`) and bit 17 (`Gizmos`), that is 4 + 8 + 131072.

```noema overlay_set.default
def overlay_set.default :: overlay_set.
overlay_set.default := OverlaySet(131084).
```

Draw order (back to front). The order is fixed so that overlays stack the same way on every platform:

1. Canonical canvas (or GPU preview of it).
2. `Grid`.
3. `GeometryEdges`, `GeometryVertices`, `GeometryNormals`.
4. `Skeleton`, `IkReach`, `Sockets`, `ContactPoints`.
5. `Colliders`, `Constraints`, `Anchors`, `Forces`, `Displacement`.
6. `LightGizmos`.
7. `SelectionOutline`.
8. `Guides`.
9. `Gizmos`.
10. `Rulers` (outside the canvas rectangle, in the ruler strips).
11. Pixel probe readout, when `ViewportState.pixel_probe` is true (§5).

Compare mode (`manipulation.md` §6) hides `Gizmos`, and manipulation handles are not drawn while it is on. The
other overlays are drawn over the compare panes as they are drawn over the canvas.

## 2. Grid overlay

- Source: the sprite's `Grid` (ASE `grid.set`, `structure/grid-guides.md`): `origin`, `cell` (width, height in
  canonical pixels). The grid is drawn in canonical pixel units, so it is pixel-aligned at every zoom.
- Lines are drawn at canonical pixel boundaries `x = origin.x + k * cell.w` for every integer `k`
  whose screen position lies in the viewport, and likewise for `y`.
- **Visibility rule:** the grid is drawn only when one canonical pixel covers at least
  `GRID_MIN_PHYSICAL_PX = 4` device pixels (`z * s >= 4`, `s` the platform scale factor of `viewport/state.md` §3.4; the UI scale `u` does not enter). Below that the grid is hidden and the
  status line shows `ViewportWarning::GridHiddenAtZoom { physical_px }` (`viewport/state.md` §8), whose text is
  `Grid hidden at this zoom`. Pixel grid lines at 1 device pixel width are never blended with the canvas; they
  are drawn as solid lines of the grid colour.
- Colour: the sprite grid colour (ASE `GridSet.colour`), default `#808080` at alpha 0.5 composited
  over the canvas by the encoded-value rule of RAS for overlays. Major lines every
  `MAJOR_EVERY = 8` cells are drawn at alpha 0.8 (a value of brightness, not hue, so it stays
  readable without colour; `accessibility/colour-blind.md` §3).
- A grid that is hidden by `grid.set visible=false` is not drawn even if the overlay is on. The
  overlay's bit and the grid's flag are both required.

## 3. Rulers, guides and depth inspection

### 3.1 Rulers

- Two strips of `RULER_THICKNESS_PT = 16` logical points, one along the top and one along the left of
  the canvas rectangle. The strips are outside the canvas, so they never cover pixels.
- Ticks are at canonical pixel coordinates. Tick spacing is chosen from the table so that the
  spacing in logical points is at least `RULER_MIN_TICK_PT = 40`:

| Spacing (canonical px) | Used when `z * spacing >= 40` for the first time, searching the list in order |
|---|---|
| 1, 2, 4, 8, 16, 32, 64, 128, 256 | smallest value that satisfies the condition |

- Labels show canonical pixel coordinates from the origin (0,0) at the top-left of the canvas, as
  integers. Negative coordinates are shown with a minus sign.
- Ruler units are always canonical pixels. Metres are shown only in the Transform inspector (not
  in this area).
- Touch hit areas of the ruler strips are `TOUCH_HIT_MIN_PT = 32` points thick (`manipulation.md` §4.2 rule).

### 3.2 Guides

- Guides are the ASE guides (`guide.create`, `guide.move`, `guide.delete`, `structure/grid-guides.md`).
  The viewport draws them as lines spanning the canvas, colour `#56B4E9` (Okabe-Ito sky blue) with a
  dash pattern of 6 on, 4 off in logical points (`accessibility/colour-blind.md` §2).
- A guide is created by dragging from a ruler strip. Press on the ruler strip starts a
  guide drag (`interactions/state-machines.md` §3, `GuideDrag`). Release inside the canvas issues
  `guide.create` with the rounded canonical position; release over the ruler strip or outside the
  window issues no command.
- Guides are drawn up to `GUIDES_VISIBLE_MAX` (`viewport/state.md` §1.1). Extra guides are not drawn and the
  status line reports `GuidesTruncated { shown, total }`.

### 3.3 Depth inspection

### type:InspectMode

- **Owner:** UI

```rust
pub enum InspectMode {
    Normal,             // canonical colour output (or GPU preview)
    Depth,              // depth buffer as a luminance ramp (§3.3.1)
    Part,               // part ids as categorical colours (§3.3.2)
    Band,               // shading band index as a ramp (§3.3.3)
}
```

`Depth`, `Part` and `Band` read the canonical `RenderOutput` buffers of the viewport's request hash
(`viewport/state.md` §1.4.1). They are switched on without re-rendering when the buffers are already in the
derived store (`qry:render.cache_status`, REN). Otherwise the mode shows `Rendering` and requests
`render.canonical`.

#### 3.3.1 Depth ramp

For the visible canonical buffer with depth values `d(x, y)` (REN `DepthImage`, `NO_DEPTH` for
uncovered pixels), let `dmin` and `dmax` be the minimum and maximum of `d` over covered pixels (integers):

```
if no pixel is covered:
    every pixel shows the uncovered checkerboard; the ramp draws nothing and no range is reported
else if dmin == dmax:
    g(x, y) = 255 for every covered pixel          // one depth value is shown as nearest
else:
    g(x, y) = round_half_even(255 * (d - dmin) / (dmax - dmin))   // 0 = farthest, 255 = nearest
uncovered  = checkerboard of #FF00FF and #000000 with 4 by 4 pixel cells (pattern, not hue alone)
```

Depth increases toward the viewer (contracts.md §7.3), so 255 is nearest. The range is computed
over the visible buffer, so the ramp uses the full range for every view. The ramp is a display
value. It never writes to a buffer.

#### 3.3.2 Part colours

Part ids (`u16`, REN `RenderOutput.part`) map to categorical colours by the palette of
`accessibility/colour-blind.md` §2.1. Part id 0 is shown as grey `#808080`. For a part id `p >= 1`:

```
base(p)    = PART_BASE[(p - 1) mod 7]         // the seven chromatic Okabe-Ito colours in the order of colour-blind §2
variant(p) = ((p - 1) div 7) mod 2 == 1       // true: the lightness variant of colour-blind §2.1
period     = 14                                // the cycle repeats every 14 part ids
```

First ten part ids (the rest follow the same rule):

| Part id | Colour | Variant |
|---|---|---|
| 0 | `#808080` | none |
| 1 | `#E69F00` orange | no |
| 2 | `#56B4E9` sky blue | no |
| 3 | `#009E73` bluish green | no |
| 4 | `#F0E442` yellow | no |
| 5 | `#0072B2` blue | no |
| 6 | `#D55E00` vermillion | no |
| 7 | `#CC79A7` reddish purple | no |
| 8 | orange | yes |
| 9 | sky blue | yes |
| 10 | bluish green | yes |

Each part has its id printed in the PixelProbe readout (§5), so identity does not rely on colour.

#### 3.3.3 Band ramp

Band `b` in `0..B` maps to grey `g(b) = 0` when `B <= 1`, and `g(b) = round_half_even(255 * b / (B - 1))` when
`B >= 2`. `B` is the art direction's band count (`ART ShadingBands`). The probe shows the band number, so a
single band is identified by text, not by its grey.

### 3.4 Canonical and GPU display

When `preview == Gpu` (REN `PreviewMode`) the Normal mode is drawn from the GPU renderer. The GPU result equals the
canonical result bit for bit (ADR-0016), so the Normal mode of either preview shows the same values and no
tolerance applies. The Depth, Part and Band modes are always drawn from canonical buffers, because they are
derived values read from the stored `RenderOutput` (`rendering/gpu-capabilities.md`; contracts.md §13).

## 4. Layer isolation

### type:LayerIsolation

- **Owner:** UI

```rust
pub struct LayerIsolation {
    pub sprite: Id<Sprite>,             // ASE
    pub layers: OrdSet<Id<Layer>>,      // ASE; at most ISOLATION_LAYERS_MAX
    pub mode: IsolationMode,
}

pub enum IsolationMode {
    Only,       // display only the listed layers
    Hide,       // display everything except the listed layers
}
```

- **Isolation is a presentation filter (ADR-0987).** The viewport applies it to the composed display of the
  sprite's layers, using the ASE layer data and the RAS compositing rule, for both the canonical and the GPU
  presentation. It is not an input of any `RenderRequest`, of a canonical render, of an export, of a golden
  image or of a `PixelInspection` value. Because of this, the canonical request hash of a viewport
  (`viewport/state.md` §1.4.1) does not depend on `isolation`, and INV-UI-501 holds without exception.
- The display of isolated layers can therefore show a colour that differs from the canonical colour of the same
  pixel while isolation is on. The pixel readout (§5) shows the canonical value and labels the colour row
  `canonical`.
- Isolation changes neither layer properties nor the document. Nothing is written to `layer.set_properties`
  (the `visible` flag of a layer is untouched).
- Layers in `layers` that no longer exist are dropped on the next transition that reads the
  isolation; this is not an error. If the set becomes empty in `Only` mode, the canvas is drawn
  with no layers and the status line shows `ViewportWarning::IsolationNoLayers` (`Isolation: no layers`).
- Isolation of a group layer applies to its members (ASE `layer.group`, `structure/layers.md`).
- Clearing isolation is `cmd:viewport.isolate` with `isolation: None` (`commands.md` §2). There is no empty-list form.

## 5. Pixel inspection readout

When `ViewportState.pixel_probe` is true and the probe source of `viewport/state.md` §7.1 exists, the readout box
shows the canonical values of the probed pixel `(x, y)`. Field order and format are fixed:

| Row | Source | Format |
|---|---|---|
| Position | probe | `x, y` as integers |
| Colour | `PixelInspection.colour` | `#RRGGBBAA`, or `none`; labelled `canonical` while isolation is on |
| Palette index | `PixelInspection.palette_index` | integer, or `-` when not indexed |
| Band | `PixelInspection.band` | integer |
| Luminance | derived from `PixelInspection.colour` by the relative luminance of `accessibility/colour-blind.md` §8 | 3 decimals; `-` when uncovered |
| Depth | `PixelInspection.depth`, the `u32` depth code `DC` (`type:PixelInspection`, `rendering/commands.md` §1) | the integer `DC`, then the derived signed depth `DC - 2^31` in parentheses; `uncovered` when `DC` is `NO_DEPTH` (0) |
| Part, material | `PixelInspection.part`, `.material` | integers |
| Fragments | `PixelInspection.fragments` | integer |

- The depth row shows the code as read and the signed depth only as a value derived from it (`DC - 2^31`, computed in `i64`);
  the viewport never stores or compares the derived value, and the ramp of §3.3.1 uses the codes.
- The readout is computed by `qry:render.inspect_pixel` (REN) with `request` equal to
  `viewport_request_hash(state, binding, art)` (`viewport/state.md` §1.4.1) and `x`, `y` the probe position. It is
  never computed from GPU output.
- While the probe waits for a render, the row values show `...` and the status is `Rendering`
  (`ViewportStatus::Rendering { job, request }`).
- Out-of-bounds probes (outside the canvas) hide the readout box.
- The readout is refreshed at most once per UI frame; pointer moves within one frame coalesce to the last
  position (`interactions/state-machines.md` §6).
- With no probe source (§7.1 rule 3) the readout box is hidden, and so is the probe for keyboard-only users who have
  the canvas cursor off. The probe source is the canvas cursor when it is on, and the pointer position over the canvas
  otherwise (`viewport/state.md` §7.1; DEF-UI-R1-513). A keyboard-only user therefore reads the pixel under the cursor
  with the pointer outside the window (AC-UI-509.3).

## 6. Geometry, skeleton, collision and force overlays

### 6.1 Geometry overlays

- Source: the `Mesh3` or `Mesh2` of the selected node's geometry (GEO), read through `qry:geometry.*`
  (GEO) in the viewport's view transform.
- Edges: a line per mesh edge, width 1 physical pixel. The edge colour is `#FFFFFF` at alpha 0.75 over dark
  canvas, or `#000000` at alpha 0.75 over light canvas.
- **Edge colour rule:** the canvas luminance under an edge is the mean of the relative luminance `Y` (Rec. 709
  weights on linear values of the encoded colour, `accessibility/colour-blind.md` §8) over the canonical pixels
  that the edge's segment crosses and their 4-neighbours, excluding alpha-zero pixels. If no pixel qualifies, the
  mean is `0`. The edge is black when the mean is greater than `0.5` and white otherwise, so a tie at exactly
  `0.5` is white.
- **Cache key:** the edge colour of each segment is cached under the key `(render request hash, geometry content
  hash, view transform hash)`. It is recomputed only when one of the three changes. The cache is a derived
  computation in the DerivedStore (`ViewportDerived`, cross-area need in `_interfaces.md`).
- Vertices: 4 by 4 physical-pixel squares for vertices of the selection, 3 by 3 for others, shown
  only at `z >= 2`.
- Normals: a segment of `NORMAL_LENGTH_PX = 12` logical points from each vertex, ending in a filled dot of radius 2 logical points, shown only when the
  geometry overlay is on and the view is `Perspective` or `z >= 8`. The dot is the shape cue that tells a normal from an edge (`accessibility/colour-blind.md` §7).
- Colour of the three geometry overlays: the edge colour rule above, black or white by the luminance rule. They have no row in the pair test of
  `colour-blind.md` §6, because their colour is chosen from the canvas under them and bounded by AC-UI-609.2, and their cues are the rows of `colour-blind.md` §7
  (AC-UI-605.2).
- Overlays are drawn in the world-to-screen transform of the current view. For orthographic views
  the projection is REN's; for `Perspective` it is the perspective matrix of `viewport/state.md` §5.

### 6.2 Skeleton overlay

- Source: the `Skeleton` of the selected asset and the pose of the active `PoseEdit` (RIG
  `pose.*`), evaluated by the RIG pose query (`rigging/`), not recomputed here.
- Each bone is drawn as a line from head to tail with a 2-point-wide body and a joint circle of radius 3
  logical points at the head. Bone colours alternate by parent-chain depth between dark orange (even depth) and
  dark sky (odd depth), the variants of `#E69F00` and `#56B4E9` named in `accessibility/colour-blind.md` §2.2. The dash
  style alternates by depth as well (solid for even depth, dashed 4 on 2 off for odd depth), so a bone is identified
  without colour. The selected
  bone is drawn with a double outline (two lines, 2 px and 4 px) so it stays distinguishable in greyscale.
- Joint limits (RIG `JointLimit`) are drawn around the bone head with radius 24 logical points:
  - **Hinge** limits (a single rotation axis, RIG `JointLimit::Hinge`): a sector arc from the limit's `min` to
    its `max` angle, measured in the plane perpendicular to the hinge axis as projected into the view.
  - **Ball** limits (`JointLimit::Ball { swing_y, swing_z, twist_min, twist_max }` of `rigging/data-structures.md` §3.2, ADR-0552; `swing_y` and
    `swing_z` lie in `(0, RIG_SWING_MAX = 1.5]`, so the tangents are finite): the swing limit is drawn as the projected outline of the swing cone, an ellipse centred on the
    head whose two conjugate semi-diameters are `24 * tan(swing_y) * p(Y_b)` and `24 * tan(swing_z) * p(Z_b)` in logical points. `Y_b` and `Z_b` are the unit
    bone-local Y and Z axes in the posed world frame of the bone (RIG's swing angles `θ_y`, `θ_z` of `transform-fk.md` §3.3 are measured toward them), and `p(v)` is the
    component of the unit vector `v` in the view plane, in screen orientation. The swing along bone-local Y is therefore drawn along `p(Y_b)` and the swing along
    bone-local Z along `p(Z_b)` in every view: in an orthographic view `p` drops the component along the view direction `w` of `projection.md` §2, and in a
    Perspective view `p` drops the component along the eye direction at the head. When `p(Y_b)` and `p(Z_b)` are parallel the ellipse degenerates to a line segment, which
    is drawn as such. The twist range `[twist_min, twist_max]` is drawn as an arc of the same radius around the bone axis `X_b`.
  - A limit is drawn dashed (4 on, 2 off) when it is violated. The violated flag is read from the RIG query
    `qry:pose.limit_status` (`rigging/`, cross-area need in `_interfaces.md`), which returns one flag per joint.
- IK chains (`IkChain`) are drawn as a dashed polyline through the chain's joints; the target is
  drawn by the gizmo (`manipulation.md` §2).

### 6.3 Collision overlay

- Source: `Collider` of PHY, each drawn as its wireframe in the view transform. Shape kinds (`Sphere`,
  `Capsule`, `Box`, `ConvexHull`) are drawn as the projection of their edges; a sphere as a circle of
  its projected radius (PHY defines the shape kinds).
- Colour and cue by state (`accessibility/colour-blind.md` §2.2): static colliders `#404040`, a solid line of 1 px;
  kinematic colliders dark sky, a dashed line (4 on, 2 off); colliders in contact this step dark vermillion, a solid
  line of 2 px. The three states differ in pattern or width, so they are distinguishable in greyscale (AC-UI-510.2).
- The collision overlay reads the live sandbox state (`SimState`, session) or the baked recording
  (`SimRecording`, derived) at the current step index. It does not step the simulation.

### 6.4 Force overlay

- Source: `ForceField` (PHY) and the forces applied in the current step (`sim.apply_force`,
  `sim.apply_impulse` results as recorded in `SimState`).
- Arrow start: the force's application point (body centre for a field). Arrow length in logical
  points:

```
length_pt = clamp(FORCE_ARROW_PT_PER_NEWTON * |F|, FORCE_ARROW_MIN_PT, FORCE_ARROW_MAX_PT)
FORCE_ARROW_PT_PER_NEWTON = 0.5        // logical points per newton
FORCE_ARROW_MIN_PT = 8
FORCE_ARROW_MAX_PT = 256
```

- Impulses are drawn as the arrow of the impulse vector divided by `IMPULSE_ARROW_SCALE_S = 0.1`
  seconds, so an impulse and a force of equal magnitude per 0.1 s have equal arrow length.
- The overlay shows the numeric magnitude of the largest force at the cursor-free corner of the
  canvas as `max |F| = <value> N`, formatted with 2 significant digits.

### 6.5 Sockets, contacts, constraints, anchors and displacement

These categories cover brief sections 10 and 11 (`requirements/source-brief.md`). Each has a non-colour cue
(`accessibility/colour-blind.md` §7) and a requirement with an AC (`requirements.md`, REQ-UI-510).

| Category | Source | Drawn as | Colour | Cue besides colour |
|---|---|---|---|---|
| `Sockets` | RIG `Socket` of the selected asset | diamond of 8 logical points at the socket position, in the bone frame | `#404040` outline, no fill | diamond shape and label letter `S` |
| `ContactPoints` | RIG `ContactPoint` of the selected asset (foot contacts) | cross of 10 logical points | light purple | cross shape |
| `Constraints` | PHY `Constraint` and springs | straight line between the two attachment points; a spring is a zigzag of 6 segments | dark bluish green | dash 2 on 2 off for constraints; zigzag for springs |
| `Anchors` | PHY attachment anchor targets (anchored structures) | filled square of 6 logical points at the anchor | light purple | filled square shape and letter `A` |
| `Displacement` | PHY `sim.field_sample` at the body centres | arrow from each sampled body centre; length `clamp(DISPLACEMENT_PT_PER_M * |d|, 8, 256)` | dark blue | arrow length and numeric value of the largest displacement |

- `DISPLACEMENT_PT_PER_M = 8`: logical points per metre of displacement, clamped as above. Force arrows have a filled triangular head and displacement arrows an open chevron head
  (`accessibility/colour-blind.md` §7); both follow the same length rule.
- Forces (§6.4) are drawn in dark yellow and displacement arrows in dark blue (`accessibility/colour-blind.md` §2.2).
  The colours of every category of this section are those of the §2.2 table of that file, and no other colour is used
  for them.
- Socket and contact-point positions are read from RIG queries; anchors, constraints and displacement are read
  from PHY queries (`physics/queries.md`). None of them is recomputed here.
- Overlays of these categories are shown only in the workspaces that own them (rigging, physics); the overlay
  bits are independent, and the default is off.

## 7. Lighting previews

- Source: the key light, read with ART's `qry:artdir.key_light` (rulings-r1 R5.9; `ArtDirection.light` of ADR-0417).
  The `light.*` commands were withdrawn by ADR-0417, so the light is edited by ART's `cmd:artdir.set_light`
  (contract issue CI-UI-14 in `_interfaces.md`); `PreviewMode` comes from REN.
- `LightGizmos` draws, for the key light and for each point and spot light scene object of the active scene
  (`SceneObjectKind::Light`, rulings-r1 R9.1): a direction arrow from the light position (directional lights:
  from the view's edge) and, for point lights, a circle of the light's `radius` projected in the view.
  Colour `#F0E442` (Okabe-Ito yellow) with a 2-px outline `#000000`, so it has contrast on light and
  dark canvases.
- Preview mode switching (`render.request_preview`) changes only the presentation of the canvas (Canonical
  or Gpu). The lights used are those of the binding (`RenderSource` and the art direction).
- Moving a light handle is a manipulation (`manipulation.md` §4.6) with one command on release (CI-UI-14).

## 8. Selection outlines (marching ants)

This section is the specification of the selection outline drawn around a pixel selection
(`mask.*`, ASE) and around object selections (`selection.*`, UI).

### type:OutlineKey

- **Owner:** UI

The key of `UiState.outline_epochs` (section 8): `Mask(Id<Sprite>)` for a pixel selection and `Objects(Id<Document>)` for an object selection.

```rust
pub enum OutlineKey { Mask(Id<Sprite>), Objects(Id<Document>) }
```

### 8.1 Geometry

- The outline is the boundary of the selection region in canonical pixel edges. The boundary is the
  set of edges between a selected and an unselected pixel (or the canvas border), computed from the
  `RasterMask` (RAS) as directed edge loops, closed, and simplified by merging collinear unit edges.
- For a pixel selection the outline is drawn in screen space at the edge positions of
  `viewport/state.md` §3.4, so it always aligns with canonical pixel edges.
- For an object selection (`SelectionTarget`) the outline is the projection of the object's bounds in
  the view: a rectangle of the projected 2D bounding box, expanded by 1 logical point.

### 8.2 Dash pattern and motion

| Parameter | Pixel selection | Object selection |
|---|---|---|
| Stroke | 1 physical pixel, two passes: black then white | same |
| Dash length | `MARCH_DASH_PX = 4` physical pixels on, 4 off (period 8) | 6 logical points on, 3 off (period 9) |
| Phase advance | 1 period step per `MARCH_PERIOD_MS = 100` ms, clockwise on the outline | same |
| Phase formula | `floor(elapsed_ms / 100) mod 8` | `floor(elapsed_ms / 100) mod 9` |
| Phase for a new outline | 0 at creation | 0 at creation |
| Phase when reduced motion is on | constant 0; no timer is requested (§8.4) | same |

- **Clock.** `elapsed_ms` is `now - created_at`. `now` is the time of the last `Tick` (contracts.md §8), supplied
  to the view model as an explicit input; the wall clock is never read. `created_at` is a `Timestamp` stored per
  outline in `UiState.outline_epochs: OrdMap<OutlineKey, Timestamp>` (cross-area need in `_interfaces.md`),
  where `OutlineKey` is `Mask(Id<Sprite>)` for a pixel selection and `Objects(Id<Document>)` for an object
  selection. The entry is written when the selection of that kind changes, and removed when it becomes empty.
- **Redraw.** The viewport requests the next redraw with `Effect::Timer` at the next phase boundary
  (`TimerRequest` of contracts.md §5, cross-area need), not with a frame counter. The phase is the same at 30
  and 120 Hz because it is a function of time.
- Two-colour black and white stroke: the pattern is visible on any background because each dash
  has one dark and one light pass, not a hue (`accessibility/colour-blind.md` §4).

### 8.3 Multiple selections

- A pixel selection and an object selection can both be shown. Each has its own clock entry and its own period
  (§8.2), so their patterns differ.
- The outline of a floating selection being moved (ASE `mask.move`) is drawn at the moved position
  during the drag as a preview and at the committed position after release.

### 8.4 Reduced motion

When reduced motion is on (`accessibility/reduced-motion.md`), the outline is drawn with the same
dash pattern at phase 0 and does not move. No timer is requested for it. The outline is still
visible and identifiable from its pattern.

### 8.5 Limits

- Outline vertex count limit: `OUTLINE_VERTICES_MAX = 65 536`. A selection whose boundary exceeds
  it is drawn with its bounding box and the status line shows `ViewportWarning::OutlineSimplified`
  (`Outline simplified`). The selection itself is unchanged.
- Outline computation is a derived computation keyed by the mask's content hash (pixel selection) or by the
  selection's item set hash (object selection). It is stored in the `DerivedStore` under that key
  (`ViewportDerived`, cross-area need in `_interfaces.md`), not in the viewport's state, and it is recomputed only when the key changes.

## 9. Tiled Mode display (REQ-UI-520, REQ-ASE-053, ADR-1152, ADR-1201)

- **Source.** The viewport reads `TiledMode` for its bound sprite (`viewport/state.md` §1.6). For `Off` nothing below is drawn.
- **Copies.** With `w` and `h` the canvas size in canonical pixels, the viewport draws, besides the canvas at offset `(0, 0)`,
  copies of the same composite at offsets `(i * w, j * h)`. `i` ranges over `-TILED_RANGE..=TILED_RANGE` (8) when the mode is
  `Both` or `XAxis` and is `0` otherwise; `j` ranges over the same bounds when the mode is `Both` or `YAxis` and is `0`
  otherwise. Only the copies whose rectangle intersects the visible rectangle are drawn, and their number is
  `TiledDisplay.copies`. A copy is the stored `RenderOutput` of the central canvas drawn again at the offset, at full
  opacity, so a pixel of a copy equals the pixel of the canvas at the same position modulo `(w, h)`.
- **Layer.** The copies are canvas content: they are drawn at step 1 of the draw order of §1, before the grid. Every overlay
  of §1 is drawn for the central canvas only; the grid (§2) and the rulers (§3.1) keep their canvas-space positions and are
  not repeated per copy.
- **Pointer.** A pointer over a copy is outside the canvas: `qry:viewport.hit_test` reports `Canvas` with no pixel and its plane
  coordinate, and a gesture that starts or continues there is not refused: the draw, selection, move and paste commands wrap
  the plane cells into the canvas (`editor/pixel-editor/parity-gaps/tiled-drawing.md` §2, AC-ASE-809.2, ADR-1201).
- **Display only.** The copies are drawn and never written. They change no pixel of the canonical output, no command
  payload, no undo entry and no document hash; a drawing made over a copy writes the folded cell of the canvas and nothing
  else (ADR-1201). They are not part of any export or of the pixel probe
  readout. Zoom, pan and fit are unchanged by the mode: fit uses the canvas box alone (`state.md` §3.5).
- **Limit.** At most `TILED_COPIES_MAX = 288` copies are drawn, which is the count of mode `Both` at the range 8.
