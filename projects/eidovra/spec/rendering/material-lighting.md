# Material channels, lighting, previews and baked light

Owner: REN. Identifiers REQ-REN-1420..1439, INV-REN-1420.., TEST-REN-1420... Decisions: ADR-1409 (channels are synchronized layers of a material group), ADR-1410 (light previews and presets never touch artwork), ADR-1411 (pixel-aware lighting shifts palette ramp steps). Open owner questions (saved forms) are in `tools/eidovra-spec/ledger-WG-6849-gen.md`. Frontend: `frontend/workspaces/material-lighting.md`, `frontend/panels/gen-material-channels.md`, `frontend/panels/gen-lighting.md`. The art direction (ramps, bands, dither, outlines, key light) is ART and REN existing (`rendering/art-direction/`, `lighting-shadows.md`); nothing here restates it.

## 1. Mapping of the brief

| Brief bullet | Section |
|---|---|
| Normal, height, depth, emission, roughness, metallic, occlusion and custom channels; painting and editing | 2, 3 |
| Automatic generation of supporting maps | 3.3 |
| Synchronized editing of related channels; channel drawing and visualisation modes | 3.2, 3.4 |
| Real-time previews; point, directional, spot, ambient lights; colour, intensity, attenuation | 4 |
| Dynamic shadows; animated lighting | 4.5, 4.6 |
| Interaction between independent scene objects; between 2D and 3D assets | 5 |
| Preview without changing artwork | 4.7 |
| Pixel-art aesthetics rather than smooth shading | 4.3 |
| Baking lighting and shadows into pixel art | 6.1 |
| Exporting channels, synchronized sheets and atlases | 6.2 |

## 2. Channels

```rust
pub enum ChannelKind {
    Normal,          // sprite-space normal, RGB (section 2.2)
    Height,          // Gray8, 0 = lowest, 255 = highest
    Depth,           // Gray8, mapped by the sprite's depth range (section 2.3)
    Emission,        // Gray8 intensity; the emitted colour is the colour channel pixel
    Roughness,       // Gray8, 0 = mirror-like, 255 = fully rough
    Metallic,        // Gray8, 0 = dielectric, 255 = metal
    Occlusion,       // Gray8, 255 = unoccluded
    Custom { name: SmolStr, encoding: CustomEncoding },   // name [a-z][a-z0-9_]{0,31}, unique in the group; Scalar8, Rgb8 or Mask1
}
```

### type:CustomEncoding

- **Owner:** REN

```rust
pub enum CustomEncoding { Scalar8, Rgb8, Mask1 }   // a custom channel is one Gray8 value, an RGB triple or a 1-bit mask
```

Every channel is stored as an ordinary image layer of the sprite (ADR-1409): Gray8 channels use the sprite's Grayscale or an RGBA layer whose R, G, B are equal (the layer's `channel` role says which), normals use RGBA with alpha 255 where the colour layer is opaque. A channel layer therefore has cels, frames, links, onion skin and undo like any layer; nothing stores a channel anywhere else.

### 2.1 Material group

```rust
pub struct MaterialGroup {
    pub id: Id<MaterialGroup>,                    // authored id, prefix `mgr_` (request to DATA)
    pub sprite: Id<Sprite>,
    pub colour: Id<Layer>,                        // the colour layer the channels belong to
    pub channels: OrdMap<ChannelKind, Id<Layer>>, // one layer per kind, all image layers of the same sprite
    pub sync: SyncPolicy,                         // Full (default) or ColourOnly (no automatic mirroring of geometry edits)
}
```

### type:SyncPolicy

- **Owner:** REN

```rust
pub enum SyncPolicy { Full, ColourOnly }   // Full (default), or ColourOnly: no automatic mirroring of geometry edits to the channels
```

The group is a document value attached to the sprite (saved form: owner question WG-6849-gen-5, recommendation: a sprite-level record keyed by layer ids). A layer is in at most one group and has one role.

### 2.2 Normal encoding

Sprite-space normal `n = (x, y, z)`, unit length, `x` right, `y` up, `z` toward the viewer, `z >= 0`. Stored colour `c_i = round_half_even((n_i * 0.5 + 0.5) * 255)` clamped to `0..=255`; flat is `(128, 128, 255)`. Decoding is `n_i = c_i / 127.5 - 1`, then renormalised by one `sqrt`; `z` is recomputed as `sqrt(max(0, 1 - x*x - y*y))` when the decoded vector has `z < 0`. Painting a normal tool writes quantised, renormalised values. This is the sprite-space convention of 2D lighting tools. It differs from the world-space export of 3D renders (`export/raster-maps.md` section 6); both are exported with their `space` named in the manifest.

### 2.3 Depth range

`DepthRange { near_m, far_m }` per group (default 0.0 and 1.0): channel value `v` means depth `near_m + (v / 255) * (far_m - near_m)` metres toward the viewer. Depth is used for depth-aware composition (`pixel-3d.md` section 6) and 2D shadows (section 4.5).

### REQ-REN-1420 — Channels are layers of one synchronized group

- **Statement:** A material group references a colour layer and at most one layer per channel kind, all layers of its sprite; every channel layer has the same set of frames, and for each frame the same cel rectangle and link structure, as the colour layer, at all times (INV-REN-1420); creating a group never changes colour pixels.
- **Priority:** must

#### AC-REN-1420.1 — Create group

- **Criterion:** `cmd:channel.group_create` on a 3-frame sprite with colour layer `body` and channels `[Normal, Height]` creates 2 channel layers with 3 frames each and cel rectangles equal to `body`'s, and the colour layer's pixel hash is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-3-frames-body")].
do := [A is ren.channel_group_create(Fixture, ["Normal", "Height"])].
expect := [ren.channel_layer_count(A) == 2, ren.channel_frames(A) == 3, ren.cel_rects_equal_colour(A) == true, ren.colour_hash(A) == ren.colour_hash(Fixture)].
```

### INV-REN-1420 — Synchronization

- **Statement:** For every material group after every command, each channel layer has the same frame set and, per frame, the same cel rectangle and link relation as the colour layer; a command that cannot keep this fails and changes nothing.
- **Verification:** property

```formal
statement := all(Case, ren.group_command_case,
        holds(ren.group_in_sync(ren.state_after(Case)) or ren.state_after(Case) == ren.state_before(Case))).
