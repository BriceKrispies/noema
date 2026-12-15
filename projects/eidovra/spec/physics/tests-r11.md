# Round-11 convergence tests

Owner: PHY. Catalogue continues `tests-r8.md`; identifiers are unique across the area. Stacked-change rules apply (`tests.md`).

### TEST-PHY-157 — Pinned deformable vertices hold their build position

- **Verifies:** AC-PHY-029.3
- **Method:** unit: a cloth pinned along its top row, 2000 steps with contact; compare each pinned position with its build position bit for bit; `qry:sim.body` on the cloth body lists one `AnchorRef::DeformablePin` per pin in `pins` order; a cloth with a `PinSpec::Point` and a cloth with two pins on one vertex are each refused with `err:physics.invalid_parameter` and `path` `pins[k]`.

### TEST-PHY-158 — Two-collider kinematic body

- **Verifies:** AC-PHY-028.3
- **Method:** unit: a `Kinematic` body with two capsules, moved 600 steps by `sim.move_collider` on the first collider; per step compare the body pose with `transform ∘ local⁻¹`, the second collider's world transform with body `∘ local`, and the velocity with the pose difference over `step_time`, all bit for bit; a second `SetColliderTarget` for the same body in one step gives `err:sim.input_invalid`.

### TEST-PHY-159 — Rigid collider placement at build

- **Verifies:** AC-PHY-004.3
- **Method:** unit: a rigid node with a unit-scale world transform and one box whose `local.translation` is its centre; compare the placed centre with `W` applied to `local.translation`, bit for bit; a node with world scale 2 is refused with `err:physics.invalid_parameter` and `path` `world`.

### TEST-PHY-160 — Trigger entry at the boundary of first overlap

- **Verifies:** AC-PHY-007.5
- **Method:** property test over 1000 random crossings of a dynamic sphere through a trigger box: recompute the separation on the end-of-step poses from the recorded states, derive the expected `TriggerEntered` and `TriggerLeft` steps, and compare them with the events of `sim_step`, for inline and job runs.

### TEST-PHY-161 — Baked node values replay to the centre of mass

- **Verifies:** AC-PHY-039.5
- **Method:** numerical: a rigid node under a rest parent simulated for 600 steps and baked with `BakeTarget::Node`; replay each key as `W_p ∘ L` and compare the image of the node-space centre of mass with the simulated centre of mass at every key (tolerance `1e-9` m).
