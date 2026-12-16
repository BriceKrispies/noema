import LeanElab.BoundedEval
import LeanElab.Index
import Noema.Graph.DataEval
import Std.Data.HashSet

/-! Exhaustive executable agreement for finite Lean enumerations. The
checked Noema signature, including its referenced constructor declarations,
determines the entire product. Receipts cannot select a smaller domain. -/
namespace LeanElab.Enumerated
open Noema Noema.Layer1
open Noema.Json (J)

private def callTy := "lean.checked.EnumeratedCall"
def tableTy := "lean.checked.EnumeratedDefinition"
def types : List (ObjId × SemObject) :=
  [(callTy,.type ⟨0,[⟨"Call",[SourceSeq.ty .bytes,.bytes]⟩]⟩),
   (tableTy,.type ⟨0,[⟨"Definition",[.str,.str,.str,SourceSeq.ty (.adt callTy [])]⟩]⟩)]

def maxCases := 64
def maxArity := 8
def maxMembers := 128
def maxResultBytes := 65536
def maxDomainDepth := 32
def maxDomainNodes := 1024

structure Plan where
  program : Snapshot
  id : String
  digest : String
  domains : List Ty
  result : Ty
  cases : List (List DataVal)

/-- Slice by actual references so replay from a whole repository and replay
from an exported program check precisely the same definitions and types. -/
private def closure (snap : Snapshot) (id : String) : Except String Snapshot := do
  let mut pending := [id]
  let mut seen : Std.HashSet String := {id}
  let mut entries := #[]
  for _ in [:maxMembers] do
    let k :: ks := pending | break
    pending := ks
    let some obj := snap.get? k | throw s!"missing enumerated program member {k}"
    unless (obj matches .type _ | .defn _) do throw "unexpected enumerated program member"
    entries := entries.push (k,obj)
    for dep in obj.deps do
      unless seen.contains dep do
        if seen.size >= maxMembers then throw "enumerated program exceeds member limit"
        pending := dep :: pending
        seen := seen.insert dep
  unless pending.isEmpty do throw "incomplete enumerated program"
  let program := Snapshot.ofList entries.toList
  if let .error _ := Check.checkSnapshot program then throw "ill-typed enumerated program"
  -- Type substitution maps an out-of-range variable to Unit. Require the
  -- original type schemes to be well formed before instantiating anything.
  unless (Check.wfSnapshot program).isEmpty do throw "malformed enumerated type or annotation"
  return program

/-- Eliminate nonrecursive types in dependency order. Inspect the generic
declarations, so Option (Option Bool) is allowed, but a recursive field
with changing arguments cannot unroll until the budget is exhausted. -/
private def acyclic (snap : Snapshot) (domains : List Ty) : Bool := Id.run do
  let required := Ty.refsList domains
  let types := snap.entries.filter (fun e => e.2 matches .type _)
  let mut done : Std.HashSet String := {}
  for _ in [:types.length] do
    let before := done.size
    for (name,obj) in types do
      if !done.contains name && obj.deps.all done.contains then done := done.insert name
    if done.size == before || required.all done.contains then break
  return required.all done.contains

/-- Constructor order is declaration order. Within a constructor the last
field varies fastest. Both cases and expanded layout nodes have limits:
even a product of singleton carriers can have an enormous representation. -/
private def choices (snap : Snapshot) : Nat → Nat → Ty → Except String (List DataVal × Nat)
  | 0,_,_ | _,0,_ => throw "enumerated domain exceeds layout limit"
  | _+1,n+1,.bool => return ([.lit (.bool false),.lit (.bool true)],n)
  | _+1,n+1,.unit => return ([.lit .unit],n)
  | depth+1,n+1,.adt name args => do
    let some (.type t) := snap.get? name | throw "missing enumeration declaration"
    unless t.arity == args.length && args.length <= maxArity && !t.ctors.isEmpty &&
        t.ctors.length <= maxCases do throw "expected a closed, bounded nonempty enumeration"
    let names := t.ctors.map (·.name)
    unless names.eraseDups == names do throw "ambiguous enumeration constructor"
    let mut remaining := n
    for arg in args do
      let (_,left) ← choices snap depth remaining arg
      remaining := left
    let mut all := #[]
    for c in t.ctors, k in [:t.ctors.length] do
      unless c.fields.length <= maxArity do throw "enumerated constructor exceeds field limit"
      let mut tuples := [[]]
      for field in (c.inst args).reverse do
        let (vs,left) ← choices snap depth remaining field
        remaining := left
        if all.size + vs.length * tuples.length > maxCases then throw "enumerated field product exceeds limit"
        tuples := vs.flatMap fun v => tuples.map (v :: ·)
      if all.size + tuples.length > maxCases then throw "enumerated constructor sum exceeds limit"
      for fields in tuples do all := all.push (DataVal.con name k fields)
    return (all.toList,remaining)
  | _,_,_ => throw "unsupported enumeration input type"

