import Noema.Optimize.Append
import Noema.Api.Codec
import Noema.Core.Check
import Noema.Ingest.CallSemantics

/-!
WG-7179. Run `lean --run scripts/MeasureAppend.lean [--baseline|--encoded] ROWS.json CALLS.json`
with the Noema library on LEAN_PATH. Rows are [id, Api.encObject] pairs and
calls are [id, [Api.encValue, ...]] pairs in workload order. Each proposal
runs alone against the same immutable baseline. No transaction is submitted.
-/
namespace MeasureAppend
open Noema Noema.Json

private abbrev Call := ObjId × List Value

private def readRows (text : String) : Except String Snapshot := do
  let .arr rows ← Json.parse text | throw "expected an array of object rows"
  let mut s := Snapshot.empty
  for row in rows do
    let .arr [.str id, obj] := row | throw "expected [id, object]"
    if id.isEmpty || (s.get? id).isSome then throw s!"empty or duplicate object id {id}"
    s := s.insert id (← Api.decObject obj)
  return s

private def readCalls (text : String) : Except String (List Call) := do
  let .arr calls ← Json.parse text | throw "expected an array of calls"
  if calls.isEmpty then throw "empty workload"
  calls.mapM fun call => do
    let .arr [.str id, .arr args] := call | throw "expected [id, [arguments]]"
    return (id, ← args.mapM (Api.decValue text.utf8ByteSize))

mutual
/-- Machine arguments bypass expression inference. Validate every field and
array element. On output this also excludes nested closures, which encValue
would otherwise collapse to a single placeholder. -/
private def firstOrder (p : Program) : Ty → Value → Bool
  | ty, .lit l => l.ty == ty
  | .array t, .arr ⟨xs⟩ => fieldsMatch p (List.replicate xs.length t) xs
  | .adt t ts, .con name k xs =>
    match p.type? t with
    | none => false
    | some d =>
      match d.ctors[k]? with
      | some c => name == t && d.arity == ts.length && fieldsMatch p (c.inst ts) xs
      | none => false
  | _, _ => false
private def fieldsMatch (p : Program) : List Ty → List Value → Bool
  | [], [] => true
  | t :: ts, x :: xs => firstOrder p t x && fieldsMatch p ts xs
  | _, _ => false
end

private def measureCall (p : Program) (id : ObjId) (args : List Value) : Except String (J × J) := do
  let some d := p.def? id | throw s!"missing definition {id}"
  unless d.params == 0 do throw s!"{id} requires type arguments"
  let mut ty := d.ty
  for arg in args, i in [:args.length] do
    let .arrow dom _ cod := ty | throw s!"too many arguments to {id}"
    unless firstOrder p dom arg do throw s!"invalid argument {i} to {id}, expected {dom.fmt}"
    ty := cod
  let (result, steps) := runFast p 1000000 (Ingest.callConfig id args)
  match result with
  | .value v =>
    unless firstOrder p ty v do throw s!"{id} returned a closure or an ill-typed value"
    return (.num steps, Api.encValue v)
  | .request op _ _ => throw s!"{id} requested effect {op}"
  | .exhausted _ => throw s!"{id} exhausted its fuel after {steps} steps"
  | .failed msg => throw s!"{id} failed: {msg}"
  | .stuck msg => throw s!"{id} stuck: {msg}"

private def measure (s : Snapshot) (calls : List Call) (encoded := false) :
    Except String (List (String × J)) := do
  if let .error ds := Check.checkSnapshot s then throw s!"type errors: {repr ds}"
  let ds := Check.wfSnapshot s
  unless ds.isEmpty do throw s!"ill-formed objects: {repr ds}"
  let p := s.toProgram
  let results ← calls.mapM fun (id, args) => measureCall p id args
  let (steps, outputs) := results.unzip
  -- Keep deep constructor lists out of the consumer's JSON call stack.
  -- Compare complete canonical bytes, without truncating or hashing.
  return [("steps", .arr steps),
          ("outputs", .arr (if encoded then outputs.map fun x => .str x.render else outputs))]

def report (rows calls : String) (baselineOnly encoded : Bool) : Except String J := do
  let s ← readRows rows
  let workload ← readCalls calls
  let baseline ← measure s workload encoded
  let proposals := if baselineOnly then [] else Optimize.Append.candidates s
  let candidates ← proposals.mapM fun (id, path, obj) => do
    let observed ← measure (s.insert id obj) workload encoded
    return J.obj ([("id", .str id), ("path", .arr (path.map fun i => .num (.ofNat i))),
      ("object", Api.encObject obj)] ++ observed)
  return .obj [("baseline", .obj baseline), ("candidates", .arr candidates)]

end MeasureAppend

def main (args : List String) : IO Unit := do
  let (rows, calls, baselineOnly, encoded) ← match args with
    | [r, c] => pure (r, c, false, false)
    | ["--baseline", r, c] => pure (r, c, true, false)
    | ["--encoded", r, c] => pure (r, c, true, true)
    | _ => throw (IO.userError "usage: MeasureAppend.lean [--baseline|--encoded] ROWS.json CALLS.json")
  let result ← IO.ofExcept (MeasureAppend.report (← IO.FS.readFile rows)
    (← IO.FS.readFile calls) baselineOnly encoded)
  IO.println result.render
