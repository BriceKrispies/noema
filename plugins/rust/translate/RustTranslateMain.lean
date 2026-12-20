import NoemaShell.Shell
import RustTranslate.Census
import RustTranslate.Reach
import RustTranslate.Account
import RustTranslate.Export
import Codegen.FirstOrder
import Codegen.TypeScript
import RustTranslate.Corpus
import RustTranslate.Heap
import RustTranslate.Rules
import RustStd.Load
import RustStd.Sx
open RustTranslate

/-- The census table of the models (readable path to id), set by `loadStd`. -/
initialize stdIds : IO.Ref (Std.HashMap String String) ← IO.mkRef {}

/-- The standard-library models of WG-6442, loaded from `DIR/models/*.nm` with the census table `DIR/census/ids.tsv`. -/
def loadStd (dir : String) : IO RustStd.Loaded := do
  let mut files : List String := []
  for e in (← System.FilePath.readDir (dir ++ "/models")).toList do
    if e.path.toString.endsWith ".nm" then files := files ++ [e.path.toString]
  files := (files.toArray.qsort (· < ·)).toList
  let mut forms : List RustStd.Sx := []
  for f in files do
    match RustStd.readModels (← IO.FS.readFile f) with
    | .error e => throw (IO.userError s!"{f}: {e}")
    | .ok xs => forms := forms ++ xs
  let mut ids : Std.HashMap String String := {}
  for line in (← IO.FS.readFile (dir ++ "/census/ids.tsv")).splitOn "
" do
    match line.splitOn "	" with
    | disp :: id :: _ => ids := ids.insert disp id
    | _ => pure ()
  stdIds.set ids
  match RustStd.load ids forms with
  | .ok l => pure l
  | .error e => throw (IO.userError s!"models: {e}")

/-- The models, set by `--std DIR` before the command. -/
initialize stdModels : IO.Ref (Option RustStd.Loaded) ← IO.mkRef none

/-- What the translation needs of each model: the names of its type parameters and its type. -/
def modelSigs (l : RustStd.Loaded) : Std.HashMap String ModelSig :=
  let m := l.reg.defs.fold (fun m _ d => m.insert d.id { tparams := d.tparams, ty := d.ty }) {}
  -- the items that share the model of another (`sames`) are definitions only
  l.defs.foldl (fun (m : Std.HashMap String ModelSig) (id, d) =>
    if m.contains id then m else m.insert id { tparams := (List.range d.params).map toString, ty := d.ty }) m

def loadCrates (files : List String) : IO (Array RustMir.Crate) := do
  let mut cs : Array RustMir.Crate := #[]
  for f in files do
    let raw ← IO.FS.readBinFile f
    match RustMir.decode raw with
    | .ok c => cs := cs.push c
    | .error e => throw (IO.userError s!"{f}: refused at {e.pos}: {e.what}")
  return cs

def translationModels : IO (Option Account.Models) := do
  match ← stdModels.get with
  | some l =>
    let models := modelSigs l
    let byDisp := (← stdIds.get).fold (fun (m : Std.HashMap String String) disp id =>
      if models.contains ("rust.std." ++ id) then m.insert (normDisplay disp) ("rust.std." ++ id) else m) {}
    return some { signatures := models, byDisplay := byDisp }
  | none => return none

def loadAll (files : List String) : IO World := do
  return Account.prepareWorld (← loadCrates files) (← translationModels)

/-- One local translation decision per NMRX body record. Emit nothing on an invalid inventory. -/
def accountCmd (files : List String) : IO UInt32 := do
  if files.isEmpty then
    IO.eprintln "usage: noema-rust-translate [--std DIR] account FILE.nmrx..."
    return 2
  let report ← IO.ofExcept (Account.report (← loadCrates files) (← translationModels))
  IO.println report.compress
  return 0

/-- Emit a portable kernel snapshot. No workspace model can silently supply a missing body. -/
def snapshotCmd (args : List String) : IO UInt32 := do
  let (roots, sep) := args.span (· != "--")
  let "--" :: files := sep | throw (IO.userError "usage: snapshot BODY... -- FILE.nmrx...")
  if (← stdModels.get).isSome then throw (IO.userError "snapshot.models-unsupported")
  let result ← IO.ofExcept (Export.fromBodies (← loadCrates files) roots)
  IO.println result.compress
  return 0

