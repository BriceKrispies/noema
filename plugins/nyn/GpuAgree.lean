import Lean
import Noema
import NynPlugin.FxGpuAgree
import NoemaShell.Ingest
import NoemaTests.CBackend
import NoemaTests.PinnedGcc
import NynPlugin.FxGpuCases
/-!
# `noema-gpuagree`: agreement of the Noema GPU decoders with nyn's C (WG-6309, G1)

The Noema side is `NynPlugin.FxGpu.agree` (`plugins/nyn/NynPlugin/FxGpuAgree.lean`): validators and
decoders of nyn's GPU executor written as Noema definitions, compiled to C by the Noema C backend.
The reference side is nyn's own C: `executors/effect/nyn_effects.c` with its headers inlined, plus
`plugins/nyn/harness/gpu_ref.c`, compiled by the pinned gcc.  Both read the same cases and print one
line per case; the commands here prepare and compare them, and `scripts/gpuagree.sh` runs the
programs (always in the sandbox, memory-capped).

* `cases DIR`: writes `DIR/cases.txt` (`<id> <hex>` per line, the reference's input) and `DIR/noema.in`
  (the same cases as the encoded input of the compiled Noema program).
* `emit DIR`: ingests `NynPlugin.FxGpu.agree`, runs the Noema C backend on it, writes `DIR/noema.c`
  (the runtime followed by the program).
* `bundle OUT [NYN_DIR]`: nyn's executor and the harness as one C file.
* `gcc SRC EXE [FLAGS...]`: compiles one C file with the pinned gcc tool object in the sandbox.
* `compare A B`: the two answer files line by line; prints the count and the first differences.
-/
open Lean Noema Noema.Compile Noema.Authority Noema.Json

namespace GpuAgree

def ingestOf (module : Name) (consts : List Name) : IO (Except String (List (ObjId × SemObject))) := do
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<gpuagree>", fileMap := default, maxHeartbeats := 0 }
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let ing := ing0.pruneTo (consts.map NoemaShell.Ingest.irName)
  unless ing.unsupported.isEmpty do
    return .error ("unsupported: " ++ "; ".intercalate (ing.unsupported.map fun u => s!"{u.name}: {u.head}: {u.reason}"))
  match Noema.Ingest.translate "lean" ing.decls with
  | .ok es => return .ok es
  | .error ds => return .error s!"translate: {ds.length} errors"

def snapshotOfObjs (objs : List (ObjId × SemObject)) : Snapshot :=
  objs.foldl (fun (s : Snapshot) (kv : ObjId × SemObject) => s.insert kv.1 kv.2) Snapshot.empty

def mirrorOf (objs : List (ObjId × SemObject)) (entry : String) :
    Except String Codegen.Backend.XProgram := do
  let s := snapshotOfObjs objs
  match lower s (.ref entry []) with
  | .error _ => throw s!"{entry} did not lower"
  | .ok prog => NoemaTests.CBackend.xOfProgramInput prog EffectiveAuthority.none (typeTable s)

def hexOf (bs : List Nat) : String :=
  String.join (bs.map fun b =>
    let d := "0123456789abcdef".toList
    String.ofList [d.getD (b / 16) '0', d.getD (b % 16) '0'])

/-- Seven bytes to a number (below 2 ^ 56), so a case is a seventh of its length in numbers. -/
def pack7Fuel : Nat → List Nat → List Nat
  | 0, _ => []
  | _ + 1, [] => []
  | n + 1, bs => (bs.take 7).foldr (fun b acc => acc * 256 + b) 0 :: pack7Fuel n (bs.drop 7)

def pack7 (bs : List Nat) : List Nat := pack7Fuel (bs.length / 7 + 1) bs

def casesCmd (dir : String) (stride : Nat) (lo hi : Nat := 0) : IO UInt32 := do
  IO.FS.createDirAll dir
  let all := NynPlugin.FxGpuCases.allCases
  let noGraph := stride > 200000
  let graphOnly := stride > 100000 && !noGraph
  let stride := if noGraph then 1 else if graphOnly then stride - 100000 else stride
  let cs := ((all.filter fun (id, _) => if noGraph then id != 20 else (id == 20 || !graphOnly)).zipIdx.filter fun ((id, _), i) => id != 20 || i % stride == 0).map (·.1)
  let cs := if hi = 0 then cs else (cs.drop lo).take (hi - lo)
  IO.FS.writeFile s!"{dir}/cases.txt" (String.join (cs.map fun (id, bs) => s!"{id} {hexOf bs}\n"))
  let dv := NoemaTests.CBackend.dList (cs.map fun (id, bs) => NoemaTests.CBackend.dNats (id :: bs.length :: pack7 bs))
  IO.FS.writeFile s!"{dir}/noema.in" (Noema.Persist.hexStr (DataVal.encode dv) ++ "\n")
  IO.println s!"{cs.length} cases"
  return 0

def emitCmd (dir repo : String) : IO UInt32 := do
  IO.FS.createDirAll dir
  let bobjs ← match ← NoemaTests.CBackend.ingestBackend with
    | .ok es => pure es
    | .error e => do IO.println s!"FAIL ingest backend: {e}"; return 1
  let objs ← match ← ingestOf `NynPlugin.FxGpuAgree [`NynPlugin.FxGpu.agree] with
    | .ok es => pure es
    | .error e => do IO.println s!"FAIL ingest decoders: {e}"; return 1
  let xp ← match mirrorOf objs "lean.NynPlugin.FxGpu.agree" with
    | .ok x => pure x
    | .error e => do IO.println s!"FAIL lower: {e}"; return 1
  let text ← match NoemaTests.CBackend.emitOf bobjs xp with
    | .ok t => pure t
    | .error e => do IO.println s!"FAIL backend: {e}"; return 1
  let rt ← IO.FS.readFile (System.FilePath.mk repo / "codegen" / "runtime" / "noema_rt.c")
  let rt := rt ++ "\n" ++ (← IO.FS.readFile (System.FilePath.mk repo / "codegen" / "runtime" / "noema_win.c"))
  IO.FS.writeFile s!"{dir}/noema.c" (rt ++ "\n" ++ text)
  IO.println s!"{objs.length} decoder objects, {text.utf8ByteSize} bytes of C"
  return 0

