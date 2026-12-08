import Noema.Layer1.Bundle
import PythonPlugin.Blob
import PythonPlugin.Module
import PythonPlugin.Agree
import PythonPlugin.Census
import PythonPlugin.Link
import PythonPlugin.Layer2
import NoemaShell.Shell
import NoemaShell.FactStore
import Noema.Query.Link
import Noema.Query.Facts
/-!
# The Python plugin's tool (WG-6551)

`noema-python roundtrip BUNDLE`: decodes a `PYXB` bundle exported by the pinned CPython (`plugins/python/exporter`),
re-encodes every blob and the bundle, and reports whether the bytes are identical.  Reads a file only; run it under the
sandbox like any built program.
-/
open PythonPlugin

/-- Number of values in a constant, an AST node or a code object (fuel bounds the nesting). -/
def countF : Nat → PVal → Nat
  | 0, _ => 0
  | f + 1, v =>
    match v with
    | .tuple xs | .list xs | .frozenset xs | .code xs => 1 + (xs.map (countF f)).foldl (· + ·) 0
    | .node _ fs as => 1 + (fs.map (fun p => countF f p.2)).foldl (· + ·) 0 + (as.map (fun p => countF f p.2)).foldl (· + ·) 0
    | _ => 1

def textOf (b : ByteArray) : String := (String.fromUTF8? b).getD "?"

def roundtrip (path : System.FilePath) : IO UInt32 := do
  let raw ← IO.FS.readBinFile path
  match decodeBundle raw with
  | .error e => IO.eprintln s!"bundle: {e}"; return 1
  | .ok bundle =>
    let mut bad := 0
    let mut values := 0
    for e in bundle.entries do
      match decodeBlob e.blob with
      | .error err =>
        IO.eprintln s!"{textOf e.path}: {err}"; bad := bad + 1
      | .ok b =>
        if textOf b.pyVersion != "3.10.6" then
          IO.eprintln s!"{textOf e.path}: exported by Python {textOf b.pyVersion}, the pin is 3.10.6"; bad := bad + 1
        if b.path.data != e.path.data then
          IO.eprintln s!"{textOf e.path}: the blob names {textOf b.path}"; bad := bad + 1
        values := values + countF (b.sourceLen + 1000000) b.tree + countF (b.sourceLen + 1000000) b.code
        if (putBlob b).data != e.blob.data then
          IO.eprintln s!"{textOf e.path}: re-encoding differs"; bad := bad + 1
    let bundleSame := (putBundle bundle).data == raw.data
    IO.println s!"files {bundle.entries.length}, values {values}, blobs identical {bundle.entries.length - bad}, bundle identical {bundleSame}"
    return if bad == 0 && bundleSame then 0 else 1

/-- The decoded modules of a bundle: path, module. -/
def loadModules (path : System.FilePath) : IO (List (String × Blob × PythonPlugin.Module)) := do
  let raw ← IO.FS.readBinFile path
  match decodeBundle raw with
  | .error e => throw (IO.userError s!"bundle: {e}")
  | .ok bundle =>
    let mut out := []
    for e in bundle.entries do
      match decodeBlob e.blob with
      | .error err => throw (IO.userError s!"{textOf e.path}: {err}")
      | .ok b =>
        match PythonPlugin.moduleOf (b.sourceLen + 1000000) b.tree with
        | .error err => throw (IO.userError s!"{textOf e.path}: {err}")
        | .ok m => out := out ++ [(textOf e.path, b, m)]
    return out

def refusalText (r : PythonPlugin.Refusal) : String := s!"{r.name}@{r.line}:{r.col}"

/-- `translate BUNDLE`: every function of every module, translated or refused with each refusal named. -/
def translate (path : System.FilePath) : IO UInt32 := do
  let mods ← loadModules path
  let mut ok := 0
  let mut refused := 0
  for (p, _, m) in mods do
    let r := PythonPlugin.translateModule p m
    for e in r.moduleErrs do
      IO.println s!"{p}: module-level {refusalText e}"
    for f in r.fns do
      match f.defn with
      | some (id, _) => ok := ok + 1; IO.println s!"{p}:{f.line} {f.name}: translated as {id}"
      | none =>
        refused := refused + 1
        IO.println s!"{p}:{f.line} {f.name}: refused {", ".intercalate (f.errs.map refusalText)}"
  IO.println s!"functions translated {ok}, refused {refused}"
  return 0

