import LeanElab.Index
import LeanElab.Specialize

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
  | "Char" => some (``Char,.char)
  | "ByteArray" => some (``ByteArray,.bytes)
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
structure Scalar where
  ty : Name
  term : Lean.Expr
  decision : Option (Lean.Expr × Lean.Expr) := none
  deriving Inhabited

private def val (ty : Name) (term : Lean.Expr) : Scalar := {ty, term}

/-- The caller supplies the exact Lean type of a local or projection.
Reification accepts only the primitive carriers, never an arbitrary name
whose printed form happens to resemble one of them. -/
def ofTerm (ty : Name) (term : Lean.Expr) : Option Scalar := do
  let (name,_) ← carrier ty.toString
  guard (ty == name)
  return val ty term

private def machineType (x : Scalar) : Option Ty := do
  let (n,t) ← carrier x.ty.toString
  guard (x.ty == n)
  return t

private def asInt (a : Scalar) : Option Scalar := do
  if a.ty == ``Int then return a
  guard (a.ty == ``Nat)
  return val ``Int (mkApp (mkConst ``Int.ofNat) a.term)

def asType (ty : Name) (value : Scalar) : Option Lean.Expr := do
  let value ← if ty == ``Int then asInt value else some value
  guard (value.ty == ty)
  discard <| machineType value
  return value.term

private def unify (a b : Scalar) : Option (Scalar × Scalar) := do
  if a.ty == b.ty then return (a,b)
  return (← asInt a, ← asInt b)

def literal : Lit → Option Scalar
  | .int n => some (if n >= 0 then val ``Nat (mkNatLit n.toNat) else val ``Int (toExpr n))
  | .bool b => some (val ``Bool (toExpr b))
  | .str s => some (val ``String (mkStrLit s))
  | .char c => some (val ``Char (toExpr c))
  | .unit => some (val ``Unit (mkConst ``Unit.unit))
  | .u8 x => some (val ``UInt8 (toExpr x))
  | .u16 x => some (val ``UInt16 (toExpr x))
  | .u32 x => some (val ``UInt32 (toExpr x))
  | .u64 x => some (val ``UInt64 (toExpr x))
  | _ => none

/-- The machine conversion by itself is partial. The exact unsigned
modulus makes it total and agrees with Lean's wrapping `ofNat`. -/
def ofNatMod (w : IntWidth) (a : Scalar) (m : Int) : Option Scalar := do
  let t ← unsigned w
  guard (a.ty == ``Nat && m == (2 ^ w.bits : Int))
  return val t (mkApp (mkConst (.str t "ofNat")) a.term)

private def unary (op : Prim) (a : Scalar) : Option Scalar := do
  match op with
  | .intNeg => return val ``Int (mkApp (mkConst ``Int.neg) (← asInt a).term)
  | .boolNot =>
    let decision := a.decision.map fun (p,d) =>
      (mkApp (mkConst ``Not) p,mkApp2 (mkConst ``instDecidableNot) p d)
    return ⟨``Bool,mkApp (mkConst ``Bool.not) a.term,decision⟩
  | .charToU32 => return val ``UInt32 (mkApp (mkConst ``Char.val) a.term)
  | .bytesLen => return val ``Nat (mkApp (mkConst ``ByteArray.size) a.term)
  | .strLen => return val ``Nat (mkApp (mkConst ``String.length) a.term)
  | .strByteLen => return val ``Nat (mkApp (mkConst ``String.utf8ByteSize) a.term)
  | .strOfInt => return val ``String (mkApp (mkConst (.str a.ty "repr")) a.term)
  | .iToInt w => return val ``Nat (mkApp (mkConst (.str (← unsigned w) "toNat")) a.term)
  | .iUn .not w => return val a.ty (mkApp (mkConst (.str (← unsigned w) "complement")) a.term)
  | .iConv src dst =>
    let t ← unsigned dst
    if src == dst then return a
    return val t (mkApp (mkConst (.str (← unsigned src) ("to" ++ t.toString))) a.term)
  | _ => none

