# Generated parts: node ids and PartId values

Owner: SYN. Defines the deterministic mapping from a generated part (key, emitter, ordinal) to the derived node that carries it
and to the `PartId` values (GEO) of that node's surfaces, and the query that returns both for an instance. EDIT's
`EditAnchor::Surface { node, part, u, v }` (`editor/non-destructive/model.md` section 6) reads these values, and
`editor/non-destructive/reconciliation.md` section 2.2 relies on their stability (DEF-SYN-R4-510). The requirement is
REQ-SYN-040. The derived node id itself is defined by `semantics/seeds-and-keys.md` section 5 and is not redefined here.

## 1. The mapping

1.1 **One node per part.** Each `GenPart` of an instance's `Parts` output becomes one derived node, whose id is
`Id::derived(DerivationKey { root: GeneratorInstance(instance), node_path: part.emitter, semantic_key: part.key, ordinal: part.ordinal })`
(`seeds-and-keys.md` section 5). The node's geometry is the part's body.

1.2 **Surface list of a node.** A node whose body is `PartBody::Shape` has the surface list that GEO's tessellation of that shape
writes (`geometry/surface.md`, REQ-GEO-073 and its table): the `PartId` values are the part numbers of that table, which are
dense from 0, and each `SurfaceKind` is the stored kind of the table. A node whose body is `PartBody::Mesh` has the distinct values of
`Mesh3::parts`, taken in ascending order and renumbered `PartId(0)`, `PartId(1)` up to `PartId(n - 1)` for `n` distinct values, without gaps; every one of its surfaces has
`SurfaceKind::Patch`, the kind of an imported part (REQ-GEO-071, REQ-GEO-073). The renumbering is the identity on a mesh that
is GEO's tessellation of a shape, so the equality of AC-SYN-030.7 is unaffected. A node whose body is `Curve`, `Raster` or `Empty`
has an empty surface list: it has no `PartId`.

1.3 **The PartId of a part key.** The `PartId` that identifies the part with a given key, emitter and ordinal is `PartId(0)` of
that part's derived node, the first surface of its list. A surface at position `k` of the list has `PartId(k)`. A `PartId` is
therefore meaningful only together with the derived node id of 1.1: two nodes may both hold `PartId(0)`. Every value is below
`MAX_PARTS_PER_MESH` (GEO, `geometry/mesh3.md`), because a `Mesh3` that exceeds it is invalid before it reaches a part.

1.4 **Stability.** The derived node id of a part is stable under every parameter and seed change that keeps the part's
identity (AC-SYN-017.1). The value `PartId(0)` exists on that node whenever its surface list is non-empty, and the number `0` does not depend on any
parameter; but the number says nothing about which surface it names. For a `Shape` body of the same variant before and after,
`PartId(0)` names the same surface (1.5). For a `Mesh` body, `PartId(0)` names the surface with the smallest raw `Mesh3::parts`
value, and a parameter change can move that value, so `PartId(0)` follows the one-directional rule of 1.5 with `k = 0` and no
stronger claim. A part key that disappears from the output has no row
afterwards, and an anchor that names its node is unresolved (`err:override.anchor_unresolved`, EDIT).

1.5 **Stability of `PartId(k)` for `k > 0`, by body variant.** The claim differs by variant, because a `Shape` surface has a
fixed position and a `Mesh` surface has only a rank.

- **Shape body.** `PartId(k)` names the same surface before and after a change whenever the body is a `Shape` of the same variant
  before and after: the part numbers of the REQ-GEO-073 table are fixed per variant, so position `k` is the same surface.
