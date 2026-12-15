# Timeline markers, audio tracks, waveforms and audio synchronisation

Owner: ANI. Subsystem index: [index.md](index.md). Events are [model.md](model.md) §1 (`AnimEvent`) and [time.md](time.md) §5; playback is time.md §4 and §5. Effects and the host boundary are contracts §5 and §14.
The unified timeline is [unified-timeline.md](unified-timeline.md).

Events already exist: a named, optionally payload-carrying point in a clip that fires on forward playback (REQ-ANI-008). This file adds what authors need beside them: **markers**, which never fire and
exist to navigate, label and annotate a timeline, and **audio**: sound placed on a clip, shown as a waveform, scrubbed and played in sync with the playhead. The core stays pure (ADR-1303): it produces plans and
peak data as values; the host plays sound. Files are decoded by the core's own pinned, vendored decoders (WAV, OGG Vorbis, MP3; owner-decided 2026-12-12, ADR-1518), so that the stored decoded form is bit-identical on every platform.

## 1. Terms

- **Marker** (`term:timeline-marker`): A named point or region on a clip's timeline with a colour and a note. It never fires and changes no value.
- **Audio asset** (`term:audio-asset`): A sound file stored in the project library by content hash, with the hash of its canonical decoded PCM, its sample rate, channel count and length.
- **Audio placement** (`term:audio-placement`): One use of an audio asset on a clip: where it starts, which part of the file plays, its gain and fades, and whether it is muted.
- **Waveform** (`term:audio-waveform`): The minimum and maximum sample of an audio placement per display column, derived from the audio asset.
- **Audio plan** (`term:audio-plan`): The list of sound segments that the host must mix for a time interval; the core's whole contribution to audio playback.

## 2. Types

```rust
pub struct TimelineMarker {
    pub id: Id<TimelineMarker>,          // prefix mrk_
    pub time: TimeUs,                    // 0 ..= clip duration
    pub end: Option<TimeUs>,             // Some: a region, time < end <= clip duration; None: a point
    pub name: MarkerName,                // 1..=64 bytes UTF-8, no control characters
    pub colour: MarkerColour,            // one of 8 design-system marker tokens
    pub note: SmolStr,                   // 0..=256 bytes
    pub export: bool,                    // true: written to engine export as metadata (EXP request); false: authoring only
}
pub struct MarkerName(pub SmolStr);
pub enum AudioSyncMode { Wall, AudioClock }          // section 6: the clock that drives playback
pub struct AudioSession {                           // qry:anim.audio_session; the value of AppState.anim_audio (state-model.md)
    pub sync: AudioSyncMode,
    pub scrub: bool,
    pub scrub_window: TimeUs,
    pub master_gain_permille: u32,
    pub muted: bool,
}
pub enum MarkerColour { Neutral, Red, Orange, Yellow, Green, Cyan, Blue, Purple }

pub struct Clip {
    // ... fields of model.md §1 and unified-timeline.md §5 ...
    pub markers: OrdMap<Id<TimelineMarker>, TimelineMarker>,   // at most MAX_MARKERS_PER_CLIP
    pub audio: Vector<AudioPlacement>,                         // list order = lane order; at most MAX_AUDIO_PLACEMENTS_PER_CLIP
}

pub struct AudioAsset {
    pub id: Id<AudioAsset>,              // prefix aud_
    pub name: ClipName,
    pub content: ContentHash,            // the original file bytes in the object store, never modified (source data is kept)
    pub format: AudioFormat,
    pub pcm: ContentHash,                // BLAKE3-256 of the canonical PCM object of section 2.1 (ADR-1518); the stored derived form every read uses
    pub sample_rate: u32,                // 8,000 ..= 192,000 Hz
    pub channels: u8,                    // 1 or 2
    pub frames: u64,                     // sample frames, 1 ..= MAX_AUDIO_FRAMES
}
pub enum AudioFormat { WavPcm, WavFloat, OggVorbis, Mp3 }   // version 1, owner-decided 2026-12-12 (ADR-1518); variants are never reordered

pub struct AudioPlacement {
    pub id: Id<AudioPlacement>,          // prefix apl_
    pub asset: Id<AudioAsset>,           // a library asset of the project
    pub start: TimeUs,                   // clip time at which source frame `src_in` plays; may be negative down to −MAX_CLIP_DURATION_US
    pub src_in: u64,                     // first source frame played
    pub src_out: u64,                    // one past the last; src_in < src_out <= asset.frames
    pub gain_permille: u32,              // 0 ..= 1000
    pub fade_in: TimeUs,                 // 0 ..= placed length / 2
    pub fade_out: TimeUs,                // 0 ..= placed length / 2
    pub muted: bool,
    pub solo: bool,
}
```

