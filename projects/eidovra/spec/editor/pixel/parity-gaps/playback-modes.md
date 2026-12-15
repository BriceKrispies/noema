# Parity gaps: pixel editor playback modes (loop at the playhead, Play All Frames, Play Subtags and Repetitions, Play Once)

Owner: ASE (area ASE, parity gap files). Identifiers: REQ-ASE-1080 to REQ-ASE-1082 and TEST-ASE-1080 to TEST-ASE-1082. Decision: ADR-1254.
`timeline/playback.md` plays an explicit scope (`Whole` or `Tag(t)`), a pure function of time (ADR-0466). pixel editor plays by stepping a nested-tag state machine from the playhead, with three options. This file specifies that machine exactly and adds it as a scope; the explicit scopes stay as extra Eidovra modes.

Sources, read 2026-12-12 from https://github.com/pixel-editor/pixel-editor: `src/doc/playback.cpp` (the machine, ported in section 3), `src/app/ui/editor/play_state.cpp` (how the options choose the mode and the tag), `data/pref.xml` (defaults `play_once` false, `play_all` false, `play_subtags` true, `rewind_on_stop` false), `data/gui.xml` and `data/strings/en.ini` (the Frame > Playback menu: Play Once, Play All Frames (Ignore Tags), Play Subtags and Repetitions, Rewind on Stop, the speed multipliers 0.25 to 3.0, Play Preview Animation).

## 1. Options and mode choice

- Session options (per document, view state, not undoable): `play_once`, `play_all`, `play_subtags` with the defaults above, and the preference `timeline.rewind_on_stop` (existing).
- `PlaybackScope` gains the variant `Playhead { start: Id<Frame> }`: the pixel editor play, started from the active frame `start`. Menu rows `ui:menu.animation.play_once`, `ui:menu.animation.play_all` and `ui:menu.animation.play_subtags` (checked toggles of the three options) and the existing play row (`Space`) start `Playhead`. `cmd:frame.play` accepts the variant (an additive change to the payload enum, recorded in the ledger as reversible); its `once` field and the option `play_once` are the same switch.
- **Mode.** `play_once` gives `Once`; else `play_all` gives `WithoutTagsInLoop`; else `InLoop`.
- **Start tag.** Unless `play_all`, the start tag `T0` is the tag at `start` (the innermost tag containing it, with ties to the later tag; none if no tag). If `play_subtags` is on and `T0` has a repeat count other than 0, `T0` is dropped (the whole sprite plays and the tags apply as it reaches them). With `play_all`, `T0` is none.
- **Tag list.** With `play_subtags` the machine knows every tag of the sprite; without it none (so a plain loop of `T0` or of the sprite).
- On `Once`, playback first moves to the start of `T0` (its first frame, its last frame when the direction is Reverse or PingPongReverse) or to frame 0 without a tag.
- **Stop.** On stop, the frame returns to `start` when `play_once` is on or `rewind_on_stop` is on; otherwise it stays where the playhead was. A machine that stops itself (Once) is the same stop.
- Speed multipliers 0.25, 0.5, 1.0, 1.5, 2.0 and 3.0 are rows of the Playback menu that set the existing `cmd:anim.set_speed` multiplier of the document's playback; Play Preview Animation (`Shift+Enter`) plays in the preview window with the same machine and the options `play_once`, `play_all`, `play_subtags` of the preview (their defaults are the same).

## 2. Types

```rust
pub enum PlayMode { InLoop, WithoutTagsInLoop, Once, Stopped }

pub struct PlayTag {
    pub tag: Id<Tag>,
    pub forward: i8,                      // +1 or -1
    pub repeat: u32,                      // remaining passes; i32::MAX for the tag looped by InLoop
    pub rewind: bool,
    pub delayed: Option<usize>,           // index into `playing` of the PlayTag that replaces this one when it ends
    pub remove_these: Vec<Id<Tag>>,       // tags to forget when this PlayTag ends
}

pub struct Machine {
    pub frame: u32,
    pub mode: PlayMode,
    pub forward: i8,                      // the sprite-level direction, +1
    pub initial_frame: u32,
    pub tags: Vec<Id<Tag>>,               // the tags the machine knows (all with subtags, none without)
    pub playing: Vec<PlayTag>,            // the stack; the last is the current tag
    pub played: BTreeSet<Id<Tag>>,        // tags entered and not yet left
}
```

`PlayTag::new(tag, parent_forward)`: `forward = parent_forward × (+1 for Forward and PingPong, -1 for Reverse and PingPongReverse)`; `repeat` is the tag's repeat count when above 0, else 2 for PingPong and PingPongReverse and 1 for the others (a repeat of 0 plays the tag once inside a larger sequence, as pixel editor does).

## 3. The machine

`construct(sprite, tags, frame, mode, tag)`: `frame` and `initial_frame` are `frame`, `forward = +1`. `Once` with a tag: `frame` is the tag's last frame for Reverse and PingPongReverse, else its first; the tag is added (`add_tag(tag, false, 1)`). `Once` without a tag: `frame = 0`. `InLoop` with a tag: the tag is added and its repeat is set to `i32::MAX`. Then `enter_frame(frame, first_time = true)`.

