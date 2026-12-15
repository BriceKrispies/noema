# 02a — Space colonization kernel (section 3 of the tree grammar)

Owner: GRM. This file holds section 3 of `02-trees.md` unchanged in numbering: its headings keep the numbers 3 to 3.6, and every
reference of the form "02 §3.x" in this directory means the section of this file. Types used here (`Attractor`, `GrowthNode`,
`TreeSkeleton`, `ColonizationEnd`) are defined in `02-trees.md` §2.3, and the plan fields in §1.

## 3. Space colonization kernel

This kernel is shared: it takes a `ColonizationParams` (§3.1), a root set and an attractor set, and
returns a `TreeSkeleton`. Bushes (03) call it with several root nodes; root systems (04) call it with
a downward gravitropism and a below-ground attractor set.

### 3.1 Parameters

```rust
pub struct ColonizationParams {
    pub segment_length: f64,       // D > 0
    pub influence_distance: f64,   // d_i > d_k
    pub kill_distance: f64,        // d_k > 0, >= D
    pub max_iterations: u32,       // <= MAX_ITERATIONS
    pub max_nodes: u32,            // always KERNEL_NODE_CEILING = 20 000 for every kind in this document (§3.6)
    pub gravitropism: f64,         // g >= 0; strength of the pull toward gravity_direction
    pub gravity_direction: Vec3,   // unit vector; always (0, -1, 0) in object space for every kind
    pub ceiling_y: Option<f64>,    // None for trees and bushes; Some(0.0) for root systems (04 §1.1)
}
```

`ceiling_y` is applied in growth step 2c: when it is `Some(c)`, the new node's `y` is replaced by
`min(y, c)`; the direction `w` is not changed.

`gravity_direction` is the direction of the pull. It is fixed to `(0, -1, 0)` (down, toward the
ground plane `y = 0`) for every kind that uses the kernel. The bias added in growth step 2b is
`bias = gravity_direction * g`. Trees use a small `g` (default 0.08), which makes branches droop
slightly; root systems use a large `g` (04 gives its own value), which makes roots descend. The
growth direction is then normalized after the bias is added (§3.4 step 2b).

### 3.2 Spatial hash and registration

Cell size `s = d_i`. Cell key `(floor(x / s), floor(y / s), floor(z / s))` as `(i32, i32, i32)`.
The hash stores the **alive attractors**: `BTreeMap<(i32, i32, i32), Vec<u32>>` mapping each cell to attractor indices in ascending order
(ordered map for determinism, contracts §2 rule 7). It is built once, after attractor sampling, and an attractor is removed from
it when it is killed (§3.4 step 3); it is never rebuilt from scratch within one run.

Distances are compared as squared distances: `d2(a, n) = dx*dx + dy*dy + dz*dz` with each operation correctly rounded (contracts
§10.2), compared with `d_i * d_i` and `d_k * d_k` computed once. `dist(a, n) <= d_i` means `d2 <= d_i * d_i`, and
`dist(a, n) < d_k` means `d2 < d_k * d_k`.

**Registration of a node `n`.** The kernel registers every node exactly once, when the node is created, in ascending node index. To
register `n` it visits the 27 cells around the cell of `n.position` in lexicographic key order and, in each cell, the attractors in
ascending index. Because the cell size is `d_i >= d_k`, every attractor within `d_i` of `n` lies in those 27 cells, so none is
missed. For each alive attractor `a` visited, it evaluates `d2 = d2(a, n)` (one work unit) and then:

- if `d2 < d_k * d_k`, `a` is appended to the pending kill list of the iteration (applied by step 3);
- if `d2 <= d_i * d_i` and (`a.nearest` is `None` or `d2 < a.nearest_d2`), it sets `a.nearest = Some(n)` and `a.nearest_d2 = d2`.

Nodes are registered in ascending index, and the update uses a strict `<`, so on a tie the lower node index stays the nearest.
`a.nearest` after the registration of nodes `0 ..= m` is therefore the node of lowest index that minimises `dist(a, n)` among the nodes
`0 ..= m` with `dist(a, n) <= d_i`, which is exactly what the association rule of §3.4 step 1 needs. An attractor in a pending kill
list is still alive until step 3.

Coordinates: the cell index is `floor` of the correctly rounded quotient `x / s` (contracts §10.2; `floor` itself is exact). For
every kind in this document `s >= 0.05 m` (the table minimum of `kill_distance_m` bounds `d_i` from below) and every position has
`|x| <= 2 000 m` (an attractor lies in the crown, and a node is at most `max_iterations * D <= 2 000 * 0.6` m from its root), so every
cell index has magnitude at most `40 000` and lies within `i32`. If an index outside `i32` occurs, the kernel returns
`err:grm.budget_exceeded` with `budget = "cell_index"` as a defect guard.

### 3.3 Step 0 — trunk pre-growth

Trunk nodes are created first, without attractors, from the root upward along `+Y` at spacing
`D`. The count is `k = ceil(c / D)` nodes after the root, so the top trunk node sits at height
`k * D >= c`. Each trunk node has `fixed = true` and the previous node as parent. The top trunk node
is the initial tip of the crown. The root and the trunk nodes are then registered in ascending index (§3.2; a kernel with several root nodes, as in 03 and 04, registers
every root node and every pre-grown node in ascending index), which fills the
`nearest` cache of every attractor within `d_i` of the trunk and the pending kill list of the first iteration.

