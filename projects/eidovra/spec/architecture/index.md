# Architecture (ARCH): functional core, transitions, effects, enforcement

Owner area: ARCH. Identifier range: `REQ-ARCH-001`–`999`, `INV-ARCH-001`–`999`, `TEST-ARCH-*`, ADR range
`0100`–`0149`. Binding background: [contracts.md](contracts.md) (highest authority; every rule here
conforms to it), [glossary-core.md](glossary-core.md).

Every number of the ADR range is used, so the round-8 records of ARCH take numbers of the principal range (rulings-r1 R11.3): ADR-0090 (open set, heads, undo cursor, project gate, historic inputs), ADR-0091 (contract amendments), ADR-0092 (host-answered queries and vocabulary), ADR-0093 (status ledger) and ADR-0094 (start-up input, actor eviction, job running time).

Documents of this subsystem:

| Document | Covers |
|---|---|
| [crate-graph.md](crate-graph.md) | The 47 workspace members, their classes, the permitted dependency edges, external crate policy |
| [state-model.md](state-model.md) | `AppState`, `SessionState`, `DerivedStore` and their rules, bounds |
| [state-model-requirements.md](state-model-requirements.md) | Requirements REQ-ARCH-010 to 015, 126, 128 and 129 of the state model |
| [commands.md](commands.md) | `Command` enum, mapping, JSON shape, `CommandEnvelope`, errors, `app.*` and `txn.*` commands |
| [commands-requirements.md](commands-requirements.md) | Requirements REQ-ARCH-020 to 036 of the command model |
| [gates-requirements.md](gates-requirements.md) | Requirements REQ-ARCH-160 to 170 and their tests: project gate, effect egress, historic inputs, host-answered queries, start-up input, off-frame turn of large transactions |
| [transition.md](transition.md) | The dispatcher algorithm, envelope checks, preconditions, transactions, dry run |
| [queries.md](queries.md) | `QueryRequest`, `QueryResult`, `QueryError`, ARCH queries |
| [effects-jobs.md](effects-jobs.md) | `Effect`, `EffectId`, `EffectResult`, jobs, the Step protocol, `effect.result` and `job.*` commands |
| [effects-jobs-requirements.md](effects-jobs-requirements.md) | Requirements REQ-ARCH-060 to 069 of effects and jobs |
| [runtime.md](runtime.md) | The single writer, the effect runner, event loops for native, browser and headless hosts |
| [domain-events.md](domain-events.md) | `DomainEvent`, the event bus, bounded subscriptions |
| [incremental-computation.md](incremental-computation.md) | Content-keyed derived store, eviction policy, incremental regeneration |
| [derived-content.md](derived-content.md) | Content classes, evaluation stages, product keys, references and overrides, corrections over generated output, baking, the dependency graph and its dep queries (REQ-ARCH-200 to 211) |
| [bulk-operations.md](bulk-operations.md) | Result references, expansion and planned transactions (REQ-ARCH-220 to 222) |
| [diagnostics.md](diagnostics.md) | The `diag` namespace, the diagnostic ring, `LogRecord` |
| [seeds.md](seeds.md) | `Seed`, `StreamKey`, stream derivation, counter draws |
| [enforcement-lints.md](enforcement-lints.md) | Workspace lints, the canonical `clippy.toml`, forbidden paths, `cargo-deny` |
| [archlint.md](archlint.md) | `eidovra-archlint` rules ARCH-LINT-001 to 028, fixtures, exit codes |
| [tests.md](tests.md) | Every `TEST-ARCH-*` with its `Verifies` |
| [_interfaces.md](_interfaces.md) | Consumes, provides and contract issues across areas |

The sections below follow the 20 sections of the subsystem template (spec/README.md), in order.

## 1. Purpose

ARCH defines how Eidovra is built so that its domain is a pure function of explicit inputs. It fixes the one
state value, the one transition function, the one query function, the effect boundary, the job model,
the event loop of each host, and the mechanical checks that keep all of it true. Every other area
depends on these rules.

## 2. Scope

In scope: the Cargo workspace and its dependency rules; `AppState` and its layers; the command, query
and effect types of the `app`, `txn`, `effect`, `job`, `diag` namespaces and the enum shapes that every
namespace joins; the transition algorithm; seeds; derived storage; domain events; the runtime and the
host event loops; the lint and archlint configuration.

Out of scope: the content of other namespaces (owned by their areas), storage formats (PER), the GPU
adapter (REN), platform adapters (PLAT), the UI layout (UI), and the MCP protocol (MCP).

