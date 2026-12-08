import NoemaShell.Telemetry
import Noema
import NoemaShell.ExecMethods
import NoemaShell.ToolRun
import NoemaShell.Rpc
import NoemaShell.Sandbox
import NoemaShell.Container
/-!
# The container tier: clang cross-compiles inside a pinned image (`lake exe noemacontainertest`)

WG-6277.  A `tool` object with the tier `container image digest` runs its binary inside the
pinned image `mstorsjo/llvm-mingw` (clang 23, MinGW-w64 headers and libraries; the digest is the
manifest digest the image was pulled under, see `scripts/toolchain-image.sh`).  The container
engine is `podman` in the WSL2 VM; the run has no network, a read-only root and only its work
directory mounted.  Through the `tool.run` API method this test checks:

* clang, inside the container, cross-compiles `examples/gcc/main.c` + `rt.c` for
  `x86_64-w64-mingw32` into an exe, which is hashed and stored;
* that exe runs in the AppContainer (`Sandbox.launch`) and prints exactly the lines the gcc build
  of the same sources prints (`examples/gcc/main.c` checks: IEEE result bits, `-fwrapv` wrap,
  type punning); if `out/gcctest/prog.exe` (the gcc test's build) exists it must print the same;
* inside the container there is no network (only `lo` in `/proc/net/dev`) and the root is read-only;
* the pinned in-image binary's SHA-256 is checked inside the image (a wrong hash ends the run
  with exit 126 and nothing is started);
* a digest that is not present locally is refused `imageMissing`, before anything runs;
* default deny: without a grant the container tool does not run.

Skips (exit 0, with a message) when the container engine or the pinned image is absent.
-/
open Noema Noema.Json Noema.Api NoemaShell

namespace ContainerTest

def image : String := "docker.io/mstorsjo/llvm-mingw"
def digest : String := "069f854f06ad67c965ae0760a3f183787572bf8c4e177d33ca413bbf36779475"
/-- SHA-256 of `/opt/llvm-mingw/bin/clang-23` inside the image (`/opt/llvm-mingw/bin/clang` links to it). -/
def clangSha : String := "751a17cf740a58b9bf859b9fc5f47b0b5a49929906cc9c1d3254fbb6920cfb6b"
/-- SHA-256 of `/usr/bin/sh` (dash) inside the image. -/
def shSha : String := "86d31f6fb799e91fa21bad341484564510ca287703a16e9e46c53338776f4f42"

def cut (s : String) (n : Nat) : String := String.ofList (s.toList.take n)
def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1
def tally (b : Bool) : Nat := if b then 0 else 1

def report (ok : Bool) (name : String) (detail : String := "") : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure ok

def at? (j : J) : List String → Option J
  | [] => some j
  | k :: ks => (j.get? k).bind fun x => at? x ks

def str? (j : J) (path : List String) : Option String :=
  match at? j path with | some (.str s) => some s | _ => none

def num? (j : J) (path : List String) : Option Nat :=
  match at? j path with | some (.num n) => some n.toNat | _ => none

def hex16 (n : UInt64) : String :=
  let d := Nat.toDigits 16 n.toNat
  String.ofList (List.replicate (16 - d.length) '0' ++ d)

/-- Is the pinned image present locally under its digest?  Any failure of the engine means no. -/
def imagePresent : IO Bool := do
  try
    let eng ← NoemaShell.Container.engine
    let o ← IO.Process.output { cmd := eng, args := #["image", "inspect", "--format", "{{json .RepoDigests}}",
      s!"{image}@sha256:{digest}"] }
    pure (o.exitCode == 0 && hasSub o.stdout s!"{image}@sha256:{digest}")
  catch _ => pure false

def clangObj (dg : String) (sha : String) : ToolDecl :=
  { name := "clang-mingw", sha256 := sha, paths := ["/opt/llvm-mingw/bin/clang-23"],
    args := [[.lit "--target=x86_64-w64-mingw32"], [.lit "-O2"], [.lit "-fwrapv"], [.lit "-fno-strict-aliasing"],
             [.lit "-ffp-contract=off"], [.inPath], [.inPath], [.lit "-o"], [.outPath]],
    inputs := ["in"], outputs := ["out"], env := [], readRoots := [], staged := [],
    limits := ⟨1024, 120000, 120000, 8 * 1024 * 1024⟩, maxProcs := 64,
    tier := .container image dg }

