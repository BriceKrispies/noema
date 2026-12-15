# Eidos resource limits and fuel

Owner: SYN. Specifies the `ResourceLimits` structure with its defaults and bounds, the fuel cost classes and the exact
fuel formula of each class, the metering algorithm, and the rules that check resource use before it is allocated.
Node-level costs are assigned in the catalog (`nodes/*.md`) by naming a class and its sizes.

## 1. Purpose

Every generator evaluation is bounded in time, memory and output size, independently of the graph. Limits are
checked before work is done, so a run never allocates a value it has already decided to reject. The fuel total is
cache-independent (`evaluation.md` §6.4).

## 2. ResourceLimits

```rust
/// Limits of one evaluation run. Values are fixed by the defaults below; a run may use lower values, never higher.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ResourceLimits {
    pub max_source_bytes: u32,        // source text size                        default 1_048_576  min 1024      max 1_048_576
    pub max_string_bytes: u32,        // one string value, unescaped             default 4096       min 16        max 4096
    pub max_nodes: u32,               // nodes of one graph, all scopes          default 4096       min 16        max 4096
    pub max_scope_depth: u8,          // nested scope blocks                     default 8          min 1         max 8
    pub max_gen_path_depth: u8,       // node path length                        default 32         min 8         max 32
    pub max_outputs: u8,              // outputs of one generator                default 16         min 1         max 16
    pub max_list_len: u32,            // elements of one List value              default 4096       min 16        max 4096
    pub max_repeat_count: u32,        // iterations of one repeat                default 4096       min 1         max 4096
    pub max_map_items: u32,           // elements of one map input               default 4096       min 1         max 4096
    pub max_parts: u32,               // GenPart values in one Parts value       default 4096       min 1         max 4096
    pub max_mesh_vertices: u32,       // vertices of one Mesh3                   default 1_048_576  min 64        max 1_048_576
    pub max_mesh_triangles: u32,      // triangles of one Mesh3                  default 2_097_152  min 128       max 2_097_152
    pub max_curve_points: u32,        // points of one Curve2 or Curve3         default 4096       min 2         max 4096
    pub max_raster_pixels: u64,       // pixels of one raster value              default 16_777_216 min 64        max 16_777_216
    pub max_octaves: u8,              // noise octaves per sample                default 8          min 1         max 8
    pub max_subdivision_levels: u8,   // subdivision levels (GEO MAX_SUBDIVIDE_LEVELS = 4) default 4 min 0 max 4
    pub max_fuel: u64,                // fuel of one run                         default 50_000_000 min 1000      max 50_000_000
    pub max_run_value_bytes: u64,     // canonical bytes of computed values      default 268_435_456 min 65_536 max 268_435_456
}

impl ResourceLimits {
    pub const DEFAULT: ResourceLimits = ResourceLimits {
        max_source_bytes: 1_048_576,
        max_string_bytes: 4096,
        max_nodes: 4096,
        max_scope_depth: 8,
        max_gen_path_depth: 32,
        max_outputs: 16,
        max_list_len: 4096,
        max_repeat_count: 4096,
        max_map_items: 4096,
        max_parts: 4096,
        max_mesh_vertices: 1_048_576,
        max_mesh_triangles: 2_097_152,
        max_curve_points: 4096,
        max_raster_pixels: 16_777_216,
        max_octaves: 8,
        max_subdivision_levels: 4,
        max_fuel: 50_000_000,
        max_run_value_bytes: 268_435_456,
    };

    /// Each field must lie in [min, max] of the table above. Returns err:generator.limit_exceeded naming the field.
    pub fn validate(&self) -> Result<(), GenError>;
}
```

Rules:

- `ResourceLimits` is part of the evaluation request, not of the graph. A graph cannot change its limits.
- A limit is never raised above its `max`. A caller may lower any limit to any value within `[min, max]`.
- Every limit is a value of the `u32`, `u8` or `u64` type shown. Overflow is impossible in the checks of §5.
- `max_mesh_vertices` and `max_mesh_triangles` equal GEO's `MAX_MESH_VERTICES` and `MAX_MESH_TRIANGLES`
  (`geometry/mesh3.md`). A Mesh3 that GEO accepts is within these limits.
- `max_source_bytes` and `max_string_bytes` are the limits of `syntax.md` §3.

## 2.1 Run budgets of native generator libraries

