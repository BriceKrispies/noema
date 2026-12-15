# Parity gaps: the Stabilizer

Owner: PXL (area PXL, parity gap files); the setting and the control are rendered by UI, the smoothing runs in the UI boundary that builds the stroke samples. Identifiers: REQ-PXL-1101 and REQ-PXL-1102, AC-PXL-1101.n and AC-PXL-1102.n, TEST-PXL-1101 and TEST-PXL-1102. Decision: ADR-1260, which supersedes the earlier exclusion of the Stabilizer (`tools/navigation-picking.md` §4 rule 4 of before, `baseline.md` §2.2, `classic/part-a.md`).

Sources, read 2026-12-12. The Dynamics page (https://www.pixel-editor.org/docs/dynamics/) says that the Stabilizer toggle helps to stabilise the stroke by drawing it a certain number of pixels away from the cursor, and gives neither a factor nor an algorithm. The Context Bar page (https://www.pixel-editor.org/docs/context-bar/) does not mention it. The release notes (https://www.pixel-editor.org/release-notes/) list the mouse and pen stabiliser as new in 1.3-beta4 and, in a later release, note that it is disabled for the straight-line preview that Shift starts. The rest is read from the source repository https://github.com/pixel-editor/pixel-editor: `data/widgets/dynamics.xml` (a checkbox and a slider of 0 to 64, value 16), `data/pref.xml` (the options `stabilizer` and `stabilizer_factor` of each tool's dynamics), `src/app/tools/tool_loop_manager.cpp` (the filter) and `src/app/ui/editor/standby_state.cpp` (the exemption). It is written here in other words.

## 1. What pixel editor does

Each tool has the options `stabilizer` (a boolean) and `stabilizer_factor` (an integer) in its dynamics settings. While the option is on and the factor is above 0, every movement of the pointer during a stroke does not go to the tool as it is: a point called the centre starts at the press position and, at each movement, moves toward the pointer by one `factor`-th of the vector from the centre to the pointer. The tool receives the centre. So the drawn path trails the pointer and is a smoothed version of it; a factor of 1 follows the pointer exactly and a larger factor trails it more. The filter runs once per movement event, whatever time separates the events, so the amount of smoothing depends on the event rate of the machine; a press that begins the straight-line preview of Shift switches the filter off for that stroke.

## 2. The rule in Eidovra

The filter is a deterministic function of the sample list, in fixed point, and runs where the samples are produced.

### 2.1 Settings

| Key | Type | Range | Default | Meaning |
|---|---|---|---|---|
| `editor.stabilizer` | bool | | off | The Stabilizer checkbox of the Dynamics popup |
| `editor.stabilizer_factor` | integer | `0..=64` | 16 | The slider of the popup; 0 is "no smoothing" even when the checkbox is on, 1 follows the pointer exactly |

They are user preferences of the group `editor` (`classic/part-d-preferences.md` §1.6), one pair for all tools (pixel editor keeps one pair per tool; the one global pair was decided by the owner 2026-12-12 as recommended, ADR-1260), read at the press of each gesture and then fixed for that gesture, written with `cmd:prefs.set` (`cmd:prefs.set` is the preference command of `classic/part-d-session.md`; it is not undoable and is not part of any document). The Dynamics popup shows the checkbox and the slider; the slider is disabled while the checkbox is off.

### 2.2 The filter

Let `W` be the factor, `p_0, p_1, …, p_n` the raster positions (`f64`, the viewport transform of `navigation-picking.md` §4) of the samples of one gesture that rules 1, 2, 3 and 7 of §4 of that file keep, `p_0` the `Down` sample, `p_n` the `Up` sample when the host reports one. The filter works on each axis separately, in units of 1/65,536 of a raster pixel (`Q16`):

1. `q(x) = round_half_even(x · 65,536)`, an integer in `i64` (the product is exact in binary, so the rounding is the only one).
2. `c_0 = q(p_0)`. The `Down` sample is emitted unchanged, at its raw position `p_0`.
3. For `k ≥ 1` and a `Move` sample: `c_k = c_(k−1) + d(q(p_k) − c_(k−1), W)`, with `d(N, W) = sign(N) · rhe(|N|, W)` (round half to even of the magnitude, `contracts.md` §10.7). The emitted position of the sample is `c_k / 65,536`, which is exact in `f64`.
4. The `Up` sample takes the position of the last emitted sample (`c` of the last `Move`, or `c_0` when there was none); it moves no centre, and a stroke therefore ends where the smoothed path is, not at the pointer.
5. A sample keeps its `pressure`, `tilt`, `eraser`, `phase` and `t_us`: only `x` and `y` change. The count and the order of the samples do not change.
6. With `W = 0` or the setting off, `c_k = q(p_k)` is not applied and every position is the raw position; no Q16 rounding is applied either (the identity of AC-PXL-030.3).

```noema stabilizer.step
def stabilizer.div :: int -> int -> int.
stabilizer.div(N, W) := ( N < 0 -> 0 - math.round_half_even_div(0 - N, W) ; math.round_half_even_div(N, W) ).

def stabilizer.step :: int -> int -> int -> int.
stabilizer.step(C, P, W) := C + stabilizer.div(P - C, W).
```

`stabilizer.step(C, P, W)` is the new centre on one axis (Q16 integers `C` and `P`, factor `W` at least 1). The filter differs from the pixel editor's in two deliberate ways: Eidovra works in Q16 raster units, not in integer sprite pixels, so a slow stroke is not quantised to whole pixels before the tool sees it, and the `Up` sample is the last smoothed position, not the raw release position.

### 2.3 Which gestures

The filter applies to the single-drag gestures of `navigation-picking.md` §4A.1 (Line, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Pencil, Eraser, Spray, Blur, Jumble and Contour; for the shapes the moving corner is the filtered position and the constraints of `navigation-picking.md` §5.3 are applied to it). It does not apply to the placement tools (Curve, Polygon), to Paint Bucket and Gradient, to the selection and slice tools, to Move, Hand, Zoom and Eyedropper, or to any gesture of the Text tool; they take their points as the press reports them.

### 2.4 Where it lives

The filter is part of the UI boundary: it runs after the validation of rules 1 to 3 and 7 and before the sample becomes a `StrokeSample` (`navigation-picking.md` §4 rule 4), and before the symmetry, brush-snap and dynamics steps, which the core applies to the samples it receives. The committed `cmd:draw.stroke` payload, and the live `qry:draw.preview` payloads, carry the smoothed positions; the core never sees the setting, `StrokeInput` has no field for it, and a stroke replayed from its payload, issued by the CLI, the SDK or an agent, or redone from history, gives the same pixels without the setting being on. The brush snap of REQ-PXL-1104 runs after the filter (as in pixel editor, where the grid snap is applied to the point the stabiliser produced).

## 3. Rules

1. The setting is read at the press and fixed for the gesture; changing it during a gesture changes the next gesture.
2. A gesture with at most one sample (a click) is the same with the Stabilizer on or off.
3. Velocity dynamics (`symmetry-dynamics.md` §3.5) are computed by the core from the positions it receives, so with the Stabilizer on they follow the smoothed path.
4. The filter is a pure function of the ordered list of kept samples, the factor and nothing else: not of the zoom, of the clock or of the event rate (the number of samples, which the host decides, does change the amount of smoothing, as in pixel editor).
5. A gesture that starts as a straight line from the last drawing point (`classic-gaps/action-modifiers.md` §5.1, `snap = false` or `true`) is not filtered, whatever the settings: its samples are raw (pixel editor disables the stabilizer for the preview of a Shift line).
6. The stored preference is not part of any document and not of any saved sprite.

## 4. Requirements

### REQ-PXL-1101 — Stabilizer setting and filter

- **Statement:** With `editor.stabilizer` on and `editor.stabilizer_factor` `W ≥ 1`, the boundary replaces the positions of the `Move` and `Up` samples of a covered gesture by the Q16 filter of §2.2 and changes nothing else of any sample; with the setting off or `W = 0` no sample changes.
- **Priority:** must

#### AC-PXL-1101.1 — Filter equals the reference

- **Criterion:** For 10,000 random sample streams of 2 to 5,000 valid samples (including the `Up` sample and streams without a `Move` sample) and every factor in `0..=64`, the committed positions equal an independent integer reference of §2.2; the committed pressure, tilt, eraser flag, phase and `t_us` equal the valid samples one for one; the count and the order are unchanged. For `W = 1` the position of every `Move` sample equals the Q16 rounding of its raw position. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_stabilizer_stream_case,
        holds(array.map(stabilizer.positions(S), P => (x(P), y(P))) == array.map(stabilizer.reference_positions(S), R => (x(R), y(R))))
        & holds(array.map(stabilizer.positions(S), P => (pressure(P), phase(P), t_us(P))) == array.map(boundary.valid_samples(S), V => (pressure(V), phase(V), boundary.stroke_time(S, V))))).
