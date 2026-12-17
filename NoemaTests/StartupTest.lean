import Noema
import NoemaTests.SandboxBatch
import NoemaTests.PinnedGcc
/-!
# `noema-startup-test`: how a Noema-built executable starts (WG-6427)

The C runtime's startup (`nrt_take_switches`, the program prologue's `nrt_auth_done`, in
`codegen/runtime/noema_rt.c`) is compiled with the pinned gcc together with a small driver
(`NoemaTests/c/startup_driver.c`) that does what an executable's `main` and prologue do.  For each
case (an authority manifest and a command line) the driver runs in the sandbox (8 GB memory cap, 10
minute wall limit, no grants) and what it prints must equal what the Lean model
`Noema.Authority.startup` says: the grant set, the arguments left over, or the named refusal and the
exit code 15.

The cases cover: no switches; switches inside the manifest; switches beyond it; malformed switches;
a compiled-in file grant (refused); `--print-authority` (the embedded manifest's text equals the
Lean rendering that goes in the build record).

Usage: `noema-startup-test`.
-/
open Noema Noema.Authority NoemaShell

namespace NoemaTests.StartupTest

/-- A native root as a path capability. -/
def rootCap (k : Kind) (path : String) : Capability :=
  match parseNative path with
  | .ok r => ⟨k, .path r⟩
  | .error _ => ⟨k, .any⟩

def anyCap (k : Kind) : Capability := ⟨k, .any⟩

def readKinds : List Kind := [.fileRead, .fileReadBegin]
def writeKinds : List Kind := [.fileWrite, .fileMove, .fileRemove]

/-- The manifests the cases use. -/
def mFull : Policy := (readKinds ++ writeKinds).map anyCap
def mData : Policy := readKinds.map (rootCap · "C:/data")
def mReadOnly : Policy := [anyCap .fileRead]
def mWriteOut : Policy := writeKinds.map (rootCap · "C:/out/run")
def mEmpty : Policy := []
/-- A program that reads, describes and lists under `C:/data` (WG-6519: `host.file.meta`, `host.file.list`). -/
def mScan : Policy := [Kind.fileRead, .fileMeta, .fileList].map (rootCap · "C:/data")

structure Case where
  name : String
  manifest : Policy
  args : List String

