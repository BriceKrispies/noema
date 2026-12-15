# Criterion harness: fixtures, domains, apply and observe (WG-6982)

The one vocabulary a `formal` criterion of the rule layer uses besides the definitions it checks. The design, its rules
and its measurements are `docs/design/criterion-harness.md`; this file holds the definitions. A criterion names nothing
outside this file, the definitions of the specification, the primitives of `traceability/mechanical-forms.md` section 2,
and the `oracle` definitions of its own area.

This file contains example identifiers and is exempt from the identifier rules of `traceability/identifiers.md`, as that file is.

## 1. Fresh, the replica and the envelope

`fx.fresh` is the application state after launch: the state of `app.step` applied to `app.init` and the `Started` event,
which is the blank document of ADR-1550 (a project `Project`, an activated sprite document `Sprite`, a 64 x 64 RGBA sprite, ADR-1644).
It is the start state `Fresh` of a behaviour scenario (`docs/design/behaviour-scenarios.md` section 4). The entropy of the
`Started` event is 0. The replica is the window's own, `app.replica_value(fx.fresh_window)`, and the envelopes of a fixture
are numbered from the window's counter `next_command`, as the application's envelopes are (`architecture/runtime.md`,
`app.envelope`; ADR-1645 decision 11). `fx.envelope(N, C)` is the envelope of the fixture's command number `N`, counted from 0.

```noema fx.base
def fx.fresh_window :: app_window.
fx.fresh_window := fst(app.step(app.init, 0, Started(0))).

def fx.fresh :: app_state.
fx.fresh := app(fx.fresh_window).

def fx.replica :: replica_id.
fx.replica := app.replica_value(fx.fresh_window).

def fx.envelope :: int -> command -> command_envelope.
fx.envelope(N, C) := CommandEnvelope(CommandId(next_command(fx.fresh_window) + N), ActorId("user"), fx.replica, Timestamp(0), None(), Execute(), C).

def fx.project_new :: project_name -> command.
fx.project_new(N) := Project(New(N)).

def fx.document_create :: id(project) -> document_name -> document_kind -> str -> command.
fx.document_create(P, N, K, D) := Document(Create(P, N, K, D)).

def fx.above :: id(layer) -> layer_placement.
fx.above(L) := Root(Some(L)).
```

## 2. Apply

A command is applied by its table function (`traceability/mechanical-forms.md` section 3.3), with `fx.replica` as its replica:
`cmd:draw.stroke(Target, Points, Payload, fx.replica, State)`. An accepted command is then finished as the application
finishes it, by `transition.finish` (`architecture/transition.md`; `app.accepted` of `architecture/runtime.md`): the
composites are refreshed, the epochs stamped, the wake armed and the finalisation effects appended. `fx.next`, `fx.after` and
`fx.effects` apply it (ADR-1645 decision 11), so a fixture state is a state the application reaches by the same commands. Its receipt is `cmd:<id>.result` with the same arguments: the
`Result` value of the row that decided, or the error code. `fx.next` is the state after a command that a fixture expects to
succeed. A refusal inside a fixture is a named failure (`fixture.step-refused`), never a value: the runner reports it against
the fixture (design section 3.2, rule F2), not as a verdict of the criterion. `fx.effects` is the effect list of an accepted
command and, like `fx.after`, is undefined after a refusal: a refusal carries no effect list, so returning `[]` there would make
"a refused command has no effects" true by the harness's own definition (design section 13, finding 2).

