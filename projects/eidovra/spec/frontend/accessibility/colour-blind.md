# Colour-blind-safe overlays and non-colour cues

Owner: UI. Every overlay, handle, readout and comparison in the viewport carries its information in
more than one channel. Colour is a second channel. This file fixes the palette, the lightness variant
formula, the families of overlays that can be shown together, the cue of each category, and the test that
checks separation under simulated colour-vision deficiency. The palette is the one of ADR-0981.

## 1. Rule

1. No information is given by colour alone (WCAG 1.4.1 cited in `index.md`).
2. Every overlay category has at least one non-colour cue: dash pattern, line width, shape, fill
   pattern, or a text label.
3. Categories that appear together in one view are pairwise separated by the test of §6: by colour distance where the
   palette allows it, and otherwise by a distinct non-colour cue together with a colour that is still distinguishable.
   Every category has one colour, and no two categories of the same test set share a colour.
4. Canonical pixel colours are never altered by an overlay colour choice: overlays are drawn on top
   and never written into a buffer.
5. A colour is reserved for one family (§2.2). Sky blue is reserved for guides; no other category uses its exact value (the dark
   variant "dark sky" is a different colour, used by two categories that are never in one test set, §2.2).

## 2. Palette

The overlay palette is the Okabe-Ito set (eight colours including black), plus white, two neutral greys
and the lightness variants of §2.1. Values are sRGB, 8-bit, and are composited with the encoded-value rule of
`raster/` for overlays.

| Name | Hex | Reserved use |
|---|---|---|
| Black | `#000000` | selection outline first pass; light outline of LightGizmos |
| White | `#FFFFFF` | selection outline second pass |
| Orange | `#E69F00` | gizmo rotation rings (every family) |
| Sky blue | `#56B4E9` | guides only (scene family); no other category uses sky blue or its exact value |
| Bluish green | `#009E73` | base of the lightness variants "light bluish green" (gizmo Y axis, every family) and "dark bluish green" (constraints) |
| Yellow | `#F0E442` | light gizmos and light direction arrows (scene family) |
| Blue | `#0072B2` | gizmo Z axis (every family) |
| Vermillion | `#D55E00` | gizmo X axis (every family); compare difference pixels |
| Reddish purple | `#CC79A7` | gizmo centre handle (every family); base of "light purple" (anchors, contact points) and "dark purple" |
| Dark grey | `#404040` | static colliders (physics family); socket outline (rig family) |
| Grey | `#808080` | grid lines at alpha 0.5, major lines at alpha 0.8 (scene family) |
| Backdrop grey | `#B0B0B0` | backdrop of compare unchanged pixels (compare family) |

### 2.1 Lightness variants

A lightness variant of a colour `c` is a second colour of the same hue, used where a family needs a further
distinct colour of one hue (`viewport/overlays-inspection.md` §6.2 to §6.5, and the table of §2.2). There are two,
the dark and the light variant:

```
lab  = OKLab(c)                            // §6.2 constants, f64
dark : lab' = (0.5 * lab.L, lab.a, lab.b)           // the lightness is halved; a and b are unchanged
light: lab' = (0.5 + 0.5 * lab.L, lab.a, lab.b)     // the lightness moves half way to 1; a and b are unchanged
c'   = sRGB_encode(OKLab_inverse(lab'))    // per channel; each linear channel clipped to [0, 1] before encoding
```

A variant of a colour is a pure function of the base colour. The names used in this file are the variant of the
named base colour: "dark orange" is the dark variant of `#E69F00`, "dark sky" of `#56B4E9`, "dark yellow" of `#F0E442`,
"dark vermillion" of `#D55E00`, "dark bluish green" of `#009E73`, "dark blue" of `#0072B2` and "dark purple" of
`#CC79A7`; "light bluish green" is the light variant of `#009E73` and "light purple" of `#CC79A7`. The implementation
computes each variant with §2.1; the specification names them and does not list their hex values.