The placed length in µs is `floor((src_out − src_in) × 1,000,000 / sample_rate)`. A placement plays only within `[0, clip.duration]` of clip time; the part outside is trimmed by the plan, not edited. Sample rate conversion is the host's.

Limits: `MAX_MARKERS_PER_CLIP` 4,096; `MAX_AUDIO_PLACEMENTS_PER_CLIP` 64; `MAX_AUDIO_ASSETS_PER_PROJECT` 256; `MAX_AUDIO_BYTES` 67,108,864 (64 MiB per asset); `MAX_AUDIO_FRAMES` 33,554,432; `MAX_WAVEFORM_COLUMNS` 4,096.

## 3. Markers

Markers are edited by the commands below, are selectable, and are navigation targets: `cmd:anim.step` gains `StepUnit::Marker` and `StepUnit::Event` (ADR-1303), so Next and Previous go to the next marker start or event time of the clip (time.md §6 rule for the
tie and boundary cases applies unchanged). A region marker can be used as a range selection (`ui` only; no command). Marker times are integers like every timeline time. A marker with `export` true is reported to EXP as a named point or range of the clip
(export requests file), and an event is the only construct that fires at run time.

### cmd:clip.add_marker — Add markers

- **Satisfies:** REQ-ANI-120
- **Payload:** `ClipCommand::AddMarker` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, markers: Vec<MarkerValue> }`, with `MarkerValue` the fields of `TimelineMarker` without `id`; 1 to 4,096 values.
- **Result:** `Vec<Id<TimelineMarker>>` in the order of `markers`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.marker_invalid` (`field`, `reason`), `err:clip.limit_exceeded`.
- **Undo:** One step removes every added marker.
- **Surfaces:** MCP `clip_add_marker`; CLI `eidovra clip marker add`; UI `ui:control.timeline.dopesheet_view` (M key, marker lane double-click), `ui:panel.anim_audio` ("Markers from onsets").

All values are validated before any is added; a failing value fails the whole command.

### cmd:clip.set_marker — Replace a marker

- **Satisfies:** REQ-ANI-120
- **Payload:** `ClipCommand::SetMarker` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, marker: Id<TimelineMarker>, value: MarkerValue }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.marker_not_found`, `err:clip.marker_invalid`.
- **Undo:** One step restores the previous value.
- **Surfaces:** MCP `clip_set_marker`; CLI `eidovra clip marker set`; UI `ui:control.timeline.dopesheet_view` (marker drag, marker properties).

### cmd:clip.remove_marker — Remove markers

- **Satisfies:** REQ-ANI-120
- **Payload:** `ClipCommand::RemoveMarker` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, markers: Vec<Id<TimelineMarker>> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.marker_not_found`.
- **Undo:** One step restores the markers.
- **Surfaces:** MCP `clip_remove_marker`; CLI `eidovra clip marker remove`; UI `ui:control.timeline.dopesheet_view` (Delete on selected markers).

## 4. Audio assets

### 2.1 Decoding and the canonical PCM (ADR-1518)

The **canonical PCM** of an asset is the one decoded form every consumer reads (waveform, onsets, plan, export, host playback); the source bytes are kept unchanged beside it. It is the object

```rust
pub struct AudioPcm {
    pub magic: [u8; 4],                  // b"EAP1"
    pub sample_rate: u32,                // little-endian; 8,000 ..= 192,000 Hz
    pub channels: u8,                    // 1 or 2
    pub frames: u64,                     // little-endian; 1 ..= MAX_AUDIO_FRAMES
    pub samples: Vec<i16>,               // frames * channels values, interleaved, little-endian
}
```

