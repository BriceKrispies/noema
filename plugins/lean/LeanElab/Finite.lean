import LeanElab.Index
import Noema.Graph.DataEval

/-! Executable results are scoped to a source module. The Noema program and
the complete table of calls are persisted together. Recheck the program and
evaluate it on readback, independently of the compiler process. -/
namespace LeanElab.Finite
open Noema Noema.Layer1
open Noema.Json (J)

def callTy := "lean.checked.ScalarCall"
def tableTy := "lean.checked.ScalarDefinition"
def symbolicTy := "lean.checked.ScalarBody"
def dataTy := "lean.checked.ClosedData"
def types : List (ObjId × SemObject) :=
  [(callTy,.type ⟨0,[⟨"Call",[SourceSeq.ty .str,.str]⟩]⟩),
   (dataTy,.type ⟨0,[⟨"Result",[.str,.str,.str,.bytes]⟩]⟩),
   (symbolicTy,.type ⟨0,[⟨"Body",[.str,.str,SourceSeq.ty .str,.str]⟩]⟩),
   (tableTy,.type ⟨0,[⟨"Definition",[.str,.str,SourceSeq.ty .str,SourceSeq.ty (.adt callTy [])]⟩]⟩)]

/-- A compact domain descriptor determines every input, including the
singleton domain of a closed value. Do not sample larger domains. -/
def inputs (domains : List String) : Except String (List (List Lit)) := do
  let mut cases := [[]]
  for d in domains.reverse do
    let values ← match d with
    | "Bool" => pure [Lit.bool false,.bool true]
    | "Unit" => pure [Lit.unit]
    | _ => throw "unknown finite input domain"
    cases := values.flatMap fun v => cases.map (v :: ·)
    if cases.length > 64 then throw "scalar input limit exceeded"
  return cases

private def strings (v : DataVal) : Except String (List String) := do
  let some fields := SourceSeq.unpack v | throw "invalid scalar sequence"
  fields.mapM fun f => do
    let .lit (.str s) := f | throw "invalid scalar field"
    return s

/-- Reconstruct a closed Lean lambda from the actual translated Noema
program. The deliberately small grammar is pure and total. A Nat argument
is represented by a nonnegative integer. Addition and multiplication keep
that invariant. In particular Int subtraction cannot stand for Nat.sub.
No self references, effects, unchecked primitives, calls or recursion. -/
private def carrier : String → Option (Lean.Name × Ty)
  | "Nat" => some (``Nat,.int)
  | "Int" => some (``Int,.int)
  | "String" => some (``String,.str)
  | "Bool" => some (``Bool,.bool)
  | "Unit" => some (``Unit,.unit)
  | _ => none

open Lean in
private partial def reflectTerm (args : List String) (result : String) (e : Noema.Expr) :
    Option Lean.Expr := do
  match e with
  | .var i =>
    guard (i % 2 == 0 && args[i / 2]? == some result)
    return mkBVar (i / 2)
  | .lit (.int n) =>
    if result == "Nat" && n >= 0 then return mkNatLit n.toNat
    guard (result == "Int")
    return toExpr n
  | .lit (.bool b) => guard (result == "Bool"); return toExpr b
  | .lit (.str s) => guard (result == "String"); return mkStrLit s
  | .lit .unit => guard (result == "Unit"); return mkConst ``Unit.unit
  | .prim op [a,b] =>
    let n ← match op,result with
      | .intAdd,"Nat" => some ``Nat.add
      | .intMul,"Nat" => some ``Nat.mul
      | .intAdd,"Int" => some ``Int.add
      | .intMul,"Int" => some ``Int.mul
      | .intSub,"Int" => some ``Int.sub
      | .strAppend,"String" => some ``String.append
      | _,_ => none
    return mkApp2 (mkConst n) (← reflectTerm args result a) (← reflectTerm args result b)
  | .prim .boolNot [a] =>
    guard (result == "Bool")
    return mkApp (mkConst ``Bool.not) (← reflectTerm args result a)
  | .prim .intNeg [a] =>
    guard (result == "Int")
    return mkApp (mkConst ``Int.neg) (← reflectTerm args result a)
  | _ => none

