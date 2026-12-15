# Seeded fixture

### REQ-ASE-002 — Seeded requirement

- **Statement:** The seeded requirement holds.
- **Priority:** must

#### AC-ASE-002.1 — Criterion 1

- **Criterion:** The fixture criterion holds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, stroke_case, holds(obs.count(C) == 1)).
evidence := sampled(gen.StrokeCase, 10).
```

### TEST-ASE-002 — Test 2

- **Verifies:** AC-ASE-002.1
- **Method:** unit