- **Mesh body.** `PartId(k)` is the rank of one raw `Mesh3::parts` value among the distinct raw values (1.2). The surface that
  `PartId(k)` names is the surface with the raw value `raw` of position `k` (`GeneratedSurface::raw`, section 2). The guarantee is
  one direction only: **if** the ascending sequences of distinct raw values at positions `0` to `k` are equal before and after a
  regeneration, **then** `PartId(k)` names the surface with the same raw value before and after. The converse is not guaranteed
  and not claimed: the sequences may differ at some position `j < k` while position `k` still holds the same raw value (raw values
  `{1, 2, 3}` before and `{0, 2, 3}` after: `PartId(2)` names raw value 3 both times although the sequences differ), and the
  specification states nothing about `PartId(k)` for such a case except what the row shows, namely its `raw`. The rule also
  makes no claim that a raw value denotes the same geometric surface across a change of parameters, because the raw values are
  chosen by the operations that built the mesh and no rule of SYN pins them to a surface identity across a regeneration.
- **What a consumer binds to.** An anchor that must survive a regeneration of a `Mesh` body binds the pair (node, `raw`) and
  re-reads `PartId` from the row whose `raw` is equal (`qry:generator.parts`); a consumer that binds `PartId(k)` alone accepts only the
  one-directional guarantee above (DEF-SYN-R4-510, raised for EDIT as DEF-EDIT-R6-345).

## 2. The query

### type:GeneratedPartRow

- **Owner:** SYN

One generated part of an instance, with its derived node and the surfaces of that node.

```rust
pub struct GeneratedPartRow {
    pub node: Id<Node>,                       // derived id of the part's node (1.1)
    pub key: SemanticKey,                     // GenPart::key
    pub emitter: GenNodePath,                 // GenPart::emitter
    pub ordinal: u32,                         // GenPart::ordinal
    pub surfaces: Vec<GeneratedSurface>,      // in position order; empty for a body without a surface (1.2)
}

pub struct GeneratedSurface {
    pub part: PartId,                         // GEO; PartId(position) (1.3)
    pub kind: SurfaceKind,                    // GEO; the stored kind of the surface (1.2)
    pub raw: Option<u32>,                     // the raw Mesh3::parts value of a Mesh body's surface (1.2); None for a Shape body
}
```

### qry:generator.parts — Read the nodes and PartId values of a generated instance

- **Satisfies:** REQ-SYN-040, REQ-SYN-033
- **Gating:** REQ-EDIT-013, REQ-SCN-104, REQ-SCN-105, REQ-SCN-109, REQ-SYN-033, REQ-SYN-040, REQ-SYN-042
- **Limits:** none
- **Parameters:** `{ document: Id<Document>, instance: Id<GeneratorInstance>, output: Option<SmolStr> }`; `output` is `Option<SmolStr>` and `None` means the output named `parts`.
- **Result:** `Vec<GeneratedPartRow>` in the order of the `Parts` value (by key, then emitter, then ordinal, `language/types.md`
  section 3.1), computed from the instance's output under its current run key, or from the latest run when the status is `Stale`
  or `Pending` with an earlier output (the same choice as `qry:generator.output`, `commands.md` section 4). The query evaluates
  nothing: it reads the stored `GenerationOutput` and applies 1.1 and 1.2.
- **Errors:** `err:generator.instance_not_found`; `err:generator.unknown_output` when the named output does not exist or its
  type is not `Parts`; `err:generator.output_not_available` (details `key` = the output name, `status`) when the status is `NotRun`
  or `Failed`, or `Pending` with no earlier output.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ generator_instance.exists(State, Document, Instance)` | `err:generator.instance_not_found` | `AC-SYN-040.1`, `REQ-SYN-040` |
| 2 | `\+ syn.has_parts_output(State, Document, Instance, Output)` | `err:generator.unknown_output` | `AC-SYN-040.1`, `REQ-SYN-040` |
| 3 | `syn.readable_output(State, Document, Instance, syn.parts_output_name(Output)) == None()` | `err:generator.output_not_available` | `AC-SYN-040.1`, `REQ-SYN-040` |
| 4 | `true` | `ok(syn.part_rows(syn.readable_value(State, Document, Instance, syn.parts_output_name(Output))))` | `AC-SYN-040.1`, `REQ-SYN-040`, `REQ-SYN-033` |

```noema syn.generator_parts
def syn.parts_output_name :: option(str) -> str.
syn.parts_output_name(None()) := "parts".
syn.parts_output_name(Some(Name)) := Name.

