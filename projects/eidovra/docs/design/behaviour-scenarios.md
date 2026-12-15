# Behaviour scenarios as spec records (WG-6969)

Status: design, not implemented.  It depends on Noema's semantic element addressing (WG-6968, Noema
`docs/design/ui-addressing.md`, called "addressing" below).  Its record shape follows the typed records of WG-6946
(Noema `docs/design/spec-in-store.md` 1A.13 and 1A.17).  Section 12 lists what needs the owner's answer.

Inputs:
- `spec/verification/e2e.md`, and the runner, scenarios and known gaps of `tools/eidovra-e2e`;
- the prose audit (`docs/prose-audit/README.md`) and the pilot (`docs/prose-pilot-claims.jsonl`, `tools/prose_rule.py`,
  `tools/prose_checks.py`, `tools/routes.py`, and `tools/interactions.py` of branch `wg-6874`).

## 1. The problem

The spec states behaviour in three places that do not meet:

1. **Prose sentences** ("Ctrl-click toggles; Shift-click selects a range in display order").
2. **Criteria with `test` blocks** (`AC-UI-2687.2`).
   - Their `given`/`do`/`expect` are symbolic terms (`click_row_ctrl("B")`, `b_selected_after_first == true`).
   - `translate.py` turns them into `hole(bool, "test.run:ui_interaction")`.
   - Nothing runs them, and nothing could: `b_selected_after_first` names no observable.
3. **YAML e2e scenarios.**  These do run, through real input (WG-6850).  But they:
   - name widgets by number (`click ui:30001`), so their meaning depends on the view's id arithmetic;
   - live outside the spec;
   - are tied to claims only by a string `scenario#check` in a tag.

Formal properties and mechanism checks were written in the spec language over the same definitions the application is
generated from, so they agree with it by construction.  The layer-row click defect (WG-6947) was invisible because the
sentence, the view and the route did not meet.  The owner's direction (2026-12-14): the primary layer of the spec is
behaviour, in user terms, checked by realistic input on addressed elements, with outcomes observed on screen and on
disk.

## 2. The three layers

