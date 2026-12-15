# Onion skinning: range, opacity, tint, blend and loop scope

Owner: ASE (part C). Defines the onion-skin settings (session state), `cmd:onion.set`, `qry:onion.get` and
`qry:onion.plan`. Onion skinning is a viewport aid: it never changes a cel and is never exported.

Sources: the pixel editor Onion Skinning documentation (`https://www.pixel-editor.org/docs/onion-skinning/`): activated by F3 or
the timeline icon; range set through the Configure Timeline dialog (number of previous and next frames); a red and blue tint.
Opacity, blend and loop-tag behaviour are not on that page; they are decisions (ADR-0466) stated below.

## 1. Settings (session)

### 1.1 Types

### type:OnionSettings

- **Owner:** ASE

```rust
pub struct OnionSettings {
    pub enabled: bool,
    pub before: u8,                    // frames before the current frame, 0..=16
    pub after: u8,                     // frames after the current frame, 0..=16
    pub opacity: u8,                   // 0..=255, the opacity of each onion frame before blending
    pub blend: BlendMode,              // RAS type; Normal by default
    pub before_tint: Option<Rgba8>,    // tint for frames before; None: no tint (the pixels as stored)
    pub after_tint: Option<Rgba8>,     // tint for frames after
    pub loop_scope: OnionLoopScope,
}

```

### type:OnionLoopScope

- **Owner:** ASE

```rust
pub enum OnionLoopScope { WholeSprite, ActiveTag }
```

### type:OnionPatch

- **Owner:** ASE

```rust
pub struct OnionPatch {
    pub enabled: Option<bool>,
    pub before: Option<u8>,
    pub after: Option<u8>,
    pub opacity: Option<u8>,
    pub blend: Option<BlendMode>,
    pub before_tint: Option<Option<Rgba8>>,   // Some(None) removes the tint
    pub after_tint: Option<Option<Rgba8>>,
    pub loop_scope: Option<OnionLoopScope>,
}
```

Defaults: `enabled = false`, `before = 1`, `after = 0`, `opacity = 128`, `blend = Normal`, `before_tint = Some(red)`, `after_tint = Some(blue)`,
`loop_scope = WholeSprite`, where red is `Rgba8 { r: 255, g: 0, b: 0, a: 255 }` and blue `Rgba8 { r: 0, g: 0, b: 255, a: 255 }`.

Session state, not persisted with the sprite and not undoable (ADR-0466). It is stored per open document in `SessionState` (the field is requested of
ARCH in `structure/_interfaces.md` Contract issue 4; rulings-r1 R4.1).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.onion_range_max` | `16` | frames | `REQ-ASE-541` |
| `limit.onion_opacity_max` | `255` | opacity | `REQ-ASE-541` |

### type:OnionCommand — Payload enum of the `onion` namespace

- **Owner:** ASE

One variant per `cmd:onion.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum OnionCommand {
    Set { document: Id<Document>, patch: OnionPatch },
}
```

### cmd:onion.set — Change onion settings

- **Satisfies:** REQ-ASE-540, REQ-ASE-541
- **Gating:** REQ-ASE-497, REQ-ASE-540, REQ-ASE-541
- **Effects:** none
- **Limits:** limit.onion_range_max
- **Payload:** `OnionSet { document: Id<Document>, patch: OnionPatch }` (type §1.1).
- **Result:** `OnionReceipt { settings: OnionSettings }` (type §1.2).
- **Errors:** err:onion.invalid_range, err:document.not_found
- **Undo:** None: session state. The toggle is also session state.
- **Surfaces:** UI: F3 and the onion icon of `ui:panel.timeline`, `ui:menu.view.onion`, the Configure Timeline dialog (`ui:control.timeline.configure`); MCP `onion_set`; CLI `eidovra onion set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `patch_before_above(Patch, limit.onion_range_max) or patch_after_above(Patch, limit.onion_range_max)` | `err:onion.invalid_range` | `AC-ASE-541.1` |
| 3 | `true` | `ok(onion.patched_state(State, Document, Patch), onion.receipt(State, Document), [])` | `REQ-ASE-540`, `AC-ASE-540.1` |

The payload fields are `Document` and `Patch` (`OnionPatch`); `State` is the state before the command. Row 1 is the document check (AC-ASE-497.2), then the rows follow the `Errors` field. The settings are session state, so the change adds no effect and no history entry (AC-ASE-540.1). The payload has no other field that can be invalid: the opacity is a `u8`, so 256 cannot be expressed (REQ-ASE-541), and no code names an invalid property of the patch, so the command has no property row.


