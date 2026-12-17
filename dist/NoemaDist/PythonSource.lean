import PythonPlugin.Source
import SyntaxLang.Repository
import NoemaShell.Shell
import NoemaShell.Sandbox
import Noema.Persist.HexFast

/-! Compile source as data with the Python plugin's pinned CPython. Each
pass starts in a separate Noema sandbox with a private, read-only interpreter
tree, no target directory access and no repository imports. -/
namespace NoemaDist.PythonSource
open Noema NoemaShell
open PythonPlugin

private def exporter := include_str "../../plugins/python/exporter/export.py"
private def runtime : System.FilePath := "C:/python"
private def exe := runtime / "python.exe"
private def library := runtime / "python310.dll"
private def dlls := [runtime / "python3.dll", runtime / "vcruntime140.dll",
  runtime / "vcruntime140_1.dll"]

/-- Only the stdlib modules needed by the reviewed exporter, the built-in
compiler, and Unicode normalization. The staged _pth excludes the host path,
user site, working directory, and any installed third-party packages. -/
private def support : List (String × System.FilePath) :=
  ("Lib/unicodedata.pyd", runtime / "DLLs" / "unicodedata.pyd") ::
  ["codecs","encodings/aliases","encodings/__init__","encodings/utf_8","encodings/utf_8_sig",
   "encodings/ascii","encodings/latin_1","encodings/cp1252","abc","io","_collections_abc",
   "keyword","operator","reprlib","collections/__init__","types","functools","contextlib",
   "enum","ast","stat","genericpath","ntpath","os","warnings","__future__"].map fun file =>
    let rel := "Lib/" ++ file ++ ".py"
    (rel, runtime / rel)

private def claims (path : String) := Layer1.extensionOf path == some "py"

def tools : List IngestTool := (exe :: library :: dlls ++ support.map (·.2)).map fun file =>
  ⟨file, claims⟩

/-- The cache holds only pinned files. Compare every byte on subsequent
reads, including across commands served by a single process. Stage the
verified bytes themselves, closing the check-to-launch race. -/
private initialize pinned : IO.Ref (Option (ByteArray × ByteArray)) ← IO.mkRef none

-- Only explicit refusals enter the census. File and launcher errors travel
-- separately in IO because they may contain launch paths, process IDs or timings.
private abbrev Compiler := ExceptT String IO

private def stageCompiler (dir : System.FilePath) : Compiler Unit := do
  let files := (← IO.FS.readBinFile exe, ← IO.FS.readBinFile library)
  unless (← pinned.get) == some files do
    unless Hash.sha256HexBA files.1 == "32ce1d2650ea8b9d394f5b8f94677d27888dccdc3713365bf903a8c465c9d776" &&
        Hash.sha256HexBA files.2 == "058925e4bbfcb460a3c00ec824b8390583baef0c780a7c7ff01d43d9eec45f20" do
      throw "CPython 3.10.6 executable or compiler DLL differs from the pin"
    pinned.set (some files)
  IO.FS.writeBinFile (dir / "python.exe") files.1
  IO.FS.writeBinFile (dir / "python310.dll") files.2

private def driver :=
  "import sys, noema_export as e\n" ++
  "if sys.version_info[:3] != (3, 10, 6): raise RuntimeError('wrong compiler')\n" ++
  "p, s = sys.stdin.buffer.read().split(b'\\n', 1)\n" ++
  "path = bytes.fromhex(p.decode('ascii')).decode('utf-8')\n" ++
  "src = bytes.fromhex(s.decode('ascii'))\n" ++
  "status, payload = e.compiler_response(path, src)\n" ++
  "sys.stdout.write(payload)\n" ++
  "sys.exit(status)\n"

