import Noema.Api.Codec
import Noema.Sim.Drive
import Std.Data.HashSet

/-! Pointwise comparison of native observations. Both revisions receive the same
arguments and response tape. Only requests that escape the program are observed.
A differing prefix witnesses a change even if neither execution can finish. -/
namespace Noema.Query.SemanticDiff
open Noema.Json Noema.Api

structure Observation where
  result : J
  effects : Array J
  resultKnown : Bool
  traceEnded : Bool
  steps : Option Nat := none

private def Observation.effectsKnown (o : Observation) : Bool :=
  o.traceEnded && o.effects.all (fun e => (e.get? "opaque").isNone)

private def Observation.complete (o : Observation) : Bool :=
  o.resultKnown && o.effectsKnown

private def Observation.json (o : Observation) : J :=
  .obj [("complete", .bool o.complete), ("result", o.result),
        ("effects", .arr o.effects.toList), ("steps", (o.steps.map fun i => J.num i).getD .null)]

/-- Return the first *proven* difference. An unanswered request is observable.
An unknown suffix cannot witness absence of a further request. -/
private def firstDifference (a b : Observation) : Option Nat := Id.run do
  let n := min a.effects.size b.effects.size
  for x in a.effects, y in b.effects, i in [:n] do
    if x.render != y.render then
      let signature := fun (v : J) => ["op", "argType", "responseType"].map (fun k => (v.get? k).map J.render)
      if signature x != signature y ||
         ((x.get? "opaque").isNone && (y.get? "opaque").isNone) then return some i
  if (a.traceEnded && a.effects.size < b.effects.size) ||
     (b.traceEnded && b.effects.size < a.effects.size) then return some n
  return none

private def flag (known value : Bool) : J := if known then .bool value else .null

/-- Only canonical encodings produced by the observer are compared. Never compare
presentation strings, execution costs or implementation identities. -/
def compareCase (id : String) (input : J) (a b : Observation) : J := Id.run do
  let complete := a.complete && b.complete
  let first := firstDifference a b
  let resultsKnown := a.resultKnown && b.resultKnown
  let effectsKnown := a.effectsKnown && b.effectsKnown
  let result := resultsKnown && a.result.render != b.result.render
  let status := if result || first.isSome then "changed" else if complete then "matched" else "inconclusive"
  return .obj [("id", .str id), ("input", input), ("status", .str status),
    ("resultChanged", flag resultsKnown result), ("effectsChanged", flag (effectsKnown || first.isSome) first.isSome),
    ("hiddenChange", flag (complete || result || (resultsKnown && first.isSome)) (!result && first.isSome)),
    ("firstEffectDifference", (first.map fun i => J.num i).getD .null),
    ("before", a.json), ("after", b.json)]

def summary (rows : List J) : J :=
  let count (s : String) := J.num (rows.countP fun j => (j.get? "status" >>= J.getStr?) == some s)
  .obj [("changed", count "changed"), ("matched", count "matched"), ("inconclusive", count "inconclusive"),
    ("hiddenChanges", .num (rows.countP fun j => (j.get? "hiddenChange" >>= J.getBool?) == some true))]

/-- Validate supplied data and retain the meanings of reached tags across
revisions. Bare constructor ordinals can silently change their interpretation.
Reject closures even inside arrays or constructors, before calling encValue. -/
private def shape (p : Program) : Nat → Ty → Value → Option (List J)
  | 0, _, _ => none
  | _+1, ty, .lit l => if l.ty == ty then some [] else none
  | n+1, .array t, .arr vs => do
    return (← vs.toList.mapM (shape p n t)).flatten
  | n+1, .adt name ts, .con id k vs => do
    guard (name == id)
    let decl ← p.type? name
    guard (decl.arity == ts.length)
    let ctor ← decl.ctors[k]?
    let fields := ctor.inst ts
    guard (fields.length == vs.length)
    let children ← (fields.zip vs).mapM fun (t, v) => shape p n t v
    return .obj [("name", .str ctor.name), ("fields", .arr (encTyList fields))] :: children.flatten
  | _, _, _ => none

private def answer (p : Program) (tape : List Value) (op : EffId) (_ : Value) :
    Option (List Value × HandlerResult) := do
  let v :: rest := tape | none
  let sig ← p.eff? op
  if (shape p 128 sig.res v).isSome then return (rest, .respond v)
  else return (rest, .abort s!"invalid response for {op}")

