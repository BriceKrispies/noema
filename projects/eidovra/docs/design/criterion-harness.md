# One harness vocabulary for the formal criteria (WG-6982)

Status: design, with the vocabulary and the translator forms implemented on branch `wg-6982` and one area piloted.
It is the rule layer's half of the work. The behaviour layer is `docs/design/behaviour-scenarios.md` (WG-6969, approved),
and the two layers share one fixture library (section 3). The runner is WG-6965 (`noema-lang props`,
`tools/eidovra-spec/run_criteria.py` on branch `wg-6965`). Section 11 lists the questions that need the owner.

Files:
- `spec/verification/criterion-harness.md`: the vocabulary as spec definitions. They translate with no hole.
- `tools/noema_forms.py`, `tools/eidovra-spec/translate.py`, `tools/specval.py`: the bounded domains, `sampled(N)`, and the
  receipt function `cmd:<id>.result`.
- `docs/criterion-harness/names.py`, `sample.py`, `sample-300.jsonl`, `measure-300.tsv`: the measurement of section 9.

## 1. The problem, measured

Measured by `names.py` over the translation of master `d1257d1a`:

| Measure | Count |
|---|---|
| AC and INV sections with a `formal` block | 4,307 |
| with at least one name or quantified type that nothing defines | 4,176 (97%) |
| distinct undefined names | 13,242 |
| of those, used by exactly one criterion | 11,600 (88%) |
| of those, used by five or more criteria | 238 |
| distinct `gen.*` generators named, none defined | 2,084 |
| distinct quantified types that nothing defines (`ase_stroke_case`, `text_line_case`, ...) | 2,438 |
| criteria that quantify over `app_state` or a `*_case` record carrying an arbitrary state | 1,709 |
| criteria that read an internal definition taking `app_state` (not a `cmd:`/`qry:`) | 304 |
| criteria that name any `cmd:` or `qry:` function | 527 |
| criteria with every name defined | 131 |

WG-6972 counted about 3,200 names in its first-hole report. The figure here counts every name in every block, not only the
first hole, so it is larger.

Two defects come from the same root.

1. **Invented names.** The formalisation pass wrote each criterion against a harness it imagined. It invented a case type, a
   generator and "state after" helpers per criterion. Filling the names one at a time (WG-6972) reproduces that harness in
   the spec, one definition per criterion.
2. **Tautologies and weakening.** When a person or agent fills a name that has no independent meaning, they write it from
   the criterion that uses it. WG-6972's review removed 26 such helpers (`spray.diameter`, `symmetry.mirror_value`,
   `tool.variants` and others). Each made its criterion true by its own definition. Where a name could not be filled, the
   criterion was quietly cut down instead. For example, the receipt conjunct of AC-ASE-1464.4 was dropped from
   `Ok(state, receipt, [])`.

Underneath both is an arbitrary `AppState` drawn by a generator (`type:AseStrokeCase :: Mk(state: AppState, replica, payload)`).
Such a state is not reachable by any command. A property over it is either vacuous, because the state is never valid, or it
needs a harness that builds valid states from internals. That harness is the invented-names problem again.

## 2. Scope: the rule layer, in two shapes

| Shape | Subject | Inputs | Observed through |
|---|---|---|---|
| **Function rule** | a pure domain definition (`stroke.sample_path`, `units.substep_length`, a blend) | values of its parameter types, from bounded domains | its value, compared with a literal, a relation between its own values at different inputs, or an oracle |
| **State rule** | a `cmd:` or `qry:` function | a fixture (a state reached by commands) and payload values from bounded domains | the command's result, receipt and effects, and `qry:` functions on the state after it |

A criterion about what a person sees or does is a behaviour claim. It is checked by a scenario (WG-6969), not here. A
criterion about the repository (a lint, a crate edge) is `static(Tool)` evidence and is out of scope.

**What a rule-layer verdict means.** The criteria evaluate the specification's definitions, which the application is
generated from. A pass says that the definitions satisfy the rule. It reaches the built application only through the
compiler's agreement with the definitions, which is Noema's emit agreement and not this layer's concern. Mutation (rule R5) is
applied to those same definitions. A killed mutant therefore means: had the application been generated from this wrong
definition, the criterion would have failed. The rule layer cannot see a mistake that is in both the definition and the
criterion's text, for example a formula copied wrongly from pixel editor into both. The behaviour layer covers that with expectations whose basis is
`FromReference` (behaviour-scenarios C5).

**The circle, and what breaks it.** The app is generated from the definitions the criteria check. So a criterion whose
expected side is itself a spec definition holds by construction, except where mutation separates the two sides. R6
grounding does not break this. It says only that the app uses the definition, not that anything outside the spec agrees
with it. Four things do break it, and the rule layer needs all of them:
- literal expectations from the text (R7);
- oracles with their own published vectors (R3);
- fixture facts that a scenario confirms on the built app (section 3.3, F6);
- a differential run, in which the same criteria are evaluated against the emitted application through its public entry
  as well as against the definitions (owner question Q14).

A criterion with none of these is a consistency check between two spec texts, and it is reported as one (R7).

## 3. Fixtures

### 3.1 Definition

A **fixture** is a named start state, reached only by applying commands to `fx.fresh`, together with the handles (ids) a
criterion needs. The handles are taken from the receipts of the commands that created them. A fixture is a
definition in a `noema fixture.<name>` block of `spec/verification/criterion-harness.md` or of an area's own file:

```noema
def fixture.sprite :: sprite_size -> color_mode -> fixture_sprite.
fixture.sprite(Size, Mode) :=
    S0 is fx.fresh,
    P  is fx.created_project(cmd:project.new.result(fixture.project_name, fx.envelope(NewP), fx.replica, S0)),
    S1 is fx.next(cmd:project.new(fixture.project_name, fx.envelope(NewP), fx.replica, S0)),
    ...
    FixtureSprite(S3, D, sprite(R), fx.some_frame(frame(R)), L, [L]).
```

- **`fx.fresh`** is `app(fst(app.step(app.init, 0, Started(0))))`: the application's own root (`app.step`) applied to
  the launch event. That is the blank document of ADR-1550, and it is exactly the scenario start state `Fresh`. Nothing else
  in the vocabulary builds a state. `app.init` and `app.step` are public: they are the roots the host calls, and
  `Started(0)` is a host input the host may send (entropy 0). The accessor `app(..)` reads a field of the window record.
  That is the one window-internal read the vocabulary makes, and F1 names it. It is sound because `AppWindow.app` is the
  state every command reads (`architecture/runtime.md`). Everything after `fx.fresh` is subject to F4.
- **Parameterised fixtures** take their parameters from bounded domains (section 4). The set of states a criterion covers
  is then the image of those domains under real commands: `all(W, range(u32, 1, 256), .. fixture.sprite(SpriteSize(W, H), Rgba()) ..)`.
  This replaces every `gen.*` that drew an `AppState`.
- **Handles are receipts.** `cmd:<id>.result(Args)` is the `Result` value of the row of the table that decided, or the
  error code (section 5). For a create command it is the id the command reports, as the MCP and CLI callers receive it.
  No fixture reads an internal id allocator.

### 3.2 Rules of a fixture block (checked by the translator)

- **F1. Commands only.** A fixture block calls only:
  - `cmd:`, `qry:` and `cmd:<id>.result` functions;
  - the `fx.*` definitions;
  - other `fixture.*` definitions;
  - constructors, literals and the primitives of mechanical-forms section 2.

  A call of any other definition is refused (`fixture.internal-call`). This is what keeps a fixture independent of the
  internals a criterion checks. `fx.*` itself is held to the same rule: its only non-constructor calls are `app.step` and
  `app.init`, the application's roots, and `app.replica_value` and `transition.finish`, the parts of the application's
  command path it applies (F4).
- **F2. Failure is named.** A step that a fixture expects to succeed is wrapped in `fx.next`. A refusal there is the named
  failure `fixture.step-refused`. The runner reports `fixture-broken:<fixture>:<code>` for every criterion that uses the
  fixture (one finding, against the fixture), never `pass` or `fail` of those criteria.
- **F3. No fixture from the application's files.** A fixture is a state, not a file. A file a criterion reads (a format
  sample) is a test-data vector with a provenance record (`verification/test-data.md`, behaviour-scenarios C6). It is never
  bytes that Eidovra saved.
- **F4. The app's command path, not only the table (decided: ADR-1645 decision 11, Q11 (a); the vocabulary applies it).** The app applies an accepted command
  through `transition.finish` (`app.accepted`, `architecture/runtime.md`): the composites are refreshed (step 5d), the
  epochs advance, the wake is armed and the finalisation effects follow. Its envelopes carry `next_command`, a counter, and
  the replay guard (transition rule E4) refuses a repeated `CommandId` per actor. The vocabulary first applied the
  table function alone, with `CommandId(1)` in every envelope and `fx.replica` copied from the formula of
  `app.input_step`, so a fixture state after its first command was not a state the app reaches by those commands. Now
  `fx.next`, `fx.after` and `fx.effects` follow an `Ok` with `transition.finish`, `fx.envelope(N, C)` numbers envelopes from
  the window's `next_command`, and `fx.replica` is `app.replica_value(fx.fresh_window)`. A criterion that still applies a
  `cmd:` table directly and observes the composite or the effects reads a state the app never shows. The validator lists it
  (`criterion.table-path-observation`, AC-VER-023.6), and its pass is not counted.
- **F5. A fixture is a state.** A `fixture.<name>` definition returns `fixture_sprite` (or another fixture record with a
  `state` field) and takes no `app_state` parameter. Value builders (a colour from channels, a ramp, a payload with one
  field replaced) are `fx.*` definitions in `spec/verification/criterion-harness.md` only, where one review covers them.
  An area-local `fixture.*` that returns a value, or that takes an `app_state`, is refused (`fixture.not-a-state`). The
  pilot has both kinds: `fixture.colour`, `fixture.ramp`, `fixture.text_rgba` return values, and `fixture.fill_settings`
  and `fixture.gradient_settings` take an `app_state` (`fill-gradient-effects.md`). Without F5, an area-local
  `fixture.*` block is the fourth place for a per-criterion helper that R1 says does not exist.
- **F6. No pass on an unchecked fixture.** A criterion's `pass` counts only when every fixture it starts from has its
  `FIX-` record, its `AC-VER-FIX-<n>` criterion passing and its setup scenario. Otherwise the verdict is
  `pass-unanchored-fixture`. On this branch no fixture has a record: `FIX-`, `AC-VER-FIX` and `SCN-FIX` occur only in this
  design. A fixture built with the command a criterion checks (`fixture.painted` is built with `cmd:draw.stroke` through
  `fixture.paint_dot`) co-varies with that command, so its facts are the only anchor its start state has.

### 3.3 One library for both layers

Each fixture has two realisations and one list of facts:

| Part | Rule layer | Behaviour layer |
|---|---|---|
| realisation | the `fixture.<name>` definition (commands) | a setup scenario `SCN-FIX-<n>` (user input from `Fresh`) |
| start form | `fixture.<name>(Args)` in the statement | `start: After(SCN-FIX-<n>)` |
| facts (literals) | checked by the fixture's own criterion `AC-VER-FIX-<n>`, through `qry:` | the `Expect` steps of the setup scenario |

The facts are literals written from the fixture's title, for example "layers `Layer 1`, `A`, `B` top to bottom, 32 x 32, RGBA,
every pixel of every layer transparent". Both realisations must show them. The command realisation and the input
realisation are independent ways to the same state, at the points where both exist. A fixture that the application builds
wrongly at such a point fails in at least one layer. Where the two layers need different parameter
values (a scenario has one window, a criterion a domain), the setup scenario realises one point of the domain, the
default arguments, and the facts are stated for that point. Every other point of a parameterised fixture is checked only
by its `AC-VER-FIX` criterion, through `qry:` functions generated from the same spec. So the cross-check covers the
default point, not the domain. Each fixture therefore states its facts as a function of its parameters with literal
values at the domain's ends too (for `fixture.sprite`: size 1 x 1 and the largest size a criterion uses), and the setup
scenario is repeated at those ends where the New sprite form can reach them.

The record that ties the two together (until WG-6946 puts it in the store, a `fixture` block in the area file):

```noema
record FIX-SPRITE-LAYERS :: fixture{
    title: "A 32 x 32 RGBA sprite in a new project, layers Layer 1, A, B, top to bottom",
    recipe: fixture.sprite_layers(SpriteSize(32, 32), Rgba(), [LayerName("A"), LayerName("B")]),
    scenario: SCN-FIX-0001,
    facts: [ LayerOrder(["B", "A", "Layer 1"]), Size(32, 32), Mode(Rgba), AllTransparent ] }.
```