The lightness of the categories of one test set is spread on purpose: where two categories of one test set have the hue
of the same row of the palette (the same Okabe-Ito base), one is a dark and the other a light variant or the base, so
their `OKLab.L` differ by construction of §2.1 (a dark variant has half the lightness of its base and a light variant is half way from it to 1). Lightness survives the three simulations better than hue does, which is why the
assignment of §2.2 separates the pairs that the deuteranopia and protanopia simulations collapse (green against
purple or grey, and orange against green) by lightness first.

### 2.2 Overlay categories and their colours

Families are the groups of §6.1. The colour column is the value a category is drawn with and the value the
separation test uses for it.

| Category (`OverlayKind`) | Family (§6.1) | Colour | Cue (§7) |
|---|---|---|---|
| Gizmos, X axis | every | `#D55E00` | letter X |
| Gizmos, Y axis | every | light bluish green | letter Y |
| Gizmos, Z axis | every | `#0072B2` | letter Z |
| Gizmos, centre handle | every | `#CC79A7` | circle |
| Gizmos, rotation rings | every | `#E69F00` | ring band |
| SelectionOutline (pixel and object) | every | `#000000` and `#FFFFFF` two-pass | marching ants |
| Grid | scene | `#808080` alpha 0.5 | brightness step |
| Guides | scene | `#56B4E9` | straight dashed line, 6 on, 4 off |
| LightGizmos | scene | `#F0E442` with `#000000` outline | arrow and circle |
| Colliders, static | physics | `#404040` | solid 1 px |
| Colliders, kinematic | physics | dark sky | dash 4 on, 2 off |
| Colliders, in contact | physics | dark vermillion | solid 2 px |
| Constraints | physics | dark bluish green | dash 2 on, 2 off; spring zigzag |
| Anchors | physics | light purple | filled square; letter A |
| Forces | physics | dark yellow | arrow with a filled triangular head; readout in N |
| Displacement | physics | dark blue | arrow with an open chevron head; readout in m |
| Skeleton bones, even depth | rig | dark orange | solid line |
| Skeleton bones, odd depth | rig | dark sky | dash 4 on, 2 off |
| IkReach | rig | dark yellow | dashed circle, 6 on, 4 off |
| Joint limits | rig | dark vermillion | sector or cone; dash when violated |
| Sockets | rig | `#404040` outline, no fill | diamond; letter S |
| ContactPoints | rig | light purple | cross |
| Compare difference | compare | `#D55E00` | dot (colour pixels) and hatch (alpha pixels) |
| Compare unchanged | compare | right revision at 25 percent opacity over `#B0B0B0` | opacity step |

- Assignment history (DEF-UI-R1-504, ADR-0146 item 8). The gizmo Y axis is the light variant of bluish green, the anchors
  and the contact points are the light variant of reddish purple, and sky blue is the colour of guides alone; the IK reach
  ring and the static collider no longer share it. No colour of a category equals the colour of another category in any one
  of the twelve sets (§6.1). Rounds 3 and 4 computed that, with 22 categories of eight Okabe-Ito hues and their lightness
  variants, some pairs of a set stay below 0.10 OKLab distance under one simulation (a deuteranope sees green and red hues
  as near neighbours, a tritanope sees blue and green as near neighbours); the colours of one set cannot all be 0.10 apart
  in the reduced gamut of one deficiency. The test of §6.3 therefore requires, for every pair, either that distance or a
  second channel (the two-class rule of ADR-0019, which refines ADR-0981 and ADR-0996 on this point): a pair below 0.10 passes only if its two categories have different cues (§2.2 and §7) and are still
  `0.02` apart. The distance of each pair after each simulation is the output of TEST-UI-621, recorded in the stack gate;
  this specification states no hand-computed distance.
- Gizmos: the table rows are the colours of the gizmo handles. The gizmo is one overlay kind, and each of its
  handles is one category in the test.
- Canvas content is not an overlay and has no entry in the test sets: Depth uncovered (`#FF00FF` and `#000000`
  checkerboard, `overlays-inspection.md` §3.3.1) and Part colours (`overlays-inspection.md` §3.3.2) are drawn as
  the canvas in the inspection modes, where the pattern or the printed part id is the cue.
