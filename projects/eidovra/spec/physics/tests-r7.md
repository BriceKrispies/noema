# Round-7 convergence tests

Owner: PHY. Catalogue continues `tests.md`; identifiers are unique across the area.

### TEST-PHY-140 — Encoding rows match declarations

- **Verifies:** AC-PHY-058.2
- **Method:** round-trip: a test reads the field list of each struct and enum named in `encoding.md` §2 and compares it with the row, in name, order and type, excluding `hash` fields; it also round-trips each `SimRun` input and output row (`0x08` to `0x0D`).

### TEST-PHY-141 — Worked two-box contact manifold

- **Verifies:** AC-PHY-010.5
- **Method:** numerical: one step of the pair of `colliders.md` §5.1 (two boxes, half extents 0.5, overlap 0.05 m); compare the manifold with the three points of AC-PHY-010.5, exactly.

### TEST-PHY-142 — Pinned particle on a Static plane

- **Verifies:** AC-PHY-007.4
- **Method:** integration: a chain with a pinned particle on a `Static` plane for 300 steps; check that no candidate pair is built, the particle position is bit-equal to its build position, every state field is finite and `degenerate_projections` is 0.

### TEST-PHY-143 — Tick anchor at play and rebuild

- **Verifies:** AC-PHY-055.3
- **Method:** unit: `sim.play` with `SimPlayArgs { now: 4 × 10^9 }` ms (`now_us = 4 × 10^12`) and `step_rate = 120`; the tick at the same `now` runs 0 steps; the tick at `now + 1000` ms runs 120 steps; a `sim.set_config` rebuild at step 0 in between keeps `tick_accounted`.

### TEST-PHY-144 — Collider placement scale

- **Verifies:** AC-PHY-006.3
- **Method:** property test over 10,000 random placements with scale components from `{0.5, 1.0, 2.0, −1.0}`: a build is accepted exactly when every scale component is `1.0`, and a refusal carries `err:physics.collider_invalid_shape` with `path` `local`.

### TEST-PHY-145 — Anchor identity of every target

- **Verifies:** AC-PHY-052.3
- **Method:** property test over 1000 random scenes with Pinned chain roots, authored `Anchor` constraints and anchored bodies: lengths of `anchor_ids` and `anchor_targets` are equal, each entry resolves to its target, and `qry:sim.body` lists a `RootPinned` for each Pinned chain root.

### TEST-PHY-146 — Polyline chain bake

- **Verifies:** AC-PHY-039.4
- **Method:** unit: bake a recording with a `ChainSource::Polyline` chain; check one `Translation` channel with target `BakeTarget::Node(owner)`, `N + 1` keys, key values equal to the left-to-right `f64` mean of the particle positions mapped by `W_p⁻¹` (the identity for an asset-root owner), and no `Rotation` channel or `Bone` target.

