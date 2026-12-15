# Domain events and subscriptions

Owner: ARCH. Subsystem index: [index.md](index.md). Effect: `Effect::Emit` ([effects-jobs.md](effects-jobs.md) §1).

Events tell subscribers (MCP clients, panels, automation) that something happened. They are facts
about applied commands. They never carry commands and they never change state.

### type:DomainEvent

- **Owner:** ARCH

```rust
pub enum DomainEvent {
    CommandApplied { command: CommandId, actor: ActorId },   // every successful top-level command
    TimerFired { key: TimerKey },                             // app.tick delivered a due timer
    JobChanged { job: JobId, status: JobStatus },             // a job record changed status
    Lagged { dropped: u64 },                                  // a subscriber's queue overflowed
    Receipt { command: CommandId, receipt: CommandReceipt },  // the value of a command that returns one (commands.md §4.2)
    Owned { namespace: SmolStr, name: SmolStr, payload: DetailValue }, // event of a namespace owner
}
```

`Owned` is how namespace owners publish their events without ARCH defining their payloads. `namespace`
is the command namespace of contracts §9.1, `name` is `[a-z][a-z0-9_]*`, and `payload` is a
`DetailValue` (commands.md §4). Every `Owned` event name must have an `evt:` table row in the specification
of its owner, and ARCH-LINT-022 checks that the set of names of those rows is closed. The owner writes its row
in its own document in the change that first emits the event, so the vocabulary is listed where the payload
is defined (rulings-r1 R7.9). The `evt:` identifier form is defined in `identifiers.md` §2.2 and §3.2
(DEF-ARCH-R1-141).

**Who may emit an `Owned` event** (ADR-0092 item 4). The namespace of an `Owned` event belongs to one area (contracts §9.1), and only a command of that area emits it. A command of another area never emits it: the other area hands its data to a command of the owner, and that command emits the event. One command may emit events of several namespaces of its own area (`cmd:branch.load_history` of PER emits `evt:history.loaded`). The namespace of an event does not have to equal the namespace of the emitting command; the area has to be the same.

**Shorthand.** An owner's text that writes `DomainEvent::ProjectOpened { project }` means the `Owned` event with `namespace = "project"`, `name = "opened"` and a `DetailValue::Map` payload with the keys of its `evt:` row. `DomainEvent` has no per-owner variants.

### type:JobStatus

- **Owner:** ARCH

```rust
pub enum JobStatus { Queued, Running, Done, Failed, Cancelled }
```

## 1. Emission

- `transition` appends `Emit(CommandApplied{..})` as the last effect of every successful top-level
  command (transition.md §2 step 6).
- Other events are emitted by the handler that causes them (`TimerFired` by `app.tick`, `JobChanged`
  by job commands).
- Emission order is the order of the effect list. Events from one command are never reordered.

## 2. The bus

The runtime owns the event bus (runtime.md §3). It is not in `AppState`: subscriptions are host
resources, and the core cannot observe them.

| Rule | Statement |
|---|---|
| B1 | Each subscriber has a FIFO queue of at most `EVENT_QUEUE_MAX = 1024` events. |
| B2 | Delivery to a subscriber preserves emission order. |
| B3 | When a queue is full, the oldest queued event is dropped and `dropped` is incremented; the next delivered event is `Lagged { dropped }` with the total dropped since the last `Lagged`. Delivery never blocks the runtime. |
| B4 | A subscription is created and removed by its host (MCP `subscribe` and `unsubscribe`, owned by MCP). ARCH defines no command for it. |
| B5 | A subscriber receives only events emitted after its subscription was created (no replay). Replay is the revision log (PER). |

## 3. Requirements

### REQ-ARCH-080 — Events are emitted in effect order
- **Statement:** Events appear to each subscriber in the order their `Emit` effects appear in the transition results.
- **Priority:** must

#### AC-ARCH-080.1 — Order preserved
- **Criterion:** For 10 000 random command sequences, the subscriber's received list equals the emitted list in order, zero violations, with a queue large enough not to overflow.
- **Verification:** property (TEST-ARCH-080)
- **Class:** exact

```formal
statement := all(Seq, command_sequence, holds(arch.received_events(Seq) == arch.emitted_events(Seq) and arch.dropped_count(Seq) == 0)).
evidence := sampled(gen.CommandSequence, 10000).
```

### REQ-ARCH-081 — Bounded queues report loss
- **Statement:** A subscriber whose queue overflows loses the oldest events and receives a `Lagged` event with the exact count.
- **Priority:** must

