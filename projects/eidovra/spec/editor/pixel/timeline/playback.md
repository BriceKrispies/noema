# Playback: scopes, play once, loop, tag repeats, timing

Owner: PXL (part C). Defines the sprite playback record (session), the commands `cmd:frame.play`, `cmd:frame.stop`,
`cmd:frame.seek`, and the pure query `qry:frame.playback_at`, which gives the frame shown at a time. The tag cycle is in
`structure/tags.md` §2; the played sequence of a tag with a repeat count is the sequence of `animation/drivers.md` §5.1, which
ANI owns (ADR-0488). Frame durations are in `structure/frames.md` §2. The state type `type:PlaybackState` is ANI's
(`animation/time.md` §4); this file does not define it.

Sources: the pixel editor Animation and Loop documentation, linked from the timeline page
(`https://www.pixel-editor.org/docs/timeline/`); those pages were not readable on 2026-12-07. The loop and play-once
behaviour below is a decision (ADR-0466, ADR-0488); the tag direction and repeat semantics are those of the pixel editor file
specification as quoted in `animation/references.md` §3 and applied by `animation/drivers.md` §5.1.

## 1. Principle

Playback never mutates the document. The frame shown at a time is a **pure function** of the playback record and an explicit
`now` (contracts §8). The runtime provides `now` through `Effect::Timer` and the clock tick (`timeline/index.md` §4). No
command is needed per frame change, and replaying a command log reproduces the same playback.

## 2. Playback record (session)

### type:SpritePlayback

- **Owner:** PXL

```rust
pub struct SpritePlayback {
    pub sprite: Option<Id<Sprite>>,    // the sprite played, None until the first `cmd:frame.play` of the document (section 2 default); one record per open document, held in the document's view state (`architecture/state-model.md`, DocumentView; `structure/_interfaces.md` Contract issue 4)
    pub scope: PlaybackScope,
    pub once: bool,                    // true: play one cycle of the scope and stop on its last entry
    pub state: PlaybackState,          // ANI type (animation/time.md §4): Playing, Paused or Stopped; see the mapping below
    pub origin: Timestamp,             // time at which offset 0 of the scope occurred (DATA `Timestamp`, ms)
    pub paused_offset_ms: u64,         // offset within the scope while not playing
}
```

Mapping of `PlaybackState` (ANI) to the sprite playback:

- `Playing`: the offset is `now - origin` and advances.
- `Paused`: set by `cmd:frame.stop` and `cmd:frame.seek`; the offset is `paused_offset_ms`.
- `Stopped`: a bounded playback has reached its finish point (§3.3); the offset is held at that finish point, as ANI's Once
  clip holds its playhead at its duration with `Stopped` and `finished` (`animation/time.md` §5.1).

### type:PlaybackScope

- **Owner:** PXL

```rust
pub enum PlaybackScope {
    Whole,                             // all frames in frame_order, Forward
    Tag(Id<Tag>),                      // the played sequence of the tag (§3.1)
}
```

`SpritePlayback` is session state (`contracts.md` §3); it is not persisted and not undoable. Its default is
`{ sprite: None, scope: Whole, once: false, state: Paused, origin: 0, paused_offset_ms: 0 }`: a new document has no sprite, because
the field is set by the first `cmd:frame.play` of the document, which writes `Some` of the sprite it names (ADR-1172 item 4). Once set, the
sprite is the sprite every playback command of that document reads.

**Last entry of a scope.** The last entry of the scope is the last entry of the sequence played by §3.1 with the stored `once`:
for `Whole` the frame at the last index of `frame_order`; for `Tag(t)` with `once`, the last entry of the cycle of `tags.md` §2, as an index into the n frames of the tag:

| Direction | n = 1 | n = 2 | n >= 3 |
|---|---|---|---|
| `Forward` | 0 | 1 | n-1 |
| `Reverse` | 0 | 0 | 0 |
| `PingPong` (cycle `0..n-1, n-2..1`) | 0 | 1 | 1 |
| `PingPongReverse` (cycle `n-1..0, 1..n-2`) | 0 | 0 | n-2 |

Every use of "last frame of the scope" in part C means this entry, which is not the last frame of the tag for `PingPong` and `PingPongReverse` when n >= 3 (AC-PXL-532.3).

## 3. Playback timeline

### 3.1 Played sequence

