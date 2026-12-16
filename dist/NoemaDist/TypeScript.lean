import TypeScriptPlugin.Agreement
import NoemaShell.Sandbox
import SyntaxLang.Repository
import NoemaShell.Repo

/-! A virtual compiler host over traced Git inputs. The compiler never loads
target modules. Closed translated modules with recorded project calls can
additionally be checked in a separate capability-free OS sandbox. -/
namespace NoemaDist.TypeScript
open Noema Noema.Layer1 NoemaShell Noema.Ingest Noema.Json
open TypeScriptPlugin.Source

private def driver :=
  "\"use strict\"; const checkedWriter=(()=>{const module={};\n" ++
  (include_str "../../plugins/typescript/export/checked.cjs") ++ "\nreturn module.exports;})();\n" ++
  (include_str "../../plugins/typescript/export/source.cjs")
private def oracle := include_str "../../plugins/typescript/agreement/driver.mjs"
private def node : System.FilePath := "C:/Program Files/nodejs/node.exe"
private def pin := "3331e1ffe19874215472217c5e94f5a0c6d8e18c4ac7111d3937aa0ad5e9b4a5"
private def compilerPin := "a7c60341ad521ea4212d623efa39e6bf3650dd6cf9626693d317a08abee1e23a"
private def libraryPin := "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80"
private def member (path : String) :=
  (extensionOf path).any (["ts","tsx","mts","cts","js","mjs","cjs","jsx"].contains ·)

private abbrev Worker := IO.Process.Child {stdin := .piped,stdout := .piped}
private abbrev Files := Array (String × String)
private structure Project where
  base : String
  inferred : Bool
  script : Bool
  files : Files
  packages : Files
  recording : Option (String × String) := none
  deriving BEq

structure Checker where
  lib : System.FilePath
  tools : List IngestTool
  worker : IO.Ref (Option Worker)
  last : IO.Ref (Option (Project × Except String (List (String × J))))

def create : IO Checker := do
  let appdata := (← IO.getEnv "APPDATA").getD ""
  let lib : System.FilePath := (← IO.getEnv "TSLIB").getD (appdata ++ "/npm/node_modules/typescript/lib")
  let mut paths := [node,lib / "typescript.js"]
  if lib.isAbsolute && (← lib.isDir) then
    for f in (← lib.readDir).qsort (fun a b => a.fileName < b.fileName) do
      if f.fileName.startsWith "lib" && f.fileName.endsWith ".d.ts" then
        paths := f.path :: paths
  return ⟨lib,paths.map (⟨·,member⟩),← IO.mkRef none,← IO.mkRef none⟩

private def readText (inputs : SourceInputs) (p : String) : IO (Option String) := do
  let .ok b ← inputs.bytes p | return none
  let some s := String.fromUTF8? b | throw (IO.userError s!"{p} is not UTF-8")
  return some s

private def gather (inputs : SourceInputs) (path text : String) : IO Project := do
  let script := (extensionOf path).any (["js","mjs","cjs","jsx"].contains ·)
  let parts := (path.splitOn "/").dropLast
  let mut base := none
  let mut packages := #[]
  for i in [:parts.length+1] do
    let dir := if i == parts.length then "" else "/".intercalate (parts.take (parts.length-i)) ++ "/"
    if !script && base.isNone && (← readText inputs (dir ++ "tsconfig.json")).isSome then
      base := some dir
    let pkg := dir ++ "package.json"
    if let some v ← readText inputs pkg then packages := packages.push (pkg,v)
    for name in ["package-lock.json","pnpm-lock.yaml","yarn.lock","bun.lock","bun.lockb"] do
      if (← inputs.bytes (dir ++ name)).isOk then
        throw (IO.userError s!"{dir}{name} requires lockfile toolchain resolution")
  if script then return ⟨"",false,true,#[(path,text)],packages,none⟩
  let dir := base.getD (if parts.isEmpty then "" else "/".intercalate parts ++ "/")
  let mut files := #[]
  for q in ← inputs.list dir do
    let rel := (q.drop dir.length).toString
    if base.isNone && rel.contains '/' then continue
    unless member q || q.endsWith ".json" do continue
    let some s ← readText inputs q | throw (IO.userError s!"missing compiler input {q}")
    files := files.push (q,s)
  let mut recording := none
  if base.isSome then
    if let some cases ← readText inputs (dir ++ "cases.tsv") then
      if let some results ← readText inputs (dir ++ "node.tsv") then
        recording := some (cases,results)
  return ⟨dir,base.isNone,false,files,packages,recording⟩

