# References, external facts, and reference fields

Owner: ANI. Subsystem index: [index.md](index.md). This file lists (§1) the reference fields ANI adds to other owners' data,
with the deletion, duplication and import policies that DATA's reference table (`data-model/references.md`) must carry
(ADR-0205, REQ-ANI-009); (§2) the rule for channels that target generated nodes; and (§3) the external sources the
normative text relies on, with the facts verified from them.

## 1. Reference fields introduced by ANI

Policies: `Cascade` removes the referrer; `Nullify` clears an optional field; `Reject` refuses the deletion and lists the
referrers. Duplication and import follow `references.md` rules of DATA (keep external, remap internal through `IdRemap`).

| Id | Field | Target | Cardinality | Scope | Delete | Duplicate | Import |
|---|---|---|---|---|---|---|---|
| A01 | `ChannelTarget::NodeTransform.node`, `ComponentParameter.node` | `Node` (DATA) | 1 | same asset | Reject | Remap | Remap |
| A02 | `ChannelTarget::BoneTransform.bone`, `MaskRoot::Bone` | `BoneId` (RIG) | 1 | same asset | Reject | Remap | Remap |
| A03 | `MaskRoot::Node` | `Node` (DATA) | 1 | same asset | Cascade (entry removed) | Remap | Remap |
| A04 | `ChannelTarget::SpriteFrame.sprite`, `SpriteLayerProperty.sprite` | `Sprite` (PXL) | 1 | same document | Reject | Remap | Keep |
| A05 | `ChannelTarget::SpriteLayerProperty.layer` | `Layer` (PXL) | 1 | same document | Reject | Remap | Remap |
| A06 | `ChannelValue::Frame` in keys | `Frame` (PXL) | 1 | sprite of the channel | Reject | Remap | Remap |
| A07 | `ChannelTarget::MaterialParameter.material` | `Material` (ART) | 1 | same document | Reject | Remap | Keep |
| A08 | `ChannelTarget::GeneratorParameter.instance` | `GeneratorInstance` (SYN) | 1 | same document | Reject | Remap | Remap |
| A09 | `ChannelTarget::IkTarget.chain` | `IkChain` (RIG) | 1 | same asset | Reject | Remap | Remap |
| A10 | `LayerSource::Clip.clip`, `AnimState.clip`, `clip.create_from_tag` source | `Clip` (ANI) | 1 | same document | Reject (`err:clip.in_use`) | Keep (external) | Remap |
| A11 | `AnimationBinding.base` | `AnimStateMachine` (ANI, same binding) | 0..1 | same binding | Nullify (`animstate.delete` clears it in the same step) | Remap | Remap |
| A12 | `AnimTransition` keys `from`, `to`; `Condition.param` | `StateName`, `StateParamName` (ANI, same machine) | 1 | same machine | Cascade (transition or condition removed) for states; Reject for parameters in use | Remap | Remap |
| A13 | `Keyframe` and `AnimEvent` ids, `AnimLayer` ids | own entities | 1 | own binding or clip | Cascade with the owner | Fresh ids | Remap |
| A14 | `RecordedSource.baked` (`ChannelDriver::Recorded`, `LayerSource::Physics`) | `BakedChannels` (PHY), a pinned project object (ADR-0660) | 1 per source | same document | Cascade (the driver is removed with its channel; the pin is released when no driver refers to it) | Keep (same hash) | Keep (same hash; the object is imported with the document) |

Notes:

- A01, A02 and A09 extend DATA's rule R07 (channel targets must be in the same asset): DATA must list them as rows.
- A04 to A08 are cross-owner references to objects ANI does not own; their owners decide their own removal. Deleting the
  referent while a key or channel refers to it returns the owner's `in_use` error with the referrers, which ANI supplies for its own
  clips through `qry:clip.referrers`; the owners' validators apply the same check to their referents (`_interfaces.md`).
- The reference `RecordedSource.baked` is a content hash of a pinned project object (A14, ADR-0660). It is removed only with its
  driver. A missing pinned object is `err:anim.recording_unavailable` at evaluation (drivers.md §2); it cannot be created by
  evaluation.
- Session references (`PlaybackTarget`) are not document references. A playback target is never left dangling: deleting the
  asset of a `Binding` target, or the clip of a `Clip` target, is refused with `err:anim.in_use` (errors.md; time.md §4). The
  asset deletion command is DATA's, so it calls the ANI check of time.md §4 (DEF-DATA-R7-830).

The table above is the complete list of ANI reference fields. Every row names a policy, so `validate.document` can check the
rule without guessing (AC-ANI-009.1).

**Clip policies (normative, DEF-ANI-R11-363).** A clip is a document object and is never copied with an asset (model.md §1,
`Clip`). Row A10 therefore carries the same policies as DATA's row R06 (`data-model/references.md`) for the clip references of
`Component::AnimationBinding`: duplication keeps the reference to the external clip (`Keep (external)`), and an import remaps it
through the `IdRemap` of the document import that carries the clip (`Remap`). Deletion is `Reject`.