Let `E` be the cycle of the scope (`Whole`: `frame_order`; `Tag(t)`: the cycle of `tags.md` §2, each entry with its frame's duration).
The played sequence `S` of a scope is chosen as follows (ADR-0488):

- `once` true: `S = E`, played once (bounded, one cycle). `once` overrides the repeat count.
- `once` false and the repeat count `r` is 0 (`Whole`, and `Tag(t)` with `repeat = 0`): `S = E`, played without bound.
- `once` false and `r >= 1` (`Tag(t)` only): `S = S_r`, the sequence of `animation/drivers.md` §5.1 for the tag's direction and repeat,
  played once (bounded). ANI owns this table; PXL does not restate it (contracts §17 rule 2).

`S_r` is written by ANI as `E_pingpong` (or `E_forward`, `E_reverse`, `E_pingpongrev`) repeated `q` times followed by an optional tail `T`:
for `Forward` and `Reverse`, `q = r` and `T` is empty; for `PingPong` and `PingPongReverse`, `q = floor(r / 2)` and `T` is the tag's frames
in one direction when `r` is odd. Playback uses this block form and never expands `S_r`: an offset is located in the repeats by one division by the
cycle length `L_E`, and in the tail by its prefix sums.

The cycle length `L` of `E` and the total length `D_S` of `S` are sums of the durations in milliseconds (`u64`).

### 3.2 Position at an offset

Let `o` be the offset in milliseconds since the scope's origin. The local time follows `animation/time.md` §2 in milliseconds:

- Unbounded (`S = E`, loop): `local = o mod L`, and the cycle count is `c = o div L`.
- Bounded (`S = E` once, or `S = S_r`): `local = min(o, D_S)`.

The entry containing `local` is found by binary search over the prefix sums of the durations of the block that contains it (the repeat block of `E`,
or the tail `T`); a local time equal to an entry's start selects that entry, and `local = D_S` selects the last entry of `S`. The frame shown is that
entry's frame. For a bounded `S` with `q` repeats, the block is `E` when `local < q × L` and the tail `T` otherwise; for `Forward` and `Reverse` the
block is always `E`.

### 3.3 Repeat, once and the end of playback

- If `S` is unbounded: the frame at `o` is the position of §3.2 for every `o`, and `finished` is false.
- If `S` is bounded and `o < D_S`: the frame is the position of §3.2 and `finished` is false.
- If `S` is bounded and `o >= D_S`: playback has **finished**. The frame shown is the last entry of `S`, `finished` is true, and `state` is `Stopped`
  (the stored state is not changed by a query; `finished` is derived from the offset).

### qry:frame.playback_at — Frame shown at a time

- **Satisfies:** REQ-PXL-530, REQ-PXL-531
- **Gating:** REQ-PXL-530, REQ-PXL-531
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, playback: SpritePlayback, now: Timestamp }`.
- **Result:** `PlaybackFrame { frame: Id<Frame>, index: u32, cycle: u64, finished: bool, next_change_at: Option<Timestamp> }` where `cycle` is `c` for an unbounded `S` and 0 otherwise, and `next_change_at` is the time of the next frame change (`None` when finished or not playing, because nothing changes).
- **Errors:** err:sprite.not_found, err:tag.not_found (for `Tag(t)` scopes), err:frame.empty_scope

`err:frame.empty_scope` is returned when the scope has no frame (cannot occur for a valid tag; kept for the empty sprite state, which is refused by `structure/sprite.md`).

The query is paused-aware: when `state` is not `Playing`, the frame is the one at `paused_offset_ms` and `next_change_at` is `None`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-PXL-530` |
| 2 | `scope_is_tag(Playback) and \+ map.has(tags(sprite_of(State, Sprite)), scope_tag(Playback))` | `err:tag.not_found` | `REQ-PXL-531` |
| 3 | `scope_length(State, Sprite, Playback) == 0` | `err:frame.empty_scope` | `REQ-PXL-531` |
| 4 | `true` | `ok(playback.frame_at(State, Sprite, Playback, Now))` | `REQ-PXL-530`, `REQ-PXL-531` |

The parameters are `Sprite`, `Playback` (a `SpritePlayback`) and `Now`. The result is `PlaybackFrame` of section 3.2. The query is paused-aware: when `state` is not `Playing` the frame is at `paused_offset_ms` (section 3.3).

