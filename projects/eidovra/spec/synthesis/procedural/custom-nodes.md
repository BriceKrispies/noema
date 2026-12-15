# Groups, custom reusable nodes and shader nodes

Owner: SYN. Identifiers REQ-SYN-1420..1429, TEST-SYN-1420. Decisions: ADR-1401 (custom nodes are scopes), ADR-1402 (shader nodes are a restricted expression language, no raw WGSL). Model: `model.md`.

## 1. Nested graphs and node groups

A **group** is a named scope (`language/graph-model.md` section 5) collapsed in the editor into one node. It adds no semantics: a group evaluates exactly as its inlined body (INV-SYN-1420). Groups nest to `max_scope_depth` (8). `cmd:generator.group_create` replaces a selected set of nodes by a group node; `cmd:generator.group_expand` is its inverse. Both are `generator.graph_edit` compositions at the graph level, so the semantic hash after `group_create` then `group_expand` equals the original (comments excepted, which append a version per ADR-0265).

```rust
pub struct GroupPort { pub name: SmolStr, pub ty: GenType, pub default: Option<GenValue> }  // inputs, with optional default; outputs
```

### INV-SYN-1420 — Grouping preserves values

- **Statement:** For any graph and any selection, evaluating the graph with the selection grouped equals evaluating it with the selection inline: output hashes, fuel total and per-node values of ungrouped nodes are equal.
- **Verification:** property

```formal
statement := all(Case, syn.group_case,
        holds(syn.output_hashes(syn.run_grouped(Case)) == syn.output_hashes(syn.run_inline(Case)))
        & holds(syn.fuel_total(syn.run_grouped(Case)) == syn.fuel_total(syn.run_inline(Case)))).
evidence := universal.
```

## 2. Custom reusable nodes

A **node definition** (`NodeDef`) is a library item that exposes a group as a catalogue operation usable in any generator.

```rust
pub struct NodeDef {
    pub name: SmolStr,                 // [a-z][a-z0-9_]{0,47}; unique among catalogue and library names, never a catalogue op
    pub version: u32,                  // starts at 1; each change appends a version (as generators)
    pub kind: NodeDefKind,             // Graph { source: GenGraph } or Shader { source: ShaderSource }
    pub inputs: Vec<GroupPort>, pub outputs: Vec<GroupPort>,
    pub class: FuelClass,              // declared; for Graph the sum of body fuel, for Shader class R with k from section 4
    pub pointwise: bool,               // true only for Shader nodes without neighbour fetch
    pub doc: SmolStr,                  // at most 1024 bytes
}
```

- A use site names `name` and a `version` pin (or `latest` resolved at `check`, then recorded in the graph as the pin so the semantic hash is stable).
- A `Graph` definition may call other definitions; a cycle is `err:generator.node_def_cycle` at definition time.
- Definitions have no access to anything but their ports and the ambient `frame_time`, `frame_index` and seed streams derived from the use site's key (`seeds-and-keys.md`): the same definition used at two sites draws different streams.
- Node definitions are part of `EvalEnvironment.library_revisions` for runs that demand them.
- A definition cannot declare a new fuel class or a new type. It cannot call `rasterize` unless its body does so visibly; evaluation purity is unchanged.

### REQ-SYN-1420 — Custom nodes are pure, versioned and cycle-free

- **Statement:** `cmd:generator.node_def_create` and `cmd:generator.node_def_update` refuse a definition whose name collides with a catalogue or library name (`err:generator.duplicate_name`), whose body type-checks to a different signature than declared (`err:generator.type_mismatch`), or that calls itself directly or indirectly (`err:generator.node_def_cycle`); each accepted change appends a version and never alters earlier versions.
- **Priority:** must

#### AC-SYN-1420.1 — Cycle refused

