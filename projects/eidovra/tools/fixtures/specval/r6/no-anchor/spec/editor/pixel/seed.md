# Seeded fixture

### REQ-PXL-002 — Seeded requirement

- **Statement:** The seeded requirement holds.
- **Priority:** must

#### AC-PXL-002.1 — Criterion 1

- **Criterion:** The fixture criterion holds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(X, range(int, 0, 9), holds(obs.count(fx.blank(X)) == obs.count(fx.blank(X + 1)))).
evidence := exhaustive.
```

### TEST-PXL-002 — Test 2

- **Verifies:** AC-PXL-002.1
- **Method:** unit