```noema playback.position
def playback.local_unbounded :: u64 -> u64 -> u64.
playback.local_unbounded(O, L) := O rem L.

def playback.cycle :: u64 -> u64 -> u64.
playback.cycle(O, L) := O / L.

def playback.local_bounded :: u64 -> u64 -> u64.
playback.local_bounded(O, Ds) := (O >= Ds -> Ds ; O).

def playback.finished :: u64 -> u64 -> bool.
playback.finished(O, Ds) := O >= Ds.

def playback.in_repeats :: u64 -> u64 -> u64 -> bool.
playback.in_repeats(Local, Q, L) := Local < Q * L.

def playback.last_index :: playback_direction -> u64 -> u64.
playback.last_index(forward, N) := (N =< 1 -> 0 ; N == 2 -> 1 ; N - 1).
playback.last_index(reverse, _) := 0.
playback.last_index(ping_pong, N) := (N =< 1 -> 0 ; 1).
playback.last_index(ping_pong_reverse, N) := (N =< 1 -> 0 ; N == 2 -> 0 ; N - 2).
```

The formulas are those of section 3.2 and 3.3 on the offset `O` in milliseconds, the cycle length `L` and the finish point `Ds` (`D_S`) of section 3.1, all `u64` and non-negative; `/` and `rem` are truncating on these operands. `Q` is the number of whole repeats of the block `E` in a bounded `S`. `playback.last_index` is the table of section 2, with `N` the number of frames of the tag and the direction as an atom.


## 4. Commands

### cmd:frame.play — Start playback

