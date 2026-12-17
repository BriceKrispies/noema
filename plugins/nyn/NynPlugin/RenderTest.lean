import NynPlugin.Render
import NynStore.InverseTest
/-!
# Golden gate integrity fixtures (`noema-nyn-render-test`, WG-6271, WG-6330)

Runs without the GPU and without the sandbox: it checks the rules of the render gate on synthetic run records.

* a directory of copied golden PNGs with a golden environment is refused (no sealed run record);
* a sealed run record is accepted, compared, and refused when its seal, its run directory or one of its PNGs
  has changed;
* a golden environment with an unpinned (null) field yields `proved-nothing`, never `identical`, even when every
  PNG agrees;
* the Noema-built gate refuses the hash of a known nyn-built executable (the golden-1 `nemora_render.exe`), even
  with a provenance record that claims Noema built it, and accepts a Noema-built executable with a matching record;
* the subject (WG-6330): a run whose environment matches the golden, whose executable is the recorded file and
  carries an accepted provenance record, is `identical`; a different world, shader directory or driver, an
  executable without a provenance record, or a record naming another hash is `proved-nothing`.
-/
namespace NynPlugin.RenderTest
open Noema Noema.Json NoemaShell NoemaShell.Harness NynPlugin.Render

def root : System.FilePath := "out" / "render-test"

def report (ok : Bool) (name detail : String) : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"} {name}: {detail}"
  pure ok

def fieldStr (j : J) (k : String) : String := match j.get? k with | some v => v.getStr?.getD v.render | none => "-"

/-- Some bytes that stand in for a PNG; the gate compares hashes, not image decodings. -/
def fakePng (n : Nat) : String := s!"PNG-fixture-{n}\n"

/-- The fixture executable (its bytes are hashed; it is never run) and its path. -/
def exeBody : String := "EXE-fixture\n"
def exeHash : String := sha256Text exeBody
def exePath : System.FilePath := root / "exe" / "nemora_render.exe"

/-- A golden environment that pins every field (the executable is the subject, not pinned here). -/
def pinnedEnv : J := .obj [("spvFiles", .obj [("spv/a.spv", .str "s1")]),
  ("worldFiles", .str "w1"), ("worldFileCount", .num 3), ("sceneSha256", .str "c1"), ("ncamSha256", .str "n1"),
  ("stage", .arr []), ("size", .str "1600x900"), ("warmup", .num 60), ("gpus", .arr [.str "Test GPU|1.0"]),
  ("driverFiles", .obj [("testdrv.dll", .str "d1")])]

/-- The environment a run records: the golden's fields, plus the executable's hash the run recorded. -/
def runEnvOf : J := match pinnedEnv with
  | .obj kvs => .obj (kvs ++ [("exeSha256", .str exeHash)])
  | j => j

/-- A run record as `render.poses` would seal it, for PNGs in `dir/out` and the given environment. -/
def writeRecord (dir : System.FilePath) (pngs : List (String × String)) (env : J) : IO Unit := do
  let real := (← IO.FS.realPath dir).toString
  let body : J := .obj [("producedBy", .str "harness:render"), ("runDir", .str real),
    ("pngDir", .str (dir / "out").toString), ("exe", .str exePath.toString),
    ("pngs", .arr (pngs.map fun (n, h) => .obj [("name", .str n), ("sha256", .str h)])),
    ("environment", env)]
  IO.FS.writeFile (dir / "result.json") (sealRecord body).render

def writePng (dir : System.FilePath) (n : String) (body : String) : IO String := do
  IO.FS.createDirAll (dir / "out")
  IO.FS.writeFile (dir / "out" / n) body
  pure (sha256Text body)

/-- A run directory with two PNGs and a sealed record for the given environment. -/
def makeRun (name : String) (env : J) : IO System.FilePath := do
  let dir := root / name
  let h1 ← writePng dir "still_000000.png" (fakePng 0)
  let h2 ← writePng dir "still_000001.png" (fakePng 1)
  writeRecord dir [("still_000000.png", h1), ("still_000001.png", h2)] env
  pure dir

/-- A golden manifest with the given PNG hashes and no environment lines. -/
def writeManifest (f : System.FilePath) (pngs : List (String × String)) : IO Unit :=
  IO.FS.writeFile f ("## png\n" ++ String.join (pngs.map fun (n, h) => s!"{h} *{n}\n"))

def envFile (dir : System.FilePath) (name : String) (env : J) : IO System.FilePath := do
  let f := dir / name
  IO.FS.writeFile f env.render
  pure f

/-- The provenance record of the fixture executable, as the Noema build writes it. -/
def provenanceOf (sha : String) : J := .obj [("builtBy", .str "noema"), ("exeSha256", .str sha),
  ("artifact", .str "fixture")]