def syn.has_parts_output :: app_state -> id(document) -> id(instance) -> option(str) -> bool.
def syn.part_rows :: gen_value -> array(generated_part_row).
```

`syn.readable_output` and `syn.readable_value` are the accessors of `qry:generator.output` (`commands.md` section 4): the query reads the stored `GenerationOutput` and evaluates nothing. `syn.has_parts_output` holds when the named output exists and its type is `Parts`; the rows are in the order of the `Parts` value.

The values a Surface anchor needs are `node` and `surfaces[k].part` of one row; `surfaces[k].raw` is the identity that pins a `Mesh` surface across a regeneration (1.5). An author finds the row by `key` (and `ordinal`
when a key repeats). `kind` is the value EDIT compares with `record.surface.kind` when it reconciles.

## 3. Requirement

### REQ-SYN-040 — Generated parts map to derived nodes and PartId values by a stored rule

- **Statement:** For every part of an instance output, `qry:generator.parts` returns the derived node id of `seeds-and-keys.md` section 5, and the
  surface list defined by section 1.2 of this document, and these values do not depend on parameters or seed except through the
  part's identity, its body variant and, for a `Mesh` body, its raw part values (1.5).
- **Priority:** must

#### AC-SYN-040.1 — The query returns the rule's values

- **Criterion:** For 1,000 corpus instances in each status that has an output, every row of `qry:generator.parts` has `node` equal to
  `Id::derived` of the key of 1.1, and `surfaces` equal to the list of 1.2 computed independently from the part body: for each
  `Shape` variant the table of REQ-GEO-073 with `raw` equal to `None`, and for each `Mesh` body the dense renumbering of its distinct raw `Mesh3::parts` values with kind `Patch` and, for `PartId(k)`, `raw` equal to `Some` of the raw `Mesh3::parts` value that the renumbering replaced by `k` (the `k`-th smallest distinct raw value, 1.2 and 1.5);
  the rows are in `Parts` order; and the query returns the errors of section 2 for `NotRun`, `Failed`, `Pending` with no earlier output and a non-`Parts` output
  name, and for `Pending` with an earlier output the rows of the latest run; in 100% of cases.
- **Verification:** mcp-contract
- **Class:** exact

```test
kind := mcp_contract.
given := [corpus_instances(1000, Current()), corpus_instances(1000, Stale()), corpus_instances(1000, Pending(), earlier_output()), fixture("not_run_instance", NotRun()), fixture("failed_instance", Failed()), fixture("pending_instance_without_earlier_output", Pending()), fixture("non_parts_output_name", output_of_other_type())].
do := [qry:generator.parts(document, instance, None()), qry:generator.parts(document, not_run_instance, None()), qry:generator.parts(document, failed_instance, None()), qry:generator.parts(document, pending_instance_without_earlier_output, None()), qry:generator.parts(document, instance, Some(non_parts_output_name))].
expect := [array.map(node, rows) == array.map(syn.part_node_id(instance), parts),
           array.map(surfaces, rows) == array.map(syn.surface_list, array.map(body, parts)),
           array.map(key, rows) == array.map(key, parts) and array.map(emitter, rows) == array.map(emitter, parts) and array.map(ordinal, rows) == array.map(ordinal, parts),
           qry:generator.parts(document, not_run_instance, None()) == Err("generator.output_not_available"),
           qry:generator.parts(document, failed_instance, None()) == Err("generator.output_not_available"),
           qry:generator.parts(document, pending_instance_without_earlier_output, None()) == Err("generator.output_not_available"),
           arch.error_detail(qry:generator.parts(document, not_run_instance, None()), "status") == "NotRun" and arch.error_detail(qry:generator.parts(document, failed_instance, None()), "status") == "Failed" and arch.error_detail(qry:generator.parts(document, pending_instance_without_earlier_output, None()), "status") == "Pending" and arch.error_detail(qry:generator.parts(document, not_run_instance, None()), "key") == "parts",
           qry:generator.parts(document, instance, Some(non_parts_output_name)) == Err("generator.unknown_output"),
           qry:generator.parts(document, pending_instance_with_earlier_output, None()) == Ok(syn.part_rows(latest_run_parts))].