- **Satisfies:** REQ-PXL-532
- **Gating:** REQ-PXL-497, REQ-PXL-530, REQ-PXL-531, REQ-PXL-532
- **Effects:** none
- **Limits:** none
- **Payload:** `FramePlay { document: Id<Document>, sprite: Id<Sprite>, scope: PlaybackScope, once: bool, now: Timestamp }`.
- **Result:** `FrameReceipt` with `playback` set to a `PlaybackReceipt` (type §5); ARCH's `CommandReceipt::Frame` carries it (rulings-r1 R2.12).
- **Errors:** err:document.not_found, err:sprite.not_found, err:tag.not_found, err:frame.empty_scope
- **Undo:** None: session state, not undoable (`contracts.md` §3).
- **Surfaces:** UI: `ui:panel.timeline` play button, `ui:menu.sprite.play` (Space in the timeline, decision: Space is the pixel editor play key in the documentation's timeline shortcuts, unverified on the page); MCP `frame_play`; CLI `eidovra play` (headless, outputs frames by `qry:frame.playback_at`).

**Semantics.** The document's `SpritePlayback` is replaced as follows:

- Same scope as the stored record and `state` already `Playing`: no change (the call is a no-op).
- Same scope, `Paused`: the origin becomes `now - paused_offset_ms`, so playback continues from the paused frame.
- Same scope, `Stopped` (finished, §3.3): playback starts again from offset 0 (the origin becomes `now`).
- Different scope (decision, ADR-0466): `paused_offset_ms` becomes 0 and the origin becomes `now`, so playback starts at the scope's first entry. The
  scope changes whether or not the state was playing. The state becomes `Playing`.

Every row that writes the record (rows 6 to 8) also writes `sprite` as `Some(Sprite)` of the payload. A record with `sprite` None is not playing (section 2), so row 5 never sees it.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-532` |
| 3 | `scope_is_tag(Scope) and \+ tag.exists(State, Document, Sprite, scope_tag(Scope))` | `err:tag.not_found` | `REQ-PXL-532` |
| 4 | `scope_length(State, Document, Sprite, Scope) == 0` | `err:frame.empty_scope` | `REQ-PXL-532` |
| 5 | `playback_same_scope(State, Document, Scope) and playback_is_playing(State, Document)` | `ok(State, playback.receipt(State, Document, Sprite, Scope, Once, Now), [])` | `REQ-PXL-532` |
| 6 | `playback_same_scope(State, Document, Scope) and playback_is_paused(State, Document)` | `ok(playback.resumed_state(State, Document, Scope, Now), playback.receipt(State, Document, Sprite, Scope, Once, Now), [])` | `REQ-PXL-532`, `AC-PXL-532.2` |
| 7 | `playback_same_scope(State, Document, Scope) and playback_is_stopped(State, Document)` | `ok(playback.restarted_state(State, Document, Scope, Now), playback.receipt(State, Document, Sprite, Scope, Once, Now), [])` | `REQ-PXL-532` |
| 8 | `true` | `ok(playback.scope_changed_state(State, Document, Scope, Now), playback.receipt(State, Document, Sprite, Scope, Once, Now), [])` | `REQ-PXL-532`, `AC-PXL-532.2` |

The payload fields are `Document`, `Sprite`, `Scope`, `Once` and `Now`; the document checks come first (AC-PXL-497.2). Playback is session state, so no row has an effect and no history entry is made (Undo: none). Rows 5 to 8 are the cases of the Semantics paragraph, tested in order: the same scope while playing changes nothing; the same scope while paused resumes from the paused offset (origin `now - paused_offset_ms`); the same scope after the finish point starts again from offset 0; any other scope starts at its first entry with `paused_offset_ms` 0.


### cmd:frame.stop — Pause playback

- **Satisfies:** REQ-PXL-532
- **Gating:** REQ-PXL-497, REQ-PXL-532
- **Effects:** none
- **Limits:** none
- **Payload:** `FrameStop { document: Id<Document>, now: Timestamp }`. The sprite and scope are those of the document's stored `SpritePlayback`.
- **Result:** `FrameReceipt` with `playback` set (as `cmd:frame.play`).
- **Errors:** err:document.not_found, err:sprite.not_found
- **Undo:** None.
- **Surfaces:** UI: play button, Esc in the timeline, `ui:menu.sprite.stop`; MCP `frame_stop`; CLI `eidovra stop`.

**Semantics.** The paused offset becomes `now - origin`, clamped to the finish point `D_S` of §3.1 when `S` is bounded. `state` becomes `Paused`.
Stopping a `Paused` or `Stopped` playback changes nothing. `now` is an explicit argument, so the result does not depend on the clock.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ playback_sprite_known(State, Document)` | `err:sprite.not_found` | `REQ-PXL-532` |
| 3 | `playback_is_paused(State, Document) or playback_is_stopped(State, Document)` | `ok(State, playback.receipt(State, Document, playback_sprite_id(State, Document), playback_scope(State, Document), playback_once(State, Document), Now), [])` | `REQ-PXL-532` |
| 4 | `true` | `ok(playback.paused_state(State, Document, Now), playback.receipt(State, Document, playback_sprite_id(State, Document), playback_scope(State, Document), playback_once(State, Document), Now), [])` | `REQ-PXL-532` |

The payload fields are `Document` and `Now`; the sprite and scope are those of the stored record. `playback_sprite_known(State, Document)` holds when the stored `sprite` is `Some(Sp)` and `Sp` is a key of the document's sprites; `playback_sprite_id(State, Document)` is that `Sp`, and the rows that read it come after row 2, so it is only read when the sprite is known. A record with no sprite (never played) is refused by row 2 with `err:sprite.not_found`. Stopping a paused or finished playback changes nothing (row 3). Otherwise the paused offset becomes `now - origin`, clamped to the finish point `D_S` of section 3.1 when the scope is bounded (row 4). The result depends on `now` only, so it does not depend on the clock.


### cmd:frame.seek — Show a frame

- **Satisfies:** REQ-PXL-533
- **Gating:** REQ-PXL-497, REQ-PXL-530, REQ-PXL-533
- **Effects:** none
- **Limits:** none
- **Payload:** `FrameSeek { document: Id<Document>, frame: Id<Frame> }`. The sprite is the document's stored `SpritePlayback.sprite`, which must be `Some` (row 2).
- **Result:** `FrameReceipt` with `playback` set (as `cmd:frame.play`).
- **Errors:** err:document.not_found, err:sprite.not_found, err:frame.not_found, err:frame.not_in_scope
- **Undo:** None.
- **Surfaces:** UI: click a frame number in `ui:panel.timeline`, arrow keys; MCP `frame_seek`; CLI `eidovra seek`.

**Semantics.** Sets `state` to `Paused` and `paused_offset_ms` to the offset of the first occurrence of the frame in the sequence `S` of §3.1 with the
stored `once` and scope. A frame that does not occur in `S` is `err:frame.not_in_scope`; under `Whole` every frame is in scope.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ playback_sprite_known(State, Document)` | `err:sprite.not_found` | `REQ-PXL-533` |
| 3 | `\+ frame.exists(State, Document, playback_sprite_id(State, Document), Frame)` | `err:frame.not_found` | `REQ-PXL-533` |
| 4 | `\+ frame_in_played_sequence(State, Document, Frame)` | `err:frame.not_in_scope` | `REQ-PXL-533`, `AC-PXL-533.1` |
| 5 | `true` | `ok(active.after_seek(playback.seeked_state(State, Document, Frame), Actor, Document, Frame), playback.receipt(State, Document, playback_sprite_id(State, Document), playback_scope(State, Document), playback_once(State, Document), playback_now(State, Document)), [])` | `REQ-PXL-533`, `AC-PXL-533.1`, ADR-1163 |

The payload fields are `Document` and `Frame`. The state becomes paused at the offset of the first occurrence of `Frame` in the played sequence (`frame_in_played_sequence` is true when that occurrence exists; under `Whole` every frame has one). Row 5 is the Semantics paragraph of this command. `Actor` is the actor of the command envelope. When it is `user` (`security/capabilities.md` section 3.1), the command also writes the current frame of the document: `active.after_seek` writes `active[Document].frame` to `Frame`, and `sprite`, `layer` are unchanged (ADR-1163, item 4; `state-model.md` section 2.3). No other frame command writes `active` (`frame.play` and `frame.stop` do not show a frame).

```noema frame.active
def active.after_seek :: app_state -> actor_id -> id(document) -> id(frame) -> app_state.
active.after_seek(State, A, D, F) := ( actor.is_user(A) -> active.written_frame(State, D, F) ; State ).
```


## 5. Types

### type:PlaybackReceipt

- **Owner:** PXL

```rust
pub struct PlaybackReceipt { pub playing: bool, pub first: Option<Id<Frame>> }   // playing: state is Playing; first: the frame shown at the command's now
```

`playback.receipt(...)` builds this value from the state after the command: `playing` is true when the playback is `Playing`, and `first` is the frame that `qry:frame.playback_at` gives at the command's `Now` (the frame on screen after the command, so a client needs no second query).

## 6. Requirements

### REQ-PXL-530 — Playback is a pure function of time

- **Statement:** The frame shown is a function of the playback record, the sprite and `now`, and nothing else.
- **Priority:** must

#### AC-PXL-530.1 — Determinism

- **Criterion:** For 1000 random states and times, two calls return equal results, and a call with the same inputs after a command log replay returns an equal result, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_playback_time_case,
        holds(qry:frame.playback_at(sprite(S), playback(S), now(S), state(S)) == qry:frame.playback_at(sprite(S), playback(S), now(S), state_other(S))
              and qry:frame.playback_at(sprite(S), playback(S), now(S), state(S)) == qry:frame.playback_at(sprite(S), playback(S), now(S), state_replayed(S)))).
evidence := sampled(gen.PlaybackTimeCase, 1000).
```

### REQ-PXL-531 — Frame at offset follows the played sequence

- **Statement:** The frame at offset `o` is the entry of `S` at the local time of §3.2 for unbounded and bounded playback, and the rules of §3.3 apply to the end. The
  played sequence of a tag equals the frame sequence of the clip made from the tag (ANI `clip.create_from_tag`).
- **Priority:** must

#### AC-PXL-531.1 — Reference timing

- **Criterion:** For 1000 random sequences of durations and offsets, the frame and cycle equal those of a reference that walks the durations one by one, zero tolerance; offsets at `D_S - 1` and `D_S` behave as §3.3 states.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, pxl_playback_offset_case,
        holds(frame(playback.frame_at_offset(state(R), sprite(R), playback(R), offset(R))) == frame(playback.walk(state(R), sprite(R), playback(R), offset(R)))
              and cycle(playback.frame_at_offset(state(R), sprite(R), playback(R), offset(R))) == cycle(playback.walk(state(R), sprite(R), playback(R), offset(R))))
        & (holds(playback.is_bounded(state(R), sprite(R), playback(R)))
           => holds((\+ finished(playback.frame_at_offset(state(R), sprite(R), playback(R), playback.finish_ms(state(R), sprite(R), playback(R)) - 1)))
                    and finished(playback.frame_at_offset(state(R), sprite(R), playback(R), playback.finish_ms(state(R), sprite(R), playback(R))))
                    and frame(playback.frame_at_offset(state(R), sprite(R), playback(R), playback.finish_ms(state(R), sprite(R), playback(R))))
                        == array.get(playback.sequence(state(R), sprite(R), scope(playback(R)), once(playback(R))),
                                     array.len(playback.sequence(state(R), sprite(R), scope(playback(R)), once(playback(R)))) - 1)))).
