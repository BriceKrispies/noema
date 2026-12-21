# The application runtime: layout, partial view, retained surfaces, totality, containment, jobs, frame checks (WG-6874)

Status: design, approved by the owner 2026-12-13 (section 13a); implementation in progress on branch `wg-6874`.  Scope: `std.app` and `std.ui`
(`Noema/Lib/Stdlib/Ui.lean`), the application emission (`NoemaTests/AppEmit.lean`, `codegen/Codegen/Kernel.lean`,
`codegen/Codegen/Rust.lean`, `codegen/Codegen/App.lean`, `codegen/Codegen/HostEgui.lean`) and the egui host
(`runtime/noema-host-egui`).  General for every Noema application; nothing in it names Eidovra.  Section 13 lists the
one-way choices that need the owner's decision before implementation.

Inputs: WG-6865 (live resize: `view` took 58-129 ms per size step, 90 % of it constants recomputed and allocating
integers, `docs/design/emitted-constants-and-small-ints.md`); WG-6867 (drawing: the whole view rebuilt per pointer
sample, a stroke pipeline quadratic in the stroke length because every use of an array copied it and every sample
appended to an array, a stack overflow; branch `wg-6867`, `docs/design/rust-target.md` "Calls of several arguments" and
"Moves at last use", Eidovra `tools/eidovra-spec/research-WG-6867.md`); WG-6863 (selecting a tool ended the process
with exit 10 through a reachable `unreachable`); WG-6872 (clicks with no route); `docs/design/app-wheel-key-events.md`;
`docs/design/input-injection.md`; Eidovra `spec/architecture/runtime.md`, `effects-jobs.md`,
`incremental-computation.md` section 5.1, `frontend/application-shell/view-models.md`, `frontend/viewport/state.md`,
`performance/input-to-photon.md` and `techniques-incremental.md`.

## 1. What is wrong today

An application is `init`, `step(state, now, event) -> (state, commands)` and `view(state, w, h) -> Frame`
(`Noema/Lib/Stdlib/Ui.lean`).  The frame is a flat list of absolutely positioned nodes; the program computes every
rectangle from `w` and `h`.  The host (`src/host.rs`) calls `step` for each event and `view` once per frame whenever a
step ran or the size changed (`Host::view_timed`, keyed by a revision and the size), converts the whole emitted tree into
its model (`src/app/mod.rs`, `frame`), validates the whole frame, and draws it with egui (`src/ui.rs`).  A canvas is a
node that carries its whole pixel array every time it is drawn (`Canvas(.., pixels, revision, damage, ..)`, WG-6837).
A `fail` in emitted code prints an outcome line and calls `std::process::exit(10)` (`app/nm_rt`, `__nm_fail`); a Rust
panic or a stack overflow ends the process too.  Everything runs on the UI thread.

Five design flaws follow, each one seen in Eidovra:

| Flaw | Consequence |
|---|---|
| F1. Layout is content: `view` takes the window size | every size step of a resize re-runs the whole view (WG-6865) |
| F2. The view is one value with no reuse below the root | one pointer sample rebuilds, converts and validates every node (WG-6867) |
| F3. Canvas pixels travel through `view` | a sample copies the composite in the state, in the frame and in the bridge (`pixels.to_vec()`) |
| F4. Any failure, recursion depth or panic in program code ends the process | a tool selection ends the app (WG-6863); a long stroke overflowed the stack (WG-6867) |
| F5. Nothing can run beside the UI thread | a fill, a filter, a save or a bake holds the frame for as long as it runs |

The cures for the constant and integer costs (WG-6865) and for the copies and curried calls (WG-6867) are code
generation fixes and stay; this design is about the five flaws.

## 2. What is borrowed, and from where

| Source | What it does | What this design takes |
|---|---|---|
| Flutter's rendering pipeline (docs.flutter.dev, "Flutter architectural overview", sections "Rendering and layout"; `RenderObject` relayout boundaries and `RepaintBoundary` in api.flutter.dev) | build, layout and paint are separate passes; "constraints go down, sizes go up, the parent sets the position"; a subtree whose constraints did not change is not laid out again | section 4: `view` builds content only; the host lays it out from the window size; layout results are reused per subtree and constraints |
| Elm `Html.Lazy` (package.elm-lang.org/packages/elm/html, `Html.Lazy.lazy : (a -> Html msg) -> a -> Html msg`; guide.elm-lang.org "Optimization") | a view function wrapped in `lazy` is skipped when the function and its arguments are the same as last time | section 5: `std.ui.lazy` |
| React (react.dev, `memo` and "Preserving and Resetting State"; "Catching rendering errors with an error boundary") | memoised components skip re-render on equal props; keys give identity across reorders; an error boundary replaces a failed subtree with a fallback | section 5 (equality and keys) and section 7.3 (a failed lazy subtree is replaced, the rest of the view is drawn) |
| Druid's `Data` trait and Xilem (Raph Levien, "Xilem: an architecture for UI in Rust", raphlinus.github.io, 2022) | a cheap `same` that compares shared pointers first; a view tree of plain values diffed against the previous one; memoisation by data equality | section 5: identity first, structural equality second |
| egui (docs.rs/egui, "Immediate mode"; egui README) | the whole UI is described every frame and painted every frame; painting a few thousand shapes is cheap; textures can be patched (`TextureHandle::set_partial`, `ImageDelta.pos`) | egui stays the drawing layer, fed an already laid out list of nodes, as today; surfaces use partial texture updates |
| Krita, GIMP, Pixelorama (Eidovra `tools/eidovra-spec/research-WG-6867.md`, with its source links) | the stroke in progress is drawn into a working image and the screen updated by dirty region; one undo entry per stroke; Krita keeps 64 x 64 tiles and uploads changed tiles with `glTexSubImage2D`; Krita runs stroke work as jobs on worker threads | section 6: retained surfaces updated by damage patches, tiled; in-progress strokes as patches of the segment; section 8: heavy work as jobs |
| Eidovra `effects-jobs.md` section 3.3 (rules P1 to P3), section 3.4 (R6, base revision) | a job is a pure state machine stepped by a worker; the state between steps is a value; progress is the last step's; a result is committed only if the base it was computed from is still current | section 8: the job export is a stepper; cancellation between steps; the stale-result rule is the application's, with the runtime's help |
| Total functional languages (Lean and Agda structural recursion; Lee, Jones and Ben-Amram, "The size-change principle for program termination", POPL 2001) | recursion is admitted when it decreases; everything else is refused | section 7.1: a narrower, syntactic rule (tail calls become loops; other recursion needs a declared depth bound, checked at run time); size-change analysis is a possible later refinement, not a dependency |

## 3. The new application interface

### 3.1 Exports

| Export | Type | Runs on | Required |
|---|---|---|---|
| `init` | `S` | program thread | yes |
| `step` | `S -> u64 -> std.app.Event -> std.app.Out(S, K)` | program thread | yes (no for a view-only app) |
| `view` | `S -> std.ui.Frame` | program thread | yes |
| `job` | `K -> std.app.JobStep(K, O)` | worker threads | only when `step` starts jobs |
| `done` | `S -> u64 -> std.app.JobEnd(O) -> std.app.Out(S, K)` | program thread | only with `job` |

`S` is the application's state, `K` its job state, `O` its job output, all chosen by the application (an application
with no jobs uses `unit` for `K` and `O` and has neither `job` nor `done`).  `view` no longer takes a size (section 4).
The program thread is the UI thread (section 9.1 says why a separate thread is not needed).

### 3.2 New and changed standard types

```text
std.app.Out(S, K)     = Mk(state: S, commands: array(std.app.Command), jobs: array(std.app.JobOp(K)))
std.app.JobOp(K)      = Start(id: u64, label: str, input: K) | Cancel(id: u64)
std.app.JobStep(K, O) = Continue(state: K, done: u64, total: u64) | Done(output: O) | Failed(code: str)
std.app.JobEnd(O)     = Finished(id: u64, output: O) | JobFailed(id: u64, def: str, message: str) | Cancelled(id: u64)
std.ui.Frame          = Mk(style: Style, background: Color, root: El, title: str)      (replaces Mk(.., nodes, ..))
```

`std.app.Event` keeps every constructor and its index up to `Key`, with these changes:

| Constructor | Change |
|---|---|
| `CanvasPointer(id, x, y, down, mods)` | kept while `Canvas` exists (section 11); a `Surface` reports `SurfacePointer` instead |
| `Wheel(x, y, w, h, dx, dy, unit, mods)` | becomes `Wheel(id: u32, x: i64, y: i64, dx: i32, dy: i32, unit: u8, mods: u8, scale: u32)`: `id` is the innermost node with an id under the pointer (`0` when none), `x, y` the pointer in that node's own coordinates in thousandths (points from the node's top left; for a `Surface`, surface pixels).  `w, h` go: a program zooms about the pointer from surface coordinates alone (section 6.4), so `step` is never told a size |
| new, appended: `SurfacePointer(id: u32, x: i64, y: i64, phase: u8, buttons: u8, mods: u8, scale: u32)` | one per pointer sample on a `Surface`: `x, y` in surface pixels, thousandths, floor; `phase` `0` press, `1` move while pressed, `2` release, `3` hover (only when the node asks for hover, section 6.3); `buttons` primary 1, secondary 2, middle 4; `scale` the zoom in use (section 6.4) |
| new, appended: `JobProgress(id: u64, done: u64, total: u64)` | section 8.4 |
| new, appended: `Fault(phase: u8, job: u64, def: str, message: str)` | section 7.3: `phase` `0` step, `1` view, `2` done, `3` command; `job` is the id of the job whose `done` faulted (`2`), else `0`, so the program can clear its pending-job record.  Job ids are nonzero (a `Start` with id `0` is refused `job.duplicate-id`) |

`std.app.Command` gains, at the end, the surface operations of section 6 (`SurfaceAlloc`, `SurfacePatch`,
`SurfaceFill`, `SurfaceFree`); they are host operations of `Codegen.HostEgui.runtime` with the authority `ui.surface`,
granted by default.  `Codegen.App.kernelTy` gains `array(u32)` for the pixel parameter.