evidence := universal.
```

## 3. Editing

### 3.1 Which edits synchronize

With `sync = Full`, the following commands applied to the colour layer or to any channel layer of a group are applied to every layer of the group in the same history entry: cel move, cel resize and trim, frame insert, remove, duplicate and reorder, cel link and unlink, canvas flips and rotations of the cel, layer visibility of the whole group (as the group is shown or hidden). Pixel edits (paint, fill, erase) apply only to the layer edited, except through the linked brush (3.2). Erasing the colour layer under a pixel does not erase channels (the channels hold data for the lighting of unpainted pixels as well; export and lighting treat pixels where colour alpha is 0 as not covered). The ASE commands that need this hook are listed in the requests file.

### 3.2 Linked brush

A **linked brush** is a session tool option: a set of `(ChannelKind, value)` pairs plus the colour. One stroke writes each channel's value at every pixel the brush covers, in one history entry, exactly as one stroke on each layer with the same brush would. Values are Gray8, a normal vector (angle and tilt, section 3.4), or the channel's own previous value (`keep`).

### 3.3 Automatic generation

`cmd:channel.generate` computes one channel from others by a named method into the channel layer's cels for a frame range, with `mode = Replace` (all covered pixels) or `FillUnpainted` (only pixels where the channel pixel equals the group's `neutral` value for that channel: normal `(128,128,255)`, others 0, occlusion 255).

| Method | From | Rule (deterministic, f64, ties to the lower index) |
|---|---|---|
| `HeightFromLuma` | colour | `luma = OKLab L` of each pixel, scaled to 0..255 by the sprite's range; optional `invert` |
| `HeightFromRampIndex` | colour (indexed) | `round_half_even(index * 255 / (palette_size - 1))` along the art direction ramp order |
| `NormalFromHeight` | height | `normal_from_height` of `synthesis/procedural/catalog-image.md` section 5 with `strength` (default 2.0) |
| `HeightFromNormal` | normal | `height_from_normal`, reported approximate |
| `OcclusionFromHeight` | height | `occlusion_from_height` with `radius` (default 3) |
| `EmissionFromBrightness` | colour | `255` where the pixel is within the top `n` ramp steps (default 1) of its ramp, else 0 |
| `RoughnessFlat`, `MetallicFlat` | none | uniform value |
| `DepthFlat` | none | uniform value; `DepthFromHeight` maps height linearly |
| `FromGenerator` | a generator instance output | bake of a `Material` or `Raster` output (`synthesis/procedural/bake.md`) |

Generation is a single history entry and a plain write: it does not link the channel to its source (use `FromGenerator`, which does, for regenerating with corrections kept). Under `Replace` it is destructive (`architecture/derived-content.md` 6.7): the painted pixels it overwrites are counted in `confirm_lose`, and the dry run reports that count before the command runs.

### 3.4 Channel drawing and visualisation modes

Visualisation is session state (`cmd:channel.view_set`, no history): `View = Colour | Channel(kind) | NormalAsColour | HeightAsGrey | DepthFalseColour | LitComposite | Split(kind)`; `Split` shows the colour on one side of a divider and the channel on the other. Drawing in a channel mode writes to that channel layer only (the active layer is the channel layer). Tools specific to channels: **normal brush** (tilt, angle: sets `n` from a direction and a tilt `t` in `[0, 90]` degrees, `n = (sin t cos a, sin t sin a, cos t)`), **bevel** and **dome** stamps (height rises from the edge of a selection by a profile of 1 to 16 pixels with `Linear`, `Round`, `Step`; the normal is derived at the same time when the group has a normal channel and `auto_normal` is on), and **level** (set or shift a channel value by an amount inside a selection).

### REQ-REN-1421 — Normal encoding is exact and renormalised

- **Statement:** A normal written by any tool or by generation is the quantisation of a unit vector with `z >= 0` by the rule of section 2.2; decoding then re-encoding a stored normal returns the stored value.
- **Priority:** must

#### AC-REN-1421.1 — Round trip

- **Criterion:** For all 256 x 256 stored (x, y) pairs with `z` recomputed, `encode(decode(c))` equals `c` for every pair whose decoded vector has length within 1.0e-9 of 1 before renormalisation, and the flat normal encodes to `(128, 128, 255)`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Cx, u8, all(Cy, u8,
        holds(ren.normal_encode(ren.normal_decode(Cx, Cy)) == [Cx, Cy, ren.normal_z_code(Cx, Cy)])))
        & holds(ren.normal_encode(ren.flat_normal()) == [128, 128, 255]).
evidence := [exhaustive, concrete].
```

### REQ-REN-1422 — Generation is deterministic and bounded

- **Statement:** `cmd:channel.generate` with equal inputs and parameters produces equal bytes; `FillUnpainted` never changes a pixel that differs from the neutral value; generation fails atomically when a source channel is missing.
- **Priority:** must

#### AC-REN-1422.1 — FillUnpainted preserves painted pixels

- **Criterion:** For 500 generated height channels with random painted pixels, `NormalFromHeight` with `FillUnpainted` leaves every normal pixel that is not `(128, 128, 255)` unchanged in 100% of cases. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, ren.generate_case,
        all(P, pixel_pos,
            holds(ren.normal_pixel(Case, P) \== [128, 128, 255])
            => holds(ren.normal_pixel_after(Case, P) == ren.normal_pixel(Case, P)))).
evidence := sampled(gen.GenerateCase, 500).
```

### REQ-REN-1423 — Synchronized geometry edits

- **Statement:** With `sync = Full`, a cel move of any layer of a group moves every layer of the group by the same offset in one history entry; undo restores all.
- **Priority:** must

#### AC-REN-1423.1 — Move

- **Criterion:** Moving the height cel of frame 1 by (3, -2) moves the colour and normal cels of frame 1 by (3, -2), writes 1 history entry, and one undo restores the 3 cels.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("group-colour-normal-height")].
do := [A is ren.move_cel(Fixture, "height", 1, 3, -2), B is ren.undo(A)].
expect := [ren.cel_offsets(A, 1) == [[3, -2], [3, -2], [3, -2]], ren.history_entries_added(A) == 1, ren.cel_offsets(B, 1) == [[0, 0], [0, 0], [0, 0]]].
```

## 4. Lighting

### 4.1 Lights and presets

```rust
pub struct LightingPreset {
    pub id: Id<LightingPreset>,            // library id, prefix `lpr_`
    pub name: SmolStr,                     // [a-z0-9][a-z0-9_-]{0,63}, unique in the project library
    pub ambient: AmbientLight,             // colour (palette-free RGB), intensity 0..=2
    pub lights: Vec<PresetLight>,          // at most 16
    pub include_scene_lights: bool,        // also use the ENV light objects of the scene being rendered
    pub include_key_light: bool,           // also use the art direction key light
    pub shadows: ShadowMode,               // Off, Directional2d (height march), SceneMaps (shadow maps of the 3D pipeline)
    pub style: LightStyle,                 // section 4.3
}
pub struct PresetLight {
    pub id: u32,                           // stable within the preset
    pub name: SmolStr,
    pub kind: PresetLightKind,
    pub colour: Rgb8, pub intensity: f64,  // 0..=16
    pub attenuation: Attenuation,
    pub casts_shadow: bool,
    pub enabled: bool,
}
pub enum PresetLightKind {
    Directional { azimuth: Angle, elevation: Angle },                // radians; elevation in (0, pi/2]
    Point { position: Vec3 },                                        // metres; for a 2D sprite without scene: sprite space (x right, y up, z toward viewer) in pixels / ppm
    Spot { position: Vec3, direction: Vec3, inner_cone: Angle, outer_cone: Angle },   // radians; 0 < inner <= outer <= pi/2
}
pub enum Attenuation { None, Linear { range_m: f64 }, InverseSquare { range_m: f64 }, Smooth { range_m: f64 } }   // range_m in (0, 1000]
```

