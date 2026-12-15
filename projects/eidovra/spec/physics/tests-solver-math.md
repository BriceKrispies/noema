# Tests for the formulas written out for the step (ADR-1167)

Owner: PHY. Catalogue continues `tests-r11.md`; identifiers are unique across the area.

### TEST-PHY-162 — Gust interpolation worked examples

- **Verifies:** AC-PHY-071.1
- **Method:** unit: the two worked examples of the criterion, compared bit for bit.

### TEST-PHY-163 — Gust interpolation at the corners

- **Verifies:** AC-PHY-071.2
- **Method:** property test over 10,000 random corner arrays and the sixteen corner choices, with the stated tolerance.

### TEST-PHY-164 — Gust interpolation is linear along each axis

- **Verifies:** AC-PHY-071.3
- **Method:** property test over 10,000 random corner arrays and random `u`, on each of the four axes.

### TEST-PHY-165 — Contact bodies of a fixed collider

- **Verifies:** AC-PHY-077.1
- **Method:** integration: 100 random scenes of a dynamic body on a `Fixed` plane and of two dynamic bodies; compare the manifold, the `Contact` event and the `ContactView`.

### TEST-PHY-166 — Damping of a distance constraint

- **Verifies:** AC-PHY-078.1
- **Method:** unit: the worked example, and `damping = 0` compared bit for bit.

### TEST-PHY-167 — Kinds without damping

- **Verifies:** AC-PHY-078.2
- **Method:** property test: 1000 random states for each of the seven kinds, the damping stage compared bit for bit with the input.

### TEST-PHY-168 — Friction displacement sharing

- **Verifies:** AC-PHY-079.1, AC-PHY-079.2, AC-PHY-079.3
- **Method:** unit for the worked examples and a property test over 10,000 random weights and displacements for the relative linear correction.

### TEST-PHY-169 — Tunnel thickness and count

- **Verifies:** AC-PHY-080.1, AC-PHY-080.2
- **Method:** unit: the thickness of each shape of the criterion and the counts of the worked substep.

### TEST-PHY-170 — Constraint order from the key table

- **Verifies:** AC-PHY-081.1, AC-PHY-081.2
- **Method:** unit for the worked order, a property test over 1000 shuffled constraint sets, and a hash comparison of a session with the table present against one rebuilt from the build input.

### TEST-PHY-171 — Particle formulas in `inv_mass`

- **Verifies:** AC-PHY-082.1, AC-PHY-082.2
- **Method:** unit for the worked examples and a property test over 10,000 random parameters for the drag divisor and the pinned particle.

### TEST-PHY-172 — Rotational gradients against finite differences

- **Verifies:** AC-PHY-072.1
- **Method:** property test over 10,000 random states: each gradient of `constraints.md` section 9 against the central difference of `C`, step `1e-6`, tolerance `1e-8`.

### TEST-PHY-173 — Angular limit worked example, satisfied limits, hinge alignment

- **Verifies:** AC-PHY-072.2, AC-PHY-072.3, AC-PHY-072.4
- **Method:** unit for the worked example (one and two projections), property test over 1000 random states for the satisfied limits, and a numerical run of 1000 random hinges with 8 iterations.

### TEST-PHY-174 — Segment closest points

- **Verifies:** AC-PHY-073.1, AC-PHY-073.2
- **Method:** unit for the four worked examples, and a property test over 10,000 random segment pairs for the optimality conditions and the comparison with 100 random parameter pairs.

### TEST-PHY-175 — GJK verdict and distance

- **Verifies:** AC-PHY-074.1, AC-PHY-074.2
- **Method:** unit for the worked examples, and a property test over 10,000 random convex pairs for the sign of the separation against a separating-direction search and a dense interior sample, and the sphere–sphere subset.

### TEST-PHY-176 — EPA termination and depth

- **Verifies:** AC-PHY-075.1
- **Method:** property test over 10,000 random overlapping pairs: iteration count, translation by the depth, comparison with the depths along 100 random directions.

### TEST-PHY-177 — Heightfield candidates in the heightfield frame

- **Verifies:** AC-PHY-076.1, AC-PHY-076.2
- **Method:** unit for the rotated-frame worked example and a property test over 1000 random scenes for the order and the candidate limit.

### TEST-PHY-178 — Build rotation of a hinge or cone-twist

- **Verifies:** AC-PHY-083.1, AC-PHY-083.2
- **Method:** unit for the identity and the 0.6 rad build, the zero value at build for a hinge and a cone-twist, and the hash and 100-step checks.

### TEST-PHY-179 — Convex hull thickness

- **Verifies:** AC-PHY-084.1, AC-PHY-084.2
- **Method:** unit for the cube, the tetrahedron and the wedge, and a property test over 1000 random hulls for rigid invariance and optimality.

### TEST-PHY-180 — Encoder worked examples and canonical order

- **Verifies:** AC-PHY-085.1, AC-PHY-085.2, AC-PHY-085.3
- **Method:** unit for the table of `encoding.md` section 6.1 and the 237-byte empty state, and a property test over 1000 random states for map order, field sensitivity and the length field.

### TEST-PHY-181 — Rows match the declarations

- **Verifies:** AC-PHY-086.1
- **Method:** unit for the hinge and cone-twist bytes and the hash difference; the field lists of the rows `0x01`, `0x08` and `0x0D` are compared with the declarations (AC-PHY-058.2).

### TEST-PHY-182 — Sphere centred in a box

- **Verifies:** AC-PHY-087.1
- **Method:** unit for the four worked examples, the tie and the tall narrow box, and the degenerate count.

### TEST-PHY-183 — Tuple, fixed array and wide integer bytes

- **Verifies:** AC-PHY-085.4
- **Method:** unit for the byte strings of the hinge limit, the `Dihedral` array, the `ContentHash` length and the two `tick_accounted` values.

### TEST-PHY-184 — The step job input, key, id and recording append

- **Verifies:** AC-PHY-088.1, AC-PHY-088.2, AC-PHY-088.3, AC-PHY-088.4, AC-PHY-088.5, AC-PHY-088.6
- **Method:** unit for the worked tables (the encoder blocks against the hexadecimal strings), the 64 MiB boundary of the input rule, the 250-step recording append, the checkpoint of `sim.record_start` at step 240 and 241, the size case at 536870912 and 536870913 bytes, and `sim.step` alone against `sim.step` in a transaction; the hexadecimal strings are also checked by `translate.py selftest`.