```noema fx.apply
def fx.next :: result(pair(app_state, array(effect)), str) -> app_state.
fx.next(R) := case(R, [ Ok(P) => fst(fx.finish(P)), Err(_) => unreachable("fixture.step-refused") ]).

def fx.finish :: pair(app_state, array(effect)) -> (app_state, array(effect)).
fx.finish(P) := transition.finish(fst(P), snd(P)).

def fx.effects :: result(pair(app_state, array(effect)), str) -> array(effect).
fx.effects(R) := case(R, [ Ok(P) => snd(fx.finish(P)), Err(_) => unreachable("fixture.effects-of-refusal") ]).

def fx.refused :: result(pair(app_state, array(effect)), str) -> str.
fx.refused(R) := case(R, [ Ok(_) => "", Err(C) => C ]).

def fx.created_project :: result(project_created, str) -> id(project).
fx.created_project(R) := case(R, [ Ok(P) => project(P), Err(_) => unreachable("fixture.step-refused") ]).

def fx.created_document :: result(document_created, str) -> id(document).
fx.created_document(R) := case(R, [ Ok(D) => document(D), Err(_) => unreachable("fixture.step-refused") ]).

def fx.created_sprite :: result(sprite_receipt, str) -> sprite_receipt.
fx.created_sprite(R) := case(R, [ Ok(S) => S, Err(_) => unreachable("fixture.step-refused") ]).

def fx.created_layer :: result(layer_receipt, str) -> id(layer).
fx.created_layer(R) := case(R, [ Ok(L) => layer(L), Err(_) => unreachable("fixture.step-refused") ]).

def fx.some_id :: option(id(layer)) -> id(layer).
fx.some_id(O) := case(O, [ Some(I) => I, None() => unreachable("fixture.receipt-without-id") ]).
```

## 3. Fixtures

A fixture is a start state reached only by commands from `fx.fresh`, with the handles a criterion needs, taken from the
receipts of the commands that created them. A fixture block calls only `cmd:` and `qry:` functions, their `.result`, the
definitions of sections 1 and 2, constructors and literals (design rule F1). Each fixture has a behaviour scenario that reaches
the same state by user input and the literal facts both realisations must show (design section 3.3).

### type:FixtureSprite

- **Owner:** VER

```rust
pub struct FixtureSprite {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub frame: Id<Frame>,
    pub layer: Id<Layer>,
    pub layers: Vec<Id<Layer>>,
}
```

`fixture.sprite(Size, Mode)` is a new project `Fixture` with a sprite document `Fixture sprite` holding one sprite of size `Size`
in colour mode `Mode`, pixel ratio 1:1 and a transparent background; the sprite's first layer, first frame and their cel are
the stroke target (`fixture.target`). `fixture.sprite_layers(Size, Mode, Names)` adds one image layer per name, in order, each
created above the previous one; `layers` lists the first layer and then the added ones.

```noema fixture.sprite
def fixture.project_name :: project_name.
fixture.project_name := ProjectName("Fixture").

def fixture.document_name :: document_name.
fixture.document_name := DocumentName("Fixture sprite").

def fixture.sprite :: sprite_size -> color_mode -> fixture_sprite.
fixture.sprite(Size, Mode) :=
    S0 is fx.fresh,
    NewP is fx.project_new(fixture.project_name),
    P is fx.created_project(cmd:project.new.result(fixture.project_name, fx.envelope(0, NewP), fx.replica, S0)),
    S1 is fx.next(cmd:project.new(fixture.project_name, fx.envelope(0, NewP), fx.replica, S0)),
    NewD is fx.document_create(P, fixture.document_name, Sprite(), ""),
    D is fx.created_document(cmd:document.create.result(P, fixture.document_name, Sprite(), "", fx.envelope(1, NewD), fx.replica, S1)),
    S2 is fx.next(cmd:document.create(P, fixture.document_name, Sprite(), "", fx.envelope(1, NewD), fx.replica, S1)),
    R is fx.created_sprite(cmd:sprite.create.result(D, SpriteName("Sprite"), Size, Mode, PixelRatio(1, 1), None(), fx.replica, S2)),
    S3 is fx.next(cmd:sprite.create(D, SpriteName("Sprite"), Size, Mode, PixelRatio(1, 1), None(), fx.replica, S2)),
    L is fx.some_id(layer(R)),
    FixtureSprite(S3, D, sprite(R), fx.some_frame(frame(R)), L, [L]).

def fx.some_frame :: option(id(frame)) -> id(frame).
fx.some_frame(O) := case(O, [ Some(I) => I, None() => unreachable("fixture.receipt-without-id") ]).

def fixture.add_layer :: fixture_sprite -> layer_name -> fixture_sprite.
fixture.add_layer(F, Name) :=
    Flags is LayerFlags(true, false, false, false, false, false, false, false, false),
    Above is fx.above(array.at(layers(F), array.len(layers(F)) - 1)),
    L is fx.created_layer(cmd:layer.create.result(document(F), sprite(F), Image(), Name, Above, Flags, 255, Normal(), fx.replica, state(F))),
    S is fx.next(cmd:layer.create(document(F), sprite(F), Image(), Name, Above, Flags, 255, Normal(), fx.replica, state(F))),
    FixtureSprite(S, document(F), sprite(F), frame(F), layer(F), array.concat(layers(F), [L])).

def fixture.sprite_layers :: sprite_size -> color_mode -> array(layer_name) -> fixture_sprite.
fixture.sprite_layers(Size, Mode, Names) := array.fold(fixture.add_layer, fixture.sprite(Size, Mode), Names).

def fixture.target :: fixture_sprite -> draw_target.
fixture.target(F) := Cel(CelTarget(sprite(F), frame(F), layer(F))).

def fixture.target_on :: fixture_sprite -> id(layer) -> draw_target.
fixture.target_on(F, L) := Cel(CelTarget(sprite(F), frame(F), L)).
```

