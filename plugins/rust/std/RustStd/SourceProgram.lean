import RustStd.Source
import RustStd.Load
import Noema.Graph.FastBytes
import Noema.Api.Codec

/-! An isolated package of checked model objects. Its identity covers the
compiler, the display-name table, and the exact ordered list of source digests.
No target-supplied definition is installed in the surrounding namespace. -/
namespace RustStd.Source
open Noema Noema.Layer1

private def inputTy := "model.sx.Input"
private def itemTy := "model.sx.Item"
private def programTy := "model.sx.Program"
def programTypes : List (ObjId × SemObject) :=
  [(inputTy,.type ⟨0,[⟨"File",[.str,.str,.int,.int]⟩]⟩),
   (itemTy,.type ⟨0,[⟨"Type",[.str,.bytes]⟩,⟨"Definition",[.str,.bytes]⟩,
     ⟨"Refusal",[.str,.str]⟩,⟨"Alias",[.str,.bytes,.str,.str]⟩]⟩),
   (programTy,.type ⟨0,[⟨"Package",[.str,.str,.str,SourceSeq.ty (.adt inputTy []),
     SourceSeq.ty (.adt itemTy [])]⟩]⟩)]

structure Package where
  obj : SemObject
  id : String
  defs : Nat
  types : Nat
  refusals : Nat
  counts : Std.HashMap String (Nat × Nat)

private def idMap (b : ByteArray) : Except String (Std.HashMap String String) := do
  let some s := String.fromUTF8? b | throw "invalid UTF-8 model identity table"
  let mut ids := {}
  for row in s.crlfToLf.splitOn "\n" do
    if row.isEmpty then continue
    let [display,id,_,_] := row.splitOn "\t" | throw "invalid model census row"
    if display.isEmpty || id.isEmpty then throw "empty model census identity"
    -- As in the native loader, later rows for a display name take precedence.
    ids := Std.HashMap.insert ids display id
  if ids.isEmpty then throw "empty model identity table"
  return ids

private abbrev Aliases := Std.HashMap Nat (String × String)

private def encodeItem (i : String) (o : SemObject) (origin : Option (String × String)) : Except String DataVal := do
  let code := Fast.encObjectBA o
  unless Fast.decodeCanonicalBA code == some o do throw s!"model {i} changed during kernel object readback"
  if let some (path,display) := origin then
    return .con itemTy 3 [strD i,bytesD code,strD path,strD display]
  let tag ← match o with
    | .type _ => pure 0
    | .defn _ => pure 1
    | _ => throw "invalid model object"
  return .con itemTy tag [strD i,bytesD code]

/-- An ordinary file may contain a named refusal table. Keep these rows as
data, distinct from the executable objects. Reject entries the native loader
would silently skip, and malformed function signatures before expansion. -/
private def classify (f : Sx) : Except String (Nat × Nat) := do
  match f with
  | .list [.atom "refuse",xs,.str why] =>
    let ps := match xs with | .list vs => vs | a => [a]
    if ps.isEmpty || why.isEmpty then throw "empty model refusal"
    for p in ps do
      let .str s := p | throw "model refusal expects string paths"
      if s.isEmpty then throw "empty model refusal path"
    return (0,ps.length)
  | .list (.atom "def" :: rest) =>
    let df ← parseDefForm rest
    if let .list [.atom "->"] := df.ty then throw "function signature lacks result"
    return (1,0)
  | .list (.atom "sames" :: .list [] :: _) | .list [.atom "patfn"] | .list [.atom "inout"] =>
    throw "empty model directive"
  | .list (.atom k :: _) =>
    unless ["type","same","sames","patfn","inout"].contains k do throw s!"unknown model form {k}"
    return (1,0)
  | _ => throw "expected a top-level model declaration"

/-- Only repeated aliases for the same display path have replacement semantics.
All emitted declarations, even earlier aliases, are checked against the final
program. A type, ordinary definition or unrelated path can never be hidden. -/
private def checkItems (p : Program) (entries : List (ObjId × SemObject)) (aliases : Aliases) :
    Except String (Std.HashMap ObjId Nat) := do
  let mut names : Std.HashMap ObjId Nat := {}
  for (id,o) in entries, i in [:entries.length] do
    if aliases.contains i then
      let .defn ⟨_,_,.ref _ _⟩ := o | throw s!"invalid alias body for {id}"
    if let some prev := names[id]? then
      let some (_,prior) := aliases[prev]? | throw s!"conflicting model identity {id}"
      let some (_,display) := aliases[i]? | throw s!"conflicting model identity {id}"
      unless prior == display do throw s!"conflicting display paths for {id}"
    names := names.insert id i
  for (id,o) in entries, i in [:entries.length] do
    unless names[id]? == some i do continue
    match o with
    | .defn d => unless p.def? id == some d do throw s!"effective model differs for {id}"
    | .type t => unless p.type? id == some t do throw s!"effective type differs for {id}"
    | _ => throw "unexpected model declaration"
  for (id,o) in entries do
    for dep in o.deps do
      unless names.contains dep || (p.eff? dep).isSome do throw s!"{id}: missing model dependency {dep}"
  if let (id,d) :: _ := Check.checkEntries p entries then throw s!"kernel rejected model {id}: {reprStr d}"
  return names

