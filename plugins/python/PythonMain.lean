import PythonPlugin.Blob
import PythonPlugin.Module
import PythonPlugin.Agree
import PythonPlugin.Census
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

def main (args : List String) : IO UInt32 := do
  match args with
  | ["roundtrip", p] => roundtrip p
  | ["translate", p] => translate p
  | ["agree", p, r] => agree p r
  | ["census-modules", p] => censusModules p
  | ["census", p, v] => census p v
  | _ => IO.eprintln "usage: noema-python roundtrip BUNDLE"; return 2