#### AC-ARCH-081.1 — Exact loss count
- **Criterion:** Emitting 1030 events to a subscriber that does not read keeps 1024 queued events; the first read returns `Lagged{dropped: 6}`, and the next read returns the 7th emitted event. Exact over 100 trials.
- **Verification:** unit (TEST-ARCH-081)
- **Class:** exact

```formal
statement := all(T, arch.loss_trial, holds(arch.queued_after_emit(1030) == 1024 and arch.first_read_after_emit(1030) == Lagged(6) and arch.second_read_after_emit(1030) == arch.emitted_event(7))).
evidence := sampled(gen.LossTrial, 100).
```

### REQ-ARCH-082 — Events are closed by name
- **Statement:** Every `Owned` event name used by an owner is listed in that owner's specification, and no other name is accepted.
- **Priority:** should

#### AC-ARCH-082.1 — Vocabulary check
- **Criterion:** archlint ARCH-LINT-022 finds zero `Owned` event names absent from the `evt:` table rows of the workspace specifications. Zero hits.
- **Verification:** static-analysis (TEST-ARCH-082)
- **Class:** exact

```formal
statement := holds(array.len(arch.unlisted_owned_names()) == 0).
evidence := static("ARCH-LINT-022").
```

## 4. Invariants

### INV-ARCH-011 — Events never change state
- **Statement:** Delivering or dropping an event changes no `AppState` value.
- **Verification:** property (TEST-ARCH-080)

```formal
statement := all(C, arch.delivery_case, holds(arch.state_after_delivery(C) == arch.state_before(C) and arch.state_after_drop(C) == arch.state_before(C))).
evidence := universal.
```

## 5. Testing, platform, security

- Platform: the bus is in `eidovra-runtime`; browser and native share the code.
- Security: an event payload contains no secret; owners must not emit capability material (SEC).
- Testing: TEST-ARCH-080 to TEST-ARCH-082 in [tests.md](tests.md).

## 6. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-080 to REQ-ARCH-082 in §3.

## 7. Vocabulary of events

### 7.1 Core events (ARCH)

These are the `DomainEvent` variants that ARCH emits. Each has a table-row identifier (identifiers.md §3.2).

| Identifier | Payload | Emitted by |
|---|---|---|
| `evt:app.command_applied` | `command` (id), `actor` | `transition`, step 8 of transition.md §2 (every successful top-level command) |
| `evt:app.timer_fired` | `key` | `cmd:app.tick`, step 3 (commands.md §5) |
| `evt:job.changed` | `job` (id), `status` (JobStatus) | job commands (effects-jobs.md §4) |
| `evt:app.lagged` | `dropped` (count) | the bus, rule B3 (§2) |
| `evt:app.receipt` | `command` (id), `receipt` (CommandReceipt) | the owner of the command, through `Effect::Emit` (commands.md §4.2) |

### 7.2 Owned events

Each owner lists its `Owned` events as `evt:<namespace>.<name>` table rows in its own document, with the
payload and the emitting command. ARCH-LINT-022 takes the names of all such rows of the workspace specifications as the
closed vocabulary, and a name not listed there is rejected. The `Owned` payload of every owner event is a `DetailValue::Map`.

The owner events at this revision: ANI `evt:anim.event_fired` (`animation/time.md` §9); ENV `evt:scene.changed` and `evt:scene.trigger_entered`; and the six events of PER, which this section confirms as `Owned` events of PER (CI-PER-13, DEF-ARCH-R7-882). The PER rows are in `persistence/_interfaces.md` "Owned events", and each is emitted by a PER command, so item 4 above holds.

| Event of PER | `namespace`, `name` | Payload as `DetailValue::Map` |
|---|---|---|
| `evt:project.opened` (PER) | `project`, `opened` | `project` Id; `recovery_pending` Bool; `id_map` a List of two-element List pairs `[source, target]`, each an `Id`, in ascending source order (present, possibly empty, for a `Copy` import only; Null otherwise), as in `persistence/_interfaces.md` |
| `evt:project.open_failed` (PER) | `project`, `open_failed` | `location` Text, the canonical text of the `StoreLocation`, as in `persistence/_interfaces.md` "Owned events"; `code` Text, the `ErrorCode` text |
| `evt:revision.loaded` (PER) | `revision`, `loaded` | `revision` Id |
| `evt:branch.loaded` (PER) | `branch`, `loaded` | `branch` Id |
| `evt:history.loaded` (PER) | `history`, `loaded` | `branch` Id; `loaded` Int |
| `evt:revision.compared` (PER) | `revision`, `compared` | `key` Text, 64 lowercase hexadecimal characters of the lookup key hash |

This table fixes only the mapping of each payload field to a `DetailValue`; the meaning and the emitting command of each field are PER's rows. The rows are not repeated here, so each event keeps one definition.