### type:TintMode

- **Owner:** REN

```rust
pub enum TintMode { None, NearestPalette }   // luminance only, or the nearest palette colour of the chromatic sum
```

### type:Quantise

- **Owner:** REN

```rust
pub enum Quantise { Hard, Dither(BayerSize), Banded { bands: u8 } }
```

### type:ShadowMode

- **Owner:** REN

```rust
pub enum ShadowMode { Off, Directional2d, SceneMaps }   // no shadows; the height march of section 4.5; the shadow maps of the 3D pipeline
```

### type:Angle

- **Owner:** REN

```rust
pub struct Angle(pub f64);   // radians (contracts section 7.1), in saved data and in every formula; every range of this section is written in radians (the elevation of a directional light is in (0, pi/2]). The editor shows and edits degrees and converts at the edge: the lighting panel multiplies by pi / 180 when it builds the command value and by 180 / pi when it shows a stored value
```

### type:AmbientLight

- **Owner:** REN

```rust
pub struct AmbientLight { pub colour: Rgb8, pub intensity: f64 }   // palette-free RGB colour; intensity 0..=2
```

A preset is a library value (ADR-1410). The previewed lighting is the **active preview**: `{ preset: Option<Id<LightingPreset>>, overrides: Vec<LightOverride>, time: Option<TimeUs> }`, a session value that is never part of a document and never saved (4.7). `LightOverride` replaces one light's fields during a live manipulation (dragging a light) without editing the preset.

### 4.2 Light energy

For a shaded pixel with unit normal `n`, position `p` (world metres) and material channels `m` (roughness `r`, metallic `k`, occlusion `o`, emission `e`, all in `[0, 1]`), the **energy** is

```
E = ambient.intensity * ambient.luma * o
  + sum over enabled lights i:  I_i * A_i(p) * S_i(p) * max(0, n . l_i) * (1 - 0.5 * k) * spec_i
  + e
```

where `l_i` is the unit direction from `p` to the light (the negated direction for a directional light), `I_i` the intensity, `A_i` the attenuation (below), `S_i` shadow visibility (0 or 1, section 4.5), `spec_i = 1 + (1 - r) * k * h_i` with `h_i = max(0, n . halfvector)^8` (a fixed exponent: pixel art takes a highlight, not a smooth lobe; it is `0` for `r = 1`). `ambient.luma` is the Rec. 709 luma of the ambient colour. All operations are f64 in the written grouping with no FMA; `^8` is three squarings. `E` is a scalar neutral at 1.0 (an unlit pixel under the art direction's own key light would read 1.0 by construction of `LightStyle.neutral`).

Attenuation: `None`: 1. `Linear`: `max(0, 1 - d / range)`. `InverseSquare`: `1 / (1 + (d / (range / 8))^2)` clamped to 0 beyond `range`. `Smooth`: `s = clamp(1 - d / range, 0, 1)`, `s * s * (3 - 2 * s)`. Spot: multiplied by `t * t * (3 - 2 * t)` with `t = clamp((cos(theta) - cos(outer)) / (cos(inner) - cos(outer)), 0, 1)`, `theta` the angle between the spot axis and the direction to `p`.

Colour: the chromatic sum is `C = sum_i colour_i * (contribution_i)`; the scalar `E` above uses luma contributions; `C` is used only by `tint = NearestPalette` of `LightStyle`.

### 4.3 Pixel-art aesthetics (ADR-1411)

```rust
pub struct LightStyle {
    pub neutral: f64,                // energy that leaves the painted colour unchanged, default 1.0
    pub steps_per_unit: f64,         // ramp steps per unit of energy above/below neutral, default 2.0 (0.25..=8)
    pub max_shift: u8,               // at most this many ramp steps either direction, default 3
    pub quantise: Quantise,          // Hard, Dither(Bayer2|Bayer4|Bayer8), Banded { bands }
    pub tint: TintMode,              // None (luminance only), NearestPalette
    pub shadow_floor: f64,           // minimum energy in shadow, default 0.15
    pub outline_unlit: bool,         // outline pixels keep their painted index
}
```

Lighting never creates a colour outside the palette. For a pixel with painted palette index `q` on ART ramp `R` (position `i` of `n` steps): `delta = (E - neutral) * steps_per_unit`; `Hard`: `shift = round_half_even(delta)`; `Dither(B)`: `shift = floor(delta + threshold(B, x, y))` with the ordered threshold `threshold` in `[0, 1)` of the ART pattern anchored to raster coordinates (stable under motion of the light; moves with the sprite when the sprite moves); `Banded`: delta quantised to `bands` equal levels first. `shift` is clamped to `±max_shift` and to the ramp ends; the result index is ramp position `clamp(i + shift, 0, n - 1)`. A pixel not on any ramp keeps its index (reported in the receipt as `unramped`). `tint = NearestPalette` replaces the result by the palette colour nearest (OKLab, ties to the lowest index) to the ramp colour modulated by `C / luma(C)` (clamped to a factor of at most 1.5). The outline pass runs as the art direction defines it; with `outline_unlit` outline pixels are excluded from shifting.

### REQ-REN-1424 — Lighting stays in the palette and is deterministic

- **Statement:** The lit result of any pixel is a palette index from the painted pixel's ramp (or the nearest palette colour when `tint = NearestPalette`); two evaluations with equal inputs, preset and time produce equal bytes; the shift never exceeds `max_shift`.
- **Priority:** must

#### AC-REN-1424.1 — Palette and bounds

- **Criterion:** For 500 generated sprites with normal channels and presets of up to 16 lights, every lit pixel index is in the art direction palette, differs from its painted ramp position by at most `max_shift`, and a second evaluation gives equal bytes, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, ren.lit_case,
        holds(ren.lit_in_palette(Case))
        & holds(ren.max_shift_used(Case) =< ren.style_max_shift(Case))
        & holds(ren.lit_bytes(Case) == ren.lit_bytes_again(Case))).
evidence := sampled(gen.LitCase, 500).
```

### REQ-REN-1425 — Light types, attenuation and animation

- **Statement:** Directional, point and spot lights and an ambient term contribute to the energy by section 4.2; each attenuation is zero beyond its range except `None`; disabling a light or setting its intensity to 0 removes its contribution exactly; a light property bound to an ANI track takes its value at the preview or bake time.
- **Priority:** must

#### AC-REN-1425.1 — Worked energies

- **Criterion:** For ambient intensity 0.2 of white, one point light of intensity 1.0 at distance 2 m with `Linear { range_m: 4 }` and a normal facing it (`n . l = 1`), roughness 1, metallic 0, occlusion 1, emission 0, `E = 0.2 + 1.0 * 0.5 * 1.0 = 0.7` exactly in f64 (`0.2 + 0.5`), and at distance 5 m (beyond range) `E = 0.2`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ren.energy(ren.fixture_point_light_case(2.0)) == 0.2 + 0.5)
        & holds(ren.energy(ren.fixture_point_light_case(5.0)) == 0.2).
evidence := [concrete, concrete].
```