private def compare (op : NumCmp) (a b : Scalar) : Option Scalar := do
  let (a,b) ← unify a b
  let (prop,inst) ← match op with
    | .eq =>
      let dec := if a.ty == ``Char then ``instDecidableEqChar else .str a.ty "decEq"
      some (mkApp3 (mkConst ``Eq [.one]) (mkConst a.ty) a.term b.term,dec)
    | .lt =>
      if a.ty == ``String then
        some (mkApp4 (mkConst ``LT.lt [.zero]) (mkConst ``String) (mkConst ``String.instLT)
          a.term b.term,``String.decidableLT)
      else
        let dec := if a.ty == ``Char then ``Char.instDecidableLt else .str a.ty "decLt"
        some (mkApp2 (mkConst (.str a.ty "lt")) a.term b.term,dec)
    | .le =>
      let dec := if a.ty == ``Char then ``Char.instDecidableLe else .str a.ty "decLe"
      some (mkApp2 (mkConst (.str a.ty "le")) a.term b.term,dec)
    | _ => none
  let dec := mkApp2 (mkConst inst) a.term b.term
  let term := if a.ty == ``Nat then
      mkApp2 (mkConst (match op with | .eq => ``Nat.beq | .le => ``Nat.ble | _ => ``Nat.blt)) a.term b.term
    else mkApp2 (mkConst ``Decidable.decide) prop dec
  return ⟨``Bool,term,some (prop,dec)⟩

private def connective (conjunction : Bool) (a b : Scalar) : Scalar :=
  let name := if conjunction then ``and else ``or
  let decision := do
    let (p,dp) ← a.decision
    let (q,dq) ← b.decision
    let rel := if conjunction then ``And else ``Or
    let proc := if conjunction then ``instDecidableAnd else ``instDecidableOr
    some (mkApp2 (mkConst rel) p q,mkApp4 (mkConst proc) p q dp dq)
  ⟨``Bool,mkApp2 (mkConst name) a.term b.term,decision⟩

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
  | .boolAnd => return connective true a b
  | .boolOr => return connective false a b
  | .strAppend => return call ``String ``String.append
  | .iCmp c w => guard (a.ty == (← unsigned w)); compare c a b
  | .charCmp c => compare c a b
  | .iBin operation w =>
    let t ← unsigned w
    let name ← match operation with
      | .add => some "add" | .sub => some "sub" | .mul => some "mul"
      | .and => some "land" | .or => some "lor" | .xor => some "xor"
      | _ => none
    return call t (.str t name)
  | _ => none

/-- Shared by scalar and structural reflection, including readback.
Check the actual primitive signature before interpreting the operation.
Partial operations are refused here even on apparently benign inputs. -/
def applyPrim (op : Prim) (args : List Scalar) : Option Scalar := do
  let (domains,result) := op.sig
  guard ((← args.mapM machineType) == domains)
  let value ← match args with
    | [a] => unary op a
    | [a,b] => binary op a b
    | _ => none
  guard ((← machineType value) == result)
  return value

abbrev Local := List (Option Scalar)
private def lookup (locals : Local) (i : Nat) : Option Scalar := locals[i]?.join

/-- Recognize the *entire* guarded operation, including the exact operands
and fallback in both branches. Never treat a raw division, remainder,
out-of-range conversion or unchecked shift as a total Lean operator. -/
def guarded (locals : Local) : Expr → Option Scalar
  | .ite (.prim .boolAnd [.prim .intLe [.lit (.int 0),.var 0],
      .prim .boolOr [.prim .intLt [.var 0,.lit (.int 0xd800)],
        .prim .boolAnd [.prim .intLt [.lit (.int 0xdfff),.var 0],.prim .intLt [.var 0,.lit (.int 0x110000)]]]])
      (.prim .charOfU32 [.prim (.iOfInt .u32) [.var 0]]) (.lit (.char fallback)) => do
    -- Every bound and both conversions use the very same untruncated
    -- input. Neither partial primitive is admitted by applyPrim alone.
    guard (fallback == Char.ofNat 0)
    let n ← asType ``Nat (← lookup locals 0)
    return val ``Char (mkApp (mkConst ``Char.ofNat) n)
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
    guard (a.ty == ``Nat || a.ty == ``Int)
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
    let a ← asType t (← lookup locals 1)
    let b ← asType t (← lookup locals 0)
    return val t (mkApp2 (mkConst (.str t name)) a b)
  | _ => none

/-- Noema has a single conditional node. Lean's lazy conjunction and
disjunction, propositional `ite`, and Boolean `cond` have the same branch
semantics on this total grammar, but need not be definitionally equal.
Apply a fixed policy to the whole expression, with no per-node search. -/
private inductive BranchForm where
  | operators | propositions | conditionals
  deriving BEq