### 3.1 Strokes on a fixture

A stroke is applied to a fixture the way the canvas submits it: the payload's target is the fixture's cel, and the points are
the payload's own (`cmd:draw.stroke(target(P), points(P), P, Replica, State)`, mechanical-forms section 3.3). `fx.stroke_on`
puts a payload on a target and changes nothing else. `fx.mouse_points(Cells)` is a mouse gesture through pixel centres: the
first sample `Down`, the last `Up`, the others `Move`, pressure `1.0` (stroke-model section 1: "mouse input is always 1.0"),
no tilt, not the eraser end, 16 ms apart. A criterion about phases, pressure, tilt or timing quantifies over `stroke_sample`
itself instead. `fx.after(R, S)` is the state after an accepted command and is undefined after a refusal: returning `S` there would
make "a refused command leaves the state unchanged" true by the harness's own definition. That claim belongs to the
transition (`app.step` keeps the state when the command table answers `Err`, architecture/transition.md) and is checked
there once, through the app root, not restated per command. `fx.with_points`, `fx.with_tool`, `fx.with_settings`, `fx.with_sample` and `fx.sample_*` replace one field of a payload or a
sample and keep every other field: they are record updates, written out because the forms have no update syntax (owner
question 6). `fx.stroke_input(F, Tool, Colour, Cells)` is the payload of `Tool` with the tool's current settings and the
current symmetry, both read through `qry:tool.list` and `qry:tool.state`, the primary button, no library brush body, open,
unrotated, seed 0, the same end colour and no tiling.