`next(delta = +1 or -1)` repeats for each unit of `delta` while `mode` is not `Stopped`: `move = exit_frame(step)`; when `move`, `move_frame(step)`; then `enter_frame(step, false)`. It returns the frame. `current_tag` is the last element of `playing`, or none. `parent_forward` is the last element's `forward`, or `forward`. `first_tag_frame(t)` is `t.to` when the current `forward` is negative, else `t.from`; `last_tag_frame(t)` is `t.to` when positive, else `t.from` (both use the last element's `forward`).

**enter_frame(delta, first_time)**, for modes `InLoop` and `PlayAll` (the internal mode used by exports; the other two modes do nothing): with `tag` the current tag, `fwd = parent_forward`, and for each known tag `t` in list order that contains `frame` and is not in `played`: if there is a current tag and (`tag.to < t.to` or `tag.from > t.from`) then `add_tag(t, rewind = true, 1)`; otherwise `add_tag(t, false, fwd)`, and when not `first_time` go to `first_tag_frame(t)` and, if the frame changed, run `enter_frame(delta, false)` again.

**exit_frame(delta)** returns whether to move:

1. Modes `InLoop` and `PlayAll`. When there is a current tag `tag` and it contains `frame`:
   - Forward or Reverse tag, `delta > 0` and `frame == last_tag_frame(tag)`: `decrement_repeat(delta)`; return false.
   - PingPong or PingPongReverse tag and `frame == last_tag_frame(tag)`: invert the current `forward`; return `decrement_repeat(delta)`.
   - Otherwise, mode `InLoop`: when `delta < 0` and `frame == first_tag_frame(tag)`, set `frame = last_tag_frame(tag)` and return false; else fall to step 2's tail (a `break`: return true). Mode `PlayAll`: return true.
   Then (no current tag, or it does not contain `frame`): when `delta > 0` and (`frame == last` with `forward > 0`, or `frame == 0` with `forward < 0`): in `InLoop` set `frame` to 0 (`forward > 0`) or the last frame, return false; otherwise stop and return false. When `delta < 0` and (`frame == 0` with `forward > 0`, or `frame == last` with `forward < 0`): in `InLoop` set `frame` to the last frame (`forward > 0`) or 0, return false; otherwise stop and return false. Else return true.
2. Mode `WithoutTagsInLoop`: return true.
3. Mode `Once`. With a current tag (`playing` has exactly one entry), `fwd` its `forward`: stop and return false when (Forward and `frame == tag.to`) or (Reverse and `frame == tag.from`) or (PingPong and `frame == tag.from` and `fwd < 0`) or (PingPongReverse and `frame == tag.to` and `fwd > 0`); else when (PingPong and `frame == tag.to` and `fwd > 0`) or (PingPongReverse and `frame == tag.from` and `fwd < 0`) invert `forward`. Without a tag, when (`delta > 0` and `frame == last`) or (`delta < 0` and `frame == 0`), stop and return false. Return true.

**move_frame(delta)**: `WithoutTagsInLoop`: `frame += delta`, below 0 becomes the last frame, above the last becomes 0. Other modes: `frame += delta × parent_forward`.

**add_tag(tag, rewind, fwd)**: build `PlayTag::new(tag, fwd)`. With `rewind`: set its `rewind`; let `cur` be the last element of `playing`, and follow `delayed` links from `cur` to the end of the chain, `d`; `d.delayed` is the new element; the new element's `remove_these` is `d.remove_these` followed by `d.tag`; `d.remove_these` is cleared; the new element is inserted into `playing` just before the last element whose tag equals `d.tag` (searching back from the end). Without `rewind`: push it. In both cases `played` gains `tag`.

**decrement_repeat(delta)** returns whether to move; it loops until it returns:

1. If the current element's `repeat > 1`: decrement it, go to `first_tag_frame(tag)`, return `tag.frames > 1`.
2. Else: if the current element has no `delayed`, remove its `remove_these` tags and its own tag from `played`. Pop it. `fwd` is the new last element's `forward` (or `forward` when none) and `rw` its `rewind` (false when none). `new_frame` is `first_tag_frame(new current tag)` when `rw` and a tag remains, else `tag.from - 1` when `delta × fwd < 0`, else `tag.to + 1`.
3. If `new_frame` is outside the sprite: mode `PlayAll` stops and returns false. If below 0: with an empty stack `new_frame` is the last frame; else with the parent's `repeat > 1` (when its tag is PingPongReverse invert its `forward`) decrement the parent's `repeat` and `new_frame = tag.to + 1`; else continue the loop. If above the last frame: when the stack is empty, `tag` is PingPongReverse and spans the whole sprite, set `frame` to the last frame, run `enter_frame(delta, false)`, and when `playing` has more than one element invert the last's `forward` and go to its `first_tag_frame`; return false. Else when the stack is non-empty and `tag.to` equals the parent tag's `to`: with parent `repeat <= 1` continue the loop; a PingPong or PingPongReverse parent inverts its `forward` and `new_frame = tag.from - 1`; a Forward parent decrements its `repeat` and `new_frame = parent.tag.from`; other parents `new_frame = 0`. Else `new_frame = 0`.
4. Set `frame = new_frame`. When a current tag exists: if it contains `frame` return false, else loop again. When none: if the stack is empty, mode `InLoop` and `tag` is PingPong or PingPongReverse spanning the whole sprite, `add_tag(tag, false, parent_forward)`; return false in every case.