private def compile (c : Checker) (p : Project) : IO (Except String (List (String × J))) := do
  if let some (old,r) ← c.last.get then
    if old == p then return r
  let child ← match ← c.worker.get with
    | some child => pure child
    | none => do
      let lib := (← IO.FS.realPath c.lib).toString
      let child ← IO.Process.spawn {
        cmd := node.toString, cwd := some c.lib,
        args := #["--permission","--allow-fs-read=" ++ lib,"--experimental-vm-modules","--no-warnings",
          "--max-old-space-size=768","-e",driver,lib],
        env := #[("NODE_OPTIONS",none),("NODE_PATH",none),("NODE_COMPILE_CACHE",none)],
        stdin := .piped, stdout := .piped}
      c.worker.set (some child)
      pure child
  let pair := fun (n,t) => J.arr [.str n,.str t]
  let files := p.files.toList.map fun (n,t) => pair ((n.drop p.base.length).toString,t)
  let req := J.obj [("files",.arr files),("inferred",.bool p.inferred),("script",.bool p.script),
                    ("packages",.arr (p.packages.toList.map pair)),("replay",.bool p.recording.isSome)]
  child.stdin.putStrLn req.render
  child.stdin.flush
  let s ← child.stdout.getLine
  if s.isEmpty then throw (IO.userError "TypeScript compiler failed to respond")
  let result : Except String (List (String × J)) := do
    let j ← Noema.Json.parse s
    if let some (.str err) := j.get? "error" then throw err
    let some (.arr rows) := j.get? "files" | throw "missing compiler files"
    rows.mapM fun row => do
      let .arr [.str n,v] := row | throw "invalid project response"
      return (p.base ++ n,v)
  c.last.set (some (p,result))
  return result

private initialize runtime : IO.Ref (Option ByteArray) ← IO.mkRef none

private def observe (js : String) (cases : List String) : IO (List String) := do
  unless System.Platform.isWindows do throw (IO.userError "Node sandbox unavailable")
  let exe ← match ← runtime.get with
    | some b => pure b
    | none => do
      let b ← IO.FS.readBinFile node
      unless Hash.sha256HexBA b == pin do throw (IO.userError "changed Node runtime")
      runtime.set (some b)
      pure b
  IO.FS.withTempDir fun dir => do
    IO.FS.writeBinFile (dir / "node.exe") exe
    IO.FS.writeFile (dir / "driver.mjs") oracle
    let cfg : Sandbox.SandboxConfig := {
      memoryLimitBytes := 768 * 1024 * 1024
      stage := [(dir / "driver.mjs").toString]
      env := [("TZ","UTC")] }
    let input := J.obj [("js",.str js),("cases",.arr (cases.map J.str))]
    -- Node's normal entrypoint resolution probes the drive root. Keep
    -- lookup entirely inside the staged directory, as in the CLI driver.
    let result ← Sandbox.launch (dir / "node.exe").toString
      ["--preserve-symlinks","--preserve-symlinks-main","--permission","--allow-fs-read=.",
       "--no-warnings","--experimental-vm-modules","driver.mjs","closed"]
      input.render cfg
    if result.timedOut || result.memoryLimitHit || result.cpuLimitHit then
      throw (IO.userError "Node exceeded its sandbox limits")
    unless result.exitCode == 0 do
      throw (IO.userError s!"Node refused module: {(result.stderr.take 320).toString.trimAscii}")
    return TypeScriptPlugin.JsAgree.caseLines result.stdout

private def evidence (p : Project) (path text : String) (j : J) (obj : SemObject)
    (partialResult : SourceElaboration) : IO SourceElaboration := do
  let some (cases,answers) := p.recording | return partialResult
  let some (.str tsx) := j.get? "tsx" | return partialResult
  let some (.str js) := j.get? "js" | return partialResult
  let rel := (path.drop p.base.length).toString
  let refuse := fun (why : String) => {partialResult with reason := partialResult.reason ++ ". " ++ why}
  match TypeScriptPlugin.Agreement.check rel text tsx cases answers with
  | .error why => return refuse why
  | .ok result =>
    try
      unless (← observe js result.cases) == result.observed do return refuse "Node observation mismatch"
      let receipt := TypeScriptPlugin.Agreement.record result (key obj) rel tsx (Hash.sha256HexBA js.toUTF8)
      return {
        objects := partialResult.objects ++ TypeScriptPlugin.Agreement.types ++ [(TypeScriptPlugin.Agreement.key receipt,receipt)]
        level := .meaning
        reason := s!"Checked TSX1 translation. Noema, sandboxed Node and recorded results agreed on {result.cases.length} project calls across all {result.functions.length} functions" }
    catch e => return refuse e.toString

