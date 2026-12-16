import LeanElab.Index

/-! Reify a checked Noema scalar program as a Lean lambda. This is an
inverse of a *subset* of the lowering in Noema.Ingest.IR. A successful
reification still needs Lean kernel type checking and definitional equality
against the actual source definition in the catalog worker. -/
namespace LeanElab.Symbolic
open Noema
open Lean (mkConst mkApp mkApp2 mkApp3 mkApp4 mkApp5 mkBVar mkNatLit mkStrLit toExpr Name)

def carrier : String → Option (Name × Ty)
  | "Nat" => some (``Nat,.int)
  | "Int" => some (``Int,.int)
  | "String" => some (``String,.str)
  | "Bool" => some (``Bool,.bool)
  | "Unit" => some (``Unit,.unit)
  | "UInt8" => some (``UInt8,.u8)
  | "UInt16" => some (``UInt16,.u16)
  | "UInt32" => some (``UInt32,.u32)
  | "UInt64" => some (``UInt64,.u64)
  | _ => none

private def unsigned : IntWidth → Option Name
  | .u8 => some ``UInt8
  | .u16 => some ``UInt16
  | .u32 => some ``UInt32
  | .u64 => some ``UInt64
  | _ => none

/-- `Nat` means the integer is known nonnegative. Only one coercion
preserves the represented value for every possible argument. -/
private structure Scalar where
  ty : Name
  term : Lean.Expr
  decision : Option (Lean.Expr × Lean.Expr) := none
  deriving Inhabited

private def val (ty : Name) (term : Lean.Expr) : Scalar := {ty, term}

private def asInt (a : Scalar) : Option Scalar := do
  if a.ty == ``Int then return a
  guard (a.ty == ``Nat)
  return val ``Int (mkApp (mkConst ``Int.ofNat) a.term)

private def unify (a b : Scalar) : Option (Scalar × Scalar) := do
  if a.ty == b.ty then return (a,b)
  return (← asInt a, ← asInt b)

private def literal : Lit → Option Scalar
  | .int n => some (if n >= 0 then val ``Nat (mkNatLit n.toNat) else val ``Int (toExpr n))
  | .bool b => some (val ``Bool (toExpr b))
  | .str s => some (val ``String (mkStrLit s))
  | .unit => some (val ``Unit (mkConst ``Unit.unit))
  | .u8 x => some (val ``UInt8 (toExpr x))
  | .u16 x => some (val ``UInt16 (toExpr x))
  | .u32 x => some (val ``UInt32 (toExpr x))
  | .u64 x => some (val ``UInt64 (toExpr x))
  | _ => none

private def unary (op : Prim) (a : Scalar) : Option Scalar := do
  match op with
  | .intNeg => return val ``Int (mkApp (mkConst ``Int.neg) (← asInt a).term)
  | .boolNot => return val ``Bool (mkApp (mkConst ``Bool.not) a.term)
  | .strLen => return val ``Nat (mkApp (mkConst ``String.length) a.term)
  | .strByteLen => return val ``Nat (mkApp (mkConst ``String.utf8ByteSize) a.term)
  | .strOfInt => return val ``String (mkApp (mkConst (.str a.ty "repr")) a.term)
  | .iToInt w => return val ``Nat (mkApp (mkConst (.str (← unsigned w) "toNat")) a.term)
  | .iUn .not w => return val a.ty (mkApp (mkConst (.str (← unsigned w) "complement")) a.term)
  | .iConv src dst =>
    let t ← unsigned dst
    return val t (mkApp (mkConst (.str (← unsigned src) ("to" ++ t.toString))) a.term)
  | _ => none

private def compare (op : NumCmp) (a b : Scalar) : Option Scalar := do
  let (a,b) ← unify a b
  let (prop,inst) ← match op with
    | .eq => some (mkApp3 (mkConst ``Eq [.one]) (mkConst a.ty) a.term b.term,"decEq")
    | .lt => some (mkApp2 (mkConst (.str a.ty "lt")) a.term b.term,"decLt")
    | .le => some (mkApp2 (mkConst (.str a.ty "le")) a.term b.term,"decLe")
    | _ => none
  let dec := mkApp2 (mkConst (.str a.ty inst)) a.term b.term
  let term := if a.ty == ``Nat then
      mkApp2 (mkConst (match op with | .eq => ``Nat.beq | .le => ``Nat.ble | _ => ``Nat.blt)) a.term b.term
    else mkApp2 (mkConst ``Decidable.decide) prop dec
  return ⟨``Bool,term,some (prop,dec)⟩