- The bone colours of the rig family alternate by parent-chain depth, so the two bone categories are both in the
  rig test set.

## 3. Grid

- Grid lines: grey `#808080` at alpha 0.5; major lines at alpha 0.8. The cue is the brightness step
  (major versus minor), not hue.
- Grid cell labels, when shown in the ruler, are text.

## 4. Selection and cursor outlines

- Marching ants: a black pass and a white pass per dash (`viewport/overlays-inspection.md` §8.2). The pattern is
  black and white only; it has no hue.
- Canvas cursor: black and white crosshair (`keyboard-focus.md` §3.2).
- Object selection outline: the same two-pass rule with a 6-on, 3-off dash (`overlays-inspection.md` §8.2) so it
  differs in pattern from the pixel selection.
- Focus indicator: not an overlay. It is the single focus ring of `design-system/color.md` §5 (the `focus_ring`
  token, equal to the accent), shown only when keyboard modality is set (ADR-0959 item 4). It has no black or white
  pair, and its contrast is the one ratio check of AC-DS-013.1.

## 5. Comparison and differences

- Difference pixels (`viewport/manipulation.md` §6.1): vermillion `#D55E00` at alpha 1.0, with a non-colour cue per
  class of difference:
  - colour-channel differences: one physical pixel dot at the centre of each 4 by 4 physical-pixel block;
  - alpha-only differences: a diagonal hatch of 4 physical pixels on, 4 off.
- Unchanged pixels are drawn as the right revision at 25 percent opacity over the backdrop `#B0B0B0`. The
  opacity step is the cue; the backdrop is the colour of the category.
- Split divider: a 2-point line with a grip mark; the position is the cue.

## 6. Separation test

### 6.1 Families and sets

Overlays are grouped into families. A family is a set of categories whose colours must be pairwise separated.
The **every** family is the gizmo handles and the selection outline (§2.2). The families are **scene**,
**physics**, **rig** and **compare** (the compare categories only).

The view combinations that the viewport can show together are fixed by two rules:

- Physics and rig overlays are never shown in one view. They are shown only in the workspace that owns them
  (`viewport/overlays-inspection.md` §6.5).
- Scene overlays may be shown with either of them, and with the compare categories.

A **test set** is built from a mode and a combination of families:

- Edit mode: the every family, plus the chosen families. The gizmo handles are present.
- Compare mode: the selection outline and the two compare categories, plus the chosen families. The gizmo is hidden
  in compare mode (`viewport/overlays-inspection.md` §1).

The combinations of families are the empty combination, `{scene}`, `{physics}`, `{rig}`, `{scene, physics}` and
`{scene, rig}`. That gives twelve test sets (two modes by six combinations). The test sets are generated from the
`OverlayKind` table and these rules. TEST-UI-621 enumerates the generated sets; it does not use a hand-written list.
A category added to `OverlayKind` without a row in §2.2 fails the test (TEST-UI-622 for the cue table).

### 6.2 Constants

- Colour-vision deficiency simulation (Machado, Oliveira and Fernandes, 2009, severity 1.0). The matrices are
  applied to linear RGB (§6.3). Protanopia:

```
[ 0.152286   1.052583  -0.204868 ]
[ 0.114503   0.786281   0.099216 ]
[-0.003882  -0.048116   1.051998 ]
```

  Deuteranopia:

```
[ 0.367322   0.860646  -0.227968 ]
[ 0.280085   0.672501   0.047413 ]
[-0.011820   0.042940   0.968881 ]
```

  Tritanopia:

