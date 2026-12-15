import CsharpExport.Model
import CsharpExport.Kernel
import CsharpExport.Translate
import CsharpExport.SqlLinks
/-!
# Layer 3 agreement and coverage (WG-6542)

`agree` runs a translated member body on each recorded case (`<Fn>.cases.tsv`, the oracle's outputs in
`<Fn>.outputs.tsv`) and compares the kernel's encoded result with the pinned runtime's. `agree` on
`models.cases.tsv` does the same for the library models. A mutant (every literal changed) must disagree on the
cases: that is the mutation check. `coverage` translates every member body in the export and reports the
translated and the refused bodies, with the refusals counted by name, and the host effects of the translated bodies.

A case line is `id`, then one token per parameter that is passed in (not an `out` parameter), then optionally
`D:...` (a database connection the oracle opens and seeds; the kernel binds the captured `connection`) and `h:TOKEN`
(the stated host input: what the host answers to the n-th effect, in request order). The result of a case is the
encoded value, and, when the body sent SQL, ` @` and the statements sent (their parameters expanded), each as hex,
separated by `~`: the oracle reads them from the engine's statement trace.
-/
namespace CsharpExport.Layer3
open CsharpExport CsharpExport.Kernel CsharpExport.Translate

def stripCR (s : String) : String := String.ofList (s.toList.filter (fun c => c != Char.ofNat 13))

def lines (text : String) : List (List String) :=
  ((text.splitOn "\n").map stripCR).filter (fun l => l != "" && !l.startsWith "#") |>.map (·.splitOn "\t")

/-- The member's documentation id, by its prefix (the parameter list is part of the id). -/
def memberDoc (recs : List Rec) (pre : String) : Option String :=
  (recs.filter (·.tag == "member")).findSome? fun r =>
    let d := unhex (r.toks.getD 0 "")
    -- a member without parameters has no parenthesis in its documentation id
    let base := String.ofList (pre.toList.dropLast)
    if d.startsWith pre || d == base then some d else none

/-- The members the agreement checks: the function name, the member's documentation id prefix. -/
def fnDoc : String → Option String
  | "ClrType" => some "M:Quarry.SchemaGen.SchemaGenerator.ClrType("
  | "ToPascal" => some "M:Quarry.SchemaGen.SchemaGenerator.ToPascal("
  | "ReadBalanced" => some "M:Quarry.SchemaGen.SqlTableParser.ReadBalanced("
  | "At" => some "M:Quarry.Abstractions.MaintenanceNote.At("
  | "SqlColumn.ctor" => some "M:Quarry.SchemaGen.SqlColumn.#ctor("
  | "SqlTable.ctor" => some "M:Quarry.SchemaGen.SqlTable.#ctor("
  | "TryFeeInputs" => some "M:Quarry.Service.Http.QueryParsing.TryFeeInputs("
  | "Shape" => some "M:Quarry.Service.Http.QueryParsing.Shape("
  | "ReservedMinutes" => some "M:Quarry.Service.Maintenance.SqliteMaintenanceStore.ReservedMinutes("
  | "OpenReservations" => some "M:Quarry.Service.Maintenance.SqliteMaintenanceStore.OpenReservations("
  | "WriteLog" => some "M:Quarry.Service.Maintenance.SqliteMaintenanceStore.WriteLog("
  | "Tools" => some "M:Quarry.Service.Maintenance.SqliteMaintenanceStore.Tools("
  | "Render" => some "M:Quarry.SchemaGen.SchemaGenerator.Render("
  | "SplitTopLevel" => some "M:Quarry.SchemaGen.SqlTableParser.SplitTopLevel("
  | "LaserHoursRule.Apply" => some "M:Quarry.Rules.LaserHoursRule.Apply("
  | "RetiredToolRule.Apply" => some "M:Quarry.Rules.RetiredToolRule.Apply("
  | "AuditRunAsync" => some "M:Quarry.Service.Maintenance.MaintenanceRunner.AuditRunAsync("
  | _ => none

