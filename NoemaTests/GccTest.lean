import NoemaShell.Telemetry
import Noema
import NoemaShell.ExecMethods
import NoemaShell.ToolRun
import NoemaShell.Rpc
import NoemaShell.Sandbox
/-!
# MinGW gcc as a pinned tool with a bounded process tree (`lake exe noemagcctest` = `noema-gcc-test`)

WG-6245.  `gcc.exe` starts `cc1`, `collect2`, `as` and `ld`, so the sandbox must allow a process
tree.  This test declares `tool` objects for the MinGW gcc installed under `C:/ProgramData/mingw64/mingw64`
(binary, children and every needed file pinned by SHA-256 *computed from the installed files*),
and checks through the `tool.run` API method:

* gcc compiles and links `examples/gcc/main.c` + `examples/gcc/rt.c` with
  `-O2 -fwrapv -fno-strict-aliasing -ffp-contract=off` into an exe inside the sandbox; the exe is
  then run in the sandbox and its output checked (float result as hex bits, signed overflow wrapping,
  pointer type punning);
* a tool that would need an unpinned child fails (children not declared), is refused (a pinned child
  with a wrong hash: `childMismatch`) or cannot start it (process limit 1);
* a process tree under the Job Object: a child has the parent's AppContainer token (cannot open an
  ungranted file, can open a granted one), an executable in a data-only grant cannot be started, a
  pinned executable can, a process limit bounds the tree, and the wall limit ends every process.

Skips (exit 0) when the MinGW installation is absent.  Never busy-loops: every wait is `Sleep`.
-/
open Noema Noema.Json Noema.Api NoemaShell

namespace GccTest

def M : String := "C:/ProgramData/mingw64/mingw64"
def V : String := "x86_64-w64-mingw32/13.2.0"
def G : String := s!"{M}/lib/gcc/{V}"
def T : String := s!"{M}/x86_64-w64-mingw32"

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

def bool? (j : J) (path : List String) : Option Bool :=
  match at? j path with | some (.bool b) => some b | _ => none

def hashOf (p : String) : IO String := do
  pure (ToolRun.sha256Hex (← IO.FS.readBinFile p))

def hex16 (n : UInt64) : String :=
  let d := Nat.toDigits 16 n.toNat
  String.ofList (List.replicate (16 - d.length) '0' ++ d)

/-- `D` is the user-owned data copy of what gcc reads (see `provision`). -/
def flags (D : String) : List (List ArgPiece) :=
  ["-O2", "-fwrapv", "-fno-strict-aliasing", "-ffp-contract=off", "-fno-use-linker-plugin",
   "-Wl,--no-insert-timestamp", "-nostdinc"].map (fun s => [ArgPiece.lit s]) ++
  [[.lit "-isystem", .lit s!"{D}/gcc/include"], [.lit "-isystem", .lit s!"{D}/gcc/include-fixed"],
   [.lit "-isystem", .lit s!"{D}/mingw/include"], [.lit "-B", .lit s!"{D}/gcc/"], [.lit "-B", .lit s!"{D}/mingw/lib/"],
   [.lit "-L", .lit s!"{D}/gcc"], [.lit "-L", .lit s!"{D}/mingw/lib"]]