## 3. Responsibilities

- Own the types of contracts §9.2 assigned to ARCH: `AppState`, `SessionState`, `DerivedStore`,
  `CommandEnvelope`, `Command`, `ExecutionMode`, `Precondition`, `QueryRequest`, `QueryResult`,
  `QueryError`, `CommandError`, `Effect`, `EffectId`, `EffectResult`, `JobRequest`, `JobKind`, `JobId`,
  `ActorId`, `CommandId`, `DomainEvent`, `Seed`, `StreamKey`.
- Define the envelope, error and identifier rules every namespace follows.
- Define the enforcement: lints, forbidden lists, graph rules and archlint.

## 4. Explicit non-responsibilities

- ARCH does not define domain commands beyond `app`, `txn`, `effect`, `job`, `diag`.
- ARCH does not define storage (PER), rendering (REN), platform APIs (PLAT), widgets (UI) or MCP transports (MCP).
- ARCH does not choose numeric budgets of performance; PERF owns the values that this area's rules reference.
- ARCH does not decide what a job computes; the owning area does.

## 5. Dependencies

Consumed from other areas, listed exactly in [_interfaces.md](_interfaces.md): identifier and hashing types
(DATA), project lifecycle and head lookups (PER), namespace command enums (every owner), request types
(PER, REN, PLAT, UI), budget constants (PERF), host capability names (SEC), and the MCP tool generator (MCP).

## 6. Data structures

Defined in [state-model.md](state-model.md) (layers, session, derived store), [commands.md](commands.md)
(envelope, command enum, error types), [queries.md](queries.md), [effects-jobs.md](effects-jobs.md),
[domain-events.md](domain-events.md), [diagnostics.md](diagnostics.md), [seeds.md](seeds.md) and
[incremental-computation.md](incremental-computation.md). Each type has one definition, in one of these files.

## 7. Public interfaces

| Interface | Crate | Signature or definition |
|---|---|---|
| `transition` | `eidovra-core` | `fn transition(&AppState, &CommandEnvelope) -> Result<(AppState, Vec<Effect>), CommandError>` (contracts §4) |
| `query` | `eidovra-core` | `fn query(&AppState, &QueryEnvelope) -> Result<QueryResult, QueryError>` |
| `apply` | `eidovra-runtime` | `Runtime::apply(&mut self, RuntimeInput)`; the only writer |
| `EffectRunner` | `eidovra-runtime` | trait, runtime.md §1.1 |
| `TimerAdapter` | `eidovra-runtime` | trait, runtime.md §1.1 |
| `describe_effects` | `eidovra-core` | pure, effects-jobs.md §1.2 |
| `Seed::derive`, `draw_u64`, `draw_unit_f64` | `eidovra-seed` | seeds.md §1 |
| ARCH commands | `eidovra-core` | `cmd:app.quit`, `cmd:app.tick`, `cmd:app.timer_set`, `cmd:app.timer_clear`, `cmd:txn.apply`, `cmd:effect.result`, `cmd:job.cancel`, `cmd:job.progress`, `cmd:diag.record`, `cmd:diag.set_level`, `cmd:diag.clear` |
| ARCH queries | `eidovra-core` | `qry:app.status`, `qry:job.get`, `qry:job.list`, `qry:diag.records` |

Every command and query of this table is exposed as an MCP tool and a CLI form (ADR-0010), named in its
definition's `Surfaces` field.

## 8. Functional transformations

- `transition`: envelope check, precondition, dispatch, bookkeeping, finalisation (transition.md §2).
- `query`: total read of a state (queries.md).
- `store_insert`, `store_touch`, `evict`: pure transformations of the derived store (incremental-computation.md).
- `describe_effects`: pure projection of an effect list to descriptions (effects-jobs.md §1.2).
- `draw_u64`, `draw_unit_f64`, `Seed::derive`: pure counter and stream functions (seeds.md).

## 9. Algorithms

- Dispatch and finalisation: [transition.md](transition.md) §2.
- Transaction flattening and nesting check: transition.md §4.2.
- Wake computation (minimum of timers): state-model S7 and transition.md §2.3.
- Eviction by `(last_used_epoch, ContentHash)` order: incremental-computation.md §4.
- Event bus with bounded queues and `Lagged` reporting: domain-events.md §2.
- Seed derivation by BLAKE3 derive-key mode and SplitMix64 finalizer: seeds.md §1.
- Static checks by syn and cargo metadata: archlint.md §3.

## 10. State transitions