private def compile (compiler : System.FilePath) (cfg : Sandbox.SandboxConfig) (path : String) (src : ByteArray) : Compiler ByteArray := do
  let input := Persist.hexStrBA path.toUTF8 ++ "\n" ++ Persist.hexStrBA src
  let result ← Sandbox.launch compiler.toString ["-I","-S","-B","-X","utf8","-Wignore","-c",driver] input cfg
  if result.timedOut || result.memoryLimitHit || result.cpuLimitHit then
    throw "CPython compiler exceeded its sandbox limits"
  if result.exitCode == 2 && !result.stdout.isEmpty then
    throw s!"CPython compiler refused the input: {result.stdout}"
  unless result.exitCode == 0 do
    throw s!"CPython worker failed with exit code {result.exitCode}"
  let some b := Persist.unhexBA result.stdout | throw "invalid PYX transport"
  return b

private def compilePair (path : String) (bytes : ByteArray) (syntaxObjects : List (ObjId × SemObject)) :
    Compiler (List (ObjId × SemObject)) := do
  unless System.Platform.isWindows do throw "CPython sandbox unavailable"
  IO.FS.withTempDir fun dir => do
    stageCompiler dir
    let pth := dir / "python310._pth"
    let script := dir / "noema_export.py"
    IO.FS.writeFile pth "Lib\n"
    IO.FS.writeFile script exporter
    let cfg : Sandbox.SandboxConfig := {
      memoryLimitBytes := 512 * 1024 * 1024
      stage := (pth :: (dir / "python310.dll") :: dlls).map (·.toString)
      tree := ("Lib/noema_export.py",script.toString) :: support.map (fun (k,f) => (k,f.toString)) }
    let original ← compile (dir / "python.exe") cfg path bytes
    let sha := Hash.sha256HexBA bytes
    let snap := Snapshot.ofList syntaxObjects
    let some output := SyntaxLang.Repository.writer snap path sha | throw "missing Python syntax"
    let rebuilt ← ExceptT.mk (pure output)
    unless rebuilt == bytes do throw "Python writer differs from Git"
    let replayed ← compile (dir / "python.exe") cfg path rebuilt
    unless original == replayed do throw "AST or nested code changed on recompilation"
    let some (id,tree) := syntaxObjects.find? (fun (_,o) => o matches .value _)
      | throw "missing linked tree"
    ExceptT.mk (pure (Source.objects path sha bytes.size id tree original))

def read (path : String) (bytes data : ByteArray) : IO SourceElaboration := do
  let syntaxObjects := SyntaxLang.Repository.objects "python" bytes data
  let result ← try (compilePair path bytes syntaxObjects).run catch e =>
    pure (.error (if e.toString.startsWith Sandbox.outputLimitName then Sandbox.outputLimitName
                  else "CPython sandbox or staging I/O failed"))
  match result with
  | .ok compiled =>
    return {
      objects := syntaxObjects ++ compiled, level := .semantics
      reason := "CPython 3.10.6 AST and code objects matched independent recompilation of the exact syntax writer. Execution unverified"}
  | .error e =>
    return {objects := syntaxObjects, level := .syntax, reason := s!"Python syntax only. {e}"}

def writer (fallback : SourceWriter) : SourceWriter := fun snap path sha => do
  let rendered ← fallback snap path sha
  return do
    let bytes ← rendered
    if claims path && (snap.get? (Source.key path sha)).isSome then
      discard (Source.replay snap path sha bytes)
    return bytes

def methods : List ShellMethod := [("python.source",
  "Read the CPython code inventory and AST spans by path and sha256. Optional name (co_name) or kind (AST class).",
  fun sv p => pure do
    let some snap := Repo.headSnapshot sv | Repo.errOf Api.eNotFound "missing snapshot"
    let some path := Repo.param? p "path" | Repo.errOf Api.eParams "path is required"
    let some sha := Repo.param? p "sha256" | Repo.errOf Api.eParams "sha256 is required"
    let some rendered := SyntaxLang.Repository.writer snap path sha | Repo.errOf Api.eNotFound "missing Python source"
    let result : Except String Noema.Json.J := do
      let (blob,rows) ← Source.replay snap path sha (← rendered)
      Source.describe blob rows (Repo.param? p "kind") (Repo.param? p "name")
    result.mapError (fun msg => (Api.eRejected,msg,.null)))]

end NoemaDist.PythonSource