private def choose (form : BranchForm) (c t e : Scalar) : Option Scalar := do
  guard (c.ty == ``Bool)
  let (t,e) ← unify t e
  discard <| machineType t
  if form != .conditionals then
    if form == .operators || c.decision.isNone then
      if t.ty == ``Bool && e.term.isConstOf ``Bool.false then return connective true c t
      if t.ty == ``Bool && t.term.isConstOf ``Bool.true then return connective false c e
    if let some (p,dec) := c.decision then
      return val t.ty (mkApp5 (mkConst ``ite [.one]) (mkConst t.ty) p dec t.term e.term)
  return val t.ty (mkApp4 (mkConst ``cond [.one]) (mkConst t.ty) c.term t.term e.term)

def branches (c t e : Scalar) : Option Scalar := choose .operators c t e

/-- A call is accepted only at full saturation. Substitute the reified
arguments into a fresh lexical environment, with an unavailable self slot
for each Noema lambda. Traversal checks every strict argument, even one
the function body ignores. The visit budget bounds expansion of shared
definitions in addition to the path bound and explicit cycle refusal. -/
private partial def reflectTerm (form : BranchForm) (snap : Snapshot) (path : List String) (locals : Local)
    (depth : Nat) (e : Expr) : StateT Nat Option Scalar := do
  let left ← get
  guard (depth > 0 && left > 0)
  set (left - 1)
  let recur := reflectTerm form snap path locals (depth - 1)
  if let some x := guarded locals e then return x
  match e with
  | .var i => liftM (lookup locals i)
  | .lit l => liftM (literal l)
  | .letE x body =>
    let v ← recur x
    reflectTerm form snap path (some v :: locals) (depth - 1) body
  | .ite c t f => liftM (choose form (← recur c) (← recur t) (← recur f))
  | .prim (.iOfInt w) [.prim .intMod [x,.lit (.int m)]] =>
    liftM (ofNatMod w (← recur x) m)
  | .prim (.iBin op w) [x,.prim (.iBin .and maskWidth) [y,.lit mask]] =>
    let a ← recur x
    let b ← recur y
    let t ← liftM (unsigned w)
    if op == .shl || op == .shr then
      guard (a.ty == t && b.ty == t && w == maskWidth && mask == w.lit (w.bits - 1))
      let name := if op == .shl then "shiftLeft" else "shiftRight"
      return val t (mkApp2 (mkConst (.str t name)) a.term b.term)
    let rhs ← liftM (applyPrim (.iBin .and maskWidth) [b, ← liftM (literal mask)])
    liftM (applyPrim (.iBin op w) [a,rhs])
  | .prim op [a] => liftM (applyPrim op [← recur a])
  | .prim op [a,b] => liftM (applyPrim op [← recur a,← recur b])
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
    reflectTerm form snap (id :: path) inner (depth - 1) body
  | _ => failure

private def direct (form : BranchForm) (d : DefDecl) (domains : List String) (result : String) (snap : Snapshot) :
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
  let answer ← (reflectTerm form snap [] locals 128 body).run' 4096
  let mut term ← asType expected answer
  for n in binders do term := Lean.mkLambda `x .default (mkConst n) term
  return term

private def reify (form : BranchForm) (d : DefDecl) (domains : List String) (result : String)
    (snap : Snapshot) : Option Lean.Expr := do
  if let some term := direct form d domains result snap then return term
  let body ← Specialize.specializeBody snap.toProgram d.body
  direct form {d with body} domains result snap

def needsSpecialization (d : DefDecl) (domains : List String) (result : String) (snap : Snapshot) :=
  (direct .operators d domains result snap).isNone

/-- Independent readback accepts the same closed, total grammar. Branch
forms change only the spelling of a term after both arms have succeeded. -/
def reflectBody := reify .operators

/-- Try a bounded set of spellings of Lean's primitive control forms.
The exact compiler type and body are used only in these final kernel checks.
Every part of each candidate is reconstructed from the checked Noema program. -/
def checkedBody (env : Lean.Environment) (d : Lean.DefinitionVal) (body : DefDecl)
    (dom : List String) (result : String) (snap : Snapshot) : Bool := Id.run do
  unless d.safety == .safe && d.levelParams.isEmpty do return false
  let mut tried := #[]
  for form in [BranchForm.operators,.propositions,.conditionals] do
    let some term := reify form body dom result snap | return false
    if tried.contains term then continue
    tried := tried.push term
    let .ok ty := Lean.Kernel.check env {} term | continue
    if Lean.Kernel.isDefEqGuarded env {} ty d.type &&
        Lean.Kernel.isDefEqGuarded env {} term d.value then return true
  return false

end LeanElab.Symbolic