- `AppState`: one value per host, replaced only by `Runtime::apply` on `Ok` (runtime.md §2).
- Job lifecycle `Queued → Running → Done | Failed | Cancelled`: effects-jobs.md §3.4.
- Session rules S1–S24 hold after every transition (state-model §2.1).
- Runtime loop per frame or per wake: runtime.md §6.

## 11. Mathematical semantics

- Seed derivation and draws: exact definitions in seeds.md §1; the draw is an integer mixing function and
  its unit-interval map is exact because `2^-53` is representable.
- Ordering of effect ids and derived keys: lexicographic order of tuples and `ContentHash` bytes.
- No transcendental function is used by ARCH; the rule is enforced by enforcement-lints §2.2 and
  archlint ARCH-LINT-014.

## 12. Invariants

| ID | Statement (short) | Defined in |
|---|---|---|
| INV-ARCH-001 | Every commit satisfies the crate graph rules | crate-graph.md §8 |
| INV-ARCH-002 | No layer value aliases mutable state | state-model.md §6 |
| INV-ARCH-003 | Canonical encoding of `AppState` is deterministic | state-model.md §6 |
| INV-ARCH-004 | Derived entries are immutable | state-model.md §6 |
| INV-ARCH-005 | `derived.total_bytes` is the sum of entry sizes | state-model.md §6 |
| INV-ARCH-006 | Command identifier and variant agree | commands.md §8 |
| INV-ARCH-007 | Success advances the actor's last command id and epoch | transition.md §9 |
| INV-ARCH-008 | Query results are a function of the state | queries.md §4 |
| INV-ARCH-009 | Effects in flight are exactly the tracked ones | effects-jobs.md §7 |
| INV-ARCH-010 | State equals the replay of its envelope log | runtime.md §8 |
| INV-ARCH-011 | Events never change state | domain-events.md §4 |
| INV-ARCH-012 | Diagnostic ring bound and sequence monotonicity | diagnostics.md §5 |
| INV-ARCH-013 | No hidden randomness | seeds.md §5 |
| INV-ARCH-014 | No lint silenced in core | enforcement-lints.md §7 |
| INV-ARCH-015 | archlint never passes an unread file | archlint.md §6 |

## 13. Error behaviour

Errors are values (contracts §16). `CommandError` and `QueryError` share one shape (commands.md §4).
Every error code is an `err:` table row of its owner; each command or query lists its codes. A rejected
envelope leaves the state unchanged (transition.md §2; runtime.md R2). Effects that fail return
`EffectResult` with `Err` (effects-jobs.md §2). The transition never panics (REQ-ARCH-040). archlint
exits 2 for its own failures, never 0 (archlint.md §1).

## 14. Edge cases

- Clock moving backwards: `app.tick` clamps `last_tick` to the maximum (commands.md, `app.tick` step 1).
- Due time in the past: timer fires on the next tick (commands.md, `app.timer_set`).
- Result of a cancelled job: ignored (effects-jobs.md REQ-ARCH-061).
- Duplicate cancel: `err:job.not_cancellable` (effects-jobs.md §4.2).
- Transaction of length 0: accepted, no state change, one outer `CommandApplied` event.
- Diagnostic ring full: oldest record removed, `dropped` incremented (diagnostics.md).
- Derived output larger than the budget: not cached; its job is still `Done` (incremental-computation.md §2).
- Stream key of 256 bytes: accepted; 257 bytes: `err:app.invalid_stream_key`.

## 15. Resource constraints

| Constant | Value | Where |
|---|---|---|
| `TXN_COMMANDS_MAX` | 4096 sub-commands | transition.md §4.1 |
| Encoded transaction size | 4 MiB | commands.md §9 |
| Envelope JSON size | 4 MiB | commands.md §9 |
| `CANCELLED_EFFECTS_MAX` | 1024 | state-model REQ-ARCH-012 |
| `TIMERS_MAX` | 256 | state-model REQ-ARCH-012 |
| `SELECTION_ITEMS_MAX` | 4096 per `(actor, document)` set | state-model REQ-ARCH-012 (constant owned by UI) |
| `JOB_RECORDS_MAX` | 4096 | state-model REQ-ARCH-012 |
| Active jobs per actor | 64 | effects-jobs.md §3.5 |
| `JOB_INPUT_INLINE_MAX` | 64 MiB | effects-jobs.md §3.1 |
| `JOB_WORKERS_MAX` native / browser | 8 / 4 | effects-jobs.md §3.5 |
| `DIAG_RING_CAPACITY` | 1024 | state-model REQ-ARCH-012 |
| `EVENT_QUEUE_MAX` | 1024 per subscriber | domain-events.md §2 |
| `StreamKey` length | 1–256 bytes | seeds.md |
| Derived budget (native / browser) | PERF-owned, 1 GiB / 256 MiB | incremental-computation.md §4 |