with no padding: its bytes are `EAP1`, `sample_rate` (4), `channels` (1), `frames` (8), then `2 * frames * channels` sample bytes. `AudioAsset.pcm` is the BLAKE3-256 of exactly those bytes (plain hash, ADR-0103), so two imports of one sound give one hash, and the hash is checked, never trusted: opening a project does not decode, but `qry:clip.waveform`'s pyramid job and `cmd:clip.audio_import` recompute and compare, and a mismatch is `err:clip.audio_invalid` (`reason = "pcm_hash"`). The object is stored in the project's object store beside the source blob and referenced from `AudioAsset.pcm`; it is project data while referenced (contracts §3), so compaction keeps it.

**Decoders.** Each format has one decoder, pure Rust, vendored (source copied into the repository at a pinned version with its licence file and the BLAKE3 of every vendored file recorded in the vendoring manifest of `security/supply-chain-and-wasm.md`), with no `unsafe` that depends on the target, no SIMD intrinsics, no threads and no platform `libm`:

| Format | Container and codec | Candidate crate (licence as published; re-verify at vendoring) |
|---|---|---|
| `WavPcm`, `WavFloat` | RIFF/WAVE, integer PCM 8, 16, 24, 32 bits or IEEE float 32 bits | the importer's own parser, or `hound` (Apache-2.0) |
| `OggVorbis` | Ogg container, Vorbis I | `lewton` (MIT OR Apache-2.0) with `ogg` (BSD-3-Clause); alternative `symphonia-codec-vorbis` (MPL-2.0) |
| `Mp3` | MPEG-1/2/2.5 Layer III | `puremp3` (MIT OR Apache-2.0) or `nanomp3` (MIT OR Apache-2.0); alternative `symphonia-bundle-mp3` (MPL-2.0) |

**Bit-exact decoding.** A decoder is conforming only if its output PCM bytes are equal on native x86-64, native aarch64 and wasm32 for every input of the conformance set. It must (1) use only IEEE 754 `f32` and `f64` operations that are correctly rounded (`+ - * /`, `sqrt`, comparisons, conversions) in an order fixed by the code, never `mul_add` and never fused by the compiler (contracts §10 rule 2); (2) take every transcendental function and every table built from one (the Vorbis window and floor tables, the MP3 synthesis and IMDCT tables) from `eidovra-math` at start-up or from integer constants embedded in the source, never from `std`; (3) use no data-dependent allocation size beyond the limits below; (4) round `f32` and `f64` output to `i16` with `round_half_even(clamp(x, -1.0, 1.0) * 32767.0)`. Where a candidate crate violates (1) or (2) the vendored copy is patched and the patch is part of the manifest; where it cannot be made exact the format is not accepted until a conforming decoder exists (the format stays in `AudioFormat`, imports are refused with `err:clip.audio_unsupported`, `reason = "decoder_not_conforming"`). The decoder epoch (`AUDIO_DECODER_EPOCH`, a `u32`, 1 in version 1) names the pinned set; a change of any vendored decoder byte raises it and is an ADR.

**Conversion to the canonical PCM.** `WavPcm` 8-bit unsigned: `(b - 128) * 256`; 16-bit: unchanged; 24 and 32-bit: shifted right with round-half-even to 16 bits, saturating at `i16::MAX`; `WavFloat`: rule 4. A decoder that outputs mono or stereo keeps the channel count; more than two channels is refused (`err:clip.audio_unsupported`, `reason = "channels"`); a stream whose channel count or rate changes mid-stream is refused (`err:clip.audio_invalid`, `reason = "stream_change"`). MP3 encoder delay and Vorbis pre-skip are not trimmed (the decoder's output is what is stored; a placement's `src_in` can skip them). Decoding is bounded by `MAX_AUDIO_BYTES` and `MAX_AUDIO_FRAMES` before the first sample is produced and by rules P3, P4 and P6 of `security/untrusted-input.md` §2.

An audio asset enters the project by import of a file. The file bytes are stored as received (the source is never altered), the canonical PCM of section 2.1 is derived from them, and the descriptor is read from the container header and checked against the decoded stream.

### cmd:clip.audio_import — Import an audio file into the project library