/-- Consume only pinned canonical kernel bytes. No MIR, source files or agreement harness
are consulted. Each printed function can be joined to the input inventory by object id. -/
def typeScriptOfSnapshot (bytes : ByteArray) (expected : String) (bindings : List String) :
    Except String Lean.Json := do
  if bindings.isEmpty then throw "typescript.no-exports"
  if Noema.Hash.sha256HexBA bytes != expected then throw "snapshot.digest-mismatch"
  let raw := bytes.data.toList
  let some s := Noema.Canon.decodeSnapshot raw | throw "snapshot.invalid-encoding"
  unless Noema.Canon.encSnapshot s == raw do throw "snapshot.noncanonical"
  Export.check s
  let pairs ← bindings.mapM fun arg => do
    let name :: tail := arg.splitOn "=" | throw "typescript.binding: expected NAME=DEFINITION"
    let id := String.intercalate "=" tail
    if name.isEmpty || id.isEmpty then throw "typescript.empty-binding"
    return (id, name)
  let exports := pairs.mergeSort fun a b => a.2 ≤ b.2
  let (m, origins) ← Codegen.FirstOrder.lowerWithOrigins s.toProgram exports
  let publicNames := exports.map Prod.snd
  let source ← match Codegen.TypeScript.emitExports m publicNames with
    | .ok text => pure (Codegen.Text.render text)
    | .refused rs => throw ("typescript.refused: " ++ String.intercalate "; " (rs.map (·.text)))
  let symbols ← origins.mapM fun (name, id) => do
    let some obj := s.get? id | throw s!"typescript.missing-origin: {id}"
    return Lean.Json.mkObj [("name", .str name), ("id", .str id),
      ("content_id", .str (Noema.Hash.contentIdOf obj).hex), ("exported", .bool (publicNames.contains name))]
  return Lean.Json.mkObj [("schema", .str "noema.typescript.module.v1"),
    ("snapshot_id", .str (Noema.Hash.snapshotId s).hex), ("sha256", .str expected),
    ("symbols", Lean.toJson symbols), ("trusted", Lean.toJson Codegen.TypeScript.spec.trusted),
    ("source", .str source)]

def typeScriptCmd (file digest : String) (bindings : List String) : IO UInt32 := do
  if (← stdModels.get).isSome then throw (IO.userError "snapshot.models-unsupported")
  let result ← IO.ofExcept (typeScriptOfSnapshot (← IO.FS.readBinFile file) digest bindings)
  IO.println result.compress
  return 0

def pad (s : String) (n : Nat) : String := s ++ String.ofList (List.replicate (n - s.length) ' ')

def coverage (details : Nat) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut total : CrateReport := { crate := "total" }
  for ci in [0:w.crates.size] do
    let (r, _, _) := reportCrate w ci
    IO.println s!"{pad r.crate 16} bodies {r.bodies} translated {r.translated} refused {r.bodies - r.translated} defs {r.defs} adts {r.adts} (refused {r.adtsRefused})"
    for (n, c) in sortedCounts r.occ do
      IO.println s!"    {pad n 36} {c} occurrences, {r.inBodies.getD n 0} bodies"
    total := { total with
      bodies := total.bodies + r.bodies, translated := total.translated + r.translated, defs := total.defs + r.defs,
      adts := total.adts + r.adts, adtsRefused := total.adtsRefused + r.adtsRefused,
      occ := r.occ.fold (fun m k v => m.insert k (m.getD k 0 + v)) total.occ,
      inBodies := r.inBodies.fold (fun m k v => m.insert k (m.getD k 0 + v)) total.inBodies,
      details := r.details.fold (fun m k v => m.insert k (m.getD k 0 + v)) total.details }
  IO.println s!"TOTAL bodies {total.bodies} translated {total.translated} refused {total.bodies - total.translated} defs {total.defs} adts {total.adts} (refused {total.adtsRefused})"
  for (n, c) in sortedCounts total.occ do
    IO.println s!"    {pad n 36} {c} occurrences, {total.inBodies.getD n 0} bodies"
  if details > 0 then
    IO.println s!"DETAILS (top {details})"
    for (k, c) in (sortedCounts total.details).take details do
      IO.println s!"    {c} {k}"
  return 0