### 4.5 Shadows

- `Off`: `S = 1`.
- `Directional2d`: for sprite-space lighting without a scene. The surface height of a pixel is the Height channel (metres: value / 255 * `height_range_m` of the group, default 0.5). From the pixel, march toward the light in raster space with step `1` pixel along the light's ground direction for at most `N = min(64, |range| )` steps; `S = 0` if at any step the height of the sample exceeds the ray's height at that step (`h + step_index * tan(elevation) * pixel_size_m`); the sample height is the nearest pixel, fixed arithmetic in f64. Point and spot lights in this mode march toward the light position projected to the sprite plane. Only lights with `casts_shadow` march; at most 4 shadow lights are evaluated, later ones are reported `shadow_skipped`.
- `SceneMaps`: the existing shadow map of the key light (`lighting-shadows.md` section 2) for a directional light, extended to up to 4 additional casting lights, each with its own map built from the light basis centred on the view's content box (point and spot lights use the direction to the content box centre, an approximation reported as `approximate_shadow`). Binary visibility, inherited bias rules, INV-REN-030.

### 4.6 Animated lighting

Any numeric field of a `PresetLight` and of the ambient term (colour channels, intensity, positions, angles, cone angles, range) is a valid ANI track target (`animation/drivers.md` target addressing, request to ANI in the requests file): path `lighting.<preset>.light.<id>.<field>`. A lit render or preview at time `t` evaluates the tracks at `t` before section 4.2. The preview with `time = None` uses stored field values.

### 4.7 Previews never modify artwork

- The active preview, `LightOverride`s, the view mode and the lit composite are session state: no command that writes them appends to history or changes the document hash.
- The lit composite is shown by the viewport as an overlay of the sprite; every pixel of every layer, channel and cel is unchanged by preview. Switching the preview off restores the plain view.
- Only `cmd:lighting.bake` writes lit pixels, and only into new layers or frames (6.1), never into an existing colour or channel layer.

### INV-REN-1421 — Preview is observation only

- **Statement:** For any sequence of `cmd:lighting.preview_set` and view commands, the document hash and the history length are equal before and after.
- **Verification:** property

```formal
statement := all(Case, ren.preview_sequence_case,
        holds(ren.document_hash(ren.after_previews(Case)) == ren.document_hash(ren.before_previews(Case)))
        & holds(ren.history_length(ren.after_previews(Case)) == ren.history_length(ren.before_previews(Case)))).
evidence := universal.
```

### REQ-REN-1426 — Shadows are binary, bounded and reported

- **Statement:** Shadow visibility is 0 or 1; at most 4 casting lights are evaluated per lit render; a caster beyond the limit is listed in `shadow_skipped`; approximated shadows are listed in `approximate_shadow`.
- **Priority:** must

#### AC-REN-1426.1 — Limit

- **Criterion:** A preset with 6 casting lights evaluates 4 shadows and reports `shadow_skipped` with the other 2 light ids; every visibility value is 0 or 1.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ren.shadow_lights_evaluated(ren.fixture_six_casters())) == 4)
        & holds(ren.shadow_skipped(ren.fixture_six_casters()) == [5, 6])
        & holds(ren.shadow_values_binary(ren.fixture_six_casters())).
evidence := [concrete, concrete, concrete].
```

## 5. Interactions between objects, 2D and 3D

- **One rig per render.** A lit render of a scene gathers one set of lights: the key light (when `include_key_light`), the ENV light objects (when `include_scene_lights`; a `LightSpec` point or spot maps to `PresetLight` with `Smooth { range_m }` and its `intensity`) and the preset's lights. Every object in the scene, 3D or 2D, is lit by the same set, so objects light each other's receiving surfaces only through shadows (casting by geometry and, in `Directional2d`, by height) and never by bounce: there is no indirect light in version 1.
- **3D assets** use their geometric normals (`ShadeInput.normal`, `lighting-shadows.md` section 3.2) with the energy formula and the material's roughness and metallic from the material group when the asset's render is baked to a sprite with channels, otherwise from the ART material's roughness band.
- **2D sprites** use their normal channel; a sprite without one uses the constant normal `(0, 0, 1)` mapped by the camera basis (it receives flat light and shadows but no relief). A 2D pixel's world position is the inverse projection of its raster position at its depth (plane or channel, `pixel-3d.md` section 6).
- **Shadow casting between 2D and 3D** is by depth: a 2D sprite with a Depth or Height channel casts in `SceneMaps` as a heightfield proxy (its depth channel as a displaced quad grid at one vertex per pixel, capped at 65 536 vertices), and receives from 3D casters through the shared shadow maps.
- A rig's light objects are selected and edited through the scene object commands (the `cmd:scene.object_add` and `cmd:scene.object_update` commands); presets are edited through `cmd:lighting.*`.

### REQ-REN-1427 — One light rig for 2D and 3D objects

- **Statement:** In a lit scene render, a 2D sprite and a 3D asset at the same world position with the same normal and material values receive equal energy from the same rig.
- **Priority:** must

#### AC-REN-1427.1 — Same energy

- **Criterion:** For 200 generated rigs and a 2D sprite pixel and 3D surface sample at one world position with equal normals and material values, the two energies are equal in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, ren.rig_case,
        holds(ren.energy_2d(Case) == ren.energy_3d(Case))).
evidence := sampled(gen.RigCase, 200).
```

## 6. Baking light and exporting channels

### 6.1 Baking

`cmd:lighting.bake` evaluates a preset over a time range and writes the lit result into **new** layers or frames: `LightBakeTarget { NewLayer { sprite, name }, NewFrames { sprite, layer_name, first_frame } , NewSprite }`. The bake source is a `BakeLink` with `BakeSource::Lighting { preset, group, time_start_us, step_us }` (`synthesis/procedural/bake.md` section 2, generalised there), so the three-way correction rule keeps manual corrections to the baked light layer across a re-bake (`cmd:generator.rebake` is not used: `cmd:lighting.rebake`). The baked pixels hold palette indices of the art direction palette. Shadow and light contributions may be baked separately: `LightBakeParts { Combined, ShadowOnly, LightOnly }` gives a layer whose pixels are the colour shifted by the shadow or light term alone, for blend-mode composition.

### 6.2 Exporting channels, synchronized sheets and atlases

