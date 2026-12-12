import Noema
import NoemaShell.Sandbox
/-!
# Toolchain trees: staging by hash manifest (imperative shell, WG-6575)

A `tool` object may carry a `ToolTree` (`Noema.ToolTree`): the manifest (relative path, size, SHA-256 per
file) of a directory tree the binary needs around itself, such as an SDK installed under `C:\Program Files`
whose ACL the sandbox cannot be granted.  This module copies such a tree once into a user-owned folder,

    %LOCALAPPDATA%\Noema\toolchains\<manifest hash>\

verifies every file, and lets the AppContainer read it (never write it).  Nothing in it knows what the
toolchain is; the object names the files.

* **Key.**  `treeKey` is the SHA-256 of the manifest's canonical text (`Noema.Tool.treeText`).  A different
  file set, size or hash is a different key, so a tree is never updated in place.
* **Staging** (`stage`).  Every file is read from the source hints (tree path prefix to host directory), its
  size and SHA-256 (the pure `Noema.Hash.sha256`) are compared with the manifest, and the verified bytes
  are what is written (no check-then-use gap on the source).  A file that does not match refuses the whole
  staging by name and nothing is put in place: the copy is built in a sibling directory and renamed.
* **Read access.**  The directory carries one permanent read+execute ACE for a private capability SID
  (`capName`, derived from the key, `Sandbox.prepareStage`), set before the files are copied so that they
  inherit it.  A launch that carries the capability (`SandboxConfig.stageCap`) reads the tree and no launch
  changes any ACL on it.  Nothing grants write: the AppContainer cannot modify the tree.
