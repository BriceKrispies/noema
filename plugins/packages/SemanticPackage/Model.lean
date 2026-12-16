import Noema.Core.Machine
import Noema.Graph.Hash
import Noema.Lang.Store
import Noema.Lang.Gate

/-! WG-7085. Run stored, monomorphic, pure package definitions with the reference
machine. The wire is data only. It never supplies an expression or a capability. -/
open Noema Noema.Json
namespace SemanticPackage

def validate (ns text : String) (entry : Option String := none) : Except String Unit := do
  let p ← (Lang.elabFile { checkSpec := false } text).mapError (·.render)
  if p.objs.isEmpty || ns.isEmpty then throw "empty package"
  for (id, obj) in p.objs do
    unless id.startsWith (ns ++ ".") do throw s!"object outside package namespace: {id}"
    match obj with
    | .type _ | .defn _ | .note _ _ => pure ()
    | _ => throw s!"prohibited package object: {id} ({obj.kind})"
  if let some name := entry then
    unless p.objs.any (fun (id, obj) => id == name && match obj with
      | .defn d => d.params == 0 && match d.ty with
        | .arrow _ [] .str => true
        | _ => false
      | _ => false) do throw s!"missing or impure package entry {name}"

def input (P : Program) : Nat → Ty → J → Except String Value
  | 0, _, _ => throw "input exceeds nesting limit"
  | _ + 1, .unit, .null => pure (.lit .unit)
  | _ + 1, .str, .str s => pure (.lit (.str s))
  | _ + 1, .int, .num n => pure (.lit (.int n))
  | _ + 1, .bool, .bool b => pure (.lit (.bool b))
  | f + 1, .array t, .arr xs => do
    return .arr (← xs.toArray.mapM (input P f t))
  | f + 1, .adt t ts, .arr (.num k :: args) => do
    let some td := P.type? t | throw s!"missing type {t}"
    if k < 0 then throw "negative constructor"
    let some ctor := td.ctors[k.toNat]? | throw "unknown constructor"
    let fields := ctor.inst ts
    unless fields.length == args.length do throw "wrong field count"
    let vals ← (fields.zip args).mapM (fun (ty, j) => input P f ty j)
    return .con t k.toNat vals
  | _, ty, _ => throw s!"unsupported or invalid argument for {ty}"

def execute (P : Program) (item : J) : Except String J := do
  let .arr [.str key, .str entry, data] := item | throw "expected [id, entry, input]"
  let some d := P.def? entry | throw s!"no definition {entry}"
  let .arrow dom [] .str := d.ty | throw s!"expected pure string result for {entry}"
  unless d.params == 0 do throw "uninstantiated type variables"
  let arg ← input P 64 dom data
  let (result, steps) := runFast P 2000000 (.eval (.app (.ref entry []) (.var 0)) [arg] [])
  match result with
  | .value (.lit (.str s)) => return .arr [.str key, .str s, .num steps]
  | .request .. => throw "packages cannot request host authority"
  | .failed msg | .stuck msg => throw s!"{entry} refused: {msg}"
  | .exhausted .. => throw "package exhausted fuel"
  | _ => throw "wrong result type"

def batch (s : Snapshot) (payload : J) : Except String J := do
  let .arr calls := payload | throw "expected a batch"
  let P := s.toProgram
  let results ← calls.mapM (execute P)
  return .obj [("snapshot", .str (Hash.snapshotId s).hex), ("results", .arr results)]

end SemanticPackage