/-- How many refused bodies have each set of refusal names (what closing a group would buy). -/
def sets (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut m : Std.HashMap String Nat := {}
  for cv in w.crates do
    let t : TCtx := { w, cv, instances := {} }
    for b in cv.bodies do
      let o := translateBody t b
      if !o.refusals.isEmpty then
        let ns := (o.refusals.map (·.name)).eraseDups |>.toArray.qsort (· < ·) |>.toList
        let k := ", ".intercalate ns
        m := m.insert k (m.getD k 0 + 1)
  for (k, c) in (sortedCounts m).take 60 do IO.println s!"{c}  {k}"
  return 0

/-- Bodies refused for `name`, with the types of their locals that mention it (to see the shapes behind a refusal). -/
def refusedBodies (name : String) (n : Nat) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut shown := 0
  for cv in w.crates do
    let t : TCtx := { w, cv, instances := {} }
    for b in cv.bodies do
      if shown < n then
        let o := translateBody t b
        if o.refusals.any (·.name == name) then
          shown := shown + 1
          let p := (cv.def? b.def_).map (·.path) |>.getD "?"
          IO.println s!"{p}"
          for r in o.refusals.take 3 do IO.println s!"    {r.name}: {r.detail}"
          let mut k := 0
          for lc in b.locals do
            let st := showTy t 8 lc.ty
            if k < 6 && (st.splitOn "&mut").length > 1 then
              IO.println s!"    local {k}: {st}"
            k := k + 1
  return 0

/-- The algebraic types the rules refuse, and why. -/
def badAdtsCmd (files : List String) : IO UInt32 := do
  let w ← loadAll files
  for cv in w.crates do
    let t : TCtx := { w := { w with badAdts := {} }, cv }
    for a in cv.adts do
      match adtDecl t a with
      | .error e => IO.println s!"{(cv.def? a.def_).map (·.path) |>.getD "?"}: {e.name} {e.detail}"
      | .ok _ => pure ()
  return 0

/-- The standard-library items (by display path) whose unique path contains `sub`. -/
def defsCmd (sub : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut seen : Std.HashMap String Unit := {}
  for cv in w.crates do
    for d in cv.defs do
      if (d.cls == 2 || d.cls == 3) && (d.path.splitOn sub).length > 1 && !seen.contains d.path then
        seen := seen.insert d.path ()
        IO.println s!"{d.path}   [{d.display}]"
  return 0

/-- Interior-mutable standard types in use (what the heap part must cover). -/
def cells (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut m : Std.HashMap String Nat := {}
  for cv in w.crates do
    for t in cv.tys do
      match t with
      | .adt d _ =>
        match cv.defs[d]? with
        | some di => if interiorMutable di.path then m := m.insert di.path (m.getD di.path 0 + 1)
        | none => pure ()
      | _ => pure ()
  for (k, c) in sortedCounts m do IO.println s!"{c}  {k}"
  let mut seen : Std.HashMap String Unit := {}
  for cv in w.crates do
    for d in cv.defs do
      if d.cls == 2 && (d.path.startsWith "core::cell::" || d.path.startsWith "alloc::rc::") && !seen.contains d.path then
        seen := seen.insert d.path ()
        IO.println s!"DEF {d.path}   [{d.display}]"
  return 0

/-- Why is an algebraic type not Freeze: its non-Freeze field types. -/
def whyNonFree (path : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  for cv in w.crates do
    let t : TCtx := { w, cv }
    for (a, p) in cv.adts.zip cv.adtDefs do
      if p == path then
        for v in a.variants do
          for f in v.fields do
            if tyNonFree cv w.nonFree 64 f.ty then IO.println s!"{showTy t 6 f.ty}"
  return 0

/-- The standard-library types in use, with the number of type-table entries that mention each. -/
def stdTypesCmd (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let mut m : Std.HashMap String Nat := {}
  for cv in w.crates do
    for t in cv.tys do
      match t with
      | .adt d _ =>
        match cv.def? d with
        | some di => if di.cls == 2 then m := m.insert di.path (m.getD di.path 0 + 1)
        | none => pure ()
      | _ => pure ()
  for (k, c) in sortedCounts m do IO.println s!"{c} {k}"
  return 0

def instances : Std.HashMap String Unit := StandIn.instanceNames.foldl (fun m n => m.insert n ()) {}

def buildLib (w : World) (std : Option RustStd.Loaded := none) : Lib := Id.run do
  let mut lib : Lib := {}
  -- the models first: the translation's own definitions and types replace any of the same name
  match std with
  | some l =>
    for (n, d) in l.defs do lib := { lib with defs := lib.defs.insert n d }
    for (n, d) in l.types do lib := { lib with types := lib.types.insert n d }
  | none => pure ()
  for ci in [0:w.crates.size] do
    let (_, defs, types) := reportCrate w ci instances
    for (n, d) in defs do lib := { lib with defs := lib.defs.insert n d }
    for (n, d) in types do lib := { lib with types := lib.types.insert n d }
  for (k, _) in w.dyns.toList do
    match dynDecl w k with
    | .ok d => lib := { lib with types := lib.types.insert (dynName k) d }
    | .error _ => pure ()
  let (hts, hds) := heapLibrary (collectCellKeys w)
  for (n, d) in hts do lib := { lib with types := lib.types.insert n d }
  for (n, d) in hds do lib := { lib with defs := lib.defs.insert n d }
  return lib

/-- Primitive signature: every input and the output is a scalar or `&str`; the parameter and result type names. -/
def simpleSig (t : TCtx) (b : RustMir.Body) : Option (List String × String) :=
  match b.sig with
  | none => none
  | some sg =>
    let ok := fun (ix : Nat) =>
      match t.cv.tys[ix]? with
      | some .bool | some .char | some (.sint _) | some (.uint _) => true
      | some (.float k) => k.val == 1 || k.val == 2
      | some (.ref false e) => (match t.cv.tys[e]? with | some .str => true | _ => false)
      | some (.tuple []) => true
      | _ => false
    if sg.tys.all ok then
      let names := sg.tys.map (showTy t 4)
      some (names.dropLast, names.getLast?.getD "()")
    else none

/-- The candidates: free functions with scalar signatures that translate and whose reach is translated. -/
def candidates (w : World) (lib : Lib) : List Cand × List (String × String) := Id.run do
  let mut out : List Cand := []
  let mut missing : List (String × String) := []
  for cv in w.crates do
    let t : TCtx := { w, cv }
    -- the harness calls the workspace copy's crates; a registry crate in the world (`typenum`) is reached, not called
    if !cv.name.startsWith "nyn" then continue
    for b in cv.bodies do
      if b.kind.val == 11 && b.generics.params.isEmpty && b.generics.parentCount == 0 then
        match simpleSig t b with
        | some (ps, r) =>
          let p := ((cv.def? b.def_).map (·.path)).getD "?"
          -- a monomorphised instance (`<path>@<arguments>`) is reached through its callers, not called by the harness
          if !(p.contains '{') && !(p.contains '@') && lib.defs.contains ("rust." ++ p) then
            match lib.reach w ("rust." ++ p) with
            | .ok _ => out := { path := p, params := ps, ret := r } :: out
            | .error m => missing := (p, m) :: missing
        | none => pure ()
  return (out.reverse, missing.reverse)

def planText (cs : List Cand) (limit : Nat) : String := Id.run do
  let mut s := s!"seed {corpusSeed}
"
  for (c, i) in cs.zipIdx do
    s := s ++ s!"fn {i} {c.path} {",".intercalate c.params} {c.ret}
"
    for args in casesOf c limit do
      s := s ++ s!"case {i} {" ".intercalate args}
"
  return s

def corpusPlan (out : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let lib := buildLib w (← stdModels.get)
  let (cs, missing) := candidates w lib
  IO.println s!"candidates {cs.length}; excluded for a missing definition {missing.length}"
  let hist := missing.foldl (fun (m : Std.HashMap String Nat) (_, n) => m.insert n (m.getD n 0 + 1)) {}
  for (n, c) in (sortedCounts hist).take 60 do IO.println s!"    missing {c} {n}   [{w.stdDisplay.getD n ""}]"
  IO.FS.writeFile out (planText cs 120)
  return 0

def corpusRun (plan : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let lib := buildLib w (← stdModels.get)
  let P := lib.program w
  let text ← IO.FS.readFile plan
  let mut sigs : Std.HashMap Nat (String × List String) := {}
  -- does the function run threads (it reaches `scope@main`)?  Decided once per function, not per case
  let mut thrOf : Std.HashMap Nat Bool := {}
  let mut outLines : Array String := #[]
  for line in text.splitOn "
" do
    match line.splitOn " " with
    | "fn" :: i :: path :: ps :: _ =>
      let name := "rust." ++ path
      sigs := sigs.insert i.toNat! (name, if ps == "" then [] else ps.splitOn ",")
      let threads := w.heapBodies.contains path && (match lib.reach w name with
        | .ok names => names.any (fun n => (n.splitOn "scope@main").length > 1)
        | .error _ => false)
      thrOf := thrOf.insert i.toNat! threads
    | "case" :: i :: toks =>
      match sigs.get? i.toNat! with
      | some (name, ps) =>
        let lits := (ps.zip toks).mapM fun (p, t) => parseLit p t
        match lits with
        | some ls =>
          let t0 ← IO.monoMsNow
          let isH := w.heapBodies.contains (name.drop 5).toString
          -- a body that runs threads answers the same under every schedule, or is reported (WG-6545)
          let threads := thrOf.getD i.toNat! false
          let r := if !threads then callFn P name ls 20000000 isH else
            let rs := corpusSchedules.map fun sc => callFn P name ls 20000000 true (heapWithSchedule sc)
            if rs.all (· == rs.headD "") then rs.headD "" else "SCHEDULE-DEPENDENT " ++ "|".intercalate rs
          -- a definition that is missing is named (the first one the function reaches)
          let r := if r == "STUCK unknown definition" then
              match lib.reach w name with
              | .error m => r ++ ": " ++ m
              | .ok _ => r
            else r
          outLines := outLines.push s!"{i} {" ".intercalate toks} => {r}"
          -- a slow case is named on stderr (the comparison reads stdout only)
          let t1 ← IO.monoMsNow
          if t1 - t0 > 5000 then IO.eprintln s!"slow case: {i} {name} {" ".intercalate toks}: {t1 - t0} ms"
        | none => outLines := outLines.push s!"{i} {" ".intercalate toks} => BADTOKEN"
      | none => pure ()
    | _ => pure ()
  IO.print ("
".intercalate outLines.toList ++ "
")
  IO.eprintln s!"functions run under {corpusSchedules.length} schedules: {(thrOf.toList.filter (·.2)).length}"
  return 0

/-- The standard-library models the reached, translated bodies of a reach file call and the library does not define:
each with the number of bodies that call it, most called first (`reach-missing <reach.tsv> files`). -/
def reachMissing (tsv : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let lib := buildLib w (← stdModels.get)
  let P := lib.program w
  let lines := (← IO.FS.lines tsv).toList.drop 1
  let reached : Std.HashMap String Unit := lines.foldl (fun m l =>
    match l.splitOn "	" with
    | p :: _ :: "translated" :: _ => m.insert ("rust." ++ p) ()
    | _ => m) {}
  let mut miss : Std.HashMap String (Std.HashMap String Unit) := {}
  let mut bodies : Std.HashMap String Unit := {}
  -- the owner of a block (`<path>::bbN`), and of a thread form (`<path>@thr`, WG-6545)
  let ownerOf := fun (name : String) =>
    let o := (name.splitOn "::bb").headD name
    if o.endsWith "@thr" then (o.dropEnd 4).toString else o
  for (name, d) in lib.defs.toList do
    let owner := ownerOf name
    let owner := if reached.contains owner then owner else name
    if reached.contains owner then
      for r in refsOf d.body do
        if r.startsWith "rust.std." && (P.def? r).isNone then
          miss := miss.insert r ((miss.getD r {}).insert owner ())
          bodies := bodies.insert owner ()
  let rows := miss.toList.map (fun (k, v) => (v.size, k)) |>.toArray.qsort (fun a b => a.1 > b.1 || (a.1 == b.1 && a.2 < b.2))
  -- the reached definitions the kernel rejects for another reason than a missing model
  let mut bad : Array String := #[]
  for (name, d) in lib.defs.toList do
    let owner := ownerOf name
    if reached.contains owner && !bodies.contains owner then
      match Noema.Check.infer P [] [] d.body with
      | .ok t => if t != d.ty then bad := bad.push s!"{name}: declared {d.ty} but body is {t}"
      | .error (.unknownDef _) | .error (.unknownType _) => pure ()
      | .error e => bad := bad.push s!"{name}: {(repr e).pretty 300}"
  IO.println s!"reached translated {reached.size}; calling a missing model {bodies.size}; missing models {rows.size}; ill-typed definitions {bad.size}"
  for (n, k) in rows do IO.println s!"{n}	{k}"
  for b in bad.qsort (· < ·) do IO.println s!"ILL {b}"
  return 0

/-- Print the definitions the rules made for the function at `path` (and its blocks). -/
def showFn (path : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let lib := buildLib w
  let names := lib.defs.toList.map (·.1) |>.filter fun n => n == "rust." ++ path || n.startsWith ("rust." ++ path ++ "::bb")
  for cv in w.crates do
    let t : TCtx := { w, cv, instances }
    for b in cv.bodies do
      if ((cv.def? b.def_).map (·.path)) == some path then
        for r in (translateBody t b).refusals do IO.println s!"REFUSED {r.name}: {r.detail}"
  for n in names.toArray.qsort (· < ·) do
    match lib.defs.get? n with
    | some d => IO.println s!"{n} params={d.params} : {d.ty}
  {d.body.fmt}"
    | none => pure ()
  return 0

/-- Kernel-check every translated definition: its body must have its declared type.  A call of a standard-library
model that the library does not define is counted apart (the models are the sibling task's). -/
def typecheck (n : Nat) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let lib := buildLib w (← stdModels.get)
  let P := lib.program w
  let mut ok := 0
  let mut stdMissing := 0
  let mut refusedCallee := 0
  let mut bad : List (String × String) := []
  for (name, d) in lib.defs.toList do
    match Noema.Check.infer P [] [] d.body with
    | .error (.unknownDef m) =>
      if m.startsWith "rust.std." then stdMissing := stdMissing + 1
      else refusedCallee := refusedCallee + 1
    | .error (.unknownType m) =>
      if m.startsWith "rust.std." then stdMissing := stdMissing + 1 else bad := (name, s!"unknownType {m}") :: bad
    | .error e => bad := (name, (repr e).pretty 400) :: bad
    | .ok t => if t == d.ty then ok := ok + 1 else bad := (name, s!"declared {d.ty} but body is {t}") :: bad
  IO.println s!"defs {lib.defs.size} typed {ok} uses-missing-std-model {stdMissing} calls-a-refused-body {refusedCallee} ill-typed {bad.length}"
  -- the kinds of failure, over all of them
  let mut kinds : Std.HashMap String Nat := {}
  for (_, why) in bad do
    let k := (why.splitOn " ").headD ""
    let k := if k.startsWith "Noema.Check.Diag.defArity" then s!"{k}" else k
    kinds := kinds.insert k (kinds.getD k 0 + 1)
  for (k, c) in sortedCounts kinds do IO.println s!"    {c} {k}"
  for (nm, why) in (bad.toArray.qsort (fun a b => a.1 < b.1)).toList.take n do
    IO.println s!"  {nm}: {why}"
  return 0

/-- The bodies reached from the entries (comma separated unique paths), and which of them the rules refuse (WG-6519).
Writes `OUT.tsv`: path, crate, status, refusal names, first refusal detail, the body that first reached it. -/
def reachCmd (out : String) (entries : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let ix := Impls.ofWorld w
  let all := entries.splitOn ","
  let es := all.filter (!·.startsWith "!")
  let skip := (all.filter (·.startsWith "!")).map (fun s => String.ofList (s.toList.drop 1))
  for e in es ++ skip do
    unless (bodyAt? w e).isSome do IO.eprintln s!"no body for entry {e}"; return 1
  let r := reach w ix es skip
  -- a skipped body that a reached body other than an entry calls: the skip would hide a real path
  for p in r.order do
    if !es.contains p then
      match bodyAt? w p with
      | some (cv, _, g, ls, bs) =>
        let wt := wantsOf w cv p g ls bs
        for b in wt.bodies do if skip.contains b then IO.println s!"WARNING skipped {b} is reached from {p}"
      | none => pure ()
  let mut lines : Array String := #["path	crate	status	refusals	detail	from"]
  let mut refused := 0
  let mut occ : Std.HashMap String Nat := {}
  let mut inB : Std.HashMap String Nat := {}
  let mut perCrate : Std.HashMap String (Nat × Nat) := {}
  let mut details : Std.HashMap String Nat := {}
  for p in r.order do
    match bodyAt? w p with
    | none => pure ()
    | some (cv, _, _, _, _) =>
      let t : TCtx := { w, cv }
      let o : Out := match w.body.get? p with
        | some l => match cv.bodies[l.idx]? with
          | some b => translateBody t b
          | none => {}
        | none =>
          match p.splitOn "::{promoted#" with
          | [owner, rest] => match w.promotedAt.get? (owner ++ "#" ++ String.ofList rest.toList.dropLast) with
            | some l => match cv.promoted[l.idx]? with
              | some pb => translatePromoted t pb
              | none => {}
            | none => {}
          | _ => {}
      let names := (o.refusals.map (·.name)).eraseDups
      let (a, b) := perCrate.getD cv.name (0, 0)
      perCrate := perCrate.insert cv.name (a + 1, b + (if names.isEmpty then 0 else 1))
      if !names.isEmpty then
        refused := refused + 1
        for n in names do inB := inB.insert n (inB.getD n 0 + 1)
        for e in o.refusals do
          occ := occ.insert e.name (occ.getD e.name 0 + 1)
          if e.detail != "" then
            let k := e.name ++ " | " ++ e.detail
            details := details.insert k (details.getD k 0 + 1)
      let det := (o.refusals.head?.map (·.detail)).getD ""
      lines := lines.push s!"{p}	{cv.name}	{if names.isEmpty then "translated" else "refused"}	{",".intercalate names}	{det}	{r.seen.getD p ""}"
  IO.FS.writeFile (out ++ ".tsv") ("
".intercalate lines.toList ++ "
")
  IO.println s!"REACHED {r.order.size} bodies (live heads {r.heads.size}); translated {r.order.size - refused}; refused {refused}"
  IO.println "PER CRATE (reached, refused)"
  for (c, (a, b)) in (perCrate.toList.toArray.qsort (fun x y => x.2.1 > y.2.1)).toList do
    IO.println s!"    {pad c 16} {a} {b}"
  IO.println "REFUSALS (bodies, occurrences)"
  for (n, c) in sortedCounts inB do IO.println s!"    {pad n 36} {c} bodies, {occ.getD n 0} occurrences"
  IO.println "TOP DETAILS"
  for (k, c) in (sortedCounts details).take 80 do IO.println s!"    {c} {k}"
  return 0

/-- The callee record of a def (signature and flattened bounds), as the translation reads it. -/
def calleeCmd (path : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  match w.calleeRec.get? path with
  | none => IO.println s!"no callee record for {path}"; return 1
  | some l =>
    match (w.crates[l.crate]?).bind fun cv => (cv.callees[l.idx]?).map (cv, ·) with
    | none => return 1
    | some (cv, r) =>
      let t : TCtx := { w, cv }
      IO.println s!"crate {cv.name}; params {r.generics.parentCount} parents + {r.generics.params.length}"
      match r.sig with
      | some sg => IO.println s!"sig {(sg.tys.map (showTy t 6)).toString}"
      | none => IO.println "no sig"
      for p in r.generics.preds do
        match p with
        | .trait pol d args =>
          IO.println s!"  trait {pol.val} {((cv.def? d).map (·.path)).getD "?"} {(args.map fun g => match g with | .ty ti => showTy t 6 ti | _ => "_").toString}"
        | .proj d args tm =>
          IO.println s!"  proj {((cv.def? d).map (·.path)).getD "?"} {(args.map fun g => match g with | .ty ti => showTy t 6 ti | _ => "_").toString} = {match tm with | .ty ti => showTy t 6 ti | _ => "_"}"
        | _ => IO.println "  other"
      match w.models.get? ("rust.std." ++ path) with
      | some m => IO.println s!"model {m.tparams} : {m.ty.fmt}"
      | none => IO.println "no model"
      return 0

/-- Every refusal of the bodies at the given paths (comma separated), with its detail: what stops each one. -/
def whyCmd (paths : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  -- instance paths hold commas: `|` separates the paths when it is present
  for p in (if (paths.splitOn "|").length > 1 then paths.splitOn "|" else paths.splitOn ",") do
    match bodyAt? w p with
    | none => IO.println s!"{p}: no body"
    | some (cv, _, _, _, _) =>
      let t : TCtx := { w, cv }
      match w.body.get? p with
      | some l => match cv.bodies[l.idx]? with
        | some b =>
          let o := translateBody t b
          IO.println s!"{p}: {o.refusals.length} refusals; effects {w.effs.getD p []}"
          for r in o.refusals do IO.println s!"    {r.name}: {r.detail}"
        | none => pure ()
      | none => IO.println s!"{p}: promoted"
  return 0

/-- The locals of the body at `path` with their Rust types, and the calls of its blocks (a debugging view). -/
def localsCmd (path : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  match w.body.get? path with
  | none => IO.println s!"{path}: no body"
  | some l =>
    match (w.crates[l.crate]?).bind fun cv => (cv.bodies[l.idx]?).map (cv, ·) with
    | none => pure ()
    | some (cv, b) =>
      let t : TCtx := { w, cv }
      for (lc, i) in b.locals.zipIdx do
        let kind := match cv.tys[lc.ty]? with
          | some (.closure cd a) => s!" (closure kind {closureKind? t cd a})"
          | _ => ""
        IO.println s!"local {i}: {showTy t 8 lc.ty}{kind}"
      for (blk, i) in b.blocks.zipIdx do
        match blk.term.kind with
        | .call _ _ d _ _ _ (.item f a) =>
          IO.println s!"bb{i} call {((cv.def? f).map (·.path)).getD "?"} {(a.filterMap fun g => match g with | .ty ty => some (showTy t 6 ty) | _ => none)} -> local {d.loc}"
        | _ => pure ()
  return 0

/-- Type-check the library's definitions whose names contain `sub` (a debugging view). -/
def tcCmd (sub : String) (files : List String) : IO UInt32 := do
  let w ← loadAll files
  let lib := buildLib w (← stdModels.get)
  let P := lib.program w
  for (name, d) in lib.defs.toList do
    if (name.splitOn sub).length > 1 then
      match Noema.Check.infer P [] [] d.body with
      | .ok t => if t != d.ty then IO.println s!"ILL {name}: declared {d.ty} but body is {t}" else IO.println s!"ok {name}"
      | .error e => IO.println s!"ILL {name}: {(repr e).pretty 300}"
  return 0

def main (args : List String) : IO UInt32 := do
  let args ← match args with
    | "--std" :: dir :: rest => do stdModels.set (some (← loadStd dir)); pure rest
    | _ => pure args
  match args with
  | "account" :: files => accountCmd files
  | "snapshot" :: args => snapshotCmd args
  | "typescript" :: file :: digest :: bindings => typeScriptCmd file digest bindings
  | "coverage" :: "--details" :: n :: files => coverage n.toNat! files
  | "coverage" :: files => coverage 0 files
  | "typecheck" :: n :: files => typecheck n.toNat! files
  | "reach-missing" :: tsv :: files => reachMissing tsv files
  | "refused" :: name :: n :: files => refusedBodies name n.toNat! files
  | "adts" :: files => badAdtsCmd files
  | "models" :: sub :: files => do
    let w ← loadAll files
    for (n, m) in w.models.toList do
      if (n.splitOn sub).length > 1 then IO.println s!"{n} {m.tparams.length} {m.ty.fmt}"
    return 0
  | "stdtypes" :: files => stdTypesCmd files
  | "defs" :: sub :: files => defsCmd sub files
  | "why" :: "--bodies" :: paths :: files => whyCmd paths files
  | "why" :: p :: files => whyNonFree p files
  | "cells" :: files => cells files
  | "sets" :: files => sets files
  | ["rules-run", f] => rulesRun f
  | "show" :: path :: files => showFn path files
  | "locals" :: path :: files => localsCmd path files
  | "tc" :: sub :: files => tcCmd sub files
  | "threads" :: files => do
    -- the bodies translated as thread computations (`World.withThreads`)
    let w ← loadAll files
    for (p, _) in w.thrBodies.toList do IO.println s!"{p}	{w.thrFrom.getD p "(seed)"}"
    return 0
  | "corpus-plan" :: out :: files => corpusPlan out files
  | "reach" :: out :: entries :: files => reachCmd out entries files
  | "callee" :: path :: files => calleeCmd path files
  | "corpus-run" :: plan :: files => corpusRun plan files
  | _ => do IO.eprintln "usage: noema-rust-translate [--std DIR] (coverage [--details N] | account) FILE.nmrx...\n       snapshot BODY... -- FILE.nmrx...\n       typescript SNAPSHOT SHA256 NAME=DEFINITION..."; return 2