- **Satisfies:** REQ-ANI-121
- **Payload:** `ClipCommand::AudioImport` — `{ project: Id<Project>, source: ContentHash, name: ClipName }`, where `source` is the staged blob of the file the host picked (the same staging as `cmd:sprite.import`, PXL `formats/`: the host effect `eff:PickFile` and the store stage the bytes before the command runs).
- **Result:** `Id<AudioAsset>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:clip.invalid_name`, `err:clip.audio_unsupported` (format not in `AudioFormat`, more than two channels, or no conforming decoder; `reason`), `err:clip.audio_invalid` (truncated or inconsistent header or stream, or a PCM hash mismatch; `reason`), `err:clip.audio_too_large`, `err:clip.audio_source_missing`, `err:clip.limit_exceeded`.
- **Undo:** One step removes the asset from the library (the content blob stays until unreferenced collection, persistence/dependencies-cache-gc.md).
- **Surfaces:** MCP `clip_audio_import`; CLI `eidovra clip audio-import`; UI `ui:panel.anim_audio` ("Import audio"), `ui:panel.asset_browser` (drop of a WAV, OGG or MP3 file).

Format detection is by content, not by file name: `RIFF....WAVE` is WAV, `OggS` followed by a Vorbis identification header is OGG Vorbis, an `ID3` tag or an MPEG-1/2 Layer III frame sync (`0xFFEx` with a valid header) is MP3; anything else is `err:clip.audio_unsupported` (`reason = "format"`). WAV header checks, in order: a `fmt ` and a `data` chunk; format tag 1 (integer PCM, 8, 16, 24 or 32 bits) or 3 (IEEE float, 32 bits); 1 or 2 channels; sample rate in range; `data` length a whole number of frames; byte size and frame count within limits. OGG and MP3 are checked by their decoders (identification header, then frame by frame) with the same limits.

### cmd:clip.audio_remove — Remove an unused audio asset

- **Satisfies:** REQ-ANI-121
- **Payload:** `ClipCommand::AudioRemove` — `{ project: Id<Project>, asset: Id<AudioAsset> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, `err:clip.audio_not_found`, `err:clip.audio_in_use` (referrers listed by `qry:clip.referrers`).
- **Undo:** One step restores the asset.
- **Surfaces:** MCP `clip_audio_remove`; CLI `eidovra clip audio-remove`; UI `ui:panel.anim_audio` (Delete on an asset row).

### cmd:clip.audio_place — Place an audio asset on a clip

- **Satisfies:** REQ-ANI-121
- **Payload:** `ClipCommand::AudioPlace` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, placement: AudioPlacementValue, index: Option<u32> }`.
- **Result:** `Id<AudioPlacement>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.audio_not_found`, `err:clip.audio_placement_invalid` (`field`, `reason`), `err:clip.limit_exceeded`.
- **Undo:** One step removes the placement.
- **Surfaces:** MCP `clip_audio_place`; CLI `eidovra clip audio-place`; UI `ui:panel.anim_audio` (drag an asset to the timeline), `ui:control.timeline.dopesheet_view` (via the form, panel or submenu it opens) (audio lane).

### cmd:clip.audio_set — Replace a placement (move, trim, gain, fades, mute, solo)