def plan (snap : Snapshot) (name id : String) : Except String Plan := do
  let program ← closure snap id
  let some (.defn d) := program.get? id | throw "missing enumerated definition"
  unless d.params == 0 do throw "expected a monomorphic enumerated definition"
  let mut result := d.ty
  let mut domains := #[]
  for _ in [:maxArity] do
    let .arrow arg [] rest := result | break
    domains := domains.push arg
    result := rest
  if domains.isEmpty then throw "expected at least one enumerated argument"
  unless (result matches .int | .str | .bool | .unit | .u8 | .u16 | .u32 | .u64 | .char | .adt ..) do
    throw "unsupported result, effect or arity in enumerated definition"
  unless acyclic program domains.toList do throw "recursive enumeration domain"
  let mut cases := [[]]
  let mut budget := maxDomainNodes
  for dom in domains.toList.reverse do
    let (values,left) ← choices program maxDomainDepth budget dom
    budget := left
    if values.length * cases.length > maxCases then throw "enumerated input product exceeds limit"
    cases := values.flatMap fun arg => cases.map (arg :: ·)
  for args in cases do
    if (args.map (fun x => (Fast.encodeDataBA x).size)).sum > maxResultBytes then
      throw "oversized enumerated input"
  let mut fields := #[strD name,strD id]
  for (key,obj) in program.entries do
    fields := fields.push (strD key) |>.push (strD (Hash.contentIdOfBA obj).hex)
  let digest := Hash.sha256HexBA (Fast.encodeDataBA (SourceSeq.pack fields))
  return ⟨program,id,digest,domains.toList,result,cases⟩

/-- Bound both depth and total work before expanding shared constructor
trees. A returned closure, array or foreign value cannot become evidence. -/
private def data : Nat → Nat → Value → Option (DataVal × Nat)
  | 0,_,_ | _,0,_ => none
  | _+1,n+1,.lit l => do
    match l with
    | .str s => guard (s.utf8ByteSize <= 4096)
    | .int i => guard (i.natAbs.log2 < 4096)
    | .bool _ | .unit | .u8 _ | .u16 _ | .u32 _ | .u64 _ | .char _ => pure ()
    | _ => none
    return (.lit l,n)
  | fuel+1,n+1,.con t k xs => do
    let mut fields := #[]
    let mut remaining := n
    for x in xs do
      let (d,left) ← data fuel remaining x
      remaining := left
      fields := fields.push d
    return (.con t k fields.toList,remaining)
  | _,_,_ => none

/-- Reconstruct all constructor type arguments from the checked signature.
The data value itself contains only the type ID, tag and payload. -/
private def term (prog : Program) : Nat → Ty → DataVal → Except String Expr
  | 0,_,_ => throw "enumerated term exceeds depth limit"
  | _+1,.bool,.lit (.bool b) => return .lit (.bool b)
  | _+1,.unit,.lit .unit => return .lit .unit
  | depth+1,.adt name args,.con t k xs => do
    let some td := prog.type? name | throw "missing argument type"
    let some c := td.ctors[k]? | throw "unknown argument constructor"
    unless t == name && td.arity == args.length && c.fields.length == xs.length do
      throw "invalid enumerated argument layout"
    let mut fields := #[]
    for ty in c.inst args, x in xs do fields := fields.push (← term prog depth ty x)
    return .con name args k fields.toList
  | _,_,_ => throw "invalid enumerated field"

def evaluate (p : Plan) (args : List DataVal) : Except String DataVal := do
  let prog := p.program.toProgram
  unless args.length == p.domains.length do throw "wrong enumerated arity"
  let mut call := Expr.ref p.id []
  for x in args,ty in p.domains do
    unless DataVal.check prog ty x do throw "ill-typed enumerated input"
    call := .app call (← term prog maxDomainDepth ty x)
  let some v := BoundedEval.run prog (Config.start call)
    | throw "enumerated program did not terminate within the evaluation bound"
  let some (d,_) := data 128 4096 v | throw "oversized or non-data enumerated result"
  unless DataVal.check prog p.result d do throw "ill-typed enumerated result"
  return d

def row (args : List DataVal) (result : DataVal) : DataVal :=
  .con callTy 0 [SourceSeq.pack (args.toArray.map (bytesD ∘ Fast.encodeDataBA)),bytesD (Fast.encodeDataBA result)]

def replay (snap : Snapshot) (value : DataVal) : Except String J := do
  let .con ty 0 [.lit (.str name),.lit (.str id),.lit (.str digest),checks] := value
    | throw "invalid enumerated agreement"
  unless ty == tableTy do throw "wrong enumerated table type"
  let p ← plan snap name id
  unless p.digest == digest do throw "enumerated program or its dependencies changed"
  let some rows := SourceSeq.unpack checks | throw "invalid enumerated calls"
  unless p.cases.length == rows.length do throw "incomplete enumerated coverage"
  let mut calls := #[]
  for args in p.cases,receipt in rows do
    let result ← evaluate p args
    unless (Fast.encodeDataBA result).size <= maxResultBytes && receipt == row args result do
      throw "enumerated input order, coverage or result changed"
    calls := calls.push (J.obj [("args",.arr (args.map (Api.encValue ∘ DataVal.toValue))),
      ("result",Api.encValue result.toValue)])
  let constructors := p.program.entries.filterMap fun (key,obj) => do
    let .type t := obj | none
    return (key,J.arr (t.ctors.map (fun c => J.str c.name)))
  return .obj [("name",.str name),("id",.str id),("agreement",.str "exhaustiveKernelDefEq"),
    ("domains",.arr (p.domains.map Api.encTy)),("returns",Api.encTy p.result),
    ("constructors",.obj constructors),("calls",.arr calls.toList)]

end LeanElab.Enumerated