/-- `agree BUNDLE RECORD`: every translated function on every recorded input, against CPython's recorded result. -/
def agree (path record : System.FilePath) : IO UInt32 := do
  let mods ← loadModules path
  let lines := (← IO.FS.readFile record).splitOn "
" |>.filter (· != "")
  let samples := lines.filterMap PythonPlugin.Sample.parse?
  if samples.length != lines.length then
    IO.eprintln s!"{lines.length - samples.length} record lines do not parse"
    return 1
  let mut defs : List (String × Noema.DefDecl) := []
  let mut owners : List (String × String) := []
  for (p, _, m) in mods do
    for f in (PythonPlugin.translateModule p m).fns do
      if let some (id, d) := f.defn then
        defs := defs ++ [(id, d)]
        owners := owners ++ [(f.name, id)]
  let P := PythonPlugin.programOf defs
  let mut bad := 0
  let mut checked := 0
  for (fnName, id) in owners do
    match defs.find? (·.1 == id) with
    | none => pure ()
    | some (_, d) =>
      let r := PythonPlugin.agreeFn P d id fnName samples
      checked := checked + r.inputs
      bad := bad + r.disagreements.length + (if r.typed then 0 else 1)
      IO.println s!"{id}: inputs {r.inputs}, disagreements {r.disagreements.length}, well typed {r.typed}"
      for (s, got) in r.disagreements.take 5 do
        IO.println s!"  {s.fn}({s.args}) CPython {s.result} Noema {got}"
  IO.println s!"inputs checked {checked}, disagreements {bad}"
  return if bad == 0 && checked > 0 then 0 else 1

/-- The file stem of a corpus path (`tests/acceptance/support.py` is `support`). -/
def stemOf (p : String) : String :=
  let base := (p.splitOn "/").getLast?.getD p
  if base.endsWith ".py" then String.ofList (base.toList.take (base.length - 3)) else base

/-- The uses and bindings of every file of a bundle. -/
def collectUses (path : System.FilePath) (provides : PythonPlugin.Provides) :
    IO (List PythonPlugin.Use × List String) := do
  let mods ← loadModules path
  let raw ← IO.FS.readBinFile path
  let bundle ← match decodeBundle raw with
    | .ok b => pure b
    | .error e => throw (IO.userError e)
  let stems := bundle.entries.map fun e => stemOf (textOf e.path)
  let mut us := []
  let mut importedModules := []
  for e in bundle.entries do
    match decodeBlob e.blob with
    | .error err => throw (IO.userError err)
    | .ok b =>
      let bs := PythonPlugin.binds (b.sourceLen + 1000000) b.tree {}
      us := us ++ PythonPlugin.uses (textOf e.path) stems provides.builtins bs (b.sourceLen + 1000000) b.tree
      for q in bs.modules do
        if !stems.contains ((q.splitOn ".").headD q) then importedModules := importedModules ++ [q]
  let _ := mods
  return (us, importedModules.eraseDups)

/-- `census-modules BUNDLE`: the imported standard-library modules (what `provides.py` is asked about), one per line. -/
def censusModules (path : System.FilePath) : IO UInt32 := do
  let (_, ms) ← collectUses path {}
  for m in ((ms.toArray.qsort (· < ·)).toList) do
    IO.println m
  return 0

