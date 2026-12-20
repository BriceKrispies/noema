import Noema
import NoemaShell.Sandbox
import NoemaShell.ExecMethods
import NoemaShell.Telemetry
import NoemaShell.Computation
import NoemaShell.Rpc
/-!
# Lean proof checking (imperative shell)

`check repo obligation proof` decides whether `proof` proves the generated statement of
`obligation` (`Noema.Evidence.Obligation.statement`), by running the pinned `lean` on the file
`Noema.Evidence.render` inside the OS sandbox (`NoemaShell.Sandbox`):

* the executable is the toolchain's `lean.exe` (`lean --print-prefix` run in the repository, so its
  `lean-toolchain` selects it).  Its path, SHA-256 and `--version` are recorded in every result,
  and the version must agree with `lean-toolchain`;
* it runs in an AppContainer with the staged toolchain capability and no network, in a Job Object with
  memory, CPU and wall-clock limits (`Limits`). The checker adds `LEAN_PATH` to the sandbox environment.
* each launch gets read and execute access to the resolved `.lake/build/lib/lean` under its own SID
  (WG-7197). Only the fresh directory `out/evidence/<nonce>` holding the input file grants write access.
* the four DLLs `lean.exe` needs are staged beside the staged executable, never granted.

The verdict is `Noema.Evidence.judge` over what was observed (exit code, limit flags, output); the
proof text is checked by `Noema.Evidence.admit` first.  Nothing here trusts the proof's own output:
only lines tagged with the per-run random nonce, produced by the trailer the proof cannot reach.

`evidence.check` is the API method.
-/
namespace NoemaShell.ProofCheck
open Noema Noema.Json Noema.Api Noema.Evidence NoemaShell.Sandbox

structure Limits where
  memoryLimitBytes : Nat := 4 * 1024 * 1024 * 1024
  cpuLimitMs : Nat := 120000
  wallTimeoutMs : Nat := 150000

structure Toolchain where
  prefixDir : System.FilePath
  lean : System.FilePath
  sha256 : String
  version : String

def hexDigit (n : Nat) : Char := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def hexOf (bs : ByteArray) : String :=
  String.join (bs.toList.map fun b =>
    let n := b.toNat
    String.ofList [hexDigit (n / 16), hexDigit (n % 16)])

def sha256File (p : System.FilePath) : IO String := do
  pure (Hash.sha256Hex (← IO.FS.readBinFile p).data.toList)

def runOut (cmd : String) (args : Array String) (cwd : System.FilePath) : IO IO.Process.Output :=
  IO.Process.output { cmd, args, cwd := some cwd }

/-- Locate the pinned toolchain and check it against `lean-toolchain`. -/
def locate (repo : System.FilePath) : IO (Except String Toolchain) := do
  let o ← runOut "lean" #["--print-prefix"] repo
  if o.exitCode != 0 then return .error s!"lean --print-prefix failed: {o.stderr}"
  let pfx ← IO.FS.realPath o.stdout.trimAscii.toString
  let lean := pfx / "bin" / "lean.exe"
  unless ← lean.pathExists do return .error s!"missing {lean}"
  let v ← runOut lean.toString #["--version"] repo
  let version := v.stdout.trimAscii.toString
  let pin := (← IO.FS.readFile (repo / "lean-toolchain")).trimAscii.toString
  let pinned := (pin.splitOn ":v").getLast?.getD pin
  unless hasSubstr version s!"version {pinned}" do
    return .error s!"toolchain mismatch: lean-toolchain pins {pin}, `lean --version` says {version}"
  return .ok { prefixDir := pfx, lean, sha256 := ← sha256File lean, version }

def stagedDlls (t : Toolchain) : List String :=
  (["libleanshared.dll", "libleanshared_1.dll", "libleanshared_2.dll", "libInit_shared.dll"] : List String).map
    fun (n : String) => (t.prefixDir / "bin" / n).toString

/-! ## The persistent staged toolchain library (WG-6266)