### type:OnionQuery — Payload enum of the `onion` namespace

- **Owner:** ASE

One variant per `qry:onion.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum OnionQuery {
    Get { document: Id<Document> },
    Plan { sprite: Id<Sprite>, document: Id<Document>, frame: Id<Frame>, active_tag: Option<Id<Tag>> },
}
```

### qry:onion.get — Read onion settings

- **Satisfies:** REQ-ASE-540
- **Gating:** REQ-ASE-540
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `OnionSettings`.
- **Errors:** err:document.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-ASE-540` |
| 2 | `true` | `ok(onion.settings_of(State, Document))` | `REQ-ASE-540` |

The payload field is `Document`. The result is the stored `OnionSettings`, which is the default settings in a new session (AC-ASE-540.1).


### qry:onion.plan — Frames drawn as onion skin for a frame

- **Satisfies:** REQ-ASE-542, REQ-ASE-543
- **Gating:** REQ-ASE-542, REQ-ASE-543, REQ-ASE-544
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, document: Id<Document>, frame: Id<Frame>, active_tag: Option<Id<Tag>> }`.
- **Result:** `Vector<OnionEntry>` (type §1.2). Empty when `enabled` is false.
- **Errors:** err:sprite.not_found, err:frame.not_found, err:document.not_found, err:tag.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-542` |
| 2 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-ASE-542` |
| 3 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-ASE-542` |
| 4 | `active_tag_given(ActiveTag) and \+ tag.exists(State, Document, Sprite, tag_id(ActiveTag))` | `err:tag.not_found` | `REQ-ASE-543` |
| 5 | `\+ onion_enabled(State, Document)` | `ok([])` | `REQ-ASE-542` |
| 6 | `true` | `ok(onion.entries(State, Document, Sprite, Frame, ActiveTag))` | `REQ-ASE-542`, `REQ-ASE-543`, `REQ-ASE-544` |

The parameters are `Sprite`, `Document`, `Frame` and `ActiveTag` (an `Option<Id<Tag>>`). The rows follow the order of the `Errors` field; this is a query, so the document check is not moved first. Row 5 gives the empty vector when onion skin is off, after the existence checks. Row 6 is the frame selection of section 2, given by the block below with the wrap rule of `ActiveTag` (REQ-ASE-543). Its entries are views and change no state (REQ-ASE-544).

```noema onion.step
def onion.whole_before :: u64 -> u64 -> u64.
onion.whole_before(I, D) := I - D.

def onion.whole_after :: u64 -> u64 -> u64.
onion.whole_after(I, D) := I + D.

def onion.tag_before :: u64 -> u64 -> u64 -> u64 -> u64.
onion.tag_before(A, J, D, M) := A + ((J + M - D) rem M).

