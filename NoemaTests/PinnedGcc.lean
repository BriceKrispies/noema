import Noema
import NoemaShell.ToolRun
import NoemaTests.CBackend
/-!
# The pinned MinGW gcc as the compiler of the C drivers (WG-6285)

The MinGW gcc installed under `C:/ProgramData/mingw64/mingw64` is declared as a `tool` object: the
binary, the children it starts (`cc1`, `collect2`, `as`, `ld`, and the DLL `cc1` loads) and every
file it reads are pinned by SHA-256 computed from the installed files.  A compile is a `tool.run`
of that object (`NoemaShell.ToolRun.runRequest`): the authority is the one a run of the tool needs
(`host.tool.run`), gcc runs inside the OS sandbox with a pinned process tree, and its output
executable is the content-addressed blob the run returns.  The C drivers (`noema-cbackend-test`,
`noema-cstage build`) compile only through this path; nothing runs the host gcc.

The installation is owned by Administrators, so the data gcc reads (headers, crt objects and the
libraries on the link line) is copied once into a directory the current user owns (`provision`).
Its flags are the backend's compile flags (`NoemaTests.CBackend.cflags`, `ldflags`).

`scripts/test.sh` and the tests of this module need the installation; when it is absent
`driverSnapshot` returns an error.
-/
open Noema Noema.Json Noema.Authority NoemaShell

namespace NoemaTests.PinnedGcc

def M : String := "C:/ProgramData/mingw64/mingw64"
def V : String := "x86_64-w64-mingw32/13.2.0"
def G : String := s!"{M}/lib/gcc/{V}"
def T : String := s!"{M}/x86_64-w64-mingw32"
def libexec : String := s!"{M}/libexec/gcc/{V}"

/-- The installed files the gcc driver starts or loads: pinned as children (`SRC>DEST` puts a DLL
where `cc1` loads it from). -/
def kidPaths : List String :=
  [s!"{M}/bin/libwinpthread-1.dll", s!"{libexec}/cc1.exe", s!"{libexec}/collect2.exe",
   s!"{M}/bin/libwinpthread-1.dll>{libexec}/libwinpthread-1.dll", s!"{T}/bin/as.exe", s!"{T}/bin/ld.exe"]

def hashOf (p : String) : IO String := do
  pure (ToolRun.sha256Hex (← IO.FS.readBinFile p))

/-- SHA-256 of the installed files the C target pins (`Codegen.C.gccPin`), under the pin's file names. -/
def installedHashes : IO (List (String × String)) := do
  let files := [("gcc.exe", s!"{M}/bin/gcc.exe"), ("cc1.exe", s!"{libexec}/cc1.exe"),
    ("collect2.exe", s!"{libexec}/collect2.exe"), ("as.exe", s!"{T}/bin/as.exe"), ("ld.exe", s!"{T}/bin/ld.exe"),
    ("libwinpthread-1.dll", s!"{M}/bin/libwinpthread-1.dll")]
  files.mapM fun (n, p) => do pure (n, ← hashOf p)

/-- The gcc driver's own flags, with the data copy `D` as the include and library roots. -/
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
def gccDataFiles : List String := ["crtbegin.o", "crtend.o", "libgcc.a", "libgcc_eh.a"]

def mingwLibFiles : List String :=
  ["crt2.o", "libmingw32.a", "libmoldname.a", "libmingwex.a", "libmsvcrt.a", "libkernel32.a",
   "libpthread.a", "libadvapi32.a", "libshell32.a", "libuser32.a", "libgdi32.a", "libiconv.a", "libuserenv.a"]

/-- What a provisioned directory holds: the marker records it, so a changed file list re-provisions
(a marker that only said "ready" kept a copy made before `libgdi32.a` was added). -/
def provisionStamp : String :=
  String.intercalate "," (gccDataFiles ++ ["|"] ++ mingwLibFiles)