`std.ui.El`, the content tree, is section 4.1.  `std.ui.lazy` is section 5.

## 4. Layout separated from content

### 4.1 The content tree

`view` describes what is shown and how it is arranged, never where.  The arrangement is a small fixed vocabulary,
laid out by the host:

```text
std.ui.Size  = Fixed(points: i32) | Hug | Fill(weight: u16) | Part(per_mille: u16)
std.ui.Item  = Mk(size: Size, min: i32, max: i32, cross: Align, el: El)       max 0 = none
std.ui.Box   = Mk(pad_l, pad_t, pad_r, pad_b: i32, gap: i32, fill: Color, edge: Color, edge_width: f64)
std.ui.El =
    Row(Box, array(Item)) | Column(Box, array(Item))       flex along one axis
  | Stack(Box, array(Placed))                             layers; Placed = Mk(h: Align, v: Align, dx: i32, dy: i32, w: Size, h: Size, el: El)
  | Scroll(id: u32, axes: u8, El)                         the offset is the host's (as egui's scroll areas are today)
  | Responsive(array(Choice))                             Choice = Mk(min_w: i32, min_h: i32, el: El); the first that fits
  | Keyed(key: u64, El)                                   identity of host state (scroll, focus) across reorders
  | Absolute(array(std.ui.Node))                          today's nodes, positioned relative to the box (migration, section 11)
  | Paint(array(Mark))                                    lines, rectangles, text at positions relative to the box (curves, rulers)
  | Grid(Box, cols: array(Size), cells: array(El))       columns shared by every row, row-major (section 4.4)
  | Flow(Box, array(Item))                                a row that continues on the next line when full (4.4)
  | Overflow(Box, more: Label, array(Item))               a row whose items that do not fit go into a "more" menu (4.4)
  | Text(Text, h: Align, v: Align, fit: Fit) | Fill(Color) | Spacer
  | Button(..) | Field(..) | Number(..) | IconButton(..) | GlyphButton(..) | Icon(..) | GlyphIcon(..) | Hint(..)
  | MenuBar(array(Menu))
  | Surface(id: u32, label: Label, view: SurfaceView, overlay: array(Mark), tip: str, help: str)
```

The widget constructors are today's `std.ui.Node` constructors without their `Rect` (same fields, same meaning,
same events).  `Canvas` is not an `El` (section 6 replaces it); it survives only inside `Absolute` until section 11
retires it.

### 4.2 The layout pass

The host computes, from the `El` tree and the drawing area's size, the same flat list of positioned `std.ui.Node`
values the host draws today (`model::Frame.nodes`), so `src/ui.rs` keeps drawing absolute nodes and its event code is
unchanged.  The algorithm, in integer points, one pass, constraints down and sizes up (Flutter's rule):

1. A box is given a constraint `(min_w, max_w, min_h, max_h)`; the root gets exactly the drawing area (`round` of the
   size in points, as `view` is called with today).
2. `Row` and `Column`: the main-axis space is the box minus padding and `gap * (n - 1)`.  Each item's main size is
   `Fixed(n)` = `n`; `Part(p)` = `floor(space * p / 1000)`; `Hug` = the child's intrinsic size (text by the pinned
   fonts' galley, `ceil`; a widget by the style's padding and `interact_size`, as egui sizes it today); each clamped
   to `[min, max]`.  What remains is shared by the `Fill(w)` items: `floor(rest * w / Σw)` each, the leftover points one
   each to the first `Fill` items in order.  A negative rest gives every `Fill` its `min`.  Children past the end are
   clipped by the box.  On the cross axis an item takes the whole inner size when its `cross` is `Start` and its
   own size is `Fill`, else its intrinsic size clamped to the box, placed at the start, centre or end as `cross` says
   (the centre rounded down).
3. `Stack`: each `Placed` is laid out inside the box at its own size and aligned, then moved by `dx, dy`.
4. `Scroll`: the child is laid out with an unbounded main axis; the offset is host state keyed by `id`, clamped.  Scroll
   offsets decide which node is under the pointer, so they are replay state: they change only through recorded input
   (wheel, scrollbar drags, keys), with egui's scroll animation and smooth scrolling off (`animation_time` 0 and
   `scroll.animated = false`; an animation would depend on frame times, which a replay does not share), and are clamped
   by the layout result.  Host state kept by `Keyed` and `Scroll` ids (offsets, focus) is dropped when its key is absent
   from the tree of a new view evaluation; it is aged by view evaluations, never by painted frames, because a live run
   paints more frames than a replay.
5. `Responsive`: the first `Choice` with `min_w <= width` and `min_h <= height`; the last if none fits.
6. `Absolute`: each node's rectangle is moved by the box origin and clipped to the box (a `Clip` node).

Every quantity is an `i32`; the only float input is the galley size of a text, which is a function of the pinned egui
fonts (`Codegen.HostEgui.runtime.pins`) and rounded up once.  So the layout is a function of (tree, size, pixels per
point, pinned build), and a replay of the same input on the same build gives the same positions (section 5.3).

Three rules close the remaining ways layout could differ between a live run and its replay.  (a) The drawing-area size and
the pixels per point are inputs of the trace, recorded at every frame where either changed, and the replay sets them
before the layout of that frame; layout never runs before the pixels per point is known (egui's first pass can use a
provisional value, so the host skips layout and drawing until it has the real one).  (b) Pointer positions are turned into
integers once, at the host edge: the platform's float position is floored to thousandths of a point, and every
later computation (hit tests against the laid-out rectangles, node coordinates, surface coordinates, the `Fit` scale
`floor(min(w * 1000 / sw, h * 1000 / sh))`) is integer arithmetic.  (c) Hit tests respect the clip rectangles and scroll
offsets of the laid-out list: a point outside a `Scroll`'s viewport or an `Absolute` box hits nothing inside it.

### 4.3 Window size reaches only the layout

`view(state)` has no size argument, and no event carries the drawing area's size.  A resize runs: layout of the
cached `El` (section 5.2: a subtree whose constraint did not change keeps its result), then egui.  It runs no step and
no view.  What used to need the size is expressed in the tree: proportions (`Part`, `Fill`), breakpoints
(`Responsive`), centring (`Stack` alignment), and a surface's fit-to-box zoom (`SurfaceView.zoom = Fit`, section 6.3).

### 4.4 Text that fits (WG-6898)

The owner's screenshot review of 2026-12-13 found text that does not fit its box: "Symmetry X" wraps inside its chip,
the layer row reads "Layer 1100%Normal", and the context bar is clipped at the window's left edge.  The cause is one
flaw: the view places text at fixed coordinates and nothing measures it, so nothing knows that a label does not fit,
and egui quietly wraps or clips it.  The rule, as for undersized controls (WG-6861): the host never repairs a text that
does not fit; it lays out by measured size where the tree asks for it, applies the policy the node declares, and
otherwise reports the node by kind, id and label.

**Measurement.**  The host measures every text-bearing node with the pinned fonts (`Codegen.HostEgui.runtime.pins`):
the galley of the text laid out on one line (egui's `TextWrapMode::Extend`), its size rounded up to whole points once.
For a widget (`Button`, `Field`, `Number`, a tab, a menu title, a chip) the intrinsic size is that galley plus the
style's `button_padding` on each side, and at least `Style.interact_size` (the minimum of WG-6861).  Measurement is a
function of (text, font, size, pixels per point, pinned build), so the same trace measures the same on replay and the
measurements are part of the layout's determinism argument of section 4.2; they never reach the program.

**Fit policy.**  `std.ui.Fit = OneLine | Ellipsis | Wrap(max_lines: u8)`, on `El.Text` (and on `Paint` text marks):

- `OneLine` (the default; every widget label is `OneLine` and has no other policy): drawn on one line, never wrapped.
  If the galley is wider or taller than the node's content box, the host draws it clipped at the box and reports
  `text-overflow`.  A widget label that egui would have wrapped is this case: wrapping is off for labels, so "Symmetry X"
  in a narrow chip is a finding, not a two-line chip.
- `Ellipsis`: one line, cut to the longest prefix (on a character boundary) that fits with "…" appended; the full text
  becomes the node's tooltip when the node has none.  Not a finding: the program declared that the text may be cut.
  A box too short for one line is still `text-overflow`.
- `Wrap(n)`: wrapped at the content box's width (egui's `TextWrapMode::Wrap`); `text-overflow` when it needs more than
  `n` lines or more height than the box.

**The report.**  `layoutcheck` (WG-6861) gains a fourth kind, `text-overflow`, with the same naming and the same
channels as `undersized`: stderr once per node and per view evaluation, `Layout.findings` for the window and the headless
session, `expect layout` in scripts, and `tools/layout_check.py`, which fails on any finding.  The sentence names what
is needed and what was given:

```text
text-overflow: Button 21040 "Symmetry X" needs 86x24 on one line, has 70x24
text-overflow: Text "Layer 1" in a Fill column needs 52x16, has 40x16 (Wrap(1))
overflow: Button 21001 "l..." is 60x24 at (-14, 30), outside the window 1920x1080 at (0, 0)
```

The check runs on every frame the host lays out, so it covers both the laid-out `El` tree and today's absolute nodes
(`Absolute` and the current `Node` frames): for an absolute text node the content box is its rectangle, and the
policy is `OneLine`.  This is why the check can land before the content tree (section 12, step 3a).

**What the layout gives WG-6898.**  The cases of the review, in the vocabulary of 4.1:

- *Columns in a row* (the layer row): `Row(Box(gap: 4), [Item(Fixed(16), eye IconButton), Item(Fixed(16), lock
  IconButton), Item(Fill(1), Text(name, Start, Center, Ellipsis)), Item(Hug, Text(opacity, End, Center, OneLine)),
  Item(Hug, Text(blend, Start, Center, OneLine))])`.  Columns that line up across rows are a `Grid`: its column sizes
  are `Size` values and a `Hug` column is as wide as its widest cell (measured), so every row's opacity starts at the
  same x.  Text is never concatenated into one string to fake columns.
- *A chip sized to its label*: `Item(Hug, Button(...))` is the measured label plus padding, at least
  `interact_size`.  Chips of different labels have different widths; a row of chips that must be equal is a `Grid`
  with one `Hug` size for all of them (the widest).