- **Satisfies:** REQ-ANI-121
- **Payload:** `ClipCommand::AudioSet` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, placement: Id<AudioPlacement>, value: AudioPlacementValue }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.audio_placement_not_found`, `err:clip.audio_placement_invalid`.
- **Undo:** One step restores the previous value.
- **Surfaces:** MCP `clip_audio_set`; CLI `eidovra clip audio-set`; UI `ui:control.timeline.dopesheet_view` (drag, edge trim, fade handles), `ui:panel.anim_audio` (gain, mute, solo).

### cmd:clip.audio_unplace — Remove a placement

- **Satisfies:** REQ-ANI-121
- **Payload:** `ClipCommand::AudioUnplace` — `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, placement: Id<AudioPlacement> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.audio_placement_not_found`.
- **Undo:** One step restores the placement at its index.
- **Surfaces:** MCP `clip_audio_unplace`; CLI `eidovra clip audio-unplace`; UI `ui:control.timeline.dopesheet_view` (via the form, panel or submenu it opens) (Delete on a selected placement).

## 5. Waveform, onsets and plan

### qry:clip.waveform — Peak columns of a placement

- **Satisfies:** REQ-ANI-122
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, placement: Id<AudioPlacement>, from: TimeUs, to: TimeUs, columns: u32 }`, `columns` 1 ..= `MAX_WAVEFORM_COLUMNS`, `from < to`.
- **Result:** `Waveform { channels: u8, columns: Vec<PeakColumn>, level: u8 }` with `PeakColumn { min: Vec<i16>, max: Vec<i16> }` (one entry per channel) and `columns.len() == columns`. A column wholly outside the placed span has `min = max = 0` and the flag `silent` true.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.audio_placement_not_found`, `err:clip.audio_not_found`, `err:anim.query_limit_exceeded`, `err:clip.waveform_pending`.

**Peak pyramid.** The asset's canonical PCM (section 2.1: 16-bit samples, the same conversions for every format) is the input. Level 0 stores `(min, max)` per 64 frames and channel; level `k` merges pairs of level `k − 1`.
The pyramid is derived data in the derived store, keyed by the content hash and level, built by a background job (`eff:Job`), and is never in the document. A column covering source frames `[a, b)` (`a = src_in + floor(...)`, integer arithmetic only) reads the coarsest level whose block is at most `b − a`
frames; a column narrower than 64 frames reads the decoded samples directly. While the pyramid is absent the query returns `err:clip.waveform_pending` with the job id so the UI shows a placeholder (REQ-ANI-122).

### qry:clip.audio_onsets — Detect attack times in a placement

- **Satisfies:** REQ-ANI-123
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, placement: Id<AudioPlacement>, sensitivity_permille: u32, min_gap: TimeUs }`, sensitivity 1 ..= 1000.
- **Result:** `Vec<TimeUs>` in clip time, ascending, at most `MAX_MARKERS_PER_CLIP`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:clip.audio_placement_not_found`, `err:clip.waveform_pending`.

Algorithm (integer only): mix to mono by `(l + r) / 2` (floor); compute the energy `e_i` as the sum of absolute sample values per 5 ms hop (`hop = sample_rate / 200` frames, floor); the onset flux is `f_i = max(0, e_i − e_{i−1})`; a hop `i` is an onset when
`f_i × 1000 >= (1000 − sensitivity) × mean_flux_over_the_placement + 1` and it is at least `min_gap` after the previous onset. The result is `start + frame_of_hop_to_us(i)` for each. It is a function of the decoded samples and the parameters only, so it is reproducible.

### qry:anim.audio_plan — The sound the host must mix for an interval

- **Satisfies:** REQ-ANI-124
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, clip: Id<Clip>, from: TimeUs, to: TimeUs, rate_permille: u32, scrub: Option<ScrubSpec> }`, with `ScrubSpec { window: TimeUs, reverse: bool }` (`window` 10,000 ..= 500,000 µs) and `rate_permille` 1 ..= 8,000 (the playback speed of the plan).
- **Result:** `AudioPlan { segments: Vec<AudioSegment> }` with `AudioSegment { placement: Id<AudioPlacement>, asset: Id<AudioAsset>, content: ContentHash, dest_start: TimeUs, src_start: u64, frames: u64, gain_start_permille: u32, gain_end_permille: u32, reverse: bool, rate_permille: u32 }`, ordered by `dest_start` then placement order.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, `err:clip.not_found`, `err:anim.query_limit_exceeded` (more than 4,096 segments).

**Rules.** Placements muted are omitted; if any placement of the clip is `solo`, every placement that is not solo is omitted. A placement contributes the intersection of `[from, to)` with its placed span and with `[0, clip.duration]`; source frames are
`src_start = src_in + floor((max(from, start) − start) × sample_rate / 1,000,000)`. Gains: `gain_permille` scaled linearly by the fade-in over its first `fade_in` µs and the fade-out over its last `fade_out` µs, as the endpoint gains of the segment, so a segment never straddles a gain breakpoint (a segment is
split at each breakpoint). With `scrub`, `from` is the seek position, `to` is ignored, the plan covers `[from, from + window)` forward or, with `reverse`, `(from − window, from]` with every segment's `reverse` true, at rate 1000, for the host to play as a short snippet. The plan does not depend on wall-clock time and is identical for equal inputs.

## 6. Synchronisation

**The playhead is the master and the clock is the host's.** The core advances the playhead as a pure function of the `now` the host supplies with each tick (time.md §5.1). The host chooses the source of `now`:

