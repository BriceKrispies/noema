import Noema.Graph.DataVal
/-!
# Walking the index positions of the MIR model's values (WG-6446)

The NMRX model (`RustMir.Store`) writes every record as a `DataVal` whose table indices (strings, spans, defs, types,
consts, allocs) are plain integers.  `ctorSpecs` says which arguments of a constructor are indices, and of which
table.  `walk` rewrites those indices through a function, in the order the exporter interned them (pre-order, left to
right), so the same walker serves both directions: the crate's table indices to an item's own numbering, and back.
-/
namespace RustGraph
open Noema

/-- The tables an index can point into.  `itemSpan` is the item's own span: it leaves the record (the item's
location is its own object, `Loc`), and returns when the record is written back. -/
inductive IxK where
  | kStr | kSpan | kItemSpan | kDef | kTy | kConst | kAlloc
  deriving BEq, Repr, Inhabited

/-- What the walker does with an argument. -/
inductive Spec where
  | node
  | ix (k : IxK)
  | lst (s : Spec)
  | opt (s : Spec)
  | pair (a b : Spec)
  deriving Inhabited

open IxK Spec

/-- The specifications of the arguments of constructor `k` of the model type `t` (a full type id, `rust.mir.Ty`);
arguments past the list, and every constructor not listed, are plain nodes. -/
def ctorSpecs (t : String) (k : Nat) : List Spec :=
  match t with
  | "rust.mir.List" | "rust.mir.Place" | "rust.mir.Operand" | "rust.mir.Option" | "rust.mir.Pair" => []
  | "rust.mir.Stmt" => [ix kSpan]
  | "rust.mir.Terminator" => [ix kSpan]
  | "rust.mir.Ty" =>
    match k with
    | 5 | 13 | 17 | 18 | 19 | 20 => [ix kDef]
    | 6 => [ix kDef]
    | 8 => [ix kTy, ix kConst]
    | 9 | 10 => [ix kTy]
    | 11 | 12 => [node, ix kTy]
    | 14 => [node, node, ix kStr, lst (ix kTy)]
    | 22 => [lst (ix kTy)]
    | 23 => [node, ix kDef]
    | 24 => [node, ix kStr]
    | _ => []
  | "rust.mir.GArg" => match k with | 1 => [ix kTy] | 2 => [ix kConst] | _ => []
  | "rust.mir.Term" => match k with | 0 => [ix kTy] | 1 => [ix kConst] | _ => []
  | "rust.mir.Span" => [ix kStr]
  | "rust.mir.DynPred" => [ix kDef]
  | "rust.mir.ValTree" => match k with | 1 => [lst (ix kConst)] | _ => []
  | "rust.mir.Const" =>
    match k with
    | 0 => [ix kTy]
    | 1 => [node, ix kStr]
    | 2 => [ix kDef]
    | _ => []
  | "rust.mir.Alloc" =>
    match k with
    | 0 => [node, node, node, node, lst (pair node (ix kAlloc))]
    | 1 | 2 => [ix kDef]
    | 3 => [ix kTy]
    | _ => []
  | "rust.mir.Param" => [node, node, ix kStr]
  | "rust.mir.Pred" =>
    match k with
    | 0 => [node, ix kDef]
    | 1 => [ix kDef]
    | 3 => [ix kTy]
    | _ => []
  | "rust.mir.Field" => [ix kStr, node, ix kTy]
  | "rust.mir.Variant" => [ix kStr]
  | "rust.mir.AdtDef" => [ix kDef, node, node, node, ix kItemSpan]
  | "rust.mir.TraitRef" => [ix kDef]
  | "rust.mir.ImplItem" => [ix kDef, opt (ix kDef), opt (ix kTy)]
  | "rust.mir.ImplDef" => [ix kDef, node, ix kTy]
  | "rust.mir.TraitItem" => [ix kDef]
  | "rust.mir.TraitDef" => [ix kDef]
  | "rust.mir.Proj" =>
    match k with
    | 1 => [node, ix kTy]
    | 6 | 7 => [ix kTy]
    | _ => []
  | "rust.mir.ConstValue" => match k with | 1 | 3 | 4 => [ix kAlloc] | _ => []
  | "rust.mir.Constant" =>
    match k with
    | 0 => [ix kTy, ix kConst]
    | 1 => [ix kTy, ix kDef]
    | 2 => [ix kTy]
    | _ => []
  | "rust.mir.AggKind" =>
    match k with
    | 0 | 6 => [ix kTy]
    | 2 | 3 | 4 | 5 => [ix kDef]
    | _ => []
  | "rust.mir.Rvalue" =>
    match k with
    | 1 => [node, ix kConst]
    | 3 => [ix kDef]
    | 5 => [node, node, ix kTy]
    | 11 => [node, ix kTy]
    | _ => []
  | "rust.mir.Resolution" =>
    match k with
    | 1 | 2 | 3 | 4 => [ix kDef]
    | 5 => [node, ix kDef]
    | _ => []
  | "rust.mir.Sig" => [node, node, ix kStr, lst (ix kTy)]
  | "rust.mir.Local" => [ix kTy, node, ix kSpan]
  | "rust.mir.DebugInfo" => [ix kStr, ix kSpan]
  | "rust.mir.Body" => [ix kDef, node, node, node, ix kItemSpan]
  | "rust.mir.PromotedBody" => [ix kDef]
  | "rust.mir.CalleeDef" => [ix kDef]
  | "rust.mir.InstanceBody" => [ix kDef, node, node, ix kSpan]
  | "rust.mir.AdtProj" => [ix kTy, lst (ix kTy)]
  | _ => []

mutual
/-- Rewrite every index of `d` (read as `sp`) through `f`, left to right.  `fuel` is only a bound: a value is
never deeper than its size. -/
@[specialize] def walk {m : Type → Type} [Monad m] (f : IxK → Nat → m Nat) :
    Nat → Spec → DataVal → m DataVal
  | 0, _, d => pure d
  | fuel + 1, sp, d =>
    match sp, d with
    | .ix k, .lit (.int i) => do
        let n ← f k i.toNat
        pure (.lit (.int (Int.ofNat n)))
    | .lst s, .con t 1 [x, rest] => do
        let x' ← walk f fuel s x
        let r' ← walk f fuel (.lst s) rest
        pure (.con t 1 [x', r'])
    | .opt s, .con t 1 [x] => do
        let x' ← walk f fuel s x
        pure (.con t 1 [x'])
    | .pair a b, .con t k [x, y] => do
        let x' ← walk f fuel a x
        let y' ← walk f fuel b y
        pure (.con t k [x', y'])
    | .node, .con t k args => do
        let args' ← walkArgs f fuel (ctorSpecs t k) args
        pure (.con t k args')
    | _, _ => pure d

@[specialize] def walkArgs {m : Type → Type} [Monad m] (f : IxK → Nat → m Nat) :
    Nat → List Spec → List DataVal → m (List DataVal)
  | 0, _, args => pure args
  | _, _, [] => pure []
  | fuel + 1, specs, a :: rest => do
      let (s, ss) := match specs with
        | [] => (Spec.node, [])
        | s :: ss => (s, ss)
      let a' ← walk f fuel s a
      let r' ← walkArgs f fuel ss rest
      pure (a' :: r')
end

end RustGraph