A native generator library (ADR-0292, ADR-0296) declares its own budgets in its descriptor, for example the segment or vertex counts of
`synthesis/grammars/fauna/08-pixel-scale-validation.md` §3. The registry describes each one and accepts a lower value for one run:

```rust
/// One budget declared by a native library descriptor. `upper` is the library's own bound for schema version 1.
pub struct LibraryBudget { pub name: &'static str, pub upper: u64 }

/// The per-run values of a library's budgets, as passed in `EvalRequest::library_budgets` (evaluation.md §1).
/// An empty map is the default and means that every budget takes its declared `upper`.
pub type LibraryRunBudgets = OrdMap<SmolStr, u64>;
```

Rules (ADR-0272):

- **LB1 Declared names only.** A name that the descriptor does not declare is `err:generator.unknown_name`. An Eidos generator
  declares no library budgets, so any name in its request is refused.
- **LB2 Lower, never raise.** A value above `upper` is refused by the registry before any work is done, with
  `err:generator.limit_exceeded`, details `limit` = the budget name, `value` = the requested value, `max` = `upper`. The value is
  never clamped to `upper` and is never accepted.
  **One code.** `err:generator.limit_exceeded` is the only code for a raised budget, for every request that reaches a library:
  `cmd:generator.evaluate`, its MCP tool and CLI form, a variation run and the UI. ADR-0021 records this decision and amends item 4 of
  ADR-0296, whose `err:grm.param_out_of_range` for a raised budget is replaced; that code stays the code of a GRM parameter value
  outside its range, which is not a budget. `upper` is the library's table value (`fauna/08-pixel-scale-validation.md` section 3), so the
  registry and the library accept and refuse exactly the same values (AC-SYN-036.1).
- **LB3 Accepted values.** Every `u64` value at or below `upper` is accepted, and `0` is accepted and forbids that kind of work.
  A value that is not a non-negative integer cannot be represented as `u64`; the caller's wire form refuses it with
  `err:generator.invalid_argument` (arg = the budget name, reason = `not_non_negative_integer`).
- **LB4 Exceeding a lowered budget.** The library checks each budget where its descriptor says, against the value of this run, and
  fails the run with its own error code (for fauna, `err:grm.budget_exceeded`, `limit` = the lowered value). Fuel is unchanged:
  the run is one job, charged to `max_fuel` by the rules of §4.2, as ADR-0292 states.
- **LB5 Not part of the run key.** `RunKey` (`instances-and-versioning.md` §5) does not include `LibraryRunBudgets`. A lowering can
  only make a run fail; a run that succeeds produces the same artifacts at any admissible budget (ADR-0296, item 4), and a failed run
  stores no output (`evaluation.md` §1). REQ-SYN-036 checks this.

## 3. Fuel cost classes

The class of each operation is assigned only by the `Class` column of its catalog row (`nodes/*.md`, ADR-0269). This section
defines the formulas of the classes. Each formula is `formula(class, sizes)`, the own fuel of a demanded node
(`evaluation.md` §6.2). Integer division is floor division on non-negative values; `ceil(a/b)` means `(a + b - 1) / b`.
Sizes are the element counts of the values involved.

| Class | Own fuel formula | Sizes |
|---|---|---|
| `C` constant and reference | `1` | none |
| `S` scalar, vector, logic, option and single-part operations | `1` | none |
| `L` list read or write | `1 + ceil(n / 16)` | `n` = list elements read or written |
| `P` part construction and composition | `1 + ceil(n / 16)` | `n` = parts read or written |
| `G` generate geometry | `1 + ceil((V_out + T_out) / 32)` | output vertices and triangles |
| `T` transform existing geometry | `1 + ceil((V_in + T_in + V_out + T_out) / 32)` | input and output vertices and triangles |
| `Q` curve work | `1 + ceil((P_in + P_out) / 16)` | `P` = curve points |
| `N` noise sample | `2 + 24 * octaves` | `octaves` |
| `D` displacement | `1 + ceil(V_in * (2 + 24 * octaves) / 32)` | input vertices, octaves |
| `R` raster | `1 + ceil(pixels / 64)` | `pixels` = width times height |
| `K` scatter, charged before the loop | `1 + ceil((A + C_max) / 16)` | `A` = candidates, `C_max` = documented bound on pairwise tests (`nodes/surface-and-composition.md` §4.1) |
| `Y` planar simplicity test, charged before the test | `1 + ceil(n * (n - 1) / 2 / 16)` | `n` = points of the ring |
| `M` iteration | `1 + n` | `n` = iterations of `map` or `repeat` (the loop node itself, not its body) |