**stop()**: in modes `PlayAll` and `Once` the frame returns to `initial_frame`; the mode becomes `Stopped`.

```noema playback.machine
def playback.step :: machine -> int -> machine.
playback.step(M, Delta) := playback.exit_move_enter(M, Delta).

def playback.sequence :: sprite -> machine -> int -> array(int).
playback.sequence(Sprite, M0, N) :=
    array.map(array.range(0, N), I => machine.frame(playback.iterate(Sprite, M0, I))).
```

The frames shown over time are the sequence `playback.sequence`: frame `k` of the sequence is shown for that frame's duration (`structure/frames.md` §2), and the sequence repeats from its period when the machine returns to an earlier state (the machine state is finite for a given sprite; `Once` ends at `Stopped`). `qry:frame.playback_at` for `Playhead` walks these durations exactly as for the explicit scopes.

### REQ-ASE-1080 — The nested-tag playback machine

- **Statement:** The scope `Playhead` shows the frame sequence of the machine of section 3 for the mode and tag chosen by section 1, with the option defaults of pixel editor.
- **Priority:** must

#### AC-ASE-1080.1 — Sequences equal the reference machine

- **Criterion:** For 3,000 generated sprites (up to 12 frames, up to 4 tags with every direction, repeat counts 0 to 4, nested, adjacent and overlapping tags and tags spanning the whole sprite), every option combination and start frame, the first 200 frames of the sequence equal the reference machine (a direct port of `doc::Playback`, verified once against recorded pixel editor sequences of the same inputs), and `Once` ends in `Stopped` with the frame rule of section 1. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ase_playback_case,
        holds(playback.sequence(sprite(C), playback.initial_machine(sprite(C), options(C), start(C)), 200)
              == playback.reference_sequence(sprite(C), options(C), start(C), 200))).
evidence := sampled(gen.PlaybackCase, 3000).
```

#### AC-ASE-1080.2 — Recorded pixel editor sequences

- **Criterion:** For the 40 recorded sequences of the fixture set (each: a tag layout, the three options, the start frame and the first 60 frames shown by pixel editor 1.3.x), the machine produces the recorded frames. Zero differences.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [corpus("pixel-editor playback sequences", 40)].
golden := "recorded frame sequences".
tolerance := exact.
do := [run_machine_for_each_recorded_case()].
expect := [differing_frames == 0].
```

### REQ-ASE-1081 — The playback options, menu rows and stop rule

- **Statement:** The options `play_once`, `play_all` and `play_subtags` choose the mode and start tag by section 1, the three menu rows toggle them and show their state, and stop returns to the start frame when `play_once` or `rewind_on_stop` holds.
- **Priority:** must

#### AC-ASE-1081.1 — Mode choice and stop

- **Criterion:** For all 8 option combinations, tags with repeat 0 and non-zero at the start frame, and both `rewind_on_stop` values, the mode, the start tag and the frame after stop equal section 1; the three rows are checked exactly when their option is on. Zero differences.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(O, play_option_case,
        holds(playback.mode_of(O) == playback.reference_mode(O))
        & holds(playback.start_tag_of(O) == playback.reference_start_tag(O))
        & holds(playback.frame_after_stop(O) == playback.reference_frame_after_stop(O))).
evidence := exhaustive.
```

### REQ-ASE-1082 — Playback speed rows and Play Preview Animation

- **Statement:** The six speed multipliers of the Playback menu set the document's playback multiplier, and Play Preview Animation plays the preview window with the same machine and its own option values.
- **Priority:** must

#### AC-ASE-1082.1 — Speed rows and preview

- **Criterion:** In the application, choosing each multiplier shows its checked state and scales the frame durations by it; `Shift+Enter` starts the preview playback with the machine. Zero differences.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("sprite with two tags, frame durations 100 ms")].
do := [choose_speed(0.5), measure_frame_interval(), choose_speed(2.0), measure_frame_interval(), key("Shift+Enter")].
expect := [interval_at_half_speed_ms == 200, interval_at_double_speed_ms == 50, preview_playing == true].
```

### TEST-ASE-1080 — Verification of the machine

- **Verifies:** AC-ASE-1080.1, AC-ASE-1080.2
- **Method:** property test against a direct port of `doc::Playback`; the recorded corpus is produced once from pixel editor and stored as a fixture.

### TEST-ASE-1081 — Verification of options

- **Verifies:** AC-ASE-1081.1
- **Method:** exhaustive table test.

### TEST-ASE-1082 — Verification of speed and preview

- **Verifies:** AC-ASE-1082.1
- **Method:** scripted interaction test.