- **Individual channel:** `cmd:channel.export` writes one file per selected channel per target. Encodings: Gray8 channels as 8-bit grayscale PNG with alpha from the colour layer's alpha (`export/raster-maps.md` section 2, `GrayAlpha8`); Normal as `Rgba8` with the sprite-space encoding and `space = "sprite"` in the manifest, with `flip_green` option; Custom as its declared encoding.
- **Synchronized sheets:** when exporting a sheet or atlas of a sprite with a material group, the layout (slot positions, trim, padding, extrusion, order) is computed **once** from the colour output and applied identically to every channel (INV-REN-1422); channel files are named `<base>_<channel>.<ext>` and share one metadata file whose entries list the channel files.
- **Trim:** the trim rectangle comes from colour alpha, so a channel never trims differently from colour.
- **Report:** a channel missing in some frames (not possible in a group) or an encoding that cannot represent the channel (Custom `Mask1` to PNG is exact; none lose) is reported in the receipt; loss is never silent.

### INV-REN-1422 — One layout for colour and channels

- **Statement:** For every export of a sprite with a material group, the slot rectangle, trim rectangle, padding and extrusion of each entry are identical in the colour output and in every channel output.
- **Verification:** property

```formal
statement := all(Case, ren.sheet_export_case,
        all(C, str, holds(array.any(ren.channel_outputs(Case), ren.same_name(C)))
            => holds(ren.layout(ren.channel_output(Case, C)) == ren.layout(ren.colour_output(Case))))).
evidence := universal.
```

### REQ-REN-1428 — Bake light into new pixels

- **Statement:** `cmd:lighting.bake` never modifies an existing layer or channel; it creates a layer, frames or sprite holding the lit palette-index pixels, records a `BakeLink`, and reports `unramped` and shadow counts; a re-bake keeps pixels the artist changed (three-way rule).
- **Priority:** must

#### AC-REN-1428.1 — Source untouched

- **Criterion:** After baking the fixture preset (2 lights) of a 4-frame sprite into a new layer, the pixel hashes of all 3 pre-existing layers and the channel layers are equal to before, and the new layer has 4 cels.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-4-frames-normal-height"), fixture("preset-two-lights")].
do := [A is ren.lighting_bake_new_layer(Sprite, Preset)].
expect := [ren.pre_existing_layer_hashes(A) == ren.pre_existing_layer_hashes(Sprite), ren.new_layer_cel_count(A) == 4].
```

### REQ-REN-1429 — Channel exports share the colour layout

- **Statement:** `cmd:channel.export` of a sheet writes every selected channel with the layout of the colour sheet and the encodings of section 6.2; individual channel exports of a frame equal the channel cel's pixels exactly for Gray8 and Custom channels.
- **Priority:** must

#### AC-REN-1429.1 — Sheet layout

- **Criterion:** Exporting the 12-frame fixture as a sheet with channels `[Normal, Height]` writes 3 files with equal slot rectangles for all 12 entries, and the Height file's pixels equal the packed Height cels.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("sprite-12-frames-normal-height")].
do := [A is ren.channel_export_sheet(Fixture, ["Normal", "Height"])].
expect := [ren.output_file_count(A) == 3, ren.layouts_equal(A) == true, ren.height_pixels_equal_cels(A) == true].
```

### TEST-REN-1420 — Material channels and lighting
- **Verifies:** AC-REN-1420.1, AC-REN-1421.1, AC-REN-1422.1, AC-REN-1423.1, AC-REN-1424.1, AC-REN-1425.1, AC-REN-1426.1, AC-REN-1427.1, AC-REN-1428.1, AC-REN-1429.1, INV-REN-1420, INV-REN-1421, INV-REN-1422
- **Method:** property

## 7. Texture assignment on 3D materials

A 3D material's colour may come from an image: `TextureBinding { image: Id<Image>, uv_set: 0, sampler: Nearest, wrap: Repeat | Clamp }`, stored in the ART material as an optional field (request to ART). At render time the texel under the pixel's surface coordinate is converted to the nearest palette colour (OKLab, ties to the lowest index) and then shaded like a painted colour on its ramp. There is no filtering in the canonical path. Texture channels (normal, height, roughness...) may be bound the same way per channel kind. Imported textures follow the import rules of `geometry/model-import.md`.

## 8. Commands and queries

```rust
pub enum ChannelCommand {
    GroupCreate { sprite: Id<Sprite>, colour: Id<Layer>, channels: Vec<ChannelKind>, sync: SyncPolicy, depth_range: DepthRange },
    GroupDelete { group: Id<MaterialGroup>, delete_channel_layers: bool },
    Add { group: Id<MaterialGroup>, kind: ChannelKind },
    Remove { group: Id<MaterialGroup>, kind: ChannelKind, delete_layer: bool, confirm_lose: u32 },
    Generate { group: Id<MaterialGroup>, target: ChannelKind, method: GenMethod, frames: FrameSelection, mode: GenMode, confirm_lose: u32 },
    SetSync { group: Id<MaterialGroup>, sync: SyncPolicy },
    ViewSet { sprite: Id<Sprite>, view: ChannelView },       // session
    Export { group: Id<MaterialGroup>, channels: Vec<ChannelKind>, target: ChannelExportTarget },
}
pub enum LightingCommand {
    PresetCreate { value: LightingPresetValue },
    PresetUpdate { preset: Id<LightingPreset>, value: LightingPresetValue },
    PresetDelete { preset: Id<LightingPreset> },
    PreviewSet { preview: ActivePreview },                    // session
    Bake { sprite: Id<Sprite>, group: Option<Id<MaterialGroup>>, preset: Id<LightingPreset>, range: BakeRange, parts: LightBakeParts, target: LightBakeTarget },
    Rebake { link: Id<BakeLink> },
}
```

### type:LightBakeParts

- **Owner:** REN

```rust
pub enum LightBakeParts { Combined, ShadowOnly, LightOnly }   // which term the baked layer holds: the lit result, the colour shifted by the shadow term alone, or by the light term alone
```

### cmd:channel.group_create — Create a material group

- **Satisfies:** REQ-REN-1420
- **Gating:** REQ-REN-1420
- **Effects:** none
- **Limits:** at most 16 channels per group, at most 8 groups per sprite
- **Payload:** `GroupCreate`.
- **Result:** `{ group: Id<MaterialGroup>, layers: Vec<Id<Layer>> }`.
- **Errors:** `err:channel.layer_not_found`, `err:channel.layer_in_group`, `err:channel.duplicate_kind`, `err:channel.invalid_custom`, `err:channel.limit_exceeded`.
- **Undo:** one entry (group and created layers).
- **Surfaces:** MCP `channel_group_create`; CLI `eidovra channel group-create`; UI `ui:panel.gen_material_channels`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.layer_is_image(State, Sprite, Colour)` | `err:channel.layer_not_found` | `REQ-REN-1420` |
| 2 | `ren.layer_in_any_group(State, Colour)` | `err:channel.layer_in_group` | `REQ-REN-1420` |
| 3 | `ren.channels_duplicate(Channels)` | `err:channel.duplicate_kind` | `REQ-REN-1420` |
| 4 | `ren.custom_invalid(Channels)` | `err:channel.invalid_custom` | `REQ-REN-1420` |
| 5 | `ren.group_limits_exceeded(State, Sprite, Channels)` | `err:channel.limit_exceeded` | `REQ-REN-1420` |
| 6 | `true` | `ok(ren.with_group(State, Sprite, Colour, Channels, Sync, DepthRange), Created(ren.next_group_id(State), ren.new_layer_ids(State, Channels)), [])` | `REQ-REN-1420` |

### cmd:channel.group_delete — Remove a material group

- **Satisfies:** REQ-REN-1420
- **Gating:** REQ-REN-1420
- **Effects:** none
- **Limits:** none
- **Payload:** `GroupDelete`.
- **Result:** `{}`; channel layers remain as plain layers unless `delete_channel_layers`.
- **Errors:** `err:channel.group_not_found`.
- **Undo:** one entry.
- **Surfaces:** MCP `channel_group_delete`; CLI `eidovra channel group-delete`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1420` |
| 2 | `true` | `ok(ren.without_group(State, Group, DeleteChannelLayers), Deleted(), [])` | `REQ-REN-1420` |