The rows A01 to A09, A11 to A13 and the R07 extension for A01, A02 and A09 are needed in DATA's table; `data-model/references.md`
holds only R06 and R07 for ANI today, so AC-ANI-009.1 depends on DATA's rows (`_interfaces.md`, DATA request).

## 2. Channels targeting generated nodes

Generated nodes are never stored (ADR-0206). A channel may target a generated node by its derived id (contracts §6.3). Such a
channel is stored in the clip, and it drives the node only while the generator output of its instance contains the node.
When regeneration removes the node the channel becomes inactive; `validate.asset` reports the warning rule `R-ANI-W2`
(tests.md §2) and no value is produced for that target. Creating a channel on a generated node requires the node to be
present in the effective tree at the time of the command; a missing node is `err:node.not_found` (DATA).

## 3. External sources and verified facts

Each entry lists what was verified and the normative text that depends on it.

### 3.1 pixel editor tag directions and repeat (PXL file format)

- Source: pixel editor file specification, Tags chunk `0x2018`, `https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md`
  (fetched 2026-12-07).
- Verified: the loop direction byte has four values: `0` Forward, `1` Reverse, `2` Ping-pong, `3` Ping-pong Reverse. The repeat
  field is a WORD: `0` means no count (loops indefinitely in the UI, plays once on export, ping-pong plays once in each
  direction); `1` plays once (ping-pong plays one direction only); `2` plays twice (ping-pong plays one direction then the
  reverse); `N` plays N times. Frame duration is a WORD in milliseconds.
- Used by: drivers.md §5.1 (repeat table), `Tag::repeat` (PXL). The expansion of ping-pong into forward and reverse passes
  is ANI's rule and is stated in drivers.md §5.1.
- Note: the user documentation page `https://www.pixel-editor.org/docs/tags/` (fetched 2026-12-07) lists three animation directions
  (Forward, Reverse, Ping-pong) and does not describe the repeat count. The file specification is therefore the authority for
  the fourth direction and the repeat semantics.

### 3.2 glTF 2.0 animation interpolation

- Source: Khronos glTF 2.0 specification, `https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html`. Fetched 2026-12-07; the
  page is longer than one fetch, and only its table of contents was read.
- Verified: Appendix C of the specification has the sections Step Interpolation, Linear Interpolation, Spherical Linear
  Interpolation and Cubic Spline Interpolation (C.2 to C.5), and section 5.8.2 defines `animation.sampler.interpolation`.
- Used by: the design of `AnimCurve` (`Constant`, `Linear`, `Bezier` map to STEP, LINEAR and cubic-spline behaviour), and the
  slerp of curves.md §5. The glTF cubic spline uses tangents scaled by the key time difference; ANI's handles are stored in
  time units directly (curves.md §2), which is equivalent and documented there. The exact appendix formulas were not
  re-read; ANI's formulas are normative in curves.md.

### 3.3 Cubic Bézier time solving

- Source: `https://github.com/gre/bezier-easing` (fetched 2026-12-07). Verified: the library states that it projects the X
  coordinate of a cubic Bézier onto the curve with "fast heuristics (involving dichotomic search, newton-raphson, sampling)"
  and is based on the CSS transition implementations of Firefox and Chrome.
- Not verified from the source: the library's iteration counts and thresholds. ANI's constants (curves.md §2.2) are its own and are
  stated in full.

### 3.4 Ramer–Douglas–Peucker simplification

- Source: `https://en.wikipedia.org/wiki/Ramer%E2%80%93Douglas%E2%80%93Peucker_algorithm` (fetched 2026-12-07). Verified: the algorithm
  keeps the endpoints, finds the interior point farthest from the chord, compares it with the tolerance, and recurses on the two
  sub-polylines; the worst case is O(n²) and the best case Ω(n log n).
- Used by: curves.md §6. The distance measure (vertical, per component, in time-linear interpolation) is ANI's and is stated there.

### 3.5 Classic sources cited without fetching

These are cited for the mathematical forms used and were not fetched in this revision:

- Shoemake, K., "Animating rotation with quaternion curves", SIGGRAPH 1985 (slerp).
- Catmull, E. and Rom, R., "A class of local interpolating splines", 1974 (the tangent form behind Auto tangents, curves.md §3).
- Perlin, K., "Improving noise", SIGGRAPH 2002 (the smootherstep fade `6t⁵ − 15t⁴ + 10t³` used by drivers.md §1.1).
- Microsoft, "Rasterization Rules" (cited by ADR-0412; not used by ANI).

### 3.6 Related decisions in this specification

- ADR-0005 and contracts §14 (jobs, for baking as a job later), ADR-0008 (libm transcendentals), ADR-0012 (draw_u64 and streams,
  used by Noise), ADR-0205 (reference policies), ADR-0206 (generated nodes not stored), ADR-0152 (queries answer for closed
  projects), ADR-0252 (SYN gradient noise, the family of drivers.md §1 Noise).