```

#### AC-SYN-040.2 — Node ids are stable under regeneration and PartId(0) is positional

- **Criterion:** For 10,000 random parameter and seed changes that keep a part key, its emitter and its ordinal, the row of that part has the same `node` in 100% of cases, and its first surface carries `PartId(0)` whenever the surface list is non-empty before and after. The criterion asserts nothing about which surface `PartId(0)` names for a `Mesh` body: in at least 1,000 changes of a `Mesh` body it records `surfaces[0].raw` before and after and asserts equality only when the two are equal, which is the case `k = 0` of AC-SYN-040.3.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.part_key_change_case,
        holds(node(before(C)) == node(after(C)))
        & (holds(array.len(surfaces(before(C))) > 0 and array.len(surfaces(after(C))) > 0)
           => holds(part(array.at(surfaces(before(C)), 0)) == PartId(0) and part(array.at(surfaces(after(C)), 0)) == PartId(0))))
    & all(C, syn.mesh_part_key_change_case,
        (holds(array.len(surfaces(before(C))) > 0 and array.len(surfaces(after(C))) > 0
               and raw(array.at(surfaces(before(C)), 0)) == raw(array.at(surfaces(after(C)), 0)))
         => holds(part(syn.surface_with_raw(surfaces(after(C)), raw(array.at(surfaces(before(C)), 0)))) == PartId(0)))).
evidence := [sampled(gen.PartKeyChange, 10000), sampled(gen.MeshPartKeyChange, 1000)].
```

#### AC-SYN-040.3 — The guarantee of 1.5 holds and its converse is not claimed

- **Criterion:** For 10,000 random changes that keep a part key, for every position `k > 0` present before and after: for a `Shape` body of the same variant before and after, the surface at `k` is the same table entry in 100% of cases; for a `Mesh` body, every case in which the ascending raw sequences `0..=k` are equal before and after has `surfaces[k].raw` equal, so `PartId(k)` names the surface with the same raw value, in 100% of at least 1,000 such cases; and in at least 1,000 cases where the surface count is equal and the sequences differ, the test records `raw` at position `k` and asserts nothing else about `PartId(k)`, including the cases in which `raw` at position `k` is equal although the sequences differ (the cases that an if-and-only-if rule would misreport). No result of this criterion describes a classification as stability of the surface.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, syn.part_key_change_case,
        all(V, shape_variant,
            all(K, u32,
                holds(K > 0 and K < array.len(surfaces(before(C))) and K < array.len(surfaces(after(C)))
                      and syn.body_variant(body_before(C)) == ShapeBody(V) and syn.body_variant(body_after(C)) == ShapeBody(V))
                => holds(array.at(surfaces(before(C)), K) == array.at(surfaces(after(C)), K)))))
    & all(C, syn.mesh_part_key_change_case,
        all(K, u32,
            (holds(K > 0 and K < array.len(surfaces(before(C))) and K < array.len(surfaces(after(C))))
             & all(J, u32,
                 holds(J =< K)
                 => holds(raw(array.at(surfaces(before(C)), J)) == raw(array.at(surfaces(after(C)), J)))))
            => holds(raw(array.at(surfaces(before(C)), K)) == raw(array.at(surfaces(after(C)), K))
                     and part(syn.surface_with_raw(surfaces(after(C)), raw(array.at(surfaces(before(C)), K)))) == PartId(K)))).
evidence := [sampled(gen.PartKeyChange, 10000), sampled(gen.MeshPartKeyChange, 1000)].
```