evidence := sampled(gen.StabilizerStream, 10000).
```

#### AC-PXL-1101.2 — Off, factor 0 and clicks are the identity

- **Criterion:** For 2,000 random streams, with the setting off, with `W = 0` and with a single-sample gesture, the committed points equal the valid samples exactly (AC-PXL-030.3). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_stabilizer_stream_case,
        holds(stabilizer.is_identity_case(S) => stabilizer.positions(S) == boundary.valid_samples(S))).
evidence := sampled(gen.StabilizerStream, 2000).
```

#### AC-PXL-1101.3 — Settings and control

- **Criterion:** The Dynamics popup shows the checkbox and the slider `0..=64` with the defaults off and 16; each change issues one `cmd:prefs.set` and no other command; the slider is disabled while the checkbox is off; the values survive a restart. Zero differences in 100 generated edit sequences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "edit sequences of the Stabilizer checkbox and slider"), "Dynamics popup of the tool options"].
do := [click("Stabilizer checkbox of the Dynamics popup"), drag("Stabilizer slider of the Dynamics popup"), restart("application")].
expect := [commands_per_edit == 1, command_of_each_edit == "cmd:prefs.set", slider_enabled == checkbox_on, values_after_restart == values_before, defaults == (false, 16)].
```

### REQ-PXL-1102 — Where the Stabilizer applies

- **Statement:** The Stabilizer runs only in the UI boundary and only for the gestures of §2.3; no gesture that starts as a straight line is filtered; `StrokeInput`, `cmd:draw.stroke`, `qry:draw.preview` and replay have no stabiliser state.
- **Priority:** must

#### AC-PXL-1102.1 — Covered gestures only

- **Criterion:** For 1,000 generated gestures of every tool with the setting on and `W = 16`, the samples of the tools of §2.3 are filtered, and the points of every other tool and of every gesture that starts as a straight line equal the raw points exactly. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, pxl_stabilizer_gesture_case,
        holds(stabilizer.covers(tool(G), starts_as_straight_line(G)) == stabilizer.expected_cover(tool(G), starts_as_straight_line(G)))
        & (holds(stabilizer.uncovered(tool(G), starts_as_straight_line(G)))
           => holds(stabilizer.positions(stream(G)) == boundary.valid_samples(stream(G))))).
evidence := sampled(gen.StabilizerGesture, 1000).
```

