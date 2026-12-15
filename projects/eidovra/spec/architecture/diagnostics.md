# Diagnostics (diag namespace)

Owner: ARCH. Subsystem index: [index.md](index.md). Session field: `SessionState::diag` (state-model §2).

Diagnostics are the application's own log, kept as session data so that MCP and the UI can read it.
Host log output is separate: a `Log` effect writes to the platform log sink and does not enter state.

### type:DiagnosticSeverity

- **Owner:** ARCH

The severity of an export or validation diagnostic (`export/_interfaces.md`): `Error`, `Warning`, `Info`.

```rust
pub enum DiagnosticSeverity { Error, Warning, Info }
```

### type:LogLevel

- **Owner:** ARCH

```rust
pub enum LogLevel { Trace, Debug, Info, Warn, Error }   // ordered Trace < Debug < Info < Warn < Error
```

### type:DiagRecord

- **Owner:** ARCH

```rust
pub struct DiagRecord {
    pub seq: u64,               // strictly increasing, assigned when appended
    pub level: LogLevel,
    pub at: Timestamp,          // from the command's issued_at (metadata)
    pub actor: ActorId,
    pub source: SmolStr,        // owner namespace, e.g. "job", "store"
    pub message: String,        // English, one sentence, at most 512 bytes
    pub details: ErrorDetails,  // commands.md §4 shape
}
```

### type:LogRecord

- **Owner:** ARCH

```rust
pub struct LogRecord {
    pub level: LogLevel,
    pub source: SmolStr,
    pub message: String,
}
```

`Effect::Log(LogRecord)` is what a handler returns when it wants the host to write a line. It does
not change `diag`.

### type:DiagRing

- **Owner:** ARCH

```rust
pub struct DiagRing {
    pub capacity: u32,          // DIAG_RING_CAPACITY = 1024
    pub min_level: LogLevel,    // default Info
    pub records: Vector<DiagRecord>, // oldest first
    pub dropped: u64,
    pub next_seq: u64,          // seq for the next appended record, starts at 1
}
```

The `DiagRing` in state-model §2 is this type; the state-model draft lists its fields and this block is
authoritative for them.

The ring of a freshly started process (`state-model.md` section 7): capacity `DIAG_RING_CAPACITY` = 1024, `min_level = Info`, no record, nothing dropped, and the next sequence number is 1 (`next_seq`, "starts at 1").

```noema diag_ring.initial
def diag_ring.initial :: diag_ring.
diag_ring.initial := DiagRing(1024, Info(), array.empty(), 0, 1).
```


### type:DiagCommand

- **Owner:** ARCH

```rust
pub enum DiagCommand {
    Record { level: LogLevel, source: SmolStr, message: String, details: ErrorDetails }, // cmd:diag.record
    SetLevel { level: LogLevel },                                                         // cmd:diag.set_level
    Clear,                                                                                // cmd:diag.clear
}
```

### type:DiagQuery

- **Owner:** ARCH

```rust
pub enum DiagQuery {
    Records { since_seq: Option<u64>, min_level: Option<LogLevel>, limit: u32 },   // qry:diag.records
}
```

### type:DiagQueryResult

- **Owner:** ARCH

```rust
pub struct DiagQueryResult {
    pub records: Vec<DiagRecord>,   // oldest first, at most `limit`
    pub dropped: u64,
    pub next_seq: u64,
}
```

## 1. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_diag_source_max` | `32` | characters | `REQ-ARCH-094` |
| `limit.arch_diag_message_max` | `512` | bytes | `REQ-ARCH-094` |
| `limit.arch_diag_query_limit_max` | `1024` | records | `REQ-ARCH-095` |

### cmd:diag.record — Append a diagnostic record

- **Satisfies:** REQ-ARCH-094
- **Gating:** REQ-ARCH-094, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** none
- **Limits:** limit.arch_diag_source_max, limit.arch_diag_message_max
- **Payload:** `{ level: LogLevel, source: SmolStr, message: String, details: ErrorDetails }`.
  `source` matches `[a-z][a-z0-9_]{0,31}`; `message` is 1 to 512 bytes.
- **Result:** `()`. If `level < min_level` nothing is stored. Otherwise a record with the next `seq`
  is appended, and when `records.len() == capacity` the oldest is removed and `dropped` is incremented.