/-- The installation is owned by Administrators, so the sandbox cannot be given read access to it in
place (changing its ACL needs WRITE_DAC).  The data gcc reads - headers, crt objects and the
libraries named on the link line - is copied once into a directory the current user owns; that
directory is what the tool object's `readRoots` names, and it is granted read-only, no execute. -/
def provision (D : String) : IO Unit := do
  if ← System.FilePath.pathExists s!"{D}/ready" then return
  IO.FS.createDirAll s!"{D}/gcc"
  IO.FS.createDirAll s!"{D}/mingw/lib"
  for (src, dst) in [(s!"{G}/include", s!"{D}/gcc/include"), (s!"{G}/include-fixed", s!"{D}/gcc/include-fixed"),
                     (s!"{T}/include", s!"{D}/mingw/include")] do
    let o ← IO.Process.output { cmd := "robocopy", args := #[src, dst, "/E", "/NFL", "/NDL", "/NJH", "/NJS", "/NP"] }
    unless o.exitCode < 8 do throw (IO.userError s!"robocopy failed: {o.stdout}")
  for f in ["crtbegin.o", "crtend.o", "libgcc.a", "libgcc_eh.a"] do
    IO.FS.writeBinFile s!"{D}/gcc/{f}" (← IO.FS.readBinFile s!"{G}/{f}")
  for f in ["crt2.o", "libmingw32.a", "libmoldname.a", "libmingwex.a", "libmsvcrt.a", "libkernel32.a",
            "libpthread.a", "libadvapi32.a", "libshell32.a", "libuser32.a", "libiconv.a"] do
    IO.FS.writeBinFile s!"{D}/mingw/lib/{f}" (← IO.FS.readBinFile s!"{T}/lib/{f}")
  IO.FS.writeFile s!"{D}/ready" "ok"

def mkGcc (D sha : String) (nIn procs : Nat) (kids : List (String × String)) : ToolDecl :=
  { name := "mingw-gcc", sha256 := sha, paths := [s!"{M}/bin/gcc.exe"],
    args := flags D ++ List.replicate nIn [ArgPiece.inPath] ++ [[.lit "-o"], [.outPath]],
    inputs := ["in"], outputs := ["out"], env := [],
    readRoots := [D], staged := [],
    limits := ⟨1024, 60000, 60000, 8 * 1024 * 1024⟩, maxProcs := procs, children := kids }

def run (hooks : Rpc.Hooks) (st : Server) (id : Nat) (tool : String) (vals : List String)
    (ins : List (String × String)) : IO J := do
  let line := J.obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str "tool.run"),
    ("params", .obj [("tool", .str tool), ("values", .arr (vals.map .str)),
      ("inputs", .obj (ins.map fun (n, t) => (n, J.str t))),
      ("grants", .arr [.obj [("kind", .str "host.tool.run"), ("scope", .obj [("path", .str tool)])]])])]
  let (_, resp) ← Rpc.step hooks st line.render
  match parse resp with
  | .ok j => pure ((j.get? "result").getD j)
  | .error _ => pure .null

def outBlob (r : J) : Option String :=
  match r.get? "outputs" with
  | some (.arr (o :: _)) => str? o ["blob"]
  | _ => none