`facts` is a closed type. Each constructor has one `qry:` reading in the rule layer and one observation in the behaviour layer
(`LayerOrder` to `qry:layer.tree` and to `Order("layers/layer", ..)`). Adding a fact kind adds both readings.

### 3.4 Fixture naming (owner question 3)

A fixture's definition is named by its content (`fixture.sprite_layers`). Its record id takes the scenario-id
pattern `FIX-<WORDS>`, as `SCN-<AREA>-<n>` does.

## 4. Domains: one generator per type, bounded refinements

### 4.1 No generator definitions

The runner draws values of a type itself (`Noema.Sample.check`). It enumerates a small type and, for a large one, takes the
boundary values first and then draws from a seeded stream. Records, arrays and variants are built by running the type's
constructors. So **the generator of a domain type is the runner's, derived from the type**. A criterion never names a
`gen.*` definition. The 2,084 invented generators are replaced by the quantified type and, where the text bounds it, a
refinement. `- **Generator:**` fields of commands (mechanical-forms section 7) stay for the property tests of commands that
already use them. They are not part of a criterion.

### 4.2 Refinements (resolves the bounded-domain question, WG-6972 A2)

| Form | Values | Example |
|---|---|---|
| `range(T, Lo, Hi)` | the integers of `T` (or `f64`) from `Lo` to `Hi`, both included | `range(u32, 30, 1000)` |
| `one_of(T, [V1, ..])` | exactly the listed values | `one_of(int, [8, 12, 16, 24, 32])` |
| `array(R, Lo, Hi)` | arrays of `Lo` to `Hi` elements, each in `R` | `array(range(i32, 0, 31), 1, 64)` |
| `(R1, R2)` | pairs with elements in `R1` and `R2` (for more elements, one `all` per element: the term grammar reads `(A, (B, C))` as a triple, which has no element accessor) | `(range(i32, 0, 31), range(i32, 0, 31))` |

- **Meaning.** `all(X, R, S)` is `all(X, base(R), holds(in(R, X)) => S)`. The translator writes it that way
  (`noema_forms.refinement_guard`), so the claim stays a plain Noema statement and type-checks as before.
- **Sampling.** The bounds go into the evidence row (`exhaustive(domain([R: range(u32, 30, 1000), ..]))`). The runner
  draws inside the domain and never outside it. A guard written by hand as an implication (`holds(30 =< R and ..) => ..`)
  has the same meaning but is sampled over the whole type and is almost always vacuous. Landing lists such guards for
  rewriting.
- **Bounds** are literals, `limit.*` atoms or their arithmetic, so a criterion bounded by a limit moves with it.
- **The three criteria** named by WG-6972 A2 are rewritten on this branch, and each translates with no hole:
  - AC-PHY-003.1 over `range(u32, 30, 1000) x range(u32, 1, 16)`, 15,536 cases, exhaustive;
  - AC-ASE-965.1 over `one_of(int, [8, 12, 16, 24, 32]) x range(int, 0, 8) x range(int, 1, 32) x range(int, 0, 255)`,
    368,640 cases, exhaustive;
  - AC-UI-661.3 over `range(int, 640, 2160) x range(int, 0, 21)`, 33,462 cases, exhaustive. Section 6.4 explains why this
    one also gained literal anchors.

### 4.3 Case counts and coverage

- **Evidence states the count.**
  - `exhaustive`: every value. The runner refuses (`domain-too-large`) when the product of the domain sizes exceeds its
    budget.
  - `sampled(N)` / `sampled(N, "Key")`: N cases from the domain, boundary values first. This new form replaces
    `sampled(gen.X, N)`. It needs no project seed derivation, which removes the runner's `sampled-not-run` refusal.
  - `universal`: a seeded search with the runner's own budget, kept for invariants whose text states no count.
- **G1. Vacuity is a verdict, not a pass.** For a statement `A => B`, the runner counts the cases in which `A` held. Zero is
  `cannot-run: vacuous-domain`. Fewer than 10% of the cases, or fewer than 30 cases when the domain has more than 30
  values, is reported as `thin-domain` beside the pass, for review. A domain that the antecedent rejects almost everywhere
  needs a tighter refinement.
  - **Every implication shape counts.** The pilot writes implications as disjunctions (`array.len(points(P)) \== 2 or ..`,
    AC-ASE-003.2; `.. < 9 or .. < 9 or ..`, AC-ASE-003.4), as `( A -> B ; true )` and as `case` arms that answer `true`
    on `Err`. The translator normalises `\+ A or B`, `X \== c or B`, `( A -> B ; true )` and a `case` arm whose body is the
    literal `true` to `A => B` before G1 counts, so none of them escapes the count.
  - **The refinement guard is not an antecedent.** `all(X, R, S)` elaborates to `holds(in(R, X)) => S`, and the runner
    draws inside `R`, so that guard holds in every case. G1 counts the antecedents inside `S`, never the refinement guard.
- **G2. Row coverage of a table is a verdict.** For a state rule, the runner records which rows of the subject's decision
  table the cases reached. A conjunct that names an outcome (`Ok`, `== ""`, or an error code) must have at least one case
  decided by a row with that outcome. Otherwise it is `cannot-run: row-not-reached:<row>`, also when the conjunct is
  written so that a refusal makes it true. The row histogram is part of the report.

### 4.4 Domains must reach the boundaries the text names

The pilot's domains are narrow in ways the hole counts do not show:

- 184 of the 257 `SpriteSize(..)` uses in the ten pilot files are `SpriteSize(32, 32)`, and most stroke cells are
  `range(int, 0, 31)`. No case is off the canvas, at a negative coordinate or at the clip edge from outside.
- `fx.mouse_points` fixes pressure `1.0`, tilt `(0.0, 0.0)`, eraser `false`, times 16 ms apart, and coordinates at pixel
  centres `k + 0.5`. Every "accepted" case of a validation criterion is one of these. So a mutant that refuses any tilt
  other than zero, or any pressure below 1, survives every criterion that uses the helper.
- AC-ASE-003.4 states "a pressure that varies per point", so that the attributes of the emitting sample and of its
  predecessor differ. With mouse points they are equal, and the off-by-one fault the criterion exists to catch cannot
  change any value.
- The worked example AC-ASE-003.5 and its neighbour AC-ASE-003.1 test the refused side of each bound once, on one side:
  tilt `90.5` and `-90.5`, never an accepted `90.0`; coordinate `65536.5`, never `-65536.5` or an accepted `65536.0`;
  pressure `1.5`, never a negative pressure or an accepted `0.0`; a `t_us` lower than its predecessor, never an equal one.
  The runner's comparison mutant (`>` made `>=`) is killed only by a case on the bound, so it survives here.

Rules:
- **D1. Both sides of every named bound.** For each bound the criterion's text names (an interval, a limit, a size), the
  criterion has a case at the bound on the accepted side and a case just past it on the refused side, for each end of a
  two-sided interval. Landing lists a criterion whose text names a bound with no literal case at it
  (`criterion.bound-untested`).
- **D2. Inputs as varied as the text.** A criterion about attributes that come from samples (pressure, tilt, time,
  eraser) quantifies over `stroke_sample` itself, or uses a pen gesture with varying values, not `fx.mouse_points`. The
  vocabulary needs `fx.pen_points(Cells, Pressures, Tilts, Times)` for that (section 12, step 5).
- **D3. Narrowing is visible.** A rewrite whose domain is narrower than the text (fixed 32 x 32 where the text says any
  sprite, integer cells where it says random positions, fewer cases than it states) is W3 weakening and cannot have the
  status `rewritten`. The runner's `fidelity` command (`run_criteria.py`, branch wg-6965) already compares stated counts
  with the evidence; landing runs it on every changed block. The pilot marks at least six narrowed criteria as rewritten
  (AC-ASE-003.2, 028.1, 028.15, 835.5, 870.6, 1105.4).

## 5. Apply and observe

**Apply.**
- A command is applied by its table function with `fx.replica`: `cmd:draw.stroke(Target, Points, Payload, fx.replica, State)`.
- Its receipt is `cmd:draw.stroke.result(..same..)`. The translator derives it from the same table: the same guards in the
  same order, and in each `ok` row the row's `Result` value (`<cmd>.value.<n>`) in place of the next state. This closes
  WG-6972 A4.
- It exists for the 137 commands whose `Result` names a type, with this branch's change that reads `SpriteReceipt { .. }`
  as the type `SpriteReceipt`. Two more types were declared from the text of their tables (`ProjectCreated`,
  `DocumentCreated`, persistence 4.1).