def provision (D : String) : IO Unit := do
  if ← System.FilePath.pathExists s!"{D}/ready" then
    if (← IO.FS.readFile s!"{D}/ready") == provisionStamp then return
  IO.FS.createDirAll s!"{D}/gcc"
  IO.FS.createDirAll s!"{D}/mingw/lib"
  for (src, dst) in [(s!"{G}/include", s!"{D}/gcc/include"), (s!"{G}/include-fixed", s!"{D}/gcc/include-fixed"),
                     (s!"{T}/include", s!"{D}/mingw/include")] do
    let o ← IO.Process.output { cmd := "robocopy", args := #[src, dst, "/E", "/NFL", "/NDL", "/NJH", "/NJS", "/NP"] }
    unless o.exitCode < 8 do throw (IO.userError s!"robocopy failed: {o.stdout}")
  for f in gccDataFiles do
    IO.FS.writeBinFile s!"{D}/gcc/{f}" (← IO.FS.readBinFile s!"{G}/{f}")
  for f in mingwLibFiles do
    IO.FS.writeBinFile s!"{D}/mingw/lib/{f}" (← IO.FS.readBinFile s!"{T}/lib/{f}")
  IO.FS.writeFile s!"{D}/ready" provisionStamp

/-- A gcc tool object: `extra` flags after the driver's own, `nIn` input files (`inPath` holes, in
the order of the values), then `-o outPath`.  `kids` are the pinned children (path, sha256). -/
def gccTool (name D sha : String) (extra : List String) (nIn procs : Nat)
    (kids : List (String × String)) (withMap : Bool := false) : ToolDecl :=
  { name := name, sha256 := sha, paths := [s!"{M}/bin/gcc.exe"],
    -- libraries (`-l...`) follow the inputs: a static import library only supplies symbols that are
    -- already undefined when the linker reaches it (WG-6308: `-lgdi32` before the file left
    -- `StretchDIBits` unresolved).
    args := flags D ++ (extra.filter (fun s => !s.startsWith "-l")).map (fun s => [ArgPiece.lit s]) ++
      List.replicate nIn [ArgPiece.inPath] ++ (extra.filter (fun s => s.startsWith "-l")).map (fun s => [ArgPiece.lit s]) ++
      [[.lit "-o"], [.outPath]] ++
      -- the linker map (WG-6428): the byte-level check of the executable reads it, to tell which object each
      -- byte of code came from
      (if withMap then [[ArgPiece.lit "-Wl,-Map,", .outPath]] else []),
    inputs := ["in"], outputs := ["out"], env := [],
    readRoots := [D], staged := [],
    limits := ⟨2048, 300000, 300000, 64 * 1024 * 1024⟩, maxProcs := procs, children := kids }

