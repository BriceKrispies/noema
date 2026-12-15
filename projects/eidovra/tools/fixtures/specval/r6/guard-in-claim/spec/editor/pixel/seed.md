# Seeded fixture

### cmd:layer.nest — Nest a layer

- **Satisfies:** REQ-PXL-001
- **Gating:** REQ-PXL-001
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
| 1 | `layer.too_deep(State)` | `err:layer.not_found` | REQ-PXL-001 |
| 2 | `true` | `ok(State, 0, [])` | REQ-PXL-001 |

### REQ-PXL-002 — Seeded requirement

- **Statement:** The seeded requirement holds.
- **Priority:** must

#### AC-PXL-002.1 — Criterion 1

- **Criterion:** The fixture criterion holds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, range(int, 0, 3), holds(layer.too_deep(N)) => holds(cmd:layer.nest(N) == Err("layer.not_found"))).
evidence := exhaustive.
```

### TEST-PXL-002 — Test 2

- **Verifies:** AC-PXL-002.1
- **Method:** unit

