import TypeScriptPlugin.Export
import TypeScriptPlugin.Census
import TypeScriptPlugin.NumStr
import TypeScriptPlugin.JsCensus
import TypeScriptPlugin.JsAgree
import TypeScriptPlugin.JsRegexAgree
import TypeScriptPlugin.JsHeapVectors
import TypeScriptPlugin.Query
import TypeScriptPlugin.ProjectQuery
import TypeScriptPlugin.ProjectSource
import TypeScriptPlugin.NativeEdit
import TypeScriptPlugin.ProjectRuntime
import Noema.Lang.Gate
import NoemaShell.FactStore
import NoemaShell.Telemetry
import NoemaShell.Computation
/-!
# `noema-ts`: the TypeScript checker export, decoded and checked (WG-6541)

    noema-ts project-commit --db DB FILE   atomically publish project source objects and compiler query facts
    noema-ts project-verify --db DB FILE   compare the current revision with the checked project envelope
    noema-ts project-read --db DB --repo NAME [--file PATH]   print stored source models, writer outputs and revision

    noema-ts roundtrip EXPORT    decode, check the references, re-encode: the bytes must be identical
    noema-ts census EXPORT PROJECT
                                 the census: every node classified by the layer-3 verdict, every refusal with its
                                 JavaScript name and location
    noema-ts numbers FIXTURE     the JavaScript number and string fixture checked against the kernel's binary64 model
    noema-ts js-census EXPORT PROJECT OUT.tsv
                                 the JavaScript layer-3 census of the checked program; the l2.up rows go to OUT.tsv
    noema-ts js-agree EXPORT PROJECT CASES EXPECTED [--locked-realm]
      --locked-realm requires a host witness of frozen standard intrinsics on every module entry.
    noema-ts js-regex CASES EXPECTED PFX  (regex.cases.tsv: the RegExp agreement, WG-6621; PREFIX regex or mut)
                                 per-function agreement: the reference machine against the expectations (WG-6576)
    noema-ts js-literals NODE.tsv the numeric literal bits of Node against the translation's decimal reading

Both exit 1 when the export is not canonical or not well formed.
-/
open TypeScriptPlugin.Export TypeScriptPlugin.Census
open TypeScriptPlugin.JsTree TypeScriptPlugin.JsTranslate TypeScriptPlugin.JsCensus TypeScriptPlugin.JsAgree

/-! A checked edit replaces only objects in the original compiler inventory,
verified against one main-branch revision. The namespace is also scanned for
unexpected objects, never used as the original inventory of a checked edit. -/
namespace TypeScriptPlugin.ProjectCommand
open Noema NoemaShell
open ProjectQuery

private def head (sv : Api.Server) : Except String Revision := do
  let some r := sv.api.store.head Noema.Store.mainBranch | throw "missing main branch"
  let some revision := sv.api.store.getRev r | throw "missing main revision"
  return revision

private structure Inventory where
  name : String
  contents : Std.HashMap ObjId SemObject
  ids : Array ObjId
  reused : Nat

private def inventory (j : Lean.Json) (rev : Revision) (verified : Option String := none) (validate := false) : Except String Inventory := do
  let name ← j.getObjValAs? String "project"
  unless validName name do throw "invalid TypeScript project name"
  let base ← j.getObjValAs? Nat "base"
  unless base == rev.id do throw s!"stale project base {base}, current revision {rev.id}"
  if let .ok sid := j.getObjVal? "snapshot" then
    unless (← sid.getStr?) == rev.snapId.hex do throw "stale project snapshot"
  let source ← ProjectSource.encode j
  let tokenObjects := source.tokens.map fun (path,tokens) => QuerySources.tokenObject name path tokens
  let query ← j.getObjVal? "query"
  let graph ← objects name source.texts query
  let .ok payload := j.getObjVal? "runtime" | throw "missing checked runtime export"
  let result := ProjectRuntime.build name source.texts query payload
    (if verified == some name then some rev.snapshot else none)
  if validate then
    let expected := ProjectRuntime.build name source.texts query payload none true
    let same := match result, expected with
      | .ok (a,_), .ok (b,_) => a == b
      | .error a, .error b => a == b
      | _, _ => false
    unless same do throw "reuse mismatch: ts.project.runtime"
  let (runtime,reused) ← result
  let mut contents : Std.HashMap ObjId SemObject := {}
  let mut ids := #[]
  let anchors := source.texts.toList.map fun (path,_) => QuerySources.object (fileKey name path) path
  for (id,obj) in source.objects ++ graph ++ (QuerySources.tokenSchema :: tokenObjects.toList) ++
      (QuerySources.typeObject :: anchors) ++ Coherent.typeObjects ++ runtime do
    if let some previous := contents[id]? then
      unless previous == obj do throw s!"conflicting TypeScript compiler products for {id}"
      continue
    unless owned name id || obj.kind == "type" || id == JsHost.hostEff do
      throw s!"object outside TypeScript project: {id}"
    contents := contents.insert id obj
    ids := ids.push id
  let (sealKey,inventorySeal) := Coherent.seal (ProjectRuntime.unitId name) contents.toList
  return ⟨name,contents.insert sealKey inventorySeal,ids.push sealKey,reused⟩

private def verifyOriginal (original : Inventory) (snap : Snapshot) : Except String Unit := do
  for (id,obj) in original.contents do
    unless snap.get? id == some obj do throw s!"stored project differs from compiler output at {id}"
  for (id,_) in snap.entries do
    if owned original.name id && !original.contents.contains id then
      throw s!"stored project differs from compiler output: unexpected object {id}"