/-- `/bin/sh -c` a fixed probe: the interfaces the container can see, and whether its root is writable. -/
def probeObj : ToolDecl :=
  { name := "sh-probe", sha256 := shSha, paths := ["/usr/bin/sh"],
    args := [[.lit "-c"], [.lit "cat /proc/net/dev | tail -n +3 | cut -d: -f1 | tr -d ' '; touch /probe 2>/dev/null && echo writable || echo read-only"]],
    inputs := [], outputs := [], env := [], readRoots := [], staged := [],
    limits := ⟨128, 10000, 20000, 65536⟩, maxProcs := 16, tier := .container image digest }

def run (hooks : Rpc.Hooks) (st : Server) (id : Nat) (tool : String) (vals : List String)
    (ins : List (String × String)) (granted : Bool := true) : IO J := do
  let grants := if granted then
      [J.obj [("kind", .str "host.tool.run"), ("scope", .obj [("path", .str tool)])]] else []
  let line := J.obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str "tool.run"),
    ("params", .obj [("tool", .str tool), ("values", .arr (vals.map .str)),
      ("inputs", .obj (ins.map fun (n, t) => (n, J.str t))), ("grants", .arr grants)])]
  let (_, resp) ← Rpc.step hooks st line.render
  match parse resp with
  | .ok j => pure ((j.get? "result").getD j)
  | .error _ => pure .null

/-- Start `act` on its own thread: the container runs of this test are independent, and each costs a
`podman run` (WG-6324: they run side by side, the test waits for the slowest, not the sum). -/
def spawn (act : IO J) : IO (Task (Except IO.Error J)) := IO.asTask act

def join (t : Task (Except IO.Error J)) : IO J := do IO.ofExcept (← IO.wait t)

def outBlob (r : J) : Option String :=
  match r.get? "outputs" with
  | some (.arr (o :: _)) => str? o ["blob"]
  | _ => none