def onion.tag_after :: u64 -> u64 -> u64 -> u64 -> u64.
onion.tag_after(A, J, D, M) := A + ((J + D) rem M).
```

For `WholeSprite`, the Before frame at distance `d` is `F[onion.whole_before(i, d)]` for `d` from 1 to `min(before, i)`, and the After frame is `F[onion.whole_after(i, d)]` for `d` from 1 to `min(after, n - 1 - i)`. With a tag `[a, b]` containing `i`, `m = b - a + 1` and `j = i - a`, the frames are `F[onion.tag_before(a, j, d, m)]` for `d` from 1 to `min(before, m - 1)` and `F[onion.tag_after(a, j, d, m)]` for `d` from 1 to `min(after, m - 1)`. Every operand of `rem` is non-negative because `d` is at most `m - 1`. The tag's direction is not used.


### 1.2 Results

### type:OnionReceipt

- **Owner:** ASE

```rust
pub struct OnionReceipt { pub settings: OnionSettings }
```

### type:OnionEntry

- **Owner:** ASE

```rust
pub struct OnionEntry {
    pub frame: Id<Frame>,
    pub role: OnionRole,
    pub distance: u8,                 // 1-based step count from the current frame, §2
    pub tint: Option<Rgba8>,          // the tint applied to the frame's cels, from the settings of its role
    pub opacity: u8,                  // the onion opacity of the settings (the same for both roles)
    pub blend: BlendMode,             // the onion blend of the settings
}
```

### type:OnionRole

- **Owner:** ASE

```rust
pub enum OnionRole { Before, After }
```

## 2. Frame selection

Let `F = frame_order` with the current frame at index `i`, `n = len`, and the `before` and `after` distances of the settings.

- `WholeSprite`: the Before frames are `F[i-d]` for `d = 1..=min(before, i)`, with no wrap. The After frames are `F[i+d]` for
  `d = 1..=min(after, n-1-i)`, with no wrap.
- `ActiveTag` with `active_tag = Some(t)` whose range is `[a, b]` in `F` and `i` in `[a, b]`: let `m = b - a + 1` and `j = i - a`. The Before
  frames are `F[a + ((j - d) mod m)]` for `d = 1..=min(before, m - 1)`, and the After frames are `F[a + ((j + d) mod m)]` for
  `d = 1..=min(after, m - 1)`. The walk wraps inside the range `[a, b]` in frame order. The tag's direction (ping-pong, reverse) is not used:
  onion skin shows neighbours in time order, and it never shows a frame outside `[a, b]` (decision of this file).
- `ActiveTag` with no active tag, or `i` outside the tag's range: `WholeSprite` rules apply.

The current frame never appears: the distance is clipped at `m - 1` (the other frames of the range), so the walk of §2 reaches the current frame only
at distance `m`, which is never taken. Distance is the step count from the current frame, 1-based. A frame in both the Before and After sets
(possible only with wrap and a short range) appears once per role, with its own tint.

## 3. Composition

An onion frame is composed in two steps, and it is the normal rendering of its frame with an opacity, a blend and a tint on top.

1. **Frame buffer.** For the onion frame `f` of an entry, the buffer `B_f` is the normal flatten of `f` (`structure/layers.md` §5: hidden layers and
   reference layers excluded; every visible layer composited with its own `opacity` and `blend`, groups as `raster/compositing.md` §8.7), where each
   cel's colour is first replaced by the tint's RGB when the entry has a tint, keeping its alpha (decision: the tint replaces colour, the stored alpha
   is the shape). Indexed cels are tinted in RGBA after their palette lookup. With no tint the cels are used as stored.
2. **Onion composite.** `B_f` is composited onto the canvas as one layer by RAS `composite` with `CompositeParams { cel_opacity: 255, layer_opacity:
   entry.opacity, blend: entry.blend }`.

Onion entries are drawn before the current frame, in order of decreasing distance (farthest first), so the current frame is on top. A frame with no
visible layer contributes nothing. Onion skin is a view of the document at other frames: it changes no cel and it is excluded from every export
(`export/` owns export; a flatten with onion skin enabled is a different request and is not produced by part C).

Every operation of §3 is RAS integer arithmetic on 8-bit encoded values (`raster/compositing.md`), so the onion pixels are the same on the canonical CPU
path and in the GPU viewport, bit for bit (ADR-0016). The onion opacity is an integer `0..=255`; no step of §3 uses floating point.

## 4. Requirements

### REQ-ASE-544 — Onion skin never changes the document

- **Statement:** `qry:onion.plan` and the composition are views. No state of the document changes when onion skin is enabled, changed or drawn.
- **Priority:** must

#### AC-ASE-544.1 — No document change

- **Criterion:** For 300 random sprites with onion skin on and every setting combination, the sprite value and the history length are equal before and after evaluating `qry:onion.plan` and the composition, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ase_onion_case,
        holds(sprite_of(onion.drawn_state(state(S), document(S), sprite(S), frame(S), active_tag(S)), document(S), sprite(S)) == sprite_of(state(S), document(S), sprite(S))
              and ase.history_length(onion.drawn_state(state(S), document(S), sprite(S), frame(S), active_tag(S)), document(S)) == ase.history_length(state(S), document(S)))).
evidence := sampled(gen.OnionCase, 300).
```



### REQ-ASE-540 — Onion settings are session state with defaults

- **Statement:** Onion settings are session state with the defaults of §1.1 and are changed only by `cmd:onion.set`.
- **Priority:** must

#### AC-ASE-540.1 — Defaults and no undo

- **Criterion:** A new session's `qry:onion.get` equals the defaults; `onion.set` adds no history entry (the history length is unchanged, zero tolerance).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, ase_new_session_case,
        holds(qry:onion.get(document(S), state(S)) == Ok(onion_settings.default)))
    & all(P, ase_onion_set_case,
        holds(ase.history_length(onion.patched_state(state(P), document(P), patch(P)), document(P)) == ase.history_length(state(P), document(P)))).