evidence := sampled(gen.PlaybackOffsetCase, 1000).
```

#### AC-PXL-531.2 — Agreement with the ANI clip of the same tag

- **Criterion:** For 1000 random tags (all four directions, frame counts 1 to 8, repeat counts 0 to 4, durations 1 to 1000 ms, every `once` value), the frame of
  `qry:frame.playback_at` at 1000 random offsets equals the value of the key at the local time of the clip made by `clip.create_from_tag` from the same tag with the
  same loop mode (`animation/time.md` §2, `animation/drivers.md` §5.2), zero tolerance. Clips whose sequence exceeds `MAX_KEYS_PER_CHANNEL` are outside the check,
  because ANI refuses them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_tag_clip_case,
        holds(tag.expanded_key_count(state(T), document(T), sprite(T), tag(T)) =< limit.max_keys_per_channel)
        => holds(array.all(offsets(T),
                           O => frame(playback.frame_at_offset(state(T), sprite(T), playback(T), O))
                                == clip.sprite_frame_at(clip.from_tag_state(state(T), replica(T), document(T), sprite(T), tag(T), name(T)),
                                                        clip.created_id(state(T), replica(T)), loop_mode(T), O)))).
evidence := sampled(gen.TagClipCase, 1000).
```

### REQ-PXL-532 — Play, stop and once