/-- The member a cases file names for the oracle: `#target ASSEMBLY TYPE METHOD`. -/
def targetPre (cases : String) : Option String :=
  (cases.splitOn "
").findSome? fun l =>
    match (stripCR l).splitOn " " with
    | "#target" :: _ :: t :: m :: _ => some ("M:" ++ t ++ "." ++ m ++ "(")
    | _ => none

/-- The input binding of the first functions (the parameter object of `ClrType` is a record of its two read
properties); every other function binds its parameters in order by `bindGeneric`. -/
def bindInputs : String → List String → Except String Env
  | "ClrType", [s, b] => do pure [("column", .obj [("SqlType", ← decodeTok s), ("Nullable", ← decodeTok b)])]
  | "ToPascal", [s] => do pure [("snake", ← decodeTok s)]
  | "ReadBalanced", [s, i] => do pure [("text", ← decodeTok s), ("start", ← decodeTok i)]
  | "At", [t, f, l] => do pure [("text", ← decodeTok t), ("file", ← decodeTok f), ("line", ← decodeTok l)]
  | "SqlColumn.ctor", [n, t, b] => do pure [("name", ← decodeTok n), ("sqlType", ← decodeTok t), ("nullable", ← decodeTok b)]
  | "SqlTable.ctor", [n, c] => do pure [("name", ← decodeTok n), ("columns", ← decodeTok c)]
  | f, toks => .error s!"no input binding for {f} with {toks.length} arguments"

private def exactHex (s : String) : Bool := isHex s && hexOf (unhex s) == s

/-- One fresh generator run. Absence of a text is distinct from a present empty file.
Keep the order of additional inputs and require canonical UTF-8 on both sides. -/
private def generatorInput (tok : String) : Except String V := do
  let payload := (tok.drop 2).toString
  match (tok.take 2).toString with
  | "g:" =>
    unless payload.isEmpty do throw "invalid production context"
    return .obj []
  | "V:" =>
    if payload == "-" then return .arr []
    let items := payload.splitOn ","
    unless items.all exactHex do throw "invalid immutable string array"
    return .arr (items.map fun h => .str (unhex h))
  | "G:" =>
    let mut texts : Array V := #[]
    if !payload.isEmpty then
      for pair in payload.splitOn "|" do
        let [path, content] := pair.splitOn "=" | throw "invalid additional file"
        unless !path.isEmpty && exactHex path && (content == "-" || exactHex content) do
          throw "invalid additional file bytes"
        let body := if content == "-" then V.null else V.str (unhex content)
        texts := texts.push (.obj [("Path", .str (unhex path)), ("Text", body)])
    return .obj [("AdditionalTextsProvider", .arr texts.toList)]
  | _ => throw "invalid generator input"

/-- The parameters passed in, in order, from the tokens: a `D:` token is the captured connection; an `out` parameter
takes no token. -/
def bindGeneric (params : List (String × String × String)) (toks : List String) : Except String Env := do
  let ins := params.filter (·.2.1 != "Out")
  let conn := toks.filter (·.startsWith "D:")
  let args := toks.filter (fun t => !t.startsWith "D:")
  if ins.length != args.length then throw s!"{ins.length} parameters, {args.length} tokens"
  let mut env : Env := conn.map fun _ => ("connection", V.obj [("db", .str "sqlite")])
  for (p, t) in ins.zip args do
    let v ← if ["G:", "g:", "V:"].contains (t.take 2).toString then generatorInput t else decodeTok t
    env := env ++ [(p.1, v)]
  pure env

def isOutParam (p : String × String × String) : Bool := p.2.1 == "Out" || p.2.1 == "Ref"

/-- The statements the body sent, as the oracle records them: hex of the expanded text, separated by `~`. -/
def traceSuffix (trace : List String) : String :=
  let events := trace.filterMap fun e =>
    if e.startsWith "sql " || e.startsWith "store " || e.startsWith "stdout " || e.startsWith "source " then
      some (hexOf e) else none
  if events.isEmpty then "" else " @" ++ "~".intercalate events

/-- The encoded result of running a function on an environment and host input, as the oracle encodes its result. A
constructor's result is its object (`this`, after the body); a function with `out` parameters answers a multi-result; an
`async` function answers a task, which the oracle awaits. -/
private def runObserved (fn : Fn) (defs : List (String × FnDef)) (env : Env) (host : List V)
    (facts : List (String × V)) (ctor : Bool) : String × St :=
  let st : St := { env, host, trace := [], fns := defs, facts }
  let outs := fn.params.filter isOutParam
  let prog : M V := do
    internEnv
    let fl ← exec fuelFor fn.body
    let env' := (← get).env
    let pack (v : V) : V :=
      if outs.isEmpty then v
      else .tup (v :: outs.map fun p => (lookupVar env' p.1).getD .null)
    let v ← match fl with
      | .ret v => pure (pack v)
      | .normal =>
        if ctor then (match lookupVar env' "this" with
          | some v => pure v
          | none => stuck "no object")
        else pure (pack .unit)
      | _ => stuck "flow"
    runSourceOutputs
    resolveV 16 v
  let (res, st') := Id.run (prog.run.run st)
  let shown :=
    match res with
    | .ok v => encV (if fn.isAsync then .task none v else v)
    | .error (.thrown n) => if fn.isAsync then encV (.task (some n) .unit) else "x:" ++ n
    | .error (.stuck m) => "stuck:" ++ m
  (shown ++ traceSuffix st'.trace, st')

def runEncoded (fn : Fn) (defs : List (String × FnDef)) (env : Env) (host : List V) (facts : List (String × V)) (ctor : Bool) : String :=
  (runObserved fn defs env host facts ctor).1

/-! ## Exact member agreement (WG-7077)

The historical reports accept comments and look up answers by id. For edit verification each row must
instead account for one actual invocation at the selected member, in order, on both sides of the edit. -/

private def exactLines (text : String) : Except String (List String) := do
  let rows := (text.replace "\r\n" "\n").splitOn "\n"
  let rows := if rows.getLast? == some "" then rows.dropLast else rows
  if rows.isEmpty || rows.any (fun l => l.isEmpty || l.contains '\r' || l.contains (Char.ofNat 0)) then
    throw "empty or malformed agreement records"
  return rows

private def exactInt (s : String) (lo hi : Int) : Bool :=
  match s.toInt? with
  | some i => toString i == s && decide (lo ≤ i ∧ i ≤ hi)
  | none => false

private def exactColumns (s sep : String) : Bool :=
  s.isEmpty || (s.splitOn sep).all fun col =>
    match col.splitOn "." with
    | [n, t, b] => exactHex n && exactHex t && (b == "0" || b == "1")
    | _ => false

-- Some historical decoders intentionally default a bad boolean, character or
-- column to false, zero or unit. Never let that coercion supply a witness.
private def exactScalar (tok : String) : Bool :=
  let v := (tok.drop 2).toString
  match (tok.take 2).toString with
  | "i:" => exactInt v (-2147483648) 2147483647
  | "u:" => exactInt v 0 4294967295
  | "l:" => exactInt v (-9223372036854775808) 9223372036854775807
  | "c:" => exactInt v 0 65535
  | "f:" => v.length == 16 && isHex v
  | "s:" | "q:" | "P:" | "D:" => exactHex v
  | "b:" => v == "0" || v == "1"
  | "S:" | "n:" | "d:" => v.isEmpty
  | "A:" | "Z:" => v == "-" || (v.splitOn ",").all exactHex
  | "I:" | "J:" => v == "-" || (v.splitOn ",").all (fun n => exactInt n (-2147483648) 2147483647)
  | "a:" => v.isEmpty || (v.splitOn ",").all (fun n => exactInt n 0 65535)
  | "L:" => exactColumns v ";"
  | "T:" => v.isEmpty || (v.splitOn ";").all fun item =>
      match item.splitOn ":" with
      | [n, cols] => exactHex n && exactColumns cols ","
      | _ => false
  | _ => false

private def exactHost (tok : String) : Except String V := do
  -- Store responses and row identifiers are Int64. The ordinary reflection
  -- argument decoder instead constructs an Int32 for the same i: spelling.
  let longAnswer := fun (s : String) =>
    s.startsWith "i:" && exactInt (s.drop 2).toString (-9223372036854775808) 9223372036854775807
  if tok.startsWith "R:" then
    let rows := (tok.drop 2).toString
    if !rows.isEmpty then
      for row in rows.splitOn ";" do
        let mut seen : List String := []
        for field in row.splitOn "|" do
          let [name, value] := field.splitOn "=" | throw "bad host row"
          unless !name.isEmpty && !seen.contains name &&
              (exactScalar value || (name == "Id" && longAnswer value)) do throw "bad host field"
          seen := name :: seen
  else
    unless exactScalar tok || longAnswer tok do throw "bad host token"
  decodeHost tok

private def exactMember (recs : List Rec) (doc adapter : String) : Except String (String × Bool) := do
  let mut project := ""
  let mut found : List (String × String) := []
  let mut members : List String := []
  for r in recs do
    if r.tag == "project" then project := unhex (r.toks.getD 0 "")
    if r.tag == "member" then
      let id := unhex (r.toks.getD 0 "")
      members := id :: members
      if id == doc then found := (project, r.toks.getD 2 "") :: found
  let [(assembly, kind)] := found | throw s!"missing or ambiguous member {doc}"
  unless doc.startsWith "M:" && (kind == "ctor" || kind == "method") do throw s!"not callable: {doc}"
  if !adapter.isEmpty then
    let some pre := fnDoc adapter | throw s!"unknown input adapter {adapter}"
    let candidates := members.filter (fun id => id.startsWith pre || id == (pre.dropEnd 1).toString)
    unless candidates == [doc] do throw s!"wrong or ambiguous input adapter for {doc}"
  let operations := rowsOf recs doc
  if operations.isEmpty then throw s!"missing body for {doc}"
  for (op, i) in operations.zipIdx do
    let parentOk := match op.parent with
      | none => i == 0
      | some p => decide (p < i)
    unless op.idx == i && parentOk do
      throw s!"malformed operation tree for {doc}"
  return (assembly, kind == "ctor")

-- Match the primitive and aggregate argument representations the oracle can
-- create. Reflection can widen an Int32 argument to Int64 (as in the SQL cases).
private def fitsParameter (ty tok : String) : Bool :=
  let tag := (tok.take 2).toString
  match ty with
  | "string" | "string?" => tag == "s:" || tag == "P:" || tag == "n:"
  | "bool" => tag == "b:"
  | "int" => tag == "i:"
  | "uint" => tag == "u:"
  | "long" => tag == "l:" || tag == "i:"
  | "char" => tag == "c:"
  | "double" => tag == "f:"
  | "string[]" => tag == "A:" || tag == "n:"
  | "int[]" => tag == "J:" || tag == "n:"
  | "char[]" => tag == "a:" || tag == "n:"
  | "System.Collections.Generic.List<int>" => tag == "I:" || tag == "n:"
  | "System.Collections.Generic.List<string>" => tag == "Z:" || tag == "n:"
  | "System.Collections.Immutable.ImmutableArray<string>" => tag == "d:" || tag == "V:"
  | "Microsoft.CodeAnalysis.IncrementalGeneratorInitializationContext" => tag == "G:"
  | "Microsoft.CodeAnalysis.SourceProductionContext" => tag == "g:"
  | "Microsoft.AspNetCore.Http.IQueryCollection" => tag == "q:"
  | "Quarry.Abstractions.IMaintenanceStore" => tag == "S:"
  | "System.Collections.Generic.IReadOnlyList<Quarry.SchemaGen.SqlColumn>" => tag == "L:"
  | "System.Collections.Generic.IReadOnlyList<Quarry.SchemaGen.SqlTable>" => tag == "T:"
  | _ => false

private def exactCase (ctx : Ctx) (fn : Fn) (defs : List (String × FnDef)) (ctor captured : Bool)
    (startup : List (String × V)) (adapter : String) (toks : List String) : Except String String := do
  let mut facts := startup
  let mut host : Array V := #[]
  let mut args : Array String := #[]
  for tok in toks do
    if tok.startsWith "h:F." then
      let [name, value] := (tok.drop 4).toString.splitOn "=" | throw "bad host fact"
      let valid := match name with
        | "culture.decimal" | "culture.negative" | "culture.compare" | "newline" => value.startsWith "s:"
        | "nativeAvailable" => value.startsWith "b:"
        | _ => name.startsWith "env:" && name.length > 4 && value.startsWith "s:"
      if !valid || (facts.lookup name).isSome then throw "unknown, invalid or duplicate host fact"
      facts := (name, ← exactHost value) :: facts
    else if tok.startsWith "h:" then
      host := host.push (← exactHost (tok.drop 2).toString)
    else
      unless exactScalar tok || (generatorInput tok).toOption.isSome do throw s!"malformed argument {tok}"
      args := args.push tok
  let inputs := args.toList
  let conns := inputs.filter (·.startsWith "D:")
  unless conns.length == (if captured then 1 else 0) do throw "unexpected or missing captured connection"
  let params := fn.params.filter (·.2.1 != "Out")
  let env ← if adapter.isEmpty then bindGeneric fn.params inputs else bindInputs adapter inputs
  if !adapter.isEmpty && env.map Prod.fst != params.map Prod.fst then throw "adapter parameters differ"
  let argsIn := inputs.filter (fun t => !t.startsWith "D:")
  if params.length == argsIn.length then
    for (p, arg) in params.zip argsIn do
      unless fitsParameter p.2.2 arg do throw s!"wrong argument representation for {p.1}"
  else
    -- An explicitly bound record adapter supplies the fields the member
    -- reads. Check those fields against the exported properties as well.
    let [(_, V.obj fields)] := env | throw "adapter did not bind a record"
    let [(_, _, ty)] := params | throw "adapter requires a single record"
    let props := propsOf ctx ("T:" ++ ty)
    unless fields.length == argsIn.length do throw "wrong adapter field count"
    for ((field, _), arg) in fields.zip argsIn do
      let some fieldTy := props.lookup field | throw s!"unknown adapter field {field}"
      unless fitsParameter fieldTy arg do throw s!"wrong argument representation for {field}"
  let bound := if ctor then ("this", V.obj []) :: env else env
  let (shown, st) := runObserved fn defs bound host.toList facts ctor
  if !st.host.isEmpty then throw "unused host answer"
  if st.trace.any (fun e => e.startsWith "reflect." || e.startsWith "native.") then
    throw "the oracle cannot attest this effect trace"
  if shown.startsWith "stuck:" || shown.contains '?' || shown.contains "ref:" then
    throw s!"incomplete kernel execution: {shown}"
  return shown

/-- Execute a full documentation id. Only an explicitly selected, uniquely matched legacy
adapter may change the argument representation. No execution failure is an oracle answer. -/
def observeExact (recs : List Rec) (doc cases : String) (adapter : String := "") :
    Except String (List (String × String)) := do
  let (assembly, ctor) ← exactMember recs doc adapter
  let (fn, defs) ← translateAll recs doc
  let captured := !fn.params.any (·.1 == "connection") && (rowsOf recs doc).any
    (fun r => r.kind == "ParameterReference" && r.extra == "connection")
  let startup : List (String × V) := recs.filterMap fun r =>
    if r.tag == "startup" then some ("startup:" ++ unhex (r.toks.getD 0 ""), V.str (unhex (r.toks.getD 2 "")))
    else none
  let raw ← exactLines cases
  let mut rows := raw
  if let some first := rows.head? then
    if first.startsWith "#target " then
      let _ :: asm :: ty :: memberName :: rest := first.splitOn " " | throw "bad target header"
      unless asm == assembly && !ty.isEmpty && !memberName.isEmpty && (rest.isEmpty || rest == ["instance"])
          && (doc.splitOn "(").head? == some ("M:" ++ ty ++ "." ++ memberName) do
        throw s!"target header does not match {doc}"
      rows := rows.drop 1
  if rows.isEmpty then throw "no agreement cases"
  let mut seen : List String := []
  let mut results : Array (String × String) := #[]
  for row in rows do
    let caseId :: toks := row.splitOn "\t" | throw "missing case id"
    let printable := caseId.toList.all fun (c : Char) => 33 ≤ c.toNat && c.toNat ≤ 126
    if caseId.isEmpty || caseId.startsWith "#" || seen.contains caseId || !printable then
      throw s!"bad or duplicate case id {caseId}"
    seen := caseId :: seen
    let answer ← (exactCase { recs, owner := doc } fn defs ctor captured startup adapter toks).mapError
      (fun e => s!"{doc} case {caseId}: {e}")
    results := results.push (caseId, answer)
  return results.toList

/-- Compare every case against the corresponding complete oracle row, including the effect trace. -/
def checkExact (recs : List Rec) (doc cases outs : String) (adapter : String := "") : Except String Nat := do
  let answers ← observeExact recs doc cases adapter
  let recorded ← exactLines outs
  unless recorded.length == answers.length do throw s!"{doc}: case and oracle record counts differ"
  for ((id, answer), row) in answers.zip recorded do
    unless row.splitOn "\t" == [id, answer] do throw s!"{doc}: wrong oracle id or outcome at {id}"
  return answers.length

/-- Agreement of one function: agreeing cases, and the disagreeing case lines (id and the two results). -/
def checkFn (recs : List Rec) (name : String) (cases outs : String) (mutant : Bool) : Except String (Nat × List String) := do
  let some pre := (fnDoc name).orElse (fun _ => targetPre cases) | .error s!"no function {name}"
  let some doc := memberDoc recs pre | .error s!"{name}: the member is not in the export"
  let startup : List (String × V) := recs.filterMap fun r =>
    if r.tag == "startup" then some ("startup:" ++ unhex (r.toks.getD 0 ""), V.str (unhex (r.toks.getD 2 ""))) else none
  let (fn, defs) ← translateAll recs doc
  let fn := if mutant then { fn with body := mutS fn.body } else fn
  let defs := if mutant then defs.map (fun (d, f) => (d, { f with body := mutS f.body })) else defs
  let ctor := name.endsWith ".ctor"
  let recorded := (lines outs).filterMap fun
    | id :: res :: _ => some (id, res)
    | _ => none
  let mut ok := 0
  let mut bad : List String := []
  for case in lines cases do
    match case with
    | id :: toks =>
      let hostToks := (toks.filter (·.startsWith "h:")).filter (fun t => !t.startsWith "h:F.")
      let factToks := (toks.filter (·.startsWith "h:F.")).map fun t => String.ofList (t.toList.drop 4)
      let argToks := toks.filter (fun t => !t.startsWith "h:")
      let facts : Except String (List (String × V)) := factToks.mapM fun t =>
        match t.splitOn "=" with
        | [n, v] => do pure (n, ← decodeHost v)
        | _ => .error s!"bad fact {t}"
      let got := match (hostToks.mapM fun t => decodeHost (String.ofList (t.toList.drop 2))), facts with
        | .error e, _ => e
        | _, .error e => e
        | .ok host, .ok facts0 =>
          let facts := startup ++ facts0
          let bound : Except String Env := match bindInputs name argToks with
            | .ok env => .ok env
            | .error _ => bindGeneric fn.params argToks
          match bound with
          | .ok env => runEncoded fn defs (if ctor then ("this", .obj []) :: env else env) host facts ctor
          | .error e => e
      let want := (recorded.lookup id).getD "missing"
      if got == want then ok := ok + 1
      else bad := bad ++ [s!"{id} kernel {got} runtime {want}"]
    | [] => pure ()
  pure (ok, bad)

/-- A model's encoded answer. -/
def modelAnswer (name : String) (args : List V) : String :=
  match model name args with
  | .ok v => encV v
  | .error (.thrown n) => "x:" ++ n
  | .error (.stuck m) => "stuck:" ++ m

/-- Agreement of the library models: each case names a model and its arguments. -/
def checkModels (cases outs : String) : (Nat × List String) :=
  let recorded := (lines outs).filterMap fun
    | id :: res :: _ => some (id, res)
    | _ => none
  lines cases |>.foldl (fun (acc : Nat × List String) case =>
    match case with
    | id :: name :: toks =>
      let got := match toks.mapM decodeTok with
        | .ok args => modelAnswer name args
        | .error e => e
      let want := (recorded.lookup id).getD "missing"
      if got == want then (acc.1 + 1, acc.2) else (acc.1, acc.2 ++ [s!"{id} {name} kernel {got} runtime {want}"])
    | _ => acc) (0, [])

/-- A group of a regex match as the oracle writes it: `INDEX.LENGTH.HEXVALUE`, or `-` for a group that took no part. -/
def encRxGroup (g : V) : String :=
  match g with
  | .obj fs =>
    match fs.lookup "Success", fs.lookup "Index", fs.lookup "Length", fs.lookup "Value" with
    | some (.bool true), some (.int i), some (.int l), some (.str v) => s!"{i}.{l}.{hexOf v}"
    | _, _, _, _ => "-"
  | _ => "?"

def encRxMatch (m : V) : String :=
  match m with
  | .obj fs => match fs.lookup "Groups" with
    | some (.list gs) => ";".intercalate (gs.map encRxGroup)
    | _ => "?"
  | _ => "?"

/-- The answer of the regex models for one case, in the oracle's encoding. -/
def regexAnswer (mutant : Bool) (op : String) (opts : V) (pat input : V) (repl : V) : String :=
  let re := match pat, opts with
    | .str p, .int o => rxValue p o
    | _, _ => .null
  let kind := match op with
    | "ismatch" => "isMatch" | "matches" => "matches" | o => o
  match rxOps mutant kind re (.str cultureFact) input repl with
  | .ok v =>
    match op, v with
    | "match", m => "G:" ++ encRxMatch m
    | "matches", .list ms => "MM:" ++ "~".intercalate (ms.map encRxMatch)
    | _, v => encV v
  | .error (.thrown n) => "x:" ++ n
  | .error (.stuck m) => "stuck:" ++ m

/-- Agreement of the regex models with the recorded runtime answers (WG-6696). A case the dialect refuses by name
(`stuck:regex.refused.*`) is listed apart, never counted as agreeing. -/
def checkRegex (cases outs : String) (mutant : Bool) : (Nat × List String × List String) :=
  let recorded := (lines outs).filterMap fun
    | id :: res :: _ => some (id, res)
    | _ => none
  lines cases |>.foldl (fun (acc : Nat × List String × List String) case =>
    match case with
    | id :: op :: toks =>
      match toks.mapM decodeTok with
      | .ok (o :: p :: i :: rest) =>
        let got := regexAnswer mutant op o p i (rest.headD .null)
        let want := (recorded.lookup id).getD "missing"
        if got.startsWith "stuck:regex.refused." then (acc.1, acc.2.1, acc.2.2 ++ [s!"{id} {got.drop 6}"])
        else if got == want then (acc.1 + 1, acc.2.1, acc.2.2)
        else (acc.1, acc.2.1 ++ [s!"{id} kernel {got} runtime {want}"], acc.2.2)
      | _ => (acc.1, acc.2.1 ++ [s!"{id} bad arguments"], acc.2.2)
    | _ => acc) (0, [], [])

/-- A statement of the sqlite resolution (WG-6552): its text, with whitespace collapsed, the tables it opens and the
columns it reads and writes. -/
structure Resolved where
  text : String
  tables : String
  reads : String
  writes : String

def collapse (s : String) : String :=
  " ".intercalate (((s.replace "
" " ").replace "	" " ").splitOn " " |>.filter (· != ""))

/-- The resolution, from `plugins/sql/expected/resolve-statements.txt` (key, text) and `resolve.txt` (the verdicts). -/
def parseResolved (stmts verdicts : String) : List Resolved :=
  let texts := (lines stmts).filterMap fun
    | key :: text :: _ => some (key, text)
    | _ => none
  (lines verdicts).filterMap fun
    | lang :: file :: range :: _ :: "LINKED" :: tables :: reads :: writes :: _ =>
      (texts.lookup (lang ++ "-" ++ file ++ "-" ++ range)).map fun t =>
        { text := collapse t, tables, reads, writes }
    | _ => none

/-- A description of one SQL effect site: its kind, place, the tables (from the statement's own text, with their role)
and the columns the sqlite resolution names for the same statement. -/
def effectLine (resolved : List Resolved) (owner : String) (site : String × String × Nat × String) : String :=
  let (kind, file, line, text) := site
  if !kind.startsWith "sql." then s!"effect {kind} in {owner} at {file}:{line}" else
  let toks := SqlLinks.tokens text
  let tables := (SqlLinks.refsOf toks).map fun (n, r) => n ++ (if r == .read then "(read)" else "(write)")
  let cols := match resolved.find? (·.text == collapse text) with
    | some r => s!"reads {r.reads} writes {r.writes}"
    | none => "columns not resolved (the statement is not in the sqlite resolution)"
  s!"effect {kind} in {owner} at {file}:{line}: tables {",".intercalate tables}; {cols}"

/-- The coverage of the export: every member body, translated or refused by name, and the effects of the translated
bodies. -/
def coverage (recs : List Rec) (resolved : List Resolved) :
    List String × Nat × List (String × Nat) × List (String × String) × List String :=
  let owners := (recs.filter (·.tag == "body")).map (fun r => unhex (r.toks.getD 0 ""))
  let distinct := owners.foldl (fun (acc : List String) o => if acc.contains o then acc else acc ++ [o]) []
  let results := distinct.map fun o => (o, (translateAll recs o).map (·.1))
  let translated := results.filterMap fun p => match p.2 with | .ok f => some (p.1, f) | .error _ => none
  let refusals := results.filterMap fun p => match p.2 with
    | .error e => some (p.1, e)
    | .ok _ => none
  let counts := refusals.foldl (fun (acc : List (String × Nat)) p =>
    match acc.lookup p.2 with
    | some c => (acc.filter (·.1 != p.2)) ++ [(p.2, c + 1)]
    | none => acc ++ [(p.2, 1)]) []
  let top := counts.toArray.qsort (fun a b => a.2 > b.2 || (a.2 == b.2 && a.1 < b.1)) |>.toList
  let effects := translated.flatMap fun (o, f) => f.sql.map (effectLine resolved o)
  (translated.map (·.1), refusals.length, top, refusals, effects)

end CsharpExport.Layer3