Granting the AppContainer read access to the toolchain's `lib/lean` (15,554 files) cost about 4 s per
launch (the inherited ACE is propagated to every file, then revoked again).  Instead the files Lean
loads on `import` (`.olean`, `.olean.private`, `.olean.server`, `.ir`, `.ir.sig`) are copied once into
`%LOCALAPPDATA%\Noema\sandbox\stage\<key>`, `key` = SHA-256 of the pinned `lean.exe`'s hash and
`--version`.  The directory carries one permanent read+execute ACE for the private capability
`stageCapName` (inherited by every file); a launch gets that capability in its token and needs no ACL
change at all.  The copy is built beside it and renamed into place.  Before each independent launch, the
tree is checked against its manifest and the installed library bytes. A mismatch
causes a rebuild or refusal before Lean runs. -/

def stageCapName : String := "noema.stage.toolchain.v1"

def stageExts : List String := [".olean", ".olean.private", ".olean.server", ".ir", ".ir.sig"]

def relOf (root p : System.FilePath) : String :=
  (p.toString.drop (root.toString.length + 1)).toString

def stageManifestLine (rel : String) (m : IO.FS.Metadata) : String :=
  s!"{rel}\t{m.byteSize}\t{m.modified.sec}.{m.modified.nsec}"

/-- The manifest of the files under `root` (not the manifest file itself), sorted. -/
def stageManifest (root : System.FilePath) : IO (List String) := do
  let files ← System.FilePath.walkDir root
  let mut out : Array String := #[]
  for f in files do
    let rel := relOf root f
    if rel == "manifest.txt" then continue
    let m ← f.metadata
    if m.type == .file then out := out.push (stageManifestLine rel m)
  pure (out.qsort (· < ·)).toList

def stageRoot : IO System.FilePath := do
  match ← IO.getEnv "LOCALAPPDATA" with
  | some d => pure (System.FilePath.mk d / "Noema" / "sandbox" / "stage")
  | none => throw (IO.userError "LOCALAPPDATA is not set")

def stageKey (t : Toolchain) : String :=
  ((Hash.sha256Hex (s!"{t.sha256}|{t.version}|{stageExts}".toUTF8.data.toList)).take 32).toString

def freshNonce : IO String := do
  pure (hexOf (← IO.getRandomBytes 16))

/-- Build the staged tree for `t` into `dest` (via a sibling directory and a rename). -/
def buildStage (t : Toolchain) (dest : System.FilePath) : IO Unit := do
  let src ← IO.FS.realPath (t.prefixDir / "lib" / "lean")
  let tmp := dest.withFileName (s!"{dest.fileName.getD "stage"}.tmp-{← freshNonce}")
  IO.FS.createDirAll tmp
  let tmp ← IO.FS.realPath tmp
  Sandbox.prepareStage tmp.toString stageCapName   -- the ACE first: every file created below inherits it
  for f in ← System.FilePath.walkDir src do
    let rel := relOf src f
    if (stageExts.any fun e => rel.endsWith e) && (← f.metadata).type == .file then
      let d := tmp / rel
      if let some par := d.parent then IO.FS.createDirAll par
      IO.FS.writeBinFile d (← IO.FS.readBinFile f)
  let man ← stageManifest tmp
  IO.FS.writeFile (tmp / "manifest.txt") ("\n".intercalate man ++ "\n")
  try IO.FS.rename tmp dest
  catch e =>
    if ← dest.pathExists then IO.FS.removeDirAll tmp   -- another process finished first
    else throw e

/-- A stage manifest is an early rejection test only. Compare the actual
library inventory and contents before trusting a previously staged tree. -/
private def matchesLibrary (t : Toolchain) (dest : System.FilePath) (count : Nat) : IO Bool := do
  let src ← IO.FS.realPath (t.prefixDir / "lib" / "lean")
  let mut seen := 0
  for f in ← System.FilePath.walkDir src do
    let rel := relOf src f
    if (stageExts.any fun e => rel.endsWith e) && (← f.metadata).type == .file then
      let staged := dest / rel
      unless ← staged.pathExists do return false
      unless (← IO.FS.readBinFile f) == (← IO.FS.readBinFile staged) do return false
      seen := seen + 1
  return seen == count