def reflectBody (d : DefDecl) (domains : List String) (result : String) : Option Lean.Expr := do
  guard (d.params == 0)
  let mut body := d.body
  let mut binders := []
  for arg in domains do
    let .fn ty [] _ b := body | none
    let (n,t) ← carrier arg
    guard (ty == t)
    binders := n :: binders
    body := b
  let mut term ← reflectTerm domains.reverse result body
  for n in binders do term := Lean.mkLambda `x .default (Lean.mkConst n) term
  return term

/-- The singleton input domain of a closed definition. Require a completely
first-order result, checked against the actual Noema type of the definition. -/
def dataResult (snap : Snapshot) (id : String) : Option DataVal := do
  let some (.defn d) := snap.get? id | none
  guard (d.params == 0 && (d.ty matches .adt ..))
  let prog := snap.toProgram
  let .value v := (Noema.run prog 20000 (Config.start (.ref id []))).1 | none
  let data ← DataVal.ofValue? v
  guard (DataVal.check prog d.ty data)
  return data

def replay (snap : Snapshot) (value : DataVal) : Except String J := do
  let .con ty 0 [.lit (.str name),.lit (.str id),dom,checks] := value | throw "invalid scalar table"
  if ty == dataTy then
    let .lit (.str digest) := dom | throw "missing closed program digest"
    let .lit (.bytes expected) := checks | throw "invalid closed data result"
    let some (.defn d) := snap.get? id | throw "missing closed definition"
    let some actual := dataResult snap id | throw "closed definition did not return typed data"
    unless (Hash.contentIdOfBA (.defn d)).hex == digest && Fast.encodeDataBA actual == expected do
      throw "closed definition or its evaluated data changed"
    return .obj [("name",.str name),("id",.str id),("agreement",.str "closedKernelDefEq"),
      ("returns",Api.encTy d.ty),("calls",.arr [.obj [("args",.arr []),("result",Api.encValue actual.toValue)]])]
  if ty == symbolicTy then
    let result :: domains ← strings dom | throw "missing symbolic signature"
    let some (.defn d) := snap.get? id | throw "missing symbolic definition"
    let .lit (.str digest) := checks | throw "missing symbolic digest"
    unless (Hash.contentIdOfBA (.defn d)).hex == digest && (reflectBody d domains result).isSome do
      throw "symbolic lowering differs from checked body"
    return .obj [("name",.str name),("id",.str id),("calls",.arr []),
      ("domains", .arr (domains.map J.str)), ("returns", .str result), ("agreement",.str "kernelDefEq")]
  unless ty == tableTy do throw "unknown agreement type"
  let cases ← inputs (← strings dom)
  let some rows := SourceSeq.unpack checks | throw "invalid scalar calls"
  unless cases.length == rows.length do throw "incomplete scalar calls"
  let prog := snap.toProgram
  let mut checked := #[]
  for args in cases, row in rows do
    let .con _ 0 [xs,.lit (.str expected)] := row | throw "invalid scalar call"
    let lits := args.map Api.encLit
    unless (← strings xs) == lits.map J.render do throw "scalar input changed"
    let call := args.foldl (fun f a => Expr.app f (.lit a)) (.ref id [])
    let .value (.lit result) := (Noema.run prog 20000 (Config.start call)).1
      | throw s!"failed to evaluate {name}"
    unless (Api.encLit result).render == expected do throw s!"scalar agreement changed for {name}"
    checked := checked.push (J.obj [("args",.arr lits),("result",Api.encLit result)])
  return .obj [("name",.str name),("id",.str id),("calls",.arr checked.toList),("agreement",.str "exhaustive")]

def tableKey (table : DataVal) := "lean.calls:" ++ Hash.sha256HexBA (Fast.encodeDataBA table)

def tableObject (v : DataVal) : SemObject :=
  let ty := match v with | .con t _ _ => t | _ => tableTy
  .value ⟨.adt ty [],v⟩

def program (row : DataVal) : Except String (DataVal × List (ObjId × SemObject)) := do
  let .con "Program" 0 [table,objs] := row | throw "invalid scalar program"
  let some items := SourceSeq.unpack objs | throw "invalid scalar objects"
  let objects ← items.mapM fun item => do
    let .con "Object" 0 [.lit (.str id),.lit (.bytes b)] := item | throw "invalid scalar definition"
    let some o := Fast.decodeCanonicalBA b | throw "noncanonical scalar object"
    return (id,o)
  return (table,objects)

def unpack (data : DataVal) : Except String (List (ObjId × SemObject)) := do
  let some rows := SourceSeq.unpack data | throw "invalid executable manifest"
  let mut seen : Std.HashMap ObjId SemObject := {}
  let mut out := #[]
  for row in rows do
    let (table,objects) ← program row
    let snap := Snapshot.ofList objects
    if let .error _ := Check.checkSnapshot snap then throw "invalid executable translation"
    discard <| replay snap table
    let key := tableKey table
    -- Multiple checked definitions can share imported values and types.
    -- Conflicting translations of the same member invalidate the module.
    for (id,obj) in objects do
      if let some prev := seen[id]? then
        unless Fast.encObjectBA prev == Fast.encObjectBA obj do throw "conflicting executable members"
      else
        seen := seen.insert id obj
        out := out.push (id,obj)
    out := out.push (key,tableObject table)
  return if out.isEmpty then [] else types ++ out.toList

end LeanElab.Finite