### cmd:channel.add — Add a channel to a group

- **Satisfies:** REQ-REN-1420
- **Gating:** REQ-REN-1420
- **Effects:** none
- **Limits:** as `group_create`
- **Payload:** `Add`.
- **Result:** `{ layer: Id<Layer> }`.
- **Errors:** `err:channel.group_not_found`, `err:channel.duplicate_kind`, `err:channel.invalid_custom`, `err:channel.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `channel_add`; CLI `eidovra channel add`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1420` |
| 2 | `ren.group_has_kind(State, Group, Kind)` | `err:channel.duplicate_kind` | `REQ-REN-1420` |
| 3 | `ren.custom_kind_invalid(Kind)` | `err:channel.invalid_custom` | `REQ-REN-1420` |
| 4 | `ren.group_full(State, Group)` | `err:channel.limit_exceeded` | `REQ-REN-1420` |
| 5 | `true` | `ok(ren.with_channel(State, Group, Kind), Added(ren.new_layer_id(State, Group, Kind)), [])` | `REQ-REN-1420` |

### cmd:channel.remove — Remove a channel from a group

- **Satisfies:** REQ-REN-1420
- **Gating:** REQ-REN-1420
- **Effects:** none
- **Limits:** none
- **Payload:** `ChannelCommand::Remove` — `{ group: Id<MaterialGroup>, kind: ChannelKind, delete_layer: bool, confirm_lose: u32 }`. `confirm_lose` is the number of cels of the channel's layer over all frames, the count the dry run reports.
- **Result:** `{}`.
- **Errors:** `err:channel.group_not_found`, `err:channel.kind_not_found`, `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** one undo step restores the channel's layer and its cels.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always; removes the channel's layer and pixels (the cels of the channel layer); the dry run reports the counts by kind (cels) and the ids in ascending order.
- **Surfaces:** MCP `channel_remove`; CLI `eidovra channel remove`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1420` |
| 2 | `\+ ren.group_has_kind(State, Group, Kind)` | `err:channel.kind_not_found` | `REQ-REN-1420` |
| 3 | `ConfirmLose \== destructive.dry_run_count(State, Group, Kind)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 4 | `true` | `ok(ren.without_channel(State, Group, Kind, DeleteLayer), Removed(), [])` | `REQ-REN-1420` |

### cmd:channel.generate — Generate a channel from others

- **Satisfies:** REQ-REN-1422
- **Gating:** REQ-REN-1422
- **Effects:** none (the methods are bounded pure raster operations; a method over 4,194,304 pixels runs as a job)
- **Limits:** frames at most the sprite's frame count
- **Payload:** `ChannelCommand::Generate` — `{ group: Id<MaterialGroup>, target: ChannelKind, method: GenMethod, frames: FrameSelection, mode: GenMode, confirm_lose: u32 }`. `mode` is the policy: `Replace` overwrites every covered pixel (the guarded policy), `FillUnpainted` only pixels equal to the group's neutral value. `confirm_lose` is the number of painted pixels (pixels differing from the neutral value) of the target channel in the frame range that `Replace` overwrites, the count the dry run reports; it is 0 under `FillUnpainted`.
- **Result:** `{ frames_written: u32, pixels_changed: u64 }`.
- **Errors:** `err:channel.group_not_found`, `err:channel.kind_not_found`, `err:channel.source_missing`, `err:channel.invalid_parameter`, `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** one undo step restores the overwritten channel pixels.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies when `mode` is `Replace`; removes the painted pixels of the channel that `Replace` overwrites in the frame range; the dry run reports the counts by kind (painted pixels per frame) and the ids in ascending order.
- **Surfaces:** MCP `channel_generate`; CLI `eidovra channel generate`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1422` |
| 2 | `\+ ren.group_has_kind(State, Group, Target)` | `err:channel.kind_not_found` | `REQ-REN-1422` |
| 3 | `\+ ren.method_sources_present(State, Group, Method)` | `err:channel.source_missing` | `REQ-REN-1422` |
| 4 | `ren.method_params_invalid(Method)` | `err:channel.invalid_parameter` | `REQ-REN-1422` |
| 5 | `ConfirmLose \== destructive.dry_run_count(State, Group, Target, Method, Frames, Mode)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 6 | `true` | `ok(ren.with_channel_generated(State, Group, Target, Method, Frames, Mode), Generated(ren.frames_written(State, Group, Frames), ren.pixels_changed(State, Group, Target, Method, Frames, Mode)), [])` | `REQ-REN-1422` |

### cmd:channel.set_sync — Change the synchronization policy

- **Satisfies:** REQ-REN-1423
- **Gating:** REQ-REN-1423
- **Effects:** none
- **Limits:** none
- **Payload:** `SetSync`.
- **Result:** `{}`; switching to `Full` fails when the group is not in sync.
- **Errors:** `err:channel.group_not_found`, `err:channel.out_of_sync`.
- **Undo:** one entry.
- **Surfaces:** MCP `channel_set_sync`; CLI `eidovra channel set-sync`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1423` |
| 2 | `Sync == full and \+ ren.group_in_sync(State, Group)` | `err:channel.out_of_sync` | `REQ-REN-1423` |
| 3 | `true` | `ok(ren.with_sync(State, Group, Sync), Updated(), [])` | `REQ-REN-1423` |

### cmd:channel.view_set — Set the channel visualisation mode

- **Satisfies:** REQ-REN-1420
- **Gating:** REQ-REN-1420
- **Effects:** none
- **Limits:** none
- **Payload:** `ViewSet`.
- **Result:** `{}`; session state, no history.
- **Errors:** `err:channel.kind_not_found`.
- **Undo:** none.
- **Surfaces:** MCP `channel_view_set`; CLI `eidovra channel view-set`; UI view selector.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.view_kind_available(State, Sprite, View)` | `err:channel.kind_not_found` | `REQ-REN-1420` |
| 2 | `true` | `ok(ren.with_channel_view(State, Sprite, View), Updated(), [])` | `REQ-REN-1420` |

