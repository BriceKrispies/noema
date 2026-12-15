# Playback acceptance criteria (ANI)

Owner: ANI. Subsystem index: [index.md](index.md). These criteria belong to the playback requirements of [time.md](time.md) §4 and §5 (REQ-ANI-013, REQ-ANI-014); they are kept here so that [time.md](time.md) stays within the size of an area file.

#### AC-ANI-013.5 — Playback commands without a playback

- **Criterion:** For 1,000 random open documents with no `AnimPlayback`, `anim.pause`, `anim.seek`, `anim.step` and `anim.set_speed` each return `err:anim.no_playback` in 100 % of cases and leave `SessionState.animation` unchanged; `anim.stop` returns `Ok` and leaves `SessionState.animation` unchanged (no record is created).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds((\+ map.has(animation(session(S)), anim.case_document(S))))
        => (holds(cmd:anim.pause(S, anim.case_document(S)) == Err("anim.no_playback"))
            & holds(cmd:anim.seek(S, anim.case_document(S), anim.case_time(S)) == Err("anim.no_playback"))
            & holds(cmd:anim.step(S, anim.case_document(S), Next(), Key()) == Err("anim.no_playback"))
            & holds(cmd:anim.set_speed(S, anim.case_document(S), anim.case_speed(S)) == Err("anim.no_playback"))
            & holds(app.is_ok(cmd:anim.stop(S, anim.case_document(S))))
            & holds(animation(session(app.after(S, cmd:anim.pause(S, anim.case_document(S))))) == animation(session(S)))
            & holds(animation(session(app.after(S, cmd:anim.seek(S, anim.case_document(S), anim.case_time(S))))) == animation(session(S)))
            & holds(animation(session(app.after(S, cmd:anim.step(S, anim.case_document(S), Next(), Key())))) == animation(session(S)))
            & holds(animation(session(app.after(S, cmd:anim.set_speed(S, anim.case_document(S), anim.case_speed(S))))) == animation(session(S)))
            & holds(animation(session(app.after(S, cmd:anim.stop(S, anim.case_document(S))))) == animation(session(S))))).
evidence := sampled(gen.OpenDocumentState, 1000).
```

#### AC-ANI-013.7 — A playback target cannot be deleted

- **Criterion:** For 1,000 random documents with an `AnimPlayback` whose target is a `Binding` of asset `a` or a `Clip` of clip `c` (in any state), the deletion of `a` or `c` is refused with `err:anim.in_use` in 100 % of cases and leaves the document and `SessionState.animation` unchanged. `anim.stop` does not remove the entry, so the refusal holds in every playback state.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        (holds(anim.playback_refers_to_asset(S, anim.case_document(S), anim.case_asset(S)))
            => (holds(cmd:asset.delete(S, anim.case_document(S), anim.case_asset(S)) == Err("anim.in_use"))
                & (app.after(S, cmd:asset.delete(S, anim.case_document(S), anim.case_asset(S))) ~~ S)))
        & (holds(anim.playback_refers_to_clip(S, anim.case_document(S), anim.case_clip(S)))
            => (holds(cmd:clip.delete(S, anim.case_document(S), anim.case_clip(S)) == Err("anim.in_use"))
                & (app.after(S, cmd:clip.delete(S, anim.case_document(S), anim.case_clip(S))) ~~ S)))).
evidence := sampled(gen.OpenDocumentState, 1000).
```

#### AC-ANI-013.6 — Base changes keep a playing playback's clock

- **Criterion:** For 1,000 random bindings `Playing` on a base machine with playhead `p`, `animstate.set_base` of another valid machine returns `Ok` with `state`, `playhead` and `last_tick` unchanged and `machines` holding exactly `MachineRuntime::initial` of the new base; the next tick at `last_tick` + 16 ms advances the playhead by exactly `16 × speed_permille` µs (zero differences). `animstate.clear_base` on the same playback leaves `machines` empty, and the same tick advances the playhead by the same amount and steps no machine.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(state(anim.binding_playback(S)) == Playing())
        & holds(anim.has_base_machine(S))
        => (holds(app.is_ok(cmd:animstate.set_base(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S))))
            & holds(anim.same_clock(anim.binding_playback(S), anim.playback_after(S, cmd:animstate.set_base(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S)))))
            & holds(machines(anim.playback_after(S, cmd:animstate.set_base(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S)))) == map.insert(map.empty(), anim.case_machine(S), machine_runtime.initial(anim.case_machine_def(S))))
            & holds(anim.us(playhead(anim.one_tick(anim.case_document(S), anim.playback_after(S, cmd:animstate.set_base(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S)))))) - anim.us(playhead(anim.playback_after(S, cmd:animstate.set_base(S, anim.case_document(S), anim.case_asset(S), anim.case_machine(S))))) == 16 * speed_permille(anim.binding_playback(S)))
            & holds(app.is_ok(cmd:animstate.clear_base(S, anim.case_document(S), anim.case_asset(S))))
            & holds(machines(anim.playback_after(S, cmd:animstate.clear_base(S, anim.case_document(S), anim.case_asset(S)))) == map.empty())
            & holds(anim.us(playhead(anim.one_tick(anim.case_document(S), anim.playback_after(S, cmd:animstate.clear_base(S, anim.case_document(S), anim.case_asset(S)))))) - anim.us(playhead(anim.binding_playback(S))) == 16 * speed_permille(anim.binding_playback(S)))
            & holds(machines(anim.one_tick(anim.case_document(S), anim.playback_after(S, cmd:animstate.clear_base(S, anim.case_document(S), anim.case_asset(S))))) == map.empty()))).
evidence := sampled(gen.OpenDocumentState, 1000).
```

#### AC-ANI-014.4 — A tick that stops playback clears last_tick

- **Criterion:** A Clip target of `Once` with duration 1,000,000 µs, `Playing` at speed 1000 with `last_tick` = `now` 0 ms and playhead 900,000 µs, receives one tick at `now` = 1000 ms. The result is `state` = `Stopped`, `finished` = true, `playhead` = 1,000,000 µs and `last_tick` = `None`. A later tick at 2000 ms changes nothing (zero differences in 1,000 random cases of this setup, with random later tick times).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(state(fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0)))) == Stopped()
        and finished(fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0))))
        and anim.us(playhead(fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0))))) == 1000000
        and last_tick(fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0)))) == None()
        and fst(anim.advance(anim.once_clip_document, 2000, fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0))))) == fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0))))
    & all(Later, timestamp,
        holds(ui.ts(Later) > 1000)
        => holds(fst(anim.advance(anim.once_clip_document, ui.ts(Later), fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0))))) == fst(anim.advance(anim.once_clip_document, 1000, anim.once_fixture_playback(900000, 0))))).
evidence := [concrete, sampled(gen.LaterTick, 1000)].
```