def cases : List Case :=
  let c (n : String) (m : Policy) (a : List String) : Case := ⟨n, m, a⟩
  [ -- the cases: no switch, grants inside the manifest, refusals beyond it, malformed switches, network syntax
    c "no switches: full manifest" mFull ["a", "b"],
    c "no switches: other options pass through" mData ["--out", "f.txt", "--fs-root", "C:/x"],
    c "read and write, other arguments kept" mFull ["p", "--allow-read", "C:/a", "q", "--allow-write", "C:/b/c", "r"],
    c "repeated switches keep their order" mFull ["--allow-read", "C:/a", "--allow-read", "C:/b", "--allow-write", "C:/c"],
    c "UNC root" mFull ["--allow-read", "//srv/share/data"],
    c "backslashes and case" mFull ["--allow-read", "C:\\Work\\In"],
    c "read at the manifest root" mData ["--allow-read", "C:/data"],
    c "write inside a write manifest" mWriteOut ["--allow-write", "C:/out/run/x"],
    c "manifest without readbegin: only read is granted" mReadOnly ["--allow-read", "C:/x"],
    c "read switch grants meta and list" mScan ["--allow-read", "C:/data/src"],
    c "meta and list beyond the manifest" mScan ["--allow-read", "C:/other"],
    c "read above (parent)" mWriteOut ["--allow-write", "C:/out"],
    c "sibling with the root as a string prefix" mData ["--allow-read", "C:/data2"],
    c "other drive" mData ["--allow-read", "D:/data"],
    c "UNC against a drive manifest" mData ["--allow-read", "//srv/share/data"],
    c "write switch, read-only manifest" mReadOnly ["--allow-write", "C:/x"],
    c "read switch, write manifest" mWriteOut ["--allow-read", "C:/out/run"],
    c "empty manifest, read" mEmpty ["--allow-read", "C:/x"],
    c "first of two exceeds" mData ["--allow-read", "C:/data/a", "--allow-read", "C:/zzz", "--allow-read", "C:/data/b"],
    c "network switch: the manifest holds no network capability" mFull ["--allow-net", "example.com:443"],
    c "read without a value" mFull ["--allow-read"],
    c "relative directory" mFull ["--allow-read", "data/x"],
    c "empty directory" mFull ["--allow-read", ""],
    c "dotdot" mFull ["--allow-read", "C:/a/../b"],
    c "drive root" mFull ["--allow-read", "C:/"],
    c "drive-relative" mFull ["--allow-read", "C:data"],
    c "device name" mFull ["--allow-read", "C:/work/con"],
    c "alternate data stream" mFull ["--allow-read", "C:/work/f:s"],
    c "device namespace" mFull ["--allow-read", "//./C:/x"],
    c "wildcard character" mFull ["--allow-read", "C:/w*"],
    c "trailing dot component" mFull ["--allow-read", "C:/work./x"],
    c "doubled separator" mFull ["--allow-read", "C:/a//b"],
    c "trailing separator" mFull ["--allow-read", "C:/a/"],
    c "UNC without a share" mFull ["--allow-read", "//srv"],
    c "unknown access switch" mFull ["--allow-exec", "x"],
    c "malformed after beyond: the syntax error wins" mData ["--allow-read", "C:/other", "--allow-write", "bad"],
    c "switch name as a value" mFull ["--allow-read", "--allow-write"],
    c "net: no port" mFull ["--allow-net", "example.com"],
    c "net: port zero" mFull ["--allow-net", "example.com:0"],
    c "net: port too large" mFull ["--allow-net", "example.com:65536"],
    c "net: leading zero in the port" mFull ["--allow-net", "example.com:080"],
    c "net: port with a sign" mFull ["--allow-net", "example.com:+80"],
    c "net: empty host" mFull ["--allow-net", ":80"],
    c "net: two ports" mFull ["--allow-net", "example.com:80:81"],
    c "net: wildcard without a name" mFull ["--allow-net", "*.:80"],
    c "net: wildcard over an address" mFull ["--allow-net", "*.127.0.0.1:80"],
    c "net: octal IPv4" mFull ["--allow-net", "0177.0.0.1:80"],
    c "net: IPv4 field too large" mFull ["--allow-net", "1.2.3.256:80"],
    c "net: empty label" mFull ["--allow-net", "a..b:80"],
    c "net: label starting with a dash" mFull ["--allow-net", "-a.com:80"],
    c "net: trailing dot" mFull ["--allow-net", "example.com.:80"],
    c "net: bad IPv6 literal" mFull ["--allow-net", "[zz]:80"],
    c "net: IPv6 without a port" mFull ["--allow-net", "[::1]"],
    c "net: unclosed IPv6" mFull ["--allow-net", "[::1:80"] ]

/-- The expected observation of a case, from the Lean model: (stdout, stderr, exit code). -/
def expected (c : Case) : String × String × Nat :=
  match startup c.manifest c.args with
  | .ok (G, rest) =>
    ("GRANTS " ++ G.render ++ "\n" ++ String.join (rest.map fun a => "A " ++ a ++ "\n"), "", 0)
  | .error e => ("", "noema runtime: " ++ e.render ++ "\n", 15)

/-- The manifest as the driver's standard input. -/
def specOf (M : Policy) : String :=
  String.join (M.map fun c =>
    let k := (NoemaTests.CBackend.kindCode c.kind).getD 99
    match c.scope with
    | .any => s!"M {k} any\n"
    | .path r => s!"M {k} path {" ".intercalate r}\n"
    | _ => "")

def batchMemory : Nat := 8000000000
def batchMs : Nat := 600000

def cap (s : String) : String := String.ofList (s.toList.take 300)

