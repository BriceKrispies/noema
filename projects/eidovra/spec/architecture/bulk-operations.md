# Bulk operations: result references, expansion and planned transactions

Owner: ARCH. Subsystem index: [index.md](index.md). Binding background: [commands.md](commands.md) (`cmd:txn.apply`, the envelope), [transition.md](transition.md) §4 (transactions), [runtime.md](runtime.md) (one turn per input), `mcp/generic-tools.md` §2 (`txn_execute`). Decisions: ADR-1503. Requirements REQ-ARCH-220 to REQ-ARCH-222.

An agent or a script that builds a character, a rig or a scene issues hundreds of commands, and each later command names ids that an earlier one created. Without a reference form it must stop after every command, read the id back and send the next, which is neither atomic nor efficient. This file adds one pure planning query. It changes no command, no payload and no history format: the plan is a flat list of ordinary commands, and `cmd:txn.apply` applies it as before.

## 1. Types

### type:ResultRef

- **Owner:** ARCH

```rust
/// Placeholder that stands for a value of the `Result` of an earlier command of the same template.
pub struct ResultRef {
    pub step: u32,        // index in the planned (flat) list of an earlier command, strictly less than the index of the command that holds the reference
    pub path: Vec<PathSegment>, // path into that command's `Result` JSON (field names and array indices), at least one segment
}
```

In the JSON of a templated command a `ResultRef` is the object `{"$result": {"step": 3, "path": ["id"]}}` in place of any JSON value (a string, a number, an id in its text form). A reference that does not resolve to a value of the type the receiving field expects is `err:txn.bad_result_ref`.

### type:TxnTemplate

- **Owner:** ARCH

```rust
pub struct TxnTemplate {
    pub items: Vec<TemplateItem>,     // 0 to limit.arch_template_items_max items
}

pub enum TemplateItem {
    Command(CommandJson),             // one command; its JSON may contain ResultRef placeholders
    ForEach(ForEach),                 // expansion over the rows of a query result
}

pub struct ForEach {
    pub query: QueryRequest,          // read against the state the template is planned on, before the first item runs
    pub rows_path: Vec<PathSegment>,  // path to the array of rows inside the query result
    pub max_rows: u32,                // 1 to limit.arch_foreach_rows_max; more rows than this is an error, never a silent cut
    pub body: Vec<CommandJson>,       // commands emitted once per row, in row order; may contain RowRef and ResultRef
}
```

A `RowRef` is the object `{"$row": ["field", "sub"]}`: the value at that path of the current row. A `ResultRef` inside `body` addresses a step by its offset inside the row's own emitted commands, written `{"$result": {"step": {"row": 1}, "path": [...]}}`; the planner turns it into an absolute index. `ForEach` rows are those of the result as it is at the start of planning; the expansion does not see ids that earlier items create (a second pass over created items is a second `ForEach` in a later call).

### type:PlannedTransaction

- **Owner:** ARCH

```rust
pub struct PlannedTransaction {
    pub commands: Vec<CommandJson>,   // flat list for cmd:txn.apply, every placeholder resolved
    pub origins: Vec<PlanOrigin>,     // for each command, the template item (and row) that produced it
    pub impact: ImpactReport,         // derived-content.md section 8, for the whole list
    pub plan_hash: ContentHash,       // hash of `commands`; echoed by txn_execute as `expected_plan_hash`
}

pub struct PlanOrigin { pub item: u32, pub row: Option<u32> }
```

## 2. The planning query

### qry:txn.plan — Resolve a template into a flat transaction