/-- The pinned tool objects of the C driver, one per build variant: `variants` gives each object's
id and the extra flags of its variant (the backend's compile and link flags are always there).
The installation is provisioned under `repo/out/pinned-gcc`. -/
def driverSnapshot (repo : System.FilePath) (variants : List (String × List String)) :
    IO (Except String Snapshot) := do
  unless ← System.FilePath.pathExists s!"{M}/bin/gcc.exe" do
    return .error s!"no MinGW installation at {M}"
  let D := (repo / "out" / "pinned-gcc" / "mingw-data").toString.replace "\\" "/"
  provision D
  -- Use the exact digests checked against the contract for the tool and each
  -- child. ToolRun still checks every staged byte against those pins at launch.
  let found ← installedHashes
  let off := Codegen.Target.pinMismatches Codegen.C.gccPin found
  unless off.isEmpty do return .error s!"the installed gcc is not the one the C target pins: {off}"
  let some sha := found.lookup "gcc.exe" | return .error "missing compiler pin"
  let mut kids := []
  for p in kidPaths do
    let src := (p.splitOn ">").headD p
    let some name := (System.FilePath.mk src).fileName | return .error s!"invalid child path {src}"
    let some digest := found.lookup name | return .error s!"missing child pin for {src}"
    kids := kids ++ [(p, digest)]
  let cflags := NoemaTests.CBackend.cflags ++ NoemaTests.CBackend.ldflags
  let mut snap := Snapshot.empty
  for (id, extra) in variants do
    snap := snap.insert id (.tool (gccTool id D sha (cflags ++ extra) 1 4 kids (withMap := true)))
  return .ok snap

/-- One tool run of a driver-snapshot gcc object (`driverSnapshot`: it writes the executable and the
linker map): the executable's bytes and the map's text, or why it was not built. -/
def compileWithMap (repo : System.FilePath) (snap : Snapshot) (tool src : String) :
    IO (Except String (ByteArray × String)) := do
  let eff : EffectiveAuthority := ⟨[⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩]⟩
  let values := (J.arr [.str "in/program.c", .str "out/program.exe", .str "out/program.map"]).render
  let inputs := (J.obj [("in/program.c", .str src)]).render
  match ← ToolRun.runRequest repo snap eff tool values inputs with
  | .ran r =>
    if r.exitCode != 0 || r.timedOut || r.cpuLimitHit || r.memoryLimitHit then
      return .error s!"gcc exit {r.exitCode}{if r.timedOut then " (timed out)" else ""}: {r.stderr.take 600}"
    match r.outputs.find? (·.path.endsWith ".exe"), r.outputs.find? (·.path.endsWith ".map") with
    | some e, some m => return .ok (e.bytes, String.fromUTF8! m.bytes)
    | _, _ => return .error s!"gcc wrote no executable or no map (missing {r.missing})"
  | .refused r => return .error s!"tool refused: {r.code}: {r.detail}"
  | .denied r => return .error s!"tool denied: {r}"
  | .malformed w => return .error s!"tool request malformed: {w}"

/-- The reasons a verdict refuses an executable, one per line. -/
def refusalText (v : Noema.Pe.Verdict) : String :=
  "\n".intercalate (v.violations.map fun x => s!"  [{x.rule}] x{x.count}: {x.detail}")

/-- `compileWithMap`, kept under `dir/<key>.exe` and `dir/<key>.map`, where `key` is the SHA-256 of the pinned
tool object (the compiler's hash, its flags, its pinned children) and of the C text: the same text compiled by the
same pinned tool is the same executable, so a hit is the build's own output, and any change of the text, the flags
or the compiler is a miss that compiles.  The run of the executable is never cached; the byte check of the caller
runs on a hit too.  `scripts/test.sh` fills the cache in its untimed warm-up (`noema-cbackend-test --warm`). -/
def cachedCompile (repo : System.FilePath) (snap : Snapshot) (tool src : String) (dir : System.FilePath)
    (key : String) : IO (Except String (ByteArray × String)) := do
  let exeF := dir / s!"{key}.exe"
  let mapF := dir / s!"{key}.map"
  if (← exeF.pathExists) && (← mapF.pathExists) then
    return .ok (← IO.FS.readBinFile exeF, ← IO.FS.readFile mapF)
  let r ← compileWithMap repo snap tool src
  if let .ok (exe, m) := r then
    IO.FS.createDirAll dir
    IO.FS.writeBinFile exeF exe
    IO.FS.writeFile mapF m
  return r

/-- Compile one C file (`src`, the runtime followed by the program) to an executable with the pinned
gcc object `tool` of `snap`, inside the sandbox.  The executable's bytes, or why it was not built.
With a `policy`, the build is the check's: the executable and its linker map go through the byte-level
check (`Noema.Pe.check`, WG-6428) as the last step, and any violation refuses the build.  The verdict's
JSON record is written to `<record>` (when given) so a build keeps what was checked. -/
def compileC (repo : System.FilePath) (snap : Snapshot) (tool src : String)
    (policy : Option Noema.Pe.Policy := none) (record : Option System.FilePath := none)
    (cache : Option System.FilePath := none) :
    IO (Except String ByteArray) := do
  let built ← match cache, snap.get? tool with
    | some dir, some (.tool d) => cachedCompile repo snap tool src dir (ToolRun.sha256Hex
        (((Noema.Json.J.render (Noema.Api.encObject (.tool d))) ++ "\x00" ++ src).toUTF8))
    | _, _ => compileWithMap repo snap tool src
  match built with
  | .error e => return .error e
  | .ok (exe, mapText) =>
    match policy with
    | none => return .ok exe
    | some p =>
      let v := Noema.Pe.check p exe mapText
      if let some f := record then
        let j := Noema.Pe.verdictJson p.name v
        let j := match j with
          | .obj kvs => J.obj (kvs ++ [("exeSha256", J.str (ToolRun.sha256Hex exe)),
              ("linkMapSha256", J.str (ToolRun.sha256Hex mapText.toUTF8))])
          | j => j
        IO.FS.writeFile f (j.render ++ "\n")
      if v.ok then return .ok exe
      else return .error s!"the executable is refused by the byte check (policy {p.name}):
{refusalText v}"

end NoemaTests.PinnedGcc