- **Statement:** Play starts from the paused offset; stop pauses at the current offset; play once stops on the last entry of the scope.
- **Priority:** must

#### AC-PXL-532.1 — Play once finishes on the last entry

- **Criterion:** For 300 random scopes with `once = true`, the frame at every offset at or after `L` equals the last entry and `finished` is true; stop followed by play resumes at the stopped frame (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_once_scope_case,
        holds(array.all(offsets(S),
                        O => (O < playback.cycle_ms(state(S), sprite(S), scope(S)))
                             or (frame(playback.frame_at_offset(state(S), sprite(S), playback(S), O))
                                   == array.get(playback.sequence(state(S), sprite(S), scope(S), true), array.len(playback.sequence(state(S), sprite(S), scope(S), true)) - 1)
                                 and finished(playback.frame_at_offset(state(S), sprite(S), playback(S), O))))
              and array.all([playback.paused_state(state(S), document(S), stop_now(S))],
                            S1 => array.all([playback.resumed_state(S1, document(S), scope(S), play_now(S))],
                                            S2 => frame(playback.frame_at(S2, sprite(S), playback.record(S2, document(S)), play_now(S)))
                                                  == frame(playback.frame_at(S1, sprite(S), playback.record(S1, document(S)), stop_now(S))))))).
evidence := sampled(gen.OnceScope, 300).
```

#### AC-PXL-532.2 — Stop clamps to the finish point, scope change restarts

- **Criterion:** For 300 random bounded playbacks, a stop at a `now` after the finish point leaves `paused_offset_ms` equal to `D_S` (the finish offset, §3.3); for 300
  random `play` commands with a different scope, the stored `paused_offset_ms` is 0; with the same scope and a paused state at offset `p`, `play` leaves the origin at
  `now - p` (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_bounded_playback_case,
        holds(paused_offset_ms(playback.record(playback.paused_state(state(P), document(P), now(P)), document(P))) == playback.finish_ms(state(P), sprite(P), playback.record(state(P), document(P)))))
    & all(P, pxl_play_different_scope_case,
        holds(paused_offset_ms(playback.record(playback.scope_changed_state(state(P), document(P), scope(P), now(P)), document(P))) == 0))
    & all(P, pxl_play_same_scope_paused_case,
        holds(origin(playback.record(playback.resumed_state(state(P), document(P), scope(P), now(P)), document(P)))
              == now(P) - paused_offset_ms(playback.record(state(P), document(P))))).
evidence := [sampled(gen.BoundedPlayback, 300), sampled(gen.PlayDifferentScope, 300), sampled(gen.PlaySameScopePaused, 300)].
```

#### AC-PXL-532.3 — The last entry of each direction

- **Criterion:** For each of the four directions and n = 1, 2, 3, 4 and 7, the last entry of a `once` playback of a tag of n frames equals the table of §2 (zero tolerance), and the frame shown at an offset after the finish point is that entry.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, pxl_direction_and_length_case,
        holds(array.get(anim.tag_cycle(direction(D), n(D)), array.len(anim.tag_cycle(direction(D), n(D))) - 1) == playback.last_index(playback.direction_of(direction(D)), n(D))
              and frame(playback.frame_at_offset(state(D), sprite(D), playback(D), playback.finish_ms(state(D), sprite(D), playback(D))))
                  == array.get(tag.frames(state(D), document(D), sprite(D), tag(D)), playback.last_index(playback.direction_of(direction(D)), n(D)))
              and frame(playback.frame_at_offset(state(D), sprite(D), playback(D), playback.finish_ms(state(D), sprite(D), playback(D)) + 1))
                  == array.get(tag.frames(state(D), document(D), sprite(D), tag(D)), playback.last_index(playback.direction_of(direction(D)), n(D))))).