- **Satisfies:** REQ-ARCH-220, REQ-ARCH-221
- **Gating:** REQ-ARCH-220, REQ-ARCH-221
- **Limits:** limit.arch_template_items_max, limit.arch_foreach_rows_max
- **Parameters:** `{ template: TxnTemplate }`.
- **Result:** `PlannedTransaction`.
- **Errors:** `err:txn.too_many_commands` (details: `limit`, `actual`), `err:txn.bad_result_ref` (details: `item`, `reason`), `err:txn.expansion_too_large` (details: `item`, `rows`, `max_rows`), `err:txn.plan_failed` (details: `index`, `error` is the refusal of the command at that index of the flat list).
- **Surfaces:** UI: none (the interface sends flat commands; a macro or a preset in the interface plans a template through the same query); MCP: `txn_plan`, and the same planning is run by `txn_execute` when its `commands` contain placeholders or `for_each` items; CLI: `eidovra batch --plan <file>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(txn.template_items(Template)) > limit.arch_template_items_max` | `err:txn.too_many_commands` | `AC-ARCH-220.2` |
| 2 | `txn.expansion_rows_exceed(State, Template, limit.arch_foreach_rows_max)` | `err:txn.expansion_too_large` | `AC-ARCH-220.2` |
| 3 | `txn.flat_exceeds_txn_limit(State, Template)` | `err:txn.too_many_commands` | `AC-ARCH-220.2` |
| 4 | `txn.has_bad_result_ref(State, Template)` | `err:txn.bad_result_ref` | `AC-ARCH-221.1` |
| 5 | `txn.plan_fails(State, Template)` | `err:txn.plan_failed` | `AC-ARCH-220.1` |
| 6 | `true` | `ok(txn.planned(State, Template))` | `AC-ARCH-220.1` |

`txn.planned` applies the flat list to a private copy of `State` one command at a time with `transition` in `Execute` mode, reads each command's `Result`, resolves the references that point at it, and returns the list and the `ImpactReport` of the whole list. The flat list is exactly what `cmd:txn.apply` receives; the applied transaction records the flat list, so history, replay, merge and undo are those of any transaction (`persistence/history-undo.md`) and do not depend on the template or the query it ran.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.arch_template_items_max` | `4096` | items | `REQ-ARCH-220` |
| `limit.arch_foreach_rows_max` | `4096` | rows | `REQ-ARCH-220` |

## 3. Composition by the host

`txn_execute` with placeholders runs in one runtime turn (`runtime.md` rule R1): the host reads the state, calls `qry:txn.plan`, builds one `cmd:txn.apply` from `commands` with the caller's `precondition`, and submits it. Because one turn holds no other input, the state the plan was made on is the state the transaction is applied to, so the plan cannot be stale. A caller that wants to look at the plan first calls `txn_plan`, then `txn_execute` with `expected_plan_hash`; if the state changed in between and the new plan has a different hash the host returns `err:txn.plan_changed` (details: `expected`, `actual`) and applies nothing.