def main : IO UInt32 := do
  let repo ← IO.currentDir
  unless ← imagePresent do
    IO.println s!"SKIP  no container engine, or image {image}@sha256:{digest} is not present (run scripts/toolchain-image.sh pull)"
    return 0
  let mut bad := 0
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let hooks : Rpc.Hooks := { shell :=
    [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permit j)] }
  let st0 : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let tools : List (String × ToolDecl) :=
    [("tool.clang-mingw", clangObj digest clangSha), ("tool.probe", probeObj),
     ("tool.clang-wrong-hash", clangObj digest ("0" ++ clangSha.drop 1)),
     ("tool.clang-missing-image", clangObj ("1" ++ digest.drop 1) clangSha)]
  bad := bad + tally (← report (tools.all fun (_, d) => match Tool.ToolDecl.wf d with | .ok () => true | .error _ => false)
    "container tool objects: well-formed")
  bad := bad + tally (← report (tools.all fun (_, d) => Canon.decodeObject (Canon.encObject (.tool d)) == some (.tool d))
    "container tool objects: canonical round trip")
  bad := bad + tally (← report (tools.all fun (_, d) => match decObject (encObject (.tool d)) with
      | .ok o => o == .tool d | .error _ => false) "container tool objects: JSON round trip")
  let withReads := { clangObj digest clangSha with readRoots := ["C:/Windows"] }
  bad := bad + tally (← report (match Tool.ToolDecl.wf withReads with | .error _ => true | .ok () => false)
    "a container tool with a host read root is refused by wf")
  let commit := J.obj [("jsonrpc", .str "2.0"), ("id", .num 1), ("method", .str "txn.commit"),
    ("params", .obj [("message", .str "container tier tools"),
      ("ops", .arr (tools.map fun (id, d) => J.obj [("put", .arr [.str id, encObject (.tool d)])]))])]
  let (st, cr) ← Rpc.step hooks st0 commit.render
  bad := bad + tally (← report (hasSub cr "\"result\"" && !hasSub cr "\"error\"") "commit: container tool objects accepted" (cut cr 300))
  let mainC ← IO.FS.readFile (repo / "examples" / "gcc" / "main.c")
  let rtC ← IO.FS.readFile (repo / "examples" / "gcc" / "rt.c")
  -- 1. clang cross-compiles the two translation units inside the container
  let t0 ← IO.monoMsNow
  let h1 ← spawn (run hooks st 2 "tool.clang-mingw" ["in/main.c", "in/rt.c", "out/prog.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)])
  let h3 ← spawn (run hooks st 3 "tool.probe" [] [])
  let h4 ← spawn (run hooks st 4 "tool.clang-wrong-hash" ["in/main.c", "in/rt.c", "out/x.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)])
  -- 5 and 6 are independent of the compile too (5 asks the engine for the image): they start with it
  let h5 ← spawn (run hooks st 5 "tool.clang-missing-image" ["in/main.c", "in/rt.c", "out/x.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)])
  let r1 ← join h1
  let t1 ← IO.monoMsNow
  IO.println s!"clang run: {t1 - t0} ms; exit={(num? r1 ["exitCode"]).getD 999}; stderr={cut ((str? r1 ["stderr"]).getD "") 300}"
  bad := bad + tally (← report (str? r1 ["outcome"] == some "ran" && num? r1 ["exitCode"] == some 0 && (outBlob r1).isSome)
    "1 clang (in the container, x86_64-w64-mingw32) compiled and linked main.c + rt.c into an exe" (cut r1.render 600))
  bad := bad + tally (← report (str? r1 ["tier", "container", "digest"] == some digest
      && str? r1 ["tier", "container", "image"] == some image)
    "1 provenance: the result names the image and its digest" (cut ((r1.get? "tier").getD .null).render 300))
  let some blob1 := outBlob r1 | do
    IO.println s!"\n{bad + 1} check(s) failed"
    return 1
  let work := repo / "out" / "containertest"
  IO.FS.createDirAll work
  let progPath := work / "clang-prog.exe"
  IO.FS.writeBinFile progPath (← IO.FS.readBinFile blob1)
  -- 2. the exe runs in the AppContainer and prints what the gcc build prints
  let pr ← Sandbox.launch progPath.toString [] "" { cpuLimitMs := 5000, wallTimeoutMs := 10000 }
  IO.println s!"clang-built exe in the AppContainer: exit={pr.exitCode} stdout:\n{pr.stdout}stderr: {cut pr.stderr 300}"
  let expectMix := hex16 (0.1 * 0.2 + 0.3 : Float).toBits
  -- the exe prints text mode lines (CRLF on Windows): compare without carriage returns
  let lf (s : String) : String := String.ofList (s.toList.filter (· != '\r'))
  let expected := s!"mix={expectMix}\nwrap=1 value=-2147483648\npun=3f800000\n"
  bad := bad + tally (← report (pr.exitCode == 0 && !pr.timedOut && lf pr.stdout == expected)
    "2 the clang-built exe prints exactly the expected output of the gcc build")
  let gccExe := repo / "out" / "gcctest" / "prog.exe"
  if ← gccExe.pathExists then
    let gr ← Sandbox.launch gccExe.toString [] "" { cpuLimitMs := 5000, wallTimeoutMs := 10000 }
    bad := bad + tally (← report (lf gr.stdout == lf pr.stdout && gr.exitCode == pr.exitCode)
      "2 identical to the gcc-built out/gcctest/prog.exe (same stdout and exit code)")
  else
    IO.println "INFO  out/gcctest/prog.exe absent: compared with the expected output only"
  -- 3. the container is isolated: no network, read-only root
  let r3 ← join h3
  let out3 := (str? r3 ["stdout"]).getD ""
  bad := bad + tally (← report (str? r3 ["outcome"] == some "ran" && hasSub out3 "lo" && !hasSub out3 "eth"
      && hasSub out3 "read-only" && !hasSub out3 "writable")
    "3 inside the container: only the loopback interface, and the root is read-only" (cut r3.render 400))
  -- 4. the in-image binary's hash is checked before the tool starts
  let r4 ← join h4
  bad := bad + tally (← report (str? r4 ["outcome"] == some "ran" && num? r4 ["exitCode"] == some 126 && (outBlob r4).isNone
      && hasSub ((str? r4 ["stderr"]).getD "") "differs")
    "4 a wrong in-image binary hash: exit 126, nothing started, no output" (cut r4.render 400))
  -- 5. a digest that is not present locally is refused before anything runs
  let r5 ← join h5
  bad := bad + tally (← report (str? r5 ["outcome"] == some "refused" && str? r5 ["code"] == some "imageMissing")
    "5 an image digest not present locally: refused imageMissing" (cut r5.render 300))
  -- 6. default deny: no grant, no run
  let r6 ← run hooks st 6 "tool.clang-mingw" ["in/main.c", "in/rt.c", "out/y.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)] (granted := false)
  bad := bad + tally (← report (str? r6 ["outcome"] == some "denied") "6 without a grant the container tool does not run" (cut r6.render 200))
  IO.println (if bad == 0 then "\nall container tier checks passed" else s!"\n{bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)

end ContainerTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun _ => ContainerTest.main
