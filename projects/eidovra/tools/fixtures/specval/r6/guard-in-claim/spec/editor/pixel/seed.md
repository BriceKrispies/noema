# Seeded fixture

### cmd:layer.nest — Nest a layer

- **Satisfies:** REQ-ASE-001
- **Gating:** REQ-ASE-001
- **Effects:** none
- **Limits:** none
- **Payload:** none
- **Result:** type:LayerId
- **Errors:** err:layer.not_found
- **Undo:** inverse
- **Surfaces:** UI: none

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `layer.too_deep(State)` | `err:layer.not_found` | REQ-ASE-001 |
| 2 | `true` | `ok(State, 0, [])` | REQ-ASE-001 |

### REQ-ASE-002 — Seeded requirement

- **Statement:** The seeded requirement holds.
- **Priority:** must

#### AC-ASE-002.1 — Criterion 1

- **Criterion:** The fixture criterion holds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, range(int, 0, 3), holds(layer.too_deep(N)) => holds(cmd:layer.nest(N) == Err("layer.not_found"))).
evidence := exhaustive.
```

### TEST-ASE-002 — Test 2

- **Verifies:** AC-ASE-002.1
- **Method:** unit