```
[ 1.255528  -0.076749  -0.178779 ]
[-0.078411   0.930809   0.147602 ]
[ 0.004733   0.691367   0.303900 ]
```

  Source: the matrices of the published Machado et al. table, as reproduced on the CVD simulation page of the Universidade
  Federal do Rio Grande do Sul, https://www.inf.ufrgs.br/~oliveira/pubs_files/CVD_Simulation/CVD_Simulation.html (retrieved for
  this specification; the page does not state the colour space, so the convention of linear RGB is pinned by the golden
  values below). The paper is Machado, G. M., Oliveira, M. M., Fernandes, L. A. F., "A Physiologically-based Model for
  Simulation of Color Vision Deficiency", IEEE TVCG 15(6), 2009.

- Golden values for TEST-UI-621, one simulated colour per deficiency, from `#D55E00` (vermillion), each rounded to the
  nearest 8-bit channel value:
  - protanopia: `#D55E00` simulates to `#817100`;
  - deuteranopia: `#D55E00` simulates to `#9E8C00`;
  - tritanopia: `#D55E00` simulates to `#EB4050`.
  The intermediate linear values are `R = 0.665391`, `G = 0.111924`, `B = 0`, and a negative channel after the matrix
  is clipped to 0 before encoding.

- sRGB to linear: IEC 61966-2-1 transfer function. For encoded `c` in `[0, 1]`: `c / 12.92` when `c <= 0.04045`, otherwise
  `((c + 0.055) / 1.055)^2.4`. Encoding is the inverse of this function, applied per channel after clipping to `[0, 1]`.