- **A receipt is not on the app's path yet.** The window path discards the `Result`: `app.lift` keeps only the next state
  and the effects (`architecture/runtime.md`), and no application root reaches a `<table>.value.<n>` definition. A
  criterion about a receipt therefore checks a definition that the translator derived for criteria, which the app does
  not evaluate. That is the `tool.variants` case of R6. Receipt claims are `ungrounded-receipt` until a root that answers
  a caller (the MCP or CLI adapter's reply) reaches `.value.<n>` (owner question Q12).
- A sequence of commands is written with `is` bindings, one state after another, as the fixture of 3.1 does.

**Observe.**
- **O1. Public observations only.** A state rule observes the state after the command only through:
  - the command's result (`Ok` or the error code);
  - its receipt (`cmd:<id>.result`);
  - its effects (`fx.effects`);
  - `qry:` functions, directly or through the `obs.*` definitions, each of which reads one `qry:` and nothing else.
- **O2. No internal state reads (checked statically).** In a criterion, an argument of type `app_state` may be passed only to
  `cmd:`, `qry:`, `fx.*`, `obs.*` and `fixture.*`. A call of any other definition with an `app_state` argument is refused
  (`criterion.internal-state-read`). This retires `draw.applied_state`, `draw.run_state`, `cmd.state_after` and the other
  "state after" helpers. Today 304 criteria use them.
- **Pixels.** Layer pixels are read through `qry:color.sample` (`obs.pixel`, `obs.layer_image`). It is the eyedropper's
  public query, with a `Layer` source and a layer id.

What the vocabulary needs that the spec does not yet have publicly (section 10):
- a query that lists the sprites of a document, for handles of the start state `Fresh`;
- types for the free-form `Result` fields of `qry:project.list` and `qry:document.list`, among the 49 `qry:` tables whose
  `Result` names no type;
- `Result` types for the 195 commands whose `Result` names none (WG-6972 A4 for the commands not covered here).

## 6. The anti-tautology rule

### 6.1 Names a criterion may use

Every name in a `formal` block is in exactly one class. The class is decided by where the name is defined.

| Class | What | Defined in |
|---|---|---|
| **subject** | definitions the application is generated from: `cmd:`, `qry:`, their `.result`, and `noema` blocks of the spec | any spec file |
| **vocabulary** | `fx.*`, `obs.*`, `fixture.*`, refinements, mechanical-forms primitives | `verification/criterion-harness.md`, and `fixture.*` blocks of an area |
| **oracle** | an independent implementation of a published algorithm, used only by criteria | an `oracle` block (```` ```oracle <name> ````) |

- **R1. Closure.** A name in none of the classes is refused at landing (`criterion.harness-name`). This is what stops
  per-criterion invention: there is no fourth place to put a helper. A helper that is a genuine part of the domain goes in a
  `noema` block and becomes a subject. It is then held to R6.
  - **The class comes from the definition, never from the prefix.** An `fx.`, `obs.`, `fixture.` or `oracle.` name that no
    vocabulary, fixture or oracle block defines is a harness name like any other. The prototype `audit.py` skips every name
    with these prefixes, defined or not. On the pilot, 52 criteria use 50 such names that nothing defines, for example
    `fx.stroke_points_n`, `fx.stamp_work_n`, `fx.stroke_changes_n`, `obs.changed_cells` and `obs.executed_changes` (the
    last is the removed internal helper `draw.executed_changes` under a vocabulary prefix). None of them is in its R1 count.
  - **A helper applied to a fixture's parts is a fixture helper.** The prototype finds a name applied to a fixture variable
    `F`, but not one applied to `state(F)`, `layer(F)` or another accessor of it, because its argument pattern stops at the
    first parenthesis. The specval rule matches any argument whose term contains a fixture variable.
  - **A defined helper can still be one.** A rewriter who defines `draw.cel_bounds_after(F, P)` in a `noema` block makes it
    a subject, and R1 passes. O2 catches it when it takes an `app_state`. When it takes the fixture record, the specval rule
    refuses a subject definition with a parameter of a fixture type (`criterion.subject-takes-fixture`): no domain rule
    is a function of a fixture.
- **R3. Oracle independence.** An oracle's closure reaches no subject definition, only primitives, constructors and other
  oracles. Checked statically (`oracle.reaches-subject`). An oracle carries at least one `concrete` criterion of its own,
  with literal vectors from the published source or the reference application, so the oracle is itself checked against
  something outside the spec.

### 6.2 The rule

**A criterion's expectation may not be computed by the definition it checks.** Mechanically:

- **R4. Identity (static, translator).** In each comparison `A op B` (`==`, `\==`, `~~`, `<`, `=<`, `>`, `>=`), the
  vocabulary and oracle definitions are unfolded and the subject definitions are kept as uninterpreted symbols. If the two
  sides are then the same term, the comparison holds for every implementation of the subjects and is refused
  (`criterion.tautology`). This catches `f(X) == f(X)`. It also catches a helper whose body is the checked call.
  - **One table is one symbol.** `cmd:<id>`, `cmd:<id>.result` and the `.when.<n>` guards of the same table are derived from
    the same rows, so R4 treats them as one subject symbol. Otherwise `fx.refused(cmd:X(A)) == code_of(cmd:X.result(A))`
    passes R4 as two different terms while it holds for any guard of the table.
- **R4'. Expectation reaching the subject (static, listed).** If the expected side reaches a subject definition `d`
  (directly or through any number of definitions), and the checked side reaches `d` too, then `d` co-varies with both
  sides. The criterion is listed with `d` named. R5 decides.
  - The prototype `audit.py` checks a narrower thing: a guard predicate of a `cmd:` table, named directly in the block. It
    misses a guard of a `qry:` table other than `draw.preview`, a guard reached through a defined helper
    (`stroke.point_ok(P) := \+ stroke.invalid_point(P)` is not listed), and an expected side that shares a non-guard
    helper with the checked side. The specval rule works on reach sets, not on names.
- **R5. Every named subject can make the criterion fail (mutation, runner).** For each subject definition `d` named in
  the statement (directly, or through vocabulary such as the `qry:` an `obs.*` reads):
  - the runner applies mutants of `d` and of the subject definitions `d` reaches, one at a time, in a scratch copy of the
    store (`run_criteria.py mutate`: literal +1/-1, comparison made strict or loose, arithmetic operator swapped, boolean
    flipped, constant branches swapped);
  - at least one mutant must turn the criterion's `pass` into `fail`;
  - if no mutant kills it, the result is `criterion.unfalsifiable:<d>`, with the surviving mutants listed. A tautology
    survives every mutant of its subject, because both sides move together. So R5 is the dynamic form of the rule, and it
    covers what R4 cannot see.
  - a subject with no mutable site is reported as `unproven-falsifiable:<d>`, not as a pass of R5.
  - **Only subjects are mutated, and a kill counts for the subject mutated.** The vocabulary, the fixtures and the oracles
    are not mutated. A kill by a mutant of `fx.mouse_phase` (its literal `N - 1`) makes the accepted payload of
    AC-ASE-003.5 invalid and fails the criterion, but it says nothing about `cmd:draw.stroke`.
  - **The shared core.** Every definition `h` that both sides of a comparison reach needs a killing mutant of its own,
    whether or not the statement names it. Otherwise the result is `criterion.shared-core:<h>`. Without this, a mutant of
    the named subject's own literal kills the criterion while the helper both sides share, which holds the formula, is
    never checked. `pilot.tsv` records this shape in the original blocks of AC-ASE-016.1 (both sides reach `blur.window`)
    and AC-ASE-015.4 (both reach `gradient.interpolated_colour`).
  - **Per conjunct.** R5 is applied to each top-level conjunct. Otherwise one strong conjunct makes a tautological one
    beside it look falsifiable.
  - **What the runner does today** (`run_criteria.py mutate`, branch wg-6965) is weaker than this rule. It stops at the
    first kill for a criterion. It tries one mutant per operator kind per definition, at the first site only. It mutates
    any reached definition, nearest first, so the vocabulary goes before the subjects, and it reaches at most 40
    definitions. Its operators are integer literal plus or minus one, `<`/`=<`/`>`/`>=` made strict or loose, `+ - * /`
    swapped, a boolean literal flipped, and the two arms of a choice swapped when both are literals. No mutant can:
    - change an `==` or `\==`;
    - change an `f64` or string literal;
    - swap a constructor for another of the same type;
    - delete, reorder or merge decision-table rows;
    - drop one conjunct of a guard;
    - swap two arguments.

    So a claim about which row decides first (P2, AC-ASE-1421.2) has no mutant that can kill it, and an equality guard is
    never mutated. Q9 and section 12 step 3 add these operators and the per-subject, per-conjunct accounting.
- **R6. Grounding (static).** A criterion reaches at least one definition that the application roots reach (`app.init`,
  `app.step`, `app.view`, the `roots-check` closure), or a `cmd:`/`qry:` function. Otherwise its verdict is
  `ungrounded:<subject>`, not `pass`. This is how the WG-6972 tautologies are caught even when R5 cannot catch them.
  `tool.variants` was a literal list, and the criterion `array.len(tool.variants) == 29` is killed by a mutant of the
  literal list. That passes R5, but no application root reaches `tool.variants`, so the claim checks nothing the
  application does. Real claims about a domain definition that the application does not use yet stay `ungrounded` until it
  does, which is a finding about the application.
  - **Reach through the vocabulary does not ground.** `fx.fresh` calls `app.step` and `app.init`, and every fixture calls
    `cmd:` functions. Measured over the whole statement, R6 holds for every criterion that starts from a fixture:
    `holds((F is fixture.sprite(SpriteSize(32, 32), Rgba()), array.len(tool.variants) == 29))` is grounded. R6 is
    measured per comparison, on the checked side, with the closures of `fx.*`, `obs.*` and `fixture.*` removed. At least
    one comparison's checked side must reach a root-reachable subject by its own terms.
  - **A receipt does not ground** until a root reaches `<table>.value.<n>` (section 5).

- **R7. Anchor (static, proposed; owner question Q13).** At least one conjunct of a criterion compares a subject's value
  with something the spec did not compute:
  - a literal written from the criterion's text;
  - a vector with a provenance record (behaviour-scenarios C5 and C6);
  - an oracle (R3);
  - a fixture fact (section 3.3).

  A criterion whose comparisons all relate subject values to subject values (metamorphic relations, restatements, "both
  sides from the same table") gets the verdict `relation-only` or `restatement` beside its pass. That pass is not counted
  as "runs and can fail" in any coverage figure. Section 6.4 is the pattern: the relation keeps its conjunct, and a
  literal conjunct is added from the text.

### 6.3 What the rule does not reject, on purpose, and what that costs

- **Metamorphic relations** compare a subject with itself at different inputs: `f(f(X)) == f(X)`, `undo(do(S)) ~~ S`, `qry:..`
  before and after an unrelated command. The two sides differ as terms (R4 passes). Many relations hold for whole families
  of wrong implementations, and the runner's mutants stay inside those families:
  - idempotence holds for every `clamp(X, Lo, Hi)`, so every literal mutant of a clamp survives it;
  - `undo(do(S)) ~~ S` holds for any `do` when undo restores a snapshot, so no mutant of `do` kills it.

  R5 then reports `unfalsifiable` for those subjects. That is correct, and R7 makes such a criterion carry an anchor.
- **Restatements of a formula** (AC-ASE-965.1: `view_swatch_x(..) == 16 + (N rem Cols) * Size`, while the definition is the
  same formula). A mutant of the definition's literal kills them, so they pass R5. They pin the definition to the
  criterion's text. Both were written from the same prose by the same pass, and the app is generated from the definition,
  so a restatement can only fail on a typing slip between two copies. A mistake copied into both is invisible (section 2).
  They are listed as `restatement` when the unfolded subject equals the expected side. Under R7 they are not counted as
  verified.

### 6.4 Example: AC-UI-661.3

The original statement was `tool_slot_y(H, K + 1) - tool_slot_y(H, K) == tool_pitch(H)`, and `tool_slot_y` is
`.. + K * tool_pitch(H)`. Under R4' the expected side `tool_pitch` is reached by the checked side. Under R5, every mutant of
`tool_pitch` survives, because both sides move with it, so the criterion is `unfalsifiable:ws.pixel_edit.tool_pitch`.
Mutants of `tool_slot_y` kill it, so it does check that the slots are evenly spaced. The prose claims more: the pitch is
32 points at 1080, and the strip never reaches the status bar at 1080, 768 and 640. The rewrite on this branch adds those
as literal conjuncts. The pitch is now anchored by a literal, so its mutants kill the criterion.

## 7. Rewriting without weakening

- **W1. Same claim.** A rewrite keeps every conjunct of the criterion's text. It replaces an invented name by a subject,
  vocabulary or oracle term with the same meaning.
- **W2. No dropped conjunct.** A rewrite with fewer top-level conjuncts or fewer observed quantities than the block it
  replaces is listed for review beside the old block. It is never accepted silently. Where a conjunct cannot be stated
  yet, the criterion keeps it as a named hole, such as `cmd:project.new.result` before persistence 4.1 existed.
- **W3. Stronger is allowed, weaker is a question.** A narrower domain than the text states is weaker. A domain bounded only
  by what the text says is the same claim.
- **W4. The prose is not edited** by a rewrite. A rewrite that cannot be made without changing what the prose claims goes
  to the owner questions with both readings.

## 8. Where each check runs

| Check | Where | When |
|---|---|---|
| R1 closure, O2 internal state reads, F1 fixture calls, R3 oracle independence, R4 identity | translator (`translate.py`), reported as holes with these reasons | every translation, so `landing --fast` sees it |
| refinement forms, `sampled(N)` | `noema_forms.py` (specval check 11) | specval |
| R4' expectation reaching the subject | translator, as a listing | landing review |
| G1 vacuity, G2 rows | runner | every run |
| R5 mutation | `run_criteria.py mutate` | the coordinator's heavy run, on the stack |
| R6 grounding | translator, against the `roots-check` closure, per comparison, vocabulary closures removed | every translation |
| R7 anchor | translator, as a listing (`relation-only`, `restatement`) | landing review |
| F4 table-path observations, F5 fixture shape, F6 fixture records | translator (F4 listing, F5 refusal), runner (F6 verdict) | every translation / every run |
| D1 bound cases, D3 narrowing | landing listing; `run_criteria.py fidelity` | landing review |
| W1 to W4 | landing listing of changed `formal` blocks, old beside new | review |

The pieces implemented on this branch are the refinements, `sampled(N)`, `cmd:<id>.result` and the vocabulary file.
R1, O2, F1, F4 to F6, R3, R4, R6, R7 and D1 to D3 are specified here. `docs/criterion-harness/audit.py` prototypes R1 (its fixture-argument form) and R4'
(section 10). Moving them into `specval` is the next change (section 12, step 2).

## 9. Measurement: 300 criteria across all areas

`sample.py` draws 300 formal criteria, stratified by area and proportional to its count, with seed 6982
(`docs/criterion-harness/sample-300.jsonl`). Each criterion was classified against this vocabulary
(`docs/criterion-harness/measure-300.tsv`).

Three readers each took 100 criteria and recorded, for every one, the class, the shape (function or state), the fixture
it would start from, the refinements it would quantify over, the names it would still need, and how many invented names the
rewrite would remove. Class and needed names are judgements. A spot check of 12 random VD rows found every listed needed
name to be a real gap: a prose rule with no definition, or a reading with no public query. No row listed a harness name.

| Class | Meaning | Count | Share |
|---|---|---:|---:|
| V | writable now, using only the vocabulary and the subjects already defined | 20 | 7% |
| VO | writable with one cited independent oracle (Bayer, flood fill, BLAKE3, PNG, OKLab, Box-Muller...); 10 of the 12 also need a domain name, query or Result type | 12 | 4% |
| VD | writable with the vocabulary once named domain definitions, public queries or Result types exist | 215 | 72% |
| B | a behaviour claim: it belongs to a scenario (WG-6969), not a formula | 12 | 4% |
| S | a static or tool check (`static("Tool")`), not a formula over the app | 29 | 10% |
| T | tautological as written: the expectation is computed by the subject or by a test helper | 4 | 1% |
| Q | the prose does not settle the claim (truncated text, two readings) | 8 | 3% |

**The readers judged the vocabulary enough for the harness side of every criterion it applies to.** For each of the 247
rule criteria (V, VO, VD), a reader judged that it could be written with fixtures, refinements, `fx.*` and `obs.*` only,
and listed no new harness name. These criteria were classified, not written, and the pilot (section 10) contradicts the
judgement. Writing 403 criteria needed 50 new `fx.*`, `obs.*` and `fixture.*` names that the vocabulary does not define
(52 criteria), 30 of them record updates (Q6). The sample's harness side should therefore be read as "no new kind of
harness name": the per-criterion helpers return as vocabulary names unless R1 checks definitions (section 6.1). The 740
invented names across the sample (gen.*, `*_case` types and accessors, state-before and state-after helpers) are the
names the readers expect the vocabulary to replace. The sample uses 1,118 distinct undefined names. Of these, 158 are
generators.

**What is still needed is spec, not harness.** The needed-name column of all 300 rows holds 489 distinct names, used 519
times (recount on review: 488 and 518). The 215 VD rows alone account for about 445 distinct names and 474 uses (domain
320, query 71, result-type 32, fixture 22). The table below is over all 300 rows, so its oracle row comes from the VO rows:

| Kind | Distinct names | What it is |
|---|---:|---|
| domain | 362 | a rule the spec states in prose but never defines (e.g. `raster.outline_emitted`, `native.physical_to_logical`, `rasterisation.encode_normal`) |
| query | 81 | a public reading the spec lacks (e.g. `qry:history.length`, a cel's pixels, a document's sprites, store pins) |
| result-type | 39 | a command whose Result is unstated, so its receipt cannot be named (`cmd:draw.stroke` in 4 criteria; 195 commands in all) |
| fixture | 24 | a start state that needs a command the spec lacks or does not publish (agent session, extension store, branches) |
| oracle | 12 | an independent published algorithm (as VO) |

The needed names are spread thinly: only 15 occur twice or more in 300 criteria. The ones used most are `build_sim` (7), the
draw-stroke Result (4), `transition` (4) and the `grm.*` evaluation family (`grm.evaluate` 4, `grm.validate` 3,
`grm.artifacts` 3). So writing the needed definitions is area work: each area defines its own prose rules. No harness
can share it.

**Fixtures.** Readers named 90 distinct start states. `fixture.sprite` alone serves 25 rows and `fixture.sprite_layers` 3.
The rest belong to their areas (extension store, branches, animation clip, render binding, agent session). Per area:

| Area | V | VO | VD | B | S | T | Q |
|---|---:|---:|---:|---:|---:|---:|---:|
| editor | 10 | 5 | 62 | 2 | 2 | 0 | 7 |
| persistence | 5 | 0 | 21 | 0 | 3 | 1 | 0 |
| synthesis | 0 | 0 | 26 | 0 | 2 | 0 | 0 |
| frontend | 2 | 0 | 9 | 10 | 4 | 0 | 0 |
| rendering | 0 | 1 | 12 | 0 | 2 | 0 | 0 |
| physics | 2 | 0 | 11 | 0 | 0 | 0 | 0 |
| raster | 0 | 2 | 10 | 0 | 0 | 0 | 0 |
| environments | 0 | 0 | 11 | 0 | 0 | 0 | 0 |
| verification | 0 | 1 | 2 | 0 | 6 | 0 | 0 |
| architecture | 0 | 0 | 3 | 0 | 2 | 3 | 0 |
| others (13 areas) | 1 | 3 | 48 | 0 | 8 | 0 | 1 |

Ten of the 12 behaviour claims are in frontend, as expected. Three of the four tautologies are architecture criteria that check
a test helper or a test double, not the app (AC-ARCH-023.1, AC-ARCH-160.1, INV-ARCH-008). The fourth, AC-PER-100.2, compares
`state_after` with the input on `Err`, and `state_after` is the input on `Err` by definition.

**Weakenings the readers found in passing (W2).** AC-RIG-013.2 checks only "not refused", but the prose says the edit "is
applied". AC-PHY-052.2 drops "the state is unchanged". INV-RAS-080 drops "every failing function returns one variant".
INV-GRM-009 drops the mirroring conjunct. AC-UI-050.3 says both "15 presets" and "12 presets".

**Name drift.** The criteria use `vec3.*`, `str.concat`, `str.decimal` and `result.is_ok`/`result.value`. The primitives in
mechanical-forms section 2 are `v3.*`, and the others are not primitives. R1 reports these as harness names. They are fixed
by spelling, not by definition.

Compared with the whole corpus (section 1): 4,176 of 4,307 criteria have at least one undefined name. The sample predicts
about 7% (the 20 V rows, plus the 2 VO rows that need nothing but their oracle: AC-EXP-012.2 and INV-ART-010) are runnable
as soon as they are rewritten and the oracle exists. The other 10 VO rows also need a domain definition, a query or a
Result type, so they belong with VD. That makes 225 of 300, 75%, runnable once their area writes its definitions, and the
remaining 17% move to scenarios, static checks or owner questions. "Runnable" is not "anchored": under R7, a runnable
criterion whose expectations are all spec definitions counts as a consistency check, not a verification.

## 10. Pilot: `editor/pixel-editor/tools`

The 403 formal criteria of the ten files were rewritten by six groups against the vocabulary, under rules W1 to W4, from
a common brief. AC-ASE-003.5 was rewritten first as the worked example. It needs no generator, case type or state helper:
a fixture sprite, a mouse gesture over a bounded cell domain, and each fault built explicitly by changing one field of one
sample, never by calling the command's own guard. Branch wg-6972 was read, not edited. Its owner questions were
cited, not re-asked. Its kept definitions were treated as suspect (group E found that `ink.apply` returns `Dst` for
three inks, so AC-ASE-018.1 and 018.2 cannot pass against it).

Results are per criterion in `docs/criterion-harness/pilot/pilot.tsv`, and the groups' questions are in
`docs/criterion-harness/pilot/questions.md`. Both are mechanical counts from full translations
(`tr-base` = this branch before the pilot, the same holes as master; `tr-pilot` = after):

| Measure (403 criteria) | Before | After |
|---|---:|---:|
| criteria with a claim hole | 383 | 338 |
| criteria with every name defined | 39 | 85 |
| criteria that reach an app-roots definition (R6 as first written: whole statement, vocabulary included) | 143 | 249 |
| distinct undefined names | 780 | 651 |
| undefined name uses | 988 | 848 |
| `gen.*` names | 108 | 24 |
| holes `spec.unknown-type` (case types) | 54 | 18 |
| holes `spec.ill-typed` | 15 | 0 |
| audit G (generator or case type left), criteria | 270 | 34 |
| audit R1 (helper applied to a fixture, not defined), criteria | 0 | 29 |
| audit R4' (the command's own guard named in the claim), criteria | 9 | 15 |

Status as the groups recorded it: 86 rewritten with no hole, 253 rewritten with holes only for named domain functions or
queries, 11 already used only subjects, and 57 left as questions. `pilot.tsv` has 407 rows for 403 formal criteria: four
of the 57 questions (AC-ASE-1470.1, 1500.11, 1500.16, 1508.12) are criteria with no formal block, so 53 of the 403 formal
criteria were left as questions. Of the 57, 20 are navigation-picking behaviour claims that
go to scenarios (Q10), and 17 are fill and effect criteria that need blur, jumble and flood references (WG-6972 I2).

The status column is the groups' own report, not a translation result, and review found it optimistic:
- AC-ASE-003.1 is `rewritten` (no hole) but its translation has the hole `spec.unknown-function:fx.sample_pressure`.
- AC-ASE-003.4 is `rewritten`, yet its expected side is still `draw.dynamics_d` and `draw.dynamics_a8`, the functions the
  checked centre elements are computed by. That is the tautology its own row records.
- At least six `rewritten` rows narrow the text's domain (section 4.4, D3).

The "rewritten" count is therefore an upper bound. The mechanical table above is the measure to trust.

**What the counts say.** Holes count criteria, not names. A criterion still has a hole while one needed domain name is
missing, so 338 is close to 383 even though the harness names are gone. The useful movement is in the other rows:
generators fell from 108 to 24, case types from 54 to 18, ill-typed claims from 15 to 0, and fully defined criteria rose from
39 to 85. Criteria that reach the app roots rose from 143 to 249, but that row measures fixture use more than grounding:
`fixture.sprite` alone reaches `app.step` and `cmd:` functions, and it occurs 237 times in the ten files. Under R6 as
corrected (per comparison, vocabulary removed, section 6.2) the figure has not been measured. The 24 generators left are in
blocks deliberately kept as questions (navigation, fill effects, font-list cases).

**Tautologies and weakenings found in the original blocks.**
- The groups recorded 39 criteria as computing the expectation from the definition being checked: group A 16, group B
  10, group F 9, group C 2 and group D 2. That count overlaps the next two lists. Group A's 16 include its 3 restatements
  (1462.1, 1465.1, 1472.6). Group C's 2 and group D's 2 include AC-ASE-838.1 and 832.2, which are weakenings. Group B's 10
  include 040.2 and 050.1, which are also in the weakened list. A recount of `pilot.tsv` that keeps only the rows
  describing an expected side computed by the subject or its guard gives 34 distinct criteria (A 13, B 10, C 1, D 1, F 9).
  The two kinds:
  - one kind is the command's own guard deciding what to expect (e.g. AC-ASE-1475.2, 1300.1, 1300.3, 014.7, 052.2, 032.2);
  - the other is an expected side that uses the implementation's own clip, frame, fill or blur helper (e.g. INV-ASE-003,
    1464.2, 014.4, 015.2, 016.1, and 011.4's `draw.ink_count`, whose body is the criterion's right-hand side).
- 54 restated a definition's body, as first reported (group E 33, group C 18, group A 3). The 33 of group E are not
  backed by the file. Group E's `tautology` column is a bare `yes` or `no`, and the notes of its 33 `yes` rows describe
  domain changes and narrowings, not restatements. The restatements recorded with a reason are 21 (C 18, A 3). R5 calls
  these weak, not wrong: a literal mutant can kill them. R7 does not count them as verified.
- 8 were weakened (first reported as 7; the list has eight ids), and the rewrite restores them:
  - AC-ASE-832.2 (the circle clause was dropped);
  - AC-ASE-838.1 (it checked a predicate, not the command);
  - AC-ASE-002.3, 040.2, 050.1, 003.1 (dropped conjuncts);
  - 040.4 and 042.1 (weak).
- 5 were ill-typed and could never have run (028.8, 028.10, 870.12, 870.13, and 1464.4, whose `Ok` had three arguments).

**What the pilot found wrong with the rewrites.** This is the main lesson for the rule layer. The rewriters were told not
to invent names. Even so, group A re-created state helpers under domain-looking names that take the fixture
(`draw.cel_bounds_after(F, P)`, `raster.changed_cells(F, P)`, `draw.stored_seed(F, P)`, `selection.contains(F, P, C)`).
Groups A and C also reused table guards as antecedents (`stroke.invalid_point(P)`, `text.font_missing(S, Q)`). Group C
added a length precondition to four criteria (835.7, 835.8, 835.10, 838.1) to step around a table-order conflict.
That is a weakening. It was removed in review, and the conflict is owner question P2. None of this is visible in a hole
count. `docs/criterion-harness/audit.py` finds the first two kinds mechanically:
- **R1:** an undefined name applied to a variable bound by `fixture.*`. No domain function takes a fixture.
- **R4':** a guard predicate from the first column of the decision table of a command the claim calls.

On the pilot it lists 29 and 15 criteria (`pilot/audit-after.tsv`, 46 and 23 finding rows; master: `pilot/audit-before.tsv`).
Both are lower bounds. The R1 prototype skips every `fx.`, `obs.`, `fixture.` and `oracle.` name, defined or not, and
52 further criteria use 50 such names that nothing defines (section 6.1). The R4' prototype sees only directly named
`cmd:` guards (section 6.2). So the R1 and R4'
checks are not optional. They are the part of the design that holds when the rewriter is careless, and they must run in
`specval` before any area is rewritten at scale.

**Vocabulary gaps the pilot hit.**
- **Record updates:** 30 `fx.with_*` names were wanted (Q6).
- **A project handle on `FixtureSprite`:** `cmd:tool.set_settings`, `cmd:text.font_import` and `qry:text.fonts` need one.
  Add a `project` field.
- **No public reading of:** cel bounds or top-left, history length, ink applications per cell, a dry run.
  These are Q7 queries, or a domain definition.
- **More fixtures:** a background-layer sprite, linked cels, a frame without a cel, Indexed and Grayscale sprites, and a
  masked sprite.
- **Primitives:** `f64` floor and ceiling to integer.
- **Translator:** `array.dedup` (10 holes in shapes.md), `not_err` over `fx.*` wrappers, and two text tables missing
  their `**Decision table.**` label (no function, no receipt).
- **`fx.after` on a refusal** returned the old state, which made "a refused command changes nothing" true by the harness's
  own definition. Group B found this. It is fixed: `fx.after` is undefined on `Err`, and that claim is checked once, on the
  transition.
- **`fx.effects` on a refusal** returned `[]`, the same defect: "a refused command has no effects" was true by the
  harness's definition. Review fixed it the same way (`fixture.effects-of-refusal`). Six criteria have such a conjunct on
  a refused command: AC-ASE-002.3 (two), 003.3, 004.2, 1300.1 and 1510.1. Each conjunct is now undefined on its refused
  case, so these criteria report a named failure until the conjunct is removed (section 12, step 5).

## 11. Owner questions

**Decided (2026-12-14, ADR-1645).** Q1 to Q12 as recommended. Q13: every criterion pins at least one concrete expected
value (R7), and a pass on a relation alone is not verified. Q14: yes, a differential run against the emitted application
(filed with the runner changes as WG-6986). P1 to P6 as recommended; section 11.4 says where each is applied. The questions
are kept below as the record of the options.

This is one batch. It holds this design's questions (11.1), WG-6972's questions with their disposition under this design
(11.2, 11.3) and the pilot's questions (11.4). Each question lists the options and a recommendation. Questions 1 to 9, 11 and 13 are
hard to reverse: they fix spec-language forms, names or the meaning of a pass that every area will copy.

### 11.1 Questions of this design

**Q1. Bounded domains (refinement syntax).** Options:
(a) refinements written in place of a type in `all`: `range(T, Lo, Hi)`, `one_of(T, [..])`, `array(R, Lo, Hi)` and pairs
`(R1, R2)`. They elaborate to the base type with a guard, and the evidence row carries the domain;
(b) a range type in the type grammar (`int[30..=1000]`), which every tool that reads types must then learn;
(c) case records built by generators, as now.
Recommendation: (a). It is implemented on this branch (`tools/noema_forms.py`, `translate.py`). It changes no type and reads
like the prose. It closes WG-6972 A2.

**Q2. `sampled(N)` replaces `gen.*`.** Options:
(a) evidence `sampled(N)`: the runner samples the quantified domains (types or refinements) with seed `"<criterion id>"`, and
no criterion names a generator;
(b) keep named generators and define them in a shared generator library.
Recommendation: (a). Named generators are 2,084 of the undefined names (section 1). A generator is a second, unchecked spec of
the domain, and it is where coverage silently shrinks (section 4.3).

**Q3. A command's receipt: `cmd:<id>.result`.** Options:
(a) the translator derives `cmd:<id>.result`, of type `result(<Result type>, str)`, from the same decision table as
`cmd:<id>` whenever the table states a Result type and every row translates;
(b) state the receipt in a second table;
(c) criteria do not constrain receipts.
Recommendation: (a). It is implemented, and 137 commands get one. It closes WG-6972 A4. 195 commands state no Result type
(Q8).

**Q4. Fixture naming and the shared record.** Options:
(a) `fixture.<words>` for the command recipe in a `noema fixture.<words>` block, and `FIX-<WORDS>` for its record. The
record holds the recipe, the setup scenario `SCN-FIX-n` and the literal facts checked in both layers. The library is
`spec/verification/criterion-harness.md`, plus area-local `fixture.*` blocks next to their first use;
(b) fixtures only in the scenario catalogue (WG-6969), and formal criteria call them by scenario id;
(c) fixtures only in the formal library, and scenarios reference them.
Recommendation: (a). One name serves both layers, and each layer keeps its own realisation, cross-checked by the facts.

**Q5. The `oracle` block kind.** Options:
(a) `noema oracle.<name>` blocks: an independent definition from a cited published source (Bresenham, Bayer, BLAKE3...),
which may not call any spec definition (rule R3);
(b) oracles as test-data vectors only (F3);
(c) no oracles: VO criteria compare only with literal vectors.
Recommendation: (a), with (b) allowed alongside. 4% of the sample needs one.

**Q6. Record update syntax.** The forms have no record update, so the library spells out `fx.with_points`,
`fx.with_tool`, `fx.with_settings`, `fx.sample_phase` and the like. WG-6972 B10 hit the same gap for ToolSettings. Options:
(a) a form `P with { field: V }`, which the translator expands to the constructor;
(b) one written-out updater per field in the library.
Recommendation: (a). The updaters grow with every type a criterion edits.

**Q7. Public queries to add.** Fixtures and observations need readings the spec lacks:
- the sprites of a document (no query lists them, so a fixture cannot find the sprite of `fx.fresh`);
- typed Result records for `qry:project.list` and `qry:document.list`, which are free-form now;
- `qry:sprite.info` names an unknown type;
- `qry:cel.get` is a translation hole;
- the history length;
- a cel's pixels as one array (now built from `qry:color.sample` per pixel).

49 `qry:` tables are holes. Options:
(a) each owning area adds the query and its Result type;
(b) the harness reads app state directly.
Recommendation: (a). (b) breaks O2 and couples every criterion to the app's internals.

**Q8. Result types of 195 commands.** Options:
(a) every command states its Result type, and `Unit` when it returns nothing;
(b) only commands whose receipts a criterion constrains.
Recommendation: (a). The translator can then refuse a missing one (`spec.command-result-unstated`).

**Q9. Runner changes (Noema WG-6965 line).** These are needed before the rewritten criteria can run:
- `given` built from the `domain([...])` rows of the evidence;
- `sampled(N, "Key", domain)` read as the case count and seed;
- the G1 vacuity verdict (cannot-run when no case reaches the antecedent) and the G2 decision-row histogram;
- `fixture.step-refused` reported as a fixture failure, not as a criterion failure;
- R5 run per named subject and per top-level conjunct, with these rules:
  - only subject definitions are mutated;
  - a kill counts for the mutated subject;
  - every definition both sides reach needs a kill of its own (the shared core);
  - every site is tried, not only the first site of each operator.
- the mutant operators R5 needs and the runner lacks:
  - `==` and `\==` swapped;
  - `f64` literals changed;
  - string literals changed (an error code);
  - a constructor swapped for another of its type;
  - decision-table rows swapped or deleted;
  - one conjunct of a guard dropped;
  - two arguments of the same type swapped.
- G1 over every implication shape (section 4.3) and G2 as a verdict;
- the F6 verdict `pass-unanchored-fixture`.

Recommendation: file these on the runner as one task. They are not hard to reverse, but nothing new runs until they land.

**Q10. Behaviour claims written as formulas.** Ten of the twelve B rows in the sample are frontend. Options:
(a) move them to scenarios (WG-6969) and delete the formal block, keeping the prose criterion;
(b) keep both.
Recommendation: (a). A formula over an imagined UI model is the circularity this design exists to remove.

**Q11. Which path a fixture and a criterion apply commands through (rule F4).** The tables alone skip
`transition.finish`: no composite refresh, no epoch, no wake, no finalisation effects. The envelopes repeat
`CommandId(1)`, which the transition's replay guard refuses. `fx.replica` copies the result of `app.input_step`'s formula
for entropy 0 instead of reading it. `app.step` has no event that submits an arbitrary command, so it cannot be the entry
for most fixture steps. Options:
(a) `fx.next`, `fx.stroke` and the other `fx.*` appliers follow an `Ok` with `transition.finish`, as `app.accepted` does.
Envelopes are numbered from a counter carried in the fixture record. `fx.replica` is `app.replica_value(fx.fresh_window)`.
F1 then allows `transition.finish` and `app.replica_value` beside `app.step` and `app.init`;
(b) the spec defines the MCP and CLI adapter's entry as an application root (a command envelope in, a reply out), and
fixtures and criteria apply commands only through it;
(c) keep the table path and refuse observations it gets wrong (composites, epochs, effects, history).
Recommendation: (a) now, and (b) once the adapter's entry is in the spec. (b) is the public path the MCP and CLI callers
use, and it also grounds receipts (Q12). (c) leaves fixture states that the app never reaches. This is hard to reverse:
every fixture and every state rule is written against the applier.

**Q12. Receipts (`cmd:<id>.result`) and grounding.** No application root reaches `<table>.value.<n>`. The window path
discards the `Result` (section 5). Options:
(a) receipt claims are `ungrounded-receipt` until the adapter root of Q11 (b) returns the receipt; they run, but their pass
is not counted;
(b) count `.result` as grounded because it is derived from the same table as the grounded `cmd:` function.
Recommendation: (a). (b) is the `tool.variants` case again: a definition only criteria read.

**Q13. Do relation-only criteria and restatements count as verified (rule R7)?** Options:
(a) a criterion counts as verified only with at least one anchored conjunct (literal from the text, vector with
provenance, oracle, fixture fact). Others report `relation-only` or `restatement` beside the pass;
(b) count them, and rely on R5;
(c) refuse them at landing.
Recommendation: (a). (b) counts consistency between two copies of one prose as verification. (c) throws away relations
that do catch real faults once an anchor is added (section 6.4). This sets what every coverage figure means, so it is hard
to reverse.

**Q14. A differential run against the emitted application.** The rule layer evaluates definitions. The app is the code
Noema emits from them. Options:
(a) a sample of state rules, the anchored ones first, is also run against the emitted app through the adapter root of
Q11 (b). A disagreement between the two runs is a finding against the emitter or the adapter;
(b) rely on Noema's emit agreement alone (section 2).
Recommendation: (a), once Q11 (b) exists. It is the only rule-layer check that reaches the built application.

### 11.2 WG-6972 shared questions, disposition

| Question | Disposition |
|---|---|
| A1 fixture AppState with a cel target | answered by `fixture.sprite` / `fixture.target` (section 3), built from commands, not a generator |
| A2 bounded domains | answered by Q1 (implemented) |
| A3 translator gaps (`not_err`, `array.dedup`, `array.contains`, argument order) | open, translator work. The argument order is documented in the pilot brief and in mechanical-forms 3.3; no spec change |
| A4 receipt of a command | answered by Q3 (implemented) |
| A5 velocity over the step-3 sample path | open. Recommendation (a) kept. It is a domain definition (`stroke.sample_path` with interpolated times), not harness |
| B10 settings update | merged into Q6 |
| B12 changed cells need a state | answered: observe through `fx.stroke_receipt` (changed pixels) and `obs.layer_image` before and after |
| F11 `cmd:draw.stroke` argument order | answered: `fx.stroke` |
| G3 independent check for ink used and shade step | answered in kind: read the stroke's effect through `obs.*`, never through a constant helper |
| I1 interaction model | the pointer and key parts are behaviour (Q10, WG-6969 scenarios). `tool.ids` is the ToolId declaration |
| I2 blur, jumble, gradient and flood helpers | domain definitions for the owning sections; the flood reference is an oracle (Q5) |

### 11.3 WG-6972 area questions, carried unchanged

These are copied from `docs/wg-6972-owner-questions.md` on branch wg-6972 (commit 8cded498). Their recommendations are
WG-6972's own. Items answered in 11.2 are kept here so that the list stays whole.

#### WG-6972 B. shapes.md

B1. Rotated and rounded rectangles. REQ-ASE-1441: "Rotated and rounded rectangles are refused in this slice"; section 4.1: "a rotated rectangle has no cells in this slice".
AC-ASE-010.2, 010.4, 010.5, 010.6, 832.12 require rotated outline and filled cells. AC-ASE-010.6 says 5 samples for "unrotated or rounded", while section 4.3 and AC-ASE-832.4 give 4(Na+1)+1 for rounded.
Readings: (a) the refusal is lifted and the cells apply; (b) the rotated criteria belong to a later slice and are marked so. Recommendation: (b), with 010.6 reading "unrotated, unrounded".

B2. Curve point order. Section 3.2 uses p1 as the end of the quadratic and p3 as the end of the cubic; AC-ASE-009.2 takes the last point as the end.
Readings: (a) the second point is the end for every count; (b) the last point is the end. Recommendation: (b), rewrite the quadratic of 3.2. Blocks shape.curve_centres and shape.outline_samples.

B3. Canvas size (AC-ASE-009.3, shape.outside_canvas). StrokeInput carries no canvas size. Readings: (a) add a canvas-size argument and state the clip step as a constant; (b) drop the criterion. Recommendation: (a).

B4. AC-ASE-832.3 shape.arc_error: "the outline corner points of every arc lie within 1 cell of the continuous rotated arc". Which point of each arc, measured to which curve? (a) first sample of each arc to its circle of radius rr; (b) all samples. Recommendation: (b).

B5. AC-ASE-832.4: sampling of the continuous rounded boundary is not stated (011.1 gives 4096 steps for the ellipse only). (a) reuse 4096; (b) state another count. Recommendation: (a).

B6. Arc samples (AC-ASE-832.10): no independent source of arc samples exists, so the former helpers only restated section 4.3. Reading: tie the check to the emitted outline (the stroke's own samples) once the fixture of A1 exists. Recommendation: after A1.

B7. AC-ASE-832.12 shape.rotate_cells has no text rule for cells; section 4.3 rotates the samples before reduction. (a) drop; (b) restate as sample-level equality. Recommendation: (b).

B8. AC-ASE-011.8 shape.is_segment, "collapses to a segment": (a) all cells lie on one Bresenham line between two of them; (b) the cells are exactly the Bresenham cells between the two extreme outline cells. Recommendation: (b).

B9. Interior and degeneracy (AC-ASE-831.3, 831.5, 831.6, 831.7, 831.9, 831.10, 831.11, shape.filled_path_cells): the degeneracy rule is in selection/shapes-and-wand.md 2.3 step 4;
filled_path_cells returns interior plus outline but 831.6 compares it with the interior-only even-odd set. (a) filled_path_cells is the interior only; (b) compare against interior_cells_all_copies. Recommendation: (a).

B10. Settings update. The forms have no record update or ToolSettings constructor (AC-ASE-832.2, 832.5 with_radius, 1440.2/1440.4 without_dynamics, 1440.3). (a) add a setter per field to the tool-settings section; (b) pass settings as an argument. Recommendation: (a).

B11. AC-ASE-832.2 (restored original): the formula uses a signed half size on one side and abs on the other; the original text uses f64.ceil_to_i64 which the float rule refuses. Needs the owner to confirm the intended quantity: ceil of the half of the shorter side (recommendation).

B12. AC-ASE-005.1 (pencil) image.changed_cells order; AC-ASE-831.1/831.2 draw.changed_cells_of(P) needs a state: (a) draw.slice_cells, (b) state argument. Recommendation: (a).

B13. AC-ASE-831.8 symmetry accessors (copy_kind, copy_vertices, mirror_vertices, copy_interior): name them from symmetry-dynamics 2.2 or drop. Recommendation: name them.

B14. AC-ASE-008.4 shape.source_input: (a) identity, for Line the outline samples are the inputs; (b) with an index argument. Recommendation: (a).

#### WG-6972 C. symmetry-dynamics.md

C1. AC-ASE-028.5 symmetry.storage_home, "held in ToolState (ADR-0472, section 2.5)": (a) static evidence of the type model; (b) a constant function naming the type. Recommendation: (a).
C2. AC-ASE-028.14 per_tool, per_sprite, saved_in_document: "not per tool, not per sprite and not saved in a document": (a) static evidence; (b) constant functions returning false. Recommendation: (a).
C3. AC-ASE-028.6 and 028.16: "None means the centre of the sprite's canvas at the moment the stroke is applied", "Some(D) draws and mirrors the same as None". Section 2.1 resolves None at the boundary: (a) move the checks to the boundary with the canvas size as an input; (b) add the canvas size to StrokeInput. Recommendation: (a).
C4. AC-ASE-028.11 mirrored_per_sample is circular with the tool list: (a) the enabled axis and the 2.4 table (restatement); (b) state copy counts per tool. Recommendation: (b).
C5. AC-ASE-029.5 and 029.7 dyn_target, dyn_out_lo, dyn_out_hi: a `dynamic` row carries no target or output range; they belong to DynamicsSettings. (a) quantify over DynamicsSettings; (b) a target-tagged row type. Recommendation: (a).
C6. AC-ASE-029.10 device_of, "Mouse input has pressure 1.0": StrokeSample has no device field. (a) add the device kind to StrokeSample; (b) state at the boundary over PointerSample. Recommendation: (b).
C7. AC-ASE-029.11 first-sample velocity: section 3.5 says "the first sample has v = 0": (a) velocity_at(P, 0) = 0.0 is the stored value; (b) undefined (contradicts 029.18). Recommendation: (a).
C8. AC-ASE-029.13 draw.shape_angle_round, "the Round brush ignores it": the angle a Round brush takes is not stated: (a) the static angle; (b) an unreachable value. Recommendation: (a).
C9. AC-ASE-029.20 shape.is_outline_tool, "each outline tool is a stroke tool" (shapes.md section 1) without a list: the owner names the set (Contour and Polygon also fill their interior).
C10. AC-ASE-870.9 canvas_size range: (a) 1..=limit.sprite_dim_max (65535); (b) the stroke cell range -65536..=65536. Recommendation: (a). Also blocks gen.CentredSquareCell (870.2).
C11. AC-ASE-871.1 dynamics.mix, "the one the implementation provides": (a) define as the section 3.7 table (the criterion then compares the table with itself); (b) keep it an implementation function and remove that part of the formal form. Recommendation: (b).
C12. AC-ASE-1105.1 symmetry.axis_after_moves repeats the section 2.7 formula: (a) name the Moving-state transition as a function of the press and moves; (b) make it a ui test block. Recommendation: (b).
C13. Mirror and midpoint: the removed helpers restated the f64 operation of section 2.2. The criteria should compare the stroke's emitted copies with the section 2.2 table rows ("H: (axis_x2 - x, y)", with axis_x2 the doubled axis, so the mirror is axis_x2 - x). Needs A1.
C14. gen.MappingInput samples values in [-10, 10] in steps of 0.01 for AC-ASE-029.1: the text states no range. Owner confirms the range.

#### WG-6972 D. stroke-model.md and stroke-model-criteria.md

D1. AC-ASE-1470.1: existing question in the file, unchanged.
D2. AC-ASE-1475.1 numeric_field_invalid, "every numeric field": the set of fields is not listed. Readings: (a) enumerate from section 5 rules 3 to 9 (target, points, dynamics rows, ink_opacity, corner_radius, fill_tolerance, spray_density, shade ramp, brush diameter, rotation); (b) the owner lists them. Recommendation: (a), then derive from the rules.
D3. AC-ASE-1475.3 payload field names: the domain is the fields of StrokeInput, StrokeSample and "the settings types named by them". Needs type reflection (`field_names(T)`), as used in symmetry-dynamics for fill_input_type. Recommendation: add field_names over the three types.
D4. AC-ASE-1461.2 tool.has_setting: shapes.md 4.3 says corner_radius is stored for every tool and read only by Rectangle, FilledRectangle and RectangularMarquee. "Has a setting" as "reads it" is not stated anywhere. (a) the owner states a table tool.reads_setting; (b) static evidence. Recommendation: (a).
D5. AC-ASE-1462.4 contour_closed: the text requires the closing segment last to first to be present in the stroke. Independent definition needs shape.closing_cells and draw.centre_cells (A1).
D6. AC-ASE-1463.4 dry run: "the same steps with the state discarded" (stroke-model.md section 4, last paragraph). The receipt and state must come from executing the dry run, which needs the pipeline as functions. Readings: (a) pipeline defined as functions in section 4; (b) harness-only.
D7. AC-ASE-1468.3, 1468.4, 1465.7 draw.ink_applications: counts ink.apply calls (visits per centre times mask cells) and contradicts a count of centres. Needs brushes.md section 3 visit lists (brush.visit_count). Recommendation: define the visit list in brushes.md first.
D8. AC-ASE-1471.x stroke.emitted_by_sample: define as the difference of centre-path lengths of consecutive prefixes (independent of the Bresenham length formula).
D9. AC-ASE-1463.1, 1463.2 static claims (pipeline_reads_only_inputs, stroke_result_signature, pipeline_is_synchronous): (a) static evidence with no formal block; (b) a checkable consequence. Recommendation: (a).
D10. AC-ASE-1470.3, 1473.3, 043.3: a query has no state or replica argument but draw.changed_cells takes a replica (never read); the byte size of a DrawPreview is not stated. (a) drop the replica argument and state the size; (b) drop the claims. Recommendation: (a).
D11. AC-ASE-1466.5 colour_mode_of: ColorMode::Indexed carries a transparent field. (a) compare mode tags; (b) include the index. Recommendation: (a).
D12. AC-ASE-1466.2 tool.without_library_brush: the state form of the brush library is not stated.
D13. AC-ASE-1464.4 history.entries_added is not defined: (a) the one-entry-per-command rule of architecture/transition.md named as a def; (b) a def in this file. Recommendation: (a).
D14. Default settings: gen.StrokeInput and gen.StrokePreviewInput need tool.default_settings, a transcription of colour.md's default table for every ToolSettings field.

#### WG-6972 E. text-tool.md

E1. Engine model (AC-ASE-835.6, 835.2, 835.4, 835.18, 835.20, 1501.1 to 1504.9): layout, raster and the 4A steps. (a) model a font record and the 4A steps as defs, compared with an independent reference; (b) keep the engine abstract and state the 4A formulas as the reference; (c) drop the formal blocks of engine-conformance criteria and keep the Rust-test evidence. Note (a) makes 1501 to 1504 tautological. Recommendation: (c).
E2. Font parse (AC-ASE-1500.1 to 1500.13): the forms have no byte reader. (a) add a byte-reader primitive; (b) a parse output record with an abstract parse function; (c) owner-stated results per criterion. Recommendation: (b).
E3. text.font_missing (AC-ASE-835.17, 838.1): section 7 rules 1 and 2 state Bundled and Embedded; Bitmap has no availability rule. (a) Bitmap is always available; (b) available when Project.bitmap_fonts holds it. Recommendation: (b).
E4. text.char_count (decision rows 2 and 3): no primitive for the Unicode scalar count of a str. (a) add a primitive; (b) define via an array of scalar values. Recommendation: (a).
E5. draw.text_payload_bytes (835.9, "A serialised cmd:draw.text body larger than limit.command_body_max"): (a) postcard size of TextDrawInput per DATA serialization.md; (b) a stated size function. Recommendation: (a).
E6. draw.error_code_of (835.21): (a) a polymorphic accessor over result(T, str); (b) per-command accessors. Recommendation: (a).
E7. AC-ASE-836.3 "by the store content hash of the project root without the history": project_root.hash exists (persistence/object-model.md:240) but the text does not say it excludes history. (a) use project_root.hash with the project id; (b) define a root without history. Recommendation: (b).
E8. AC-ASE-1505.1 array.strictly_increasing, "the pixels are visited in row-major order": not a primitive. (a) add it; (b) a step check. Recommendation: (a).
E9. AC-ASE-1511.5 command_class, "Both cmd:text.font_import and cmd:text.font_remove are ProjectEdit commands": ADR-1560 states the rule but no function exists. (a) define in persistence/history-undo.md; (b) here. Recommendation: (a).
E10. Static scans (AC-ASE-1500.4, 1507.6, 1513.8, 1513.1): the criterion says SHA-256 against the tokens.md manifest while the file uses BLAKE3; owner confirms the hash. Others: keep static evidence, no formal block.
E11. AC-ASE-1508.3 insert_text_dialog: no type; font and colour domains are not stated; the size has bounds. Owner states the domain.
E12. AC-ASE-1508.7 menu rows with ids and chords have no Noema form: (a) a table form for menu rows; (b) a fixed id list. Recommendation: (a).
E13. AC-ASE-838.2, 1510.1, 1510.3, 1512.1, 1512.8: cmd:text.font_import, cmd:text.font_remove and qry:text.fonts are not decision tables; the import table needs the four-column form with a Ref column, and its Limits line names six limits no row uses. Owner decides whether the parse limits belong in rows.
E14. text.font_hash: criteria AC-ASE-1510.x compare `Ok(text.font_hash(...))` but the Ok value is (State2, Effects); they should compare the row value.
E15. text.colour_row_read was a restatement of the criterion; the criterion should be checked against the actual draw.colour_mismatch of the stroke command (needs A1).

#### WG-6972 F. pencil-eraser-spray.md

F1. raster.pixel_perfect (AC-ASE-027.1, 027.2, 027.9) and l_corner_entries / removed_entries (027.8): RAS section 8.2 states the algorithm in prose only. (a) raster-algorithms.md adds a noema block; (b) this file defines it from 8.2 steps 0 to 3. Recommendation: (a).
F2. AC-ASE-006.8 versus section 3: section 3 canonicalises (grey 0 when alpha 0), AC-006.8 does not. (a) add canonicalisation to 006.8; (b) drop it from section 3. Recommendation: (a).
F3. AC-ASE-027.11 stroke.clip_of: (a) canvas and selection predicate; (b) the clip of the cells before pixel-perfect. Recommendation: (a).
F4. spray.dots, counter_runs_over_copies, centre_elements (AC-ASE-007.1, .3, .7, .8, .9; INV-ASE-009): need draw_unit_f64, defined by contracts.md section 12 in prose only. ARCH to give it as a noema block.
F5. Spray density, diameter and radius (AC-ASE-007.4, 007.5, 007.6): the removed helpers restated the criteria. Independent check: count dots written by the pipeline for a density D, and the extent of the written pixels for the diameter. Needs the dot-level functions of F4.
F6. draw.without_size_dynamic (AC-007.6) and draw.with_layer_background (AC-006.12): (a) dynamics.size.source = None, others kept; (b) the whole size dynamic reset to default. Recommendation: (a).
F7. stroke.visited_elements (AC-027.5) and stroke.image_over_centres (AC-027.4): the stamp visit list is not a function in the spec; define in brushes.md.
F8. shade.visit_result, step_value, max_ramp_distance, after_visits (AC-005.5, ink 019.1 to 019.3): ink-modes says shade.step_value is "production behaviour and is not defined here". Owner decides whether to define it.
F9. pixel_value.mode_of (INV-ASE-008): an Indexed pixel carries no transparent index. Owner decides the representation.
F10. AC-ASE-1300.5, 1100.4 tool.listed_settings: needs the ToolId declaration index (stroke-model section 2, 29 variants) to look up qry:tool.list.
F11. stroke.after_image: cmd:draw.stroke's argument order and chain signature are not visible to the translator (ill-typed against DrawTarget). Removed; fix with the translator order (A3).
F12. AC-ASE-006.1 is labelled exhaustive but samples 10,000 cases: the label or the evidence is wrong.
F13. Sentinel 0 in spray.settings_diameter and builtin_diameter for a Library source is a choice (unreachable for valid payloads): review.

#### WG-6972 G. ink-modes.md

G1. ink.apply Grayscale and Indexed arms are placeholders ("first slice") but AC-ASE-018.2 needs the Indexed arm, and InkParams has no transparent index. Owner decides whether InkParams gains it.
G2. AC-ASE-018.8, 1100.2, 1100.7: ui.opacity_field_hidden, draw.first_slice, draw.first_slice_unsupported, draw.applied_pixels are pipeline and UI predicates with no definition.
G3. The removed text.ink_used and shade.step_of_button were constants equal to the criterion. Independent check: read the InkParams of the executed stroke (`draw.ink_template`, text-tool section 4 step 7) for a Text command; read `InkParams.step` for the button.
G4. tool.uses_ink adds Gradient and Brush to the section 1 list (Pencil, Line, Curve, Rectangle, FilledRectangle, Ellipse, FilledEllipse, Contour, Polygon, Spray, PaintBucket) from other text. Owner confirms the section 1 list is not exhaustive.

#### WG-6972 H. errors.md

H1. AC-ASE-1420.1 to 1420.5, 1421.2: static checks over the document's own tables (error_registry.defined, each_condition_has_one_code, errors_field, lists, exercised_by_ac, command_name, registry_code, payload_violation_codes). (a) generate the registry from the tables as Noema values; (b) static evidence with no formal block. Recommendation: (b).
H2. AC-ASE-1420.6, 1421.1: existing questions in the file, unchanged.

#### WG-6972 I. navigation-picking.md and fill-gradient-effects.md (not edited)

I1. navigation-picking: the criteria rest on a UI-interaction model (interaction.final_state, interaction.command_log, boundary.*, keymap.default_keymap, keymap.tool_for_key, tool.ids, nav.table_tools, shape.constrained_point, shape_tool, colour_assigned, gen.ToolStateWithoutPrevious, gen.HandZoomSequence, gen.MoveInteractionSequence) and dotted case types (ase.hand_*, ase.zoom_*, ase.move_*), none defined; case fields are not stated. Owner states the interaction model and the case fields. tool.ids is definable from stroke-model's ToolId list.
I2. fill-gradient-effects: blur, jumble, gradient and flood helpers (ase.flood_reference, colour.max_channel_difference, raster.contains, raster.cells, gradient.nearest_cell, gradient.cells, blur.visit/output, jumble.output/visit, blur.visit_indexed, draw.target_cel_bounds, draw.seed_outside_canvas, target_kind, fill.canvas_cells) and dotted case types. The text of sections 4 and 5 states blur and jumble, so these are definable once the owner agrees on the vocabulary (the coordinator is reviewing a shared test vocabulary).

### 11.4 Pilot questions

The groups' questions are in `docs/criterion-harness/pilot/questions.md` (48 items, each with readings and a
recommendation). The ones that change a rule or a table, not just one criterion:

- **P1. Unsatisfiable subject.** `ink.apply` returns `Dst` for AlphaCompositing, CopyAlphaColor and LockAlpha, and for
  Indexed Simple (group E). AC-ASE-018.1 and 018.2 state the inks. Recommendation: fix `ink.apply` from ink-modes
  section 1, not the criteria.
- **P2. Table order against the prose** (`cmd:draw.text`). The text-length rows 2 and 3 come before the settings row 4 and
  the font row 10. So 835.7, 835.8, 835.10 and 838.1 ("invalid settings give `draw.invalid_settings`", "a missing font
  gives `draw.font_unavailable`") are false for empty text. Options: (a) reorder the table; (b) narrow the prose to
  non-empty text. Recommendation: (b), because the first failing code rule puts payload shape first everywhere else.
  The criteria now state the prose unchanged and will fail until the owner chooses.
- **P3. Mirror convention.** AC-ASE-028.9 mirrors by `A - (X - A)`, and symmetry section 2 by `axis_x2 - x`. 870.9 writes
  `width / 2` for a doubled axis. Recommendation: one convention, the doubled axis of section 2.
- **P4. Search visits or canvas count** (AC-ASE-052.3 against the fill table row 8). Recommendation: canvas count, which a
  query can observe. The internal visit count breaks O2 (052.2, 052.4).
- **P5. Cross-class faults** (AC-ASE-1421.2, "every command with two or more faults"). Pairs within one class are not
  covered by the rewrite. Recommendation: state the first-failing order per class pair in errors.md.
- **P6. Default settings assumed** (AC-ASE-005.1, 006.3). Recommendation: read them through `qry:tool.list`, as
  `fx.stroke_input` does. The text should not assume them.

## 12. What is left, by dependency

Each step names what it unblocks. Nothing here is ordered by size.

1. **Owner answers to Q1 to Q8, Q11 and Q13.** The rest copies these forms, so they come first. Q1, Q2 and Q3 are
   implemented on this branch and need only a yes or a no. Q11 decides the applier every fixture is written against, and
   Q13 decides what a pass counts as.
2. **The static rules in `specval`** (done for R1, R4', R7, F1, F4 to F6, D2 and D3: `tools/criterion_rules.py`, AC-VER-023.6,
   twelve negative fixtures in `tools/fixtures/specval/r6`, ratchet baseline `tools/criterion-rules-baseline.tsv`. Its
   5,532 findings on the committed tree: harness-name 3,594, no-anchor 1,481, guard-in-claim 261, fixed-fixture-size 146,
   no-record 27, not-a-state 17, table-path-observation 3, input-narrower-than-text 3. Still open: O2, R3, R4, R6, D1, and
   R4' on reach sets rather than on named guards): R1 (`criterion.harness-name`, including the fixture-argument form `audit.py`
   finds), R4' (guard in the claim), O2 (`criterion.internal-state-read`), F1 (fixture blocks), R3 (oracle independence),
   R4 (syntactic identity) and R6 (grounding). Promote `audit.py` into `specval`, with the corrections of section 6:
   - R1 by definition, not by prefix;
   - R1 on any argument that contains a fixture variable, and `criterion.subject-takes-fixture`;
   - R4 with one symbol per table;
   - R4' on reach sets;
   - R6 per comparison with the vocabulary closures removed;
   - the R7 listing, F4 listing, F5 refusal, D1 bound listing, and D3 through `run_criteria.py fidelity`.

   This needs step 1 and unblocks every rewrite at scale.
3. **Runner support (Q9, Noema WG-6965 line):**
   - `given` from the evidence's `domain([...])` rows;
   - `sampled(N, "Key", domain)`;
   - G1 vacuity over every implication shape, and G2 as a verdict;
   - fixture failures reported as such, and the F6 verdict;
   - R5 per named subject and per conjunct, subjects only, with the shared core and the missing operators (Q9).

   This needs step 1 and unblocks any verdict on the rewritten criteria.
4. **First runs, by the coordinator.** These need step 3:
   - `run_criteria.py run` on the three range criteria (AC-PHY-003.1, AC-ASE-965.1, AC-UI-661.3) and on the 85 tools
     criteria with every name defined;
   - then `run_criteria.py mutate` on the same set, so R5 can say which subjects no mutant reaches.

   A fixture that fails here (`fixture.step-refused`) is a spec defect in the commands it uses, and it is fixed first.
5. **Spec work the vocabulary depends on:**
   - the Q7 public queries (sprites of a document; typed `project.list` and `document.list`; history length; cel bounds;
     a cel's pixels);
   - Result types for the 195 commands (Q8);
   - a `project` field on `FixtureSprite`;
   - the record-update form (Q6);
   - the 50 `fx.*`, `obs.*` and `fixture.*` names the pilot uses and nothing defines (section 6.1). Each is defined in the
     vocabulary, replaced by a record update, or removed. `obs.executed_changes`, `fx.stamp_work_n` and
     `fx.stroke_changes_n` read internal work and are replaced by public readings or questions;
   - `fx.pen_points` with varying pressure, tilt and time (D2);
   - the applier of Q11;
   - the conjuncts that read `fx.effects` of a refused command are removed (AC-ASE-002.3, 003.3, 004.2, 1300.1, 1510.1;
     section 10). As with `fx.after`, the claim belongs to the transition.

   This needs step 1 and unblocks most of the remaining VD criteria in every area.
6. **Translator gaps:** `array.dedup`, `array.contains`, `not_err` over wrappers, `f64` floor and ceiling to integer,
   and the two unlabelled text tables. These are independent of the others.
7. **Area domain definitions:** the 362 prose rules the sample needs, and the tools area's own (`raster.pixel_perfect`,
   the stamp visit list, the shape outline samples, the text engine per WG-6972 E1 and E2). Each needs an independent
   definition and R5. This needs step 2 so that it cannot re-introduce the WG-6972 tautologies.
8. **Fixture library growth:**
   - the shared fixtures move from the area files into `spec/verification/criterion-harness.md` (the pilot's
     `fixture.text`, `fixture.fill`, `fixture.symmetry`, `fixture.hidden_sprite`, `fixture.locked_sprite` are
     candidates);
   - the scenario side gets its `SCN-FIX-n` setups (WG-6969);
   - every fixture a criterion uses gets its `FIX-` record and `AC-VER-FIX` criterion (F6), with facts at the ends of its
     domain as well as at the default point (section 3.3). Until then, no pass from that fixture is counted.

   This needs Q4.
9. **Differential run (Q14).** The anchored state rules are run against the emitted application through the adapter root.
   This needs Q11 (b) and step 4.
10. **The remaining areas, rewritten area by area.** These need steps 2 and 5. The order is by fixture reuse: editor,
   persistence, then frontend (whose behaviour claims move to scenarios, Q10), then the rest.

## 13. Review log

An adversarial review of this design, the vocabulary, the prototype audit, the measurement and the pilot rewrites. Each
entry gives the finding, the evidence and the change. Evidence ids are criteria of `spec/editor/pixel-editor/tools/` unless
another file is named. Counts were taken from the branch's files and from a full translation of the branch (holes 8,288,
none in `verification/criterion-harness.md`).

1. **R6 grounding is satisfied by the harness.**
   - Finding: `fx.fresh` reaches `app.step` and `app.init`, and every fixture calls `cmd:` functions. So every criterion
     that starts from a fixture is grounded, whatever it compares. `holds((F is fixture.sprite(..), array.len(tool.variants)
     == 29))` passes R6. The pilot's rise from 143 to 249 grounded criteria tracks the 237 uses of `fixture.sprite`.
   - Evidence: `spec/verification/criterion-harness.md` sections 1 and 3; the pilot table of section 10.
   - Change: R6 is measured per comparison, on the checked side, with the `fx.*`, `obs.*` and `fixture.*` closures
     removed (section 6.2). The pilot row is relabelled and qualified (section 10).
2. **`fx.effects` made "a refusal has no effects" true by definition.**
   - Finding: `fx.effects` returned `[]` on `Err`, the same defect group B found in `fx.after`.
   - Evidence: `spec/verification/criterion-harness.md`, block `fx.apply`. Conjuncts on refused commands in AC-ASE-002.3
     (`stroke-model-criteria.md`, twice), 003.3, 004.2, 1300.1 (`pencil-eraser-spray.md`) and 1510.1 (`text-tool.md`).
   - Change: `fx.effects` is undefined on `Err` (`fixture.effects-of-refusal`), and the vocabulary prose says why.
     Section 10 lists the affected criteria, and section 12 step 5 removes their conjuncts. The criteria themselves were not
     edited. They report a named failure until then. AC-ASE-1510.1 also shows two other defects. It quantifies over
     arbitrary bytes, so almost every case is a refusal, and its `fx.after` conjuncts were already undefined there. It
     reads `text.document_of` and `text.selection_of` of an `app_state`, which O2 refuses.
3. **R1 exempts every vocabulary prefix.**
   - Finding: `audit.py` skips every name that starts with `fx.`, `obs.`, `fixture.` or `oracle.`, defined or not. The
     pilot uses 50 such names that nothing defines, in 52 criteria. Some read internals under a vocabulary name:
     `obs.executed_changes` (the removed `draw.executed_changes`), `fx.stamp_work_n`, `fx.stroke_changes_n`. The audit's
     argument pattern also misses a helper applied to `state(F)` or another accessor of a fixture.
   - Evidence: `docs/criterion-harness/audit.py` line 48; a full translation of the branch. For example AC-ASE-003.1
     (`fx.sample_pressure`, `fx.sample_t`), `stroke-model-criteria.md` line 412 (`fx.stamp_work_n`).
   - Change: R1 decides the class from the definition, not the prefix. It matches any argument containing a fixture
     variable, and it refuses a subject that takes a fixture (`criterion.subject-takes-fixture`) (section 6.1). The audit
     counts in section 10 are marked as lower bounds. Section 12 steps 2 and 5 cover the fix.
4. **Area-local `fixture.*` blocks are a fourth place for helpers.**
   - Finding: area files define `fixture.*` names that are values, not states, and two that take an `app_state`. These are
     vocabulary by R1, so they are unfolded by R4 and not mutated by R5. Two area files still define `gen.*` blocks.
   - Evidence: `fixture.colour`, `fixture.ramp`, `fixture.ramp_entry`, `fixture.text_rgba`, `fixture.text_of`,
     `fixture.text_tool_settings` (value builders); `fixture.fill_settings`, `fixture.gradient_settings` (take
     `app_state`); `noema gen.FillInput` and `gen.GradientInput` in `fill-gradient-effects.md`.
   - Change: new rule F5 (`fixture.not-a-state`). Value builders live only in the vocabulary file (section 3.2).
5. **Fixtures and criteria bypass the app's command path.**
   - Finding: the vocabulary applies the table function alone. The app applies an accepted command through
     `transition.finish`: composites refreshed, epochs, wake, finalisation effects. Its envelopes count `next_command`,
     and the replay guard refuses a repeated id. `fx.envelope` uses `CommandId(1)` every time. `fx.replica` copies the
     formula of `app.input_step` for entropy 0. So fixture states after their first command are not app states, and
     `obs.composite` reads composites the app would have refreshed. `app.step` routes no event to most commands, so it
     cannot be the entry.
   - Evidence: `architecture/runtime.md` (`app.accepted`, `app.envelope`, `app.input_step`); `architecture/transition.md`
     rule E4 and `transition.finish`; nine uses of `VisibleComposite` or `obs.composite` in the pilot files.
   - Change: proposed rule F4 with the `criterion.table-path-observation` listing (section 3.2). Owner question Q11
     (applier, envelope counter, replica read), with recommendation (a) now and (b) later. Section 12 steps 1 and 5.
6. **`fx.fresh` as a public entry.**
   - Finding: `app.init`, `app.step` and `Started(0)` are public host-level inputs. The `app(..)` accessor is a read of a
     window field, which F1 did not mention.
   - Evidence: `spec/verification/criterion-harness.md` section 1.
   - Change: section 3.1 states that this is the one window-internal read and why it is sound. Everything after it falls
     under F4.
7. **Receipts are not on the app's path.**
   - Finding: `cmd:<id>.result` and `<table>.value.<n>` are derived for criteria. `app.lift` discards the `Result`, and no
     root reaches `.value.<n>`. Receipt claims check a definition the app does not evaluate, which is the `tool.variants`
     case. R6 counted `cmd:` (with `.result`) as grounding.
   - Evidence: `architecture/runtime.md` `app.lift`; `traceability/mechanical-forms.md` section 3.3.
   - Change: section 5 and R6 say receipts do not ground. New owner question Q12, recommendation (a)
     `ungrounded-receipt`.
8. **R4 misses tautologies that run through one table.**
   - Finding: `cmd:X`, `cmd:X.result` and the table's guards are separate symbols to R4, though they share their rows.
     The R4' prototype sees only directly named guards of `cmd:` tables, and not a guard reached through a defined helper.
   - Evidence: `audit.py` `table_guards` and the `called` set (only `cmd:`, `fx.stroke`, `fx.preview`).
   - Change: R4 treats one table as one symbol. R4' works on reach sets (section 6.2).
9. **R5 lets a shared core and a tautological conjunct through.**
   - Finding: R5 required a kill per named subject. A helper both sides reach can survive every mutant while a literal of
     the named subject kills the criterion. One strong conjunct also covers a tautological one beside it.
   - Evidence: `pilot.tsv` rows of AC-ASE-016.1 (`blur.window`) and 015.4 (`gradient.interpolated_colour`); AC-ASE-003.4,
     whose expected side is still `draw.dynamics_d` and `draw.dynamics_a8`.
   - Change: R5 per conjunct, plus the shared-core rule (`criterion.shared-core:<h>`) (section 6.2).
10. **The runner's mutator cannot produce many of the mutants R5 needs, and it counts harness kills.**
    - Finding: `run_criteria.py mutate` stops at the first kill and tries the first site of each operator only. It mutates
      the vocabulary first (nearest first, up to 40 definitions), and it has no mutant for `==`/`\==`, `f64` or string
      literals, constructors, table row order or deletion, guard conjuncts or argument order. Row-order claims (P2,
      AC-ASE-1421.2) cannot be killed, and error-code claims die only by a boundary flip at a case on the bound. A
      `literal-1` mutant of `fx.mouse_phase` kills AC-ASE-003.5 without saying anything about `cmd:draw.stroke`.
    - Evidence: `C:/dev/eidovra-wt/wg-6965/tools/eidovra-spec/run_criteria.py`, functions `mutants`, `reachable` and
      `do_mutate`.
    - Change: R5 mutates only subjects, credits each kill to the subject mutated, and lists the missing operators (section
      6.2). Q9 and section 12 step 3 carry them to the runner.
11. **The named boundaries are not sampled, starting with the worked example.**
    - Finding: AC-ASE-003.5 and 003.1 test the refused side of each bound once and on one side: tilt 90.5, coordinate
      +65536.5, pressure 1.5, a `t_us` lower than its predecessor. The accepted bound (90.0, 65536.0, 0.0, an equal time)
      and the lower ends are never tested, so the `>`/`>=` mutant of each guard survives. `fx.mouse_points` pins pressure
      1.0, tilt 0, eraser false and centred coordinates, so every "accepted" case is one point of the sample space.
    - Evidence: `stroke-model-criteria.md` lines 73 to 83 and 150 to 175; `spec/verification/criterion-harness.md`
      `fx.mouse_sample`.
    - Change: section 4.4 with rules D1 (both sides of every named bound, `criterion.bound-untested`) and D2 (inputs as
      varied as the text). `fx.pen_points` is added to section 12 step 5.
12. **A fixed pressure makes AC-ASE-003.4's named fault undetectable.**
    - Finding: the prose asks for "a pressure that varies per point", so that the emitting sample and its predecessor
      differ. Mouse points have constant pressure, so the off-by-one cannot change any value.
    - Evidence: AC-ASE-003.4 (`stroke-model-criteria.md` lines 120 to 141).
    - Change: D2 (section 4.4). The criterion is cited, not edited.
13. **32 x 32 and cells 0..31 everywhere, and narrowings marked `rewritten`.**
    - Finding: 184 of 257 `SpriteSize` uses are 32 x 32, and cells are mostly `range(int, 0, 31)`. AC-ASE-003.2's prose
      says random point pairs, and the rewrite uses integer centres in 0..31. At least six narrowed criteria have the
      status `rewritten`, against W3.
    - Evidence: a grep of `SpriteSize(` in the ten files; `pilot.tsv` notes of AC-ASE-003.2, 028.1, 028.15, 835.5, 870.6
      and 1105.4.
    - Change: D3 (a narrowed rewrite cannot be `rewritten`; `run_criteria.py fidelity` runs at landing).
14. **G1 sees only `=>`, and G2 was only a report.**
    - Finding: the pilot writes implications as `\+ A or B`, `X \== c or B` and `case` arms that return `true`, which G1
      does not count. Counted at the outermost `=>`, G1 would count the refinement guard, which holds in every case. G2
      had no verdict, so a criterion about `Ok` could pass with every case refused when written as a disjunction. The 10%
      threshold alone lets a large domain with a few dozen hits pass quietly.
    - Evidence: AC-ASE-003.2 (`array.len(points(P)) \== 2 or ..`), AC-ASE-003.4 (`.. < 9 or ..`).
    - Change: G1 normalises the implication shapes, excludes the refinement guard and adds an absolute floor of 30 cases.
      G2 is a verdict (`row-not-reached`) (section 4.3).
15. **The circle with the generated app.**
    - Finding: grounding (R6) does not break the circle; it shows only that the app uses a definition. Restatements and
      relation-only criteria pass by construction, except for the runner's mutants, and many metamorphic relations hold for
      whole families of wrong implementations (idempotence of a clamp, undo by snapshot). The design had no rule that
      requires an expectation from outside the spec.
    - Evidence: section 6.3 as written. AC-ASE-965.1 and the 21 restatements recorded with a reason in `pilot.tsv`.
    - Change: section 2 names what breaks the circle. New rule R7 (anchor). Owner questions Q13 (does a relation-only
      pass count) and Q14 (differential run against the emitted app). Section 12 step 9.
16. **Fixture facts exist only in this design.**
    - Finding: the claim that a fixture "cannot pass by depending on an internal" rests on `FIX-` records, `AC-VER-FIX`
      criteria and `SCN-FIX` scenarios, and none exists in the spec. The cross-check also covers only the default point
      of a parameterised fixture. `fixture.painted` is built with `cmd:draw.stroke`, so it co-varies with stroke criteria.
    - Evidence: a grep of `spec/` for `FIX-`, `AC-VER-FIX` and `SCN-FIX` finds nothing; `fill-gradient-effects.md`
      `fixture.paint_dot`.
    - Change: section 3.3 is qualified, and facts are required at the ends of the domain. New rule F6
      (`pass-unanchored-fixture`). Section 12 step 8.
17. **Pilot numbers that the files do not back.**
    - Finding:
      - `pilot.tsv` has 407 rows for 403 formal criteria. Four questions have no formal block.
      - The 39 tautologies overlap the restatement and weakening lists. A recount gives 34.
      - Group E's 33 "restatements" are a bare `yes` with notes about narrowing.
      - "7 weakened" lists eight ids.
      - AC-ASE-003.1 is `rewritten` but has a hole, and AC-ASE-003.4 is `rewritten` with its tautology intact.
      - The audit's 29 and 15 are rows-to-criteria counts from a prototype that skips prefixes.
    - Evidence: `docs/criterion-harness/pilot/pilot.tsv`, `audit-after.tsv` (46 R1 rows over 29 criteria, 23 R4' rows over
      15); the translation's hole for AC-ASE-003.1 (`spec.unknown-function:fx.sample_pressure`).
    - Change: section 10 corrected in place. The status counts are marked as self-reported upper bounds.
18. **Measurement claims that are overstated.**
    - Finding:
      - "247 of 247 are written with the vocabulary only" describes a reader classification, not written criteria, and
        the pilot needed 50 new vocabulary names.
      - The 489 names "of the 215 VD rows" are the needed names of all 300 rows. VD alone is about 445 names and 474 uses.
      - 10 of the 12 VO rows need a domain name, query or Result type besides the oracle, so "11% runnable as soon as
        rewritten" is 7% (22 of 300).
    - Evidence: `docs/criterion-harness/measure-300.tsv`, columns `class` and `needed`.
    - Change: section 9 corrected in place.
19. **`fx.refused` uses `""` for acceptance.**
    - Finding: `fx.refused(R) \== "code"` holds when the command is accepted, and `== ""` is acceptance only while no
      table has an empty code. The pilot uses both forms (`shapes.md` lines 947 and 948, `stroke-model.md` lines 1807 to
      1823).
    - Evidence: `spec/verification/criterion-harness.md`, block `fx.apply`.
    - Change: none now. An absence claim ("never returns X") is what these criteria state, and `err:` codes are
      `<namespace>.<name>` (mechanical-forms section 3.3), so none is empty. If Q11 (a) changes the applier, the
      sentinel should become an `option(str)`.