def read (c : Checker) (inputs : SourceInputs) (tag path : String) (bytes data : ByteArray) : IO SourceElaboration := do
  let objs := SyntaxLang.Repository.objects tag bytes data
  let fallback := fun (why : String) => ({objects := objs, level := .syntax, reason := "TypeScript: " ++ why} : SourceElaboration)
  unless c.lib.isAbsolute && inputs.toolDigest node == some pin &&
      inputs.toolDigest (c.lib / "typescript.js") == some compilerPin do
    return fallback "compiler or Node pin unavailable"
  -- A persistent worker and its project cache are valid only for the same
  -- standard library that the current ingest fingerprint identifies.
  let mut manifest := ""
  for tool in c.tools.reverse do
    let some name := tool.path.fileName | continue
    unless name.startsWith "lib" && name.endsWith ".d.ts" do continue
    let some digest := inputs.toolDigest tool.path | return fallback "missing standard library"
    manifest := manifest ++ name ++ " " ++ digest ++ "\n"
  unless Hash.sha256HexBA manifest.toUTF8 == libraryPin do
    return fallback "standard library pin unavailable"
  let sha := Hash.sha256HexBA bytes
  let some rendered := SyntaxLang.Repository.writer (Snapshot.ofList objs) path sha | return fallback "missing syntax"
  let .ok original := rendered | return fallback "failed source reconstruction"
  unless original == bytes do return fallback "source reconstruction mismatch"
  let some text := String.fromUTF8? original | return fallback "expected UTF-8"
  try
    let project ← gather inputs path text
    let rows ← compile c project
    match rows with
    | .error err => return fallback err
    | .ok results =>
      let some (_,j) := results.find? (·.1 == path) | return fallback "not in this compiler program"
      let observations := match project.recording with
        | some (calls,answers) => #[(project.base ++ "cases.tsv",calls),(project.base ++ "node.tsv",answers)]
        | none => #[]
      let refs := (project.files ++ project.packages ++ observations).map fun (n,t) => (n,Hash.sha256HexBA t.toUTF8)
      match report path sha project.base refs j with
      | .error msg => return fallback msg
      | .ok obj => return ← evidence project path text j obj {
        objects := objs ++ types ++ [(key obj,obj)]
        level := .semantics
        reason := "TypeScript 5.0.2 compiler tree, bindings, diagnostics and emit reproduced. Execution unverified"}
  catch e =>
    if let some child ← c.worker.get then
      try child.kill catch _ => pure ()
      try discard child.wait catch _ => pure ()
    c.worker.set none
    return fallback e.toString

private def query (snap : Snapshot) (p : J) : Except String J := do
  let some rid := Repo.param? p "root" | throw "ingest root is required"
  let some path := Repo.param? p "path" | throw "path is required"
  let some root := (snap.get? rid).bind RootRec.ofObject | throw "unknown ingest root"
  unless rid.startsWith "ingest.root:" do throw "expected ingest root"
  for id in root.steps do
    let some s := (snap.get? id).bind StepRec.ofObject | throw "missing ingest step"
    unless s.path == path && s.name == "elaborator:syntax" do continue
    unless id == s.id do throw "stale compiler step"
    let rel := if root.path.isEmpty then path else (path.drop (root.path.length+1)).toString
    let some (.source src) := snap.get? (sourceId root.repo s.mode s.blob rel) | throw "missing source"
    let some output := SyntaxLang.Repository.writer snap path src.sha256 | throw "missing source tree"
    unless (← output) == src.bytes.toByteArray do throw "source tree mismatch"
    let mut result := none
    let mut receipt := none
    for (k,h) in s.outputs do
      let some obj := snap.get? k | throw "missing compiler output"
      unless Repo.contentHex obj == h do throw s!"stale compiler output {k}"
      if k.startsWith "ts.report:" then
        unless key obj == k && result.isNone do throw "invalid compiler report"
        result := some (k,← describe obj path src.sha256 (Repo.param? p "name"))
      if k.startsWith "ts.agreement:" then
        unless TypeScriptPlugin.Agreement.key obj == k && receipt.isNone do throw "invalid agreement receipt"
        receipt := some obj
    let some (compiler,row) := result | throw s.reason
    let .obj fields := row | throw "invalid TypeScript source report"
    unless (s.level == "meaning") == receipt.isSome do throw "missing or unexpected agreement"
    let agreement ← match receipt with
      | none => pure J.null
      | some obj => do
        let some text := String.fromUTF8? src.bytes.toByteArray | throw "invalid source text"
        TypeScriptPlugin.Agreement.replay obj compiler row text
    return .obj (("agreement",agreement) :: ("reason",.str s.reason) :: fields)
  throw "no compiler step for this file"

def methods : List ShellMethod := [("typescript.source",
  "Read TypeScript compiler bindings, UTF-16 spans, diagnostics and output digests by ingest root, path and optional identifier name.",
  fun sv p => pure do
    let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "missing snapshot"
    (query snap p).mapError (fun msg => (Api.eRejected,msg,.null)))]

end NoemaDist.TypeScript