evidence := exhaustive.
```

### REQ-PXL-533 — Seek shows the frame

- **Statement:** Seek makes the given frame the shown frame, at its first occurrence in the played sequence, and pauses.
- **Priority:** must

#### AC-PXL-533.1 — Seek then query

- **Criterion:** For 500 random seeks, `qry:frame.playback_at` at the paused state returns the sought frame and `next_change_at` is `None`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_seek_case,
        holds(array.all([playback.seeked_state(state(S), document(S), frame(S))],
                        S1 => frame(playback.frame_at(S1, sprite(S), playback.record(S1, document(S)), now(S))) == frame(S)
                              and next_change_at(playback.frame_at(S1, sprite(S), playback.record(S1, document(S)), now(S))) == None()))).
evidence := sampled(gen.SeekCase, 500).
```

## 7. Tests

### TEST-PXL-530 — Determinism of playback
- **Verifies:** AC-PXL-530.1
- **Method:** 1000 random states, repeated and replayed.

### TEST-PXL-531 — Reference timing and agreement with ANI
- **Verifies:** AC-PXL-531.1, AC-PXL-531.2
- **Method:** Walk-the-durations reference for 1000 random sequences; boundary offsets; 1000 random tags compared with the ANI clip of the same tag. The clip side is
  ANI's; the shared comparison is one check run by both areas (DEF-PXL-R2 raised to ANI, see `_interfaces.md` Contract issue 9).

### TEST-PXL-532 — Play once and resume
- **Verifies:** AC-PXL-532.1, AC-PXL-532.2, AC-PXL-532.3
- **Method:** 300 random scopes with the finish checks and the stop-play round trip; 300 bounded playbacks stopped after the finish point; 300 scope changes with the offset check.

### TEST-PXL-533 — Seek
- **Verifies:** AC-PXL-533.1
- **Method:** 500 random seeks.

### TEST-PXL-534 — Preview equals the flatten of the visible layers
- **Verifies:** AC-PXL-534.1
- **Method:** 300 random sprites with reference layers, hidden layers and onion settings, comparing each preview frame with the flatten of the sprite with those layers removed.

## 8. Resource limits

- Binary search over the prefix sums is O(log n) for a block of n entries. A cycle of a tag of n frames has `2n - 2` entries when n >= 2; with n at most
  65535 (`structure/frames.md` §9) the cycle has at most 131,068 entries.
- Playback never expands `S_r` (§3.1), so its length is not bounded by `MAX_KEYS_PER_CHANNEL`; the clip of ANI refuses longer expansions, and AC-PXL-531.2
  excludes them.
- Offsets are `u64` milliseconds; the products `q × L` are computed in `u128` and compared with the offset (decision), so no product overflows.

## 9. Platform notes

Playback uses only the `now` value from the boundary. Browser and native timers differ in precision; the core is unaffected, and the viewport may
show a frame late by one timer period (UI concern, PLAT). Offsets and the preview are bounded by the sprite's limits (`structure/sprite.md` REQ-PXL-498).

## 10. Preview windows

A preview window shows the sprite as it will play. Its data is session state, one `PreviewState` per open document (ADR-0466). It is a view: it
never changes the document, it is not exported, and its layout, zoom and window position belong to UI (`ui:panel.preview`, defined in `frontend/application-shell/panel-registry.md` §1).

### type:PreviewState

- **Owner:** PXL

```rust
pub struct PreviewState {
    pub show_onion: bool,              // always false in the preview: onion skin is never drawn in a preview (§10.2)
}
```

`PreviewState` holds no playback record. The playback of a preview is the document's `SpritePlayback` (§2, held once as
`DocumentView.sprite_playback`, ADR-0140): the preview reads that value of its own document and never keeps a copy, so the
preview and the timeline cannot diverge.

### 10.1 Frame of a preview

The frame a preview shows is the frame of `qry:frame.playback_at` with `playback` = the document's `DocumentView.sprite_playback` (§2) and the `now` of the clock tick. The preview
is a flatten of the sprite at that frame with these layers only: layers that are visible (`flags.visible`), are not reference layers and are not
hidden by a group that is hidden. Cels of visible layers composite with the RAS rules of `structure/layers.md` §2 (`cmd:layer.set_properties` opacity and blend).
Onion skin is not part of a preview (`show_onion` is false in the type; a preview never reads `OnionSettings`).