### cmd:channel.export — Export channels

- **Satisfies:** REQ-REN-1429
- **Gating:** REQ-REN-1429
- **Effects:** eff:Job: one export job writing through the platform file effect of EXP
- **Limits:** as EXP
- **Payload:** `Export`.
- **Result:** `{ job: JobId }`; the job result holds the file list and the layout.
- **Errors:** `err:channel.group_not_found`, `err:channel.kind_not_found`, `err:channel.invalid_parameter`.
- **Undo:** none.
- **Surfaces:** MCP `channel_export`; CLI `eidovra channel export`; UI export dialog.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1429` |
| 2 | `\+ ren.group_has_kinds(State, Group, Channels)` | `err:channel.kind_not_found` | `REQ-REN-1429` |
| 3 | `true` | `ok(State, Exporting(ren.export_job(State, Group)), [Job(ren.channel_export_request(State, Group, Channels, Target))])` | `REQ-REN-1429` |

### cmd:lighting.preset_create — Add a lighting preset

- **Satisfies:** REQ-REN-1425
- **Gating:** REQ-REN-1425
- **Effects:** none
- **Limits:** at most 256 presets, 16 lights per preset
- **Payload:** `PresetCreate`.
- **Result:** `{ preset: Id<LightingPreset> }`.
- **Errors:** `err:lighting.invalid_light`, `err:lighting.duplicate_name`, `err:lighting.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `lighting_preset_create`; CLI `eidovra lighting preset-create`; UI `ui:panel.gen_lighting`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `ren.preset_invalid(Value)` | `err:lighting.invalid_light` | `REQ-REN-1425` |
| 2 | `ren.lighting_name_taken(State, Value)` | `err:lighting.duplicate_name` | `REQ-REN-1425` |
| 3 | `ren.lighting_limits_exceeded(State, Value)` | `err:lighting.limit_exceeded` | `REQ-REN-1425` |
| 4 | `true` | `ok(ren.with_lighting_preset(State, Value), Created(ren.next_lighting_id(State)), [])` | `REQ-REN-1425` |

### cmd:lighting.preset_update — Replace a lighting preset

- **Satisfies:** REQ-REN-1425
- **Gating:** REQ-REN-1425
- **Effects:** none
- **Limits:** as create
- **Payload:** `PresetUpdate`.
- **Result:** `{}`.
- **Errors:** `err:lighting.preset_not_found`, `err:lighting.invalid_light`, `err:lighting.duplicate_name`, `err:lighting.limit_exceeded`.
- **Undo:** one entry.
- **Surfaces:** MCP `lighting_preset_update`; CLI `eidovra lighting preset-update`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.lighting_preset_exists(State, PresetId)` | `err:lighting.preset_not_found` | `REQ-REN-1425` |
| 2 | `ren.preset_invalid(Value)` | `err:lighting.invalid_light` | `REQ-REN-1425` |
| 3 | `ren.lighting_name_taken_by_other(State, PresetId, Value)` | `err:lighting.duplicate_name` | `REQ-REN-1425` |
| 4 | `ren.lighting_limits_exceeded(State, Value)` | `err:lighting.limit_exceeded` | `REQ-REN-1425` |
| 5 | `true` | `ok(ren.with_lighting_preset_replaced(State, PresetId, Value), Updated(), [])` | `REQ-REN-1425` |

### cmd:lighting.preset_delete — Remove a lighting preset

- **Satisfies:** REQ-REN-1425
- **Gating:** REQ-REN-1425
- **Effects:** none
- **Limits:** none
- **Payload:** `PresetDelete`.
- **Result:** `{}`; refused while a `BakeLink` references it.
- **Errors:** `err:lighting.preset_not_found`, `err:lighting.preset_in_use`.
- **Undo:** one entry.
- **Surfaces:** MCP `lighting_preset_delete`; CLI `eidovra lighting preset-delete`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.lighting_preset_exists(State, PresetId)` | `err:lighting.preset_not_found` | `REQ-REN-1425` |
| 2 | `ren.lighting_preset_baked(State, PresetId)` | `err:lighting.preset_in_use` | `REQ-REN-1428` |
| 3 | `true` | `ok(ren.without_lighting_preset(State, PresetId), Deleted(), [])` | `REQ-REN-1425` |

### cmd:lighting.preview_set — Set the active lighting preview

- **Satisfies:** REQ-REN-1424
- **Gating:** REQ-REN-1424
- **Effects:** none
- **Limits:** at most 16 overrides
- **Payload:** `PreviewSet`.
- **Result:** `{}`; session state, no history, no document change (INV-REN-1421).
- **Errors:** `err:lighting.preset_not_found`, `err:lighting.invalid_light`.
- **Undo:** none.
- **Surfaces:** MCP `lighting_preview_set`; CLI `eidovra lighting preview-set`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.preview_preset_exists(State, Preview)` | `err:lighting.preset_not_found` | `REQ-REN-1424` |
| 2 | `ren.overrides_invalid(State, Preview)` | `err:lighting.invalid_light` | `REQ-REN-1424` |
| 3 | `true` | `ok(ren.with_preview(State, Preview), Updated(), [])` | `REQ-REN-1424` |

### cmd:lighting.bake — Bake lit pixels into new layers or frames

- **Satisfies:** REQ-REN-1428
- **Gating:** REQ-REN-1428
- **Effects:** eff:Job: one lit render job; the document change is committed on the job result (ADR-0139)
- **Limits:** frames at most 4096
- **Payload:** `Bake`.
- **Result:** `{ job: JobId }`; the job result holds `{ link: Id<BakeLink>, report: LightBakeReport }`.
- **Errors:** `err:lighting.preset_not_found`, `err:channel.group_not_found`, `err:lighting.bake_target_invalid`, `err:job.base_revision_stale`.
- **Undo:** one entry on commit.
- **Surfaces:** MCP `lighting_bake`; CLI `eidovra lighting bake`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.lighting_preset_exists(State, Preset)` | `err:lighting.preset_not_found` | `REQ-REN-1428` |
| 2 | `ren.bake_group_missing(State, Sprite, Group)` | `err:channel.group_not_found` | `REQ-REN-1428` |
| 3 | `ren.light_bake_target_invalid(State, Target)` | `err:lighting.bake_target_invalid` | `REQ-REN-1428` |
| 4 | `true` | `ok(State, Baking(ren.light_bake_job(State, Sprite, Preset)), [Job(ren.light_bake_request(State, Sprite, Group, Preset, Range, Parts, Target))])` | `REQ-REN-1428` |

### cmd:lighting.rebake — Rebake a lit layer keeping corrections