def programKey (o : SemObject) := "model.package:" ++ (Hash.contentIdOfBA o).hex

/-- Estimate a conservative bound before calling the native template expander
on untrusted input. Substitutions in this subset cannot create new templates
or introduce another variable. Unsupported metaprograms retain syntax. -/
private def templateSize : Nat → Sx → Except String Nat
  | 0,_ => throw "model nesting exceeds template limit"
  | _+1,.str s | _+1,.atom s => return s.utf8ByteSize+1
  | n+1,.list xs => do
    if let .atom head :: _ := xs then
      if head == "@each" || (head.contains '@' && head.contains '$') then
        throw "nested or computed model template"
    let mut total := 1
    for x in xs do total := total + (← templateSize n x)
    return total

private def expansionBound (forms : List Sx) : Except String Unit := do
  let mut bound := 0
  for form in forms do
    match form with
    | .list (.atom "@each" :: .list vars :: .list items :: body) =>
      for v in vars do
        let .atom name := v | throw "template variable must be an atom"
        unless name.startsWith "$" do throw "unsupported template variable spelling"
      let mut count := 0
      for x in body do count := count + (← templateSize 130 x)
      for item in items do
        let values := match item with | .list vs => vs | _ => [item]
        let mut width := 1
        for x in values do
          let value ← match x with
            | .str s | .atom s => pure s
            | _ => throw "nested model substitutions are unsupported"
          if value.contains '$' || value.contains '@' then throw "computed template substitution"
          width := max width value.utf8ByteSize
        bound := bound + width*count
        if bound > 16777216 then throw "model template expansion exceeds the checked budget"
    | _ => discard <| templateSize 130 form

def compile (compiler : String) (table : Option (String × ByteArray))
    (files : Array (String × ByteArray)) : Except String Package := do
  let ids ← match table with | some (_,b) => idMap b | none => pure {}
  let mut forms := #[]
  let mut origins := #[]
  let mut inputs := #[]
  let mut counts := {}
  for (path,b) in files do
    let src ← (read b).mapError fun msg => s!"{path}: {msg}"
    let (rebuilt,raw) ← write src
    unless rebuilt == b do throw s!"{path}: model source readback failed"
    expansionBound raw
    let expanded ← (expandList 4000 raw).mapError fun msg => s!"{path}: {msg}"
    let mut decls := 0
    let mut refused := 0
    for f in expanded do
      let (n,k) ← (classify f).mapError fun msg => s!"{path}: {msg}"
      decls := decls + n
      refused := refused + k
      forms := forms.push f
      match f with
      | .list [.atom "same",.str display,_] => origins := origins.push (path,display)
      | .list [.atom "sames",.list ps,_] =>
        for p in ps do
          let .str display := p | throw "invalid model alias name"
          origins := origins.push (path,display)
      | _ => pure ()
    counts := Std.HashMap.insert counts path (decls,refused)
    inputs := inputs.push (.con inputTy 0 [strD path,strD (Hash.sha256HexBA b),natD decls,natD refused])
  -- Apply the loader's convention rewrites first. They introduce helper
  -- definitions but preserve the order and identity of alias directives.
  let lowered ← expandInout (← expandPatfn forms.toList)
  let loaded ← load ids lowered
  let objs := ((loaded.types.toArray.qsort (fun a b => a.1 < b.1)).toList.map fun (i,t) => (i,SemObject.type t)) ++
              (loaded.defs.map fun (i,d) => (i,SemObject.defn d))
  let mut aliases : Aliases := {}
  let mut pos := loaded.types.length
  let mut ordinal := 0
  let entries := objs.toArray
  for f in lowered do
    let n := match f with
      | .list (.atom "same" :: _) => 1
      | .list (.atom "sames" :: .list ps :: _) => ps.length
      | _ => 0
    if let .list (.atom "def" :: _) := f then pos := pos+1
    for _ in [:n] do
      let some origin := origins[ordinal]? | throw "missing alias origin"
      let some (id,_) := entries[pos]? | throw "missing alias binding"
      unless id == idOf ids origin.2 do throw "model alias order differs from the loader"
      aliases := aliases.insert pos origin
      ordinal := ordinal+1
      pos := pos+1
  unless ordinal == origins.size && pos == entries.size do throw "model declaration accounting differs"
  discard <| checkItems loaded.program objs aliases
  let mut items := #[]
  for (i,obj) in entries, index in [:entries.size] do
    items := items.push (← encodeItem i obj aliases[index]?)
  for (path,reason) in loaded.refusals do
    items := items.push (.con itemTy 2 [strD path,strD reason])
  let (mapPath,mapSha) := match table with
    | some (p,b) => (p,Hash.sha256HexBA b)
    | none => ("","")
  let v := DataVal.con programTy 0 [strD compiler,strD mapPath,strD mapSha,SourceSeq.pack inputs,SourceSeq.pack items]
  let obj := SemObject.value ⟨.adt programTy [],v⟩
  return ⟨obj,programKey obj,loaded.defs.length,loaded.types.length,loaded.refusals.length,counts⟩