private def prepare (rev : Revision) (original? : Option Inventory) (next : Inventory) : Except String Txn := do
  let snap := rev.snapshot
  let name := next.name
  if let some original := original? then
    unless original.name == name do throw "base verification belongs to a different project"
    let previous ← ProjectRuntime.status name snap
    let current ← ProjectRuntime.status name (Snapshot.ofList next.contents.toList)
    if (← previous.getObjValAs? Bool "complete") && !(← current.getObjValAs? Bool "complete") then
      throw ("runtime.translation-regression: " ++ (← current.getObjValAs? String "refusal"))
  let mut ops : Array Op := #[]
  let mut authority := #[]
  let mut defs := #[]
  for id in next.ids do
    let some obj := next.contents[id]? | throw s!"missing compiler product {id}"
    if let some previous := snap.get? id then
      if previous == obj then continue
      unless owned name id do throw s!"shared schema changed: {id}"
      if let some original := original? then
        unless original.contents.contains id do throw s!"object outside original inventory: {id}"
      unless previous.kind == obj.kind do throw s!"unexpected stored object kind at {id}"
      authority := authority.push id
    else if original?.isSome && !owned name id then
      throw s!"checked edit adds a shared schema: {id}"
    if let .defn _ := obj then defs := defs.push id
    ops := ops.push (.put id obj)
  -- Only the explicit project import command can replace an entire namespace.
  -- A checked edit always enumerates deletions from the verified original.
  let before := match original? with
    | some original => original.ids
    | none => snap.entries.toArray.map Prod.fst
  for id in before do
    if owned name id && !next.contents.contains id then
      let some obj := snap.get? id | throw s!"missing project object {id}"
      let kind := if id.startsWith "ts.project.constant:" || id.startsWith "ts.runtime:" then "defn" else "value"
      unless obj.kind == kind do throw s!"unexpected stored object kind at {id}"
      if let .defn _ := obj then defs := defs.push id
      authority := authority.push id
      ops := ops.push (.remove id)
  -- Project products cannot add or replace gate notes, evidence or claims.
  let gates := Noema.Lang.requiredPropsOf snap defs.toList
  unless gates.problems.isEmpty do throw (String.intercalate "\n" gates.problems)
  return { branch := Noema.Store.mainBranch, base := rev.id, ops := ops.toList,
           author := "agent", role := "agent", message := "TypeScript compiler project " ++ name,
           authorizedChanges := authority.toList, protectedContracts := Txn.guardedIds snap,
           requiredProps := gates.required }

private def readEnvelope (file : String) : IO Lean.Json := Telemetry.span "ts.project.read-envelope" do
  let text ← if file == "-" then do
      (← IO.getStdin).getLine
    else IO.FS.readFile file
  IO.ofExcept (Lean.Json.parse text)