### 10.2 Rules

- A preview of a frame equals the export flatten of that frame with the same visibility rules (the same function of `structure/layers.md` §5). Zero tolerance.
- The preview reads the sprite and its playback record only; it adds no history entry and changes no cel.

### REQ-PXL-534 — The preview shows the playing frame with the visible layers

- **Statement:** A preview window shows the frame of §10.1 at the clock time, composed of visible non-reference layers, and changes nothing.
- **Priority:** must

#### AC-PXL-534.1 — Preview equals the export flatten of the same frame

- **Criterion:** For 300 random sprites with reference and hidden layers and random playback states, the preview flatten of each frame equals the flatten of the sprite with
  reference and hidden layers removed, at the same frame (zero tolerance); the history length is unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl_reference_and_hidden_sprite_case,
        holds(array.all(frame_order(sprite_of(state(S), document(S), sprite(S))),
                        F => playback.preview_flatten(state(S), sprite(S), F)
                             == image.ras_flatten_frame(sprite_of(state(S), document(S), sprite(S)), F, true))
              and pxl.history_length(playback.previewed_state(state(S), document(S), sprite(S)), document(S)) == pxl.history_length(state(S), document(S)))).
evidence := sampled(gen.SpriteWithReferenceAndHidden, 300).
```

## 11. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlPlaybackTimeCase

- **Owner:** PXL

```rust
/// A playback record read at a time in three states that differ only in what the query does not read (AC-PXL-530.1).
pub struct PxlPlaybackTimeCase {
    pub sprite: Id<Sprite>,
    pub playback: SpritePlayback,
    pub now: Timestamp,
    pub state: AppState,
    pub state_other: AppState,
    pub state_replayed: AppState,
}
```

### type:PxlPlaybackOffsetCase

- **Owner:** PXL

```rust
/// A playback record read at an offset (AC-PXL-531.1).
pub struct PxlPlaybackOffsetCase {
    pub state: AppState,
    pub sprite: Id<Sprite>,
    pub playback: SpritePlayback,
    pub offset: u64,
}
```

### type:PxlTagClipCase

- **Owner:** PXL

```rust
/// A tag converted to a clip and read at offsets (AC-PXL-531.2).
pub struct PxlTagClipCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tag: Id<Tag>,
    pub name: ClipName,
    pub loop_mode: LoopMode,
    pub playback: SpritePlayback,
    pub offsets: Vec<u64>,
}
```

### type:PxlOnceScopeCase

- **Owner:** PXL

```rust
/// A once playback of a scope, paused and resumed (AC-PXL-532.1).
pub struct PxlOnceScopeCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub scope: PlaybackScope,
    pub playback: SpritePlayback,
    pub offsets: Vec<u64>,
    pub stop_now: Timestamp,
    pub play_now: Timestamp,
}
```

### type:PxlBoundedPlaybackCase

- **Owner:** PXL

```rust
/// A bounded playback that is paused (AC-PXL-532.2).
pub struct PxlBoundedPlaybackCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub now: Timestamp,
}
```

### type:PxlPlayDifferentScopeCase

- **Owner:** PXL

```rust
/// `cmd:frame.play` on a scope other than the paused one (AC-PXL-532.2).
pub struct PxlPlayDifferentScopeCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub scope: PlaybackScope,
    pub now: Timestamp,
}
```

### type:PxlPlaySameScopePausedCase

- **Owner:** PXL

```rust
/// `cmd:frame.play` on the scope that is paused (AC-PXL-532.2).
pub struct PxlPlaySameScopePausedCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub scope: PlaybackScope,
    pub now: Timestamp,
}
```

### type:PxlDirectionAndLengthCase

- **Owner:** PXL

```rust
/// A tag direction and a tag length (AC-PXL-532.3).
pub struct PxlDirectionAndLengthCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tag: Id<Tag>,
    pub playback: SpritePlayback,
    pub direction: TagDirection,
    pub n: u32,
}
```

### type:PxlSeekCase

- **Owner:** PXL

```rust
/// A `cmd:frame.seek` (AC-PXL-533.1).
pub struct PxlSeekCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub now: Timestamp,
}
```

### type:PxlReferenceAndHiddenSpriteCase

- **Owner:** PXL

```rust
/// A sprite with reference and hidden layers (AC-PXL-534.1).
pub struct PxlReferenceAndHiddenSpriteCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
}
```