```noema fx.stroke
def fx.stroke_on :: draw_target -> stroke_input -> stroke_input.
fx.stroke_on(T, P) := StrokeInput(T, tool(P), settings(P), symmetry(P), colour(P), button(P), brush_body(P), points(P),
                                  closed(P), rotation(P), seed(P), colour_end(P), tiled(P)).

def fx.stroke :: fixture_sprite -> stroke_input -> result(pair(app_state, array(effect)), str).
fx.stroke(F, P) :=
    Q is fx.stroke_on(fixture.target(F), P),
    cmd:draw.stroke(target(Q), points(Q), Q, fx.replica, state(F)).

def fx.stroke_receipt :: fixture_sprite -> stroke_input -> result(draw_receipt, str).
fx.stroke_receipt(F, P) :=
    Q is fx.stroke_on(fixture.target(F), P),
    cmd:draw.stroke.result(target(Q), points(Q), Q, fx.replica, state(F)).

def fx.preview :: fixture_sprite -> stroke_input -> result(draw_preview, str).
fx.preview(F, P) :=
    Q is fx.stroke_on(fixture.target(F), P),
    qry:draw.preview(target(Q), points(Q), Q, state(F)).

def fx.after :: result(pair(app_state, array(effect)), str) -> app_state -> app_state.
fx.after(R, S) := case(R, [ Ok(P) => fst(fx.finish(P)), Err(_) => unreachable("fixture.after-refused") ]).

def fx.mouse_sample :: int -> int -> (int, int) -> stroke_sample.
fx.mouse_sample(N, I, C) :=
    StrokeSample(f64.of_int(fst(C)) + 0.5, f64.of_int(snd(C)) + 0.5, 1.0, fx.mouse_phase(N, I), (0.0, 0.0), false, I * 16000).

def fx.mouse_phase :: int -> int -> pointer_phase.
fx.mouse_phase(N, I) := ( I == 0 -> Down() ; ( I == N - 1 -> Up() ; Move() ) ).

def fx.mouse_points :: array((int, int)) -> array(stroke_sample).
fx.mouse_points(Cs) := array.tabulate(array.len(Cs), fx.mouse_sample_at(Cs)).

def fx.mouse_sample_at :: array((int, int)) -> int -> stroke_sample.
fx.mouse_sample_at(Cs, I) := fx.mouse_sample(array.len(Cs), I, array.at(Cs, I)).

def fx.with_points :: stroke_input -> array(stroke_sample) -> stroke_input.
fx.with_points(P, Pts) := StrokeInput(target(P), tool(P), settings(P), symmetry(P), colour(P), button(P), brush_body(P), Pts,
                                      closed(P), rotation(P), seed(P), colour_end(P), tiled(P)).

def fx.with_tool :: stroke_input -> tool_id -> stroke_input.
fx.with_tool(P, T) := StrokeInput(target(P), T, settings(P), symmetry(P), colour(P), button(P), brush_body(P), points(P),
                                  closed(P), rotation(P), seed(P), colour_end(P), tiled(P)).

def fx.with_settings :: stroke_input -> tool_settings -> stroke_input.
fx.with_settings(P, S) := StrokeInput(target(P), tool(P), S, symmetry(P), colour(P), button(P), brush_body(P), points(P),
                                      closed(P), rotation(P), seed(P), colour_end(P), tiled(P)).

def fx.with_sample :: stroke_input -> int -> stroke_sample -> stroke_input.
fx.with_sample(P, I, S) := fx.with_points(P, array.set(points(P), I, S)).

def fx.with_rotation :: stroke_input -> f64 -> stroke_input.
fx.with_rotation(P, R) := StrokeInput(target(P), tool(P), settings(P), symmetry(P), colour(P), button(P), brush_body(P), points(P),
                                      closed(P), R, seed(P), colour_end(P), tiled(P)).

def fx.cells_n :: int -> array((int, int)).
fx.cells_n(N) := array.tabulate(N, fx.cell_cycle).

def fx.cell_cycle :: int -> (int, int).
fx.cell_cycle(I) := (I rem 32, (I / 32) rem 32).

def fx.brush_is :: brush_choice -> built_in_shape -> int -> bool.
fx.brush_is(B, Shape, D) := case(source(B), [ BuiltIn(X) => shape(X) == Shape and diameter(X) == D, Library(_) => false ]).

def fx.dynamic_off :: dynamic -> bool.
fx.dynamic_off(D) := case(source(D), [ None() => true, _ => false ]).

def fx.dynamics_off :: dynamics_settings -> bool.
fx.dynamics_off(D) := fx.dynamic_off(size(D)) and fx.dynamic_off(shape(D)) and fx.dynamic_off(ink_alpha(D)) and fx.dynamic_off(gradient(D)).

def fx.sample_phase :: stroke_sample -> pointer_phase -> stroke_sample.
fx.sample_phase(S, Ph) := StrokeSample(x(S), y(S), pressure(S), Ph, tilt(S), eraser(S), t_us(S)).

def fx.sample_tilt :: stroke_sample -> (f64, f64) -> stroke_sample.
fx.sample_tilt(S, T) := StrokeSample(x(S), y(S), pressure(S), phase(S), T, eraser(S), t_us(S)).

def fx.sample_eraser :: stroke_sample -> bool -> stroke_sample.
fx.sample_eraser(S, E) := StrokeSample(x(S), y(S), pressure(S), phase(S), tilt(S), E, t_us(S)).

def fx.sample_eraser_on :: stroke_sample -> stroke_sample.
fx.sample_eraser_on(S) := fx.sample_eraser(S, true).

def fx.sample_xy :: stroke_sample -> f64 -> f64 -> stroke_sample.
fx.sample_xy(S, X, Y) := StrokeSample(X, Y, pressure(S), phase(S), tilt(S), eraser(S), t_us(S)).

def fx.settings :: app_state -> tool_id -> tool_settings.
fx.settings(S, T) :=
    Ts is obs.tool_settings(S, T),
    ( array.len(Ts) == 0 -> unreachable("fixture.no-tool-settings") ; array.at(Ts, 0) ).

def fx.symmetry :: app_state -> symmetry_settings.
fx.symmetry(S) := case(qry:tool.state(S), [ Ok(T) => symmetry(T), Err(_) => unreachable("fixture.no-tool-state") ]).

def fx.stroke_input :: fixture_sprite -> tool_id -> pixel_value -> array((int, int)) -> stroke_input.
fx.stroke_input(F, Tool, Colour, Cells) :=
    StrokeInput(fixture.target(F), Tool, fx.settings(state(F), Tool), fx.symmetry(state(F)), Colour, Primary(), None(),
                fx.mouse_points(Cells), false, 0.0, Seed(0), Colour, Off()).
```