| Mode | `now` is | Use |
|---|---|---|
| `Wall` | the host's monotonic clock in ms | no audio, or audio that is allowed to drift |
| `AudioClock` | `floor(frames_played_by_the_output_device × 1000 / device_sample_rate)` since playback started, plus the start `now` | frame-accurate sync: the animation follows the sound |

`AudioClock` leaves the core unchanged, because playback is already a function of the supplied times (REQ-ANI-014); the late-tick cap of time.md §5.3 applies to both. The mode is a session setting (`cmd:anim.set_audio`), so a project never stores it. In
`AudioClock` mode the host asks `qry:anim.audio_plan` for the next interval ahead of the playhead (look-ahead of 100 ms to 400 ms, a host choice) and stops sound when playback stops, pauses or seeks. A seek while `Paused` or `Stopped` with scrub on asks for a scrub plan.

### cmd:anim.set_audio — Set the audio session

- **Satisfies:** REQ-ANI-124
- **Payload:** `AnimCommand::SetAudio` — `{ document: Id<Document>, sync: Option<AudioSyncMode>, scrub: Option<bool>, scrub_window: Option<TimeUs>, master_gain_permille: Option<u32>, muted: Option<bool> }`, `AudioSyncMode { Wall, AudioClock }`, `master_gain_permille` 0 ..= 1000.
- **Result:** `()`.
- **Errors:** err:document.not_found, err:document.not_open, `err:anim.audio_session_invalid` (`field`).
- **Undo:** none: session state, never in history.
- **Surfaces:** MCP `anim_set_audio`; CLI `eidovra anim audio-session`; UI `ui:panel.anim_audio` (sync, scrub, master gain, mute), `ui:control.timeline.dopesheet_view` (via the form, panel or submenu it opens) (speaker toggle).

### type:AudioSyncMode

- **Owner:** ANI

The source of `now` for playback (the table of section 6).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum AudioSyncMode { Wall, AudioClock }
```

### type:AudioSession

- **Owner:** ANI

The audio session of one document: the sync mode, scrubbing, the master gain and mute (`cmd:anim.set_audio`, `qry:anim.audio_session`). Defaults `Wall`, true, 100,000 µs, 1000, false. The type was named by the state model and the query but never declared, so `AppState` could not be translated (WG-6857).

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AudioSession { pub sync: AudioSyncMode, pub scrub: bool, pub scrub_window: TimeUs, pub master_gain_permille: u32, pub muted: bool }
```

### qry:anim.audio_session — Read the audio session

- **Satisfies:** REQ-ANI-124
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `AudioSession { sync: AudioSyncMode, scrub: bool, scrub_window: TimeUs, master_gain_permille: u32, muted: bool }`; defaults `Wall`, true, 100,000 µs, 1000, false.
- **Errors:** err:document.not_found, err:document.not_open.

## 7. Requirements

### REQ-ANI-120 — Markers are inert, ordered and navigable

- **Statement:** A marker is a point or region with a name, colour and note that fires nothing and changes no value; markers are stored per clip within `MAX_MARKERS_PER_CLIP`, validated before any is added, and are step targets of `cmd:anim.step`.
- **Priority:** must

#### AC-ANI-120.1 — Markers change no value and fire nothing

- **Criterion:** For 500 generated clips, adding, moving and removing any markers leaves `qry:anim.evaluate` at 100 random times and `qry:anim.events` of 100 random intervals equal to their values before, with zero differences.
- **Verification:** property
- **Class:** exact

#### AC-ANI-120.2 — Batch is all or nothing

- **Criterion:** `cmd:clip.add_marker` with 10 values of which the 7th has `end <= time` is refused with `err:clip.marker_invalid` and the clip holds no new marker; with all 10 valid it adds 10 and one undo removes all 10.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-120.3 — Stepping

- **Criterion:** With markers at 100,000 µs and 300,000 µs and an event at 200,000 µs, `cmd:anim.step` with `StepUnit::Marker` and `Next` from 0 moves to 100,000, then 300,000; with `StepUnit::Event` it moves to 200,000; `Previous` from 300,000 with `Marker` moves to 100,000.
- **Verification:** unit
- **Class:** exact

### REQ-ANI-121 — Audio is stored once and placed by reference

