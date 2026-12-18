import Lean
import LeanElab.Header
import NoemaShell.Shell
import Noema.Layer1.SourceSeq
import Noema.Layer1.Model

/-! Declaration index for a compiled Lean module. The module is replaced in one
transaction, so declarations removed between builds disappear with their edges.
The kernel export holds full terms; these records serve declaration queries. -/
namespace LeanElab
open Lean Noema Noema.Layer1 NoemaShell

/-- The declaration kinds, in constructor order of the stored `lean.elab.Declaration`. -/
def kinds := ["axiom", "definition", "theorem", "opaque", "quotient", "inductive", "constructor", "recursor"]

def termId := "lean.elab.ExportValue"
def fieldId := "lean.elab.ExportField"

def termTypes : List (ObjId × SemObject) :=
  [(termId, .type ⟨0, [⟨"Null", []⟩, ⟨"Bool", [.bool]⟩, ⟨"Int", [.int]⟩, ⟨"String", [.str]⟩,
     ⟨"Array", [SourceSeq.ty (.adt termId [])]⟩, ⟨"Object", [SourceSeq.ty (.adt fieldId [])]⟩]⟩),
   (fieldId, .type ⟨0, [⟨"Field", [.str, .adt termId []]⟩]⟩)]

/-- The toolchain the exporter needs: `LEAN_SYSROOT`, else the prefix `lean --print-prefix` reports. `noema` itself
links no toolchain runtime (WG-7048); only the exporter does, so only its launch carries this environment. -/
def toolchainPrefix : IO System.FilePath := do
  if let some d ← IO.getEnv "LEAN_SYSROOT" then
    unless d.isEmpty do return System.FilePath.mk d
  let o ← IO.Process.output {cmd := "lean", args := #["--print-prefix"]}
  unless o.exitCode == 0 do
    throw (IO.userError "the Lean toolchain is not available (set LEAN_SYSROOT or put `lean` on PATH): the Lean declaration index runs in the exporter `noema-lean-index`")
  return System.FilePath.mk o.stdout.trimAscii.toString

/-- Run the exporter executable `noema-lean-index`, next to this executable, with the toolchain's `bin` directory first on
`PATH` (its runtime libraries) and `LEAN_SYSROOT` set. -/
def exporterArgs (args : Array String) : IO IO.Process.SpawnArgs := do
  let some dir := (← IO.appPath).parent | throw (IO.userError "missing executable directory")
  let exe := (dir / "noema-lean-index").addExtension System.FilePath.exeExtension
  unless ← exe.pathExists do throw (IO.userError s!"missing the Lean index exporter {exe}")
  let sysroot ← toolchainPrefix
  let path := (← IO.getEnv "PATH").getD ""
  let sep := toString System.SearchPath.separator
  let newPath := (sysroot / "bin").toString ++ sep ++ path
  let env : Array (String × Option String) := #[("PATH", some newPath), ("LEAN_SYSROOT", some sysroot.toString)]
  return {cmd := exe.toString, args, env}

def exporterOutput (args : Array String) : IO IO.Process.Output := do
  IO.Process.output (← exporterArgs args)

private def items (v : DataVal) := (SourceSeq.unpack v).getD []

private def stringItems (d : DataVal) : List String := (items d).filterMap fun
  | .lit (.str s) => some s
  | _ => none

private partial def readExport : DataVal → Option Noema.Json.J
  | .con _ 0 [] => some .null
  | .con _ 1 [.lit (.bool b)] => some (.bool b)
  | .con _ 2 [.lit (.int i)] => some (.num i)
  | .con _ 3 [.lit (.str s)] => some (.str s)
  | .con _ 4 [xs] => return .arr (← (items xs).mapM readExport)
  | .con _ 5 [fs] => do
    let fields ← (items fs).mapM fun f => do
      let .con _ 0 [.lit (.str key), val] := f | none
      return (key, ← readExport val)
    return .obj fields
  | _ => none

private def row (mod : String) (d : DataVal) (p : Noema.Json.J) : Option Noema.Json.J := do
  let .con _ k [.lit (.str name), .lit (.str ty), body, .lit (.bool uns), ts, ds, range] := d | none
  let typeRefs := stringItems ts
  let refs := stringItems ds
  if let some n := Repo.param? p "name" then guard (name == n)
  if let some n := Repo.param? p "typeUses" then guard (typeRefs.contains n)
  if let some n := Repo.param? p "uses" then guard (refs.contains n)
  let span := match range with
    | .con _ 1 [.lit (.int a), .lit (.int b), .lit (.int c), .lit (.int e)] =>
      Noema.Json.J.arr [.num a, .num b, .num c, .num e]
    | _ => .null
  let hash := match body with
    | .con _ 1 [.lit (.int n)] => Noema.Json.J.str (toString n)
    | _ => .null
  return .obj [("module", .str mod), ("name", .str name), ("kind", .str (← kinds[k]?)),
    ("type", .str ty), ("bodyHash", hash), ("unsafe", .bool uns), ("range", span),
    ("typeUses", .arr (typeRefs.map .str)), ("uses", .arr (refs.map .str))]

private def indexedDecls (sv : Api.Server) (moduleName : Option String) : Array (String × DataVal) := Id.run do
  let mut declsFound := #[]
  let snap := (Repo.headSnapshot sv).getD Snapshot.empty
  for (id, obj) in snap.entries do
    if !id.startsWith "lean.elab.module:" then continue
    let .value v := obj | continue
    let .con _ 0 [.lit (.str mod), _, decls, _] := v.val | continue
    if let some m := moduleName then
      if m != mod then continue
    for d in items decls do declsFound := declsFound.push (mod, d)
  return declsFound

private def query (sv : Api.Server) (p : Noema.Json.J) : Noema.Json.J := Id.run do
  let mut rows := #[]
  for (mod, d) in indexedDecls sv (Repo.param? p "module") do
    if let some r := row mod d p then rows := rows.push r
  return .arr rows.toList

/-- Reverse reachability includes paths through ordinary definitions and terminates on recursive groups. -/
private def affectedTheorems (sv : Api.Server) (name : String) : Noema.Json.J := Id.run do
  let mut users : Std.HashMap String (Array String) := {}
  let mut theorems : Std.HashSet String := {}
  let decls := indexedDecls sv none
  for (_, d) in decls do
    let .con _ k [.lit (.str n), _, _, _, _, refs, _] := d | continue
    if k == 2 then theorems := theorems.insert n
    for dep in stringItems refs do users := users.insert dep ((users.getD dep #[]).push n)
  let mut queue := #[name]
  let mut seen : Std.HashSet String := {name}
  let mut result := #[]
  -- At most one dequeue per indexed declaration, plus the root if it is external.
  for i in [:decls.size + 1] do
    let some dep := queue[i]? | break
    if theorems.contains dep then result := result.push dep
    for n in users.getD dep #[] do
      unless seen.contains n do
        seen := seen.insert n
        queue := queue.push n
  return .arr ((result.qsort (· < ·)).toList.map .str)

private def writeHeader (v : DataVal) : Except String (String × String) := do
  let .con _ 0 [.lit (.bool isMod), entries, facts] := v | throw "invalid Lean header"
  let .con _ 1 [.lit (.str digest), .lit (.bool crlf), .lit (.bool eol)] := facts
    | throw "import-only writer has no verified layout for this file"
  let some imps := (items entries).mapM Header.readImport | throw "invalid stored import"
  let src := Header.render isMod imps crlf eol
  unless Noema.Hash.sha256HexBA src.toUTF8 == digest do throw "rendered header differs from indexed source"
  return (digest, src)

private def headerWriter : Noema.Ingest.IndependentWriter where
  name := "lean-header"
  inputs := fun path sha => if path.endsWith ".lean" then ["lean.elab.source:" ++ sha] else []
  write := fun snap path sha => do
    guard (path.endsWith ".lean")
    let obj ← snap.get? ("lean.elab.source:" ++ sha)
    return do
      let .value ⟨.adt ty [], v⟩ := obj | throw "invalid Lean header object"
      unless ty == Header.headerId do throw "wrong Lean header type"
      let (digest, src) ← writeHeader v
      unless digest == sha do throw "Lean header belongs to a different source"
      return src.toUTF8

open Noema.Ingest Noema.Json in
/-- Bind only the newly exported compiler header. A prior header in the store,
even one for the same blob, cannot fill in for a missing compiler output. -/
private def bindHeader (sv : Api.Server) (p reply : J) : Except String J := do
  if (p.get? "writerRoot").isNone && (p.get? "writerPath").isNone then return reply
  let some rid := Repo.param? p "writerRoot" | throw "writerRoot is required"
  let some path := Repo.param? p "writerPath" | throw "writerPath is required"
  let some sha := Repo.param? p "sourceSha256" | throw "sourceSha256 is required"
  let some snap := Repo.headSnapshot sv | throw "missing writer snapshot"
  let some obj := snap.get? rid | throw "missing writer root"
  let some r := RootRec.ofObject obj | throw "invalid writer root"
  let some (.census c) := snap.get? r.census | throw "missing writer census"
  let some (.value ⟨_, .con _ 0 [.lit (.str tool), _]⟩) := snap.get? r.tool | throw "missing writer tool"
  unless obj == r.toValue && r.tool == toolId tool && snap.get? r.tool == some (toolValue tool Lean.versionString) &&
      r.repo == c.repo && r.tree == c.tree && rid == rootId c.repo c.tree tool && r.census == censusIdOf c do
    throw "wrong writer root, census or tool"
  let [e] := c.entries.filter (·.path == path) | throw "missing or ambiguous writer path"
  let subject ← writerSubject snap c.repo e
  unless subject.sha == sha && safePath path do throw "wrong header source"
  let .obj fields := reply | throw "invalid compiler response"
  let some (.obj tx) := reply.get? "_commit" | throw "missing compiler transaction"
  let some (.arr ops) := (J.obj tx).get? "ops" | throw "missing compiler operations"
  let key := "lean.elab.source:" ++ sha
  let [data] := ops.filterMap (fun op => do
    let some (.arr [.str id, data]) := op.get? "put" | none
    guard (id == key)
    return data) | throw "missing or ambiguous compiler header"
  let fresh := [(key, ← Api.decObject data)]
  let extra ← independentObjects r subject headerWriter fresh
  let fullPath := if r.path.isEmpty then path else r.path ++ "/" ++ path
  let call : WriterCall := {
    subject, fullPath, name := headerWriter.name, inputs := Snapshot.ofList fresh, write := headerWriter.write}
  discard call.render
  let puts := extra.map fun (id, o) => J.obj [("put", .arr [.str id, Api.encObject o])]
  let commit := J.obj (("ops", .arr (ops ++ puts)) :: tx.filter (·.1 != "ops"))
  return .obj (("_commit", commit) :: fields.filter (·.1 != "_commit"))

def plugin : NoemaShell.Plugin where
  name := "lean-elab"
  claimers := [{name := "lean-elab", claims := fun path => path.endsWith ".lean"}]
  writers := [headerWriter]
  methods := fun _ => [("lean.ingestModule",
    "Index a compiled Lean module. Supply sourceSha256 for an import-only header. Add writerRoot and census-relative writerPath to bind it to one ingest.",
    fun sv p => do
      let some raw := Repo.param? p "module" | return Repo.errOf Api.eParams "module is required"
      if (Syntax.decodeNameLit ("`" ++ raw)).isNone then return Repo.errOf Api.eParams "invalid module name"
      Repo.ioErr do
        let args := #["--export-lean-module", raw] ++ (Repo.param? p "sourceSha256").toList.toArray
        let worker ← exporterOutput args
        unless worker.exitCode == 0 do
          throw (IO.userError s!"{raw}: Lean compiler worker exited {worker.exitCode}: {worker.stderr.trimAscii}")
        match Noema.Json.parse worker.stdout with
        | .ok reply => IO.ofExcept (bindHeader sv p reply)
        | .error e => throw (IO.userError s!"{raw}: invalid compiler transaction: {e}")),
    ("lean.writeHeader", "Reconstruct a verified import-only Lean source file from the stored compiler imports and newline facts. Params: module.",
    fun sv p => pure <| do
      let some mod := Repo.param? p "module" | Repo.errOf Api.eParams "module is required"
      let some (.value v) := (Repo.headSnapshot sv).bind (·.get? ("lean.elab.header:" ++ mod))
        | Repo.errOf Api.eNotFound s!"no header indexed for {mod}"
      let (digest, src) ← (writeHeader v.val).mapError fun e => (Api.eRejected, s!"{mod}: {e}", .null)
      return .obj [("source", .str src), ("sha256", .str digest)]),
    ("lean.declarations",
    "Read compiled Lean declarations from the store. Filter by module, name, uses, or typeUses. Ranges use Lean's one-based lines and zero-based codepoint columns.",
    fun sv p => pure (.ok (query sv p))),
    ("lean.affectedTheorems", "The indexed theorems transitively depending on a declaration, including itself if it is a theorem. Params: name.",
    fun sv p => pure <| do
      let some n := Repo.param? p "name" | Repo.errOf Api.eParams "name is required"
      return affectedTheorems sv n),
    ("lean.kernelRecords", "Return the pinned Lean compiler export records of one indexed module. Params: module.",
    fun sv p => pure <| do
      let some mod := Repo.param? p "module" | Repo.errOf Api.eParams "module is required"
      let some (.value v) := (Repo.headSnapshot sv).bind (·.get? ("lean.elab.module:" ++ mod))
        | Repo.errOf Api.eNotFound s!"module not indexed: {mod}"
      let .con _ 0 [_, _, _, terms] := v.val | Repo.errOf Api.eRejected "invalid Lean module"
      let some records := (items terms).mapM readExport | Repo.errOf Api.eRejected "invalid Lean export record"
      return .arr records)]

end LeanElab