#### AC-PXL-1102.2 — The core is unchanged

- **Criterion:** A payload built from stabilised samples, run through `cmd:draw.stroke` with the preference off, gives the same pixels and the same document hash as the same payload run with the preference on, and the settings snapshot of the payload equals the snapshot of before the preference existed. Zero differences over 500 generated strokes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_stabilizer_payload_case,
        holds(document.object_hash(draw.applied_document(project(C), payload(C), pref_on(C))) == document.object_hash(draw.applied_document(project(C), payload(C), pref_off(C))))
        & holds(settings(payload(C)) == tool.settings_without_stabilizer(payload(C)))).
evidence := sampled(gen.StabilizerPayload, 500).
```

## 5. Tests

### TEST-PXL-1101 — Verification of the filter and the setting

- **Verifies:** AC-PXL-1101.1, AC-PXL-1101.2, AC-PXL-1101.3
- **Method:** property tests of the filter against an independent integer reference, and a UI interaction test of the popup controls.

### TEST-PXL-1102 — Verification of where the Stabilizer applies

- **Verifies:** AC-PXL-1102.1, AC-PXL-1102.2
- **Method:** property tests over generated gestures of every tool and over payloads replayed with the preference on and off.

## Generated cases of the criteria

### type:PxlStabilizerStreamCase

- **Owner:** PXL

```rust
/// A sample stream, a factor and the setting (AC-PXL-1101.1, AC-PXL-1101.2).
pub struct PxlStabilizerStreamCase {
    pub samples: Vec<PointerSample>,
    pub factor: u8,
    pub enabled: bool,
}
```

### type:PxlStabilizerGestureCase

- **Owner:** PXL

```rust
/// One gesture of one tool (AC-PXL-1102.1).
pub struct PxlStabilizerGestureCase {
    pub tool: ToolId,
    pub starts_as_straight_line: bool,
    pub stream: PxlStabilizerStreamCase,
}
```

### type:PxlStabilizerPayloadCase

- **Owner:** PXL

```rust
/// A stroke payload replayed with the preference on and off (AC-PXL-1102.2).
pub struct PxlStabilizerPayloadCase {
    pub project: Id<Project>,
    pub payload: StrokeInput,
    pub pref_on: bool,
    pub pref_off: bool,
}
```
