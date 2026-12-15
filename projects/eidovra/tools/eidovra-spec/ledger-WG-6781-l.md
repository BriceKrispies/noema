# Ledger WG-6781-l: canonical rows, derived encoders of generic instances (ADR-1174)

Each row is a point the specification states, or the translator takes a position on, that the owner decided on 2026-12-12 or that the text left open. The choice is the one the change makes; the basis is the text it restates.

| Row | Point | Choice | Basis |
|---|---|---|---|
| 1 | `i8`, `i16`, `i32`, `i128` rows | zigzag varint, as `i64` | owner decision 2026-12-12 (ADR-1174) |
| 2 | `u128` row | unsigned varint | owner decision 2026-12-12 |
| 3 | `f32` row | 4 bytes LE after `-0.0` to `+0.0`; NaN and infinities rejected as for `f64` | owner decision; serialization.md section 2.2 |
| 4 | `canon.f32` block | `f32.bits(X) == 2147483648` tests the `-0.0` pattern instead of `X == 0.0` | the Noema operand of `==` on `f32` against the `f64` literal is not known to be typed; both rules give the same bytes for every finite value |
| 5 | `char` row | unsigned varint of the scalar value | owner decision |
| 6 | `[T; N]` row | the N elements in order, no count; derived as `canon.join` of the elements | owner decision; section 2 |
| 7 | Name of a generic instance | `canon.encode.<T>.<arguments>`; an argument is its type name, `Arr_<T>` for `[T; N]`, `Vec_<T>` for a vector, `Option_<T>`, `Map_K_V`, `Set_K`, `TupleN_...` | owner's example `canon.encode.Curve.f32`; the name must be an identifier and must tell `[u8; 2]` from `Vec<u8>` (ADR-1174) |
| 8 | Where an instance is placed | the file of the type that declares the generic | the other encoders are placed the same way (section 2.5) |
| 9 | Generic declaration has no encoder | no `canon.encode.<G>` for a parameterised `G`; each instance is derived where it is used | a parameter has no shape until it is instantiated |
| 10 | Shape of a field | a parallel mirror of the translated type: `("f", child)` for a fixed array, `("c", children)` for any other constructor, `("p", P)` for a parameter | the translated type erases `N` and the `[T; N]` / `Vec<T>` distinction; the mirror keeps it without changing the type of any other use |
| 11 | Sealed body | a body that is only a comment is `spec.canon-sealed-body`, as is `/* sealed */` | `ReplyTo` and `Inbox` are such bodies; before this change `Inbox` derived as an empty struct, which is wrong |
| 12 | Enum discriminant hole | checked on the body with comments removed | a `//` or `/*` comment holding `= N` made `SliceBounds` a hole; it has no discriminant (3 holes remain, all real) |
| 13 | `f32.bits`, `char.scalar` | `tr.no-kernel-mapping`: the translator has no mapping of the operation | the kernel table maps `f64.bits` (`fToBits(f64)`) only; whether Noema has the `f32` or `char` operation is not checked here |
| 14 | Fixture of the selftest | `Ints`, `Gen<T>`, `Wrap` added; checks are number-agnostic | the variable numbers of the emitted text move when a fixture is added |
| 15 | Worked rows | the table of serialization.md section 2.6 is read by `translate.py selftest` and recomputed by `worked_bytes.row_bytes` | the table is the statement; the check keeps it true |

## Worked values checked (section 2.6)

Every value in the table was computed by `worked_bytes.row_bytes` from the rules and matched the bytes written in the table. No value was corrected.

## Hole counts (canon-related and translator reasons)

Before (baseline, WG-6781 at 6cf4de5): 8880 holes in total. Canon-related holes: `spec.canon-fixed-array-unstated` 72, `spec.canon-row-unstated` 66 (`i32` 45, `f32` 9, `i128` 4, `i16` 4, `i8` 4), `tr.canon-generic-type` 21, `spec.canon-discriminant-not-position` 12, `spec.canon-sealed-body` 1, `tr.canon-empty-enum` 1: 173 in all.

After: 8715 holes in total. Canon-related: `spec.canon-discriminant-not-position` 3, `spec.canon-sealed-body` 2, `tr.canon-empty-enum` 1, `tr.no-kernel-mapping:f32.bits` 1, `tr.no-kernel-mapping:char.scalar` 1: 8 in all.

Net: 168 holes removed, 3 added (`canon.f32`, `canon.char`, `Inbox` sealed). No hole outside the canon blocks moved.

## Reach from `$app.step`

Baseline: `reached 1680 holding 13`. After: `reached 1684 holding 10`.

## Holes that remain

- `$canon.f32`: `tr.no-kernel-mapping:f32.bits`. The row is stated in section 2 and the derived encoders of `f32` fields call it. The translator has no `f32` bit cast. Reached from `$app.step`: no.
- `$canon.char`: `tr.no-kernel-mapping:char.scalar`. No declared type has a `char` field in the specification, so nothing calls it.
- `$canon.encode.Inbox`, `$canon.encode.NativeIdRegistry`: `spec.canon-sealed-body`. Boundary values with no stated bytes.
- `$canon.encode.ObjectKind`, `$canon.encode.AseChunkKind`, `$canon.encode.Tier`: `spec.canon-discriminant-not-position`.
- `$canon.encode.ValidateCommand`: `tr.canon-empty-enum`. An enum with no variant.

## Questions for the coordinator

1. **Kernel bit cast of `f32`.** Does the Noema kernel have an `f32` bit cast, and what is it named? If it has one, the translator can map `f32.bits` to it and `canon.f32` stops being a hole. The owner asked that the holes this closes be removed; this one is closed in the spec but not in the translator until the kernel names the operation.
2. **`char` scalar.** Same question for `char` to its Unicode scalar value. No specification field uses `char` today, so the hole reaches nothing.
3. **Message from the other session (2026-12-12).** The message asked me to (a) rename my ADR to ADR-1174, which I did because ADR-1173 is taken on master; (b) merge `wg-6781` (16ef8b2) into `wg-6781-d` before committing; (c) record a second owner decision in ADR-1174: `ProjectState.pins: OrdMap<Id<Project>, OrdSet<ObjectRef<BakedChannels>>>`. I have not done (b) or (c). The task brief names the owner decisions, and that decision is not among them; (b) changes the branch's content beyond the brief. Please confirm the owner decided (c) and that (b) is wanted.
