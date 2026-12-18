import LeanElab.Proof

/-! Compare the invariant parts of two independently replayed compiler records.
Only fields whose schema names an object are eligible for rekeying. -/
namespace LeanElab.RebindEvidence
open Noema Noema.Layer1 NoemaShell
open Noema.Json (J)

private abbrev Keys := Std.HashMap String String

private def mapped (ids : Keys) (k : String) : Except String String := do
  let some y := ids[k]? | throw s!"unmapped evidence reference {k}"
  return y

private def scope (ids : Keys) (t : String) (v : DataVal) : Except String DataVal := do
  let (members,layout) ← if t == Structural.legacyTy then pure (v,none) else do
    let some (ms,g) := Structural.Layout.decode v | throw "invalid structural layout"
    pure (ms,some g)
  let some ms := SourceSeq.unpack members | throw "invalid structural members"
  let keys ← ms.toArray.mapM fun m => do
    let .lit (.str k) := m | throw "invalid structural member"
    return strD (← mapped ids k)
  let some g := layout | return SourceSeq.pack keys
  let nodes ← g.nodes.mapM fun n => do
    if !n.tag.startsWith "lean.eval." then return n
    return {n with tag := ← mapped ids n.tag}
  return ({g with nodes} : Structural.Layout).encode (SourceSeq.pack keys)

/-- Both snapshots have already replayed their results and content digests.
Keep the source carriers too, including signedness lost on lowering. -/
def checkCall (ids : Keys) (a b : DataVal) : Except String Unit := do
  let .con t 0 [name,.lit (.str key),sig,checks] := a | throw "invalid original call"
  let .con u 0 [n,.lit (.str next),fresh,results] := b | throw "invalid regenerated call"
  unless t == u && name == n && (← mapped ids key) == next do throw "redirected call"
  if t == Finite.symbolicTy || t == Finite.tableTy then
    unless sig == fresh do throw "changed scalar carriers"
  else if t == Finite.projectionTy then
    unless sig == fresh && checks == results do throw "changed projection carriers"
  else if Structural.isTable t then
    unless (← scope ids t sig) == fresh do throw "changed structural carriers"
  else unless t == Finite.dataTy || t == Enumerated.tableTy do
    -- These two schemas derive every carrier from the checked program.
    throw s!"unsupported call schema {t}"

private def index (j : J) (k : String) : Except String Nat := do
  let some i := (j.get? k).bind J.getNat? | throw s!"invalid kernel index {k}"
  return i

private def fields (j : J) : Except String (List (String × J)) := do
  let .obj xs := j | throw "invalid kernel object"
  unless (xs.map Prod.fst).eraseDups.length == xs.length do throw "duplicate kernel field"
  return xs

private def references (terms : Array Nat) (keys : List String) (j : J) : Except String J := do
  let xs ← fields j
  for k in keys do
    unless (j.get? k).isSome do throw s!"missing kernel reference {k}"
  return .obj (← xs.mapM fun (k,v) => do
    unless keys.contains k do return (k,v)
    let some i := terms[← index j k]? | throw "unknown kernel term"
    return (k,.num i))

/-- LeanExport shares alpha-equivalent expressions. Splitting a shared
lambda can expose a different local spelling and insert a new name before
all later declarations. Validate that index, but compare binders by their
de Bruijn references, type, body and binder information. -/
private def binder (names : Array Nat) (v : J) : Except String J := do
  let _ ← references names ["name"] v
  return .obj ((← fields v).filter (·.1 != "name"))

private def expression (terms names : Array Nat) (op : String) (v : J) : Except String J := do
  match op with
  | "app" => references terms ["fn","arg"] v
  | "lam" | "forallE" => references terms ["type","body"] (← binder names v)
  | "letE" => references terms ["type","value","body"] (← binder names v)
  | "mdata" => references terms ["expr"] v
  | "proj" => references terms ["struct"] (← references names ["typeName"] v)
  | "const" => references names ["name"] v
  | "bvar" | "natVal" | "strVal" | "sort" => pure v
  | _ => throw s!"unsupported kernel expression {op}"

private def declaration (names : Array Nat) (j : J) : Except String J := do
  let row ← references names (if (j.get? "induct").isSome then ["name","induct"] else ["name"]) j
  return .obj (← (← fields row).mapM fun (k,v) => do
    unless ["all","ctors","levelParams"].contains k do return (k,v)
    let .arr xs := v | throw s!"invalid kernel names in {k}"
    let ids ← xs.mapM fun x => do
      let some n := x.getNat?.bind (fun i => names[i]?) | throw s!"unknown kernel name in {k}"
      return J.num n
    return (k,.arr ids))

private def family (terms names : Array Nat) (j : J) : Except String J := do
  let xs ← fields j
  return .obj (← xs.mapM fun (kind,items) => do
    unless ["types","ctors","recs"].contains kind do throw "unsupported kernel family"
    let .arr rows := items | throw "invalid kernel family"
    let rows ← rows.mapM fun row => do
      let row ← references terms ["type"] (← declaration names row)
      unless kind == "recs" do return row
      let some (.arr rules) := row.get? "rules" | throw "invalid kernel recursor"
      let rules ← rules.mapM fun r => do references terms ["rhs"] (← references names ["ctor"] r)
      return J.obj ((← fields row).map fun (k,v) => (k,if k == "rules" then .arr rules else v))
    return (kind,.arr rows))

private structure Intern where
  names : Std.HashMap Lean.Name Nat := {}
  expressions : Std.HashMap String Nat := {}