private def binary (op : Prim) (a b : Scalar) : Option Scalar := do
  let (a,b) ← unify a b
  let call := fun t f => val t (mkApp2 (mkConst f) a.term b.term)
  match op with
  | .intAdd => return call a.ty (.str a.ty "add")
  | .intMul => return call a.ty (.str a.ty "mul")
  | .intSub => return val ``Int (mkApp2 (mkConst ``Int.sub) (← asInt a).term (← asInt b).term)
  | .intEq | .strEq | .boolEq => compare .eq a b
  | .intLt | .strLt => compare .lt a b
  | .intLe => compare .le a b
  | .boolAnd => return call ``Bool ``and
  | .boolOr => return call ``Bool ``or
  | .strAppend => return call ``String ``String.append
  | .iCmp c w => guard (a.ty == (← unsigned w)); compare c a b
  | .iBin operation w =>
    let t ← unsigned w
    let name ← match operation with
      | .add => some "add" | .sub => some "sub" | .mul => some "mul"
      | .and => some "land" | .or => some "lor" | .xor => some "xor"
      | _ => none
    return call t (.str t name)
  | _ => none

private abbrev Local := List (Option Scalar)
private def lookup (locals : Local) (i : Nat) : Option Scalar := locals[i]?.join

/-- Recognize the *entire* guarded operation, including the exact operands
and fallback in both branches. Never treat a raw division, remainder,
out-of-range conversion or unchecked shift as a total Lean operator. -/
private def guarded (locals : Local) : Expr → Option Scalar
  | .ite (.prim .intLe [.var 1,.var 0]) (.lit (.int 0)) (.prim .intSub [.var 1,.var 0]) => do
    let a ← lookup locals 1
    let b ← lookup locals 0
    guard (a.ty == ``Nat && b.ty == ``Nat)
    return val ``Nat (mkApp2 (mkConst ``Nat.sub) a.term b.term)
  | .ite (.prim .intLe [.var 0,.lit (.int 0)]) (.lit (.int 0))
      (.prim .intSub [.var 0,.lit (.int 1)]) => do
    let a ← lookup locals 0
    guard (a.ty == ``Nat)
    return val ``Nat (mkApp (mkConst ``Nat.pred) a.term)
  | .ite (.prim .intLt [.var 0,.lit (.int 0)]) x (.var 0) => do
    let a ← asInt (← lookup locals 0)
    let f ← match x with
      | .lit (.int 0) => some ``Int.toNat
      | .prim .intNeg [.var 0] => some ``Int.natAbs
      | _ => none
    return val ``Nat (mkApp (mkConst f) a.term)
  | .ite (.prim .intEq [.var 0,.lit (.int 0)]) fallback (.prim op [.var 1,.var 0]) => do
    let (a,b) ← unify (← lookup locals 1) (← lookup locals 0)
    let f ← match op,fallback with
      | .intDiv,.lit (.int 0) => some (if a.ty == ``Nat then ``Nat.div else ``Int.ediv)
      | .intMod,.var 1 => some (if a.ty == ``Nat then ``Nat.mod else ``Int.emod)
      | _,_ => none
    return val a.ty (mkApp2 (mkConst f) a.term b.term)
  | .ite (.prim (.iCmp .eq w) [.var 0,.lit z]) fallback (.prim (.iBin op w') [.var 1,.var 0]) => do
    let t ← unsigned w
    guard (w == w' && z == w.lit 0)
    let name ← match op,fallback with
      | .div,.lit z' => if z' == z then some "div" else none
      | .rem,.var 1 => some "mod"
      | _,_ => none
    return val t (mkApp2 (mkConst (.str t name)) (← lookup locals 1).term (← lookup locals 0).term)
  | _ => none

private def branches (c t e : Scalar) : Option Scalar := do
  guard (c.ty == ``Bool)
  let (t,e) ← unify t e
  if let some (p,dec) := c.decision then
    return val t.ty (mkApp5 (mkConst ``ite [.one]) (mkConst t.ty) p dec t.term e.term)
  if e.term.isConstOf ``Bool.false then return val ``Bool (mkApp2 (mkConst ``and) c.term t.term)
  if t.term.isConstOf ``Bool.true then return val ``Bool (mkApp2 (mkConst ``or) c.term e.term)
  return val t.ty (mkApp4 (mkConst ``cond [.one]) (mkConst t.ty) c.term t.term e.term)

/-- A call is accepted only at full saturation. Substitute the reified
arguments into a fresh lexical environment, with an unavailable self slot
for each Noema lambda. Traversal checks every strict argument, even one
the function body ignores. The visit budget bounds expansion of shared
definitions in addition to the path bound and explicit cycle refusal. -/
private partial def reflectTerm (snap : Snapshot) (path : List String) (locals : Local)
    (depth : Nat) (e : Expr) : StateT Nat Option Scalar := do
  let left ← get
  guard (depth > 0 && left > 0)
  set (left - 1)
  let recur := reflectTerm snap path locals (depth - 1)
  if let some x := guarded locals e then return x
  match e with
  | .var i => liftM (lookup locals i)
  | .lit l => liftM (literal l)
  | .letE x body =>
    let v ← recur x
    reflectTerm snap path (some v :: locals) (depth - 1) body
  | .ite c t f => liftM (branches (← recur c) (← recur t) (← recur f))
  | .prim (.iOfInt w) [.prim .intMod [x,.lit (.int m)]] =>
    let a ← recur x
    let t ← liftM (unsigned w)
    guard (a.ty == ``Nat && m == (2 ^ w.bits : Int))
    return val t (mkApp (mkConst (.str t "ofNat")) a.term)
  | .prim (.iBin op w) [x,.prim (.iBin .and maskWidth) [y,.lit mask]] =>
    let a ← recur x
    let b ← recur y
    let t ← liftM (unsigned w)
    if op == .shl || op == .shr then
      guard (w == maskWidth && mask == w.lit (w.bits - 1))
      let name := if op == .shl then "shiftLeft" else "shiftRight"
      return val t (mkApp2 (mkConst (.str t name)) a.term b.term)
    let rhs ← liftM (binary (.iBin .and maskWidth) b (← liftM (literal mask)))
    liftM (binary (.iBin op w) a rhs)
  | .prim op [a] => liftM (unary op (← recur a))
  | .prim op [a,b] => liftM (binary op (← recur a) (← recur b))
  | .app .. | .ref .. =>
    let mut f := e
    let mut args := []
    for _ in [:7] do
      let .app g a := f | break
      f := g
      args := a :: args
    let .ref id [] := f | failure
    guard (!path.contains id)
    let some (.defn d) := snap.get? id | failure
    guard (d.params == 0)
    let mut inner : Local := []
    let mut body := d.body
    for a in args do
      let .fn dom [] _ next := body | failure
      let arg ← recur a
      let some (_,ty) := carrier arg.ty.toString | failure
      guard (dom == ty)
      inner := some arg :: none :: inner
      body := next
    reflectTerm snap (id :: path) inner (depth - 1) body
  | _ => failure

def reflectBody (d : DefDecl) (domains : List String) (result : String) (snap : Snapshot) :
    Option Lean.Expr := do
  guard (d.params == 0 && domains.length <= 7)
  let mut body := d.body
  let mut binders := []
  let mut locals : Local := []
  for arg in domains, i in [:domains.length] do
    let .fn ty [] _ b := body | none
    let (n,t) ← carrier arg
    guard (ty == t)
    binders := n :: binders
    locals := some (val n (mkBVar (domains.length - 1 - i))) :: none :: locals
    body := b
  let (expected,_) ← carrier result
  let answer ← (reflectTerm snap [] locals 128 body).run' 4096
  let answer ← if expected == ``Int then asInt answer else some answer
  guard (answer.ty == expected)
  let mut term := answer.term
  for n in binders do term := Lean.mkLambda `x .default (mkConst n) term
  return term

end LeanElab.Symbolic
