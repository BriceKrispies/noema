# References

Owner: PHY. External facts the area relies on. Each entry names the source, the part of this specification that uses it, and the
URL checked when the specification was written (2026-12-07). Bibliographic details are from the publisher or author listing.

## Solver and bodies

- **[MAC2016]** Miles Macklin, Matthias Müller, Nuttapong Chentanez. "XPBD: Position-Based Simulation of Compliant Constrained
  Dynamics." Proceedings of the 9th International Conference on Motion in Games (MIG '16), ACM, pp. 49–54, 2016. DOI
  10.1145/2994258.2994272. Author copy: https://matthias-research.github.io/pages/publications/XPBD.pdf
  Used by: `constraints.md` §2 (the compliance-scaled multiplier update and `alpha / h²`), `solver.md` §2, ADR-0601.

- **[MUL2020]** Matthias Müller, Miles Macklin, Nuttapong Chentanez, Stefan Jeschke, Tae-Yong Kim. "Detailed Rigid Body Simulation with
  Extended Position Based Dynamics." Computer Graphics Forum 39(8), SCA 2020, pp. 101–112. DOI 10.1111/cgf.14105.
  https://onlinelibrary.wiley.com/doi/abs/10.1111/cgf.14105
  Used by: `bodies.md` §3.2 and `constraints.md` §2 (rigid-body generalised inverse masses and the orientation update of `solver.md` §2
  step 4).

- **[MUL2007]** Matthias Müller, Bruno Heidelberger, Marcus Hennix, John Ratcliff. "Position Based Dynamics." Journal of Visual
  Communication and Image Representation 18(2), pp. 109–118, April 2007. DOI 10.1016/j.jvcir.2007.01.005.
  https://dl.acm.org/doi/10.1016/j.jvcir.2007.01.005
  Used by: the dihedral (isometric bending) constraint of `constraints.md` §3.7, whose gradients are verified by TEST-PHY-027 against
  finite differences rather than trusted from the reference text.

## Collision detection

- **[GJK1988]** E. G. Gilbert, D. W. Johnson, S. S. Keerthi. "A Fast Procedure for Computing the Distance Between Complex Objects in
  Three-Dimensional Space." IEEE Journal of Robotics and Automation 4(2), pp. 193–203, 1988. DOI 10.1109/56.2083.
  https://graphics.stanford.edu/courses/cs164-09-spring/Handouts/paper_GJKoriginal.pdf
  Used by: `colliders.md` §4.2 (GJK distance and overlap test).

- **[VDB1999]** Gino van den Bergen. "Proximity Queries and Penetration Depth Computation on 3D Game Objects" (the expanding polytope
  algorithm, EPA) and "A Fast and Robust GJK Implementation for Collision Detection of Convex Objects", Journal of Graphics Tools 4(2),
  1999. https://graphics.stanford.edu/courses/cs468-01-fall/Papers/van-den-bergen.pdf
  Used by: `colliders.md` §4.2 (EPA penetration depth and normal; `EPA_MAX_ITER`). The expanding-polytope rule is taken from the paper.

- **[ERI2005]** Christer Ericson. *Real-Time Collision Detection*. Morgan Kaufmann, 2005, §5.1.9 "Closest Points of Two Line Segments".
  https://www.routledge.com/Real-Time-Collision-Detection/Ericson/p/book/9781558607323
  Used by: `colliders.md` §4.1 (segment–segment closest points; the parallel-segment rule is this specification's).

- **[SAT]** The separating axis theorem for convex polyhedra. Reference implementation in the test suite only (TEST-PHY-015); not used by the
  step. Source: standard result, see [ERI2005] §5.2.

## Mass properties

- **[EBE]** David Eberly. "Polyhedral Mass Properties (Revisited)." Geometric Tools. https://www.geometrictools.com/Documentation/PolyhedralMassProperties.pdf
  Used by: `bodies.md` §4.2 rule 4 (prism inertia by polyhedral mass properties of the extruded polygon).

- **[JAC]** Jacobi eigenvalue method for symmetric 3×3 matrices, fixed sweep count. Reference: Gene H. Golub, Charles F. Van Loan,
  *Matrix Computations*, 4th edition, §8.5 (book reference, no URL). Used by: `bodies.md` §4.2 rule 3.

## Numerics, noise and hashing

- **[PERL2002]** Ken Perlin. "Improving Noise." ACM Transactions on Graphics 21(3), pp. 681–682, 2002. DOI 10.1145/566654.566636.
  https://history.siggraph.org/learning/improving-noise/
  Used by: the quintic fade `u(f) = f³ (f (6f − 15) + 10)` of `forces-fields.md` §3.2 (the quintic is the form this specification fixes;
  the originating paper's exact text was not reproduced here and the form is checked by the tests of `forces-fields.md` §3).

- **[LIBM]** The `libm` crate, a pure Rust port of musl's libm, MIT license, used through the `eidovra-math` wrapper (contracts §10.3).
  https://docs.rs/crate/libm/0.2.1
  Used by: `determinism.md` §2 (the `atan2` and `acos` calls of `constraints.md` §3.3, §3.5, §3.7).

- **[BLAKE3]** BLAKE3 hash function, with its derive-key mode, as used for seeds and content hashes (contracts §6.1, §12; ADR-0103).
  https://github.com/BLAKE3-team/BLAKE3
  Used by: `determinism.md` §4 (state hash), `recording-modes.md` §2.

- **[IEEE754]** IEEE Std 754 floating-point arithmetic: correctly rounded `+ − × ÷ sqrt`, roundToIntegral for `floor`. Used by:
  `determinism.md` §2 (the arithmetic whitelist).

## Engine interoperability context

- **[MCP]** No protocol fact is relied on in this area. Tool naming and generation follow ADR-0010 (`decisions/ADR-0010.md`), used by
  `commands.md` §4.