/-- `census BUNDLE PROVIDES`: the standard-library census as TSV: `use` rows, then `module` rows. -/
def census (path provides : System.FilePath) : IO UInt32 := do
  let pv := PythonPlugin.Provides.parse (← IO.FS.readFile provides)
  let (us, ms) ← collectUses path pv
  let rs := PythonPlugin.rows us
  IO.println "# kind	item	uses	status	files"
  let mut unclassified := 0
  for r in rs do
    if r.status == "UNCLASSIFIED" then unclassified := unclassified + 1
    IO.println s!"{r.kind}	{r.item}	{r.count}	{r.status}	{",".intercalate r.files}"
  IO.println "# module	kind	needs"
  for m in ((ms.toArray.qsort (· < ·)).toList) do
    match pv.modules.find? (·.1 == m) with
    | some (_, k, n) => IO.println s!"module	{m}	{k}	{n}"
    | none => IO.println s!"module	{m}	not-asked	-"
  let std := rs.filter fun r => !r.item.startsWith "corpus:" && !r.item.startsWith "local:" && !r.item.startsWith "method:" && r.item != "dynamic-callee"
  IO.println s!"# items {rs.length}, standard-library and builtin items {std.length}, unclassified {unclassified}"
  return if unclassified == 0 then 0 else 1

/-- The kinds table of a grammar: `code TAB named TAB name` per line, as `nsyn-export kinds` prints it. -/
def readKinds (path : System.FilePath) : IO (Array (Bool × String)) := do
  let mut rows : Array (Nat × Bool × String) := #[]
  for line in (← IO.FS.readFile path).splitOn "
" do
    match line.trimAsciiEnd.toString.splitOn "	" with
    | [c, n, name] =>
      match c.toNat? with
      | some code => rows := rows.push (code, n == "1", name)
      | none => pure ()
    | _ => pure ()
  let mut out : Array (Bool × String) := Array.replicate rows.size (false, "?")
  for (c, n, name) in rows do
    out := out.modify c fun _ => (n, name)
  return out

/-- The layer-1 repository name the file objects are under (the corpus is the Quarry codebase). -/
def repoName : String := "quarry"