/-- The text of a C file with its local `#include "..."` lines replaced by the files they name
(each file once, relative to the including file). -/
partial def inlineFile (seen : IO.Ref (List String)) (path : System.FilePath) : IO String := do
  let norm := (← IO.FS.realPath path).toString.replace "\\" "/"
  if (← seen.get).contains norm then return ""
  seen.modify (norm :: ·)
  let text ← IO.FS.readFile path
  let dir := path.parent.getD "."
  let mut out := ""
  for line in text.splitOn "\n" do
    let t := line.trimAscii.toString
    if t.startsWith "#include \"" then
      let rest := (t.drop 10).toString
      let name := (rest.splitOn "\"").headD ""
      if name.endsWith ".h" || name.endsWith ".c" then
        out := out ++ (← inlineFile seen (dir / name))
        continue
    out := out ++ line ++ "\n"
  return out

def bundleCmd (out nyn repo : String) : IO UInt32 := do
  let seen ← IO.mkRef []
  let body ← inlineFile seen (System.FilePath.mk nyn / "executors" / "effect" / "nyn_effects.c")
  let harness ← IO.FS.readFile (System.FilePath.mk repo / "plugins" / "nyn" / "harness" / "gpu_ref.c")
  IO.FS.writeFile out (body ++ "\n" ++ harness)
  IO.println s!"bundled {body.utf8ByteSize} bytes of nyn's executor"
  return 0