## 4. Observe

A criterion of the rule layer observes an application state only through `qry:` functions, a command's result (`Ok` or the
error code), its receipt (`cmd:<id>.result`) and its effects (design rule O1). The definitions below are those queries, named
for the uses the criteria share; each reads the state through one `qry:` function and nothing else.

```noema obs
def obs.pixel :: app_state -> fixture_sprite -> id(layer) -> i32 -> i32 -> result(pixel_value, str).
obs.pixel(S, F, L, X, Y) := qry:color.sample(sprite(F), frame(F), Layer(), Some(L), X, Y, S).

def obs.composite :: app_state -> fixture_sprite -> i32 -> i32 -> result(pixel_value, str).
obs.composite(S, F, X, Y) := qry:color.sample(sprite(F), frame(F), VisibleComposite(), None(), X, Y, S).

def obs.layer_image :: app_state -> fixture_sprite -> id(layer) -> int -> int -> array(result(pixel_value, str)).
obs.layer_image(S, F, L, W, H) := array.tabulate(W * H, obs.pixel_index(S, F, L, W)).

def obs.pixel_index :: app_state -> fixture_sprite -> id(layer) -> int -> int -> result(pixel_value, str).
obs.pixel_index(S, F, L, W, I) := obs.pixel(S, F, L, I rem W, I / W).

def obs.tool_settings :: app_state -> tool_id -> array(tool_settings).
obs.tool_settings(S, T) := case(qry:tool.list(S), [ Ok(Ts) => array.filter(Ts, X => tool(X) == T), Err(_) => [] ]).

def obs.layers :: app_state -> fixture_sprite -> result(array(layer_node), str).
obs.layers(S, F) := qry:layer.tree(sprite(F), S).
```

## 5. Bounded domains

A quantifier may range over a refinement of a type (`traceability/mechanical-forms.md` section 10.2):

| Form | Values |
|---|---|
| `range(T, Lo, Hi)` | the values of the integer type `T` (or `f64`) from `Lo` to `Hi`, both included; `Lo` and `Hi` are literals, limits or their arithmetic |
| `one_of(T, [V1, .., Vn])` | exactly the listed values of `T` |
| `array(R, Lo, Hi)` | arrays of `Lo` to `Hi` elements, each in `R` (a type or a refinement) |
| `(R1, R2)` | pairs whose elements lie in `R1` and `R2` |

`all(X, R, S)` means `all(X, base(R), holds(in(R, X)) => S)`, and the runner draws its cases inside `R`. The evidence states
the number of cases: `exhaustive` (every value; the runner refuses it when the domain is larger than its budget) or
`sampled(N)` (N cases drawn by the runner from the domain, boundary values first). A domain is never written as a generator
definition; the generator of a type is the runner's (design section 4).
