import Lean

/-!
# `noema-audit`: functional-core / imperative-shell and proof-integrity auditor

Loads the *compiled* environment of a root module (default `Noema`) and checks every
constant of the audited modules (the modules whose first name component is `Noema`, plus
the first component of `--root`, which lets the negative fixture be audited):

* axioms reachable from the constant must be among `propext`, `Classical.choice`,
  `Quot.sound` (`sorryAx` is reported as rule `sorry`, any other axiom as `axiom`);
* the constant is not `unsafe` (rule `unsafe`), `partial` (`partial`), `@[extern]`
  (`extern`), `@[implemented_by]` (`implemented_by`) or an `opaque` (`opaque`);
* the constant's type and value do not mention a denied constant (rules `io`,
  `unsafe-ref`, `debug`, `panic`).  Each audited constant is checked on its own
  references, so the check covers all of `Noema` transitively; library constants are
  checked by name against the deny list and not entered (their axioms are, see above);
* no audited module imports a `NoemaShell`, `NoemaTests` or `NoemaAuditFixture` module
  (rule `import`);
* every theorem in `manifest/theorems.d/*.json` and `manifest/theorems.json` exists as a
  theorem and has only approved axioms (rules `manifest-*`).

Run it as `lake exe noemaaudit [flags]` or `lake env .lake/build/bin/noema-audit.exe`
(`lake env` provides `LEAN_PATH` and the toolchain on `PATH`).  The JSON report goes to
stdout; the exit code is 0 iff there are no violations (or, with
`--expect-violations`, iff every listed rule was detected).
-/

open Lean

namespace NoemaShell.Audit

structure Config where
  root : Name := `Noema
  manifestDir : System.FilePath := "manifest"
  writeRegistry : Bool := false
  expect : List String := []

structure Violation where
  constant : String
  module : String
  rule : String
  detail : String

def Violation.toJson (v : Violation) : Json :=
  Json.mkObj [("constant", v.constant), ("module", v.module), ("rule", v.rule), ("detail", v.detail)]

def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Constants directly mentioned by a constant's type and value. -/
def usedConsts (ci : ConstantInfo) : Array Name :=
  let base := ci.type.getUsedConstants
  match ci.value? (allowOpaque := true) with
  | some v => base ++ v.getUsedConstants
  | none => match ci with
    | .inductInfo v => base ++ v.ctors.toArray
    | .ctorInfo v => base.push v.induct
    | .recInfo v => v.rules.foldl (init := base ++ v.all.toArray) fun acc r =>
        (acc.push r.ctor) ++ r.rhs.getUsedConstants
    | _ => base

/-- `(rule, why)` when the name is on the deny list. -/
def denyClass (n : Name) : Option (String × String) :=
  let root := n.getRoot
  let single := n.components.length == 1
  let lastS := match n with | .str _ s => s | _ => ""
  if root == `IO || root == `EIO || root == `BaseIO then some ("io", "IO-family constant")
  else if (`ST.Ref).isPrefixOf n || (`ST.Prim).isPrefixOf n || root == `StateRefT || root == `StateRefT' then
    some ("io", "mutable reference")
  else if single && [`unsafeCast, `unsafeIO, `unsafeBaseIO, `unsafeEIO, `ptrAddrUnsafe, `ptrEq,
      `withPtrAddrUnsafe, `withPtrEqUnsafe].contains n then some ("unsafe-ref", "unsafe primitive")
  else if single && lastS.startsWith "dbg" then some ("debug", "debug primitive")
  else if single && lastS.startsWith "panic" then some ("panic", "panic primitive")
  else if lastS.any (· == '!') && lastS != "!=" then some ("panic", "panicking accessor")
  else none

structure Ctx where
  env : Environment
  used : IO.Ref (Std.HashMap Name (Array Name))

/-- Axioms reachable from `start` (full transitive walk, including library constants). -/
def reachAxioms (c : Ctx) (start : Name) : IO (Array Name) := do
  let mut visited : Std.HashSet Name := {}
  let mut stack : Array Name := #[start]
  let mut axs : Array Name := #[]
  while !stack.isEmpty do
    let n := stack.back!
    stack := stack.pop
    if visited.contains n then continue
    visited := visited.insert n
    let some ci := c.env.find? n | continue
    if let .axiomInfo _ := ci then axs := axs.push n
    let cache ← c.used.get
    let us ← match cache[n]? with
      | some us => pure us
      | none =>
        let us := usedConsts ci
        c.used.modify (·.insert n us)
        pure us
    for u in us do
      unless visited.contains u do stack := stack.push u
  return axs

def modOfIdx (env : Environment) (i : Nat) : String := (env.header.moduleNames[i]!).toString

