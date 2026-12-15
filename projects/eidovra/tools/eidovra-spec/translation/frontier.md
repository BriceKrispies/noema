# Reachable-hole frontier of the application roots

Store: the whole translation of this branch (355 of 355 units) committed with `translate.py commit --batch-size 200`
onto a base built by `build.py` from the same spec revision (fingerprints match), under a 4.5 GiB job cap and a 300 s
wall: 189.7 s, peak 1.20 GiB.
Command: `noema-lang holes --db DB --root ID...` (Noema), which prints each holding definition and the frontier by reason.

## app.init and app.view

`noema-lang holes --root eid.impl.app.init --root eid.impl.app.view`: emission allowed, no hole or refusal is reachable.

## app.step (measured in the store)

`noema-lang holes --root eid.impl.app.step`: 13 definitions hold 10 distinct holes, all under the simulation tick and
the animation event effect:

```
4  hole:spec.unknown-function:run.first_failure          cmd.sim.step when.13/14 (error order, Q14)
1  hole:spec.constructor-arity:SimRun                    cmd.sim.step out.10
1  hole:spec.unknown-function:anim.event_payload         anim.fire_effect (Q10)
1  hole:spec.unknown-function:sim.pending_body_missing   cmd.sim.step when.5-9 (pending_* not defined, Q14)
1  hole:spec.unknown-function:sim.pending_body_not_dynamic
1  hole:spec.unknown-function:sim.pending_collider_not_kinematic
1  hole:spec.unknown-function:sim.pending_invalid
1  hole:spec.unknown-function:sim.pending_out_of_range
1  hole:spec.unknown-function:sim.stepped_state          cmd.sim.step out.15 (physics stepping not stated as blocks)
1  hole:spec.unknown-function:sim.tick_job_state         sim.tick_stepped (Q11)
```

Closed since the text count of WG-6739: `sm.acc` (int to i128): the translator now coerces int to every fixed width
with `iOfInt`, which checks the bounds (WG-6744 made the Rust lowering check them as the evaluator does).

## app.step after WG-6746 (measured on the translation by following references, not in the store)

Method: `translate.py translate`, then the references (`ref(...)`) of `$app.step` followed through the generated `.nl`; the store measurement (`noema-lang holes --root eid.impl.app.step`) is the coordinator's. The translation as a whole went from 8945 holes (1871 reasons) to 8906 (1852 reasons) in `report.json`.

Closed: `sim.pending_invalid`, `sim.pending_out_of_range`, `sim.pending_body_missing`, `sim.pending_body_not_dynamic` (blocks `sim.pending`), `run.first_failure` (`sim.step_run`), `spec.constructor-arity:SimRun` (row 10 now builds a `JobRequest` through `sim.step_request` and the new session through `sim.job_started_state`), `sim.tick_job_state` (Q11), `anim.event_payload` (Q10, with `id.text`), and the failure path of Q13 (the tick no longer fails for a failing `sim.step`). `sim.stepped_state` is a definition: the fold of `solver.run_steps` over `solver.sim_step`. 398 definitions are reached; the holes among them are seven named signatures with no equation, each stated with its reason in the ledger:

```
spec.signature-without-equation:solver.sim_step           solver.md section 11, questions 1 and 8
spec.signature-without-equation:sim.collider_kinematic    question 1 (row 9 of cmd:sim.step)
spec.signature-without-equation:sim.body_mass             question 2 (row 5)
spec.signature-without-equation:sim.step_request          question 4 (row 10)
spec.signature-without-equation:sim.step_job_id           question 4 (row 10)
spec.signature-without-equation:sim.session_hash          question 4 (row 10)
spec.signature-without-equation:sim.recording_extended    question 7 (row 15)
```

`sim.collider_object` (question 5) is held only by the receipt value of row 15, which `app.step` does not read.

## app.step as it was before WG-6739: holes reachable from every command definition, by area: holes reachable from every command definition, by area

Each line: the area, its commands, the definitions holding a hole, and the holes by reason (a definition may hold several).

```
animation: 51 commands, 450 definitions hold holes; spec.unknown-function 386, tr.cmd-ok-outcome-not-modelled 51, spec.ill-typed 12, spec.ambiguous-constructor 1
architecture: 11 commands, 25 definitions hold holes; spec.unknown-function 15, tr.cmd-ok-outcome-not-modelled 10, lang.no-empty-type 1
data-model: 15 commands, 135 definitions hold holes; spec.unknown-function 120, tr.cmd-ok-outcome-not-modelled 15
editor: 143 commands, 943 definitions hold holes; spec.unknown-function 784, tr.cmd-ok-outcome-not-modelled 143, spec.ambiguous-constructor 8, spec.ill-typed 5, spec.free-variable-undeclared 2, spec.accessor-on-non-record 1
environments: 30 commands, 143 definitions hold holes; tr.uses-untyped-definition 74, tr.cmd-ok-outcome-not-modelled 30, spec.signature-without-equation 15, spec.unknown-function 11, tr.array-higher-order 6, spec.ill-typed 4
export: 5 commands, 96 definitions hold holes; spec.unknown-function 91, tr.cmd-ok-outcome-not-modelled 5
frontend: 53 commands, 146 definitions hold holes; spec.unknown-function 91, tr.cmd-ok-outcome-not-modelled 53, spec.ambiguous-constructor 1, spec.ill-typed 1
geometry: 13 commands, 107 definitions hold holes; tr.uses-untyped-definition 50, spec.unknown-function 30, spec.signature-without-equation 14, tr.cmd-ok-outcome-not-modelled 13
mcp: 4 commands, 4 definitions hold holes; lang.no-empty-type 4
persistence: 40 commands, 197 definitions hold holes; spec.unknown-function 155, tr.cmd-ok-outcome-not-modelled 40, spec.unknown-name 2
physics: 32 commands, 225 definitions hold holes; spec.unknown-function 193, tr.cmd-ok-outcome-not-modelled 32
raster: 8 commands, 80 definitions hold holes; spec.unknown-function 51, spec.ambiguous-constructor 16, tr.cmd-ok-outcome-not-modelled 8, spec.free-variable-undeclared 4, spec.ill-typed 1
rendering: 40 commands, 210 definitions hold holes; spec.unknown-function 157, tr.cmd-ok-outcome-not-modelled 40, spec.signature-without-equation 4, spec.ambiguous-constructor 4, spec.ill-typed 2, spec.accessor-on-non-record 1
rigging: 20 commands, 171 definitions hold holes; spec.unknown-function 151, tr.cmd-ok-outcome-not-modelled 20
security: 5 commands, 31 definitions hold holes; spec.unknown-function 26, tr.cmd-ok-outcome-not-modelled 5
synthesis: 17 commands, 136 definitions hold holes; tr.qualified-term-in-expression 50, spec.unknown-function 41, tr.cmd-ok-outcome-not-modelled 17, spec.signature-without-equation 15, tr.uses-untyped-definition 8, tr.array-higher-order 4
ALL: spec.unknown-function 2302, tr.cmd-ok-outcome-not-modelled 482, tr.uses-untyped-definition 132, tr.qualified-term-in-expression 50, spec.signature-without-equation 48, spec.ambiguous-constructor 30, spec.ill-typed 25, tr.array-higher-order 11, spec.free-variable-undeclared 7, lang.no-empty-type 5, spec.unknown-name 5, spec.accessor-on-non-record 2, spec.call-arity 1
```