- OKLab (Ottosson, https://bottosson.github.io/posts/oklab/, the matrices of the 2021-01-25 revision). For linear sRGB
  `(R, G, B)`:

```
l = 0.4122214708 R + 0.5363325363 G + 0.0514459929 B
m = 0.2119034982 R + 0.6806995451 G + 0.1073969566 B
s = 0.0883024619 R + 0.2817188376 G + 0.6299787005 B
l' = cbrt(l),  m' = cbrt(m),  s' = cbrt(s)
L = 0.2104542553 l' + 0.7936177850 m' - 0.0040720468 s'
a = 1.9779984951 l' - 2.4285922050 m' + 0.4505937099 s'
b = 0.0259040371 l' + 0.7827717662 m' - 0.8086757660 s'
```

  The inverse is the matrix inverse of the two steps above, computed with `cbrt` replaced by cubing. `cbrt` is taken from
  `eidovra-math` (contracts.md §10 rule 3). Distances are Euclidean in `(L, a, b)` in `f64`.

### 6.3 Test

The two pair classes below are the decision of ADR-0019 (refining ADR-0981 and ADR-0996): colour-separated at 0.10, or cue-separated at 0.02 with a distinct cue.

- For each test set of §6.1 and each deficiency `D` in {protanopia, deuteranopia, tritanopia}: simulate each colour
  `c` as `c_D = sRGB_encode(M_D * sRGB_to_linear(c))`, convert `c_D` to OKLab, and compute every pairwise OKLab
  distance between colours of the set. The colour of a category is its base colour of §2.2; a lightness variant is
  computed by §2.1 before simulation.
- A pair of distinct categories `(p, q)` of a set, for a deficiency `D`, has distance `d(p, q, D)` (OKLab, §6.2) and one of
  three classes:
  - **colour-separated**: `d >= 0.10`;
  - **cue-separated**: `0.02 <= d < 0.10` and the cue of `p` differs from the cue of `q`. Two cues differ when the Cue
    column of §2.2 gives a different dash pattern, line width, shape, letter, head style, fill pattern or readout unit
    (`0.02` is the OKLab step of a just-noticeable colour difference);
  - **failing**: `d < 0.02`, or `d < 0.10` with equal cues, or equal colours before simulation (`d = 0`).

Representation of the two-pass and the two-colour categories (DEF-UI-R7-602). `SelectionOutline` has two colours, `#000000` and `#FFFFFF`, drawn in two passes. For the test it is represented by the colour `#000000` in one entry and by `#FFFFFF` in a second entry of the same category, and a set that contains the category passes only if both entries pass every pair of the set, so the category is never judged by one of its two colours alone. `Compare unchanged` is represented by the composite colour of its 25 percent opacity over `#B0B0B0` (the stated source and background), computed in linear light before simulation. The geometry overlays and the handle classes of §7 have no row in the test sets, because their colour is chosen from the canvas under them or is an axis colour already tested, and their cues are the rows of §7 (AC-UI-605.2).
- Pass: for each test set and each deficiency, zero failing pairs. A pair that shares a colour is failing, because its
  distance is `0`. The sets are built so that no two categories of one set share a colour before simulation (§2.2), and
  no two categories of one set have equal cues in §2.2 (TEST-UI-622 checks this).
- The test output is a table of the pairwise distances for each set and each `D` with the class of each pair, and the
  count of cue-separated pairs. That table is generated by the test in the stack gate and recorded in the round record. It
  is not hand-computed in this specification; the golden values of §6.2 are the only simulated numbers the specification
  states.
- A failing pair is repaired by changing the colour of one category in §2.2 (a new lightness variant or another palette
  entry) or by giving one of the two a distinct cue; a category is never excluded from a set to make a test pass.

## 7. Non-colour cues by category

| Category | Cue besides colour |
|---|---|
| Grid | brightness step major and minor |
| Rulers and guides | guide straight dashed line, 6 on, 4 off; ruler tick labels |
| Axes | letter X, Y, Z beside the arrowhead; fixed order |
| Gizmo centre and rings | circle shape; band width |
| Joint limits | dash when violated, sector or cone shape |
| Bones | double outline on the selected bone; dash style alternates by depth |
| IK reach | dashed circle, 6 on 4 off (a circle, where a guide is a straight line) |
| Sockets | diamond shape; letter S |
| Contact points | cross shape |
| Colliders | solid 1 px (static), dashed 4 on 2 off (kinematic), solid 2 px (in contact) |
| Constraints and springs | dash 2 on 2 off; zigzag for springs |
| Anchors | filled square; letter A |
| Forces | arrow length (formula of `viewport/overlays-inspection.md` §6.4), filled triangular head and numeric readout in N |
| Displacement | arrow length, open chevron head and numeric readout in m |
| Lights | direction arrow and radius circle (shapes) |
| Selection | marching ants and two-pass black and white |
| Hover | 2-point outline thickening |
| Compare | dot for colour differences; hatch for alpha-only differences; divider line; opacity step for unchanged |
| Depth inspection | luminance ramp; checkerboard for uncovered pixels |
| Part inspection | printed part id in the readout |
| Geometry edges | line of 1 px; colour black or white by the luminance rule of `viewport/overlays-inspection.md` §6.1 |
| Geometry vertices | square of 3 by 3 physical pixels, 4 by 4 when selected |
| Geometry normals | segment of 12 logical points ending in a filled dot of radius 2 |
| Axis shaft and arrowhead (handle class) | shaft width 2 and arrowhead; letter X, Y or Z |
| Plane handle | square 18 by 18 at the offset of `viewport/manipulation.md` §4.2 |
| Centre handle | circle radius 6 |
| Rotation ring | ring band of 10 points |
| Scale handle | square 8 by 8 at the axis end |
| Joint ring (bone) | ring radius 28, thickness 10 |
| IK end effector | square 10 |
| IK pole | diamond 10 |
| Ruler strip | tick labels (the Rulers and guides row) |
| Guide | straight dashed line (the Rulers and guides row) |

## 8. Luminance and contrast

- Relative luminance of an encoded colour `c` (WCAG 2.2, https://www.w3.org/TR/WCAG22/): `Y = 0.2126 R + 0.7152 G + 0.0722 B` on
  linear channels from §6.2. The contrast ratio is `(max(Y1, Y2) + 0.05) / (min(Y1, Y2) + 0.05)`.
- Mean canvas luminance for geometry edges (`viewport/overlays-inspection.md` §6.1) is the mean of `Y` over the canvas
  pixels it samples, as that section defines.

## 9. Platform notes

The palette and cues are identical on both hosts. The browser's forced-colours mode is not used by this
area: where the host forces colours, the cues of §7 still apply because they are not colour.
