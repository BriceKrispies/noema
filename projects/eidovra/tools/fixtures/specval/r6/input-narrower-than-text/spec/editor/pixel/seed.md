# Seeded fixture

### REQ-ASE-002 — Seeded requirement

- **Statement:** The seeded requirement holds.
- **Priority:** must

#### AC-ASE-002.1 — Criterion 1

- **Criterion:** A stroke with any pen pressure draws the same cells.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(X, range(int, 0, 9), holds((F is fixture.sprite(SpriteSize(X, X)), fx.stroke_input(F, X) == 2))).
evidence := exhaustive.
```

### TEST-ASE-002 — Test 2

- **Verifies:** AC-ASE-002.1
- **Method:** unit