/-- The staged library directory for `t`, built if missing or if it no longer matches its manifest. -/
def ensureStage (t : Toolchain) : IO System.FilePath := do
  let dest := (← stageRoot) / stageKey t
  IO.FS.createDirAll (← stageRoot)
  let ok ← do
    if !(← (dest / "manifest.txt").pathExists) then pure false
    else
      let want := ((← IO.FS.readFile (dest / "manifest.txt")).splitOn "\n").filter (· != "")
      if want != (← stageManifest dest) then pure false else matchesLibrary t dest want.length
  if !ok then
    if ← dest.pathExists then
      IO.FS.rename dest (dest.withFileName (s!"{dest.fileName.getD "stage"}.stale-{← freshNonce}"))
    buildStage t dest
    unless ← matchesLibrary t dest (← stageManifest dest).length do
      throw (IO.userError "staged library differs from installed toolchain")
  IO.FS.realPath dest

/-- Run the pinned `lean` on `file` inside the sandbox. -/
def runLean (repo : System.FilePath) (t : Toolchain) (workDir file : System.FilePath) (lim : Limits) :
    IO Observed := do
  let toolLib ← ensureStage t
  let noemaLib ← IO.FS.realPath (repo / ".lake" / "build" / "lib" / "lean")
  let cfg : SandboxConfig :=
    { memoryLimitBytes := lim.memoryLimitBytes, cpuLimitMs := lim.cpuLimitMs,
      wallTimeoutMs := lim.wallTimeoutMs,
      grants := [{ path := noemaLib.toString }, { path := workDir.toString, write := true }],
      stage := stagedDlls t, stageCap := stageCapName,
      env := [("LEAN_PATH", toolLib.toString ++ ";" ++ noemaLib.toString)] }
  let r ← launch t.lean.toString [file.toString] "" cfg
  pure { exitCode := r.exitCode.toNat, timedOut := r.timedOut, memoryLimitHit := r.memoryLimitHit,
         cpuLimitHit := r.cpuLimitHit, stdout := r.stdout, stderr := r.stderr }

/-- Resolve the live toolchain on every independent check. -/
def locateCached := locate

def conclusive : Noema.Evidence.Outcome → Bool
  | .proven .. => true
  | .refused r _ =>
    match r.reason with
    | .sorryUsed | .axiomUsed | .statementMismatch | .extraDeclaration | .elaborationError
    | .forbiddenToken | .malformed => true
    | _ => false

def noemaOleanSha (repo : System.FilePath) : IO String :=
  sha256File (repo / ".lake" / "build" / "lib" / "lean" / "Noema.olean")

def provenOutcome (repo : System.FilePath) (t : Toolchain) (o : Noema.Evidence.Obligation) (h : String)
    (axioms : List String) : IO Noema.Evidence.Outcome := do
  let oleanSha ← noemaOleanSha repo
  pure (.proven o.statement h axioms
    { leanPath := t.lean.toString, leanSha256 := t.sha256, leanVersion := t.version,
      noemaOleans := s!"{(repo / ".lake" / "build" / "lib" / "lean").toString} (Noema.olean sha256 {oleanSha})" })

/-- Judge the original observation. A diagnostic's temporary directory is
different for every sandbox, including between batch and single-file checks.
Canonicalize the generated filename, trailer tag and transport line endings
before applying the display limit. Preserve positions, messages and the
refusal selected by the original checker. -/
private def judgeFile (file nonce : String) (obs : Observed) : Except Noema.Evidence.Refusal Noema.Evidence.Verdict :=
  match judge nonce obs with
  | .error ⟨.elaborationError, _⟩ =>
    let text := ((obs.stdout ++ "\n" ++ obs.stderr).crlfToLf.replace file "Obligation.lean").replace
      s!"NOEMA {nonce} " "NOEMA <nonce> "
    .error ⟨.elaborationError, (text.take 600).toString⟩
  | other => other