- **Statement:** Audio files enter the project library unchanged and are placed on clips by reference; a placement's trim, gain and fades are data of the placement, never of the file; an asset in use cannot be removed.
- **Priority:** must

#### AC-ANI-121.1 — Source bytes are kept

- **Criterion:** After `cmd:clip.audio_import` of a 16-bit stereo WAV, the content hash of the stored blob equals the BLAKE3 hash of the file bytes and the descriptor holds the file's sample rate, channel count and frame count; a 24-bit mono and a 32-bit float stereo file also import; an OGG Vorbis stereo file and an MP3 mono file import with `format` `OggVorbis` and `Mp3`, the stored source bytes equal the file bytes and `pcm` equals the BLAKE3 of the `AudioPcm` of section 2.1.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-121.2 — Refusals

- **Criterion:** A file that is not WAV, OGG Vorbis or MP3, one with 3 channels, one with a `data` length that is not a whole number of frames, and one over 64 MiB are refused with `err:clip.audio_unsupported`, `err:clip.audio_unsupported`, `err:clip.audio_invalid` and `err:clip.audio_too_large`, in that order, and the library is unchanged; `cmd:clip.audio_remove` of an asset with one placement is refused with `err:clip.audio_in_use`.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-121.4 — The decoded PCM is bit-identical on every platform

- **Criterion:** For the conformance set (12 WAV, 12 OGG Vorbis and 12 MP3 files: mono and stereo, 8,000, 22,050, 44,100 and 48,000 Hz, silence, full-scale square wave, a sweep, a truncated-then-valid stream and a file with a mid-stream change), the `AudioPcm` bytes are equal on native x86-64, native aarch64 and wasm32 and equal to the recorded digest, with zero differing bytes; a second decode of the same bytes gives equal bytes.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("audio-conformance-wav-12"), fixture("audio-conformance-ogg-12"), fixture("audio-conformance-mp3-12")].
golden := ["golden/audio-pcm-wav.sha256", "golden/audio-pcm-ogg.sha256", "golden/audio-pcm-mp3.sha256"].
tolerance := exact.
```

#### AC-ANI-121.5 — Decoders use no non-deterministic operation

- **Criterion:** The vendored decoders contain no fused multiply-add, no `std` transcendental call, no SIMD intrinsic, no thread and no target-dependent `unsafe`, and the vendoring manifest lists the BLAKE3 of every vendored file; the static check reports zero violations.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(audio.decoder_fma_count() == 0 and audio.decoder_std_transcendental_calls() == 0 and audio.decoder_simd_intrinsics() == 0
        and audio.decoder_threads() == 0 and audio.decoder_target_dependent_unsafe() == 0 and audio.decoder_files_missing_from_manifest() == 0).
evidence := static("vendored audio decoder sources against the vendoring manifest and the operation census").
```

#### AC-ANI-121.3 — Placement validity

- **Criterion:** For 1,000 generated placements, `cmd:clip.audio_place` succeeds exactly when `src_in < src_out <= frames`, gain is at most 1000, each fade is at most half the placed length, and the clip holds fewer than 64 placements; otherwise it returns `err:clip.audio_placement_invalid` (or `err:clip.limit_exceeded` for the count) and changes nothing.
- **Verification:** property
- **Class:** exact

### REQ-ANI-122 — Waveforms are deterministic peaks from a derived pyramid

- **Statement:** `qry:clip.waveform` returns the per-column minimum and maximum 16-bit sample computed by integer arithmetic from the decoded asset through a derived peak pyramid, so equal inputs give equal columns on every platform, and an absent pyramid is reported as pending, never as silence.
- **Priority:** must

#### AC-ANI-122.1 — Peaks equal brute force

- **Criterion:** For 200 generated sounds (1 to 2 channels, 1 s to 60 s) and 1,000 generated column requests, each column's `(min, max)` equals the brute-force minimum and maximum of the decoded samples of the column's frame range, with zero differences.
- **Verification:** property
- **Class:** exact

#### AC-ANI-122.2 — Pending, not silent

- **Criterion:** Requesting a waveform before the pyramid job has finished returns `err:clip.waveform_pending` carrying the job id, and after the job completes the same request returns columns; 100 requests while the job runs all return the pending error.
- **Verification:** integration
- **Class:** exact

