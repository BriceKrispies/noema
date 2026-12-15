# Base definitions

### REQ-ASE-001 — Requirement 1

- **Statement:** The fixture requirement 1 holds.
- **Priority:** must

#### AC-ASE-001.1 — Criterion 1

- **Criterion:** The fixture criterion holds.
- **Verification:** unit
- **Class:** exact

### INV-ASE-001 — Invariant 1

- **Statement:** The fixture invariant holds.
- **Verification:** unit

### cmd:layer.create — Command

- **Satisfies:** REQ-ASE-001
- **Payload:** none
- **Result:** type:LayerId
- **Errors:** err:layer.not_found
- **Undo:** inverse
- **Surfaces:** UI: none

### qry:layer.list — Query

- **Satisfies:** REQ-ASE-001
- **Parameters:** none
- **Result:** type:LayerId
- **Errors:** err:layer.not_found

### type:LayerId — Layer id

- **Owner:** ASE

```rust
pub struct LayerId(u32);
```

### eff:WriteBlob — Write a blob

The effect writes one blob.

### ui:panel.layers — Layers panel

The panel lists the layers.

### term:layer-stack — Layer stack

The ordered layers of a sprite.

### evt:layer.created — Layer created

Emitted when a layer is created.