/-- Check a proof of an obligation.  `filter := false` skips the token restriction (used only by the
fixture runner to exercise the second line of defence: the trailer's own checks). -/
def checkOnce (repo : System.FilePath) (t : Toolchain) (o : Noema.Evidence.Obligation) (proof : String)
    (lim : Limits) (h : String) : IO Noema.Evidence.Outcome := do
  let nonce ← freshNonce
  let dir := repo / "out" / "evidence" / nonce
  IO.FS.createDirAll (repo / "out" / "evidence")
  IO.FS.createDir dir
  let dir ← IO.FS.realPath dir
  let file := dir / "Obligation.lean"
  IO.FS.writeFile file (render o proof nonce)
  let obs ← try Telemetry.span "evidence.lean" (runLean repo t dir file lim)
    catch e => return .refused ⟨.checkerFailure, s!"sandbox: {e}"⟩ h
  match judgeFile file.toString nonce obs with
  | .error r => pure (.refused r h)
  | .ok v => provenOutcome repo t o h v.axioms

/-- Live checks never consult another request's compiler or proof outcome. -/
def checkUncached (repo : System.FilePath) (o : Noema.Evidence.Obligation) (proof : String) (lim : Limits := {})
    (filter : Bool := true) : IO Noema.Evidence.Outcome := do
  let h := statementHash o
  if filter then
    if let some r := admit o proof then return .refused r h
  let repo ← IO.FS.realPath repo
  match ← locateCached repo with
  | .error e => return .refused ⟨.checkerFailure, e⟩ h
  | .ok t => checkOnce repo t o proof lim h

def check (repo : System.FilePath) (o : Noema.Evidence.Obligation) (proof : String) (lim : Limits := {})
    (filter : Bool := true) : IO Noema.Evidence.Outcome :=
  checkUncached repo o proof lim filter

/-! ## Several obligations in one Lean process (WG-6266) -/

/-- The path of the batch driver `noema-lean-batch` (built by `lake build noemaleanbatch`). -/
def batchExe (repo : System.FilePath) : System.FilePath :=
  repo / ".lake" / "build" / "bin" / "noema-lean-batch.exe"

/-- Split the driver's frames `NOEMA-BATCH <i> <exit> <len>\n<payload>\n` into (exit, payload) per file;
`none` when the output is not exactly `n` well-formed frames. -/
def parseFrames (out : String) (n : Nat) : Option (Array (Nat × String)) := do
  let bytes := out.toUTF8
  let mut pos := 0
  let mut res : Array (Nat × String) := #[]
  for i in [0:n] do
    -- the header line
    let mut e := pos
    while e < bytes.size && bytes[e]! != 10 do e := e + 1
    if e >= bytes.size then none
    let hdr := (String.fromUTF8? (bytes.extract pos e)).getD ""
    match hdr.splitOn " " with
    | ["NOEMA-BATCH", idx, code, len] =>
      let (some idx, some code, some len) := (idx.toNat?, code.toNat?, len.toNat?) | none
      if idx != i || e + 1 + len + 1 > bytes.size then none
      let payload ← String.fromUTF8? (bytes.extract (e + 1) (e + 1 + len))
      res := res.push (code, payload)
      pos := e + 1 + len + 1
    | _ => none
  if pos == bytes.size then some res else none

/-- Check several obligations with one sandboxed Lean process: the `noema-lean-batch` driver imports
`Lean` and `Noema` once and elaborates each file from that imported environment, so one file's
declarations, macros and axioms cannot reach another's.  Each outcome is the one `check` would give:
`judge` runs on each file's own output with the same nonce discipline, and a batch that hits a limit,
fails to start, or answers in the wrong shape is redone one obligation at a time with `check`.  The
items must come from one trust domain (they share a process); production `evidence.check` is unchanged.
`lim` applies to the whole batch. -/
def checkMany (repo : System.FilePath) (items : Array (Noema.Evidence.Obligation × String × Bool))
    (lim : Limits := {}) : IO (Array Noema.Evidence.Outcome) := do
  let repo ← IO.FS.realPath repo
  let single (i : Nat) : IO Noema.Evidence.Outcome := do
    let (o, p, f) := items[i]!
    check repo o p lim f
  let fallback : IO (Array Noema.Evidence.Outcome) := do
    let mut out := #[]
    for i in [0:items.size] do out := out.push (← single i)
    pure out
  match ← locateCached repo with
  | .error _ => fallback
  | .ok t =>
    unless ← (batchExe repo).pathExists do return ← fallback
    let batchNonce ← freshNonce
    let root := repo / "out" / "evidence" / batchNonce
    IO.FS.createDirAll root
    let root ← IO.FS.realPath root
    -- Each request checks its own complete set of obligations.
    let mut result : Array (Option Noema.Evidence.Outcome) := Array.replicate items.size none
    let mut todo : Array (Nat × String × String) := #[]   -- index, nonce, file
    for i in [0:items.size] do
      let (o, proof, filter) := items[i]!
      let h := statementHash o
      if filter then
        if let some r := admit o proof then
          result := result.set! i (some (.refused r h))
          continue
      let nonce ← freshNonce
      let dir := root / s!"{todo.size}"
      IO.FS.createDir dir
      let file := dir / "Obligation.lean"
      IO.FS.writeFile file (render o proof nonce)
      todo := todo.push (i, nonce, file.toString)
    if !todo.isEmpty then
      let toolLib ← ensureStage t
      let noemaLib ← IO.FS.realPath (repo / ".lake" / "build" / "lib" / "lean")
      let cfg : SandboxConfig :=
        { memoryLimitBytes := lim.memoryLimitBytes, cpuLimitMs := lim.cpuLimitMs,
          wallTimeoutMs := lim.wallTimeoutMs,
          grants := [{ path := noemaLib.toString }, { path := root.toString, write := true }],
          stage := stagedDlls t, stageCap := stageCapName,
          env := [("LEAN_PATH", toolLib.toString ++ ";" ++ noemaLib.toString)] }
      let r ← try
          some <$> Telemetry.span "evidence.lean.batch"
            (launch (batchExe repo).toString (todo.toList.map (·.2.2)) "" cfg)
        catch _ => pure none
      let frames := match r with
        | some r => if r.timedOut || r.cpuLimitHit || r.memoryLimitHit || r.exitCode != 0 then none
                    else parseFrames r.stdout todo.size
        | none => none
      match frames with
      | none =>
        for (i, _, _) in todo do result := result.set! i (some (← single i))
      | some fs =>
        for k in [0:todo.size] do
          let (i, nonce, file) := todo[k]!
          let (o, _, _) := items[i]!
          let h := statementHash o
          let (code, text) := fs[k]!
          let out : Noema.Evidence.Outcome ←
            match judgeFile file nonce
              { exitCode := code, timedOut := false, memoryLimitHit := false,
                cpuLimitHit := false, stdout := text, stderr := "" } with
            | .error r => pure (.refused r h)
            | .ok v => provenOutcome repo t o h v.axioms
          result := result.set! i (some out)
    pure (result.map fun r => r.getD (.refused ⟨.checkerFailure, "no result"⟩ ""))

/-! ## API method -/

def descriptions : List (String × String) :=
  [("evidence.check", "Check Lean proof evidence. Params: obligation {kind: \"ruleSound\", rule: Lean term of type Noema.Rewrite.RewriteRule} | {kind: \"primAgree\", binders: [{name, type}], fast, reference} (fast/reference: Lean terms; the statement is forall binders, fast binders = reference binders), proof (a Lean tactic script), limits (optional {wallMs, cpuMs, memoryMb}, only lowering the defaults). Runs the pinned lean in the OS sandbox (no network; read: toolchain and Noema oleans; write: a fresh directory) and accepts only if lean exits 0, there is no sorry, the axioms are within propext, Classical.choice, Quot.sound, and the theorem is exactly the generated statement. Result: {status: \"proven\", evidence: {leanTerm}, statement, statementHash, axioms, checker {leanPath, leanSha256, leanVersion, noemaOleans}} or {status: \"refused\", reason: forbidden-token | malformed | statement-mismatch | extra-declaration | sorry | axiom | timeout | memory-limit | elaboration-error | checker-failure, detail}.")]

def decLimits (j : J) : Limits := Id.run do
  let d : Limits := {}
  let get (k : String) (cap : Nat) (mul : Nat) : Nat :=
    match j.get? k with
    | some (.num n) => if n > 0 then min n.toNat cap * mul else cap * mul
    | _ => cap * mul
  { memoryLimitBytes := get "memoryMb" (d.memoryLimitBytes / 1048576) 1048576,
    cpuLimitMs := get "cpuMs" d.cpuLimitMs 1, wallTimeoutMs := get "wallMs" d.wallTimeoutMs 1 }

/-- The result of one explicit batch, scoped to its frozen inputs. It cannot
be populated by a caller or implicitly consulted by another RPC request. -/
private structure Batch where
  repo : System.FilePath
  results : List (String × String × Noema.Evidence.Outcome)

private def checkBatch (repo : System.FilePath) (items : Array (Noema.Evidence.Obligation × String × Bool)) :
    IO Batch := do
  let repo ← IO.FS.realPath repo
  let outs ← checkMany repo items
  let results := (items.toList.zip outs.toList).filterMap fun ((o, proof, filter), out) =>
    if filter && conclusive out then some (o.statement, proof, out) else none
  return ⟨repo, results⟩

private def inBatch (batch : Option Batch) (repo : System.FilePath) (o : Noema.Evidence.Obligation)
    (proof : String) (lim : Limits := {}) : IO Noema.Evidence.Outcome := do
  if let some b := batch then
    let d : Limits := {}
    if b.repo == (← IO.FS.realPath repo) && lim.memoryLimitBytes == d.memoryLimitBytes &&
        lim.cpuLimitMs == d.cpuLimitMs && lim.wallTimeoutMs == d.wallTimeoutMs then
      if let some (_, _, out) := b.results.find? (fun p => p.1 == o.statement && p.2.1 == proof) then
        if ← Computation.validationEnabled then
          return ← Computation.verify "proof.verdict"
            (fun a b => (a.toJson "").render == (b.toJson "").render) out (check repo o proof lim)
        return out
  check repo o proof lim

private def evidenceFor (repo : System.FilePath) (_sv : Server) (p : J) (batch : Option Batch := none) :
    IO (Except (Int × String × J) J) := do
  match (do
      let o ← decObligation (← field p "obligation")
      let proof ← fieldStr p "proof"
      let lim := match p.get? "limits" with | some l => decLimits l | none => {}
      pure (o, proof, lim) : D _) with
  | .error e => pure (.error (eParams, e, .null))
  | .ok (o, proof, lim) =>
    let out ← Telemetry.span "evidence.check" (inBatch batch repo o proof lim)
    pure (.ok (out.toJson proof))

/-! ## Attesting primitive agreement proofs for a commit -/

/-- The `primAgree` obligation a primitive object declares, with its proof (only for a `proven`
claim backed by `Evidence.leanTerm`).  The statement is the one rendered from the object
(`Primitive.renderStatement`), never the stored text: admission refuses stored text that differs. -/
def primObligation (pd : PrimitiveDecl) : Option (Noema.Evidence.Obligation × String) :=
  match pd.agreement, (Primitive.renderStatement pd).toOption with
  | some a, some r =>
    match a.status, a.evidence with
    | .proven, .leanTerm proof => some (.primAgree r.binders r.fast r.reference, proof)
    | _, _ => none
  | _, _ => none

/-- The `proven` agreement of each primitive of a snapshot that the sandboxed checker accepts for its
rendered statement.  Live calls independently check their proof obligations. -/
private def attestedFor (repo : System.FilePath) (s : Snapshot) (batch : Option Batch := none) : IO (List (ObjId × PrimitiveDecl)) := do
  let mut att : List (ObjId × PrimitiveDecl) := []
  for e in s.entries do
    if let .primitive pd := e.2 then
      if let some (o, proof) := primObligation pd then
        match ← inBatch batch repo o proof with
        | .proven .. => att := att ++ [(e.1, pd)]
        | .refused .. => pure ()
  pure att

/-- Before a request is handled: the checker's verdicts on the primitives the request reads.
A transaction attests the agreement proofs it writes (`CommitPolicy.primAttested`, for this request
only).  Compile and plan requests (`exec.native`, `primitive.plan`) attest every primitive of the
revision they read (`Primitive.Policy.attested`), so a persisted `proven` label is substituted only
when the checker accepts its statement now. -/
private def prepareFor (repo : System.FilePath) (sv : Server) (req : J) (batch : Option Batch := none) : IO Server := do
  match req.get? "method" with
  | some (.str m) =>
    let params := (req.get? "params").getD (.obj [])
    if m == "exec.native" || m == "primitive.plan" then
      match revOf sv.api params with
      | .ok rv =>
        let att ← attestedFor repo rv.snapshot batch
        return { sv with api := { sv.api with primPolicy := { sv.api.primPolicy with attested := att } } }
      | .error _ => return sv
    else if m != "txn.commit" && m != "txn.preview" && m != "txn.propose" then return sv
    else
    match params.get? "ops" with
    | none => return sv
    | some opsJ =>
      match decList decOp opsJ with
      | .error _ => return sv
      | .ok ops =>
        let mut att : List (ObjId × PrimitiveDecl) := []
        for op in ops do
          if let .put id (.primitive pd) := op then
            if let some (o, proof) := primObligation pd then
              match ← inBatch batch repo o proof with
              | .proven .. => att := att ++ [(id, pd)]
              | .refused .. => pure ()
        return { sv with api := { sv.api with policy := { sv.api.policy with primAttested := att } } }
  | _ => return sv

private def methodsFor (repo : System.FilePath) (batch : Option Batch := none) :
    List (String × String × (Server → J → IO (Except (Int × String × J) J))) :=
  descriptions.map fun (n, d) => (n, d, fun sv j => evidenceFor repo sv j batch)

-- Live request handlers have no parameter through which another request's
-- observation can supply a verdict.
def evidenceCheck (repo : System.FilePath) (sv : Server) (p : J) := evidenceFor repo sv p

def methods (repo : System.FilePath) := methodsFor repo

def attestSnapshot (repo : System.FilePath) (s : Snapshot) := attestedFor repo s

def attestPrimitives (repo : System.FilePath) (sv : Server) (req : J) := prepareFor repo sv req

/-- Run a single, already enumerated fixture batch. Only this replay of the
frozen requests can use its outcomes. No batch or hook escapes to the server. -/
def replayBatch (repo : System.FilePath) (items : Array (Noema.Evidence.Obligation × String × Bool))
    (lines : List String) (extra : Rpc.Hooks) : IO (Server × List String) := do
  let batch := some (← checkBatch repo items)
  let hooks : Rpc.Hooks :=
    { extra with shell := extra.shell ++ methodsFor repo batch,
                 prepare := fun sv j => prepareFor repo sv j batch }
  let mut st := Server.init
  let mut answers := #[]
  for line in lines do
    let (next, response) ← Rpc.step hooks st line
    st := next
    answers := answers.push response
  return (st, answers.toList)

end NoemaShell.ProofCheck