evidence := [universal, universal].
```

### REQ-ASE-541 — Range and opacity bounds

- **Statement:** `before` and `after` are in 0..=16 and `opacity` in 0..=255.
- **Priority:** must

#### AC-ASE-541.1 — Bounds

- **Criterion:** `before = 17` and `after = 17` are refused with `err:onion.invalid_range`; 16 is accepted; opacity 256 cannot be expressed and 255 is accepted.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, ase_onion_range_probe,
        holds((cmd:onion.set(document(P), patch(P), state(P)) == Err("onion.invalid_range"))
              == (before(P) > limit.onion_range_max or after(P) > limit.onion_range_max)))
    & all(Q, ase_onion_opacity_probe,
        holds(not_err(cmd:onion.set(document(Q), patch(Q), state(Q)), "onion.invalid_range")))
    & holds(limit.onion_opacity_max == 255).
evidence := [exhaustive, exhaustive, concrete].
```

### REQ-ASE-542 — Frame selection follows §2

- **Statement:** The onion frames are exactly those of §2 for the given settings, scope and frame.
- **Priority:** must

#### AC-ASE-542.1 — Selection reference

- **Criterion:** For 1000 random sprites, frames, ranges and tags, `qry:onion.plan` equals the reference selection of §2, zero tolerance, with each (frame, role) pair at most once per side of its tag wrap.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, ase_onion_selection_case,
        holds(array.len(onion.entries(state(S), document(S), sprite(S), frame(S), active_tag(S)))
                == onion.before_count(state(S), document(S), sprite(S), frame(S), active_tag(S)) + onion.after_count(state(S), document(S), sprite(S), frame(S), active_tag(S))
              and array.all(onion.reference_before(state(S), document(S), sprite(S), frame(S), active_tag(S)),
                            R => array.any(onion.entries(state(S), document(S), sprite(S), frame(S), active_tag(S)),
                                           E => frame(E) == frame(R) and role(E) == Before() and distance(E) == distance(R)))
              and array.all(onion.reference_after(state(S), document(S), sprite(S), frame(S), active_tag(S)),
                            R => array.any(onion.entries(state(S), document(S), sprite(S), frame(S), active_tag(S)),
                                           E => frame(E) == frame(R) and role(E) == After() and distance(E) == distance(R)))
              and (\+ array.has_repeat(array.map(array.filter(onion.entries(state(S), document(S), sprite(S), frame(S), active_tag(S)), E => role(E) == Before()), E => frame(E))))
              and (\+ array.has_repeat(array.map(array.filter(onion.entries(state(S), document(S), sprite(S), frame(S), active_tag(S)), E => role(E) == After()), E => frame(E)))))).
evidence := sampled(gen.OnionSelection, 1000).
```

### REQ-ASE-543 — Loop-tag wrap

- **Statement:** With `ActiveTag` loop scope, the Before and After frames wrap inside the tag range and never leave it.
- **Priority:** must

#### AC-ASE-543.1 — Frames stay inside the tag

- **Criterion:** For 500 random tags with ping-pong and reverse directions and current frames inside them, every onion entry's frame is inside the tag range
  and differs from the current frame, and the Before and After sets equal the reference of §2 for the tag's range (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, ase_ping_pong_or_reverse_tag_case,
        holds(array.all(onion.entries(state(T), document(T), sprite(T), frame(T), Some(tag(T))),
                        E => array.any(tag.frames(state(T), document(T), sprite(T), tag(T)), F => F == frame(E)) and frame(E) \== frame(T))
              and array.all(onion.reference_before(state(T), document(T), sprite(T), frame(T), Some(tag(T))),
                            R => array.any(onion.entries(state(T), document(T), sprite(T), frame(T), Some(tag(T))),
                                           E => frame(E) == frame(R) and role(E) == Before() and distance(E) == distance(R)))
              and array.all(onion.reference_after(state(T), document(T), sprite(T), frame(T), Some(tag(T))),
                            R => array.any(onion.entries(state(T), document(T), sprite(T), frame(T), Some(tag(T))),
                                           E => frame(E) == frame(R) and role(E) == After() and distance(E) == distance(R)))
              and array.len(onion.entries(state(T), document(T), sprite(T), frame(T), Some(tag(T))))
                  == onion.before_count(state(T), document(T), sprite(T), frame(T), Some(tag(T))) + onion.after_count(state(T), document(T), sprite(T), frame(T), Some(tag(T))))).
evidence := sampled(gen.PingPongOrReverseTag, 500).
```

### REQ-ASE-545 — Tint and blend composition rule

- **Statement:** Onion composition uses the tint, opacity and blend rule of §3, and only RAS compositing.
- **Priority:** must

#### AC-ASE-545.1 — Composition reference

