# 17 — Verification of convergence round 3

Owner: GRM. Each test below verifies the criteria of `16-requirements-r3.md`. Every criterion of that file appears in exactly
one `Verifies` line. The common rules of `13-verification.md` apply. Tests are numbered from `TEST-GRM-595`, after the last
identifier of `15-verification-review-r1.md`.

### TEST-GRM-595 — Bush edge cases

- **Verifies:** AC-GRM-565.1, AC-GRM-565.2, AC-GRM-565.3
- **Method:** unit

Calls the stem-root placement of 03 §1.3 with a draw source that rejects every draw, and checks that no skeleton is returned. Runs a
bush plan whose every stem reaches the node cap and checks the termination of each stem. Runs a bush plan with `leaf_density = 0`
and checks that it has no `leaf.cluster` part and one trigger ellipsoid collider.

### TEST-GRM-596 — Grass edge cases

- **Verifies:** AC-GRM-566.1, AC-GRM-566.2, AC-GRM-566.3
- **Method:** unit, property

Runs a grass plan with one blade and checks the part count and point count. Runs a plan with zero height variance and compares
every blade height with `blade_height_m` bit for bit. Over 1000 random draws with `blade_height_variance = 0.9` and `segments = 2`,
checks that every blade height is at least `0.005 m` and every blade radius is positive.

### TEST-GRM-597 — Flower edge cases

- **Verifies:** AC-GRM-567.1, AC-GRM-567.2, AC-GRM-567.3
- **Method:** numerical

Compares the head basis and the petal points of the horizontal head with the formulas of 03 §3.2 within `1e-9 m`. Compares the tips of
a full-cup flower with `head_radius_m` above the head plane within `1e-9 m`. Runs a four-petal flower at `head_tilt_rad = 1.2` and
checks the petal count and that readability removes no petal.

### TEST-GRM-598 — Physics export status

- **Verifies:** AC-GRM-568.1, AC-GRM-568.2, AC-GRM-568.3, AC-GRM-568.4, AC-GRM-568.5, AC-GRM-568.6, AC-GRM-568.7
- **Method:** integration

Exports one output per row of the status table of 08 §9a and checks each outcome: the terrain heightfield, rock and barrel hulls,
rigid colliders and static box are written in `colliders` with the stated fields bit for bit; the bush ellipsoid fixture is written in
`triggers` and not in `colliders`; a chain output fails with `err:export.constraint_unsupported` kind `particle_endpoint`, and a water
output with `physics_enabled = true` fails with `err:export.collider_unsupported` kind `fluid_region`. Each refused output writes no
package. The same water plan with `physics_enabled = false` exports with an empty physics description.

### TEST-GRM-599 — Reference oak budget, radii and golden record

- **Verifies:** AC-GRM-569.1, AC-GRM-569.2, AC-GRM-569.3
- **Method:** property, numerical, snapshot

Recomputes the work bound of 02 §3.6 for the oak and the 1000 random plans and checks the run's `work_units` against it. Checks the
root radius, the leaf radii and the rescale formula on the oak output, and the pruning boundary `0.015625`. Compares the oak run with the
stored fixture: counts, `r_u0`, first-mode frequency bits and digest.