/-- `link BUNDLE NSYB KINDS`: every tree-sitter node of every file linked to the `ast` nodes it produces or to a named
reason, and every `ast` node linked back; the constructs with their keys.  Exit 1 when anything is unmapped. -/
def link (path nsyb kinds : System.FilePath) (verbose : Bool) : IO UInt32 := do
  let kt ← readKinds kinds
  let mods ← loadModules path
  let ents ← match Noema.Layer1.decodeBundle (← IO.FS.readBinFile nsyb) with
    | .ok e => pure e
    | .error e => throw (IO.userError s!"nsyb: {e}")
  let mut bad := 0
  let mut tsTotal := 0
  let mut exactTotal := 0
  let mut partTotal := 0
  let mut astTotal := 0
  let mut astUnlinkedTotal := 0
  let mut nConstructs := 0
  let mut kindRows : List PythonPlugin.KindRow := []
  -- the objects of the dialect (`PythonPlugin.Layer2`): constructs, their links down and up, and what they refer to
  let mut objs : Std.HashMap String Noema.DataVal := {}
  let mut constructIds : List String := []
  let mut astReasonCount : List (String × Nat) := []
  for (p, b, m) in mods do
    let tr := PythonPlugin.translateModule p m
    match ents.find? (·.path == p) with
    | none => IO.eprintln s!"{p}: no layer-1 tree"; bad := bad + 1
    | some e =>
      match Noema.Layer1.decode e.blob with
      | .error err => IO.eprintln s!"{p}: {err}"; bad := bad + 1
      | .ok tree =>
        let r := PythonPlugin.linkFile p tree kt b
        tsTotal := tsTotal + r.tsNodes
        astTotal := astTotal + r.astNodes
        exactTotal := exactTotal + r.exact
        partTotal := partTotal + r.part
        nConstructs := nConstructs + r.constructs.length
        for u in r.unmapped do IO.eprintln s!"UNMAPPED {u}"
        for u in r.codeProblems do IO.eprintln s!"CODE {p}: {u}"
        bad := bad + r.unmapped.length + r.codeProblems.length
        for u in r.astUnlinked do
          astUnlinkedTotal := astUnlinkedTotal + 1
          if u.contains "UNREASONED" then
            IO.eprintln s!"AST-UNLINKED {p}: {u}"
            bad := bad + 1
          let k := u
          astReasonCount := match astReasonCount.find? (·.1 == k) with
            | some _ => astReasonCount.map fun x => if x.1 == k then (x.1, x.2 + 1) else x
            | none => astReasonCount ++ [(k, 1)]
        for kr in r.kindRows do
          kindRows := match kindRows.find? (·.kind == kr.kind) with
            | some _ => kindRows.map fun x => if x.kind == kr.kind then
                { x with exact := x.exact + kr.exact, part := x.part + kr.part, unmapped := x.unmapped + kr.unmapped } else x
            | none => kindRows ++ [kr]
        objs := objs.insert (Noema.Layer1.fileId repoName p) (Noema.Layer1.strD p)
        for (k, kind, sl, sc, el, ec, _) in r.constructs do
          let dk := PythonPlugin.L2.kindOfClass kind
          let qual := ((k.splitOn ":").drop 1 |> ":".intercalate)
          let cid := PythonPlugin.L2.constructId k
          constructIds := constructIds ++ [cid]
          objs := objs.insert cid (PythonPlugin.L2.constructD dk p qual sl)
          -- columns of the contract count from 1; `ast` counts bytes from 0
          let down : Noema.Layer2.Down := .node (Noema.Layer1.fileId repoName p) 1 sl (sc + 1) el (ec + 1)
          let lk : Noema.Layer2.Link := ⟨"python-ast", dk, k, [down]⟩
          objs := objs.insert (Noema.Layer2.linkId "python-ast" k) lk.toD
          let bare := (qual.splitOn "#").headD qual
          let up? : Option Noema.Layer2.Up :=
            if dk == "module" then
              if tr.moduleErrs.isEmpty then none
              else some (.refused "python-ast.module" (",".intercalate (tr.moduleErrs.map (·.name)).eraseDups))
            else if dk == "function" && !(bare.contains '.') then
              match tr.fns.find? (·.name == bare) with
              | some f =>
                match f.defn with
                | some (id, _) => some (.defined id "python-ast.function")
                | none => some (.refused "python-ast.function" (",".intercalate (f.errs.map (·.name)).eraseDups))
              | none => some (.refused "python-ast.function" "not-a-top-level-function")
            else if dk == "function" then some (.refused "python-ast.construct" "nested-function")
            else some (.refused "python-ast.construct" dk)
          match up? with
          | some (.defined d _) => objs := objs.insert d (Noema.Layer1.strD d)
          | _ => pure ()
          match up? with
          | some u => objs := objs.insert (Noema.Layer2.upId "python-ast" k) (Noema.Layer2.Translation.mk "python-ast" k [u]).toD
          | none => pure ()
        if verbose then
          for (k, kind, sl, sc, el, ec, tk) in r.constructs do
            let qual := ((k.splitOn ":").drop 1 |> ":".intercalate)
            let up : String :=
              if kind == "module" then
                s!"refused python-ast.module {tr.moduleErrs.length} statements outside functions" ++
                  (if tr.moduleErrs.isEmpty then "" else " (" ++ ",".intercalate (tr.moduleErrs.map (·.name)).eraseDups ++ ")")
              else if kind == "FunctionDef" && !(qual.contains '.') then
                match tr.fns.find? (·.name == qual) with
                | some f =>
                  match f.defn with
                  | some (id, _) => s!"defined {id} python-ast.function"
                  | none => "refused python-ast.function " ++ ",".intercalate (f.errs.map (·.name)).eraseDups
                | none => "refused python-ast.function not-a-top-level-function"
              else if kind == "FunctionDef" then "refused python-ast.function nested-function"
              else s!"refused python-ast.construct {kind}"
            IO.println s!"construct	{k}	{kind}	{tk}	{sl}:{sc}-{el}:{ec}	{up}"
  IO.println "# tree-sitter kind	linked to ast	part of parent (reason in Link.partReasons)	unmapped"
  for r in (kindRows.toArray.qsort (fun a b => a.kind < b.kind)).toList do
    IO.println s!"kind	{r.kind}	{r.exact}	{r.part}	{r.unmapped}"
  IO.println "# ast class	reason no tree-sitter node of its own	count"
  for (k, n) in (astReasonCount.toArray.qsort (fun a b => a.1 < b.1)).toList do
    IO.println s!"ast	{k}	{n}"
  -- the contract's check of every construct (WG-6476), against the objects of this run
  let fetch := fun (id : String) => objs.get? id
  let mut problems : List String := []
  let mut cov : Noema.Layer2.Coverage := {}
  for cid in constructIds do
    match objs.get? cid with
    | some v =>
      problems := problems ++ Noema.Layer2.conformsOne PythonPlugin.L2.dialect fetch cid v
      cov := cov.add PythonPlugin.L2.dialect fetch cid v
    | none => pure ()
  for pr in problems.take 20 do IO.eprintln s!"CONFORM {pr}"
  bad := bad + problems.length
  let declProblems := Noema.Layer2.checkAll [PythonPlugin.L2.dialect]
  bad := bad + declProblems.length
  IO.println s!"conform: dialect python-ast: {cov.constructs} constructs, linked to a layer-1 node {cov.linked}, unlinked {cov.unlinked}, translated {cov.translated}, refused {cov.refused}, problems {problems.length}, declaration problems {declProblems.length}"
  IO.println s!"files {mods.length}, tree-sitter nodes {tsTotal} (linked to ast {exactTotal}, part of a parent {partTotal}), ast nodes {astTotal} (positioned ast nodes with no node of their own {astUnlinkedTotal}), constructs {nConstructs}, unmapped or unmatched {bad}"
  return if bad == 0 then 0 else 1