- **Satisfies:** REQ-REN-1428
- **Gating:** REQ-REN-1428
- **Effects:** eff:Job: one lit render job
- **Limits:** as bake
- **Payload:** `Rebake`.
- **Result:** `{ job: JobId }` with the counts of `synthesis/procedural/bake.md` section 3.
- **Errors:** `err:generator.bake_link_not_found`, `err:lighting.preset_not_found`, `err:job.base_revision_stale`.
- **Undo:** one entry on commit.
- **Surfaces:** MCP `lighting_rebake`; CLI `eidovra lighting rebake`; UI.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ syn.bake_link_exists(State, Document, Link)` | `err:generator.bake_link_not_found` | `REQ-REN-1428` |
| 2 | `\+ ren.link_preset_exists(State, Link)` | `err:lighting.preset_not_found` | `REQ-REN-1428` |
| 3 | `true` | `ok(State, Baking(ren.light_bake_job_of_link(State, Link)), [Job(ren.light_rebake_request(State, Link))])` | `REQ-REN-1428` |

### qry:channel.list — Groups and channels of a sprite

- **Satisfies:** REQ-REN-1420
- **Gating:** REQ-REN-1420
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vec<{ group, colour, channels: Vec<{ kind, layer }>, sync, in_sync: bool, depth_range }>`.
- **Errors:** `err:sprite.not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Sprite)` | `err:sprite.not_found` | `REQ-REN-1420` |
| 2 | `true` | `ok(ren.groups_of(State, Sprite))` | `REQ-REN-1420` |

### qry:channel.inspect_pixel — Channel values at a pixel

- **Satisfies:** REQ-REN-1421
- **Gating:** REQ-REN-1421
- **Limits:** none
- **Parameters:** `{ group: Id<MaterialGroup>, frame: u32, x: i32, y: i32 }`.
- **Result:** `{ colour_index, values: Vec<{ kind, raw: Vec<u8>, decoded: DecodedValue }> }` with a normal decoded to the unit vector.
- **Errors:** `err:channel.group_not_found`, `err:channel.out_of_bounds`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1421` |
| 2 | `\+ ren.pixel_in_bounds(State, Group, Frame, X, Y)` | `err:channel.out_of_bounds` | `REQ-REN-1421` |
| 3 | `true` | `ok(ren.channel_values_at(State, Group, Frame, X, Y))` | `REQ-REN-1421` |

### qry:channel.export_plan — Files and layout of a channel export

- **Satisfies:** REQ-REN-1429
- **Gating:** REQ-REN-1429
- **Limits:** none
- **Parameters:** `{ group: Id<MaterialGroup>, channels: Vec<ChannelKind>, target: ChannelExportTarget }`.
- **Result:** `{ files: Vec<{ name, channel, encoding, width, height }>, layout: AtlasLayout, loss: Vec<LossNote> }`.
- **Errors:** `err:channel.group_not_found`, `err:channel.kind_not_found`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ ren.group_exists(State, Group)` | `err:channel.group_not_found` | `REQ-REN-1429` |
| 2 | `\+ ren.group_has_kinds(State, Group, Channels)` | `err:channel.kind_not_found` | `REQ-REN-1429` |
| 3 | `true` | `ok(ren.export_plan_of(State, Group, Channels, Target))` | `REQ-REN-1429` |

### qry:lighting.preset_list — List lighting presets

- **Satisfies:** REQ-REN-1425
- **Gating:** REQ-REN-1425
- **Limits:** none
- **Parameters:** `{}`.
- **Result:** `Vec<LightingPreset>` ordered by name.
- **Errors:** none.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ren.lighting_presets(State))` | `REQ-REN-1425` |

### qry:lighting.preview_get — The active preview

- **Satisfies:** REQ-REN-1424
- **Gating:** REQ-REN-1424
- **Limits:** none
- **Parameters:** `{}`.
- **Result:** `ActivePreview`.
- **Errors:** none.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(ren.active_preview(State))` | `REQ-REN-1424` |

### qry:lighting.evaluate_pixel — Energy and contributions at a pixel

- **Satisfies:** REQ-REN-1425
- **Gating:** REQ-REN-1425
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, frame: u32, x: i32, y: i32, preview: Option<ActivePreview> }`.
- **Result:** `{ energy: f64, ambient: f64, per_light: Vec<{ id, contribution: f64, attenuation: f64, shadow: bool }>, painted_index, lit_index, shift: i32, unramped: bool }`.
- **Errors:** `err:sprite.not_found`, `err:lighting.preset_not_found`, `err:channel.out_of_bounds`.

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Sprite)` | `err:sprite.not_found` | `REQ-REN-1425` |
| 2 | `\+ ren.preview_resolves(State, Preview)` | `err:lighting.preset_not_found` | `REQ-REN-1425` |
| 3 | `\+ ren.sprite_pixel_in_bounds(State, Sprite, Frame, X, Y)` | `err:channel.out_of_bounds` | `REQ-REN-1425` |
| 4 | `true` | `ok(ren.pixel_energy_report(State, Sprite, Frame, X, Y, Preview))` | `REQ-REN-1425` |

## 9. Errors added

| Code | When | Details |
|---|---|---|
| `err:channel.layer_not_found` | the colour layer is missing or not an image layer | `layer` |
| `err:channel.layer_in_group` | a layer already belongs to a group | `layer`, `group` |
| `err:channel.duplicate_kind` | a channel kind occurs twice | `kind` |
| `err:channel.invalid_custom` | a custom channel name or encoding is invalid | `reason` |
| `err:channel.limit_exceeded` | group or channel count limit | `limit`, `value`, `max` |
| `err:channel.group_not_found` | unknown group id | `group` |
| `err:channel.kind_not_found` | the group has no such channel | `kind` |
| `err:channel.source_missing` | a generation method needs a missing channel | `kind` |
| `err:channel.invalid_parameter` | a generation parameter is out of range | `field` |
| `err:channel.out_of_sync` | the group is not in sync | `layer`, `frame` |
| `err:channel.out_of_bounds` | a pixel is outside the cel or sprite | `x`, `y` |
| `err:lighting.invalid_light` | a light or ambient field is out of range | `field` |
| `err:lighting.duplicate_name` | a preset name is taken | `name` |
| `err:lighting.limit_exceeded` | preset or light count limit | `limit`, `value`, `max` |
| `err:lighting.preset_not_found` | unknown preset id | `preset` |
| `err:lighting.preset_in_use` | a baked layer references the preset | `links` |
| `err:lighting.bake_target_invalid` | a bake target is invalid | `reason` |

## Terms (WG-6849)

- **Material group** (`term:material-group`): The set of channel layers of one sprite that move together: a colour layer and its normal, height, depth, emission, roughness, metallic, occlusion or custom channel layers.
- **Material channel** (`term:material-channel`): One layer of a material group with a role (`ChannelKind`) and an encoding, kept in sync with the colour layer.
- **Linked brush** (`term:linked-brush`): A brush stroke written to several channel layers of a material group in one history entry.
- **Lighting preset** (`term:lighting-preset`): A library value of lights and an ambient term that previews or bakes lighting without changing the artwork (session preview, `cmd:lighting.bake` writes new layers).