/-- Recover the isolated program. Check its full closure again before exposing
any particular definition, even when querying a single identifier. -/
def describe (obj : SemObject) (file sha : String) (name : Option String) : Except String Noema.Json.J := do
  let .value ⟨_,.con _ 0 [.lit (.str compiler),.lit (.str table),.lit (.str digest),inputs,items]⟩ := obj
    | throw "malformed model package"
  let some files := SourceSeq.unpack inputs | throw "invalid model member list"
  let some rows := SourceSeq.unpack items | throw "invalid model entries"
  let mut sources := #[]
  let mut found := false
  for row in files do
    let .con _ 0 [.lit (.str p),.lit (.str h),.lit (.int n),.lit (.int k)] := row | throw "invalid model source"
    if p == file && h == sha then found := true
    sources := sources.push (Noema.Json.J.obj [("path",.str p),("sha256",.str h),("forms",.num n),("refusals",.num k)])
  unless found do throw "source absent from the selected package"
  let mut entries := #[]
  let mut refs := #[]
  let mut definitions := 0
  let mut matches_ := #[]
  let mut aliases : Aliases := {}
  for row in rows do
    match row with
    | .con _ 2 [.lit (.str p),.lit (.str reason)] =>
      refs := refs.push (Noema.Json.J.obj [("path",.str p),("reason",.str reason)])
    | .con _ 3 [.lit (.str id),.lit (.bytes b),.lit (.str path),.lit (.str display)] =>
      let some o := Fast.decodeCanonicalBA b | throw "invalid stored model alias"
      aliases := aliases.insert entries.size (path,display)
      definitions := definitions+1
      entries := entries.push (id,o)
      if name == some id then matches_ := matches_.push (Api.encObject o)
    | .con _ k [.lit (.str id),.lit (.bytes b)] =>
      let some o := Fast.decodeCanonicalBA b | throw "invalid stored model declaration"
      match k,o with
      | 0,.type _ => pure ()
      | 1,.defn _ => definitions := definitions+1
      | _,_ => throw "wrong model declaration kind"
      entries := entries.push (id,o)
      if name == some id then matches_ := matches_.push (Api.encObject o)
    | _ => throw "invalid stored model entry"
  let effects := Authority.hostEffects.map fun (op,s) => (op,SemObject.effect s)
  let snap := Snapshot.ofList (entries.toList ++ effects)
  let effective ← checkItems snap.toProgram entries.toList aliases
  let mut bindings := #[]
  for (id,o) in entries, i in [:entries.size] do
    unless name.all (· == id) do continue
    let some (path,display) := aliases[i]? | continue
    let .defn ⟨_,_,.ref target _⟩ := o | throw "invalid alias"
    bindings := bindings.push (Noema.Json.J.obj [("id",.str id),("ordinal",.num i),("source",.str path),
      ("display",.str display),("target",.str target),("effective",.bool (effective[id]? == some i))])
  return .obj [("package",.str (programKey obj)),("compiler",.str compiler),("sources",.arr sources.toList),
    ("table",.str table),("tableSha256",.str digest),("definitions",.num definitions),
    ("types",.num (entries.size-definitions)),("refusals",.arr refs.toList),("matches",.arr matches_.toList),
    ("aliases",.arr bindings.toList),("shadowed",.num (entries.size-effective.size))]

end RustStd.Source