Every formula yields at least 1. Fuel is an unsigned integer. For class `K` and class `Y` the charge uses the bound and is made
before the loop, so a run that cannot fit fails with `fuel_exhausted` at a reproducible point; the actual number of tests is not
charged. For class `T` and `D` the output sizes are known from the input sizes and the operation's documented output bound,
and the operation fails with `err:generator.limit_exceeded` before exceeding that bound.

```noema fuel.formula
def fuel.ceil_div :: u64 -> u64 -> u64.
fuel.ceil_div(A, B) := (A + B - 1) / B.

def fuel.class_c :: u64.
fuel.class_c := 1.
def fuel.class_s :: u64.
fuel.class_s := 1.
def fuel.class_l :: u64 -> u64.
fuel.class_l(N) := 1 + fuel.ceil_div(N, 16).
def fuel.class_p :: u64 -> u64.
fuel.class_p(N) := 1 + fuel.ceil_div(N, 16).
def fuel.class_g :: u64 -> u64 -> u64.
fuel.class_g(VOut, TOut) := 1 + fuel.ceil_div(VOut + TOut, 32).
def fuel.class_t :: u64 -> u64 -> u64 -> u64 -> u64.
fuel.class_t(VIn, TIn, VOut, TOut) := 1 + fuel.ceil_div(VIn + TIn + VOut + TOut, 32).
def fuel.class_q :: u64 -> u64 -> u64.
fuel.class_q(PIn, POut) := 1 + fuel.ceil_div(PIn + POut, 16).
def fuel.class_n :: u64 -> u64.
fuel.class_n(Octaves) := 2 + 24 * Octaves.
def fuel.class_d :: u64 -> u64 -> u64.
fuel.class_d(VIn, Octaves) := 1 + fuel.ceil_div(VIn * (2 + 24 * Octaves), 32).
def fuel.class_r :: u64 -> u64.
fuel.class_r(Pixels) := 1 + fuel.ceil_div(Pixels, 64).
def fuel.class_k :: u64 -> u64 -> u64.
fuel.class_k(A, CMax) := 1 + fuel.ceil_div(A + CMax, 16).
def fuel.class_y :: u64 -> u64.
fuel.class_y(N) := 1 + fuel.ceil_div((N * (N - 1)) / 2, 16).
def fuel.class_m :: u64 -> u64.
fuel.class_m(N) := 1 + N.
```

The block states the table above in `u64` arithmetic without wrap. `ceil(a/b)` is `(a + b - 1) / b` with truncating division on non-negative operands, as the paragraph above the table says; in class `Y` the product `n * (n - 1)` is even, so `/ 2` is exact before the ceiling, and the table's `ceil(n * (n - 1) / 2 / 16)` is `fuel.ceil_div((N * (N - 1)) / 2, 16)`. The domain of every argument is the sizes of the table; `n - 1` is read only for `n >= 1` (a ring has at least three points). The value of section 3.1 is `fuel.class_d(1048576, 8)`, which is `1 + 6,356,992 = 6,356,993`.

### 3.1 Largest own fuel at default limits

The maximum own fuel of one node at `ResourceLimits::DEFAULT` is `displace` on a mesh of `max_mesh_vertices` = 1,048,576
vertices at 8 octaves: `1 + ceil(1048576 * 194 / 32)` = 6,356,993. This is the constant `MAX_NODE_OWN_FUEL_AT_DEFAULT` the own fuel that
`evaluation.md` §11.1 splits into chunks of at most `JOB_STEP_BUDGET_UNITS` (2^20) units (ADR-0025, which replaces the step size of ADR-0264). Cancellation latency is bounded by one chunk, not by this constant. Every other class at its maximum is below 2^20: `R` at the raster limit is 262,145, `K` with `count` 4096 is 106,497 (`A` = 65,536, `C_max` = 1,638,400), `Y` with 4096 points is 524,289 and `T` at the mesh limits is at most 196,609. No operation but `displace` is chunked.

## 4. Metering

### 4.1 State

The run keeps two counters, both owned by the run and both `u64`:

- `fuel_used`: the sum of own fuel of every demanded node charged so far.
- `value_bytes`: the sum of canonical encoded sizes of every value computed in this run (reused values are not
  added, since they are already in the cache snapshot).

### 4.2 Charge

```rust
fn charge(state: &mut Meter, fuel: u64, limits: &ResourceLimits) -> Result<(), GenError> {
    let total = state.fuel_used.checked_add(fuel).ok_or(GenError::limit(Limit::Fuel))?;
    if total > limits.max_fuel {
        return Err(GenError::fuel_exhausted(total, limits.max_fuel));  // err:generator.fuel_exhausted
    }
    state.fuel_used = total;
    Ok(())
}
```

```noema fuel.charge
def fuel.charge :: u64 -> u64 -> u64 -> result(u64, error_code).
fuel.charge(Used, Fuel, Max) :=
    (Used + Fuel > 18446744073709551615 -> Err(err:generator.limit_exceeded)
    ; Used + Fuel > Max -> Err(err:generator.fuel_exhausted)
    ; Ok(Used + Fuel)).
```

The block is the function above in exact arithmetic: `checked_add` fails exactly when the sum exceeds `u64::MAX` (the code `limit_exceeded` of `Limit::Fuel`), and the comparison with `max_fuel` uses the exact sum; on `Ok` the new `fuel_used` is the sum, and on `Err` the meter is unchanged.

A demanded node charges its own fuel exactly once, when it is first demanded and before its operation runs. A reused
node charges its stored fuel at the same point. So the charging order is the demand order (`evaluation.md` §6.4).

### 4.3 Value size

After a node's value is computed, its canonical encoded size `s` is added to `value_bytes`. If `value_bytes > max_run_value_bytes`
the run fails with `err:generator.limit_exceeded` (`Limit::RunValueBytes`). This check is made after computing, and before
the value is inserted into `cache_entries`.

### 4.4 Pre-allocation checks

Before allocating an output whose size is determined by parameters, the operation checks the size bound and fails before
allocation:

| Output | Check |
|---|---|
| Mesh3 with `V` vertices and `T` triangles | `V <= max_mesh_vertices` and `T <= max_mesh_triangles` before any vertex is generated |
| Curve2 or Curve3 with `P` points | `P <= max_curve_points` |
| Raster with `W * H` pixels | `W * H <= max_raster_pixels`, computed in `u64` with checked multiplication |
| List or Parts with `n` elements | `n <= max_list_len` (lists) or `n <= max_parts` (parts) |
| Subdivision of `T_in` triangles to `levels` | `T_in * 4^levels <= max_mesh_triangles` and `levels <= max_subdivision_levels` |
| Noise with `o` octaves | `o <= max_octaves` |

Checks use checked arithmetic. An overflowing product is treated as exceeding the limit.

## 5. Counts of nodes and depth

Node count and depth are checked at validation time, not during evaluation:

- `max_nodes` counts the declarations of every scope (`graph-model.md` §4).
- `max_scope_depth` bounds the nesting of scope blocks (`syntax.md` §7.4).
- `max_gen_path_depth` bounds node path length (`graph-model.md` §2).
- `max_outputs` bounds output declarations (`graph-model.md` G6).
- `max_source_bytes` and `max_string_bytes` bound the source text and its strings.

Failures are `err:generator.limit_exceeded` with the limit's name in its details (`errors.md` §3).

## 6. Limit errors

Every limit failure is `err:generator.limit_exceeded` except fuel, which is `err:generator.fuel_exhausted`. The details of
`err:generator.limit_exceeded` name the limit (`Limit`) and carry the measured value and the limit value.

```rust
pub enum Limit {
    SourceBytes, StringBytes, Nodes, ScopeDepth, PathDepth, Outputs, ListLength, RepeatCount, MapItems,
    Parts, MeshVertices, MeshTriangles, CurvePoints, RasterPixels, Octaves, SubdivisionLevels, RunValueBytes,
    Fuel,
}
```

`Limit::Fuel` is reported as `err:generator.fuel_exhausted`, not as `limit_exceeded`.

## 7. Requirements and invariants

REQ-SYN-014 (fuel), REQ-SYN-015 (limits and their defaults), and REQ-SYN-016 (errors) in `requirements-runtime.md`.
INV-SYN-005 in `invariants.md`.
