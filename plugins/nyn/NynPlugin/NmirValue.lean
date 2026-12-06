/-!
# `NynPlugin.NV`: NMIR v2 as a Noema value (plugin, source side)

The type of the NMIR value object (WG-6234): the committed input of the C emitter.  It is NMIR v2's own
content, field for field (`NynPlugin.NMIR`, nyn's `docs/nmir.md`), with two representation changes that a value
object needs and no decision in either:

* every `Array` is a `List` (a value object holds first-order data: literals and constructor trees);
* a byte string (`Static.bytes`) is a `List Nat` of byte values and an `i128` immediate is a `Nat` below `2^128`.

Every descriptor is structured (NMIR v2 has no `Debug` text).  The importer (`NoemaShell`-side data import,
`plugins/nyn/CEmitProbe.lean`) only re-shapes the decoded file into this type: it looks nothing up, parses nothing
and chooses nothing.  The adapter that turns this value into `NynPlugin.Fn` (`NynPlugin.Adapt`) is a Noema
definition.

Not carried, because the C emitter reads none of it and nothing in it is a descriptor of code: the debug section
(spans, inline sites, variable tables), the source-file table, the optimisation contract, per-function target
descriptions, blobs, kernels and the external-symbol list.  `docs/design/c-emitter.md` section 11 lists them.
-/
namespace NynPlugin.NV

/-- `value_class`, width, `passing`, optional `lane_shape`: one row of the representation table. -/
structure ReprRow where
  klass : Nat
  bits : Nat
  passing : Nat
  lane : Option Nat

structure Returns where
  kind : Nat
  repr : Nat
  boundary : Option Nat

structure Tail where
  positions : Nat
  aggregateBytes : Nat

structure Param where
  repr : Nat
  register : Nat
  home : Option Nat
  sharesResult : Bool

structure Sig where
  convention : Nat
  parameters : List Nat
  returns : Returns
  variadicFrom : Option Nat
  tailReserve : Tail

structure Symbol where
  name : String
  kind : Nat
  provenance : Nat
  trap : Nat
  returns : Nat
  sharesMemory : Bool
  data : Option Nat

structure Static where
  bytes : List Nat
  align : Nat
  mutability : Nat
  pointers : List (Nat × Nat)

structure StackObj where
  size : Nat
  align : Nat
  addressTaken : Bool

structure Inst where
  op : Nat
  dest : Option Nat
  operands : List (Option Nat)
  immediate : Nat
  access : Option Nat
  symbol : Option Nat
  stack : Option Nat
  signature : Option Nat
  arguments : List Nat
  aux : Nat

structure Case where
  value : Nat
  target : Nat
  arguments : List Nat

structure Term where
  position : Nat
  kind : Nat
  condition : Option Nat
  value : Option Nat
  targets : List (Option Nat)
  targetArguments : List (List Nat)
  default : Option Nat
  defaultArguments : List Nat
  cases : List Case
  aux : Nat

structure Block where
  parameters : List Nat
  start : Nat
  count : Nat
  terminatorStart : Nat
  terminatorCount : Nat

structure Function where
  symbol : String
  flags : Nat
  returns : Returns
  tailReserve : Tail
  parameters : List Param
  symbols : List Symbol
  statics : List Static
  registers : List Nat
  stack : List StackObj
  signatures : List Sig
  instructions : List Inst
  entry : Nat
  blocks : List Block
  terminators : List Term

structure Module where
  producer : String
  vocabulary : List (String × List String)
  reprs : List ReprRow
  functions : List Function

end NynPlugin.NV
