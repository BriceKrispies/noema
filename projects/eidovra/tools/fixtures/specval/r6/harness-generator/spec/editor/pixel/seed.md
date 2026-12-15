# Seeded fixture

### REQ-PXL-002 — Seeded requirement

- **Statement:** The seeded requirement holds.
- **Priority:** must

#### AC-PXL-002.1 — Criterion 1

- **Criterion:** The fixture criterion holds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, stroke_case, holds(obs.count(C) == 1)).
evidence := sampled(gen.StrokeCase, 10).
```

### TEST-PXL-002 — Test 2

- **Verifies:** AC-PXL-002.1
- **Method:** unit