- **Criterion:** Creating definition `b` that calls `a` where `a` already calls `b` fails with `err:generator.node_def_cycle` naming the path, and the library is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.apply(syn.fixture_defs_a_calls_b(), syn.cmd_node_def_create_b_calls_a()) == Err("generator.node_def_cycle")).
evidence := concrete.
```

#### AC-SYN-1420.2 — Versions are immutable

- **Criterion:** After 3 updates of one definition, versions 1 to 3 exist, an instance pinned to version 1 evaluates with version 1's body, and its output hash equals the hash before the updates.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(syn.output_hash(syn.fixture_pinned_v1_after_updates()) == syn.output_hash(syn.fixture_pinned_v1_before_updates())).
evidence := concrete.
```

## 3. Shader nodes: the language

A shader node is a function evaluated for each pixel. It is written in the **shader expression language** (SEL), a total, first-order, loop-free (except bounded unrolled repetition) pure language with the same floating-point rules as Eidos. It is not WGSL and is not Turing complete (ADR-1402).

```rust
pub struct ShaderSource {
    pub inputs: Vec<ShaderInput>,      // Raster, Field, Material channel images (size taken from the first), and scalar uniforms
    pub uniforms: Vec<ShaderUniform>,  // name, type (Real, Int, Bool, Vec2, Vec3, Colour index), exposed as ports
    pub body: String,                  // SEL text, at most 16 KiB
    pub output: ShaderOutput,          // Rgba, Gray, Field, or Vec2 field pair
}
```

SEL grammar by example: `let v = noise3(px.x * 0.1, px.y * 0.1, t) ; let m = clamp(v * k, 0.0, 1.0) ; out = mix(c0, c1, m) ;` Statements are `let name = expr ;` and exactly one `out = expr ;`. Types: `f64`, `i64`, `bool`, `vec2`, `vec3`, `vec4`. Expressions: arithmetic, comparison, `if(c, a, b)` (both branches evaluated), swizzles, and the built-ins below. There are no user functions, no recursion, no loops except `repeat N { ... }` with literal `N <= 64` unrolled before evaluation, no arrays other than fixed `vec` types, no texture sampling other than `fetch(input, ix, iy)` (integer, clamped, wrapping or constant-edge chosen by the input declaration) and `fetch_bilinear` (refused in a palette-locked output).

| Group | Built-ins |
|---|---|
| ambient | `px` (integer pixel coordinate), `size`, `uv`, `t` (`frame_time`), `frame` |
| maths | `abs min max clamp floor ceil fract sqrt mix step smoothstep sign mod` exact; `sin cos exp log pow atan2` libm-defined (section 5) |
| random | `hash(px, stream: Str) -> u64` is `hash3(S, px.x, px.y)` and `rand(px, stream: Str) -> f64` in `[0,1)` is its unit draw, with `S = Seed(0).derive(StreamKey(stream))` (`architecture/seeds.md` section 0 rule 4); the stream is a literal string, so a program has no integer stream |
| noise | `noise3(x, y, z)` improved gradient noise exactly as `noise.gradient` with one octave |
| colour | `palette(index)`, `ramp(name, f)`, `oklab(c)`, `srgb(c)` |

Limits: body at most 16 KiB; at most 256 `let` statements; unrolled expansion at most 4096 expression nodes; at most 8 inputs. A violation is `err:generator.shader_invalid` with `reason` and line.

## 4. Two paths and their agreement

| Path | Where | Result status |
|---|---|---|
| `shader_cpu` | the Noema-authored SEL interpreter, canonical | defines canonical bytes; used by evaluation, bake, export, tests |
| `shader_gpu` | SEL compiled to WGSL for the viewport | preview only; marked approximate in the UI when any `libm`-defined built-in is used |

**Agreement rules.**