- **Errors:** `err:diag.invalid_record` (details: `field`, `limit`).
- **Undo:** None.
- **Surfaces:** UI: none (diagnostics are written by owners and by the host; the log panel only reads them through `qry:diag.records`); MCP: `diag_record`; CLI: `eidovra diag record`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ diag.source_ok(Source, limit.arch_diag_source_max)` | `err:diag.invalid_record` | `REQ-ARCH-094` |
| 2 | `str.byte_len(Message) < 1 or str.byte_len(Message) > limit.arch_diag_message_max` | `err:diag.invalid_record` | `REQ-ARCH-094` |
| 3 | `\+ diag.level_passes(State, Level)` | `ok(State, unit(), [])` | `REQ-ARCH-094` |
| 4 | `true` | `ok(diag.appended_state(State, Level, Source, Message, Details), unit(), [])` | `REQ-ARCH-094`, `AC-ARCH-094.1` |

`diag.source_ok(Source, N)` holds when `Source` is one to `N` characters, the first a lower-case letter and the others lower-case letters, digits or underscores (`[a-z][a-z0-9_]{0,N-1}`). `diag.level_passes(State, Level)` holds when `Level` is at least the `min_level` of `State`; a record below it is not stored and the command returns `Ok` with the state unchanged. `diag.appended_state(...)` is `State` with a record carrying the next `seq` appended; when the ring already holds its capacity the oldest record is removed and `dropped` is incremented. The rows follow the section: the payload checks first, then the level filter: a record with an invalid source or message is refused even when its level is below `min_level`.

### cmd:diag.set_level — Change the minimum level

- **Satisfies:** REQ-ARCH-094
- **Gating:** REQ-ARCH-094, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** none
- **Limits:** none
- **Payload:** `{ level: LogLevel }`.
- **Result:** `()`. Sets `min_level`. Records already stored are not removed.
- **Errors:** none beyond the envelope errors.
- **Undo:** None.
- **Surfaces:** menu `ui:menu.help.log_level` (via the form, panel or submenu it opens); MCP: `diag_set_level`; CLI: `eidovra diag level <level>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(diag.level_state(State, Level), unit(), [])` | `REQ-ARCH-094` |

`diag.level_state(State, Level)` is `State` with `min_level` set to `Level`; stored records are kept.

### cmd:diag.clear — Remove stored records

- **Satisfies:** REQ-ARCH-094
- **Gating:** REQ-ARCH-094, REQ-ARCH-040, REQ-ARCH-047, REQ-SEC-002
- **Effects:** none
- **Limits:** none
- **Payload:** `{}`.
- **Result:** `()`. Empties `records`; `dropped` is kept; `next_seq` is kept (sequence numbers never repeat).
- **Errors:** none.
- **Undo:** None.
- **Surfaces:** menu `ui:menu.help.clear_log`; MCP: `diag_clear`; CLI: `eidovra diag clear`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(diag.cleared_state(State), unit(), [])` | `REQ-ARCH-094`, `AC-ARCH-094.2` |

`diag.cleared_state(State)` is `State` with `records` emptied; `dropped` and `next_seq` keep their values.

## 2. Queries

### qry:diag.records — Read records

- **Satisfies:** REQ-ARCH-095
- **Gating:** REQ-ARCH-050, REQ-ARCH-052, REQ-ARCH-095
- **Limits:** limit.arch_diag_query_limit_max
- **Parameters:** `{ since_seq: Option<u64>, min_level: Option<LogLevel>, limit: u32 }`, `limit` in `1..=1024`.
- **Result:** records with `seq > since_seq` (all when absent) and `level >= min_level`, oldest first,
  at most `limit`, plus `dropped` and `next_seq`.
- **Errors:** `err:diag.invalid_limit` (details: `limit`, `max = 1024`).
- **Surfaces:** UI: `ui:panel.log`; MCP: `diag_records`; CLI: `eidovra diag log`.