private def terminal (p : Program) (ty : Ty) : DriveOutcome → Bool × J
  | .value v =>
    match shape p 128 ty v with
    | some tags => (true, .obj [("outcome", .str "value"), ("type", encTy ty),
                                ("value", encValue v), ("constructors", .arr tags)])
    | none => (false, .obj [("outcome", .str "opaque")])
  | .failed m =>
    let refused := m.startsWith "hole:" || m.startsWith "refused:" ||
      (m.startsWith "foreign function '" && m.endsWith "the reference machine does not evaluate it")
    (!refused, .obj [("outcome", .str "failed"), ("message", .str m)])
  | .stuck why => (false, .obj [("outcome", .str "stuck"), ("why", .str why)])
  | .exhausted _ => (false, .obj [("outcome", .str "exhausted")])
  | .needResponse op .. => (false, .obj [("outcome", .str "needResponse"), ("op", .str op)])
  | .aborted why => (false, .obj [("outcome", .str "aborted"), ("reason", .str why)])

private def observe (p : Program) (ty : Ty) (cfg : Config) (answers : List Value) (fuel : Nat) :
    Observation := Id.run do
  let d := driveCore p (answer p) fuel answers cfg
  let (done, result) := terminal p ty d.outcome
  let mut effects : Array J := #[]
  let ended := match d.outcome with | .value _ => true | _ => done
  let tape := answers.toArray
  for e in d.trace do
    let .request op arg := e | continue
    let some sig := p.eff? op | do
      effects := effects.push (J.obj [("op", .str op), ("opaque", .bool true)])
      continue
    let signature := [("op", J.str op), ("argType", encTy sig.arg), ("responseType", encTy sig.res)]
    let some tags := shape p 128 sig.arg arg | do
      effects := effects.push (.obj (signature ++ [("opaque", .bool true)]))
      continue
    -- The same tape position may denote a different constructor after a schema edit.
    let reply := (tape[effects.size]?).bind (shape p 128 sig.res)
    let meaning := match reply with
      | some (tags@(_ :: _)) => [("responseConstructors", J.arr tags)]
      | _ => []
    effects := effects.push (.obj (signature ++ [("arg", encValue arg), ("constructors", .arr tags)] ++ meaning))
  return ⟨result, effects, done, ended, some d.steps⟩

private def decode : J → Except String Value
  | .null => return .lit .unit
  | .num i => return .lit (.int i)
  | .bool b => return .lit (.bool b)
  | .str s => return .lit (.str s)
  | j => decValue 128 j

private def call (p q : Program) (name : String) (args : List Value) :
    Except String (Config × Ty × Ty) := do
  let some a := p.def? name | throw s!"missing base definition {name}"
  let some b := q.def? name | throw s!"missing head definition {name}"
  if a.params != 0 || b.params != 0 then throw "generic calls require a monomorphic wrapper"
  let mut t := a.ty
  let mut u := b.ty
  let mut e := Expr.ref name []
  for v in args, i in [:args.length] do
    let .arrow x _ tr := t | throw "too many arguments at base"
    let .arrow y _ ur := u | throw "too many arguments at head"
    let some xs := shape p 128 x v | throw s!"invalid argument {i} at base"
    let some ys := shape q 128 y v | throw s!"invalid argument {i} at head"
    if x != y || (J.arr xs).render != (J.arr ys).render then throw s!"argument {i} changed meaning"
    t := tr
    u := ur
    e := .app e (.var (args.length - 1 - i))
  return (.eval e args.reverse [], t, u)

def analyze (p q : Program) (name : String) (fuel : Nat) (inputs : List J) : Except String (List J) := do
  if inputs.isEmpty then throw "expected at least one case"
  let mut seen : Std.HashSet String := {}
  let mut rows := #[]
  for input in inputs do
    let .obj fields := input | throw "expected a case object"
    let keys := fields.map Prod.fst
    if keys.eraseDups != keys || keys.any (fun k => !["id", "args", "answers"].contains k) then
      throw "unknown or duplicate case field"
    let some id := input.get? "id" >>= J.getStr? | throw "expected case id"
    if id.isEmpty || seen.contains id then throw "empty or duplicate case id"
    seen := seen.insert id
    let some xs := input.get? "args" >>= J.getArr? | throw s!"{id}: expected args array"
    let .arr ys := (input.get? "answers").getD (.arr []) | throw s!"{id}: expected answers array"
    let args ← xs.mapM decode
    let answers ← ys.mapM decode
    let (cfg, t, u) ← call p q name args
    rows := rows.push (compareCase id input (observe p t cfg answers fuel) (observe q u cfg answers fuel))
  return rows.toList

end Noema.Query.SemanticDiff