- **Criterion:** For 500 random cels with random tints, opacities and blends, the onion pixel equals the reference of §3 composed through RAS `composite`, zero tolerance.
  For a sprite whose layer has opacity 128 and no tint, the onion frame at onion opacity 255 and Normal blend equals the normal frame of that frame (the layer's
  own opacity is applied once, inside the normal flatten), and at onion opacity 128 it equals the normal frame composited over the canvas with `layer_opacity`
  128 (zero tolerance).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, ase_tinted_onion_cel_case,
        holds(onion.pixel(state(C), document(C), sprite(C), entry(C), x(C), y(C), canvas_pixel(C))
              == ras.composite_pixel(onion.frame_buffer_pixel(state(C), sprite(C), entry(C), x(C), y(C)), canvas_pixel(C), 255, opacity(entry(C)), blend(entry(C)))))
    & holds(onion.frame_image(ase.fixture_sprite("onion_layer_opacity_128"), first_frame(ase.fixture_sprite("onion_layer_opacity_128")), 255, Normal())
              == sprite.flatten_frame(ase.fixture_sprite("onion_layer_opacity_128"), first_frame(ase.fixture_sprite("onion_layer_opacity_128")))
            and onion.frame_image(ase.fixture_sprite("onion_layer_opacity_128"), first_frame(ase.fixture_sprite("onion_layer_opacity_128")), 128, Normal())
              == ras.composite_image(sprite.flatten_frame(ase.fixture_sprite("onion_layer_opacity_128"), first_frame(ase.fixture_sprite("onion_layer_opacity_128"))),
                                     ase.canvas(ase.fixture_sprite("onion_layer_opacity_128")), 255, 128, Normal())).
evidence := [sampled(gen.TintedOnionCel, 500), concrete].
```

## 5. Tests

### TEST-ASE-540 — Onion defaults and no history
- **Verifies:** AC-ASE-540.1
- **Method:** Unit test of defaults and history length after `onion.set`.

### TEST-ASE-541 — Onion bounds
- **Verifies:** AC-ASE-541.1
- **Method:** Table test of 0, 16, 17 for before and after.

### TEST-ASE-542 — Onion selection reference
- **Verifies:** AC-ASE-542.1, AC-ASE-543.1
- **Method:** 1000 random cases against the reference selection; tag-wrap containment for 500 cases.

### TEST-ASE-543 — Onion no document change
- **Verifies:** AC-ASE-544.1
- **Method:** 300 sprites with every setting combination, equality checks before and after.

### TEST-ASE-544 — Onion composition
- **Verifies:** AC-ASE-545.1
- **Method:** 500 random cels against the reference composition through RAS.

## 6. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:AseOnionCase

- **Owner:** ASE

```rust
/// The onion drawing of a frame (AC-ASE-544.1).
pub struct AseOnionCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub active_tag: Option<Id<Tag>>,
}
```

### type:AseOnionSelectionCase

- **Owner:** ASE

```rust
/// The onion frames of a frame (AC-ASE-542.1).
pub struct AseOnionSelectionCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub active_tag: Option<Id<Tag>>,
}
```

### type:AsePingPongOrReverseTagCase

- **Owner:** ASE

```rust
/// The onion frames of a frame of a ping-pong or reverse tag (AC-ASE-543.1).
pub struct AsePingPongOrReverseTagCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub tag: Id<Tag>,
}
```

### type:AseNewSessionCase

- **Owner:** ASE

```rust
/// A document that has no onion settings yet (AC-ASE-540.1).
pub struct AseNewSessionCase {
    pub state: AppState,
    pub document: Id<Document>,
}
```

### type:AseOnionSetCase

- **Owner:** ASE

```rust
/// A `cmd:onion.set` (AC-ASE-540.1).
pub struct AseOnionSetCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub patch: OnionPatch,
}
```

### type:AseOnionRangeProbe

- **Owner:** ASE

```rust
/// A `cmd:onion.set` with a before and an after range (AC-ASE-541.1).
pub struct AseOnionRangeProbe {
    pub state: AppState,
    pub document: Id<Document>,
    pub patch: OnionPatch,
    pub before: u8,
    pub after: u8,
}
```

### type:AseOnionOpacityProbe

- **Owner:** ASE

```rust
/// A `cmd:onion.set` with an opacity (AC-ASE-541.1).
pub struct AseOnionOpacityProbe {
    pub state: AppState,
    pub document: Id<Document>,
    pub patch: OnionPatch,
}
```

### type:AseTintedOnionCelCase

- **Owner:** ASE

```rust
/// One pixel of one onion frame over a canvas pixel (AC-ASE-545.1).
pub struct AseTintedOnionCelCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub entry: OnionEntry,
    pub x: u32,
    pub y: u32,
    pub canvas_pixel: PixelValue,
}
```