The payload is `DiagQuery::Records`, and the result is `DiagQueryResult` (type definitions above).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit < 1 or Limit > limit.arch_diag_query_limit_max` | `err:diag.invalid_limit` | `REQ-ARCH-095`, `AC-ARCH-095.1` |
| 2 | `true` | `ok(diag.records_of(State, SinceSeq, MinLevel, Limit))` | `REQ-ARCH-095`, `AC-ARCH-095.1` |

`diag.records_of(State, SinceSeq, MinLevel, Limit)` is the `Records(...)` variant of `DiagQueryResult`: the stored records with `seq` above `SinceSeq` (all when `SinceSeq` is `None()`) and level at or above `MinLevel` (all when `MinLevel` is `None()`), oldest first, at most `Limit` of them, with `dropped` and `next_seq`. `SinceSeq` and `MinLevel` are the `Option` parameters of the query.

## 3. Requirements

### REQ-ARCH-094 — Diagnostic ring is bounded and ordered
- **Statement:** The ring holds at most `DIAG_RING_CAPACITY = 1024` records, removes the oldest first, and assigns strictly increasing sequence numbers that are never reused.
- **Priority:** must

#### AC-ARCH-094.1 — Ring trims deterministically
- **Criterion:** After appending 1030 records to an empty ring of capacity 1024, `records.len() == 1024`, `dropped == 6`, the first stored record has `seq == 7`. Exact.
- **Verification:** unit (TEST-ARCH-094)
- **Class:** exact

```formal
statement := holds(array.len(diag.records(diag.append_n(diag_ring.initial, 1030))) == 1024 and diag.dropped(diag.append_n(diag_ring.initial, 1030)) == 6 and diag.first_seq(diag.append_n(diag_ring.initial, 1030)) == 7).
evidence := concrete.
```

#### AC-ARCH-094.2 — Sequence numbers survive clear
- **Criterion:** After `diag.clear` and 10 further records, the new records have `seq` 1031 to 1040 when 1030 were appended before the clear. Exact.
- **Verification:** unit (TEST-ARCH-094)
- **Class:** exact

```formal
statement := holds(diag.seqs_of_appended(diag.clear(diag.append_n(diag_ring.initial, 1030)), 10) == diag.seq_range(1031, 1040)).
evidence := concrete.
```

### REQ-ARCH-095 — Diagnostic queries are bounded
- **Statement:** `diag.records` returns at most 1024 records per call and rejects other limits.
- **Priority:** must

#### AC-ARCH-095.1 — Limit enforced
- **Criterion:** Limits 0 and 1025 return `err:diag.invalid_limit`; 1 and 1024 return at most that many records. Exact.
- **Verification:** unit (TEST-ARCH-095)
- **Class:** exact

```formal
statement := holds(diag.query_result(0) == Err("diag.invalid_limit") and diag.query_result(1025) == Err("diag.invalid_limit") and array.len(diag.returned_records(1)) =< 1 and array.len(diag.returned_records(1024)) =< 1024).
evidence := concrete.
```

## 4. Error codes

| Code | Condition | Details keys |
|---|---|---|
| `err:diag.invalid_record` | `source` or `message` out of range | `field`, `limit` |
| `err:diag.invalid_limit` | `limit` out of range | `limit`, `max` |

## 5. Invariants

### INV-ARCH-012 — Ring bound and sequence monotonicity
- **Statement:** `records.len() <= capacity` after every transition, and `seq` values in `records` are strictly increasing.
- **Verification:** property (TEST-ARCH-012)

```formal
statement := all(Q, diag_op_sequence,
        all(I, u64, holds(I =< array.len(Q))
            => holds(array.len(diag.records(diag.apply_prefix(diag_ring.initial, Q, I))) =< diag.capacity(diag.apply_prefix(diag_ring.initial, Q, I))
                     and array.strictly_increasing(diag.seqs(diag.apply_prefix(diag_ring.initial, Q, I)))))).
evidence := universal.
```

## 6. Platform, security, testing

- Platform: identical in all hosts.
- Security: diagnostic messages must not contain file system paths outside the project or secrets (commands.md E2). The MCP side returns records only to sessions holding the `diag.read` capability (SEC).
- Testing: TEST-ARCH-094 and TEST-ARCH-095 in [tests.md](tests.md).

## 7. Acceptance criteria

The acceptance criteria are those of REQ-ARCH-094 and REQ-ARCH-095 in §3.
