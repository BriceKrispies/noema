# Timeline: index

Owner: PXL (part C). The timeline is the frame and layer strip of a sprite and the playback of its frames. This
directory holds the data rules of that strip. The panel's layout belongs to `ui:panel.timeline` (UI).

## 1. Files

| File | Content |
|---|---|
| `playback.md` | The sprite playback record, the pure frame-at-time function, play, stop and seek, the preview window |
| `behaviour.md` | Selection, drag to move or copy, key bindings and the command each interaction issues, loop sections |
| `onion-skin.md` | Onion settings (session), frame selection, tint, opacity, blend and loop-tag wrap |

Frame, layer, cel and tag commands used by the timeline are defined in `../structure/` and are not repeated here.

## 2. Summary of decisions

- Playback never changes the document; the frame shown is a function of `now` (`playback.md` §1).
- Timeline selection is UI state; every timeline edit is a structure command (`behaviour.md` §1, §2).
- Onion skin, playback and preview state are session state (ADR-0466). The played sequence of a tag with a repeat count is ANI's clip sequence
  (ADR-0488), so the timeline and the clip made from the same tag show the same frames.

## 3. Keyboard shortcuts of the timeline

These are the default bindings. Bindings are data and can be changed through the shortcut configuration of part D.

| Key | Action | Source |
|---|---|---|
| Tab | Show or hide the timeline (View > Timeline); Eidovra keeps Tab for focus movement and shows or hides the timeline with Ctrl+Alt+T (ADR-1648) | pixel editor Timeline page |
| Shift+N | New layer | pixel editor Timeline page |
| Alt+N | New frame | pixel editor Timeline page |
| F2 | Create tag "Loop" from the range (`behaviour.md` §4.1); tag properties open by double-click on the tag header (§4.2) | pixel editor Tags page |
| F3 | Toggle onion skinning | pixel editor Onion Skinning page |
| Shift+X | Toggle layer visibility | pixel editor Layers page |
| Shift+P | Layer properties | pixel editor Layers page |
| Ctrl+G | Group selected layers (decision: the documentation does not state this key) | ADR-0462 item 4 |
| F2 with a range | Create a tag named by `behaviour.md` §4.1 | `behaviour.md` §4.1 |

The lane list of the timeline names the dope-sheet lanes of the unified timeline (cel tracks, clip instances, markers, audio) as a read of `qry:anim.timeline` (`animation/unified-timeline.md`); both views show one clock, and a change in one is the same command in the other (animation request A-2, applied 2026-12-12).

## 4. Clock

Playback needs a clock. The runtime provides `now: Timestamp` (DATA; milliseconds since the Unix epoch, UTC) with each timer tick.
`Effect::Timer` requests a redraw at `next_change_at` (`playback.md` §3). Timer ticks reach the core as `Command::App(AppCommand::Tick { now })` (ARCH; rulings-r1 R2.5), and advance session playback only. The core derives the shown frame with `qry:frame.playback_at` and does not store the frame between ticks.

The clock is never read by a document command: `now` is an argument of `frame.play`, `frame.stop` and the query, so the same inputs replay to the
same frame (`contracts.md` §8).

## References

- pixel editor Timeline documentation: https://www.pixel-editor.org/docs/timeline/ (fetched 2026-12-07; linked pages not readable).
- pixel editor Onion Skinning documentation: https://www.pixel-editor.org/docs/onion-skinning/ (fetched 2026-12-07).
- pixel editor Tags documentation: https://www.pixel-editor.org/docs/tags/ (fetched 2026-12-07).
- pixel editor file format specification (tag directions, repeat): https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (fetched 2026-12-07).