/-! ## Cross-language queries (WG-6596) -/

def qLine (k rel src dst how path : String) (line : Nat) : String :=
  "	".intercalate [k, rel, Noema.Query.escape src, Noema.Query.escape dst, how, Noema.Query.escape path, s!"{line}:1-{line}:1"]

/-- The effect class of a refused census status `refused:effect:<class>`. -/
def effectClass (status : String) : Option String :=
  if status.startsWith "refused:effect:" then some (status.drop "refused:effect:".length).toString else none

/-- `query BUNDLE NSYB KINDS PROVIDES [--db DB --repo R]`: the constructs of the bundle (committed with `--db`) and the facts of
its census uses (printed otherwise): a call of a function or class of the codebase is a `calls` edge between constructs,
a use of a library with an effect class an `effect` edge, a call whose callee Python decides at run time (a method of a value
of unknown type, a local, a dynamic callee) an unknown `calls`.  A use is placed at its line, in the innermost construct
holding it. -/
def pyQuery (path nsyb kinds provides : System.FilePath) (db : Option String) (repo : String) : IO UInt32 := do
  let kt ← readKinds kinds
  let mods ← loadModules path
  let pv := PythonPlugin.Provides.parse (← IO.FS.readFile provides)
  let (us, _) ← collectUses path pv
  let ents ← match Noema.Layer1.decodeBundle (← IO.FS.readBinFile nsyb) with
    | .ok e => pure e
    | .error e => throw (IO.userError s!"nsyb: {e}")
  -- (file, key, kind, sl, sc, el, ec) of every construct
  let mut cs : List (String × String × String × Nat × Nat × Nat × Nat) := []
  for (p, b, _) in mods do
    match ents.find? (·.path == p) with
    | none => IO.eprintln s!"{p}: no layer-1 tree"
    | some e =>
      match Noema.Layer1.decode e.blob with
      | .error err => IO.eprintln s!"{p}: {err}"
      | .ok tree =>
        let r := PythonPlugin.linkFile p tree kt b
        for (k, kind, sl, sc, el, ec, _) in r.constructs do
          cs := cs ++ [(p, k, PythonPlugin.L2.kindOfClass kind, sl, sc, el, ec)]
  match db with
  | some dbPath =>
    let specs : List Noema.Query.Spec := cs.map fun (p, k, dk, sl, sc, el, ec) =>
      let qual := ((k.splitOn ":").drop 1 |> ":".intercalate)
      { dialect := "python-ast", kind := dk, key := k, objId := PythonPlugin.L2.constructId k, typeId := PythonPlugin.L2.tConstruct
        value := PythonPlugin.L2.constructD dk p qual sl, path := p, sl, sc := sc + 1, el, ec := ec + 1 }
    let (dbh, sv) ← openServer dbPath
    let some snap := NoemaShell.FactStore.head? sv | do IO.eprintln "no head revision"; return 1
    let fetch (id : String) : Option Noema.DataVal := match snap.get? id with | some (.value vd) => some vd.val | _ => none
    let objs := Noema.Query.Spec.objects fetch (Noema.Layer1.fileId repo) specs
    match ← NoemaShell.FactStore.commitObjects (dbHooks dbh) sv (Noema.Layer2.typeObjects ++ PythonPlugin.L2.typeObjects ++ objs) "WG-6596: Python constructs and links" with
    | .error e => do IO.eprintln e; NoemaShell.Sqlite.close dbh; return 1
    | .ok _ => IO.println s!"committed {specs.length} constructs"
    NoemaShell.Sqlite.close dbh
    return 0
  | none =>
    let dn := "python-ast:"
    let stems := mods.map fun (p, _, _) => (p, stemOf p)
    for u in us do
      let owner := (cs.filter fun (p, _, _, sl, _, el, _) => p == u.file && sl ≤ u.line && u.line ≤ el).foldl
        (fun best c => match best with
          | none => some c
          | some b => if c.2.2.2.2.2.1 - c.2.2.2.1 < b.2.2.2.2.2.1 - b.2.2.2.1 then some c else best) none
      match owner with
      | none => pure ()
      | some (_, src, _, _, _, _, _) =>
        let s := dn ++ src
        let status := PythonPlugin.statusOf u.item
        if u.item.startsWith "corpus:" then
          let rest := (u.item.drop 7).toString
          let target : List String :=
            match rest.splitOn "." with
            | [m, n] =>
              (stems.filter (·.2 == m)).filterMap fun (f, _) => (cs.find? fun (p, k, _, _, _, _, _) => p == f && k == f ++ ":" ++ n).map (·.2.1)
            | _ =>
              match cs.find? fun (p, k, _, _, _, _, _) => p == u.file && k == u.file ++ ":" ++ rest with
              | some c => [c.2.1]
              | none => (cs.filter fun (_, k, _, _, _, _, _) => (k.splitOn ":").getLast? == some rest).map (·.2.1)
          match target with
          | [t] => IO.println (qLine "edge" "calls" s (dn ++ t) "census-name" u.file u.line)
          | [] => IO.println (qLine "unknown" "calls" s "" s!"`{u.item}` names no construct of the codebase" u.file u.line)
          | ts => IO.println (qLine "unknown" "calls" s (";".intercalate (ts.map (dn ++ ·))) s!"`{u.item}` names {ts.length} constructs" u.file u.line)
        else match effectClass status with
          | some e => IO.println (qLine "edge" "effect" s s!"effect:{e}:{u.item}" "census-status" u.file u.line)
          | none =>
            if u.item.startsWith "method:." then
              -- the receiver's type is not inferred: the call can reach the codebase's methods of that name, else only a library
              let attr := (u.item.drop 8).toString
              let cands := (cs.filter fun (_, k, _, _, _, _, _) => (((k.splitOn ":").drop 1 |> ":".intercalate).splitOn ".").getLast? == some attr).map fun c => dn ++ c.2.1
              IO.println (qLine "unknown" "calls" s (if cands.isEmpty then "library:*" else ";".intercalate cands)
                s!"`{u.item}`: the receiver's type is not inferred ({status}); {cands.length} constructs of the codebase have this name" u.file u.line)
            else if u.item.startsWith "local:" || u.item == "dynamic-callee" then
              IO.println (qLine "unknown" "calls" s "" s!"`{u.item}`: the callee is chosen at run time ({status})" u.file u.line)
    return 0

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

def main (args : List String) : IO UInt32 := do
  match args with
  | ["roundtrip", p] => roundtrip p
  | ["translate", p] => translate p
  | ["agree", p, r] => agree p r
  | ["census-modules", p] => censusModules p
  | ["census", p, v] => census p v
  | ["link", p, n, k] => link p n k false
  | ["link", p, n, k, "-v"] => link p n k true
  | "query" :: p :: n :: k :: v :: rest => pyQuery p n k v (flagOf rest "--db") ((flagOf rest "--repo").getD "quarry")
  | _ => IO.eprintln "usage: noema-python roundtrip BUNDLE"; return 2