`fixed` marks only pre-growth nodes. It has no effect on growth: every node, fixed or not, is an
influence target under §3.4. It identifies the trunk chain for §5 and §4.

### 3.4 Iteration

Iterations run `i = 0, 1, ...` until a termination rule of §3.5 holds.

**Step 1 (association).** For every alive attractor `a`, in attractor order, read `a.nearest` (one work unit per alive attractor). If
it is `None`, no node lies within `d_i` and `a` has no influence this iteration. Otherwise record `a` in `influenced[a.nearest]`. Each
node accumulates the list of attractors that chose it. The cache holds the node that minimises `dist(a, n)` among the nodes with
`dist(a, n) <= d_i`, ties broken by lower node index (§3.2), so this is the association of Runions et al.

**Step 2 (growth).** For every node `n` with non-empty `influenced[n]`, in ascending node index:

- 2a. Sum the unit vectors: `s = sum over a in influenced[n] of normalize(a - n)`.
  If `|s| < 1e-12`, let `v = normalize(first unit vector)`; otherwise `v = normalize(s)`.
- 2b. Add gravitropism: `w = normalize(v + bias)` with `bias = gravity_direction * g`.
  If `|v + bias| < 1e-12`, `w = v`. With `g = 0` the bias is the zero vector and `w = normalize(v) = v`
  because `v` is already unit length.
- 2c. Create a child: position `p = n.position + D * w`, parent `n`, depth `n.depth + 1`,
  `fixed = false`. Increment `n.children`. Append the child to the node list. One work unit per child.

Each node grows at most one child per iteration. The growth is therefore a breadth-limited
expansion whose rate is `D` per iteration along each active node.

Node cap. Children are created in ascending node index. Before a child is appended, if the node
list already holds `max_nodes` nodes, no further child is created in this iteration, and the run
ends with `NodeCap` (§3.5 step 3). The node count therefore never exceeds `max_nodes`
(INV-GRM-511). A child of a node visited later in the iteration is never created after the cap is
reached.

Zero-length step (root systems only). A child whose position after the ceiling of step 2c lies less
than `1e-9` m from its parent is not created (04 §1.4). Its attractors stay alive. This rule is
never reached by trees and bushes, which have no ceiling.

**Step 3 (registration and removal).** Register the children created in step 2, in ascending index (§3.2). Then every alive attractor in
the pending kill list, which holds the attractors with `dist(a, n) < d_k` for some node `n` of the run so far (the nodes of earlier
iterations were registered earlier, and an attractor still alive was not within `d_k` of them), is marked `alive = false` and removed
from the hash. Attractors with `dist == d_k` survive (strict inequality), so the rule is exact. The kill list is empty afterwards.

**Step 4 (bookkeeping).** Remove dead attractors from the list. Clear `influenced`. Increment the iteration counter.
`work_units` has by now received, per §8.1 of 01: one unit for every alive attractor of step 1, one unit for every child created in
step 2, and one unit for every distance evaluation of the registrations of step 3 (the evaluations of the 27-cell visits of §3.2).

**Step 5 (termination check).** See §3.5.

### 3.5 Termination

Checked after step 4, in this order:

1. No alive attractor remains: `Exhausted`.
2. No node was created in step 2 of this iteration: `Stalled`. Remaining attractors are unreachable
   within `d_i` from any node; they are counted in `unreached`. This is not an error; the tree is
   returned with a diagnostic (`GrmWarningCode::UnreachedAttractors` is added to 01 §6 as a required
   code for this case, see §9).
3. Node count `== max_nodes`: `NodeCap`. The children created before the cap was reached in the
   iteration in which it was reached are kept; the remaining children of that iteration are not
   created (step 2 truncation above).
4. `i + 1 == max_iterations`: `IterationCap`.
5. Work counter exceeds `MAX_WORK_UNITS`: `err:grm.budget_exceeded` with `budget = work_units`. The counter is also checked
   whenever it is incremented, so a run stops at the first unit past the limit.

Step 2's order is ascending node index, and child creation appends to the list, so the list order is
the same on every run and every platform.

### 3.6 Work bound and failure

Work units of one kernel run, by source: attractor sampling adds `ceil(draws / 64)` units (§2.2; at most 4 per attractor, because an
attractor uses at most `64 * 4 = 256` draws); step 1 adds at most `A` per iteration, where `A` is the attractor count; step 2 adds one
unit per node created; each registration adds at most `A` units, because it visits only alive attractors, and the kernel registers
at most `max_nodes` nodes. Therefore, for every run,

```
work_units  <=  4 * A  +  A * I  +  max_nodes  +  A * max_nodes
             =  A * (I + max_nodes + 4) + max_nodes            with I = growth_iterations
```

This bound holds for every plan, whatever the geometry. With `max_nodes = KERNEL_NODE_CEILING = 20 000` it is `A * (I + 20 004) + 20 000`.
The bound is analytic and is checked against `MAX_WORK_UNITS` by 10 §1 for the reference oak.

- Time: `work_units` evaluations plus the node list and hash updates; memory: `O(nodes + attractors)`.
- Cell occupancy: the expected number of attractors in the 27 cells of a node is `27 * A / (V / d_i^3)` on a crown of volume `V`.
- Failure: budget exhaustion (step 5) and non-finite values (§3.2). A budget failure never returns a
  partial skeleton.