### REQ-ANI-123 — Onset detection is reproducible

- **Statement:** `qry:clip.audio_onsets` is a function of the decoded samples and its parameters only, returns ascending times at least `min_gap` apart, and a click track of known spacing yields its onsets.
- **Priority:** should

#### AC-ANI-123.1 — Click track

- **Criterion:** A generated mono 44,100 Hz click track with one 2 ms full-scale burst every 500 ms for 10 s, sensitivity 500 and `min_gap` 100,000 µs, yields 20 onsets, each within 5,000 µs of a burst start, in ascending order.
- **Verification:** unit
- **Class:** approximate

### REQ-ANI-124 — Audio plans and sync keep the core pure

- **Statement:** The core produces the audio plan as a value from the document and the interval; audio output and the audio clock are host effects; the audio mode and scrub are session state; mute and solo are applied in the plan.
- **Priority:** must

#### AC-ANI-124.1 — Plan rules

- **Criterion:** A clip with placements A (muted), B and C, with C solo, yields segments only for C; with C not solo, only for B; a placement with `fade_in` 100,000 µs and gain 1000 yields a first segment with `gain_start_permille` 0 and `gain_end_permille` 1000 covering exactly the first 100,000 µs, and a following segment with constant gain 1000.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-124.2 — Scrub window

- **Criterion:** A scrub plan at seek time 2,000,000 µs with window 100,000 covers `[2,000,000, 2,100,000)` forward and, with `reverse`, `(1,900,000, 2,000,000]` with `reverse` true on every segment; it equals the plan of the same inputs requested twice.
- **Verification:** unit
- **Class:** exact

#### AC-ANI-124.3 — Settings leave no history

- **Criterion:** 100 `cmd:anim.set_audio` commands leave the undo count and revision unchanged.
- **Verification:** integration
- **Class:** exact

### TEST-ANI-120 — Markers
- **Verifies:** AC-ANI-120.1, AC-ANI-120.2, AC-ANI-120.3
- **Method:** property

### TEST-ANI-121 — Audio import and placement
- **Verifies:** AC-ANI-121.1, AC-ANI-121.2, AC-ANI-121.3, AC-ANI-121.4, AC-ANI-121.5
- **Method:** unit, golden-image, static-analysis

### TEST-ANI-122 — Waveform and onsets
- **Verifies:** AC-ANI-122.1, AC-ANI-122.2, AC-ANI-123.1
- **Method:** property

### TEST-ANI-124 — Audio plan and session
- **Verifies:** AC-ANI-124.1, AC-ANI-124.2, AC-ANI-124.3
- **Method:** unit

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:clip.marker_invalid` | A marker field is out of range (time, end, name, note). | `field`, `reason` | REQ-ANI-120 |
| `err:clip.marker_not_found` | No marker with that id in the clip. | `marker` | REQ-ANI-120 |
| `err:clip.audio_unsupported` | The file is not a supported audio format (WAV PCM or float, OGG Vorbis, MP3; 1 or 2 channels). | `reason` | REQ-ANI-121 |
| `err:clip.audio_invalid` | The audio header is truncated or inconsistent. | `reason` | REQ-ANI-121 |
| `err:clip.audio_too_large` | The file exceeds `MAX_AUDIO_BYTES` or `MAX_AUDIO_FRAMES`. | `bytes`, `frames` | REQ-ANI-121 |
| `err:clip.audio_source_missing` | The staged blob of the import is not in the store. | `source` | REQ-ANI-121 |
| `err:clip.audio_not_found` | No audio asset with that id in the project. | `asset` | REQ-ANI-121 |
| `err:clip.audio_in_use` | A placement refers to the audio asset. | `referrers` | REQ-ANI-121 |
| `err:clip.audio_placement_invalid` | A placement field is out of range. | `field`, `reason` | REQ-ANI-121 |
| `err:clip.audio_placement_not_found` | No placement with that id in the clip. | `placement` | REQ-ANI-121 |
| `err:clip.waveform_pending` | The peak pyramid of the asset is not built yet; a job is running. | `job` | REQ-ANI-122 |
| `err:anim.audio_session_invalid` | An audio session field is out of range. | `field` | REQ-ANI-124 |
