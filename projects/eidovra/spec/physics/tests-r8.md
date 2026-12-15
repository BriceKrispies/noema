# Round-8 convergence tests

Owner: PHY. Catalogue continues `tests-r7.md`; identifiers are unique across the area.

### TEST-PHY-147 — Per-element chain value validation

- **Verifies:** AC-PHY-069.1
- **Method:** property test over 1000 random chains: valid lengths (`n`, `n - 1`, `n - 2`) are accepted; wrong lengths, non-finite entries, out-of-range radius, negative stretch and non-positive bending entries are refused with the code and `path` of the criterion.

### TEST-PHY-148 — Per-element chain values reach the entities

- **Verifies:** AC-PHY-069.2
- **Method:** property test over 1000 accepted chains with `PerElement` values: compare the `alpha` of each built `Distance` and `Bending` constraint and the proxy radius of each particle with the entry, with bit equality.

### TEST-PHY-149 — Rest-zero junction

- **Verifies:** AC-PHY-069.3
- **Method:** integration: two chains whose branch particle coincides with a parent particle, joined by `Distance { rest: 0, alpha: 0 }`; 600 steps under wind and gravity; the maximum separation and `degenerate_projections` are checked, and a negative and a NaN `rest` are refused.

### TEST-PHY-150 — Trigger entries carry the owner object

- **Verifies:** AC-PHY-070.1
- **Method:** integration: 100 random scenes of 3 instances with trigger colliders, a body crossing all of them, one scene collider and one asset-scope build; compare `triggers` with the expected list, for an inline run and a job run.

### TEST-PHY-151 — Material set undo

- **Verifies:** AC-PHY-050.1
- **Method:** unit: apply `cmd:physics.material_set` with 100 random valid materials, undo each, and compare `PhysicsDefaults::material` with the previous value bit for bit.

### TEST-PHY-152 — Force default refusal

- **Verifies:** AC-PHY-050.2
- **Method:** unit: `cmd:physics.force_default_set` with gust amplitudes -0.001, 100.001 and NaN gives `err:physics.invalid_parameter` and an unchanged `PhysicsDefaults`; amplitudes 0 and 100 are accepted.

### TEST-PHY-153 — Unknown anchor and stale input step

- **Verifies:** AC-PHY-052.2, AC-PHY-056.1
- **Method:** unit: `sim.drag_attachment` with an `AnchorRef` not in `anchor_ids` gives `err:sim.anchor_not_found`, and `sim.apply_force` with `at_step` one below the next step gives `err:sim.input_out_of_range`; both leave the session unchanged (state hash and pending queue compared).

### TEST-PHY-154 — Description edit while running

- **Verifies:** AC-PHY-057.1
- **Method:** integration: with a session in `Running`, `cmd:physics.material_set` gives `err:sim.running` and `PhysicsDefaults` is unchanged.

### TEST-PHY-155 — Spring damping is not doubled

- **Verifies:** AC-PHY-059.1
- **Method:** unit: the `Spring` form has no `damping` field (a static check of the type); the velocity damping rate equals `damping_force · (w_a + w_b)` and no second term appears, over 1000 random inputs.

### TEST-PHY-156 — Coincident centres and plane manifolds

- **Verifies:** AC-PHY-060.1, AC-PHY-060.2
- **Method:** unit and property: 200 random radii for the coincident sphere and box (separation, the nearest-face direction, the tie to the lower axis, `degenerate_projections`, no NaN), and 500 random poses of a capsule, a cylinder, an ellipsoid and a 16-vertex hull against a `Static` plane (manifold size 1 to 4, first point deepest, order of `colliders.md` §5.1 step 5).