def main : IO UInt32 := do
  let repo ← IO.currentDir
  unless ← System.FilePath.pathExists s!"{M}/bin/gcc.exe" do
    IO.println s!"SKIP  no MinGW installation at {M}"
    return 0
  let mut bad := 0
  let D := (repo / "out" / "gcctest" / "mingw-data").toString.replace "\\" "/"
  provision D
  -- pin everything from the installed files
  let libexec := s!"{M}/libexec/gcc/{V}"
  let kidPaths := [s!"{M}/bin/libwinpthread-1.dll", s!"{libexec}/cc1.exe", s!"{libexec}/collect2.exe",
    s!"{M}/bin/libwinpthread-1.dll>{libexec}/libwinpthread-1.dll", s!"{T}/bin/as.exe", s!"{T}/bin/ld.exe"]
  let mut kids : List (String × String) := []
  for p in kidPaths do kids := kids ++ [(p, ← hashOf ((p.splitOn ">").headD p))]
  let gccSha ← hashOf s!"{M}/bin/gcc.exe"
  let flip (h : String) : String := (if h.startsWith "0" then "1" else "0") ++ (h.drop 1)
  let badKids := match kids with | (p, h) :: r => (p, flip h) :: r | [] => []
  let tools : List (String × ToolDecl) :=
    [("tool.gcc2", mkGcc D gccSha 2 4 kids), ("tool.gcc1", mkGcc D gccSha 1 4 kids),
     ("tool.gcc-nokids", mkGcc D gccSha 2 4 []), ("tool.gcc-badkid", mkGcc D gccSha 2 4 badKids)]
  let canonOk := tools.all fun (_, d) => Canon.decodeObject (Canon.encObject (.tool d)) == some (.tool d)
  bad := bad + tally (← report canonOk "tool objects with maxProcs and children: canonical round trip")
  bad := bad + tally (← report (tools.all fun (_, d) => match decObject (encObject (.tool d)) with
      | .ok o => o == .tool d | .error _ => false) "tool objects: JSON round trip")
  bad := bad + tally (← report (tools.all fun (_, d) => match Tool.ToolDecl.wf d with | .ok () => true | .error _ => false)
    "tool objects: well-formed")
  bad := bad + tally (← report (match Tool.ToolDecl.wf { (mkGcc D gccSha 2 4 kids) with maxProcs := 0 } with
      | .error _ => true | .ok () => false) "maxProcs 0 rejected by wf")
  let permit : Authority.Policy := [⟨.toolRun, .any⟩]
  let hooks : Rpc.Hooks := { shell :=
    [("tool.run", "", fun (sv : Server) (j : J) => Exec.toolRun repo sv permit j)] }
  let st0 : Server := { Server.init with api := { Server.init.api with permitted := permit } }
  let commit := J.obj [("jsonrpc", .str "2.0"), ("id", .num 1), ("method", .str "txn.commit"),
    ("params", .obj [("message", .str "gcc as data"),
      ("ops", .arr (tools.map fun (id, d) => J.obj [("put", .arr [.str id, encObject (.tool d)])]))])]
  let (st, cr) ← Rpc.step hooks st0 commit.render
  bad := bad + tally (← report (hasSub cr "\"result\"" && !hasSub cr "\"error\"") "commit: tool objects accepted" (cut cr 300))
  let mainC ← IO.FS.readFile (repo / "examples" / "gcc" / "main.c")
  let rtC ← IO.FS.readFile (repo / "examples" / "gcc" / "rt.c")
  let spawnC ← IO.FS.readFile (repo / "examples" / "gcc" / "spawner.c")
  -- 1. compile and link two translation units inside the sandbox
  -- These four calls block in the sandbox launcher. Use dedicated tasks
  -- so a pool worker blocked on a child cannot serialize the others.
  -- They share the read-only tool data and each has its own work directory.
  let submit := fun (job : IO J) => IO.asTask job Task.Priority.dedicated
  let h1 ← submit (run hooks st 2 "tool.gcc2" ["in/main.c", "in/rt.c", "out/prog.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)])
  let h4 ← submit (run hooks st 6 "tool.gcc1" ["in/spawner.c", "out/noemaspawn.exe"] [("in/spawner.c", spawnC)])
  -- the two refusals (3a, 3b) are independent of the compiles too: they run beside them
  let h3a ← submit (run hooks st 3 "tool.gcc-nokids" ["in/main.c", "in/rt.c", "out/x.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)])
  let h3b ← submit (run hooks st 4 "tool.gcc-badkid" ["in/main.c", "in/rt.c", "out/x.exe"] [("in/main.c", mainC), ("in/rt.c", rtC)])
  let work := repo / "out" / "gcctest"
  IO.FS.createDirAll (work / "data")
  -- 4. a process-tree probe, compiled by the same tool; it is the executable the tree run starts as its pinned
  -- and its data-only child, so the tree runs while the main.c + rt.c compile (1) is still going
  let r4 ← IO.ofExcept (← IO.wait h4)
  bad := bad + tally (← report (str? r4 ["outcome"] == some "ran" && num? r4 ["exitCode"] == some 0 && (outBlob r4).isSome)
    "4 gcc compiled the process-tree probe" (cut r4.render 600))
  if let some blob4 := outBlob r4 then
    let spawn := work / "noemaspawn.exe"
    IO.FS.writeBinFile spawn (← IO.FS.readBinFile blob4)
    IO.FS.writeBinFile (work / "data" / "dataprog.exe") (← IO.FS.readBinFile spawn)
    IO.FS.writeFile (work / "data" / "probe.txt") "granted\n"
    let denied := (repo / "lakefile.lean").toString
    let granted := (work / "data" / "probe.txt").toString
    let dataExe := (work / "data" / "dataprog.exe").toString
    let probeArgs := ["tree", denied, granted, dataExe, "pinned.exe"]
    let treeCfg (n : Nat) : Sandbox.SandboxConfig :=
      { cpuLimitMs := 10000, wallTimeoutMs := 1500, maxProcs := n,
        grants := [{ path := (work / "data").toString, data := true }], tree := [("pinned.exe", spawn.toString)] }
    -- both tree runs end on the wall limit: run side by side, not one after the other (WG-6324)
    let bTask ← IO.asTask (Sandbox.launch spawn.toString probeArgs "" (treeCfg 2)) Task.Priority.dedicated
    let t0 ← IO.monoMsNow
    let a ← Sandbox.launch spawn.toString probeArgs "" (treeCfg 4)
    let t1 ← IO.monoMsNow
    IO.println s!"process tree (limit 4): timedOut={a.timedOut} after {t1 - t0} ms; stdout:\n{a.stdout}stderr: {cut a.stderr 300}"
    bad := bad + tally (← report (a.timedOut && t1 - t0 < 15000) "5 the wall limit ended the tree (a sleeping parent and child)")
    bad := bad + tally (← report (hasSub a.stdout "parent-open-denied=0 parent-open-granted=1") "5 parent: ungranted file denied, granted file readable")
    bad := bad + tally (← report (hasSub a.stdout "child-open-denied=0 child-open-granted=1")
      "5 child has the parent's AppContainer token (same access: denied / granted)")
    bad := bad + tally (← report (hasSub a.stdout "child-alive=1") "5 the child ran concurrently")
    bad := bad + tally (← report (hasSub a.stdout "data-exe-start=0") "5 an executable in a data-only grant cannot be started")
    bad := bad + tally (← report (hasSub a.stdout "pinned-exe-start=1") "5 a pinned executable in the staged tree can be started")
    bad := bad + tally (← report (hasSub a.stdout "second-child-start=1 alive=1") "5 within the limit a second child runs")
    IO.println s!"INFO  a system executable (C:\\Windows\\System32\\cmd.exe, readable and executable by every AppContainer) started: {hasSub a.stdout "system-exe-start=1"}; see docs/SECURITY.md"
    let b ← IO.ofExcept (← IO.wait bTask)
    IO.println s!"process tree (limit 2): timedOut={b.timedOut}; stdout:\n{b.stdout}"
    bad := bad + tally (← report (hasSub b.stdout "child-alive=1" && !hasSub b.stdout "second-child-start=1 alive=1")
      "6 process limit 2: a third process cannot run")
    -- every process of both runs is gone
    let ps ← IO.Process.output { cmd := "tasklist", args := #["/FI", "IMAGENAME eq noemaspawn.exe", "/NH"] }
    bad := bad + tally (← report (!hasSub ps.stdout "noemaspawn.exe") "7 killing the job ended every child (no noemaspawn.exe left)" ps.stdout)
  let r1 ← IO.ofExcept (← IO.wait h1)
  IO.println s!"gcc run: exit={(num? r1 ["exitCode"]).getD 999} processes<={(num? r1 ["maxProcs"]).getD 0} stderr={cut ((str? r1 ["stderr"]).getD "") 400}"
  IO.println s!"pinned tree: {(at? r1 ["tree"]).map (·.render) |>.getD "?"}"
  bad := bad + tally (← report (str? r1 ["outcome"] == some "ran" && num? r1 ["exitCode"] == some 0 && (outBlob r1).isSome)
    "1 gcc (pinned, with pinned cc1/collect2/as/ld) compiled and linked main.c + rt.c into an exe in the sandbox"
    (cut r1.render 900))
  let some blob1 := outBlob r1 | do
    IO.println s!"\n{bad + 1} check(s) failed"
    return 1
  let progPath := work / "prog.exe"
  IO.FS.writeBinFile progPath (← IO.FS.readBinFile blob1)
  -- run the produced exe in the sandbox
  let runCfg : Sandbox.SandboxConfig := { cpuLimitMs := 5000, wallTimeoutMs := 10000 }
  let pr ← Sandbox.launch progPath.toString [] "" runCfg
  IO.println s!"prog.exe in the sandbox: exit={pr.exitCode} stdout:\n{pr.stdout}"
  let expectMix := hex16 (0.1 * 0.2 + 0.3 : Float).toBits
  bad := bad + tally (← report (pr.exitCode == 0 && !pr.timedOut) "2 the compiled exe ran in the sandbox, exit 0")
  bad := bad + tally (← report (hasSub pr.stdout s!"mix={expectMix}") s!"2 float result printed as hex bits equals IEEE a*b+0.3 ({expectMix})")
  bad := bad + tally (← report (hasSub pr.stdout "wrap=1 value=-2147483648") "2 signed overflow wraps (-fwrapv in effect)")
  bad := bad + tally (← report (hasSub pr.stdout "pun=3f800000") "2 pointer type punning defined (-fno-strict-aliasing in effect)")
  -- 3. unpinned / refused
  let r3a ← IO.ofExcept (← IO.wait h3a)
  bad := bad + tally (← report (str? r3a ["outcome"] == some "ran" && num? r3a ["exitCode"] != some 0 && (outBlob r3a).isNone)
    "3a children not declared: gcc cannot start cc1, no output" s!"exit={(num? r3a ["exitCode"]).getD 999} {cut ((str? r3a ["stderr"]).getD "") 300}")
  let r3b ← IO.ofExcept (← IO.wait h3b)
  bad := bad + tally (← report (str? r3b ["outcome"] == some "refused" && str? r3b ["code"] == some "childMismatch")
    "3b a pinned child with a different hash: refused childMismatch, nothing started" (cut r3b.render 300))
  IO.println (if bad == 0 then "\nall gcc checks passed" else s!"\n{bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)

end GccTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun _ => GccTest.main