A bulk operation that needs more than `limit.arch_txn_commands_max` commands is not made atomic by chunking. It is expressed as one command whose payload names a set (the batch forms of the owners, for example `cmd:override.layer_delete` over a layer, or an owner's `*.set_many` command), or as several transactions each a valid consistent step, run by the generic `batch` tool (`mcp/generic-tools.md` §3) with `stop_on_error`. Which of the two a workflow uses is stated by the workflow (SCN-07).

## 4. Errors

| Code | When | Details |
|---|---|---|
| `err:txn.bad_result_ref` | a placeholder points forward, to a missing path, to a value of the wrong type or to a command with no result | `item`, `reason` |
| `err:txn.expansion_too_large` | a `ForEach` query returned more rows than `max_rows` | `item`, `rows`, `max_rows` |
| `err:txn.plan_failed` | a command of the flat list is refused during planning | `index`, `error` |
| `err:txn.plan_changed` | `expected_plan_hash` differs from the hash of the plan made on the current state (host check of `txn_execute`) | `expected`, `actual` |

## 5. Requirements

### REQ-ARCH-220 — A template plans to a flat transaction of ordinary commands, within bounds
- **Statement:** `qry:txn.plan` returns the flat command list that results from resolving `ResultRef` and `ForEach` over a private sequential application, within the template, row and command limits, and never returns a partial plan.
- **Priority:** must

#### AC-ARCH-220.1 — Plan equals manual execution
- **Criterion:** For 500 generated templates of 2 to 200 commands that use `ResultRef` and `ForEach`, applying the planned `commands` with `cmd:txn.apply` yields a state byte-equal (by `ContentHash`) to issuing the same commands one by one with the ids read back by hand between commands.
- **Verification:** property (TEST-ARCH-220)
- **Class:** exact

```formal
statement := all(T, txn_template, holds(arch.state_hash_after_plan_apply(T) == arch.state_hash_after_manual_steps(T))).
evidence := sampled(gen.TxnTemplate(200), 500).
```

#### AC-ARCH-220.2 — Bounds
- **Criterion:** A template of 4097 items, a `ForEach` over a result with more rows than its `max_rows`, and a template that expands to 4097 commands are refused with `err:txn.too_many_commands`, `err:txn.expansion_too_large` and `err:txn.too_many_commands`; no command is applied.
- **Verification:** unit (TEST-ARCH-221)
- **Class:** exact

```formal
statement := holds(arch.plan_error(arch.template_of_items(4097)) == Err("txn.too_many_commands")) & holds(arch.plan_error(arch.foreach_over_rows(5, 4)) == Err("txn.expansion_too_large")) & holds(arch.plan_error(arch.template_expanding_to(4097)) == Err("txn.too_many_commands")).
evidence := [concrete, concrete, concrete].
```

### REQ-ARCH-221 — References are checked, ordered and typed
- **Statement:** A `ResultRef` points only at an earlier command of the plan and at a value of the type its field requires; any other reference is `err:txn.bad_result_ref`, and a refusal of any command of the plan is reported with its index and leaves the state unchanged.
- **Priority:** must

#### AC-ARCH-221.1 — Bad references
- **Criterion:** A forward reference, a reference to a missing path, a reference whose value has the wrong type, and a reference to a command that returned `()` are each refused with `err:txn.bad_result_ref` naming the item and the reason, and the state `ContentHash` is unchanged.
- **Verification:** unit (TEST-ARCH-222)
- **Class:** exact

```formal
statement := all(K, bad_reference_kind, holds(arch.plan_error(arch.template_with_bad_reference(K)) == Err("txn.bad_result_ref")) & holds(arch.state_unchanged_by_plan(K))).
evidence := exhaustive.
```

### REQ-ARCH-222 — Plans are applied only against the state they were made on
- **Statement:** `txn_execute` plans and applies in one runtime turn; `expected_plan_hash` of a previously made plan that no longer equals the new plan's `plan_hash` is `err:txn.plan_changed` and applies nothing.
- **Priority:** must

#### AC-ARCH-222.1 — Stale plan
- **Criterion:** A plan made, then a state change by another actor, then `txn_execute` with the old `expected_plan_hash` gives `err:txn.plan_changed` with both hashes; with the new hash it applies as one revision.
- **Verification:** mcp-contract (TEST-ARCH-223)
- **Class:** exact

```test
kind := mcp_contract.
given := [plan_made, other_actor_edit_between].
do := [txn_execute_old_hash, txn_execute_new_hash].
expect := [first_error == "txn.plan_changed", state_unchanged_after_first == true, second_revisions == 1].
```

## 6. Tests

### TEST-ARCH-220 — Plan equals manual execution
- **Verifies:** AC-ARCH-220.1
- **Method:** property

### TEST-ARCH-221 — Template bounds
- **Verifies:** AC-ARCH-220.2
- **Method:** unit

### TEST-ARCH-222 — Bad result references
- **Verifies:** AC-ARCH-221.1
- **Method:** unit

### TEST-ARCH-223 — Stale plan
- **Verifies:** AC-ARCH-222.1
- **Method:** mcp-contract