def forbiddenImportRoots : List Name := [`NoemaShell, `NoemaTests, `NoemaAuditFixture]

structure Entry where
  id : String
  obj : Json
  source : String

def readFragments (dir : System.FilePath) : IO (Array Entry × Array String × Array Violation) := do
  let mut entries : Array Entry := #[]
  let mut files : Array String := #[]
  let mut errs : Array Violation := #[]
  let mut paths : Array System.FilePath := #[]
  let fragDir := dir / "theorems.d"
  if ← fragDir.isDir then
    let es ← fragDir.readDir
    paths := (es.map (·.path)).filter (·.extension == some "json") |>.qsort (·.toString < ·.toString)
  let reg := dir / "theorems.json"
  if ← reg.pathExists then paths := #[reg] ++ paths
  for p in paths do
    files := files.push p.toString
    let s ← IO.FS.readFile p
    match Json.parse s with
    | .error e => errs := errs.push ⟨p.toString, "", "manifest-parse", e⟩
    | .ok j =>
      let arr := match j with
        | .arr a => some a
        | _ => (j.getObjVal? "theorems").toOption.bind (·.getArr?.toOption)
      match arr with
      | none => errs := errs.push ⟨p.toString, "", "manifest-parse", "expected a JSON array of theorem objects"⟩
      | some a =>
        for e in a do
          match e.getObjValAs? String "id" with
          | .ok id => entries := entries.push ⟨id, e, p.toString⟩
          | .error _ => errs := errs.push ⟨p.toString, "", "manifest-parse", "entry without string `id`"⟩
  return (entries, files, errs)

/-- Assemble `manifest/implementation.json`: every capability fragment in
`capabilities.d/*.json` (sorted by file name) plus the audit summary.  The
theorem registry is `manifest/theorems.json`. -/
def writeImplementation (dir : System.FilePath) (audit : Json) : IO Unit := do
  let capDir := dir / "capabilities.d"
  let mut caps : Array Json := #[]
  if ← capDir.pathExists then
    let es ← capDir.readDir
    let ps := (es.map (·.path)).filter (·.extension == some "json") |>.qsort (·.toString < ·.toString)
    for p in ps do
      match Json.parse (← IO.FS.readFile p) with
      | .ok (.arr xs) =>
        for x in xs do
          caps := caps.push (x.setObjVal! "source" (Json.str (p.fileName.getD "")))
      | _ => throw (IO.userError s!"malformed capability fragment {p}")
  let summary := Json.mkObj [
    ("modules_audited", audit.getObjValD "modules_audited"),
    ("constants_audited", audit.getObjValD "constants_audited"),
    ("violation_count", audit.getObjValD "violation_count")]
  let out := Json.mkObj [
    ("project", "noema"),
    ("theorem_registry", "manifest/theorems.json"),
    ("audit", summary),
    ("capabilities", Json.arr caps)]
  IO.FS.writeFile (dir / "implementation.json") (out.pretty ++ "
")

def usage : String :=
  "usage: noema-audit [--root <Module>] [--manifest-dir <dir>] [--write-registry]\n" ++
  "                   [--expect-violations rule1,rule2,...]\n" ++
  "run via `lake exe noemaaudit` (or `lake env .lake/build/bin/noema-audit.exe`)"

def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--root" :: m :: r, c => parseArgs r { c with root := m.toName }
  | "--manifest-dir" :: d :: r, c => parseArgs r { c with manifestDir := d }
  | "--write-registry" :: r, c => parseArgs r { c with writeRegistry := true }
  | "--expect-violations" :: l :: r, c =>
    parseArgs r { c with expect := (l.splitOn ",").filter (· != "") }
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def run (args : List String) : IO UInt32 := do
  if args.contains "--help" then
    IO.println usage
    return 0
  let cfg ← match parseArgs args {} with
    | .ok c => pure c
    | .error e =>
      IO.eprintln e
      IO.eprintln usage
      return 2
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := cfg.root }] {} (loadExts := true)
  let roots : List Name := [`Noema, cfg.root.getRoot]
  let names := env.header.moduleNames
  let audited : Array Nat := (Array.range names.size).filter fun i => roots.contains names[i]!.getRoot
  let ctx : Ctx := { env, used := ← IO.mkRef {} }
  let mut viols : Array Violation := #[]
  let mut nConsts := 0
  for i in audited do
    let md := env.header.moduleData[i]!
    let modName := modOfIdx env i
    for imp in md.imports do
      if forbiddenImportRoots.contains imp.module.getRoot && !roots.contains imp.module.getRoot then
        viols := viols.push ⟨modName, modName, "import", s!"imports forbidden module {imp.module}"⟩
    for ci in md.constants do
      nConsts := nConsts + 1
      let n := ci.name
      let push (rule detail : String) : Array Violation → Array Violation :=
        (·.push ⟨n.toString, modName, rule, detail⟩)
      -- Compiler artifacts that are not user-written escapes: the `_unsafe_rec` code-generation
      -- twin of a recursive definition (a real `partial def` is reported on its opaque base
      -- constant instead) and the `ctorIdx` / `ctorIdx._impl` pair Lean generates per inductive.
      let isUnsafeRec := match n with | .str _ "_unsafe_rec" => true | _ => false
      let isCtorIdxImpl := match n with | .str (.str _ "ctorIdx") "_impl" => true | _ => false
      let impl? := Compiler.getImplementedBy? env n
      let isCtorIdx := match n, impl? with
        | .str _ "ctorIdx", some f => f == Name.str n "_impl"
        | _, _ => false
      if ci.isUnsafe && !isUnsafeRec && !isCtorIdxImpl then
        viols := push "unsafe" "unsafe declaration" viols
      if ci.isPartial && !isUnsafeRec then viols := push "partial" "partial definition" viols
      if isExtern env n then viols := push "extern" "@[extern]" viols
      if let some f := impl? then
        unless isCtorIdx do viols := push "implemented_by" s!"@[implemented_by {f}]" viols
      if let .opaqueInfo v := ci then
        if !v.isUnsafe then
          if env.contains (Name.str n "_unsafe_rec") then viols := push "partial" "partial definition" viols
          else viols := push "opaque" "opaque constant" viols
      -- axioms
      for a in (← reachAxioms ctx n) do
        unless allowedAxioms.contains a do
          viols := push (if a == ``sorryAx then "sorry" else "axiom") s!"depends on axiom {a}" viols
      -- denied references (direct; every audited constant is checked, so this is transitive)
      let mut seen : Std.HashSet Name := {}
      for u in usedConsts ci do
        if seen.contains u then continue
        seen := seen.insert u
        if let some (rule, why) := denyClass u then
          viols := push rule s!"references {u} ({why})" viols
  -- manifest
  let (entries, files, perrs) ← readFragments cfg.manifestDir
  viols := viols ++ perrs
  let mut seenIds : Std.HashMap String String := {}
  let mut thmReport : Array Json := #[]
  let mut merged : Array (String × Json) := #[]
  for e in entries do
    let n := e.id.toName
    if let some prev := seenIds[e.id]? then
      if prev != e.source && !(prev.endsWith "theorems.json") then
        viols := viols.push ⟨e.id, "", "manifest-duplicate", s!"listed in {prev} and {e.source}"⟩
    seenIds := seenIds.insert e.id e.source
    let mut axNames : Array Name := #[]
    match env.find? n with
    | none => viols := viols.push ⟨e.id, "", "manifest-missing", s!"not found in environment ({e.source})"⟩
    | some ci =>
      if !(ci matches .thmInfo _) then
        viols := viols.push ⟨e.id, "", "manifest-not-theorem", s!"not a theorem ({e.source})"⟩
      axNames := (← reachAxioms ctx n).qsort Name.lt
      for a in axNames do
        unless allowedAxioms.contains a do
          viols := viols.push ⟨e.id, "", "manifest-axiom", s!"depends on unapproved axiom {a} ({e.source})"⟩
      if let some declMod := env.getModuleIdxFor? n then
        if let .ok m := e.obj.getObjValAs? String "module" then
          if m != modOfIdx env declMod.toNat then
            viols := viols.push ⟨e.id, m, "manifest-module",
              s!"declared in {modOfIdx env declMod.toNat} ({e.source})"⟩
    let axJson := Json.arr (axNames.map fun a => Json.str a.toString)
    thmReport := thmReport.push (Json.mkObj [("id", e.id), ("axioms", axJson)])
    merged := (merged.filter (·.1 != e.id)).push (e.id, e.obj.setObjVal! "axioms" axJson)
  if cfg.writeRegistry then
    let sorted := merged.qsort (·.1 < ·.1)
    IO.FS.writeFile (cfg.manifestDir / "theorems.json") ((Json.arr (sorted.map (·.2))).pretty ++ "\n")
  -- report
  let mut counts : Std.HashMap String Nat := {}
  for v in viols do counts := counts.insert v.rule (counts.getD v.rule 0 + 1)
  let countsJson := Json.mkObj ((counts.toList.toArray.qsort (·.1 < ·.1)).toList.map fun (k, v) => (k, toJson v))
  let found := counts.toList.map (·.1)
  let missing := cfg.expect.filter (!found.contains ·)
  let ok := if cfg.expect.isEmpty then viols.isEmpty else missing.isEmpty
  let report := Json.mkObj [
    ("root", cfg.root.toString),
    ("modules_audited", audited.size),
    ("constants_audited", nConsts),
    ("manifest_files", toJson files),
    ("manifest_theorems", Json.arr thmReport),
    ("violation_count", viols.size),
    ("violations_by_rule", countsJson),
    ("violations", Json.arr (viols.map Violation.toJson)),
    ("expected_rules", toJson cfg.expect),
    ("missing_expected_rules", toJson missing),
    ("ok", ok)]
  if cfg.writeRegistry then
    writeImplementation cfg.manifestDir report
  IO.println report.pretty
  return if ok then 0 else 1

end NoemaShell.Audit