* **Reuse** (`ensure`).  A later run compares the staged tree with the record written at staging (every
  file's path, size and modification time; no file missing, none extra).  Any difference is the refusal
  `treeMismatch`, naming the file; the tree is never repaired by a run.  `stage … restage` is the explicit
  command: it moves the old copy aside (`<key>.stale-<nonce>`, never deleted) and builds a new one.
  `verify` rehashes every staged file against the manifest.
-/
namespace NoemaShell.Toolchain

open Noema Noema.Tool

def shaHex (b : ByteArray) : String := Noema.Canon.toHex (Hash.sha256 b).data.toList

/-- The tree's key: SHA-256 of its canonical manifest text (64 lowercase hex digits). -/
def treeKey (t : ToolTree) : String := shaHex (treeText t).toUTF8

/-- The capability name that reads the staged tree of `t`; no system object refers to it. -/
def capName (t : ToolTree) : String := "noema.toolchain.v1." ++ treeKey t

/-- `%LOCALAPPDATA%\Noema\toolchains` (`NOEMA_TOOLCHAINS` overrides it, for a machine without a profile). -/
def root : IO System.FilePath := do
  match ← IO.getEnv "NOEMA_TOOLCHAINS" with
  | some d => if d.isEmpty then throw (IO.userError "NOEMA_TOOLCHAINS is empty") else pure (System.FilePath.mk d)
  | none =>
    match ← IO.getEnv "LOCALAPPDATA" with
    | some d => pure (System.FilePath.mk d / "Noema" / "toolchains")
    | none => throw (IO.userError "LOCALAPPDATA is not set")

/-- The folder name of a tree: the first 32 hex digits (128 bits) of its key.  Windows paths are limited to
260 characters and a toolchain's deepest file is over 100 below the folder, so the full 64 digits do not fit. -/
def dirName (t : ToolTree) : String := (treeKey t).take 32 |>.toString

def dirOf (base : System.FilePath) (t : ToolTree) : System.FilePath := base / dirName t

def joinRel (base : System.FilePath) (rel : String) : System.FilePath :=
  (rel.splitOn "/").foldl (fun (acc : System.FilePath) (c : String) => acc / c) base

def relOf (base p : System.FilePath) : String :=
  ((p.toString.drop (base.toString.length + 1)).toString).replace "\\" "/"

def nonce : IO String := do
  pure (Noema.Persist.hexStr (← IO.getRandomBytes 4).data.toList)

def stamp (m : IO.FS.Metadata) : String := s!"{m.modified.sec}.{m.modified.nsec}"

/-- The record written when a tree is staged: one line per file, in manifest order,
`path TAB size TAB sha256 TAB modified`. -/
def recordLine (f : TreeFile) (m : IO.FS.Metadata) : String := s!"{f.path}\t{f.size}\t{f.sha256}\t{stamp m}"

/-- Where a tree file is read from: a source hint naming the file itself, else the longest source-hint
directory prefix that covers it. -/
def sourceOf (t : ToolTree) (path : String) : Option System.FilePath :=
  match t.sources.find? (fun (pre, _) => pre == path) with
  | some (_, file) => some (System.FilePath.mk file)   -- a source naming the one file itself
  | none =>
  let covers := t.sources.filter fun (pre, _) => pre.isEmpty || path.startsWith (pre ++ "/")
  match covers.foldl (fun (best : Option (String × String)) c =>
      match best with
      | none => some c
      | some b => if c.1.length > b.1.length then some c else best) none with
  | none => none
  | some (pre, dir) => some (joinRel (System.FilePath.mk dir) (if pre.isEmpty then path else (path.drop (pre.length + 1)).toString))

structure StageReport where
  key : String
  dir : String
  files : Nat
  bytes : Nat
  /-- true when this call copied and verified the tree; false when it reused a staged one -/
  built : Bool
  /-- where a replaced copy was moved (restage only) -/
  movedAside : Option String := none

/-- Copy and verify the tree into `dest` (built in a sibling directory, then renamed into place). -/
def build (t : ToolTree) (dest : System.FilePath) : IO (Except Refusal Unit) := do
  let tmp := dest.withFileName (s!"{dest.fileName.getD "tree"}.t{← nonce}")
  IO.FS.createDirAll tmp
  let tmp ← IO.FS.realPath tmp
  try
    Sandbox.prepareStage tmp.toString (capName t)   -- the ACE first: every file created below inherits it
    let mut lines : Array String := #[]
    for f in t.files do
      let some src := sourceOf t f.path
        | IO.FS.removeDirAll tmp; return .error (.treeSource f.path "no source directory covers it")
      unless ← src.pathExists do
        IO.FS.removeDirAll tmp; return .error (.treeSource f.path s!"missing at its source")
      let bytes ← IO.FS.readBinFile src
      if bytes.size != f.size then
        IO.FS.removeDirAll tmp
        return .error (.treeSource f.path s!"is {bytes.size} bytes at its source, the manifest says {f.size}")
      let h := shaHex bytes
      if h != f.sha256 then
        IO.FS.removeDirAll tmp
        return .error (.treeSource f.path s!"hashes to {h} at its source, the manifest says {f.sha256}")
      let d := joinRel tmp f.path
      if let some par := d.parent then IO.FS.createDirAll par
      IO.FS.writeBinFile d bytes
      lines := lines.push (recordLine f (← d.metadata))
    IO.FS.writeFile (tmp / "manifest.txt") ("\n".intercalate lines.toList ++ "\n")
    -- `check` trusts size and modification time.  A file system stamps writes from a coarse clock (about 16 ms on
    -- Windows), so a same-size rewrite in the tick that staged a file would keep its recorded stamp.  Wait here until
    -- the file system's own clock has passed every recorded stamp: any later write then gets a later stamp.
    let latest := (← t.files.mapM fun f => do return (← (joinRel tmp f.path).metadata).modified).foldl
      (fun a b => if b.sec > a.sec || (b.sec == a.sec && b.nsec.toNat > a.nsec.toNat) then b else a) ⟨0, 0⟩
    let probe := tmp / ".clock"
    let mut waited := 0
    repeat
      IO.FS.writeFile probe ""
      let m := (← probe.metadata).modified
      if m.sec > latest.sec || (m.sec == latest.sec && m.nsec.toNat > latest.nsec.toNat) || waited ≥ 200 then break
      IO.sleep 2
      waited := waited + 1
    IO.FS.removeFile probe
    try IO.FS.rename tmp dest
    catch e =>
      if ← dest.pathExists then IO.FS.removeDirAll tmp   -- another process finished first
      else throw e
    return .ok ()
  catch e =>
    if ← tmp.pathExists then IO.FS.removeDirAll tmp
    throw e

/-- Compare the staged tree with its record and the manifest: every problem as (file, what is wrong).
Fast: sizes and modification times, no hashing. -/
def check (t : ToolTree) (dir : System.FilePath) : IO (List (String × String)) := do
  let recPath := dir / "manifest.txt"
  unless ← recPath.pathExists do return [("manifest.txt", "the staging record is missing")]
  let mut recd : Std.HashMap String (Nat × String) := {}
  for l in (← IO.FS.readFile recPath).splitOn "\n" do
    match l.splitOn "\t" with
    | [p, n, _, m] => recd := recd.insert p (n.toNat?.getD 0, m)
    | _ => pure ()
  let mut bad : Array (String × String) := #[]
  let mut known : Std.HashSet String := {}
  for f in t.files do
    known := known.insert f.path
    let p := joinRel dir f.path
    if !(← p.pathExists) then bad := bad.push (f.path, "is missing")
    else
      let m ← p.metadata
      if m.byteSize.toNat != f.size then
        bad := bad.push (f.path, s!"is {m.byteSize} bytes, the manifest says {f.size}")
      else match recd.get? f.path with
        | some (_, st) => if st != stamp m then bad := bad.push (f.path, "was modified after staging")
        | none => bad := bad.push (f.path, "is not in the staging record")
  for p in ← System.FilePath.walkDir dir do
    let rel := relOf dir p
    if rel == "manifest.txt" || known.contains rel then continue
    if (← p.metadata).type == .file then bad := bad.push (rel, "is not in the manifest")
  return bad.toList

def describeProblems (bad : List (String × String)) : Refusal :=
  match bad with
  | [] => .environment "no problem"
  | (f, w) :: [] => .treeMismatch f w
  | (f, w) :: (g, _) :: rest => .treeMismatch f s!"{w} ({rest.length + 1} more problem(s); the next is '{g}')"

/-- The staged directory of `t`, staged now if it does not exist yet (first use), else checked against its
record.  Never repairs: a mismatch is a refusal naming the file. -/
def ensure (base : System.FilePath) (t : ToolTree) : IO (Except Refusal (System.FilePath × Option StageReport)) := do
  let dest := dirOf base t
  IO.FS.createDirAll base
  if !(← dest.pathExists) then
    match ← build t dest with
    | .error r => return .error r
    | .ok () =>
      let real ← IO.FS.realPath dest
      return .ok (real, some { key := treeKey t, dir := real.toString, files := t.files.length, bytes := treeBytes t, built := true })
  else
    let real ← IO.FS.realPath dest
    match ← check t real with
    | [] => return .ok (real, none)
    | bad => return .error (describeProblems bad)

/-- The explicit staging command.  `restage` moves a staged copy aside first (never deletes it). -/
def stage (base : System.FilePath) (t : ToolTree) (restage : Bool) : IO (Except Refusal StageReport) := do
  let dest := dirOf base t
  let mut aside : Option String := none
  if restage && (← dest.pathExists) then
    let to := dest.withFileName (s!"{dest.fileName.getD "tree"}.stale-{← nonce}")
    IO.FS.rename dest to
    aside := some to.toString
  match ← ensure base t with
  | .error r => return .error r
  | .ok (dir, some rep) => return .ok { rep with movedAside := aside, dir := dir.toString }
  | .ok (dir, none) =>
    return .ok { key := treeKey t, dir := dir.toString, files := t.files.length, bytes := treeBytes t, built := false }

/-- Rehash every staged file against the manifest: (file, problem), empty when the copy is exact. -/
def verifyFull (base : System.FilePath) (t : ToolTree) : IO (Except Refusal (List (String × String))) := do
  let dest := dirOf base t
  unless ← dest.pathExists do return .error (.treeMismatch "" s!"the tree is not staged ({dest})")
  let mut bad : Array (String × String) := #[]
  for f in t.files do
    let p := joinRel dest f.path
    if !(← p.pathExists) then bad := bad.push (f.path, "is missing"); continue
    let b ← IO.FS.readBinFile p
    if b.size != f.size then bad := bad.push (f.path, s!"is {b.size} bytes, the manifest says {f.size}")
    else if shaHex b != f.sha256 then bad := bad.push (f.path, "does not hash as the manifest says")
  return .ok (bad ++ (← check t dest).toArray.filter (fun (_, w) => w == "is not in the manifest")).toList

/-- Build a manifest from host directories: every file under each (prefix, directory) source, at
`prefix/relative path` (prefix empty = the tree root); a source that is a file is that one file at the path `prefix`, except paths equal to or below an `exclude`.
Each file is read and hashed. -/
def manifestOf (exe : String) (sources : List (String × String)) (exclude : List String) (execWork : Bool := false) : IO (Except String ToolTree) := do
  let mut files : Array TreeFile := #[]
  for (pre, dir) in sources do
    let base := System.FilePath.mk dir
    if (← base.pathExists) && !(← base.isDir) then   -- the source names one file, at the tree path `pre`
      if pre.isEmpty then return .error s!"source '{dir}' is a file and needs a tree path"
      let b ← IO.FS.readBinFile base
      files := files.push ⟨pre, b.size, shaHex b⟩
      continue
    unless ← base.isDir do return .error s!"source '{dir}' is not a directory"
    let base ← IO.FS.realPath base
    for p in ← System.FilePath.walkDir base do
      let m ← p.metadata
      unless m.type == .file do continue
      let rel0 := relOf base p
      let rel := if pre.isEmpty then rel0 else pre ++ "/" ++ rel0
      if exclude.any (fun e => rel == e || rel.startsWith (e ++ "/")) then continue
      let b ← IO.FS.readBinFile p
      files := files.push ⟨rel, b.size, shaHex b⟩
  let sorted := files.qsort (fun a b => a.path < b.path)
  let t : ToolTree := ⟨exe, sorted.toList, sources, execWork⟩
  match t.files.find? (·.path == exe) with
  | none => return .error s!"the binary '{exe}' is not among the {t.files.length} files"
  | some f =>
    match t.wf f.sha256 with
    | .ok () => return .ok t
    | .error e => return .error e

/-! ## Command line (`noema toolchain …`) -/

def treeReport (key : String) (t : ToolTree) : Json.J :=
  .obj [("key", .str key), ("files", .num t.files.length), ("bytes", .num (treeBytes t)), ("exe", .str t.exe)]

/-- A tree from a file holding either the tree itself or a tool object that has a `tree`. -/
def loadTree (file : String) : IO (Except String ToolTree) := do
  match Json.parse (← IO.FS.readFile file) with
  | .error e => return .error s!"{file}: {e}"
  | .ok j =>
    let j := match j.get? "tool" with | some tj => tj | none => j
    match Api.decToolTreeJ (j.get? "tree" |>.orElse fun _ => some j) with
    | .ok (some t) => return .ok t
    | .ok none => return .error s!"{file}: no toolchain tree"
    | .error e => return .error s!"{file}: {e}"

def usage : String :=
  "noema toolchain manifest EXE [--src PREFIX=DIR]... [--exclude PATH]... [--exec-work] [--out FILE]   hash a directory tree into a tree manifest (PREFIX . = the root)
" ++
  "noema toolchain stage TREE.json [--restage]   copy and verify the tree into the toolchains folder, keyed by the manifest hash (--restage moves a changed copy aside first)
" ++
  "noema toolchain verify TREE.json              rehash every staged file against the manifest
" ++
  "noema toolchain status TREE.json              the key, the staged directory and whether it still matches its record"

def refusalText (r : Refusal) : String := s!"{r.code}: {r.detail}"

def cli : List String → IO UInt32
  | "manifest" :: exe :: rest => do
    let rec go (srcs : List (String × String)) (ex : List String) (out : Option String) (xw : Bool) : List String → Except String (List (String × String) × List String × Option String × Bool)
      | "--src" :: kv :: more => match kv.splitOn "=" with
        | pre :: dir => go (srcs ++ [((if pre == "." then "" else pre), "=".intercalate dir)]) ex out xw more
        | [] => .error "bad --src"
      | "--exclude" :: e :: more => go srcs (ex ++ [e]) out xw more
      | "--exec-work" :: more => go srcs ex out true more
      | "--out" :: f :: more => go srcs ex (some f) xw more
      | [] => .ok (srcs, ex, out, xw)
      | x :: _ => .error s!"unexpected {x}"
    match go [] [] none false rest with
    | .error e => IO.eprintln s!"noema toolchain manifest: {e}"; pure 2
    | .ok (srcs, ex, out, xw) =>
      match ← manifestOf exe srcs ex xw with
      | .error e => IO.eprintln s!"noema toolchain manifest: {e}"; pure 1
      | .ok t =>
        let txt := (Api.encToolTreeJ t).render
        match out with
        | some f => IO.FS.writeFile f txt
        | none => IO.println txt
        IO.eprintln s!"manifest: {t.files.length} files, {treeBytes t} bytes, key {treeKey t}"
        pure 0
  | ["stage", f] => stageCmd f false
  | ["stage", f, "--restage"] => stageCmd f true
  | ["verify", f] => do
    match ← loadTree f with
    | .error e => IO.eprintln e; pure 2
    | .ok t =>
      match ← verifyFull (← root) t with
      | .error r => IO.eprintln (refusalText r); pure 1
      | .ok [] => IO.println (treeReport (treeKey t) t |>.render); pure 0
      | .ok bad =>
        for (p, w) in bad do IO.eprintln s!"toolchain {treeKey t}: '{p}' {w}"
        pure 1
  | ["status", f] => do
    match ← loadTree f with
    | .error e => IO.eprintln e; pure 2
    | .ok t =>
      let dest := dirOf (← root) t
      let staged ← dest.pathExists
      let bad ← if staged then check t dest else pure []
      IO.println (Json.J.obj [("key", .str (treeKey t)), ("dir", .str dest.toString), ("staged", .bool staged),
        ("matchesRecord", .bool (staged && bad.isEmpty)),
        ("problems", .arr (bad.map fun (p, w) => .str s!"{p} {w}"))]).render
      pure (if staged && bad.isEmpty then 0 else 1)
  | _ => do IO.eprintln usage; pure 2
where
  stageCmd (f : String) (restage : Bool) : IO UInt32 := do
    match ← loadTree f with
    | .error e => IO.eprintln e; pure 2
    | .ok t =>
      match ← stage (← root) t restage with
      | .error r => IO.eprintln (refusalText r); pure 1
      | .ok rep =>
        IO.println (Json.J.obj ([("key", .str rep.key), ("dir", .str rep.dir), ("files", .num rep.files), ("bytes", .num rep.bytes),
          ("built", .bool rep.built)] ++ (match rep.movedAside with | some a => [("movedAside", .str a)] | none => []))).render
        pure 0

end NoemaShell.Toolchain