| Layer | What it states | How it is checked | Counts as covering |
|---|---|---|---|
| **1. Behaviour** | what a person does and what they then see on screen or find on disk | a **scenario record** (this document), run on the built application with real input | behaviour and interaction claims |
| **2. Rule** | domain truths that are hard to observe through the interface (blend arithmetic, the undo algebra, format invariants) | formal properties that run (WG-6965) | rule and constraint claims |
| **3. Mechanism** | internal checks that something else depends on (a cache key, an envelope's fields) | property or unit checks on definitions | nothing user-facing; kept only when something depends on it |

**The landing rule.**  A claim or criterion whose class is `behaviour` or `interaction` is refused at landing unless at
least one scenario record covers it.  The current markers of that class are:
- pilot `tier` `e2e` or `app-run`;
- `Verification: ui-interaction`, `e2e` or `app-run`;
- a claim record with `layer: Behaviour`.

Covering means:
- the scenario's `covers` names the claim or criterion,
- it has at least one observation tagged with it that is not refused as vacuous (section 7), and
- its status is `Active`: it has run, and its expectations were reviewed against the claim (`e2e.md` 3.1 rule 7).

A scenario with status `Unrun` or `Gap(task)` makes the claim **planned**, not covered.  Counting an `Unrun` scenario
as cover would let a claim pass the rule with a scenario that has never run (every example of section 9 is `Unrun`).

Two things never satisfy the rule: a rule check or mechanism check alone, and a scenario listed in `known-gaps` without a
Workgraph task.  **Partial coverage is not coverage**: a scenario that `covers` a criterion makes every trigger the
criterion names and observes every result it names.  Landing cannot check that from text; it lists each new `covers`
reference beside the criterion's text for review.  The rule goes in as a ratchet, as `e2e.md` section 7.3 flipped the coverage check: two counts are
tracked, uncovered (no scenario at all) and planned (only `Unrun` or `Gap` scenarios), and each may only fall.  A new
behaviour claim without any scenario is refused at once.  Whether the existing uncovered claims are refused now or by
the ratchet is owner question 5: the acceptance criterion of WG-6969 says "landing refuses", and a ratchet refuses only
new ones.

**The class of a claim cannot be the way out.**  The rule applies by class, and the class is authored.  A change that
moves a claim from `behaviour` or `interaction` to `rule` or `mechanism` is listed for review by landing, with the
claim's text, so the rule cannot be escaped by reclassifying.

**Claims stated as mechanism.**  Many pilot claims of class `e2e` state their result as an internal command ("the lock
control is clicked: `cmd:layer.set_properties` is sent with `locked`", pilot line 1204).  A scenario cannot observe
that a command was sent, and must not (that is mechanism, read from the definitions the application is generated
from).  Such a claim is covered only after it is restated in user terms ("the layer's lock shows locked, and a stroke on
it changes no pixel"), with the command part kept, if anything depends on it, as a separate mechanism claim.  Landing
lists every behaviour claim whose result names a `cmd:` or a definition, as not coverable until restated (owner
question 6).

## 3. The record shape

A scenario is a native typed record, declared like `test_record` of WG-6946 1A.13.  The library types (Eidovra's
library, not Noema core):

```noema
type scenario :: {
    title: text,                         short, user terms
    covers: array(ref),                  claims (CLM-), criteria (AC-), capabilities (cap:)
    start: start,
    env: env,
    steps: array(step),                  actions and expectations, in order
    picks: array(pick),                  answers of the file dialogs, in the order they are asked
    inert: array(selector),              action targets allowed to have no visible effect (section 7.2); default none
    status: scenario_status }.

type start    :: Fresh | Opened(fixture: fixture_ref) | After(scenario: ref(scenario)) | Relaunched(after: ref(scenario)).
type env      :: { screen: size, theme: theme_choice, os: os_choice, seed: u64, locale: str }.
type scenario_status :: Active | Unrun | Gap(task: wg_key).

type step :: Do(action) | Expect(name: str, basis: basis, observations: array(observation)).
type basis :: FromClaim | FromReference(capture: fixture_ref) | FromOracle(name: str).
                                         where the expected literals came from (rule C5)

type action ::
    Click(at: selector, button: button, mods: array(modifier))
  | DoubleClick(at: selector, mods: array(modifier))
  | Hover(at: selector)
  | DragTo(from: selector, to: selector, place: place, mods: array(modifier))     place: Onto | Above | Below
  | DragBy(at: selector, by: (i32, i32), button: button, mods: array(modifier))   points; a slider thumb, a splitter
  | Press(on: selector, at: point, button: button, mods: array(modifier))  | Release(on: selector, at: point)
                                         canvas pixels; for a press held across other steps
  | Stroke(on: selector, path: array(point), button: button, mods: array(modifier))    canvas pixels, endpoints exact
  | CanvasClick(on: selector, at: point, button: button, mods: array(modifier))
  | Wheel(over: selector, at: std.Option(point), notches: (i32, i32), mods: array(modifier))
  | Key(chord: key_chord)                 parsed chord, as the binding tables of 1A.16: chord(Mod, Z)
  | Type(text: str)
  | Choose(dropdown: selector, option: str)                 the option by its label
  | Menu(path: selector)                  sugar for clicking each menu on the path (reach, addressing 6.3)
  | Wait(ms: u32)                         only for behaviour that depends on time (a tooltip delay); never to let work finish
  | Resize(size: size) | Theme(theme_choice)
  | Close                                 the window's close request, as a person's click on the close box
  | Kill(at_ms: u32)                      the runner ends the process (only for crash-recovery scenarios, e2e.md 3.5 rule 6)
  | Reopen.                               a new process over the same run directory (section 4)

type observation ::
    Element(at: selector, is: array(element_fact), proves: array(ref))
  | Absent(at: selector, proves: array(ref))
  | Count(of: selector, n: u32, proves: array(ref))
  | Order(of: selector, labels: array(str), proves: array(ref))       the labels of the matches, in display order
  | TextIn(scope: selector, text: str, proves: array(ref))
  | Pixels(canvas: selector, region: rect, assert: array(pixel_assert), proves: array(ref))
  | File(path: run_path, fact: file_fact, proves: array(ref))
  | Window(fact: window_fact, proves: array(ref)).

type element_fact :: State(flag) | NotState(flag) | Label(str) | Value(str) | ValueContains(str) | Role(role).
type file_fact    :: Exists | Missing | Sha256(str) | Unchanged(since: str)
                   | Decoded(decoder: decoder, facts: array(decoded_fact)).
type window_fact  :: Open | Closed | Title(str) | Exited(code: i32) | DialogShown(at: selector).
```

Every input of the per-role table of addressing 8.4 has exactly one action constructor (a triple click is not in that
table, and gets a constructor only when a claim needs it).  The generator of WG-6970 emits values of this type, so a
generated sequence is a scenario record without expectations (section 11).

Rules of the shape:

- **Addresses only.**  The only way a scenario names the interface is a `selector` (addressing 3.2).  The reader parses
  every selector at commit: a malformed one is a reader refusal.  Landing checks every name in it against the
  application's set of names (addressing Q4).  A selector with a name the application never declares is refused
  (`scenario.unknown-address`), which `needs` lists did by hand before.  The build knows names, not paths, so a selector
  whose names all exist but whose path the application never shows is found when the scenario runs (`Absent` at a
  step), not at landing.
- **No numeric keys.**  A selector in a scenario has no `#` with a number (`scenario.internal-key`).  A `KeyNum` is the
  application's internal numbering (a layer id), so `layers/layer#12` would tie the scenario to how the application
  numbers layers, which is a definition it is generated from.  Scenarios select by label, value, state or position.  A
  `KeyText` whose text a person sees (a recent file's path) is allowed.
- **Literals only in expectations.**  Every field of an `observation` or `action` is a literal: strings, integers,
  colours, points, chords, selectors.  No field has type `ref` except `covers`, `proves`, `start.After` and
  `start.Relaunched`, and those refer only to claims, criteria, capabilities and scenarios (section 8).  The fixture
  references of `start.Opened` and `basis.FromReference` name fixtures with provenance records, never definitions.
- **Ids** take the pattern `SCN-<AREA>-<n>`, from the vocabulary (O9).
- **Expectations interleave with actions.**  An `Expect` takes a snapshot of the frame and of every addressed canvas
  once the session has settled (addressing 7.3, the `snapshot` intent: no running job, no unanswered I/O), so a save or
  an export has finished before its file is read.  The end of the run is a final implicit `Expect("end", ..)`, whose
  file and window observations read the run directory after the process ended.
- **Every `Expect` states its basis.**  `FromClaim`: the literals are read from the covered claims' text.
  `FromReference(capture)`: they were observed in the reference application, and `capture` is the recorded capture (a
  screenshot or file with its provenance record, section 4).  `FromOracle(name)`: an independent oracle of the runner
  computes them (C4).  The YAML's `because` was prose; the basis is a typed reference, so C5 can be checked.

## 4. Starting states, in user terms

| Form | Meaning | How the runner makes it |
|---|---|---|
| `Fresh` | the application as launched: the blank document of ADR-1550 | a new process, an empty run directory |
| `Opened(fixture)` | the person opened this file first | the fixture is copied into the run directory, and the runner prepends the open action of the runner's configuration (for Eidovra `Menu("file/open")`) with the pick answer.  The open is real input, recorded in the trace. |
| `After(SCN-x)` | wherever scenario `x` left the person | the steps of `x` run first, in the same process; their `Expect`s are checked too, so a broken prefix is reported against `x`.  Cycles are refused. |
| `Relaunched(after: SCN-x)` | the person ran `x`, closed the application, and started it again | `x` runs in one process, ending with its own `Close` (the runner appends one if `x` does not end with `Close` or a quit); this scenario runs in a second process over the same run directory |

**The environment of a prefix.**  One process has one window size, theme, platform and human seed.  The `env` of the
scenario being run applies to its prefixes too; the prefix's own `env` is used only when the prefix runs as itself.  A
prefix whose expectations fail under another scenario's `env` is reported against the prefix with both environments
named, which shows a prefix that depends on its window size or theme.

**What crosses a restart.**  Only the run directory.  The host's settings storage (`StorageWrite`) for the run must be
inside the run directory, so a preference saved in the first process is read by the second, as on a person's machine;
otherwise a scenario about persisted preferences (9.6) cannot observe anything.  This is a requirement on the host
flags the runner passes, checked by the runner's self-test.

Fixtures (`tools/fixtures/`) carry a provenance record: who produced them and how.  A fixture is valid only if
something other than Eidovra produced it.  Allowed sources:
- the reference application (pixel editor);
- a hand-written byte listing;
- the runner's independent encoder.

An Eidovra-saved file as a starting point would make a load scenario depend on the save path it is meant to check
against.  When the save path is the subject, the scenario saves it itself and observes the file (section 9, example
SCN-UI-0103).

## 5. The input vocabulary

Each action compiles to one or more intent lines of the host (addressing 6.2).  The human-input model turns those into
platform events (WG-6850).

| Action | Intent | Notes |
|---|---|---|
| `Click(at, Primary, [Ctrl])` | `click @SEL ctrl` | aims inside the resolved hit area, never at a child control; `Ctrl` is the physical key, and `Mod` (Ctrl, or Command on macOS by `env.os`) is the form claims about "Ctrl-click" should use |
| `Hover(at)` | `move @SEL` | |
| `DragBy(at, (dx, dy), ..)` | `drag @SEL +dx,+dy` (new intent form) | |
| `Press`, `Release` | `press @SEL x,y`, `release @SEL x,y` (new intents) | |
| `Click(at, Secondary, [])` | `click @SEL right` | context menus |
| `DoubleClick` | `double-click @SEL` | within the host's double-click interval |
| `DragTo(from, to, Above, mods)` | `drag @FROM @TO above` | `Above` and `Below` aim at the upper or lower quarter of `to`'s hit area, so a list drop lands on the stated side |
| `Stroke(on, path, ..)` | `stroke @SEL x,y ...` | surface pixels.  Only endpoints are exact (`e2e.md` 3.1 rule 2). |
| `CanvasClick` | `stroke @SEL x,y x,y` | press and release on one pixel |
| `Wheel` | `wheel @SEL [x,y] dx dy mods` | over a canvas pixel or an element |
| `Key(chord(Mod, Z))` | `key ctrl+Z` | `Mod` is Ctrl on Windows and Linux, Command on macOS, from the platform the run declares |
| `Type("Layer A")` | `type Layer A` | US layout, human cadence |
| `Choose(dd, "Multiply")` | `click @DD`, then `click @DD/option[label='Multiply']` | the option is host-generated (addressing 4.4) |
| `Menu(path)` | `menu @PATH` | reach opens each menu on the path |
| `Close` | `close` (new intent and a new platform event) | std.app has no close-request event and the platform trace has no close line today, so the program cannot react to the close box (no "save changes?" prompt).  Until it can, `Close` observes the host's behaviour, not the application's. |
| `Kill(at_ms)` | the runner ends the process at that virtual time | |
| `Reopen` | ends the process; the next process starts over the same directory | |
| `Resize` | `screen W H` (new intent over the platform `Resize` event) | |
| `Theme` | `theme dark` (the platform `Theme` event: the system theme) | Eidovra's theme is its own setting (`ds.theme_id(State)`), not the system's, so the platform event may change nothing.  `env.theme` is reached through the interface (the setting's control) as part of the start, per C7; the platform event is used only for claims about following the system theme. |

Pick answers are a queue.
- An answer is consumed by the next file dialog.
- An answer left over at the end, or a dialog with no answer, fails the scenario as `scenario.pick-mismatch`.
- So a scenario cannot pass while a save it meant to make never asked for a file.

## 6. Observations

### 6.1 On screen: element state from the view dump

`Element`, `Absent`, `Count`, `Order` and `TextIn` are evaluated against the snapshot's version-2 view dump (addressing
7.1).
- `Element` and `TextIn` resolve their selector to exactly one node (addressing `resolve`).  An ambiguous selector is an
  error of the scenario (`scenario.ambiguous`), reported separately from a failure of the application, and refused by
  landing once seen.
- `Count`, `Order` and `Absent` use every match (addressing `resolve_all`).  `Count` counts every match in the frame,
  including `hidden` and `offscreen` ones; a scenario that means "visible rows" adds `[!offscreen]`.  `Absent` holds when
  there is no match.
- **Partial lists.**  If a match set lies in a list scope with a `Window` extent (addressing 4.2) that does not hold the
  whole list, `Count`, `Order` and `Absent` on it are errors (`scenario.partial-list`), not results: the frame does not
  hold the items the observation is about.  The scenario enlarges the window, scrolls, or observes the list's total.
- **Faulted scopes.**  If a `~fault` line lies under the scope of the selector, every observation in it is an error, so a
  view fault cannot make `Absent` pass.
- `Order` compares the labels of the matches in tree order.  The runner also checks that tree order agrees with the
  drawn order of the matches' rectangles (top to bottom, then left to right); a disagreement is
  `scenario.order-disagrees`, an application finding, since a person reads the drawn order.
- `TextIn(scope, text)` holds when one text line in the scope's subtree (named or `~text`) equals `text` exactly.  Text
  the view shortens itself (the layer name is cut to the row's width today) would make it depend on the window size;
  addressing 5.3 reports such views.

### 6.2 On screen: pixels in a canvas region

`Pixels(canvas, region, assert)` reads the snapshot's readback of the addressed canvas's surface, at one pixel per
surface pixel.  It runs the canvas assertions of `e2e.md` 4.2 (`set`, `exactly` with an oracle, `connected`, `within`,
`colours`, `bbox`, `symmetric`, `transparent`, `empty`) inside `region`, a rectangle in canvas pixels.  A region keeps
an assertion local: "the stroke did not touch anything outside (0,0)-(31,31)".

Screen pixels (the window's screenshot) are not an observation kind of this layer: they are `e2e.md`'s windowed golden
and prove no behaviour claim.

### 6.3 On disk

`File(path, fact)`: `path` is relative to the run directory, which is the only directory the run is granted.
- `Exists` and `Missing`.
- `Sha256` only for a format whose bytes the specification fixes.
- `Unchanged(since: "<expect name>")`: the bytes equal those at an earlier snapshot.  For "saving a session setting does
  not write it to the document".
- `Decoded(decoder, facts)`:
  - decoders: `png`, `pixel-editor`, `gif`, `pack`, `json`;
  - facts: `Size(w, h)`, `LayerNames([...])`, `FrameCount(n)`, `PaletteHas(colour)`, and `Pixels(frame, layer, region,
    assert)`.

Decoders are the runner's own independent code (section 8).

### 6.4 The window

`Window(Open | Closed | Title(..) | Exited(code) | DialogShown(at))`:
- `Closed` and `Exited` read the process: it ended by itself, with that exit code, after a `Close` or the application's
  own quit command;
- `Title` reads the dump's `title` header, which is the application's last `WindowSetTitle`;
- `DialogShown` is an `Element` on a `dialog` scope.

## 7. The runner

### 7.1 On the existing driver

`tools/eidovra-e2e/e2e.py` gains a record front end, and its process, evidence and verdict code stays.  For one
scenario, the runner:

1. Reads the record from the store (`noema-change show SCN-x --json`).  Until the spec moves into the store, it reads a
   `scenario` block of the spec markdown, with the same shape.
2. Resolves `start`: prefix scenarios are expanded, fixtures copied, the open action prepended.
3. Compiles the steps into intent scripts, one per process: `snapshot NAME` for every `Expect`, and the pick queue as
   `--pick` flags.
4. Runs each process as today:
   - `noema-app record ... --intent ... --snapshots DIR --grant-read RUN --grant-write RUN`;
   - under the job object with the memory cap and the wall limit;
   - then `replay`.
5. Evaluates every observation against its snapshot or the run directory.  The verdicts are those of `e2e.md` 5.2
   (`pass`, `fail`, `not-built`, `blocked`, plus `unreviewed` for `Unrun`), now per observation and per scenario.
6. Writes the evidence as today:
   - the scenario record as run;
   - intents, traces, transcripts, snapshots, `fs-after-<process>`;
   - `checks.json`;
   - the `replay.target-moved` lines (addressing 8.1).

### 7.2 Vacuity and mutation, automatically

**Address muting** (host flag `--mute SELECTOR`, addressing 6.5):
- The host withholds from the application every event the matched node produces (`Click`, `Toggled`, `Choice`, and the
  others).  The person's input still happens and egui still reacts to it (a dropdown still opens); the application
  never hears it.  An earlier draft dropped the platform presses instead, which also changes egui's focus and drag state
  and so mutates more than the route.
- This is a "removed route" without rebuilding the application.
- **Which selectors are muted.**  Each distinct selector that a `Click`, `DoubleClick`, `DragTo`, `DragBy`, `Choose`,
  `Press`, `Stroke` or `CanvasClick` of the scenario's own steps targets (not its `After` prefix, which has its own
  runs).  One muted run per selector; the selector mutes that node at every step that reaches it.
- **Verdict of a muted run.**  The runner compares the muted run with the normal one:
  - **killed**: an observation that `proves` a covered claim fails, or an action's selector no longer resolves (the
    claim's observation was not reached; reported as `killed-by-reach`, naming the step, which shows the click mattered
    but not that the claim's observation sees it).
  - **vacuous**: some snapshot differs from the normal run, but every `proves` observation still passes.  The click had
    a visible effect that no observation checks.  Refused as `scenario.vacuous`, naming the selector and the first
    differing snapshot line.
  - **inert**: every snapshot, canvas and file is identical to the normal run.  The click had no visible effect at all
    (the pencil was already the current tool).  Refused as `scenario.inert-step` unless the selector is listed in
    `inert`, which landing shows for review.  An inert step is either redundant (delete it) or its effect is invisible
    (an observation is missing, or the application is wrong).
- **Steps with no address.**  `Key`, `Type`, `Wheel` and `Menu` steps cannot be muted by address (std.app delivers keys
  to the program, not to a node).  The runner deletes each such step of the scenario's own steps in turn and applies
  the same verdicts.  A `Type` step is deleted with the `Key` steps that commit it.
- **Negative claims.**  A claim that something does *not* happen ("a session setting is not written into the
  document") is observed by `Unchanged`, `NotState` or `Absent`, which pass whether or not the action happened.  Such
  an observation is vacuous on its own.  The scenario must also observe that the action took effect (the colour well
  shows the new colour); muting then kills it through that observation, which is what makes the negative observation
  meaningful.  Landing refuses a scenario whose `proves` observations for a claim are all negative (`scenario.vacuous`).
- This replaces most hand-written `mutants`: the YAML `no-gesture` mutant is deleting every step.

**Value mutants.**  `mutants` remain allowed for edits that muting and deletion cannot express (a different colour
typed, another point, another swatch).  Muting shows that the click matters; a value mutant shows that *which* click
matters (a wrong swatch gives a wrong colour), so `wrong-swatch` stays a mutant where the claim is about the choice.

**Application mutants** (acceptance criterion of WG-6969):
- the runner's self-test builds one application with a route removed from the route table, so a click on
  `layers/layer` (a row, whatever its key) does nothing;
- the matching scenario must fail on it.
This is the end-to-end proof that a removed route is caught.  Muting is the cheap check on every scenario run.

### 7.3 Determinism

A recorded run is not a function of the record, the seed and the build alone: job ends arrive at a frame that depends
on the machine (Noema `app-runtime.md` 8.2).  What makes a scenario's verdict deterministic:
- every `Expect` is taken after the session settles (section 3), so an observation never races a job;
- `Wait` is virtual time and is used only for behaviour that depends on time;
- the pick queue is scripted;
- the replay check of `e2e.md` stays on every run, so a recorded run reproduces byte for byte once recorded;
- a scenario whose verdict differs between two recordings on one build is a finding (`scenario.flaky`) of the runner's
  periodic double run, not retried until it passes.

## 8. How a scenario avoids circularity

The application is generated from the spec's definitions.  A check that calls those definitions to compute what to
expect agrees with the application by construction and proves nothing.  So:

| Rule | Enforced by |
|---|---|
| **C1. Expectations are literals.** An expected label, value, count, order, colour, pixel position, file fact or title is written in the record as data, never as an expression | the record type has no expression fields (section 3); the reader refuses a term where a literal is due |
| **C2. No reference to a definition.** A scenario's `ref` fields may name claims, criteria, capabilities and other scenarios, nothing else | reader: the target kind of each `ref` |
| **C3. The UI is named only by address.** Addresses come from the names the view declares, an interface contract like a menu's label.  Resolving one proves only that the element exists, and `Element(at, [])` with no facts proves nothing. | landing: `scenario.vacuous` for an observation with no fact; the `exists`-on-`needs` rule of `e2e.md` 4.1 carries over |
| **C4. Oracles and decoders are independent code.** Line, rectangle and ellipse rasterisation, and the PNG, GIF and pixel editor decoders, are the runner's own Python, written from the published algorithm or format, never generated from or importing the spec | `tools/eidovra-e2e` imports nothing from `tools/eidovra-spec` or the emitted crates (a landing grep).  Each oracle and decoder has fixed vectors from the reference application in its self-test. |
| **C5. Expectations are written before they are seen.** An author writes them from the claim's text and, for pixel editor parity, from the reference application, then runs | each `Expect` names its `basis` (section 3); a `FromReference` basis must name a capture with a provenance record; `status: Unrun` until a run shows them (`e2e.md` 3.1 rule 7).  A change to an expectation in the same commit as a change to the application, or a change of an `Unrun` scenario's literals in the commit that makes it `Active`, is listed for review with the run's evidence beside it. |
| **C6. Fixtures are not made by the application under test** | provenance record (section 4) |
| **C7. Setup goes through the interface.** A scenario reaches its state by user actions or a fixture opened by user actions, never by writing state, commands or settings | the action type has no such constructor |
| **C8. No internal identifiers.** A selector has no numeric key (section 3), and no literal is an internal id, a definition name or a `cmd:` name | reader (`scenario.internal-key`); landing refuses a literal that matches a `cmd:` or definition name |
| **C9. Observe the consequence, not only the indicator.** Where a claim states a consequence beyond the view's own state flag ("the next stroke adds pixels to L and to no other layer"), the scenario observes that consequence.  A `selected` flag is drawn by the view from the state; a view that shows a row selected while the state edits another layer passes every flag observation. | review, prompted by landing: a scenario whose observations for a claim are only `State` flags is listed when the claim's text names a further result |

What C1 to C9 do not cover:
- A claim that is itself circular (a sentence that only restates a definition).  Such a sentence is a mechanism claim,
  and the landing rule does not ask it for a scenario.
- The set of names a selector may use comes from the view (addressing Q4).  That makes a selector valid or not; it
  never makes an observation pass, so it is not circular.  Labels and values are produced by the view too; the
  scenario's expected label is a literal from the claim, so a view that labels wrongly fails.

## 9. Worked examples

The examples use addresses as the migration of addressing section 11 would name Eidovra's view.  The names below
(`tools/tool`, `palette/swatch`, `layers/layer`, `canvas`) are proposals made in that migration, not names that exist
today.  Points are canvas pixels.

Two facts of today's view the examples depend on:
- The tool strip is built by `array.tabulate` over 24 slots (`100 + slot`), so under literal names (addressing Q4) its
  buttons share one name with a key: the examples select `tools/tool[label='Pencil']`.
- A layer row's label today is `Select layer <name>`, and the name the person reads is a separate text, cut to the
  row's width and decorated (`v ` for an open group, ` bg` for the background).  The examples select rows by
  `[label='B']`, which needs the row's label to be the layer's name (owner question 4).  Until that changes, they would
  have to select `[label='Select layer B']`.

The examples write `Expect(name, observations)` for `Expect(name, FromClaim, observations)`, to keep them short.

### 9.1 Converted: `pencil-stroke` (`tools/eidovra-e2e/scenarios/ase/pencil-stroke.yaml`)

```noema
record SCN-ASE-0001 :: scenario{
    title: "Draw a freehand pencil stroke in a palette colour",
    covers: [cap:ase.part-a.pencil],
    start: Fresh,
    env: { screen: size(1920, 1080), theme: Dark, os: Windows, seed: 102, locale: "en" },
    steps: [
        Do(Click("tools/tool[label='Pencil']", Primary, [])),
        Do(Click("palette/swatch[value='#333333']", Primary, [])),
        Expect("tool-and-ink", [
            Element("tools/tool[label='Pencil']", [State(selected)], [cap:ase.part-a.pencil]),
            Element("palette/swatch[value='#333333']", [State(selected)], [cap:ase.part-a.pencil]) ]),
        Do(Stroke("canvas", [(4, 4), (8, 6), (12, 6), (16, 10)], Primary, [])),
        Expect("stroke", [
            Pixels("canvas", rect(0, 0, 64, 64), [
                set([px(4, 4, "333333ff"), px(16, 10, "333333ff")]),
                connected((4, 4), (16, 10)),
                within([(4, 4), (8, 6), (12, 6), (16, 10)], 2),
                colours(["333333ff"]) ], [cap:ase.part-a.pencil]) ]) ],
    picks: [],
    inert: [],
    status: Active }.
```

What changed from the YAML:
- `ui:107` and `ui:21003` became the pencil button and "the dark grey swatch", the colour a person sees.  Muting the
  swatch shows the click matters only if the default foreground is not `#333333`; the YAML's `wrong-swatch` mutant
  (another swatch must give another ink) shows that *which* swatch matters, so it stays as a value mutant (7.2).
- If the pencil is already the current tool at start, muting `tools/tool[label='Pencil']` changes nothing and the run
  reports `scenario.inert-step`.  The author then either lists it in `inert` (the click states the person's intent and
  costs nothing) or starts from another tool so the click is observable.  The YAML never checked this.
- `status: Active` is carried from the YAML, which ran; the conversion itself must run before it stays `Active`.
- The new `tool-and-ink` expectation observes the selection on screen.  Before, only its consequence on the canvas
  showed it.

### 9.2 Converted: `layer-hierarchy-panel` (`scenarios/ui/layer-hierarchy-panel.yaml`)

```noema
record SCN-UI-0001 :: scenario{
    title: "Add a layer, lock the first layer, duplicate the selected layer",
    covers: [cap:ui.panel.layer-hierarchy, CLM-pilot-1204, CLM-pilot-1208, CLM-pilot-1210],
    start: Fresh,
    env: { screen: size(1920, 1080), theme: Dark, os: Windows, seed: 132, locale: "en" },
    steps: [
        Expect("start", [ Order("layers/layer", ["Layer 1"], []) ]),
        Do(Click("layers/add", Primary, [])),
        Expect("added", [
            Count("layers/layer", 2, [CLM-pilot-1208]),
            Order("layers/layer", ["Layer 2", "Layer 1"], [CLM-pilot-1208]),           new layer above the selection
            Element("layers/layer[label='Layer 2']", [State(selected)], [CLM-pilot-1208]) ]),
        Do(Click("layers/layer[label='Layer 1']/lock", Primary, [])),
        Expect("locked", [
            Element("layers/layer[label='Layer 1']/lock", [State(checked), Label("Unlock Layer 1")], [CLM-pilot-1204]),
            Element("layers/layer[label='Layer 2']/lock", [NotState(checked)], [CLM-pilot-1204]) ]),
        Do(Click("layers/duplicate", Primary, [])),
        Expect("duplicated", [
            Count("layers/layer", 3, [CLM-pilot-1210]),
            Order("layers/layer", ["Layer 2 Copy", "Layer 2", "Layer 1"], [CLM-pilot-1210]),
            TextIn("layers", "3 layers", [CLM-pilot-1210]) ]) ],
    picks: [], inert: [], status: Unrun }.
```

What changed from the YAML:
- `exists: 30002`, which was true of whatever stood in row 3, became counts, orders and labels a person can read.
- The lock observation names the row by its layer, and checks that the other row did not lock.
- `"Layer 2 Copy"` is the duplicate name the reference application gives.  It is written from the claim and from
  pixel editor (C5), and is `Unrun` until seen.
- The YAML's four mutants are now automatic: muting `layers/add`, `.../lock` and `layers/duplicate` must each fail the
  expectation that proves its claim.
- `CLM-pilot-N` stands for the claim record of pilot line N until WG-6946 assigns ids.
- The three pilot claims state their results as commands (`cmd:layer.create creates a new layer above the selection`,
  `cmd:layer.set_properties is sent with locked`, `cmd:layer.duplicate is sent`).  The observations above are the
  user-visible restatement; the claims must be restated the same way before this scenario can cover them (section 2).
- The lock button is drawn disabled in the current view (`layer-hierarchy.md`, WG-6872: its command has no route yet).
  The `locked` expectation therefore fails today, which is the correct verdict: the scenario stays `Unrun` and the claim
  planned until WG-6872 lands.  Disabled controls resolve (addressing 6.1), so the click is still made.
- `"Layer 2 Copy"` should carry `basis: FromReference(..)` with the capture from the reference application, since the
  claim does not state the name.

### 9.3 Converted: `journey-png-flat` (two processes, a file on disk)

```noema
record SCN-JNY-0001 :: scenario{
    title: "Draw a filled rectangle, export a flat PNG, start again, import it, erase, export again",
    covers: [cap:journey.png-flat],
    start: Fresh,
    env: { screen: size(1920, 1080), theme: Dark, os: Windows, seed: 203, locale: "en" },
    steps: [
        Do(Click("tools/tool[label='Filled Rectangle']", Primary, [])),
        Do(Click("palette/swatch[value='#333333']", Primary, [])),
        Do(Stroke("canvas", [(6, 5), (22, 17)], Primary, [])),
        Do(Menu("menu:file/item:export-as")),
        Expect("exported", [
            File("flat.png", Decoded(png, [ Size(64, 64),
                 Pixels(0, 0, rect(0, 0, 64, 64), [exactly(rect_filled, (6, 5), (22, 17), "333333ff")]) ]), [cap:journey.png-flat]) ]),
        Do(Menu("menu:file/item:quit")),
        Expect("quit", [ Window(Exited(0), [cap:journey.png-flat]) ]),
        Do(Reopen),
        Do(Menu("menu:file/item:import-sprite")),
        Do(Click("tools/tool[label='Eraser']", Primary, [])),
        Do(Stroke("canvas", [(9, 11), (15, 11)], Primary, [])),
        Expect("imported-then-erased", [
            Pixels("canvas", rect(0, 0, 64, 64), [set([px(6, 5, "333333ff"), px(22, 17, "333333ff")]),
                                                    transparent([(9, 11), (15, 11)])], [cap:journey.png-flat]) ]),
        Do(Menu("menu:file/item:export-as")),
        Expect("re-exported", [
            File("flat.png", Decoded(png, [ Pixels(0, 0, rect(0, 0, 64, 64),
                 [transparent([(9, 11), (12, 11), (15, 11)]), set([px(6, 5, "333333ff"), px(22, 17, "333333ff")])]) ]), [cap:journey.png-flat]) ]) ],
    picks: [pick("flat.png"), pick("flat.png"), pick("flat.png")],
    inert: [], status: Unrun }.
```

What changed from the YAML:
- `phases` became one step list with `Reopen`.
- Quitting is a user action whose outcome (`Exited(0)`) is observed.
- The menu ids 1018, 1022 and 1006 became menu paths.
- `key U` was dropped: the tool is chosen by its button.
- The YAML's waits of 400 ms after an export or import were removed: an `Expect` settles first (section 3), and the
  step after an import resolves against a settled frame because each action waits for the frame that shows the last
  one (the intent runner's `sync`).  A fixed wait made the verdict depend on how fast the machine finished the job.

### 9.4 New, from pilot claims: layer-row click, Ctrl-click, Shift-click

Claims: pilot lines 1219, 1220 and 1221 (`spec/frontend/panels/layer-hierarchy.md` line 64; criteria AC-UI-2687.1 to
.3, whose `test` blocks are symbolic today).  The defect of WG-6947 was exactly this: the sentence existed, the row did
nothing.

A setup scenario gives four named layers through the interface:

```noema
record SCN-UI-0101 :: scenario{
    title: "Four layers named A to D, top to bottom",
    covers: [],
    start: Fresh,
    env: { screen: size(1920, 1080), theme: Dark, os: Windows, seed: 11, locale: "en" },
    steps: [
        Do(DoubleClick("layers/layer[label='Layer 1']/name", [])), Do(Key(chord(Mod, A))), Do(Type("D")), Do(Key(chord(Enter))),
        Do(Click("layers/add", Primary, [])),
        Do(DoubleClick("layers/layer[selected]/name", [])), Do(Key(chord(Mod, A))), Do(Type("C")), Do(Key(chord(Enter))),
        Do(Click("layers/add", Primary, [])),
        Do(DoubleClick("layers/layer[selected]/name", [])), Do(Key(chord(Mod, A))), Do(Type("B")), Do(Key(chord(Enter))),
        Do(Click("layers/add", Primary, [])),
        Do(DoubleClick("layers/layer[selected]/name", [])), Do(Key(chord(Mod, A))), Do(Type("A")), Do(Key(chord(Enter))),
        Expect("named", [ Order("layers/layer", ["A", "B", "C", "D"], []) ]) ],
    picks: [], inert: [], status: Unrun }.
```

```noema
record SCN-UI-0102 :: scenario{
    title: "A row click selects one layer, Ctrl-click toggles a row, Shift-click selects a range in display order",
    covers: [AC-UI-2687.1, AC-UI-2687.2, AC-UI-2687.3],
    start: After(SCN-UI-0101),
    env: { screen: size(1920, 1080), theme: Dark, os: Windows, seed: 12, locale: "en" },
    steps: [
        Do(Click("layers/layer[label='C']", Primary, [])),
        Expect("plain", [
            Count("layers/layer[selected]", 1, [AC-UI-2687.1]),
            Element("layers/layer[label='C']", [State(selected)], [AC-UI-2687.1]) ]),
        Do(Click("tools/tool[label='Pencil']", Primary, [])),
        Do(Click("palette/swatch[value='#333333']", Primary, [])),
        Do(CanvasClick("canvas", (2, 2), Primary, [])),
        Do(Menu("menu:file/item:save-as")),
        Expect("stroke-went-to-c", [
            File("rows.pixel-editor", Decoded(pixel-editor, [
                 Pixels(0, "C", rect(2, 2, 1, 1), [set([px(2, 2, "333333ff")])]),
                 Pixels(0, "A", rect(0, 0, 64, 64), [empty]),
                 Pixels(0, "B", rect(0, 0, 64, 64), [empty]),
                 Pixels(0, "D", rect(0, 0, 64, 64), [empty]) ]), [AC-UI-2687.1]) ]),
        Do(Click("layers/layer[label='A']", Primary, [])),
        Expect("plain-again", [
            Count("layers/layer[selected]", 1, [AC-UI-2687.1]),
            Element("layers/layer[label='C']", [NotState(selected)], [AC-UI-2687.1]) ]),
        Do(Click("layers/layer[label='B']", Primary, [Ctrl])),
        Expect("ctrl-on", [
            Element("layers/layer[label='A']", [State(selected)], [AC-UI-2687.2]),
            Element("layers/layer[label='B']", [State(selected)], [AC-UI-2687.2]),
            Count("layers/layer[selected]", 2, [AC-UI-2687.2]) ]),
        Do(Click("layers/layer[label='B']", Primary, [Ctrl])),
        Expect("ctrl-off", [
            Element("layers/layer[label='B']", [NotState(selected)], [AC-UI-2687.2]),
            Element("layers/layer[label='A']", [State(selected)], [AC-UI-2687.2]) ]),
        Do(Click("layers/layer[label='A']", Primary, [])),             makes A the anchor, as the claim's "with layer A the anchor" requires
        Do(Click("layers/layer[label='C']", Primary, [Shift])),
        Expect("range", [
            Order("layers/layer[selected]", ["A", "B", "C"], [AC-UI-2687.3]),
            Element("layers/layer[label='D']", [NotState(selected)], [AC-UI-2687.3]) ]) ],
    picks: [pick("rows.pixel-editor")], inert: [], status: Unrun }.
```

Notes:
- The rows are named by label: "the row called B" is what the claim says.
- The Shift-click range ("A", "B", "C" in display order) is a literal from the claim, not computed from the layer
  stack's order function (C1).
- Under the old ids the same steps would have read `click ui:34002 ctrl`.
- Muting `layers/layer[label='B']` fails `ctrl-on`, so the scenario is not vacuous.  With the WG-6947 defect (rows that
  send nothing), every expectation after `plain` fails.
- An earlier draft Shift-clicked C straight after the second Ctrl-click and expected A to C.  Which layer is the anchor
  after a Ctrl-click that deselects B is not stated by the claim (it could be B), so that literal did not come from the
  claim.  A plain click on A now sets the anchor the criterion names.
- `stroke-went-to-c` observes the consequence AC-UI-2687.1 states ("the next stroke on the canvas adds pixels to L and
  to no other layer"), on disk and per layer (C9).  The `selected` flags alone are the view's drawing of the selection
  and could disagree with the layer the stroke edits.

### 9.5 New, from a pilot claim: rename by double-click and by F2

Claim: pilot line 1205 (`layer-hierarchy.md` line 40, criterion AC-UI-326.3): "the name is double-clicked or F2 is
pressed on it, the layer is renamed".

```noema
record SCN-UI-0103 :: scenario{
    title: "Rename a layer by double-clicking its name, and another by F2",
    covers: [AC-UI-326.3],
    start: After(SCN-UI-0101),
    env: { screen: size(1920, 1080), theme: Light, os: Windows, seed: 13, locale: "en" },
    steps: [
        Do(DoubleClick("layers/layer[label='B']/name", [])),
        Expect("editing", [ Element("layers/layer[label='B']/name", [Role(field), State(focused), Value("B")], [AC-UI-326.3]) ]),
        Do(Key(chord(Mod, A))), Do(Type("Ink")), Do(Key(chord(Enter))),
        Expect("renamed-by-double-click", [ Order("layers/layer", ["A", "Ink", "C", "D"], [AC-UI-326.3]) ]),
        Do(Click("layers/layer[label='D']", Primary, [])),
        Do(Key(chord(F2))),
        Do(Key(chord(Mod, A))), Do(Type("Paper")), Do(Key(chord(Enter))),
        Expect("renamed-by-f2", [ Order("layers/layer", ["A", "Ink", "C", "Paper"], [AC-UI-326.3]) ]),
        Do(Key(chord(Mod, Z))),
        Expect("undone", [ Order("layers/layer", ["A", "Ink", "C", "D"], []) ]) ],
    picks: [], inert: [], status: Unrun }.
```

Notes:
- The light theme is deliberate: addresses must not depend on the theme (addressing 5.3), and the same selectors as in
  the dark-theme scenarios must resolve.  The theme is Eidovra's own setting, so the runner reaches it through the
  setting's control before the prefix runs (section 5).
- The undo observation proves nothing for AC-UI-326.3, which says nothing about undo; it is a guard (`proves: []`).  An
  earlier draft tagged it with the criterion, which would have let an undo defect be reported as a rename defect.
- Today the rename gesture is a double click on the row (`Click` with count 2, app-runtime C15), and rename is a gap
  (route L2, WG-6880).  The `name` field the examples select is a proposal of the view migration: the node that becomes
  editable once the rename starts.
- `F2` is a `Key` step: muting cannot remove it, so the runner deletes it (7.2), and `renamed-by-f2` must then fail.
- AC-UI-326.3 as written today is a mechanism criterion: "each send one `cmd:layer.set_properties` whose payload names
  only `name`".  This scenario observes the user-visible half (the layer is renamed); the payload half is mechanism and
  stays a mechanism check.  The criterion must be split before this scenario covers it (section 2, owner question 6).

### 9.6 New, from a pilot claim: session settings are not written into the document

Claim: pilot line 2 (`spec/editor/pixel-editor/colour.md` line 3, claim 2, AC-ASE-1800.1): "a session colour or tool
setting is changed, then the document is saved and reopened: nothing about it is written into the document, and the
change is not on the undo stack".

```noema
record SCN-ASE-0102 :: scenario{
    title: "Changing the foreground colour neither dirties the document nor reaches the saved file",
    covers: [AC-ASE-1800.1],
    start: Fresh,
    env: { screen: size(1920, 1080), theme: Dark, os: Windows, seed: 14, locale: "en" },
    steps: [
        Do(Menu("menu:file/item:save-as")),
        Expect("saved", [ File("plain.eidovra", Exists, [AC-ASE-1800.1]),
                          Window(Title("plain.eidovra - Eidovra"), [AC-ASE-1800.1]) ]),
        Do(Click("palette/swatch[value='#ff0000']", Primary, [])),
        Expect("colour-set", [
            Element("colour/foreground", [Value("#FF0000")], [AC-ASE-1800.1]),
            Window(Title("plain.eidovra - Eidovra"), [AC-ASE-1800.1]),          no unsaved-changes mark
            Element("menu:edit/item:undo", [NotState(enabled)], [AC-ASE-1800.1]) ]),
        Do(Key(chord(Mod, S))),
        Expect("saved-again", [ File("plain.eidovra", Unchanged(since: "saved"), [AC-ASE-1800.1]) ]),
        Do(Close),
        Do(Reopen),
        Do(Menu("menu:file/item:open")),
        Expect("reopened", [ Element("colour/foreground", [Value("#000000")], [AC-ASE-1800.1]) ]) ],
    picks: [pick("plain.eidovra"), pick("plain.eidovra")],
    inert: [], status: Unrun }.
```

Notes:
- The document's bytes are the disk observable, and the title and the undo entry are the screen observables.  No
  observation reads the session state or the envelope stream; those are mechanism.
- `Value("#000000")` after reopen is wrong if foreground colour is a persisted preference (PER and UI own preferences,
  pilot line 3).  It is `Unrun` until the author checks the claim against the preference rule.  If the colour persists
  as a preference, the reopen observation becomes "the colour is still red, and the file is unchanged", which is still
  literal.
- The claim is negative ("nothing is written", "not on the undo stack"): `Unchanged`, the unchanged title and the
  disabled undo entry pass whether or not the colour changed.  `colour-set`'s `Value("#FF0000")` is what shows the
  action took effect, and muting the swatch kills the scenario through it; without it the scenario would be vacuous
  (7.2, negative claims).
- An earlier draft had `NotState(enabled)` on the colour well after reopening, a placeholder with no basis in the claim;
  removed.
- AC-ASE-1800.1 names three changes (foreground colour, background colour, the Pencil size) and three results (equal
  bytes, no setting in the reopened document, no undo entry).  This scenario makes one of the three changes, so it covers
  the criterion only in part, and partial coverage is not coverage (section 2).  The full scenario adds the background
  colour and the Pencil size before `Mod+S`.  The criterion's `Verification` is `integration`, which is not a behaviour
  marker, so the landing rule does not ask for this scenario today; the claim of pilot line 2 is the behaviour claim.

## 10. What the pilot's tools become

| Today | After |
|---|---|
| `tools/eidovra-e2e/scenarios/**/*.yaml` | scenario records in the spec (store); the YAML reader is kept until the last file is converted, then deleted |
| `needs: [ui:...]` | gone: selectors are checked against the address schema |
| hand-written `mutants` with `no-gesture` | muting and step deletion (7.2); `mutants` only for value edits |
| `because:` prose on each check | `basis` on each `Expect` (section 3) |
| `[checks: ..., ui-scenario#check]` tags (`prose_rule.py`) | `covers` and `proves` references, checked by the reader |
| `routes.py` id expressions (`34000 + R`) | address patterns (`layers/layer`, which matches every key), checked against the dumps |
| `interactions.py` (`[route: R1]` tags tying sentences to id expressions) | the landing rule of section 2: a behaviour or interaction claim needs a scenario, which checks the route by running it |
| `known-gaps.yaml` | `status: Gap(WG-n)` on the record |
| `test` blocks of kind `ui_interaction` | converted to scenario records (the AC keeps its criterion text; its `test` block is removed) |

## 11. Generated input sequences (WG-6970)

WG-6970 generates input sequences from the application's declared input model.  What this format gives it:
- **One action type.**  A generated sequence is a value of `array(step)` with `Do` steps only, so it is stored, run and
  replayed by the same runner, and a failing one is minimised by deleting steps (the same machinery as 7.2).
- **Targets from the frame.**  The generator picks each target from the settled dump of the frame on screen (addressing
  8.4): a node, its role's inputs, its `hit` area.  It writes the target as a selector by role, label and position
  (never a numeric key, C8), so a generated sequence that becomes a scenario is already in user terms.
- **Oracles without the definitions.**  A generated sequence has no literal expectations (nobody wrote them before
  seeing the result, C5).  What it can check without the application's definitions: no fault line in any dump, no
  `refused:` frame, the replay is byte-identical, every enabled interactive node resolves and is reachable, the
  window-size check of addressing 5.3 at each snapshot, and no file outside the run directory.  These are generic
  properties, not behaviour claims, so a generated run covers no claim.
- **Promotion.**  A generated sequence that shows an interesting behaviour becomes a scenario when a person writes its
  expectations from a claim or the reference application, with `status: Unrun`, and C5 applies as to any scenario.

What it still needs from addressing: a declared key-binding table (addressing Q12), since std.app delivers keys to the
program and a dump-only generator cannot otherwise find F2 or a tool key; and a drop event for drags between nodes
(addressing 8.4).

## 12. Owner questions

1. **Where scenario records live.**
   - (a) In the spec store as `record SCN-..` (WG-6946 typed records).  Until cut-over, as `scenario` blocks in the
     spec markdown, read by the runner.
   - (b) YAML files beside the runner, as today.
   **Recommendation: (a).**  The landing rule needs typed references from claims to scenarios, and the no-free-prose
   rule needs scenarios inside the spec.
2. **One scenario per claim, or several claims per scenario.**  The examples cover several claims each, with
   per-observation `proves`.  **Recommendation:** allow several.  Muting and per-observation `proves` keep each claim
   separately falsifiable.
3. **`After` prefixes re-check their expectations.**  **Recommendation: yes.**  A broken prefix is reported against its
   own scenario, which keeps failures local.
4. **The accessible name of a layer row.**  Two things disagree with label selectors.  AC-UI-2688.2 puts blend and
   opacity in the row's name; and the view (on branch `wg-6874`) labels the row `Select layer <name>`, which matches
   neither the criterion nor a selector `[label='B']`.  Addressing section 9 puts blend and opacity in the value.
   **Recommendation:** the row's label is exactly the layer's name; blend and opacity go to the value; AC-UI-2688.2 is
   changed to say so.  The alternative, selecting rows by `[label^='Select layer B']`, would put an implementation's
   phrase into every scenario.
5. **Refuse now, or ratchet.**  WG-6969's acceptance criterion says landing refuses a behaviour or interaction claim whose
   only check is a rule or mechanism check.  This design refuses new ones at once and ratchets the existing ones (two
   counts that may only fall), since refusing every existing claim at once would stop every landing until every claim
   has an `Active` scenario.  **Recommendation:** the ratchet, with the owner's acceptance that the criterion is read as
   "refuses any new one, and the existing count may only fall".  Silently reading it that way would weaken it.
6. **Claims stated as commands.**  Many `e2e`-tier pilot claims and criteria state their result as a command sent
   (pilot lines 1204, 1208, 1210; AC-UI-326.3).  **Recommendation:** restate each in user-visible terms as part of
   writing its scenario, and keep the command half as a mechanism claim only where something depends on it.  The
   alternative, letting a scenario observe commands in the transcript, makes the behaviour layer read the very
   definitions the application is generated from.
7. **Clicks that change nothing.**  Muting a target whose click has no visible effect (the default tool clicked again) is
   refused as `scenario.inert-step` unless listed in `inert`.  **Recommendation:** keep the refusal with the `inert` list
   shown at review.  The alternative, accepting inert steps silently, lets a scenario carry steps that prove nothing.
8. **The theme of a scenario.**  `env.theme` is reached through Eidovra's own setting (section 5), since the platform's
   theme event does not change Eidovra's theme.  **Recommendation:** yes; the runner's configuration names the setting's
   control.  If Eidovra should follow the system theme, that is a product claim with its own scenario.


## 13. What implementation touches, by dependency

1. Noema addressing (WG-6968), steps 1 to 4 of its section 11: dump v2, `@selector` intents, `snapshot`, trace format 3.
2. Host additions for this runner: `--mute SELECTOR` (addressing 6.5), the `close` intent and a close-request event in
   std.app, the `press`, `release` and `drag +dx,+dy` intent forms, settled `snapshot`, `--snapshots DIR`, `--pick`
   repeated (WG-6851 journey needs), and settings storage inside the run directory.
3. Eidovra's view migration to names, scopes and keys (addressing section 11 steps 2 and 3).
4. The library types of section 3, as `type` declarations.  Until WG-6946 cut-over, the reader is a `scenario`-block
   parser in `tools/specval.py`.
5. Runner front end (`tools/eidovra-e2e/e2e.py`): record to intent compiler, observation evaluator, muting loop,
   the application-mutant self-test.
6. Landing rules: `scenario.unknown-address`, `scenario.internal-key`, `scenario.vacuous`, `scenario.inert-step`,
   `scenario.ambiguous`, the C2, C4 and C8 checks, the review listings (class changes, `covers` beside criterion text,
   changed literals), and the two behaviour-coverage ratchets.  These replace `interactions.py` and the `scenario#check` part of `prose_rule.py`.
7. Conversion of the 22 YAML scenarios, then of the `ui_interaction` test blocks, area by area.

## Review log (adversarial review)

Each finding, most important first, with what changed.

1. **`Unrun` scenarios counted as coverage.**  The landing rule accepted any scenario that names a claim, and every
   example is `Unrun`, so a claim could pass with a scenario that never ran.  Changed: covering needs `Active`; `Unrun`
   and `Gap` make a claim planned; two ratchets (section 2).
2. **Many behaviour claims are stated as commands.**  The pilot claims of the layer panel (lines 1204, 1208, 1210) and
   AC-UI-326.3 state their result as a command sent.  A scenario cannot observe that without reading the definitions
   the application is generated from, so covering them by on-screen observations silently changed what they claim.
   Changed: section 2 requires a user-term restatement first, landing lists such claims, notes on 9.2 and 9.5, owner
   question 6.
3. **The muting rule was unsound in both directions.**  Dropping platform presses also changed egui's own state; a
   click with no visible effect (the pencil when it is already the current tool) would have been refused as vacuous;
   keys and typed text, which carry rename and shortcut claims, could not be muted at all; a muted click that made a
   later selector absent had no verdict; negative claims passed under muting by construction.  Changed: 7.2 mutes the
   program's events (addressing 6.5), distinguishes killed, killed-by-reach, vacuous and inert, deletes address-less
   steps, requires a took-effect observation for negative claims, keeps value mutants where the choice matters, and
   replaces `essential` with an `inert` list shown at review.
4. **Expectations raced jobs.**  `Wait(400)` before reading an exported file made the verdict depend on how fast the
   machine finished a job (job ends are machine-timed, Noema app-runtime 8.2), while 7.3 claimed determinism from the
   seed.  Changed: every `Expect` settles first (addressing 7.3), waits removed from 9.3, `Wait` restricted to
   time-dependent behaviour, 7.3 rewritten with a flaky-verdict finding.
5. **Scenario 9.4's Shift-click range was not derivable from the claim.**  After a Ctrl-click that deselects B, the
   anchor may be B, and the claim does not say; the expected A to C came from an assumption.  Changed: a plain click on
   A sets the anchor the criterion names.
6. **Flags were observed instead of consequences.**  AC-UI-2687.1 states that the next stroke edits the selected layer
   and no other; the scenario checked only the view's `selected` flags, which the view draws and which can disagree with
   the edited layer.  Changed: rule C9, and 9.4 strokes and checks per-layer pixels in the saved file.
7. **Numeric keys would tie scenarios to internal ids.**  Selectors like `layers/layer#12` name the application's own
   numbering.  Changed: `scenario.internal-key` and rule C8; examples use labels and values.
8. **The examples assumed names and labels the view cannot have.**  The tool strip is tabulated over slots, so under
   literal names its buttons share one name (`tools/tool[label='Pencil']`, not `tools/pencil`); the row label is
   `Select layer <name>` today, and the name text is cut to width and decorated.  Changed: section 9 preamble, examples,
   owner question 4 sharpened with the view's actual label.
9. **Count, order and absence on partial lists.**  The layer panel builds only the rows that fit, so `Count` and
   `Absent` would report on the visible window as if it were the list.  Changed: 6.1 uses `resolve_all`, refuses
   observations on a windowed list (`scenario.partial-list`), checks tree order against drawn order, and treats a
   faulted scope as an error.
10. **Scenario 9.2 cannot pass today.**  The lock button is drawn disabled (WG-6872).  Noted; the scenario stays `Unrun`.
11. **Partial coverage.**  9.6 covers AC-ASE-1800.1 with one of its three changes.  Changed: section 2 states that
    partial coverage is not coverage and lists `covers` beside the criterion for review; 9.6 note.
12. **Undo observation tagged with the rename criterion.**  AC-UI-326.3 says nothing about undo.  Changed to a guard
    with no `proves`.
13. **The `because` of each check was lost.**  The YAML's `because` tied each expected value to its source; the record
    had nothing, so C5 could not be checked.  Changed: `basis` on each `Expect` (claim, reference capture, oracle).
14. **Missing inputs and environment.**  No platform in `env` although `Mod` depends on it; no `Kill` for the
    crash-recovery journey that `e2e.md` allows; `Press` took a bare canvas point; no drag by an offset (sliders);
    `Hover` had no intent; `Theme` sent the system theme, which Eidovra ignores; `Close` relied on a close-request event
    std.app does not have.  Changed: `env.os`, `Kill`, `DragBy`, `Press`/`Release` on a selector, intent rows, notes on
    `Theme` and `Close`, owner question 8.
15. **Prefix environment and restarts were undefined.**  Changed: section 4 says whose `env` a prefix runs under, that
    `Relaunched` appends a `Close`, and that settings storage must be in the run directory.
16. **Grammar errors carried from addressing.**  `layers/layer#*` is not in the selector grammar.  Changed to
    `layers/layer`, which matches every key.
17. **`scenario.unknown-address` overclaimed.**  The build gives the set of names, not paths.  Changed: section 3.
18. **The ratchet weakens the acceptance criterion.**  Added owner question 5 rather than reading "refuses" as
    "ratchets" silently.  Reclassifying a claim to escape the rule is listed for review.
19. **Generator (WG-6970).**  The document did not say how a generated sequence fits the format or what it can check
    without circular oracles.  Added section 11.
20. **Placeholders.**  `NotState(enabled)` on the colour well was a placeholder with no basis; removed.  9.1's
    `status: Active` carried from the YAML is noted as needing a run after conversion.