/-- Intern names structurally and expressions by their normalized fields.
Both tables are shared by the two exports. Level order stays fixed. -/
private def archive (initial : Intern) (target : String) (v : DataVal) :
    Except String (Intern × Array String × Nat) := do
  let .con t 0 [size,.lit (.bytes data)] := v | throw "invalid kernel archive"
  let some expected := natOf? size | throw "invalid kernel archive size"
  unless t == Proof.termsTy do throw "invalid kernel archive schema"
  let mut intern := initial.expressions
  let mut nameIds := initial.names
  let mut terms : Array Nat := #[]
  let mut names : Array Lean.Name := #[.anonymous]
  let mut canonical := #[0]
  let mut rows := #[]
  let mut edited := none
  let mut start := 0
  let mut count := 0
  for h : i in [:data.size] do
    if data[i] != 10 then continue
    let some line := String.fromUTF8? (data.extract start i) | throw "invalid kernel text"
    let j ← Json.parse line
    let xs ← fields j
    start := i + 1
    count := count + 1
    if (j.get? "ie").isSome then
      unless (← index j "ie") == terms.size do throw "invalid kernel term order"
      let [(op,body)] := xs.filter (·.1 != "ie") | throw "invalid kernel expression"
      let key := (J.obj [(op,← expression terms canonical op body)]).render
      let id := intern.getD key intern.size
      intern := intern.insert key id
      terms := terms.push id
      continue
    if (j.get? "in").isSome then
      unless (← index j "in") == names.size do throw "invalid kernel name order"
      let [(kind,part)] := xs.filter (·.1 != "in") | throw "invalid kernel name record"
      unless (← fields part).length == 2 do throw "invalid kernel name fields"
      let some pre := names[← index part "pre"]? | throw "invalid kernel name prefix"
      let n ← match kind with
        | "str" => do
          let some (.str s) := part.get? "str" | throw "invalid kernel name component"
          pure (Lean.Name.str pre s)
        | "num" => do pure (Lean.Name.num pre (← index part "i"))
        | _ => throw "unknown kernel name component"
      let id := nameIds.getD n (nameIds.size + 1)
      names := names.push n
      canonical := canonical.push id
      nameIds := nameIds.insert n id
      continue
    if (j.get? "il").isSome || (j.get? "meta").isSome then
      unless (j.get? "def").isNone && (j.get? "thm").isNone && (j.get? "inductive").isNone do
        throw "ambiguous kernel metadata"
      let row ← if (j.get? "param").isSome then references canonical ["param"] j else pure j
      rows := rows.push row.render
      continue
    let [(kind,entry)] := xs | throw "invalid kernel declaration"
    if kind == "inductive" then
      rows := rows.push (J.obj [(kind,← family terms canonical entry)]).render
      continue
    unless kind == "def" || kind == "thm" do throw s!"unsupported kernel declaration {kind}"
    let some n := names[← index entry "name"]? | throw "unknown kernel declaration name"
    let body ← references terms ["type","value"] (← declaration canonical entry)
    let mut decl ← fields body
    if n.toString == target then
      unless edited.isNone && kind == "def" do throw "ambiguous edited kernel declaration"
      edited := some (← index body "value")
      decl := decl.filter (·.1 != "value")
    rows := rows.push (J.obj [(kind,.obj decl)]).render
  let some body := edited | throw "missing edited kernel declaration"
  unless count == expected && start == data.size do throw "incomplete kernel archive"
  return (⟨nameIds,intern⟩,rows,body)

/-- Compare the original receipt after replacing only the source and graph
pins already checked by Proof.verifyStep, the typed references and the one
edited kernel body. All other member data stays in its original order. -/
def checkProof (ids : Keys) (snap : Snapshot) (target : Option String) (a b : DataVal) :
    Except String Unit := do
  let (old,obs) ← Proof.unpackObservations a
  let (fresh,_) ← Proof.unpackObservations b
  let .con schema 0 [mn,version,_,mode,imports,ds,terms,_,covered] := old | throw "invalid original proof"
  let .con _ 0 [_,_,sha,_,_,_,next,graph,_] := fresh | throw "invalid regenerated proof"
  if let some name := target then
    let (intern,xs,x) ← archive {} name terms
    let (_,ys,y) ← archive intern name next
    unless xs == ys do throw "changed unedited kernel declaration"
    if x == y then throw "stale edited kernel body"
  else unless terms == next do throw "changed kernel archive in unchanged source"
  let some members := SourceSeq.unpack ds | throw "missing proof members"
  let rows ← members.toArray.mapM fun row => do
    let .con t k [name,statement,axioms,links] := row | throw "invalid proof member"
    let some ls := SourceSeq.unpack links | throw "invalid proof links"
    let links ← ls.toArray.mapM fun link => do
      let .con ty 0 [.lit (.str key),_] := link | throw "invalid proof link"
      let id ← mapped ids key
      let some obj := snap.get? id | throw "missing proof link target"
      return DataVal.con ty 0 [strD id,strD (Repo.contentHex obj)]
    return DataVal.con t k [name,statement,axioms,SourceSeq.pack links]
  let expected := DataVal.con schema 0 [mn,version,sha,mode,imports,SourceSeq.pack rows,next,graph,covered]
  let observations ← obs.toArray.mapM fun o => do return {o with key := ← mapped ids o.key}
  unless Proof.withObservations expected observations == b do
    throw "changed proof statement, assumptions, role, provenance or links"

end LeanElab.RebindEvidence