/-- `NoemaTests.PinnedGcc.compileC` with the whole of gcc's error output. -/
def compileFull (repo : System.FilePath) (snap : Snapshot) (tool src : String) : IO (Except String ByteArray) := do
  let eff : EffectiveAuthority := ⟨[⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩]⟩
  let values := (J.arr [.str "in/program.c", .str "out/program.exe"]).render
  let inputs := (J.obj [("in/program.c", .str src)]).render
  match ← NoemaShell.ToolRun.runRequest repo snap eff tool values inputs with
  | .ran r =>
    if r.exitCode != 0 || r.timedOut || r.cpuLimitHit || r.memoryLimitHit then
      return .error s!"gcc exit {r.exitCode}: {r.stderr}"
    match r.outputs with
    | o :: _ => return .ok o.bytes
    | [] => return .error s!"gcc wrote no output (missing {r.missing})"
  | .refused r => return .error s!"tool refused: {r.code}: {r.detail}"
  | .denied r => return .error s!"tool denied: {r}"
  | .malformed w => return .error s!"tool request malformed: {w}"

def gccCmd (src exe : String) (flags : List String) : IO UInt32 := do
  let repo ← IO.currentDir
  let D := (repo / "out" / "pinned-gcc" / "mingw-data").toString.replace "\\" "/"
  NoemaTests.PinnedGcc.provision D
  let mut kids : List (String × String) := []
  for p in NoemaTests.PinnedGcc.kidPaths do
    kids := kids ++ [(p, ← NoemaTests.PinnedGcc.hashOf ((p.splitOn ">").headD p))]
  let sha ← NoemaTests.PinnedGcc.hashOf s!"{NoemaTests.PinnedGcc.M}/bin/gcc.exe"
  let snap := Snapshot.empty.insert "tool.gpuagree" (.tool (NoemaTests.PinnedGcc.gccTool "tool.gpuagree" D sha flags 1 4 kids))
  let text ← IO.FS.readFile src
  match ← compileFull repo snap "tool.gpuagree" text with
  | .ok b => IO.FS.writeBinFile exe b; return 0
  | .error e => IO.println s!"FAIL gcc {src}: {e}"; return 1

def compareCmd (a b : String) : IO UInt32 := do
  let xs := ((← IO.FS.readFile a).splitOn "\n").filter (· != "")
  let ys := ((← IO.FS.readFile b).splitOn "\n").filter (· != "")
  let mut same := 0
  let mut bad := 0
  for (x, y) in xs.zip ys do
    if x == y then same := same + 1
    else
      bad := bad + 1
      if bad ≤ 20 then IO.println s!"DIFF noema {x.take 120} | nyn {y.take 120}"
  IO.println s!"{same} agree, {bad} differ, {xs.length} noema lines, {ys.length} nyn lines"
  return (if bad == 0 && xs.length == ys.length then 0 else 1)

/-- The string a compiled program printed as its outcome line, written as is. -/
def unwrapCmd (out text : String) : IO UInt32 := do
  let s ← IO.FS.readFile out
  match parse (s.trimAscii.toString) with
  | .error e => IO.println s!"FAIL parse: {e}"; return 1
  | .ok j =>
    match (j.get? "value").bind (·.get? "str") with
    | some (.str c) => IO.FS.writeFile text c; return 0
    | _ => IO.println s!"FAIL: not a string outcome: {(s.take 300)}"; return 1

end GpuAgree

def main (args : List String) : IO UInt32 :=
  match args with
  | ["cases", dir] => GpuAgree.casesCmd dir 1
  | ["cases", dir, stride] => GpuAgree.casesCmd dir stride.toNat!
  | ["cases", dir, stride, lo, hi] => GpuAgree.casesCmd dir stride.toNat! lo.toNat! hi.toNat!
  | ["emit", dir, repo] => GpuAgree.emitCmd dir repo
  | ["bundle", out, nyn, repo] => GpuAgree.bundleCmd out nyn repo
  | "gcc" :: src :: exe :: flags => GpuAgree.gccCmd src exe flags
  | ["compare", a, b] => GpuAgree.compareCmd a b
  | ["unwrap", out, text] => GpuAgree.unwrapCmd out text
  | _ => do IO.println "usage: noema-gpuagree cases|emit DIR | bundle OUT [NYN] | gcc SRC EXE [FLAGS] | compare A B"; return 2