1. *Exact subset.* A shader whose built-ins are limited to the "exact" group, integer arithmetic, `hash`, `rand`, `noise3` and `fetch` must produce the same bytes on `shader_gpu` as `shader_cpu`. The WGSL translation uses integer emulation for `hash` and fixed-order arithmetic for `noise3`, with no fused operations (`precise` qualifiers). The conformance corpus (TEST-SYN-1421) runs every exact-subset program on both paths on every supported adapter class; a mismatch disables `shader_gpu` for the whole shader and shows the reason.
2. *Approximate subset.* If a shader uses `sin cos exp log pow atan2`, the GPU result may differ; the GPU output is quantised to the shader's output type and the viewport shows an "approximate" badge; the maximum tolerated difference in the corpus is 1 unit of the 8-bit channel for 99.99% of pixels and 2 for the rest (otherwise the path is disabled).
3. *Never canonical.* No stored result, bake, hash or export ever reads `shader_gpu` output (INV-SYN-1421).
4. *Fuel.* A shader node's fuel is `2 + ceil(n * (e + 4 * u) / 64)` with `n` pixels, `e` the unrolled expression node count and `u` the count of built-ins from the libm group.

### INV-SYN-1421 — Canonical bytes come from the CPU path

- **Statement:** For every stored output, probe hash, bake and export that depends on a shader node, the bytes equal the `shader_cpu` result; no derived-store key mentions `shader_gpu`.
- **Verification:** static-analysis

```formal
statement := holds(syn.shader_gpu_in_canonical_paths() == 0).
evidence := static("archlint rule: shader_gpu appears in no canonical code path").
```

### REQ-SYN-1421 — Shader nodes are within the purity rules

- **Statement:** A shader node reads only its declared inputs, uniforms and ambient values; an undefined name, an unbounded construct, a name used before definition or a body over the limits is refused by `check` with `err:generator.shader_invalid`; evaluating the same shader twice gives equal output.
- **Priority:** must

#### AC-SYN-1421.1 — Refusals

- **Criterion:** Each of the 8 invalid fixture bodies (undefined name, `repeat 65`, recursion, forward reference, second `out`, body over 16 KiB, 9 inputs, `fetch_bilinear` on a palette-locked output) fails `check` with `err:generator.shader_invalid` and the matching `reason`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Body, syn.invalid_shader_fixture,
        holds(syn.check_error(Body) == Err("generator.shader_invalid"))).
evidence := exhaustive.
```

### REQ-SYN-1422 — GPU and CPU shader agreement

- **Statement:** The CPU result of a shader node is canonical (`contracts.md` §13, ADR-1561). On the conformance corpus, every exact-subset program (integer-only, 32-bit intermediates) has equal `shader_cpu` and `shader_gpu` bytes, and every other program (any use of `f64`, a transcendental or `noise3`) is a GPU preview: labelled approximate, within the tolerance of rule 2 or with its GPU path disabled with a reported reason, and never compared byte for byte.
- **Priority:** must

#### AC-SYN-1422.1 — Corpus agreement

- **Criterion:** For the 64-program exact-subset corpus on each adapter class of the test matrix, the two paths' outputs are equal in 64 of 64 programs.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixture("sel-exact-corpus-64")].
reference := [syn.shader_cpu_outputs(Corpus)].
tolerance := exact.
expect := [syn.shader_gpu_outputs(Corpus) == syn.shader_cpu_outputs(Corpus)].
```

## 5. Raw shader code

Raw WGSL, GLSL or native code is not accepted as a node body. A node that imports external shader text is refused with `err:generator.shader_raw_refused`. This is the security boundary (ADR-1402): SEL is the only path from user text to a GPU.

### TEST-SYN-1420 — Groups and custom nodes
- **Verifies:** AC-SYN-1420.1, AC-SYN-1420.2, INV-SYN-1420
- **Method:** property

### TEST-SYN-1421 — Shader nodes
- **Verifies:** AC-SYN-1421.1, AC-SYN-1422.1, INV-SYN-1421
- **Method:** conformance

## 6. Errors added

| Code | When | Details |
|---|---|---|
| `err:generator.node_def_cycle` | a definition calls itself directly or indirectly | `path` |
| `err:generator.shader_invalid` | a shader body is syntactically, type-wise or limit-wise invalid | `reason`, `line` |
| `err:generator.shader_raw_refused` | raw shader text is supplied | none |

## Terms (WG-6849)

- **Shader expression language** (`term:shader-expression-language`): The only language of shader nodes: pure expressions over the node's inputs, evaluated on the CPU canonically with a WGSL preview of an exact subset (ADR-1402).