- *A toolbar that never clips*: `Flow` continues on the next line when the next item does not fit (the context bar at
  a narrow width; WG-6861's palette swatches are the same container), and the bar's height is the lines it used;
  `Overflow` keeps one line and moves the items that do not fit, from the end, into a host-drawn "more" menu (`more`
  is its label), whose entries send the same `Click(id)` the hidden button would, so the program cannot tell where it
  was pressed.  Both are functions of measured sizes and the constraint, so they replay identically.  Nothing the
  layout places starts left of or above its box, so "clipped at the window's left edge" can only come from an
  `Absolute` node, and the `overflow` finding names it.

**Determinism.**  Fit, `Grid`, `Flow` and `Overflow` read only measured sizes and integer constraints; the ellipsis
cut is computed from the same galley widths; the "more" menu is host state keyed by the container's position in the
tree, like a `Scroll` offset (4.2 rule 4), and opens only by recorded input.  Findings are reports, never inputs of the
program, so they cannot change a replay.

## 5. Partial view recomputation

### 5.1 `std.ui.lazy`

```text
std.ui.lazy :: (A -> std.ui.El) -> A -> std.ui.El          (a kernel primitive; `lazy(f, a)` means `f(a)`)
```

`lazy(f, a)` has the meaning `f(a)`.  The emitted code keeps a cache of the results of `lazy` calls; a call whose
function and argument are *same* (section 5.3) as an entry's returns that entry's result, else it evaluates `f(a)` and
stores it.  `A` is any type; a program passes the slice of its state the subtree reads (a view model, a record of the
few fields it shows), as with Elm's `lazy` and React's `memo`.  Several arguments are a tuple.

As built (WG-6874): `std.ui.lazy` is an ordinary standard definition (`lazy(f, a) := f(a)`), so the reference machine,
the C target and the totality check read it as the call it is; only the Rust lowering (`Codegen.Kernel.lowerLazy`)
gives it a cache.  The cached form is `lazy(g(P...), A)` with `g` a definition whose body takes `P...` and `A` at once
(at most six): the key is `P...` and `A`, the code is `g`'s worker, and each call site is its own table (a site
number from the enclosing function's name), so the closure's identity is never compared.  Any other `f` (a lambda,
a variable) is lowered as the plain call `f(a)`, which is always sound.

### 5.2 What is kept between frames, and what ends it

| Kept | Key | Reused when | Dropped |
|---|---|---|---|
| H1. the view of the current state (`Host::view_timed`, exists) | the state revision | no step ran since it was computed | every step |
| H2. `lazy` results | the closure (its emitted function index and captures) and the argument | the key is *same* as an entry's | after a view evaluation, every entry that evaluation did not use, where a hit marks the entry's children used too (one generation); at most 65,536 entries, the least recently used dropped beyond that |
| H3. the host model of an emitted `El` subtree (bridge conversion and validation) | the address of the emitted node, the node held | the frame's subtree is that node (a `lazy` hit returns the same `Arc`) | as H2, by generation |
| H4. a subtree's layout | (H3 entry, incoming constraint) | both equal | as H2; every entry on a change of pixels per point or style |
| H5. text galleys | egui's own galley cache | egui's rule | egui's rule |
| H6. constants (`thread_local` cells, WG-6865) | none | always | never |
| Surfaces (section 6) | not a cache: host state written only by commands | | `SurfaceFree` |

Nothing else is cached: there is no explicit invalidation, because a cached value depends on nothing but its key.

### 5.3 Soundness: a replay is still byte-identical

What a replay compares: the transcript (`E`, `C`, `O`, and the new `X` and `J` lines of sections 7 and 8), the final
state, the view dumps and screenshots.  Telemetry (times, allocation counts, cache hit counts) is not compared.

1. **Every program function is pure and deterministic.**  The Rust target refuses memory, extern calls, clocks and
   host effects in program code (`Rust.memoryWhy`, `Kernel.scan`); floats follow the reference's NaN policy as bit
   operations and the compiler flags forbid fast-math and fused multiply-add (`docs/design/rust-target.md`).  So `f(a)`
   is the same value at every evaluation of the same build, or the same fault.
2. ***same* implies equal.**  `same(x, y)` is: two scalars with the same bits (so `-0.0` and `0.0` differ, and two
   NaNs are *same* exactly when their bits are equal; a miss is only a lost reuse); two shared values (`Arc`: sums,
   arrays, strings) that are the same pointer, else the same constructor or length and every field or element *same*;
   two records field by field; two closures when they have the same emitted function index and *same* captures.  The
   comparison is iterative, with an explicit work list and no recursion (a deep cons list must not overflow the host
   stack), and visits at most 65,536 nodes per key: beyond that the answer is "not same", a miss, which is always
   sound.  Values are immutable once shared (`Arc::make_mut`
   copies a shared value before writing), so the same pointer is the same value.  A cache entry holds its key alive,
   so an address cannot be freed and reused while its entry exists (no ABA).  A hash of the key picks the bucket; the
   comparison is always *same*, so a collision is a miss.
3. **A closure's key is its code and its captures.**  The code is the emitted index of the lambda-lifted function of one
   monomorphic instance (never a code address: the linker may merge identical functions, and two instances of a
   generic definition are different indices); the captures are compared with *same*.  So `lazy(fn x. g(s, x), a)` misses when `s` changes.
4. **A hit returns the value a miss would compute** (1, 2, 3).  The `El` tree, and so the layout (4.2), the nodes
   drawn, the hit tests and the events of the frame, are those of an evaluation without the cache.  The transcript
   follows from the events and the program.
5. **H3 and H4 are functions of their keys** (the conversion and validation of a held immutable node; the layout of
   a held node under a constraint, with the fonts and pixels per point fixed or the cache dropped), so a hit equals a
   recomputation for the same reason.
6. **A fault is cached like a value** (section 7.3: a `lazy` boundary turns a fault of its subtree into a fault node),
   which is what re-evaluation would give.  Whether the program is told (`Fault(1, ..)`) is decided from the tree, not
   the cache (7.3), so a hit and a miss report the same.
7. **A hit charges what the miss would have used.**  The run-time guards of 7.2 (fuel, stack, depth, allocation) are
   part of what a call computes, so an entry records its profile: fuel used, peak stack relative to its entry, peak
   depth per bounded component, bytes requested at allocation sites.  A hit adds the profile to the running counters
   and faults exactly where the miss would have (peak stack added to the current relative position).  A fault of kind
   `recursion.stack` is never cached (it depends on the position of the call), the others are.  Without this, a
   view that faults for fuel with an empty cache would not fault on a replay with a warm one.  The caches are not
   borrowed while `f(a)` runs (a nested `lazy` uses them), so a fault cannot leave one locked.  As built (WG-6874) an
   entry records the fuel and the bytes its miss used and a hit charges both; the peak stack and depth are not recorded
   yet, so a view that faults only for stack or depth can fault cold and not warm.
8. **Constants charge nothing to a caller.**  A `thread_local` constant (H6) is evaluated at first use, so who pays for it
   would depend on history.  A constant is evaluated with its own fresh counters (fuel `2^28`), charges nothing to the
   caller, and the totality check refuses bounded recursion reachable from a constant (7.1), so its stack use is bounded
   by the program's size.  A fault in a constant leaves the cell empty and is reported at every use.
9. **Sharing changes cost, never value.**  An entry that holds a value raises its reference count, so a later
   `make_mut` in `step` may copy where it would have written in place.  That is a cost (measured by section 10's
   allocation counters), and it is the same in live and replayed runs only up to cache contents; it never changes a
   value.

A cache entry holds its key and result alive, so a key that is a whole document pins an old version of it (and makes a
later `make_mut` copy).  The entry cap and the generation rule bound this; a program passes a view model, not the
state.  The cost of a key comparison is bounded by the argument's unshared part plus one pointer comparison per shared value
that did not change.  An argument that is a large array rebuilt with the same contents is compared element by element
until the first difference; view models are small by design, and section 10 reports the time of key comparisons.

### 5.4 What a frame costs after this

| Frame | Program work | Host work |
|---|---|---|
| idle | none (H1) | egui pass of the cached node list |
| resize step | none | layout (H4 misses only where the constraint changed) and egui |
| pointer sample on a surface | `step` (section 6.4: the segment), `view` with every `lazy` boundary a hit except the subtrees whose slice changed | layout of changed subtrees, egui, one texture patch |
| a click that changes one panel | `step`, `view`: that panel's `lazy` misses | that panel's conversion and layout |

## 6. Retained surfaces

### 6.1 Surfaces are host state, written by commands

A surface is an RGBA image the host keeps (packed `0xAABBGGRR`, as `std.ui.Canvas` pixels), identified by a `u32`, and
written only by commands of `step` and `done`:

| Command | Meaning |
|---|---|
| `SurfaceAlloc(id: u32, w: u32, h: u32, fill: u32)` | create or replace surface `id`, every pixel `fill` |
| `SurfacePatch(id: u32, x: u32, y: u32, w: u32, h: u32, pixels: array(u32))` | replace the rectangle; `w * h` pixels, row major |
| `SurfaceFill(id: u32, x: u32, y: u32, w: u32, h: u32, color: u32)` | fill the rectangle |
| `SurfaceFree(id: u32)` | drop it |

A rectangle outside the surface, a wrong pixel count or an unknown id is refused (`refused:runtime.host-egui:surface.*`)
and answered with `HostRefused(id, reason)` like the other host operations.  All the commands of a step are validated before the first one runs (a refused one answers `HostRefused` and the
others still run).  Commands run in order, right after the step that
returned them succeeds (section 7.3: a failed step's commands are dropped), so the surfaces are always those of the
committed state's history.

The application decides what a surface holds (a composite, a preview, a thumbnail) and keeps it in step with its state:
it patches what changed.  The view only refers to a surface; no pixel passes through `view`.  This removes F3: the
pixels of a sample are the segment's, once, in a command.

### 6.2 How the host holds and uploads them

- Each surface is a grid of 256 x 256 tiles; each tile is one egui texture, created on the first patch that touches it
  (a large sprite stays under wgpu's texture size limits, and an upload touches only its tiles, as Krita's 64 x 64
  tiles do; 256 keeps the number of textures of a 4096 x 4096 surface at 256).
- A CPU copy is kept (headless runs, screenshots, `--canvas` dumps, view dumps).
- The patches of one frame are merged per tile into the bounding rectangle of their changes, and each tile uploads that
  rectangle once with `TextureHandle::set_partial` (egui's `ImageDelta` with a position; egui-wgpu writes it with
  `Queue::write_texture` at that origin).  Upload cost is the damaged area, not the surface.
- A surface not shown in a frame is not uploaded until it is shown; its patches still update the CPU copy.

### 6.3 The `Surface` node

```text
std.ui.SurfaceView = Mk(surface: u32, zoom: Zoom, cx: i64, cy: i64, layers: array(u32), backdrop: Backdrop, hover: bool, cursor: Cursor)
std.ui.Zoom        = ZoomFit(snap: FitSnap, margin: u32) | ZoomScale(milli: u32)
std.ui.FitSnap     = FitExact | FitSteps
std.ui.Backdrop    = NoBackdrop | Checker(a: Color, b: Color, cell: u32)
std.ui.Mark        = MarkLine(x0, y0, x1, y1: i64, width: f64, Color) | MarkRect(x, y, w, h: i64, width: f64, Color) | MarkCells(x, y: i32, w, h: u32, bits: array(u8), Color)
std.ui.Cursor      = NoCursor | OutlineCursor(Mask, dx: i32, dy: i32) | CrossCursor
```

`cx, cy` is the surface point (thousandths of a pixel) at the centre of the node; `zoom` is `ZoomFit(snap, margin)` or a
scale in thousandths.  `ZoomFit` (WG-6983) is computed by the host from the laid-out rectangle: `margin` points stay free
on each side (the available width is `w - 2 * margin`, likewise the height, both at least 0), the fit is
`min(avail_w * 1000 / sw, avail_h * 1000 / sh)` in thousandths, floored, and `snap` rounds it: `FitExact` keeps it;
`FitSteps` takes, when the fit is 1000 or more, the largest whole-number scale not above it (`1000 * floor(fit / 1000)`),
else the largest of 1/2, 1/4, 1/8 and 1/16 not above it (1/16 when the fit is below that).  An application that must
show whole pixels (a pixel editor) declares `FitSteps` and a margin; one that shows a photograph keeps `FitExact`.  The
constructor names `FitExact` and `FitSteps` are prefixed like the rest.  The
host draws the backdrop (nothing, or a checkerboard of two colours in `cell`-point squares from the surface's top left; the
constructor names are prefixed so that they do not collide with an application's own `Fit`, `Line` or `None`), the surface's tiles with nearest sampling, then
`layers` (other surfaces, straight alpha over, display only: onion skins, a selection mask), then `overlay` marks in
surface coordinates (a selection outline, a shape preview, guides), then the cursor at the pointer.  The UI drawn later
in the frame (menus, modals, tooltips) is over all of it.  The same surface may be shown by several nodes (the
canvas and a navigator), each with its own zoom.

`hover: true` asks for `SurfacePointer` phase `3` on every pointer move over the node without a press; without it the
host draws the cursor itself and reports nothing, so a brush outline follows the pointer with no step.

`std.ui.Node.Image(id: u32, Rect, Label, surface: u32, backdrop: Backdrop, tip, help)` (WG-6898) is the small form of the
same thing: a surface shown whole, fitted into the rectangle and centred, over its backdrop, with no zoom, pan, overlay,
cursor or event.  It is what a layer or frame thumbnail, a palette swatch strip or a preview pane uses.  It takes a
surface id, not a pixel array, for the reason this section gives for the canvas: an image carried in the view is paid
for (built, hashed, compared, copied over the bridge) on every view that shows it, even when it has not changed, while a
surface is written once by `SurfacePatch` when it changes and costs nothing in a view that does not.  A static image
(an icon, a logo) is a surface written once at `Started`; masks and glyphs stay as they are, since they are a few hundred
bytes and the host caches their textures by content.

### 6.4 Events in surface coordinates, and an incremental stroke

A press, every pointer sample while pressed (the per-sample delivery of WG-6867, `src/ui.rs` `canvas_pointer`, kept)
and the release arrive as `SurfacePointer` in surface pixels.  A wheel over a surface arrives with the pointer in
surface pixels, so a program zooms about the pointer with `c' = p + (c - p) * z / z'` and needs no size.  With
`ZoomFit` the program does not hold the fitted scale `z`, so every event of a surface carries the scale in use:
`Wheel` and `SurfacePointer` have a last field `scale: u32` (thousandths; `1000` for a node that is not a surface).
A program that zooms from `ZoomFit` takes `z` from the event and stores `ZoomScale(z')`.  The scale in the event is the snapped
scale (thousandths, rounded to the nearest, so 1/16 is `63`), a function of the layout of the frame the event was hit-tested in, so it is replayed like the position.  A zoom key
(no pointer) zooms about the centre; from `ZoomFit` it uses the last scale an event of that surface reported, and with
none it sets the application's default scale.

A stroke in progress, drawn incrementally, costs per sample what the new segment covers:

1. On the press, `step` records the gesture (tool, ink, the target layer) and patches the press cell.
2. On each sample, `step` computes the cells of the segment from the previous sample to this one (the Bresenham
   join of a line-interpolation routine, GIMP's `gimp_paint_core_interpolate`), their new composite pixels (the
   layer stack with the painted value at those cells), and returns one `SurfacePatch` of the segment's bounding
   rectangle.  The document is not written.  The painted values are kept in the gesture (a map by cell), so a cell
   painted twice composes with its painted value.
3. On the release, `step` commits the stroke once (one command, one history entry), and patches nothing if the
   committed pixels are the preview's; a refused commit patches the preview's rectangle back from the document.
4. A shape tool (line, rectangle) patches the previous shape's rectangle back and the new shape's rectangle.

This is Eidovra's live preview (branch `wg-6867`, `runtime.md` section 2.3) with the composite moved out of the state
into a surface: the sample no longer copies a composite array.

## 7. Build-time totality and run-time containment

### 7.1 The totality check

**Where.**  A new module `codegen/Codegen/Totality.lean`, called by `NoemaTests.AppEmit.emit` after the hole check and
before the host-operation check and the lowering, so `noema-emit-app` refuses an application that fails it, and by a
new `noema-emit-app --check` (the three checks, no printing) that an application's landing check runs (Eidovra's
`tools/landing.py`, step `roots`).

**What it reads.**  The kernel terms (`KE`) of every definition reachable from the exports, the same walk as
`Kernel.scanLoop`.

**The call graph.**  One node per definition and one per `fn` inside a definition (the lambda-lifted functions the
lowering makes).  Edges:

- a `ref d` anywhere (applied or passed as a value) is an edge to `d`;
- a `fn` is an edge from its enclosing node to the lambda node;
- an application of a value that is not a `ref` has an edge to the values that can reach it:
  - a parameter of the definition's leading chain (or a `let` bound to a known function value) is followed to its
    sources: a call `g(f)` that gives a known function (a `ref`, a partial application, a `fn`) to a function parameter
    makes a separate node of `g` with that parameter bound (`g{0=f}`), so `any(p1, xs)` and `any(p2, ys)` do not share a
    node; a parameter that is only passed on to another parameter takes that parameter's values (a fixed point);
    bindings are one level deep (a node that is already bound does not bind again), so the nodes stay finite;
  - any other value (a field, a call's result, a parameter of a lambda, or a parameter of a root or of a function
    that is itself called through a value) gets an edge to every node of the same function type that is referenced
    as a value or created as a `fn` anywhere in the reachable program (class-hierarchy analysis on types: sound for
    closures stored in the state and taken out later);
  - a function value applied to more arguments than its node's own parameters returns a function value, which is
    called too (an unknown call of the remaining type);
- a primitive with a function argument (`arrFold`, `arrMap`, `arrFoldK`, `arrMapK`, tabulate, `std.ui.lazy`) calls that
  argument, which is already an edge by the rules above;
- a partial application or a `ref d` used as a value is a synthetic lambda node with an edge to `d`;
- the match on function type is on the type after any prefix of parameters (a closure of type `A -> B -> C` is a
  candidate for a call that applies it to one argument or two);
- edges are kept per monomorphic instance; the emitter's instance expansion has a depth limit and refuses polymorphic
  recursion that does not close (`totality.instances`).

The walk takes every branch of every `case` and `if`: it prunes nothing by a condition, so a `fail` or hole in a branch
that happens to be unreachable is still refused (the check does not rely on `Gate.reachableHoles` for this).

**Aborts.**  From the roots `init`, `step`, `view` and `done`, every reachable node that holds a `fail` (any message:
`fail`, `unreachable`, `hole:`, `refused:`, a non-exhaustive `case`'s default) is refused as `totality.abort`, with the
shortest path from a root.  The root `job` may fail: a failure is a `JobFailed` (section 8); it is still checked for recursion.  A cycle through
the round trip `step` -> job -> `done` -> `step` is not recursion (each is a separate root call with its own fuel);
it is an application-level loop the runtime does not stop, except that job ends count toward the per-frame event cap
(9.1), so it cannot starve the frame.  What the check does not
refuse, the partial primitives (an index out of range, a division by zero, a conversion out of range), fails at run
time and is contained (7.3); choice C7 is whether to refuse those too.

**Recursion.**  The strongly connected components of the graph (Tarjan).  For each component with a cycle:

- *Tail-only*: every edge inside the component is a saturated direct call `app(ref d, args)` in tail position (through
  `let`, `case` and `if` branches), no member is referenced inside the component as a value, no edge is a class-hierarchy
  edge, a `fn` creation edge or a primitive's function argument, and no member is a constant (a definition without
  parameters: a cycle through a constant is an infinite recursion on its cell).  A call in an argument or under a
  constructor is not a tail position.  So recursion through a fold, a closure kept in data or a lambda is never
  tail-only; it needs `bounded`, and an unknown call that makes a cycle pulls every same-typed function into the
  component, each of which then needs the note (sound, and a reason to avoid closures in data on recursive paths).  It is admitted and
  lowered to one loop: one function, the member index and the parameters as loop variables, a `match` on the member
  (the Rust printer's labelled-block form, `docs/design/rust-target.md`).  No stack grows.  Each back edge counts one
  unit of fuel (7.2).  The loop lowering evaluates all new arguments into temporaries before assigning any loop
  variable (a parallel move), so a call `f(b, a)` inside `f(a, b)` swaps.
- *Local tail loops*: before the walk, a local function whose self variable is used only as the head of a call with
  exactly the arguments of its leading chain, in tail position of the chain's body, and whose inner self variables are
  unused (a `loop` or `for` translated from Rust) is lifted to a definition `D/loopN` (`Codegen.Totality.liftLoops`):
  the values it captures become its first parameters, its self calls become saturated calls of `D/loopN` with the
  captures, and the function value becomes `D/loopN` applied to its captures (put in place of a `let`'s variable).  The
  walk then sees a self tail call of a definition (tail-only), and the lowering, which lifts the same functions under
  the same names, makes it a loop.  The run is unchanged: building a closure cannot fail, and the call evaluates the
  same arguments in the same order.  Any other local recursion is left as it is and still needs to be a definition.
- *Bounded*: every member carries a `bounded(depth(N))` note with `N <= 512` (the note kind joins `satisfies`,
  `verifies`, ... in `Noema/Lang/Gate.lean`); the component's bound is the least `N` of its members.  It is admitted;
  the lowering adds a depth counter (7.2).  The note is a claim the run-time guard enforces, so a wrong or too large
  note costs a fault, never soundness.  A note on a definition in no cycle is ignored.
- otherwise it is refused as `totality.recursion`, naming the non-tail edge.

A fold over an array is not recursion: the primitive is a loop over the array's length, which is finite and, being
charged fuel per element (7.2), cannot run unbounded in work.  So the
admitted shapes are: loops (folds, maps, tabulate), tail recursion, and recursion with a declared depth (a tree whose
nesting the application limits, reached through a map of ids, as a layer tree is).  Recursion over a cons list or a
counter that is not in tail position is refused: it is data-proportional.

**Refusals name the definition**, the construct and the path, in the form `noema-emit-app` already prints:

```text
REFUSED (totality.abort): def eid.impl.app.canvas_vertices: fails "draw.slice.tool.ellipse" (unreachable); reached from app.step -> app.input_step -> app.canvas_pointer -> app.canvas_end -> app.canvas_vertices
REFUSED (totality.recursion): def eid.impl.stroke.cells_of: calls eid.impl.stroke.cells_of, not in tail position, in the cycle stroke.cells_of -> stroke.cells_of; write it as a fold or a tail call, or declare bounded(depth(N))
REFUSED (totality.bound): def eid.impl.layer.walk: bounded(depth(4096)) is above the limit 512
```

### 7.2 What the lowering adds for the guarantee

| Guard | Where | Check | On failure |
|---|---|---|---|
| fuel | each back edge of a tail-only component, each element of a fold, map or tabulate, each entry of a bounded member; bulk primitives (concatenation, array copy, `make_mut` copy) charge one unit per 64 bytes touched | a per-root-call counter, `2^28` for `step`, `view`, `done`, `init`; `2^36` per `job` step | fault `loop.fuel` (7.3) |
| depth | entry of a bounded member | a per-component counter against `N`, incremented at entry and decremented at exit by a guard whose drop cannot fail, reset at each root call | fault `recursion.depth` |
| stack | entry of a bounded member | the address of a local against the address recorded at the entry of the root call (relative use, not the thread's base, so the host's own frames below the call, which differ between the windowed and the headless host, do not matter): budget 32 MiB | fault `recursion.stack` (a defect: `N` was too large for the frames; logged) |
| stack (deep chains) | entry of every definition whose longest call depth from a root, in the call graph with the admitted cycles contracted, is above 256 (the emitter computes it from the graph of 7.1) | as the row above | fault `call.stack` (closes the gap of a long non-recursive chain; logged as a defect of the program's shape) |
| allocation size | array and string creation (`arrMake`, tabulate, concatenation, `strAppend`, repeat) | requested length times element size `<= 1 GiB` before allocating | fault `alloc.size` |
| allocation total | the same sites, and every growing append | bytes requested in one root call, `<= 4 GiB` (gross, summed at the emitted sites, so deterministic) | fault `alloc.total` |

All five counts are deterministic for a given build (the stack one is relative to the root call, so independent of the
thread and the host above it; the real stacks, set by the host binary's link arguments for the UI thread and by
`thread::Builder::stack_size` for workers, are 64 MiB, which leaves the host's own use below the 32 MiB budget), so a
replay faults at the same place, and a `lazy` hit charges the same (5.3, item 7).  Fuel is per root call and a `lazy`
boundary does not refill it: once it is spent, every later evaluation in that call faults the same way.  Fuel bounds
every loop, including a fold over a huge array, nested folds, and a bounded recursion with a branching factor (depth
`N` does not bound the number of calls; the entry tick does).  The UI thread cannot be interrupted otherwise.  What
remains uncontained: section 7.4.

### 7.3 Containment

**Failures unwind.**  In an application crate graph the prelude's `__nm_fail(def, message)` (`app/nm_rt`) panics with a
payload `(def, message)` of type `(&'static str, String)` (a standard type, so the host and the drivers name it
without depending on the emitted runtime crate) instead of printing and calling `exit(10)`; the emitter passes the name of the
definition that holds the `fail` (it knows it at every `st.fail` site).  The panic hook prints nothing for that
payload.  `-Cpanic=unwind` is already required.  The kernel driver of the agreement corpus catches the same payload at
`nm_entry` and prints the same outcome line and exits 10, so the corpus output does not change.  A Rust panic in emitted
code (an index the lowering did not check) is a fault with `def` from the panic location, through a table the emitter
writes (location to definition; an unknown location gives def `?` and the file and line in the message); a payload
that is not that pair (a `&str` or `String`) becomes the message.  The panic hook never calls `process::exit` or
`abort` and does only what cannot panic.  The emitted code has no `Drop` that runs program code, so unwinding cannot
panic a second time; the only `Drop` implementations are the iterative ones of 7.4, which cannot fail.  A build check
of the application crate graph requires `panic=unwind`, no `extern "C"` boundary between emitted code and its
catcher (unwinding across one aborts), and no `process::exit` or `abort` in `app/nm_rt`, the emitted code or the host
outside the two places that end the process on purpose (`Quit`, and the init fault below).

**A step is all or nothing.**  The host keeps the committed state.  For each event:

```text
prev  := state                               (an O(1) clone: the fields are shared)
r     := catch_unwind(step(prev.clone(), now, event))
ok    => state := r.state; run r.commands in order; then apply r.jobs in order
fault => state stays prev; nothing of r runs; transcript "X step <def> <message>"; telemetry app.fault;
         the event Fault(0, 0, def, message) is queued for the next advance
```

`done` is treated the same way (`phase` 2, with the job id).  What is atomic is the step's result: the commands of
an earlier step of the same frame have already run when a later step faults, and they stay (each step's commands belong
to the state that step committed, and the later fault leaves that state as it is).  A fault after the state is
committed, in the execution of a step's own commands (a host defect, since the validation of 6.1 refuses a bad
command before any runs), drops that step's remaining commands and jobs, keeps the committed state, writes
`X command <op> <message>` and queues `Fault(3, 0, ..)`; the host cannot roll back commands that already ran.  So the
guarded entries are: `step`, `done`, the command runner, `init`, the view, the conversion and layout, and the worker's
`job` call.  A job `Start` of a step that faults is never made (`r` is dropped with its jobs); a `Cancel` of such a step
does not apply.  The id of a job is free again once its end has been delivered to the program; a `Cancel` and a
`Start` of the same id in one step is the duplicate refusal.

**Init and first-frame faults.**  `init` has no previous state, so a fault there cannot be contained by keeping one.
The host prints the outcome line (the headless host exits 10 with it; this is one of the two places that end the
process on purpose), the windowed host shows a host-drawn fault screen with the definition and message until the window
is closed.  A view fault before any frame was drawn shows the same screen for the root; later it keeps the last frame.  A fault while handling a `Fault` event is recorded and not reported to
the program again, so a program whose fault handler faults cannot loop.

**A view is contained per `lazy` boundary.**  Each `lazy` call is also an error boundary (React's): a fault in `f(a)`
becomes the node `Fault(def, message)` in its place, which the host draws as a box in the style's `error_fg` with the
definition's name, and the rest of the view is drawn.  The result is cached like a value (5.3, item 6).  The program is told from the
tree, not from evaluation: after a view evaluation, each (def, message) of a fault node in the new tree that was not in
the previous view's tree is reported as `Fault(1, 0, ..)` and to telemetry, at most one per frame (the rest wait), and
none when the view follows a `Fault` event's own step (the same no-loop rule as for steps).  A fault outside every boundary keeps the last frame drawn
and is reported the same way; the next state change retries.  A frame the host refuses (`Frame::validate`) is a view
fault of the root; validation runs iteratively and refuses a tree deeper than 256 or with more than 1,000,000 nodes, so
the host's own conversion, layout and drawing recursion is bounded by data the program cannot enlarge.

**Undo and replay.**  A faulted step changes nothing, so the application's history is untouched: an undo that faults
leaves the history as it was, and undo after a fault undoes the last committed change.  Faults are deterministic
(7.2), so a replay faults at the same events and writes the same `X` lines; the transcript is still byte-identical.

**What a person sees.**  The program receives `Fault` and shows it as it shows any error (a notification); the host
also writes the line to the log authority and to telemetry (`app.fault` with phase, def, message, the event's text and
the frame).  The process does not end.

### 7.4 What is not contained

Recursive values need care on the host side of the stack: the `Drop` of an emitted recursive type (a cons list, a tree)
is iterative (an explicit work list), as are `same` (5.3) and every emitted traversal the emitter generates (hash,
fingerprint, dump); a default recursive `Drop` would overflow the stack on a long list however well the program is
bounded.

The process ends on: memory exhaustion (a state that grows step after step with every allocation under the caps, or
the sum of live allocations of jobs and caches; the gross per-call cap does not bound live memory, and the allocator
aborts rather than unwinds); a host defect (a panic in `noema-host-egui` outside the guarded calls, which the host's own
tests own); a stack overflow in a non-recursive call chain (bounded by the program's size and the 64 MiB stack, the
budget of 7.2 being 32 MiB); the failure of the panic hook itself.  A run that ends this
way writes its telemetry window and the trace from a panic hook and a Windows unhandled-exception filter before it ends
(the flush-first rule the store load already follows), so it can be replayed.

### 7.5 Ownership in the emitted Rust: moves at last use, in-place growth, shared constants (WG-7259)

**The flaw.**  The Rust lowering gave each read of a place its own copy (`x.f.clone()`, `match &*x.v`, one clone per
binder).  That copy is cheap for an `Arc`, but the `Arc` is then shared, so the next `arrPush`, `std.array.concat`
or text append found a reference count of 2 and copied the whole value.  A fold or loop that carries an array or a
text in its state (a tuple or a record) therefore copied it on every step, which made the loop quadratic:
`std.str.nfc` (`std.unicode.reorder_step`) took 2.2 s on 8000 characters at opt-level 0 and stopped with
`alloc.total` at 16000; `std.array.sort` on 10001 records stopped in `std.array.merge`.  A text append always
allocated a new text, so an accumulating append was quadratic even with a single owner.  A closed constant subterm
(a 1484-entry table built from `arrPush` and literals, the std ccc table) was rebuilt on every call.

**The rule.**  The emitted code keeps the semantics of a value language (no aliasing is observable) and lets the
Rust ownership system find the unique owner:

1. **Last use moves.**  A liveness pass over the lowered code (`Rust.liveSts`, `moveSet`) works on *tokens*: a
   variable `x`, or a field path `x.f` (`x.f.g`).  A token is moved, not cloned, when it occurs once in the statement,
   the statement does not also read its whole variable (or, for `x`, any of its fields), and neither the token nor its
   variable is live after the statement.  A moved field prints as `x.f` (a Rust partial move), a moved variable as
   `x`; a field read of a temporary prints as `(e).f` with no clone.  A borrow at the last use (`arrLen`, `arrGet`,
   the right side of an append) prints as `{x}`, which drops the reference at that point, so a later update of the same
   value sees a single owner.
2. **Destructuring an owned value moves its parts.**  A `case` whose scrutinee is owned (moved, or a temporary)
   matches `Arc::unwrap_or_clone(s.v)` by value and moves its binders out; a shared scrutinee keeps the borrow and
   clones the binders it uses.  A record update `{ x with f = e }` whose base is a variable prints every field: the
   kept fields move out of `x` when `x` dies there.
3. **Field reads are atoms in the kernel lowering.**  `Codegen.Kernel` binds a non-atomic operand to a local before a
   call.  A field of a variable is now an atom, so it is read in place at its use: a local would hold a second
   reference to the array for as long as it lives.
4. **Updates under a unique owner happen in place.**  The array prelude already updated in place under a single owner
   (`Arc::make_mut`, charging only the new element); the moves above make that the common case.  Text becomes `Arc<String>` (it was `Arc<str>`, which cannot grow): `__nm_cat(a, b)` takes `a` by
   value and, when `Arc::get_mut` succeeds, appends `b` in place (amortised growth); otherwise it copies as before.

**Same observable behaviour.**  Values are unchanged (moves and clones are the same value).  Failure order is
unchanged: no evaluation is reordered, only a copy is dropped.  Fuel (`__nm_tick`) is charged per step as before.  The
allocation counter (`__nm_alloc`, `alloc.size` 1 GiB per value, `alloc.total` 4 GiB per call) still charges the bytes
of every new value: an in-place append charges the appended bytes, a copy the whole result, so a linear loop now
stays far under `alloc.total` and a runaway one still stops.  The size cap is checked before an append in either case.

**What is left.**  Functions lowered as a dispatch loop (the irreducible ones) still clone at each read; an element
read from an array (`arrGet`) is a clone of the element (cheap for an `Arc`); the C target is unchanged (it has no
`str`, `array` or closures to share).

**Constants.**  The kernel lowering hoists every closed subterm that is data only (literals, constructors, primitives,
`if`, `let`, references to other constants; no functions, folds, effects or foreign calls) and that allocates (a text
or bytes literal inside a larger term, a large integer, a sum value with fields, an array, text or bytes primitive; a
bare text literal and a constructor without fields are not hoisted, the printer shares them itself,
docs/design/emitted-constants-and-small-ints.md section 2) into a parameterless function named
`OWNER_kHASH`, shared by all uses with the same text in the same definition.  The Rust printer emits each
parameterless function as a constant (docs/design/emitted-constants-and-small-ints.md): computed at first use on the
thread and then shared, from its typed slot in the crate's table of shared values (no lookup by key).  Evaluation is deferred to first use, exactly as a fresh evaluation would be at that point, so
a trap in a constant still occurs where it did; its allocations are charged to the call that first evaluates it.

**Evidence.**  `noema-rust-target-test` (NoemaTests/RustOwnership.lean) emits definitions over the standard library
and checks, through the allocation counter, that 10^6 `arrPush` and 10^5 text appends in fold state allocate a
linear amount, that `std.str.nfc` of 65536 ASCII characters and of 4096 copies of a mixed combining-mark text agrees
with the reference within the limits, that `std.array.sort` of 10^5 integers is sorted, and that a 300-entry table
allocates nothing on its second call.  Each check fails on the emitter before WG-7259.

## 8. Jobs: heavy work off the UI thread

### 8.1 The model

A job is the application's pure stepper `job : K -> JobStep(K, O)`, run by a worker: start from the `input` of
`Start(id, label, input)`, call `job` until `Done` or `Failed`, publish `done/total` after each `Continue`.  `K` is a
value (shared, immutable), so a job reads a snapshot of whatever the step put in it at no copying cost; a later change of
the state does not touch it.  This is Eidovra's `JobDef` (rules P1 to P3) as the runtime's one mechanism.

### 8.2 Determinism: when a result arrives is recorded

A job's output is a function of its input; *when* it is delivered depends on the machine.  So the delivery point is an
input of the trace, like a file pick:

- **Live.**  At the start of each frame (`advance`) the host takes, once, the set of jobs that ended before the frame began and
  delivers it in job id order.  The total order of one frame's inputs is: queued `Fault` events, timer, job ends, I/O
  answers, platform answers, input events; every one is recorded, so a replay uses the recorded order.  Each delivery is: `done(state, now, Finished(id, o))`, `JobFailed` or
  `Cancelled`, and records `job ID finished|failed|cancelled [FP]` in the frame's inputs, `FP` an emitted structural
  fingerprint of the output where the type has one.
- **Replay.**  At a frame with `job ID ...`, the host waits for job `ID` (started when the replayed step started it) and
  delivers it; a different outcome, or a different fingerprint, is the determinism failure
  `refused:replay.job-mismatch`; a job that the replay never started is `refused:replay.job-missing`, not a wait.
  The kind delivered (`Finished` or `Cancelled`) is the recorded one and is checked against the cancel flag.  Waiting is
  allowed: a replay is not real time, and workers run independently of the waiting thread.
- **Progress.**  `JobProgress(id, done, total)` events are delivered at most once per job per frame, when the value
  changed and at least 100 ms of program time after the last for that job, and recorded as `jobp ID DONE TOTAL`; a
  replay delivers the recorded values and ignores its workers' progress.  Progress is never delivered for a job after
  `Cancel` or in the frame its end is delivered, and never reaches the job's output.  Progress, job ends and I/O answers
  count toward the 256 events of a frame (9.1).

### 8.3 Cancellation

`Cancel(id)` returned by a step sets the job's flag.  From then on `Finished(id, ..)` is never delivered; `Cancelled(id)`
is delivered exactly once at the next frame (recorded like any end).  The worker stops before its next `job` call, and
inside a long call at the next fuel point (7.2: a job's back edges poll the flag every 4096 iterations and unwind with
a cancellation payload).  Cancelling an ended or unknown id is a no-op; a job that ended but whose end was not yet delivered is cancelled
all the same (`Cancelled`, not `Finished`).  So the program's view of cancellation is
immediate and deterministic; the worker's stopping is only a cost.

### 8.4 Undo, staleness and the state

The runtime does not know the application's history.  The rule it supports: a job's input carries what it was computed
from (a revision, the base of Eidovra's R6), and `done` compares it with the current state; a stale result is dropped
or rebased by the application.  The result is applied by one `done` call, so it is one history entry of the
application's, undone like any other.  An undo while a job runs changes the state, not the job; the job's result
arrives stale and is dropped (or the application cancels the job on undo).  A `done` that faults is contained (7.3) and
the result is lost; the `Fault(2, id, ..)` carries the job's id so the application can clear its record of it and show the
error.  A job holds its input `K` (a snapshot, so a large shared document stays alive while it runs or waits in the
queue); a job is started only if the step that returned it succeeded.

### 8.5 Saving and other effects that wait on the machine

Serialising a document is a job (`K` the document, `O` the text or bytes).  Writing it is `WriteFile`, which today runs
synchronously inside `dispatch`; it moves to an I/O thread, and its answer (`FileWritten`, `HostRefused`) is delivered
at a recorded frame (`io ID ...`) exactly as a job's end.  There is one I/O thread and it is FIFO, so two writes of one
path land in command order; on `Quit` and at the end of a headless run the host cancels jobs and waits (bounded) for the
pending writes before it ends, so a save is never cut off.  The same holds for any future host operation that can block.

### 8.6 Limits

Workers: `min(4, available parallelism - 1)`, at least 1; jobs queue in start order.  A `Start` with an id that is
running is refused with `JobFailed(id, "", "job.duplicate-id")`.  At most 64 jobs queued or running; more are refused
with `job.table-full`.  A job's fault is `JobFailed(id, def, message)`; a job never ends the process except as 7.4 says.

## 9. The frame

### 9.1 What the UI thread does in a frame

1. input: platform events to egui (unchanged);
2. `advance`: timer, job and I/O ends, platform answers (recorded points);
3. the frame's program events (everything of that order which calls the program, counted together), one `step` each, at
   most 256 per frame (the rest wait for the next frame, counted, so a replay splits them the same way).  A pointer
   event is resolved to its program event (its node, its coordinates) when it is received, against the most recently
   drawn frame, and keeps that resolution while it waits: it is not hit-tested again against a later layout.  The
   transcript records the resolved event, and a replay checks its own resolution against it;
4. (the surface commands of each step were already applied to the CPU copies, in order, right after that step, 6.1;
   the tile uploads wait for 7);
5. `view` if a step ran (H1), with `lazy` (H2);
6. conversion (H3) and layout (H4) of what changed;
7. egui pass and tile uploads.

Program code stays on the UI thread: `step` must see events in order and its result is needed by the same frame, so
moving it elsewhere only adds a hand-off.  What must not run there is anything proportional to the document (a fill of a
large sprite, a filter, serialisation, a bake, an export): that is a job.  The runtime cannot decide that for a
program; section 10 measures it on every landed build, and telemetry records every step over 4 ms with its event.

## 10. Frame-time landing checks

### 10.1 Scenarios

Scripts in the existing languages (`src/script.rs`, the intent language, `noema-app window --resize-drag`,
`--pace`, `--frame-log`), kept in the application's repository and run against each emitted build:

| Scenario | What it does |
|---|---|
| draw-line | line tool: press, 60 human-paced samples, release, on 64 x 64 and 256 x 256 sprites |
| scribble | pencil and brush: 600 samples at a 240 Hz pointer rate, curves and reversals |
| resize | `--resize-drag 1920x1080,1024x640,1920x1080` with idle windows before and after |
| menus | open every top menu and every submenu, close each |
| dock-tabs | click every tab of every dock group |
| tools | select every tool from the strip and the menu, draw a short stroke with each, undo it |
| wheel | 20 notches in and out over the canvas, with and without Ctrl |
| undo | 50 undos and 50 redos of strokes |
| job | start a heavy command (a whole-sprite fill of 4096 x 4096, a save), draw while it runs |

### 10.2 Budgets and what is checked

Two kinds of check:

- **Structural, machine-independent, in the ordinary gate (headless, no GPU):** during `resize`, 0 calls of `view` and 0
  steps; during `scribble`, the `lazy` misses per sample at most the subtrees whose slice the sample changes (the
  application states the number), the uploaded texels per sample at most the segment's rectangle, no full-surface upload;
  in every scenario, no `Fault`, no process exit (the `tools` scenario is the no-crash check of WG-6863); during `job`, no
  step longer than 4 ms.
- **Timed, on the coordinator's reference machine, windowed on the real GPU, once per landing round:** at 1920 x 1080,
  p95 of the frame interval at most 16.7 ms and the maximum at most 50 ms for every scenario; p95 receive-to-present
  latency (`scripts/stroke-latency.py`, 13a: from the app receiving the event to the presentation of the frame
  that shows it) at most 16.7 ms, sample-to-screen reported beside it with no gate, for `draw-line` and `scribble` on 256 x 256; the same scenarios
  at 1280 x 720 and 3840 x 2160 are reported, with a p95 budget of 33.3 ms at 3840 x 2160.

### 10.3 Where they run

The structural checks run in the application's landing check on every change that regenerates the app (Eidovra:
`tools/landing.py --app`, after `roots`) and in Noema's host tests for the demos.  The timed checks run in the
coordinator's landing round on the stack tip, one GPU turn for all scenarios, previous build against new build on the
same machine, numbers recorded in Workgraph as the round's scoreboard.  A budget exceeded fails the landing.

## 11. Migration

**Noema host and standard library, in one change of interface:** `view(state)` and `Frame.root`; `El` and the layout
pass; `Wheel` in node coordinates; `SurfacePointer`, `JobProgress`, `Fault`; the surface commands and the `Surface`
node; `Out(S, K)`; the `job` and `done` exports; trace format 3 (section 13, C10).  `Absolute(array(Node))` and the
`Canvas` node remain for the migration and are removed once no application uses them.

**The demos.**  `examples/noema-lang/ui-demo`: the view becomes a `Column` of the menu bar, a `Row` of buttons and the
fields; the canvas becomes a surface patched by `step`.  `examples/noema-lang/app-agreement/view-cases.nl`: the cases
`app_view_WxH` became `app_view` (no size) plus host-side layout cases at the same three sizes; the host test compares
the layout result with the committed node list.  The cases still call the application's `view` with the state and a window size, which the
addressing of the nodes (`ui-addressing.md`) does not change; they build the frame and compare its canonical value.

**Eidovra** (the spec, then regenerated; no emitted code is patched):

1. Shell: the regions of `view.nodes` (menu bar, context bar, tool strip, dock groups, status bar) become a `Column`
   and `Row`s with `Fixed` and `Fill` sizes; the modal is a `Stack` over the shell, centred, with `Part(800)` as its
   height limit; `app.view` loses `W` and `H`.  A panel whose content is positioned absolutely within a fixed-size cell
   moves first as `Absolute`, and becomes flex later.
2. Each panel's view function takes its view model (`view_dock`, `view_tool_strip`, `view_status_bar`, ... already
   return view models, `view-models.md` section 1) and is called through `std.ui.lazy`.
3. The canvas: the composite of the derived store (`incremental-computation.md` section 5.1) is written into a surface
   by `SurfacePatch` of its damage, in `step`, instead of being carried by a `Canvas` node; the live preview of
   `runtime.md` section 2.3 (branch `wg-6867`) patches the surface per segment; `CanvasPointer` routing becomes
   `SurfacePointer`; the viewport zoom about the cursor (`viewport/state.md` section 3.8) uses surface coordinates.
4. Totality: every `unreachable` and `fail` reachable from `app.step` and `app.view` becomes a total case or an `Err`
   of the command (WG-6863's tool dispatch is one); the layer-tree walks (`composite.layer_over`,
   `app.layer_over_with`) carry `bounded(depth(N))` with the layer nesting limit of `data-model/limits.md`;
   recursion over points or cells becomes folds.
5. Jobs: the commands whose cost grows with the document (fill over a size threshold, filters, export, save
   serialisation, bakes) become `Start` with the job kinds of `effects-jobs.md` section 3.2, `done` applies their
   results with the base-revision rule R6; the off-frame turn of `runtime.md` section 2.1 maps onto a job.
6. The scenarios of section 10 as scripts in `tools/`, and the landing step.
7. Text (WG-6898): every row of fields becomes a `Row` or `Grid` of measured columns (the layer row first), chips are
   `Hug` buttons, the context bar is a `Flow` (or `Overflow`), long names are `Ellipsis`; `tools/layout_check.py` runs at
   1920x1080, 1366x768 and 1024x640 and fails on any `text-overflow`, `undersized`, `overlap` or `overflow`.

## 12. Order of work, by dependency

1. Owner decisions on section 13.
2. Two independent pieces that need nothing else:
   a. containment in the host and the prelude (7.3: unwinding failures, `catch_unwind` around `step`, `Fault`, `X`
      lines, telemetry), which ends the crashes of WG-6863 before anything else lands;
   b. the totality check and its lowering (7.1, 7.2: `Codegen.Totality`, tail components as loops, the guards,
      `noema-emit-app --check`).
3. The content tree and the layout pass (section 4), with `Absolute` so existing views port mechanically.  Needs 1.
   a. Before it, and needing nothing else: text measurement and the `text-overflow` finding (4.4) on today's absolute
      frames, joined to WG-6861's `layoutcheck`, so Eidovra's text defects are reported now.  WG-6898 starts its spec
      fixes on this, and moves its rows, chips and bars to `Row`, `Grid`, `Flow` and `Overflow` once 3 lands.
4. `std.ui.lazy` and the host caches H2 to H4 (section 5).  Needs 3 (the `El` type and the bridge).
5. Surfaces (section 6).  Needs 3 (the `Surface` node) and 2a (commands dropped on a fault).
6. Jobs and asynchronous I/O (section 8), with trace format 3.  Needs 2a (contained workers) and 1.
7. The frame-time harness (section 10): the scripts and structural counters can be built against today's host first,
   to record the baseline; the budgets pass only after 3 to 6.
8. The demos, then Eidovra (section 11).  Needs 2 to 6.
9. Remove `Absolute`, `Canvas`, `CanvasPointer` and format 2 replays.  Needs 8.

## 13. One-way choices for the owner

Each changes a public interface, the saved or replayed trace format, or the core state shape.  Recommendation first.

| # | Choice | Options | Recommendation |
|---|---|---|---|
| C1 | `view`'s signature | (a) `view(state)`, no size anywhere in the program; (b) `view(state, size_class)` with a few classes, re-run when the class changes; (c) keep `view(state, w, h)` and only memoise | (a): the size is the layout's alone (owner's point 1); breakpoints are `Responsive` |
| C2 | the layout model | (a) the small flex, stack, scroll, responsive set of section 4.2, integer points, specified here; (b) CSS flexbox and grid through the `taffy` crate; (c) a constraint solver (Cassowary) | (a): small enough to specify exactly and to keep deterministic; (b) brings a large third-party algorithm into the replay contract |
| C3 | partial recomputation | (a) explicit `std.ui.lazy(f, a)` with *same* keys and one-generation eviction; (b) every definition returning `El` memoised automatically; (c) tracking which state fields a subtree reads (Salsa, Adapton style) | (a): sound by construction, cost visible where it is written; (b) pays key comparisons on tiny helpers; (c) needs instrumented reads in emitted code |
| C4 | canvas pixels | (a) retained surfaces written by commands, referred to by the view; (b) keep `Canvas` with revision and damage (WG-6837) and share the array through the bridge | (a): no pixels through `view`, tiles, several views of one surface |
| C5 | pointer and wheel events | (a) `Wheel(id, x, y, dx, dy, unit, mods, scale)` in node coordinates and `SurfacePointer` with phase, buttons, hover; (b) keep `Wheel` with the area size and `CanvasPointer` with integer pixels | (a) |
| C6 | reporting a fault to the program | (a) the `Fault(phase, job, def, message)` event plus telemetry; (b) telemetry and the log only | (a): the application can tell the person |
| C7 | what the totality check refuses as an abort | (a) every `fail` (and `unreachable`, holes, non-exhaustive cases) reachable from `init`, `step`, `view`, `done`; partial primitives contained at run time; (b) also every partial primitive not dominated by a guard | (a): (b) needs a guard analysis and refuses ordinary indexing |
| C8 | recursion | (a) tail recursion as loops; other recursion only with `bounded(depth(N))`, `N <= 512`, guarded at run time; (b) refuse all non-tail recursion; (c) no build-time rule, run-time guards only | (a) |
| C9 | the job interface | (a) the `job` stepper and `done` exports with `Out(S, K)`; (b) jobs as `std.app.Command`s carrying bytes the application encodes; (c) a plain function per job, no progress, cancellation only at the end | (a): typed, progress, cancellation between steps; it is Eidovra's own job protocol |
| C10 | the trace format | (a) format 3: format 2 plus `job`, `jobp` and `io` lines and the host's `sourceSha256` in the header (a replay on another operating system, pixels per point or host source is refused as `refused:replay.platform`); a format 2 trace is refused by a format 3 host, since layout moves every widget; (b) format 3 with a converter from format 2 that re-aims recorded pointers by widget | (a): old traces are re-recorded from their scripts, which name widgets, not positions |
| C11 | the host's core state | (a) committed state, the H1 to H4 caches, surfaces, the job table, as section 5.2 and 8 describe, none of it in the program's state; (b) surfaces and job records inside the program's state | (a) |
| C12 | the guard constants | fuel `2^28` per UI call and `2^36` per job step; depth cap 512; allocation cap 1 GiB; 64 MiB stacks; 256 events per frame | as listed; they are deterministic, so changing them later changes which runs fault and is itself a decision |
| C13 | memory exhaustion by steady growth of live data | (a) not contained: the process ends after flushing the trace and telemetry (7.4); (b) a soft live-bytes limit in a counting allocator that faults the next program call at a guard point (contained, but whether and where it faults depends on host allocations, so a replay may differ) | (a), with telemetry of live bytes per window so growth is seen before it ends a run; (b) breaks byte-identical replay |
| C14 | text that does not fit (4.4, WG-6898; added after 13a) | (a) `Fit = OneLine \| Ellipsis \| Wrap(n)` on text, `OneLine` the default and the only policy of widget labels, anything else that does not fit reported as `text-overflow`; `Grid`, `Flow` and `Overflow` containers; (b) the host shrinks the font or ellipsises every text that does not fit, silently; (c) report only, no policy and no new containers | (a): the program says where text may be cut, every other misfit is a named finding, and the containers are what the review's rows, chips and toolbar need. **Decided (a), 13a.** |
| C15 | what a click carries (WG-6947; added after 13a) | (a) `Click(id, mods: u8)`, the modifier bits of the pointer events; (b) a separate `ClickMods(id, mods)` event beside `Click(id)`; (c) the program tracks `Key` events to know what is held; (d) `Click(id, ClickInfo)`, a typed record of button, count, modifiers and source | **Decided (d) by the owner, 13a**, in place of the (a) first implemented: one record can grow, and the button, the count and the source are needed as much as the modifiers (context menus, double-click rename, keyboard activation) |

## 13a. Owner decisions (2026-12-13)

The owner approved every choice of section 13 as recommended: C1 (a), C2 (a), C3 (a), C4 (a), C5 (a), C6 (a), C7 (a),
C8 (a), C9 (a), C10 (a) (format 2 traces are re-recorded from their scripts), C11 (a), C12 (the limits as listed) and
C13 (a).  Implementation follows section 12's order.

Later rulings of the same day:

- **C14 (a).**  Text declares its fit, `Fit = OneLine | Ellipsis | Wrap(n)`; widget labels are `OneLine`; any other text
  that does not fit its box is a named `text-overflow` finding of the layout check (4.4).  `std.ui` gains the `Grid`,
  `Flow` and `Overflow` containers.  Sizing from content is implemented in step 3 of section 12 as designed.
- **C15 (d): `Click(id: u32, info: ClickInfo)`.**
  - `ClickInfo(button: MouseButton, count: u8, mods: Mods, source: ClickSource)`, a record, so a field can be added
    later without a new event.
  - `MouseButton = Primary | Secondary | Middle | Back | Forward`; `count` is 1 for a single click, 2 for the second
    click of a double click, 3 for a triple (the first click of a double click arrives as its own click, count 1).
  - `Mods(shift, alt, primary, platform: bool)`: `primary` is Ctrl on Windows and Linux and Command on macOS, `platform`
    the other of the two.  The egui host derives both from egui's `command`, `ctrl` and `mac_cmd`, by which of Ctrl and
    Command `command` follows, so a recorded input gives the same value on every machine (the replay-platform rule of
    section 14 still applies); egui does not report the Windows logo key, so `platform` is false on Windows and Linux.
  - `ClickSource = Mouse | Pen | Touch | Keyboard`.  Enter or Space on a focused control is a click with source
    `Keyboard`, button `Primary`, count 1.  A pointer click while a touch is down is `Touch`.  egui does not tell a pen
    from a mouse, so the egui host reports no `Pen` yet.
  - The transcript line is `click ID` for a plain primary single mouse click; each field that differs from that is
    appended, `button B`, `count N`, `mods M+M` (names `shift`, `alt`, `primary`, `platform`), `source S`, in that order.
  - Applications: Eidovra reads `mods.primary` for Ctrl/Command-click (Toggle) and `mods.shift` for Shift-click
    (Range); a `Secondary` click routes to the control's context menu; a `Primary` click with count 2 is the rename
    gesture where a row can be renamed.
- **Lag gate (WG-6889).**  The gated latency is p95, over every sample of the scripted interactions, from the app
  receiving the event (the host hands the frame's input to the program) to the presentation of the frame that shows it:
  at most one refresh interval, 16.7 ms at 60 Hz.  Sample-to-screen (from the recorded sample time) is reported beside
  it with no gate; the vsync floor makes it about 1.5 frames.  `scripts/stroke-latency.py` reports both and gates the
  first; the timed check of 10.2 uses it.

## 14. Adversarial review

Fixed in the document:

| Finding | Handling |
|---|---|
| Fuel, stack and depth are consumed only on a cache miss, so a view could fault with an empty cache and not with a warm one | 5.3 item 7: an entry records its profile and a hit charges it; `recursion.stack` is never cached |
| Constants (H6) are paid for by whoever uses them first, so fuel depends on history | 5.3 item 8: own counters, charged to no caller; no bounded recursion from a constant |
| Stack guard measured against the thread base differs between the windowed and the headless host | 7.2: relative to the entry of the root call, 32 MiB budget |
| Fuel only on tail loops: nested folds, huge tabulate, branching bounded recursion and bulk copies were unbounded in work | 7.2: fuel per element, per bounded entry and per 64 bytes of bulk copy |
| Fault report from a view depended on cache hits | 7.3: reported from the tree difference, at most one per frame |
| `Fault` could not name the failed job, so state could not clear it | `Fault` gains `job`; ids nonzero (3.2, 7.3) |
| Faults in commands, init, first frame, workers had no rule; "all or nothing" ignored commands of earlier steps | 7.3: atomicity stated precisely, `Fault` phase 3, init fault screen, guarded entries listed |
| Recursive `Drop`, `same`, conversion and layout can overflow the host stack on deep data | 5.3 item 2 (iterative, capped `same`), 7.3 (depth and node limits in `validate`), 7.4 (iterative `Drop`) |
| Allocation aborts under many allocations; panic hook, `extern "C"`, `process::exit` | 7.2 `alloc.total`; 7.3 build check and hook rule; the rest is OPEN 1 |
| Scroll offsets and keyed state depend on painted frames and animation | 4.2 item 4: animation off, aging by view evaluations only |
| Layout inputs and pointer floats | 4.2 rules (a) to (c): size and pixels per point recorded, integer arithmetic from the host edge, clip-aware hit tests |
| Events deferred past the 256 cap could be hit-tested against a different layout | 9.1: resolved on receipt |
| Order of fault, timer, job, I/O and platform inputs within a frame was open | 8.2: one total, recorded order; progress rules; replay `job-missing` |
| Cancel versus an ended but undelivered job; duplicate ids; progress after cancel | 8.3, 8.6, 7.3 (id free after delivery) |
| Save cut off at exit; two writes racing | 8.5: one FIFO I/O thread, drain at `Quit` |
| `same` on closures, floats, NaN, `-0.0`, code addresses merged by the linker, generic instances | 5.3 items 2 and 3 |
| Entries pin documents; children of a hit were evicted | 5.2 H2 (children marked used, entry cap), 5.3 note |
| Closures in data, partial application, higher-order primitives, `lazy`, mutual recursion through lambda nodes, constants in cycles | 7.1 call graph and the stricter tail-only rule |
| Dead-branch `fail` or hole, polymorphic recursion, parallel move in loop lowering, `bounded` bounds | 7.1 (no pruning, `totality.instances`, parallel move, least `N`) |
| Section numbers pointed at 12 for the owner choices, `Wheel` of C5 lacked `scale` | corrected |

Resolved after the review (by the design's author):

| Open item | Handling |
|---|---|
| Live-memory exhaustion by steady growth | stated as not contained (7.4) and made an owner choice, C13 in section 13, recommendation (a) |
| Stack overflow in a long non-recursive chain | 7.2: the stack guard also at every definition deeper than 256 calls from a root (`call.stack`) |
| Replay across operating systems, fonts and pixels per point | a stated limit: format 3's header records the operating system, the pixels per point and the host's `sourceSha256` (which pins the fonts); a replay under another value of any of them is refused (`refused:replay.platform`), never silently different |
| A host defect or a failed panic hook ends the process | a stated limit (7.4): host defects are the host's tests' to find, not the program's; the crash flush runs first |

Nothing is left open in the design apart from the owner's choices of section 13.