## 16. Platform considerations

The core compiles for `x86_64` and `aarch64` native targets and for `wasm32-unknown-unknown`
(crate-graph.md §9). Determinism across them is REQ-ARCH-046. The host differences are the wake
mechanism and the job transport (runtime.md §5, effects-jobs.md §3.5). A browser session cannot host MCP
and reaches it through the native host (runtime.md §6.4, ADR-0010). Browser worker count is bounded by
the browser's hardware concurrency, not by a fixed number of threads.

## 17. Security considerations

Core crates have no ambient authority (crate-graph.md §5). Capabilities are checked by the host at the
edge, before envelopes from MCP are submitted (runtime.md §9). Host-only commands (`app.tick`,
`effect.result`, `job.progress`) are gated by SEC capabilities named in their definitions. Diagnostic
records and error details carry no secrets and no paths outside the project (commands.md E2,
diagnostics.md §6). Seeds contain no secret; derived keys are constant context strings (seeds.md).

## 18. Interaction behaviour

- The UI translates input into `CommandEnvelope` values and calls `query`; it contains no domain logic
  (ARCH-LINT-010 and ARCH-LINT-023).
- A command submitted during a frame applies before the next frame (runtime.md REQ-ARCH-071).
- Menu actions are commands: each `ui:menu…` surface in a command definition names one command.
- Dry run gives a preview with the same state and effects as execution (transition.md §5).
- MCP tools are generated from the command and query registry (ADR-0010); internal commands such as
  `job.progress` are ordinary generated tools with their own capability gate.

## 19. Testing requirements

All tests are listed in [tests.md](tests.md) with `Verifies`. The domain test suite for ARCH runs as a
property, unit, exhaustive, conformance, replay, fuzz and static-analysis mix (identifiers.md §5). Coverage
of the functional core is measured by the verification area (VER); ARCH requires that every rule
of archlint and every lint of enforcement-lints has a fixture pair (REQ-ARCH-120).

## 20. Acceptance criteria

The acceptance criteria are those of the requirements of this area:

- Crate graph and dependency rules: REQ-ARCH-001 to REQ-ARCH-005.
- State model: REQ-ARCH-010 to REQ-ARCH-015, REQ-ARCH-126, REQ-ARCH-128 and REQ-ARCH-129.
- Commands, envelopes, errors and the `app`/`txn` namespaces: REQ-ARCH-020 to REQ-ARCH-023, REQ-ARCH-030 to REQ-ARCH-036.
- Transition dispatcher: REQ-ARCH-040 to REQ-ARCH-046.
- Queries: REQ-ARCH-050 to REQ-ARCH-052.
- Effects and jobs: REQ-ARCH-060 to REQ-ARCH-069.
- Runtime and host loops: REQ-ARCH-070 to REQ-ARCH-075.
- Domain events: REQ-ARCH-080 to REQ-ARCH-082.
- Derived store: REQ-ARCH-090 to REQ-ARCH-093 and REQ-ARCH-127.
- Diagnostics: REQ-ARCH-094 to REQ-ARCH-095.
- Seeds: REQ-ARCH-100 to REQ-ARCH-101.
- Lints and deny rules: REQ-ARCH-110 to REQ-ARCH-112.
- archlint: REQ-ARCH-120 to REQ-ARCH-122.

Each requirement has at least one acceptance criterion with a verification method and a class.

## 21. Withdrawn identifiers

These identifiers appear in binding or accepted text that this area cannot edit. Each keeps its definition heading with the
withdrawal body of identifiers.md section 3, so that a reference to it is not a dangling reference.

### type:Side
- **Owner:** ARCH
- **Withdrawn:** the name `Side` is not a type of the specification. rulings-r1 R8 renamed it by area: UI uses `DockSide` and GRM uses `BodySide`; superseded by type:DockSide and type:BodySide.

```rust
// Withdrawn: no definition.
```

### type:Light
- **Owner:** ARCH
- **Withdrawn:** REN has no light table and no `Light` type (ADR-0417, ADR-0138, rulings-r1 R9.1); the key light is `type:LightConvention` of the art direction, and additional lights are scene objects; superseded by type:LightConvention.

```rust
// Withdrawn: no definition.
```