def writeProvenance (sha : String) : IO Unit := do
  IO.FS.writeFile (System.FilePath.mk (exePath.toString ++ ".provenance.json")) (provenanceOf sha).render

/-- `render.compare` through its method: the reply's verdict and reasons, or the refusal's message. -/
def compare (run manifest : System.FilePath) (env : Option System.FilePath) : IO (Except String (String × String)) := do
  let p : J := .obj ([("run", .str run.toString), ("manifest", .str manifest.toString)] ++
    (match env with | some f => [("env", .str f.toString)] | none => []))
  match ← renderCompare (root / ".." / "..") p with
  | .ok j => pure (.ok (fieldStr j "verdict", fieldStr j "reasons"))
  | .error (_, msg, _) => pure (.error msg)

def main : IO UInt32 := do
  IO.FS.createDirAll root
  IO.FS.createDirAll (root / "exe")
  IO.FS.writeFile exePath exeBody
  writeProvenance exeHash
  let mut bad := 0
  let tally (b : Bool) : Nat := if b then 0 else 1
  match NynStore.InverseTest.check with
  | .error e => IO.eprintln s!"FAIL Nyn inverse: {e}"; bad := bad + 1
  | .ok _ => IO.println "PASS Nyn inverse"
  let golden ← envFile root "golden.env.json" pinnedEnv
  -- 1. copied golden PNGs (and a golden environment) are not a run
  let copied := root / "copied"
  IO.FS.createDirAll copied
  let h1 ← writePng copied "still_000000.png" (fakePng 0)
  writeManifest (copied / "golden.manifest") [("still_000000.png", h1)]
  let envC ← envFile copied "golden.env.json" pinnedEnv
  let r1 ← compare copied (copied / "golden.manifest") (some envC)
  bad := bad + tally (← report (match r1 with | .error m => m.startsWith "not a render.poses run record" | .ok _ => false)
    "copied golden PNGs with a golden env are refused" (match r1 with | .error m => m | .ok (v, _) => s!"verdict {v}"))
  -- the runs share PNG names and contents; the golden manifest lists their hashes
  let manifest := root / "run.manifest"
  writeManifest manifest [("still_000000.png", sha256Text (fakePng 0)), ("still_000001.png", sha256Text (fakePng 1))]
  -- 2. the subject: a matching environment and an accepted executable give identical
  let run ← makeRun "run" runEnvOf
  let r2 ← compare run manifest (some golden)
  bad := bad + tally (← report (match r2 with | .ok ("identical", _) => true | _ => false)
    "a matching environment and an accepted executable are identical"
    (match r2 with | .ok (v, rs) => s!"verdict {v} (reasons {rs})" | .error m => m))
  -- 3. a null golden field is unpinned: proved-nothing, never identical
  let nullEnv := match pinnedEnv with
    | .obj kvs => J.obj (kvs.map fun (k, v) => if k == "gpus" then (k, .null) else (k, v))
    | j => j
  let envNull ← envFile root "golden-null.env.json" nullEnv
  let r3 ← compare run manifest (some envNull)
  bad := bad + tally (← report (match r3 with | .ok ("proved-nothing", rs) => rs.contains "gpus" | _ => false)
    "a null golden field (gpus) gives proved-nothing, not identical"
    (match r3 with | .ok (v, rs) => s!"verdict {v}, reasons {rs}" | .error m => m))
  -- 3b. the same when no golden environment is given at all
  let r3b ← compare run manifest none
  bad := bad + tally (← report (match r3b with | .ok ("proved-nothing", _) => true | _ => false)
    "no golden environment gives proved-nothing" (match r3b with | .ok (v, _) => v | .error m => m))
  -- 4. a PNG changed after the run is refused (the record's hash no longer matches)
  let runB ← makeRun "run-changed" runEnvOf
  IO.FS.writeFile (runB / "out" / "still_000001.png") (fakePng 9)
  let r4 ← compare runB manifest (some golden)
  bad := bad + tally (← report (match r4 with | .error m => m.startsWith "the run's outputs no longer match" | .ok _ => false)
    "a changed output of a run is refused" (match r4 with | .error m => m | .ok (v, _) => v))
  -- 5. a record copied to another directory names another run directory: refused
  let moved := root / "moved"
  IO.FS.createDirAll (moved / "out")
  IO.FS.writeFile (moved / "result.json") (← IO.FS.readFile (run / "result.json"))
  let r5 ← compare moved manifest (some golden)
  bad := bad + tally (← report (match r5 with | .error m => m.startsWith "not a render.poses run record" | .ok _ => false)
    "a record copied to another directory is refused" (match r5 with | .error m => m | .ok (v, _) => v))
  -- 6. a sealed record whose environment is edited: seal mismatch, refused
  let txt ← IO.FS.readFile (run / "result.json")
  IO.FS.writeFile (moved / "result.json") (txt.replace "\"gpus\":[\"Test GPU|1.0\"]" "\"gpus\":[\"Other|2\"]")
  let r6 ← compare moved manifest (some golden)
  bad := bad + tally (← report (match r6 with | .error m => m.contains "seal" | .ok _ => false)
    "an edited environment breaks the seal (refused)" (match r6 with | .error m => m | .ok (v, _) => v))
  -- 7. the Noema-built gate: the golden-1 nyn executable is refused even with a Noema provenance record
  let pins ← match ← loadPins (root / ".." / "..") with
    | .ok x => pure x
    | .error e => throw (IO.userError e)
  let golden1 := "8813e8252448d8d2092f710b578ee819e29a7c33bc9236ca6f9a9e4dbccb1bfc"
  let claim : J := .obj [("builtBy", .str "noema"), ("exeSha256", .str golden1), ("artifact", .str "fixture")]
  let gate1 := noemaBuiltGate golden1 (some claim) pins.nynBuiltExe
  bad := bad + tally (← report (match gate1 with | .error m => m.contains "known nyn-built" | .ok () => false)
    "the Noema-built gate refuses the golden-1 nyn executable" (match gate1 with | .error m => m | .ok () => "accepted"))
  -- 8. a Noema-built executable with a matching provenance record passes; a mismatched hash or builder does not
  let fresh := "ab" ++ String.join (List.replicate 31 "cd")
  let good : J := .obj [("builtBy", .str "noema"), ("exeSha256", .str fresh), ("artifact", .str "fixture")]
  let wrongHash : J := .obj [("builtBy", .str "noema"), ("exeSha256", .str golden1), ("artifact", .str "fixture")]
  let nonNoema : J := .obj [("builtBy", .str "nyn"), ("exeSha256", .str fresh), ("artifact", .str "fixture")]
  bad := bad + tally (← report (match noemaBuiltGate fresh (some good) pins.nynBuiltExe with | .ok () => true | .error _ => false)
    "a Noema-built executable with a matching provenance record passes" "")
  bad := bad + tally (← report (match noemaBuiltGate fresh (some wrongHash) pins.nynBuiltExe with | .error _ => true | .ok _ => false)
    "a provenance record naming another hash is refused" "")
  bad := bad + tally (← report (match noemaBuiltGate fresh (some nonNoema) pins.nynBuiltExe with | .error _ => true | .ok _ => false)
    "a provenance record not built by noema is refused" "")
  bad := bad + tally (← report (match noemaBuiltGate fresh none pins.nynBuiltExe with | .error _ => true | .ok _ => false)
    "an executable without a provenance record is refused" "")
  -- 9. negative subject and environment cases (WG-6330): each must be proved-nothing
  let runWorld ← makeRun "run-world" (match runEnvOf with
    | .obj kvs => J.obj (kvs.map fun (k, v) => if k == "worldFiles" then (k, .str "w2") else (k, v))
    | j => j)
  let runSpv ← makeRun "run-spv" (match runEnvOf with
    | .obj kvs => J.obj (kvs.map fun (k, v) => if k == "spvFiles" then (k, .obj [("spv/a.spv", .str "s2")]) else (k, v))
    | j => j)
  let runDriver ← makeRun "run-driver" (match runEnvOf with
    | .obj kvs => J.obj (kvs.map fun (k, v) => if k == "driverFiles" then (k, .obj [("testdrv.dll", .str "d2")]) else (k, v))
    | j => j)
  let expectRefused (name : String) (dir : System.FilePath) (must : String) : IO Nat := do
    let r ← compare dir manifest (some golden)
    pure (tally (← report (match r with | .ok ("proved-nothing", rs) => rs.contains must | _ => false) name
      (match r with | .ok (v, rs) => s!"verdict {v}, reasons {rs}" | .error m => m)))
  bad := bad + (← expectRefused "a different world is proved-nothing" runWorld "environment differs")
  bad := bad + (← expectRefused "a different shader directory is proved-nothing" runSpv "environment differs")
  bad := bad + (← expectRefused "a different driver is proved-nothing" runDriver "environment differs")
  -- 10. the executable without a provenance record, then a record naming another hash: both proved-nothing
  IO.FS.removeFile (System.FilePath.mk (exePath.toString ++ ".provenance.json"))
  bad := bad + (← expectRefused "an executable without a provenance record is proved-nothing" run "no provenance record")
  writeProvenance (String.join (List.replicate 64 "0"))
  bad := bad + (← expectRefused "a provenance record naming another hash is proved-nothing" run "names another executable hash")
  writeProvenance exeHash
  IO.println (if bad == 0 then "ALL PASS" else s!"{bad} FAILED")
  pure (if bad == 0 then 0 else 1)

end NynPlugin.RenderTest

def main : IO UInt32 := NynPlugin.RenderTest.main