private def readFiles (db name : String) (file? : Option String) (withRows : Bool)
    (atRev : Option Nat := none) : IO (Nat × String × Array Lean.Json) := do
  unless validName name do throw (IO.userError "invalid TypeScript project name")
  -- Use the server's genesis initialization. Reopen its lazy headers so a fresh
  -- database reads the installed revision through the same path as an existing one.
  let (handle,_,_,_) ← openServerLazy db
  try
    let store ← orFail (NoemaShell.Store.openLazy handle)
    let some rev := atRev.orElse (fun _ => store.head Noema.Store.mainBranch) | throw (IO.userError "missing main branch")
    let some header := store.heads[rev]? | throw (IO.userError s!"missing project revision {rev}")
    let pre := fileKey name ""
    if atRev.isSome then
      -- Lazy headers and edits are read in separate transactions. An append
      -- between them can look like an edit without a revision. In that case
      -- reload both together, still selecting the original receipt's revision.
      match ← store.allEdits.run with
      | .ok _ => pure ()
      | .error (.persist .danglingEntries) =>
        let full ← orFail (NoemaShell.Store.loadStore handle)
        let some pinned := full.getRev rev | throw (IO.userError s!"missing project revision {rev}")
        let mut files := #[]
        for (id,obj) in pinned.snapshot.entries do
          if !id.startsWith pre then continue
          let path := (id.drop pre.length).toString
          if file?.isSome && file? != some path then continue
          files := files.push (← IO.ofExcept (ProjectSource.decode path obj withRows))
        return (rev,pinned.snapId.hex,files)
      | .error e => throw (IO.userError e.describe)
    let entries ← match file? with
      | none => orFail (store.withPrefix rev pre)
      | some path => do
        let id := fileKey name path
        let cid? ← orFail (store.cidOf rev id)
        pure (cid?.map (fun cid => #[(id,cid)]) |>.getD #[])
    let mut files := #[]
    for (id,cid) in entries do
      let obj ← orFail (store.object rev cid (keep := false))
      let path := (id.drop pre.length).toString
      files := files.push (← IO.ofExcept (ProjectSource.decode path obj withRows))
    return (rev,header.snapshotId,files)
  finally Sqlite.close handle

private def readProject (db name : String) (file? : Option String := none) (withRows := true) : IO Unit :=
  Telemetry.span "ts.project.read-source" do
    let (rev,sid,files) ← readFiles db name file? withRows
    IO.println (Lean.Json.mkObj [("project",.str name),("base",Lean.toJson rev),
      ("snapshot",.str sid),("files",.arr files)]).compress

private def commitReceipt (db : String) (product : Inventory) (rev : Nat) (changed readback : Bool) : IO Unit := do
  let name := product.name
  let info ← IO.ofExcept (ProjectRuntime.status name (Snapshot.ofList product.contents.toList))
  IO.println (Lean.Json.mkObj [("project",.str name),("rev",Lean.toJson rev),("changed",.bool changed),
    ("runtimeComplete",info.getObjValD "complete"),("runtimeRefusal",info.getObjValD "refusal"),
    ("reusedEffectSummaries",Lean.toJson product.reused)]).compress
  if readback then
    (← IO.getStdout).flush
    try Telemetry.span "ts.project.persisted-readback" do
      -- Use fresh persisted headers and verified objects, even on a no-op edit.
      let (_,_,files) ← readFiles db name none false (some rev)
      IO.println (Lean.Json.arr files).compress
    catch err => throw (IO.userError s!"edit committed at revision {rev}; checkout failed: {err}")

private def checkOrCommit (db file : String) (verify : Bool) (checked := false)
    (readback := false) : IO Unit := do
  let initial ← readEnvelope file
  let (handle,sv) ← openServer db
  try
    let rev ← IO.ofExcept (head sv)
    let version ← Sqlite.query handle "PRAGMA data_version" #[]
    let first ← IO.ofExcept (← Telemetry.spanPure (fun _ => "ts.project.inventory") fun _ => inventory initial rev)
    if verify || checked then
      IO.ofExcept (← Telemetry.spanPure (fun _ => "ts.project.verify-original") fun _ => verifyOriginal first rev.snapshot)
    if verify then
      IO.println (Noema.Json.J.obj [("project",.str first.name),("rev",.num rev.id),("verified",.bool true)]).render
      return
    let mut candidate := first
    if checked then
      -- A complete candidate line is the compiler's decision. On cancellation
      -- or a broken pipe no file or other channel can substitute a candidate.
      let line ← Telemetry.span "ts.project.wait-for-compiler" do (← IO.getStdin).getLine
      if line.isEmpty then return
      unless line.endsWith "\n" do throw (IO.userError "truncated checked edit candidate")
      let j ← IO.ofExcept (Lean.Json.parse line)
      let validate ← NoemaShell.Computation.validationEnabled
      candidate ← IO.ofExcept (← Telemetry.spanPure (fun _ => "ts.project.candidate") fun _ =>
        inventory j rev (some first.name) validate)
      Telemetry.attrNat "ts.runtime.reused-effect-summaries" (fun _ => candidate.reused)
    let original := if checked then some first else none
    let txn ← IO.ofExcept (← Telemetry.spanPure (fun _ => "ts.project.prepare") fun _ => prepare rev original candidate)
    Telemetry.attrNat "ts.project.changed-objects" (fun _ => txn.ops.length)
    if checked && (← Sqlite.query handle "PRAGMA data_version" #[]) != version then
      throw (IO.userError "store changed during checked edit")
    if txn.ops.isEmpty then
      let current ← orFail (NoemaShell.Store.openLazy handle)
      unless current.head txn.branch == some rev.id do throw (IO.userError "stale project revision")
      commitReceipt db candidate rev.id false readback
      return
    let store := sv.api.store
    let txn := { txn with time := store.clock }
    let r ← Telemetry.span "ts.project.publication" do
      let committed ← Telemetry.spanPure (fun _ => "ts.project.validate-commit") fun _ =>
        Txn.commitCoherent (ProjectRuntime.unitId first.name) Api.verifier sv.api.policy store txn
      let (updated,r) ← IO.ofExcept (committed.mapError fun rejection => (Api.encRejection rejection).render)
      -- Check branch heads, clock and revision count inside BEGIN IMMEDIATE.
      orFail (NoemaShell.Store.appendCommit handle store updated)
      pure r
    commitReceipt db candidate r true readback
  finally Sqlite.close handle

/-- Render a single verified source directly. Other option forms go through
the project's usual parser (including its diagnostics). -/
def showDirect? (args : List String) : Option (IO UInt32) := do
  let rec options (xs : List String) (acc : List (String × String)) := do
    match xs with
    | [] => some acc
    | k :: v :: rest =>
      guard (["--db","--repo","--file","--base"].contains k && !v.isEmpty && !v.startsWith "-" && (acc.lookup k).isNone)
      options rest ((k,v)::acc)
    | _ => none
  let opts ← options args []
  let db ← opts.lookup "--db"
  let repo ← opts.lookup "--repo"
  let file ← opts.lookup "--file"
  return do
    try
      let (rev,_,files) ← readFiles db repo (some file) false
      if let some base := opts.lookup "--base" then
        unless base == toString rev do throw (IO.userError "stale project revision")
      let some row := files[0]? | throw (IO.userError "show requires --file with an existing project-relative path")
      IO.print (← IO.ofExcept (row.getObjValAs? String "rendered"))
      return 0
    catch err =>
      IO.eprintln err.toString
      return 1

def runtime (db name : String) (args : List String) : IO UInt32 := do
  try
    unless validName name do throw (IO.userError "invalid project name")
    let (handle,sv) ← openServer db
    try
      let (rev,cmd) ← match args with
        | "--base" :: value :: rest => do
          let some n := value.toNat? | throw (IO.userError "invalid revision")
          let some r := sv.api.store.getRev n | throw (IO.userError "missing revision")
          pure (r,rest)
        | _ => do pure (← IO.ofExcept (head sv),args)
      let stamp := Lean.Json.mkObj [("revision",Lean.toJson rev.id),("snapshot",.str rev.snapId.hex),
        ("project",.str name)]
      if cmd == ["status"] then
        IO.ofExcept (ProjectRuntime.checkUnit rev.snapshot name)
        let metadata ← IO.ofExcept (ProjectRuntime.status name rev.snapshot)
        IO.println (metadata.mergeObj stamp).compress
      else
        let (program,rows,_) ← IO.ofExcept (← Telemetry.spanPure (fun _ => "ts.runtime.load") fun _ =>
          ProjectRuntime.load rev.snapshot name)
        let result ← Telemetry.span "ts.runtime.query" do
          match cmd with
          | ["semantic-diff", "--head", value, "--cases", path] =>
            unless args.head? == some "--base" do throw (IO.userError "explicit --base required")
            let some n := value.toNat? | throw (IO.userError "invalid head revision")
            let some other := sv.api.store.getRev n | throw (IO.userError "missing head revision")
            let (next, _, _) ← IO.ofExcept (ProjectRuntime.load other.snapshot name)
            let headStamp := Lean.Json.mkObj [("revision", Lean.toJson n), ("snapshot", .str other.snapId.hex),
              ("project", .str name)]
            IO.ofExcept (RuntimeQuery.semanticDiff program next (← IO.FS.readFile path) stamp headStamp)
          | ["branches", key] => IO.ofExcept (RuntimeQuery.branches program rows key none stamp)
          | ["branches", key, "--cases", path] =>
            IO.ofExcept (RuntimeQuery.branches program rows key (some (← IO.FS.readFile path)) stamp)
          | ["observe", "--cases", path] =>
            IO.ofExcept (RuntimeQuery.observe program (← IO.FS.readFile path) stamp)
          | _ => IO.ofExcept (RuntimeQuery.run program (rows.map fun row => row.mergeObj stamp) cmd)
        IO.print result
      return 0
    finally Sqlite.close handle
  catch e =>
    IO.eprintln s!"TypeScript runtime: {e}"
    return 1

def run (args : List String) : IO UInt32 := do
  try
    match args with
    | ["project-commit","--db",db,file] => checkOrCommit db file false
    | ["project-checked-edit","--db",db,"--stdin"] => checkOrCommit db "-" false true
    | ["project-checked-edit","--db",db,"--stdin","--readback"] => checkOrCommit db "-" false true true
    | ["project-verify","--db",db,file] => checkOrCommit db file true
    | ["project-read","--db",db,"--repo",name] => readProject db name
    | ["project-read","--db",db,"--repo",name,"--file",file] => readProject db name (some file)
    | ["project-read","--db",db,"--repo",name,"--source-only"] => readProject db name none false
    | ["project-read","--db",db,"--repo",name,"--file",file,"--source-only"] => readProject db name (some file) false
    | _ => throw (IO.userError "usage: noema-ts project-commit/project-verify --db DB FILE | project-read --db DB --repo NAME [--file PATH]")
    return 0
  catch err =>
    IO.eprintln s!"TypeScript project: {err}"
    return 1

end TypeScriptPlugin.ProjectCommand

namespace TsTel
open NoemaShell

/-- The probe that records the translation's phases as telemetry spans (WG-6711); off, the pure value alone. -/
def ioProbe (strict : Bool) : Probe IO where
  span := fun name attrs f => do
    if strict && name == "js.fixpoint.missed" then
      throw (IO.userError "reuse mismatch: js.fixpoint")
    if Telemetry.enabledRaw () then
      let id ← Telemetry.beginRaw name
      for (k, v) in attrs () do
        match v with
        | .s x => Telemetry.attrRaw k x
        | .n x => Telemetry.attrNumRaw k x.toUInt64
      let r := f ()
      Telemetry.endRaw id
      pure r
    else pure (f ())

/-- The translation of a tree, timed; the refusals counted by name (`ts.refusal <name>` counters). -/
def runTimed (t : Tree) (strict := false) (a : TreeAnalysis t := {}) : IO Run := do
  let r ← Telemetry.stage "ts.translate" (runM (ioProbe strict) t a)
  if Telemetry.enabledRaw () then
    Telemetry.count "ts.constructs" r.rows.length
    for (_, o) in r.rows do
      match o with
      | .ok _ => Telemetry.count "ts.translated" 1
      | .error e => Telemetry.count ("ts.refusal " ++ e.name) 1
  pure r

/-- The sizes of a decoded export as attributes of the open span. -/
def docAttrs (d : Doc) : IO Unit := do
  Telemetry.attrNat "files" (fun _ => d.files.length)
  Telemetry.attrNat "nodes" (fun _ => d.nodes.length)
  Telemetry.attrNat "types" (fun _ => d.types.length)
  Telemetry.attrNat "symbols" (fun _ => d.syms.length)

end TsTel

/-- A checker export identifies raw file bytes, before any text decoding.
An optional store lookup is scoped to the exact checked server snapshot. -/
abbrev StoredSource := String → Except String (Option ByteArray)

private def checkSource (f : FileRec) (path : String) (bytes : ByteArray) : IO Unit := do
  unless bytes.size == f.bytes && Noema.Hash.sha256HexBA bytes == f.sha256 do
    throw (IO.userError s!"compiler source mismatch: {path}")

/-- Read once. Only the bytes that passed the compiler and optional
layer-1 equality checks may enter the semantic tree. -/
def treeOf (d : Doc) (projectDir : String) (stored : StoredSource := fun _ => .ok none) :
    IO Tree := NoemaShell.Telemetry.stage "ts.tree" do
  let mut srcs : Array (Array UInt16) := #[]
  for f in d.files do
    let path := unitsStr f.path
    let s ← NoemaShell.Telemetry.span "ts.source" do
      NoemaShell.Telemetry.attr "path" (fun _ => path)
      let bytes ← IO.FS.readBinFile (projectDir ++ "/" ++ path)
      NoemaShell.Telemetry.attrNat "bytes" (fun _ => bytes.size)
      checkSource f path bytes
      if let some original ← IO.ofExcept (stored path) then
        unless original == bytes do throw (IO.userError s!"stored source mismatch: {path}")
      let some text := String.fromUTF8? bytes | throw (IO.userError s!"invalid UTF-8 source: {path}")
      pure text
    srcs := srcs.push (utf16Units s)
  NoemaShell.Telemetry.stagePure "ts.tree.index" fun _ => TypeScriptPlugin.JsModules.withAliasMemo (Tree.ofDoc d srcs)

/-- The export file decoded (`ts.export.read`, `ts.export.decode`, with the sizes). -/
private def readExport (path : String) : IO String :=
  NoemaShell.Telemetry.stage "ts.export.read" do
    let t ← IO.FS.readFile path
    NoemaShell.Telemetry.attrNat "bytes" (fun _ => t.utf8ByteSize)
    pure t

private def decodeExport (text : String) : IO (Except String Doc) :=
  NoemaShell.Telemetry.stage "ts.export.decode" do
    let r ← NoemaShell.Telemetry.spanPure (fun _ => "ts.export.decode.parse") fun _ => decode text
    if let .ok d := r then TsTel.docAttrs d
    pure r

def loadDoc (path : String) : IO (Except String Doc) := do
  decodeExport (← readExport path)

/-- The checked program as a tree, with the source text of each file read from the project directory. -/
def loadTree (exportPath projectDir : String) : IO (Except String Tree) := do
  match ← loadDoc exportPath with
  | .error e => return .error e
  | .ok d => return .ok (← treeOf d projectDir)

/-- The definitions that do not have their declared type under the program: named, or none. -/
def untyped (P : Noema.Program) (defs : List (Noema.DefId × Noema.DefDecl)) : List String :=
  defs.filterMap fun (p : Noema.DefId × Noema.DefDecl) =>
    match Noema.Check.infer P [] [] p.2.body with
    | .error diag => some s!"UNTYPED {p.1} {reprStr diag}"
    | .ok ty => if Noema.Ty.beq ty p.2.ty then none else some s!"UNTYPED {p.1} declared type mismatch"

/-!
# `noema-ts query-l2` and `noema-ts query-facts` (WG-6596)

    noema-ts query-l2 --db DB --repo NAME       commit the constructs of the stored TypeScript files, with their l2.link
    noema-ts query-facts --db DB --repo NAME    print the facts, for `noema-query commit-facts`

Both read the layer-1 trees of the `typescript` and `tsx` files of the repository from the store.
-/
namespace TsQueryCmd
open Noema Noema.Json Noema.Api NoemaShell NoemaShell.FactStore Noema.Layer1

def flagOf (args : List String) (name : String) : Option String :=
  match args.dropWhile (· != name) with
  | _ :: v :: _ => some v
  | _ => none

/-- The stored files of the repository whose grammar is TypeScript or TSX. -/
structure StoredFile where
  path : String
  expand : Unit → TypeScriptPlugin.Query.File
  original : Unit → Except String ByteArray

def prepareFiles (entries : List (ObjId × SemObject)) (repo : String) : List StoredFile := Id.run do
  let pre := "syn.file:" ++ repo ++ ":"
  let mut out : List StoredFile := []
  let mut kindsOf : Std.HashMap String (Array String) := {}
  for g in ["typescript", "tsx", "javascript"] do
    match entries.lookup (kindsId g) with
    | some (.value vd) =>
      match namesOf (vd.val.size + 1) vd.val [] with
      | some ns => kindsOf := kindsOf.insert g ns.toArray
      | none => pure ()
    | _ => pure ()
  for (id, o) in entries do
    if id.startsWith pre then
      match o with
      | .value vd =>
        match dataToTree vd.val with
        | some t =>
          if t.grammar == "typescript" || t.grammar == "tsx" || t.grammar == "javascript" then
            let path := (id.drop pre.length).toString
            let kinds := kindsOf.getD t.grammar #[]
            out := ⟨path, (fun _ => TypeScriptPlugin.Query.File.ofTree kinds path t),
              (fun _ => Noema.Layer1.printE 16 t)⟩ :: out
        | none => pure ()
      | _ => pure ()
  return out.reverse

def loadFiles (entries : List (ObjId × SemObject)) (repo : String) : List TypeScriptPlugin.Query.File :=
  (prepareFiles entries repo).map (·.expand ())

structure Item where
  name : String
  path : Option String
  pre : String

/-- Only stored files selected by this export can contribute syntax facts.
A missing tree contributes no facts. A present raw or configuration file
still supplies a byte identity, even when the grammar refused it. -/
private def storedSource (repo pre : String) (files : Std.HashMap String StoredFile)
    (index : Std.HashMap ObjId SemObject) : StoredSource := fun path => do
  let full := pre ++ path
  if let some file := files[full]? then return some (← file.original ())
  for id in [rawId repo full, configId repo full] do
    if let some (.value v) := index[id]? then
      if let some b := bytesOfObject? v.val then return some b
  return none

abbrev Report := String → String → StoredSource → Doc → IO Unit

private def process (db repo : String) (items : List Item) (commit : Bool) (out : Option String)
    (report : Option Report := none) (audit := false) : IO UInt32 := do
  let reads := fun id => (id : String).startsWith (fileId repo "") ||
    id.startsWith (rawId repo "") || id.startsWith (configId repo "") ||
    ["typescript", "tsx", "javascript"].any (fun g => id == kindsId g)
  let prepare := fun entries => Telemetry.stagePure "ts.l2.files" fun _ =>
    let files := prepareFiles entries repo
    (files, Std.HashMap.ofList (files.map fun f => (f.path, f)), Std.HashMap.ofList entries)
  try
    deriveBatch db "WG-6596: TypeScript constructs and links" reads prepare items Item.name fun (files, byPath, index) item => do
      let t0 ← IO.monoMsNow
      if let some dir := out then
        let marker := s!"{dir}/{item.name}.done"
        if ← System.FilePath.pathExists marker then IO.FS.removeFile marker
      let checker ← match item.path with
        | none => pure none
        | some ep => do
          let stored := storedSource repo item.pre byPath index
          let doc ← match report with
            | none => loadDoc ep
            | some consume => do
              let decoded ← Computation.handoff "compiler.document" (readExport ep)
                decode (consume item.name ep stored) audit "ts.export.decode" TsTel.docAttrs
              pure (.ok decoded)
          match doc with
          | .ok d =>
            let problems ← Telemetry.stagePure "ts.export.check" fun _ => d.check
            if let e :: _ := problems then throw (IO.userError s!"export: {e}")
            -- Combined reports already compared the very same checked
            -- source bytes with this snapshot before producing any rows.
            let mut srcs := #[]
            for f in d.files do
              let path := unitsStr f.path
              if let some bytes ← IO.ofExcept (stored path) then
                if report.isNone then checkSource f path bytes
                let some text := String.fromUTF8? bytes | throw (IO.userError s!"invalid UTF-8 source: {path}")
                srcs := srcs.push (utf16Units text)
              else srcs := srcs.push #[]
            Telemetry.stagePure "ts.l2.checker" fun _ => some (TypeScriptPlugin.Query.Checker.ofDoc d item.pre srcs)
          | .error e => throw (IO.userError s!"export: {e}")
      -- Validate every stored tree once. Expand only the checked program's
      -- syntax, in store order, and release it before the next program.
      let selected ← Telemetry.stagePure "ts.l2.expand" fun _ =>
        files.filterMap fun f => if checker.all (·.fileIdx.contains f.path) then some (f.expand ()) else none
      let (specs, lines) ← Telemetry.stagePure "ts.l2.analyse" fun _ => TypeScriptPlugin.Query.analyse selected checker
      let count := specs.length
      Telemetry.count "ts.l2.constructs" count
      Telemetry.attrNat "constructs" fun _ => count
      let objects ← if commit then do
          let fetch (id : ObjId) : Option DataVal := match index[id]? with | some (.value vd) => some vd.val | _ => none
          let objs ← Telemetry.stagePure "ts.l2.objects" fun _ => Noema.Query.Spec.objects fetch (fileId repo) specs
          pure (Noema.Layer2.typeObjects ++ TypeScriptPlugin.Query.typeObjects ++ objs)
        else pure []
      let publish : IO Unit := do
        if let some dir := out then
          let dest := s!"{dir}/{item.name}.tsv"
          IO.FS.writeFile (dest ++ ".tmp") (String.join (lines.map (· ++ "\n")))
          IO.FS.rename (dest ++ ".tmp") dest
          IO.FS.writeFile s!"{dir}/{item.name}.done" "committed\n"
        if commit then
          IO.println s!"{item.name}: committed {count} constructs of {files.length} files in {(← IO.monoMsNow) - t0} ms"
        else
          for l in lines do IO.println l
      pure { objects, publish }
    return 0
  catch e =>
    IO.eprintln e.toString
    return 1

def run (args : List String) (commit : Bool) : IO UInt32 := do
  let some db := flagOf args "--db" | do IO.eprintln "--db DB"; return 2
  process db ((flagOf args "--repo").getD "quarry")
    [⟨"program", flagOf args "--export", (flagOf args "--prefix").getD ""⟩] commit none

/-- A .done file reports publication only. Neither it nor file metadata
authorizes skipping a decode, a store check, or a transaction. -/
def batch (args : List String) (report : Option Report := none) : IO UInt32 := do
  let some db := flagOf args "--db" | do IO.eprintln "--db DB"; return 2
  let some list := flagOf args "--list" | do IO.eprintln "--list LIST"; return 2
  let out := flagOf args "--out"
  if out.isSome == args.contains "--commit-only" then
    IO.eprintln "specify either --out DIR or --commit-only"
    return 2
  let mut items := #[]
  for line in (← IO.FS.readFile list).splitOn "\n" do
    match (line.replace "\r" "").splitOn "\t" with
    | [""] => continue
    | [n, e, p] =>
      if n.isEmpty || e.isEmpty || n.contains '/' || n.contains '\\' || n.contains ':' then
        IO.eprintln "invalid program name or export path"
        return 2
      if report.isSome && (!(n.startsWith "l2-") || !(n.drop 3).toString.toNat?.isSome ||
          items.any (fun (x : Item) => x.name == n)) then
        IO.eprintln "expected unique l2-N program names for combined reports"
        return 2
      items := items.push (Item.mk n (some e) p)
    | _ => IO.eprintln "expected name TAB export TAB prefix"; return 2
  if let some dir := out then IO.FS.createDirAll dir
  process db ((flagOf args "--repo").getD "quarry") items.toList true out report (args.contains "--validate-reuse")

end TsQueryCmd

private def nativeView : IO UInt32 := do
  try
    let request ← IO.ofExcept (Lean.Json.parse (← (← IO.getStdin).getLine))
    let t ← IO.ofExcept (← NoemaShell.Telemetry.stagePure "ts.native.checked-input" fun _ =>
      TypeScriptPlugin.NativeEdit.tree request)
    let inputs : TreeAnalysis t := {}
    let run ← TsTel.runTimed t false inputs
    let view ← IO.ofExcept (← NoemaShell.Telemetry.stagePure "ts.native.elaborate" fun _ =>
      TypeScriptPlugin.NativeEdit.view t run request inputs)
    IO.println view.compress
    return 0
  catch e =>
    IO.eprintln e.toString
    return 1

private def projectFrontend (args : List String) : IO UInt32 :=
  NoemaShell.Telemetry.span "ts.project.launch-frontend" <| IO.FS.withTempDir fun dir => do
    let files : List (String × String) := [
      ("project/project.cjs",include_str "project/project.cjs"),("project/compiler.cjs",include_str "project/compiler.cjs"),
      ("project/rename.cjs",include_str "project/rename.cjs"),("project/symbols.cjs",include_str "project/symbols.cjs"),
      ("project/expression.cjs",include_str "project/expression.cjs"),
      ("project/native.cjs",include_str "project/native.cjs"),
      ("project/native-paths.cjs",include_str "project/native-paths.cjs"),
      ("project/native-reads.cjs",include_str "project/native-reads.cjs"),
      ("project/native-expressions.cjs",include_str "project/native-expressions.cjs"),
      ("project/native-agreement.cjs",include_str "project/native-agreement.cjs"),
      ("project/native-probes.cjs",include_str "project/native-probes.cjs"),
      ("project/native-typed.cjs",include_str "project/native-typed.cjs"),
      ("project/native-direct.mjs",include_str "project/native-direct.mjs"),
      ("agreement/driver.mjs",include_str "agreement/driver.mjs"),
      ("project/syntax.cjs",include_str "project/syntax.cjs"),("pins.json",include_str "pins.json"),
      ("export/preview.cjs",include_str "export/preview.cjs"),
      ("export/demand.cjs",include_str "../../runtime/demand/node.cjs"),
      ("export/pipe-transport.cjs",include_str "export/pipe-transport.cjs"),
      ("export/checked.cjs",include_str "export/checked.cjs"),
      ("export/compute.cjs",include_str "../../runtime/compute/node.cjs"),
      ("export/inputs.cjs",include_str "../../runtime/inputs/node.cjs"),
      ("export/tsexport.cjs",include_str "export/tsexport.cjs"),("export/telemetry.cjs",include_str "../../runtime/telemetry/node.cjs")]
    IO.FS.createDirAll (dir / "project")
    IO.FS.createDirAll (dir / "export")
    IO.FS.createDirAll (dir / "agreement")
    for (p,src) in files do IO.FS.writeFile (dir / p) src
    let child ← IO.Process.spawn {cmd := "node",args := #[(dir / "project/project.cjs").toString] ++
      args.toArray ++ #["--bin",(← IO.appPath).toString],env := #[("NODE_OPTIONS",none),("NODE_PATH",none)]}
    child.wait

private def projectHelp : String := r#"noema-ts project COMMAND --db DB --repo NAME [--base REV]

ingest --root DIR                    ingest a checked TypeScript project
  [--ts7 NODE_MODULES --preview NEW_DIR [--focus FILE] [--demand-ms N]]   publish read-only Datalog facts first
show --file PATH                     print one stored file as source
write --out NEW_DIR                  write the whole stored project
verify                               check stored source and compiler facts
rename --file PATH --symbol OLD --name NEW
replace-expression --file PATH --symbol ENCLOSING --old EXACT --expression NEW
edit --plan FILE [--out NEW_DIR]     apply ordered edits in one revision
set-constant --file PATH --symbol NAME --value JSON
observe --cases FILE | census        inspect the checked project
native-census                        list native definitions and edit candidates
native-export                        print the verified native runtime as Noema
runtime --db DB --repo NAME [--base REV] COMMAND
  status | export | read KEY | origins KEY | effects [KEY] | observe --cases FILE | branches KEY [--cases TSV]
  --base REV semantic-diff --head REV --cases TSV
  Query or execute a committed runtime without the compiler or a source checkout.
native-read --file PATH (--symbol NAME | --key KEY)
native-probe --file PATH --symbol NAME [--cases TSV]
native-preview --plan PLAN --cases TSV [--regression JSON]
native-apply --plan PLAN --cases TSV [--regression JSON] --receipt PREVIEW

Examples:
  noema-ts project show --db app.db --repo app --file src/config.ts
  noema-ts project edit --db app.db --repo app --plan edits.json --out edited
  Use --plan - to read a UTF-8 JSON array from standard input.

edits.json:
  [{"op":"rename","file":"src/config.ts","symbol":"limit","name":"maxCount"},
   {"op":"replace-expression","file":"src/config.ts","symbol":"maxCount","old":"10","expression":"20"}]

Each step selects a unique declaration by name in the current checked file.
For rename or replace-expression, use --at LINE:COLUMN (plan field "at")
instead of --symbol for one-based UTF-16 coordinates. Use --tslib DIR to
select the pinned TypeScript lib directory."#

/-- One immutable tree owns the dependency graph for both reports. Output and
    validation are consumers, never cache entries. -/
private def censusDecoded (path proj : String) (syntaxReport : Bool) (up : Option String)
    (audit : Bool) (result : Except String Doc) (stored : StoredSource := fun _ => .ok none) :
    IO UInt32 := do
  let .ok d := result | do
    if let .error e := result then
      if syntaxReport then IO.eprintln s!"CENSUS-FAIL decode: {e}"
      else IO.eprintln s!"JS-CENSUS-FAIL {e}"
    return 1
  if syntaxReport then
    let problems ← NoemaShell.Telemetry.stagePure "ts.export.check" fun _ => d.check
    if !problems.isEmpty then
      for p in problems do IO.eprintln s!"CHECK {p}"
      return 1
  let src ← NoemaShell.Computation.source (← treeOf d proj stored)
  let tree := src.node
  let validate := audit || (← NoemaShell.Computation.validationEnabled)
  -- One exact source owns its derived inputs. A source replacement
  -- rebuilds the entire package before either consumer can read it.
  let analyses ← tree.derive "ts.analysis" fun t => (⟨t, {}⟩ : Sigma TreeAnalysis)
  -- Observe the instrumented run once. Only its immutable result belongs
  -- to this report, never the IO action or a later compiler session.
  let p ← analyses.get
  let run ← TsTel.runTimed p.1 validate p.2
  let translated := (← NoemaShell.Computation.source run).node
  let verdicts ← analyses.zipWith translated "ts.verdicts" fun q r => verdictMap q.1 r q.2
  let _ ← NoemaShell.Telemetry.stage "ts.verdicts" verdicts.get
  let checked ← if validate then do
    let _ ← verdicts.get
    let t ← tree.fresh
    let expected ← NoemaShell.Telemetry.stagePure "ts.translate.full" fun _ => runFresh t
    let r ← translated.validate "ts.translate" sameRun (some (pure expected))
    let vs ← verdicts.validate "ts.verdicts"
      (fun a b => a.size == b.size && a.toList.all fun (k,v) => b[k]? == some v)
      (some (do return verdictMap (referenceTree t) expected))
    pure (some (r, vs))
  else pure none
  if syntaxReport then
    let vmap ← match checked with | some (_, vs) => pure vs | none => verdicts.get
    let verdictOf (n : NodeRec) : Verdict := (vmap.get? n.id).getD { cls := .lexical }
    let lines ← NoemaShell.Telemetry.stagePure "ts.census.report" fun _ => TypeScriptPlugin.Census.report path d verdictOf
    for l in lines do IO.println l
  if let some out := up then
    if syntaxReport then IO.println "NOEMA-JS-CENSUS-BEGIN"
    let t ← tree.get
    let r ← match checked with | some (r, _) => pure r | none => translated.get
    let rows := r.rows
    let defs := defsOf r
    let P := program defs
    let vmap ← match checked with | some (_, vs) => pure vs | none => verdicts.get
    let lines ← NoemaShell.Telemetry.stagePure "ts.jscensus.report" fun _ =>
      TypeScriptPlugin.JsCensus.report path t rows vmap ++ entryBlockers t r
    for l in lines do IO.println l
    let unty ← NoemaShell.Telemetry.stagePure "ts.typecheck" fun _ => untyped P defs
    for l in unty do IO.println l
    IO.FS.writeFile out (String.join (upRows rows |>.map (· ++ "\n")))
    IO.println s!"JS-CENSUS-OK upRows={rows.length} wrote {out}"
    return if unty.isEmpty then 0 else 1
  return 0

private def censusReports (path proj : String) (syntaxReport : Bool) (up : Option String) (audit := false) : IO UInt32 := do
  censusDecoded path proj syntaxReport up audit (← loadDoc path)

/-- Match the sandbox's per-stream cap (ffi/noema_sandbox.c, OUT_CAP)
when a report is directed to its own file within the batch. -/
private def reportStream (handle : IO.FS.Handle) : IO IO.FS.Stream := do
  let written ← IO.mkRef 0
  let reserve := fun (n : Nat) => do
    let size := (← written.get) + n
    if size > 256 * 1024 * 1024 then throw (IO.userError "sandbox.output-limit: census report")
    written.set size
  let stream := IO.FS.Stream.ofHandle handle
  return { stream with
    putStr := fun s => reserve s.utf8ByteSize *> stream.putStr s
    write := fun b => reserve b.size *> stream.write b }

/-- A native type failure is a reportable outcome, just as for standalone
census-both. A malformed export is fatal to the independent layer-2 check.
Only the batch has a process exit status. -/
private def checkedBatch (project dir : String) (args : List String) : IO UInt32 := do
  IO.FS.createDirAll dir
  let consume := fun (name path : String) (stored : StoredSource) (d : Doc) => NoemaShell.Telemetry.stage "ts.census.program" do
    NoemaShell.Telemetry.attr "program" fun _ => name
    let i := (name.drop 3).toString
    let stem := s!"{dir}/04-both-{i}"
    let code ← IO.FS.withFile (stem ++ ".out") .write fun stdout =>
      IO.FS.withFile (stem ++ ".err") .write fun stderr => do
        let result ← IO.withStdout (← reportStream stdout) <| IO.withStderr (← reportStream stderr) <|
          censusDecoded path project true (some s!"{dir}/up-{i}.tsv") (args.contains "--validate-reuse") (.ok d) stored
        stdout.flush
        stderr.flush
        return result
    NoemaShell.Telemetry.attrNat "status" fun _ => code.toNat
    IO.FS.writeFile (stem ++ ".status") s!"{code}\n"
  TsQueryCmd.batch args (some consume)

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args => do
  match args with
  | ["--help"] | ["-h"] => do
    IO.println "noema-ts project --help   read, query and edit a stored TypeScript project"
    IO.println "noema-ts roundtrip EXPORT | census EXPORT PROJECT | census-both EXPORT PROJECT UP.tsv | query-batch --db DB --repo R --list LIST (--out DIR | --commit-only) | checked-batch PROJECT DIR --db DB --repo R --list LIST (--out DIR | --commit-only)"
    IO.println projectHelp
    return 0
  | ["project"] | ["project","--help"] | ["project","-h"] => do
    IO.println projectHelp
    return 0
  | "project" :: "show" :: rest =>
    (TypeScriptPlugin.ProjectCommand.showDirect? rest).getD (projectFrontend ("show" :: rest))
  | "project" :: "runtime" :: "--db" :: db :: "--repo" :: name :: rest =>
    TypeScriptPlugin.ProjectCommand.runtime db name rest
  | "project" :: "runtime" :: "--repo" :: name :: "--db" :: db :: rest =>
    TypeScriptPlugin.ProjectCommand.runtime db name rest
  | "project" :: "runtime" :: _ => do
    IO.eprintln "usage: noema-ts project runtime --db DB --repo NAME [--base REV] COMMAND"
    return 2
  | "project" :: rest => projectFrontend rest
  | ["project-native-view"] => nativeView
  | "project-read" :: _ | "project-commit" :: _ | "project-verify" :: _ | "project-checked-edit" :: _ =>
    TypeScriptPlugin.ProjectCommand.run args
  | ["roundtrip", path] =>
    match ← loadDoc path with
    | .error e =>
      IO.eprintln s!"ROUNDTRIP-FAIL decode: {e}"
      pure 1
    | .ok d =>
      let problems := d.check
      if !problems.isEmpty then
        for p in problems do IO.eprintln s!"CHECK {p}"
        IO.eprintln s!"ROUNDTRIP-FAIL {problems.length} reference problem(s)"
        pure 1
      else
        let text ← IO.FS.readFile path
        if d.encode == text then
          IO.println s!"ROUNDTRIP-OK bytes={text.utf8ByteSize} files={d.files.length} nodes={d.nodes.length} types={d.types.length} symbols={d.syms.length} imports={d.imports.length} diags={d.diags.length}"
          pure 0
        else
          IO.eprintln "ROUNDTRIP-FAIL re-encoding differs from the input"
          pure 1
  | ["census", path, proj, "--validate-reuse"] => censusReports path proj true none true
  | ["js-census", path, proj, out, "--validate-reuse"] => censusReports path proj false (some out) true
  | ["census-both", path, proj, out, "--validate-reuse"] => censusReports path proj true (some out) true
  | ["census", path, proj] => censusReports path proj true none
  | ["census-both", path, proj, out] => censusReports path proj true (some out)
  | ["numbers", path] =>
    let text ← IO.FS.readFile path
    match TypeScriptPlugin.NumStr.check text with
    | .error e =>
      IO.eprintln s!"NUMBERS-FAIL {e}"
      pure 1
    | .ok (n, s) =>
      IO.println s!"NUMBERS-OK numbers={n} strings={s} selftest=ok"
      pure 0
  | ["js-census", exp, proj, out] => censusReports exp proj false (some out)
  | ["host-boundary", exp, proj, out] =>
    -- the host boundary the program compiles against (WG-6643): the globals and host-module bindings it refers to, from
    -- which the Node driver generates its recording stub host
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"HOST-BOUNDARY-FAIL {e}"
      pure 1
    | .ok t =>
      let lines := TypeScriptPlugin.JsHost.listing t (TypeScriptPlugin.JsHost.Boundary.of t)
      IO.FS.writeFile out (String.join (lines.map (· ++ "
")))
      IO.println s!"HOST-BOUNDARY-OK entries={lines.length} wrote {out}"
      pure 0
  | ["js-defs", exp, proj, out] =>
    -- the generated definitions of the translated functions, one per line: the byte-identity check (WG-6633)
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-DEFS-FAIL {e}"
      pure 1
    | .ok t =>
      let defs := defsOf (← TsTel.runTimed t)
      let lines := defs.map fun (id, d) => s!"{id}\t{(repr d).pretty 1000000000}"
      IO.FS.writeFile out (String.join (lines.map (· ++ "\n")))
      IO.println s!"JS-DEFS-OK definitions={defs.length} wrote {out}"
      pure 0
  | ["js-observe", exp, proj, cases] =>
    match ← loadTree exp proj with
    | .error e => IO.eprintln e; pure 1
    | .ok t =>
      let lowered ← TsTel.runTimed t
      let defs := defsOf lowered
      let P := withEntryOrders t (program defs)
      for line in caseLines (← IO.FS.readFile cases) do
        let some c := parseCase line | IO.eprintln "invalid observation input"; return 1
        let result := runCall P c.key c.args c.answers
        let extra : List (String × Noema.Json.J) := Id.run do
          unless result == "stuck:unknown definition" do return []
          let key := if c.key.startsWith "new:" then (c.key.drop 4).toString else c.key
          for (construct,r) in lowered.rows do
            if construct.key == key then
              if let .error e := r then
                return [("refusal",.str e.name),("location",.str (TypeScriptPlugin.JsCensus.locate t e.node))]
          return []
        IO.println (Noema.Json.J.obj ([("id",.str c.id),("key",.str c.key),("outcome",.str result)] ++ extra)).render
      return 0
  | ["js-agree", exp, proj, cases, expected] | ["js-agree", exp, proj, cases, expected, "--locked-realm"] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-AGREE-FAIL {e}"
      pure 1
    | .ok t =>
      let t := { t with lockedRealm := args.length == 6 }
      let result ← TsTel.runTimed t
      let defs := defsOf result
      let P := withEntryOrders t (program defs)
      if t.lockedRealm then
        let problems := untyped P defs
        if !problems.isEmpty then
          for l in problems do IO.eprintln l
          return 1
        if !sameRun result (runFresh t) then
          IO.eprintln "JS-AGREE-FAIL locked realm reference translation differs"
          return 1
        let ok := (result.rows.filter fun p => p.2.isOk).length
        IO.println s!"CONDITIONAL {TypeScriptPlugin.JsHost.lockedContract} host-relative={ok} refused={result.rows.length - ok}"
      let lines := caseLines (← IO.FS.readFile cases)
      match parseExpected lines (← IO.FS.readFile expected) with
      | .error e => IO.eprintln s!"JS-AGREE-FAIL {e}"; pure 1
      | .ok recorded =>
        let (n, bad) := agreeAll P lines recorded
        for b in bad do IO.println b
        IO.println s!"AGREE {n} of {lines.length} cases; disagreements {bad.length}"
        pure (if bad.isEmpty then 0 else 1)
  | ["js-regex", cases, expected, pfx] => do
      let lines := TypeScriptPlugin.JsRegexAgree.regexCaseLines (← IO.FS.readFile cases)
      match parseExpected lines (← IO.FS.readFile expected) with
      | .error e => IO.eprintln s!"JS-REGEX-FAIL {e}"; pure 1
      | .ok recorded =>
        let (n, bad, refused) := TypeScriptPlugin.JsRegexAgree.regexAgreeAll pfx lines recorded
        for b in bad do IO.println b
        for r in refused do IO.println r
        IO.println s!"AGREE {n} of {lines.length} regex cases; disagreements {bad.length}; refused {refused.length}"
        pure (if bad.isEmpty && refused.isEmpty then 0 else 1)
  | ["js-dump", exp, proj, name] =>
    match ← loadTree exp proj with
    | .error e =>
      IO.eprintln s!"JS-DUMP-FAIL {e}"
      pure 1
    | .ok t =>
      for n in t.nodes do
        if (n.kind == "FunctionDeclaration" || n.kind == "VariableDeclaration" || n.kind == "EnumDeclaration") && (t.nameSym? n.id).map t.symName == some name then
          for l in dump t n.id 0 do IO.println l
      pure 0
  | ["js-literals", nodeFile] =>
    let (n, bad) := literalCheck (caseLines (← IO.FS.readFile nodeFile))
    for b in bad do IO.println b
    IO.println s!"LITERALS {n} agree; disagreements {bad.length}"
    pure (if bad.isEmpty then 0 else 1)
  | "query-l2" :: r => TsQueryCmd.run r true
  | "query-facts" :: r => TsQueryCmd.run r false
  | "checked-batch" :: project :: dir :: r => checkedBatch project dir r
  | "query-batch" :: r => TsQueryCmd.batch r
  | _ =>
    IO.eprintln "usage: noema-ts --help | project --help | project-commit/project-verify --db DB FILE | project-read --db DB --repo NAME | roundtrip EXPORT | census EXPORT PROJECT | numbers FIXTURE | js-census EXPORT PROJECT OUT.tsv | js-agree EXPORT PROJECT CASES EXPECTED | host-boundary EXPORT PROJECT OUT | js-literals NODE.tsv | query-l2/query-facts --db DB --repo R --export E --prefix P | query-batch --db DB --repo R --list LIST (--out DIR | --commit-only) | checked-batch PROJECT DIR --db DB --repo R --list LIST (--out DIR | --commit-only)"
    pure 2
