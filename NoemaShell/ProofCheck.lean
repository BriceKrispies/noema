import Noema
import NoemaShell.Sandbox
import NoemaShell.ExecMethods
import NoemaShell.Telemetry
/-!
# Lean proof checking (imperative shell)

`check repo obligation proof` decides whether `proof` proves the generated statement of
`obligation` (`Noema.Evidence.Obligation.statement`), by running the pinned `lean` on the file
`Noema.Evidence.render` inside the OS sandbox (`NoemaShell.Sandbox`):

* the executable is the toolchain's `lean.exe` (`lean --print-prefix` run in the repository, so its
  `lean-toolchain` selects it).  Its path, SHA-256 and `--version` are recorded in every result,
  and the version must agree with `lean-toolchain`;
* it runs in an AppContainer without capabilities and without network, in a Job Object with
  memory, CPU and wall-clock limits (`Limits`), with an empty environment apart from
  `LEAN_PATH`;
* read grants: the toolchain's `lib/lean` and Noema's built `.lake/build/lib/lean`;
  write grant: only the fresh directory `out/evidence/<nonce>` that holds the input file;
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

/-- Run the pinned `lean` on `file` inside the sandbox. -/
def runLean (repo : System.FilePath) (t : Toolchain) (workDir file : System.FilePath) (lim : Limits) :
    IO Observed := do
  let toolLib ← IO.FS.realPath (t.prefixDir / "lib" / "lean")
  let noemaLib ← IO.FS.realPath (repo / ".lake" / "build" / "lib" / "lean")
  let cfg : SandboxConfig :=
    { memoryLimitBytes := lim.memoryLimitBytes, cpuLimitMs := lim.cpuLimitMs,
      wallTimeoutMs := lim.wallTimeoutMs,
      grants := [{ path := toolLib.toString }, { path := noemaLib.toString },
                 { path := workDir.toString, write := true }],
      stage := stagedDlls t,
      env := [("LEAN_PATH", toolLib.toString ++ ";" ++ noemaLib.toString)] }
  let r ← launch t.lean.toString [file.toString] "" cfg
  pure { exitCode := r.exitCode.toNat, timedOut := r.timedOut, memoryLimitHit := r.memoryLimitHit,
         cpuLimitHit := r.cpuLimitHit, stdout := r.stdout, stderr := r.stderr }

def freshNonce : IO String := do
  pure (hexOf (← IO.getRandomBytes 16))

/-- Check a proof of an obligation.  `filter := false` skips the token restriction (used only by the
fixture runner to exercise the second line of defence: the trailer's own checks). -/
def check (repo : System.FilePath) (o : Noema.Evidence.Obligation) (proof : String) (lim : Limits := {})
    (filter : Bool := true) : IO Noema.Evidence.Outcome := do
  let h := statementHash o
  if filter then
    if let some r := admit o proof then return .refused r h
  let repo ← IO.FS.realPath repo
  match ← locate repo with
  | .error e => return .refused ⟨.checkerFailure, e⟩ h
  | .ok t =>
    let nonce ← freshNonce
    let dir := repo / "out" / "evidence" / nonce
    IO.FS.createDirAll (repo / "out" / "evidence")
    IO.FS.createDir dir
    let dir ← IO.FS.realPath dir
    let file := dir / "Obligation.lean"
    IO.FS.writeFile file (render o proof nonce)
    let obs ← try Telemetry.span "evidence.lean" (runLean repo t dir file lim)
      catch e => return .refused ⟨.checkerFailure, s!"sandbox: {e}"⟩ h
    match judge nonce obs with
    | .error r => pure (.refused r h)
    | .ok v =>
      let oleanSha ← sha256File (repo / ".lake" / "build" / "lib" / "lean" / "Noema.olean")
      pure (.proven o.statement h v.axioms
        { leanPath := t.lean.toString, leanSha256 := t.sha256, leanVersion := t.version,
          noemaOleans := s!"{(repo / ".lake" / "build" / "lib" / "lean").toString} (Noema.olean sha256 {oleanSha})" })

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

def evidenceCheck (repo : System.FilePath) (_sv : Server) (p : J) :
    IO (Except (Int × String × J) J) := do
  match (do
      let o ← decObligation (← field p "obligation")
      let proof ← fieldStr p "proof"
      let lim := match p.get? "limits" with | some l => decLimits l | none => {}
      pure (o, proof, lim) : D _) with
  | .error e => pure (.error (eParams, e, .null))
  | .ok (o, proof, lim) =>
    let out ← Telemetry.span "evidence.check" (check repo o proof lim)
    pure (.ok (out.toJson proof))

/-! ## Attesting primitive agreement proofs for a commit -/

/-- The `primAgree` obligation a primitive object declares, with its proof (only for a `proven`
claim backed by `Evidence.leanTerm`). -/
def primObligation (pd : PrimitiveDecl) : Option (Noema.Evidence.Obligation × String) :=
  match pd.fast, pd.agreement with
  | some _, some a =>
    match a.status, a.evidence with
    | .proven, .leanTerm proof => some (.primAgree a.binders a.fast a.reference, proof)
    | _, _ => none
  | _, _ => none

/-- Before a transaction request is handled: run the sandboxed checker on the agreement proof of
every primitive the request writes, and record those it accepts in the commit policy
(`CommitPolicy.primAttested`), for this request only.  A proof the checker refuses leaves the
primitive unattested, so the pure gate refuses its `proven` claim. -/
def attestPrimitives (repo : System.FilePath) (sv : Server) (req : J) : IO Server := do
  match req.get? "method" with
  | some (.str m) =>
    if m != "txn.commit" && m != "txn.preview" && m != "txn.propose" then return sv
    let params := (req.get? "params").getD (.obj [])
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
              match ← check repo o proof with
              | .proven .. => att := att ++ [(id, pd)]
              | .refused .. => pure ()
        return { sv with api := { sv.api with policy := { sv.api.policy with primAttested := att } } }
  | _ => return sv

def methods (repo : System.FilePath) :
    List (String × String × (Server → J → IO (Except (Int × String × J) J))) :=
  descriptions.map fun (n, d) => (n, d, evidenceCheck repo)

end NoemaShell.ProofCheck
