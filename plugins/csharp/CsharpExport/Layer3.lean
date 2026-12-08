import CsharpExport.Model
import CsharpExport.Kernel
import CsharpExport.Translate
/-!
# Layer 3 agreement and coverage (WG-6542)

`agree` runs a translated member body on each recorded case (`<Fn>.cases.tsv`, the oracle's outputs in
`<Fn>.outputs.tsv`) and compares the kernel's encoded result with the pinned runtime's. `agree` on
`models.cases.tsv` does the same for the library models. A mutant (every literal changed) must disagree on the
cases: that is the mutation check. `coverage` translates every member body in the export and reports the
translated and the refused bodies, with the refusals counted by name.
-/
namespace CsharpExport.Layer3
open CsharpExport CsharpExport.Kernel CsharpExport.Translate

def stripCR (s : String) : String := String.ofList (s.toList.filter (fun c => c != Char.ofNat 13))

def lines (text : String) : List (List String) :=
  ((text.splitOn "\n").map stripCR).filter (· != "") |>.map (·.splitOn "\t")

/-- The member's documentation id, by its prefix (the parameter list is part of the id). -/
def memberDoc (recs : List Rec) (pre : String) : Option String :=
  (recs.filter (·.tag == "member")).findSome? fun r =>
    let d := unhex (r.toks.getD 0 "")
    if d.startsWith pre then some d else none

/-- The members the agreement checks: the function name, the member's documentation id prefix, and the
input binding of its cases (the parameter object of `ClrType` is a record of its two read properties). -/
def fnDoc : String → Option String
  | "ClrType" => some "M:Quarry.SchemaGen.SchemaGenerator.ClrType("
  | "ToPascal" => some "M:Quarry.SchemaGen.SchemaGenerator.ToPascal("
  | "ReadBalanced" => some "M:Quarry.SchemaGen.SqlTableParser.ReadBalanced("
  | "At" => some "M:Quarry.Abstractions.MaintenanceNote.At("
  | "SqlColumn.ctor" => some "M:Quarry.SchemaGen.SqlColumn.#ctor("
  | "SqlTable.ctor" => some "M:Quarry.SchemaGen.SqlTable.#ctor("
  | _ => none

def bindInputs : String → List String → Except String Env
  | "ClrType", [s, b] => do pure [("column", .obj [("SqlType", ← decodeTok s), ("Nullable", ← decodeTok b)])]
  | "ToPascal", [s] => do pure [("snake", ← decodeTok s)]
  | "ReadBalanced", [s, i] => do pure [("text", ← decodeTok s), ("start", ← decodeTok i)]
  | "At", [t, f, l] => do pure [("text", ← decodeTok t), ("file", ← decodeTok f), ("line", ← decodeTok l)]
  | "SqlColumn.ctor", [n, t, b] => do pure [("name", ← decodeTok n), ("sqlType", ← decodeTok t), ("nullable", ← decodeTok b)]
  | "SqlTable.ctor", [n, c] => do pure [("name", ← decodeTok n), ("columns", ← decodeTok c)]
  | f, toks => .error s!"no input binding for {f} with {toks.length} arguments"

def fuelFor : Nat := 200000

/-- The encoded result of running a body on an environment, as the oracle encodes its result. A constructor's
result is its object (`this`, after the body). -/
def runEncoded (body : S) (env : Env) (ctor : Bool) : String :=
  match exec fuelFor env body with
  | .ok (.normal, env') => if ctor then (match lookupVar env' "this" with
      | some v => encV v
      | none => "stuck:no object") else "n:"
  | .error e => e
  | .ok (.ret v, _) => encV v
  | .ok (.exc n, _) => "x:" ++ n
  | .ok _ => "stuck:flow"

/-- Agreement of one function: agreeing cases, and the disagreeing case lines (id and the two results). -/
def checkFn (recs : List Rec) (fn : String) (cases outs : String) (mutant : Bool) : Except String (Nat × List String) := do
  let some pre := fnDoc fn | .error s!"no function {fn}"
  let some doc := memberDoc recs pre | .error s!"{fn}: the member is not in the export"
  let body ← translateBody recs doc
  let body := if mutant then mutS body else body
  let ctor := fn.endsWith ".ctor"
  let recorded := (lines outs).filterMap fun
    | id :: res :: _ => some (id, res)
    | _ => none
  let mut ok := 0
  let mut bad : List String := []
  for case in lines cases do
    match case with
    | id :: toks =>
      let got ← match bindInputs fn toks with
        | .ok env => pure (runEncoded body (if ctor then ("this", .obj []) :: env else env) ctor)
        | .error e => pure e
      let want := (recorded.lookup id).getD "missing"
      if got == want then ok := ok + 1
      else bad := bad ++ [s!"{id} kernel {got} runtime {want}"]
    | [] => pure ()
  pure (ok, bad)

/-- Agreement of the library models: each case names a model and its arguments. -/
def checkModels (cases outs : String) : (Nat × List String) :=
  let recorded := (lines outs).filterMap fun
    | id :: res :: _ => some (id, res)
    | _ => none
  lines cases |>.foldl (fun (acc : Nat × List String) case =>
    match case with
    | id :: name :: toks =>
      let got := match toks.mapM decodeTok with
        | .ok args => match model name args with
          | .ok v => encV v
          | .error e => e
        | .error e => e
      let want := (recorded.lookup id).getD "missing"
      if got == want then (acc.1 + 1, acc.2) else (acc.1, acc.2 ++ [s!"{id} {name} kernel {got} runtime {want}"])
    | _ => acc) (0, [])

/-- The coverage of the export: every member body, translated or refused by name. -/
def coverage (recs : List Rec) : Nat × Nat × List (String × Nat) × List (String × String) :=
  let owners := (recs.filter (·.tag == "body")).map (fun r => unhex (r.toks.getD 0 ""))
  let distinct := owners.foldl (fun (acc : List String) o => if acc.contains o then acc else acc ++ [o]) []
  let results := distinct.map fun o => (o, translateBody recs o)
  let translated := (results.filter fun p => match p.2 with | .ok _ => true | .error _ => false).map (·.1)
  let refusals := results.filterMap fun p => match p.2 with
    | .error e => some (p.1, e)
    | .ok _ => none
  let counts := refusals.foldl (fun (acc : List (String × Nat)) p =>
    match acc.lookup p.2 with
    | some c => (acc.filter (·.1 != p.2)) ++ [(p.2, c + 1)]
    | none => acc ++ [(p.2, 1)]) []
  let top := counts.toArray.qsort (fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1)) |>.toList
  (translated.length, refusals.length, top, refusals)

end CsharpExport.Layer3