def run (exe : String) (args : List String) (stdin : String) : IO Sandbox.SandboxResult :=
  Sandbox.launch exe args stdin
    { memoryLimitBytes := batchMemory, cpuLimitMs := batchMs, wallTimeoutMs := batchMs }

end NoemaTests.StartupTest

open NoemaTests.StartupTest in
def main (args : List String) : IO UInt32 := do
  let repo ← IO.currentDir
  let tool := "tool.startup"
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [(tool, [])] with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
  let rd (p : String) := IO.FS.readFile (repo / p)
  let src := "#define NRT_LIBRARY 1\n" ++ (← rd "codegen/runtime/noema_rt.c") ++ "\n" ++
    (← rd "codegen/runtime/noema_win.c") ++ "\n" ++ (← rd "codegen/runtime/noema_fx_file.c") ++ "\n" ++
    (← rd "NoemaTests/c/startup_driver.c")
  let built ← NoemaTests.PinnedGcc.compileC repo snap tool src (cache := some (repo / "out" / "cbackend-cache"))
  let bytes ← match built with
    | .ok b => pure b
    | .error e => do IO.println s!"FAIL compile: {e}"; return 1
  -- `--warm` (scripts/test.sh, untimed): the compile is cached, nothing runs
  if args.contains "--warm" then return 0
  let dir := repo / "out" / "startup"
  IO.FS.createDirAll dir
  IO.FS.writeBinFile (dir / "startup.exe") bytes
  let exe := (← IO.FS.realPath (dir / "startup.exe")).toString
  let mut failed := 0
  let mut passed := 0
  let results ← NoemaTests.sandboxBatch cases fun c => run exe c.args (specOf c.manifest)
  for (c, r) in results do
    let (so, se, code) := expected c
    let ok := r.stdout == so && r.stderr == se && r.exitCode.toNat == code && !r.timedOut
    if ok then passed := passed + 1
    else
      failed := failed + 1
      IO.println s!"FAIL {c.name}: args {c.args}"
      IO.println s!"  lean: exit {code} stdout {(cap so).quote} stderr {(cap se).quote}"
      IO.println s!"  c:    exit {r.exitCode} stdout {(cap r.stdout).quote} stderr {(cap r.stderr).quote}"
  IO.println s!"agreement: {passed} of {cases.length} cases agree with the Lean model"
  -- the embedded manifest's text is the Lean rendering recorded in the build record
  for (name, m) in [("full", mFull), ("data", mData)] do
    let r ← run exe ["--print-authority"] (specOf m)
    let want := "{\"authorityManifest\":" ++ manifestText m ++ "}\n"
    if r.stdout == want && r.exitCode == 0 then passed := passed + 1
    else
      failed := failed + 1
      IO.println s!"FAIL print-authority {name}: want {(cap want).quote} got {(cap r.stdout).quote} exit {r.exitCode}"
  IO.println s!"build record of the data manifest: {manifestRecord mData}"
  -- a file or network grant compiled into the program is refused
  for k in [24, 33] do
    let r ← run exe [] s!"G {k}\n"
    let want := "noema runtime: authority: a file or network grant cannot be compiled in; it comes from --allow-read, --allow-write or --allow-net\n"
    if r.stderr == want && r.exitCode == 70 then passed := passed + 1
    else
      failed := failed + 1
      IO.println s!"FAIL compiled-in grant of kind {k}: exit {r.exitCode} stderr {(cap r.stderr).quote}"
  -- a compiled-in grant of another kind (console write) still works and is never touched by switches
  let r ← run exe [] "G 0\n"
  if r.stdout.startsWith "GRANTS [{\"op\":\"host.console.write\"" && r.exitCode == 0 then passed := passed + 1
  else
    failed := failed + 1
    IO.println s!"FAIL compiled-in console grant: exit {r.exitCode} stdout {(cap r.stdout).quote}"
  IO.println s!"{passed} checks passed, {failed} failed"
  return if failed == 0 then 0 else 1
