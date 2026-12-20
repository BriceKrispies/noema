import NoemaShell.Telemetry
import NoemaShell.Sandbox
import Codegen.Tail
import NoemaTests.TypeScriptTarget
import NoemaTests.TargetFixture
import NoemaTests.CBackend
import NoemaTests.PinnedGcc
import Codegen.Kernel
import Codegen.Rust
/-!
# The target contract and C's conformance to it (`noema-target-test`, WG-6497)

`Codegen.Target` is the contract every code target implements; `Codegen.C.target` is the first conforming
target.  The checks (no argument; milliseconds, no sandbox):

* **byte identity**: the C text of the fixture modules (`NoemaTests.TargetFixture`) has the SHA-256 recorded
  from the printer before the contract existed, and `Codegen.C.emit` of a module without refusals is that same
  text;
* **table**: every construct id of the model C lists (`Target.allModelIds` without `Target.valueIds`) is covered by the fixture module and is not
  `unlisted` in C's table; a width or a name the table does not list is refused;
* **named refusals**: a 128-bit integer, a 16-bit float, a call through a non-function type, a producer's
  refusal marker and a reserved name are each refused by construct id and place, and nothing is printed; the
  host operations the backend declines are the table's `host.` refusals;
* **lowering table**: C's primitive table is the set `NoemaTests.CBackend.primCode` accepts (read from its
  source), so the table and the lowering cannot drift;
* **flags and toolchain**: every compile flag set in use satisfies the target's required and forbidden flags;
  the installed MinGW files hash as `Codegen.C.gccPin` says (skipped without the installation);
* **agreement hook**: `Target.disagreements` names exactly the observable fields that differ.

`--run` (a coordinator check, not part of the test run): prints the two small programs of the fixture through
the contract, compiles them with the pinned gcc tool object in the sandbox, runs them in the sandbox with the
agreement hook's memory and wall limits, and compares each exit code with the value computed here.
Output under `out/wg6497-target/`.
-/
open Codegen Codegen.Target NoemaTests.TargetFixture

namespace NoemaTests.TargetTest

def report (ok : Bool) (name : String) (detail : String := "") : IO Nat := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure (if ok then 0 else 1)

def digestOf (t : Text) : String := Noema.Hash.sha256HexBA (Text.render t).toUTF8

/-- SHA-256 of the C text of each fixture, recorded from `Codegen.C.unit` before `Codegen.Target` existed. -/
def golden : List (String × String) :=
  [("everything", "cfb47ec4b7fc931c9d48807d1bf27d9faa43c54b12c855d5a68ae3da9a2de0d8"),
   ("runStack", "ee48f0bfd134aeed5c604a6eaccb1b18fe01a94fc01089c82fb9fcfc8acab2c1"),
   ("runStack.lift", "d7a416346d5eb63ff52e1c5099cfe2be8ef4c265bec04b65327361a7f0984661"),
   ("runLoop", "defd0af0cf586025f11aa3b61cde28f74ecba041742d01d60f731a95db23d8e2"),
   ("badWidth", "a53a7c745747c4d6a1618e28fd3921ec283b01499a967ccb67edfabceb1bd271"),
   ("badCallInd", "11cdbf313d06072db370227d7a27cb7b4eb55817d10674396ca192588b94bebd"),
   ("badMarker", "1f6fa0ce94cf6368ea7a3b7749bdc96ad59469636465ac12a255c2b372e032f3"),
   ("badName", "7d84d865f06e6691e225c0543bd23573ab416160ed5878f78df937cff6c008c8"),
   ("badFloat", "ea0a99bf8a8f77481612f6f41a7582b39d4edd4fc37c26fbe95c1ca812820e0f")]

def fixtures : List (String × Module) :=
  [("everything", everything), ("runStack", runStack), ("runStack.lift", Tail.lift "cyc" [] runStack),
   ("runLoop", runLoop), ("badWidth", badWidth), ("badCallInd", badCallInd), ("badMarker", badMarker),
   ("badName", badName), ("badFloat", badFloat)]

/-- The constructs a module's refusals name. -/
def names (rs : List Refusal) : List String := rs.map (·.construct)

def namesOf (m : Module) : List String := names (Codegen.C.check m)

/-- The ids the module uses, over all its places. -/
def idsOf (m : Module) : List String :=
  (moduleUses m).foldl (fun acc u => u.ids.foldl add acc) []

/-- The `ok "<name>"` entries of `primCode` in the source of `NoemaTests/CBackend.lean`. -/
def primCodeNames (src : String) : List String :=
  let body := ((src.splitOn "def primCode").getD 1 "").splitOn "def utf8" |>.headD ""
  ((body.splitOn "ok \"").drop 1).map (fun s => (s.splitOn "\"").headD "")

def sortedUnique (xs : List String) : List String :=
  (xs.foldl (fun acc x => if acc.contains x then acc else acc ++ [x]) []).toArray.qsort (· < ·) |>.toList

def checks : IO Nat := do
  let mut bad := 0
  for (name, ok) in NoemaTests.TypeScriptTarget.checks do
    bad := bad + (← report ok ("TypeScript target " ++ name))
  let spec := Codegen.C.spec
  -- byte identity
  for (n, m) in fixtures do
    let want := (golden.lookup n).getD "?"
    bad := bad + (← report (digestOf (Codegen.C.unit m) == want) s!"C text of {n} is the recorded one")
  match Codegen.C.emit everything with
  | .ok t => bad := bad + (← report (digestOf t == (golden.lookup "everything").getD "?") "emit prints the same text as unit")
  | .refused rs => bad := bad + (← report false "everything is printable" (String.intercalate "; " (rs.map Refusal.text)))
  -- table
  let used := idsOf everything
  -- the value constructs (sums, arrays; WG-6501) are not C's: C refuses them as unlisted (`NoemaTests.RustTest`)
  let cIds := Target.allModelIds.filter (fun i => !Target.valueIds.contains i && !Target.kernelIds.contains i)
  bad := bad + (← report (cIds.all used.contains) "the fixture uses every construct id of the model C lists"
    (String.intercalate "," (cIds.filter (!used.contains ·))))
  bad := bad + (← report (cIds.all fun i => (spec.why i).isNone) "no construct id of the model C lists is unlisted or refused for C"
    (String.intercalate "," (cIds.filter fun i => (spec.why i).isSome)))
  bad := bad + (← report (Target.valueIds.all fun i => (spec.why i).isSome) "C does not list the value constructs (sums, arrays)")
  bad := bad + (← report ((Codegen.C.check everything).isEmpty) "C prints the fixture with no refusal")
  bad := bad + (← report ((spec.why "ty.sint.48").isSome && (spec.why "ex.future").isSome)
    "a width or a construct the table does not list is refused")
  -- named refusals
  bad := bad + (← report (namesOf badWidth == ["ty.sint.128"]) "128-bit integer refused by name" (toString (namesOf badWidth)))
  bad := bad + (← report (namesOf badFloat == ["ty.float.16"]) "16-bit float refused by name" (toString (namesOf badFloat)))
  bad := bad + (← report (namesOf badCallInd == ["model.callInd.signature"]) "call through a non-function type refused by name"
    (toString (namesOf badCallInd)))
  bad := bad + (← report (namesOf badMarker == ["lowering.refused.ECG_REFUSED_OPCODE_7"]) "a producer's refusal marker is refused by name"
    (toString (namesOf badMarker)))
  -- WG-6864: positional field names have a shape no target reserves, for any field count
  let fieldOk := (List.range 4096).all fun k => Codegen.Kernel.isFieldNameShape (Codegen.Kernel.fieldName k)
  let allReserved := Codegen.Rust.reservedWords ++ Codegen.C.reservedWords
  bad := bad + (← report (fieldOk && allReserved.all fun w => !Codegen.Kernel.isFieldNameShape w)
    "positional field names (f_<n>, 4096 of them) match no reserved word of Rust or C")
  bad := bad + (← report (namesOf badName == ["name.reserved"]) "a reserved name is refused" (toString (namesOf badName)))
  bad := bad + (← report ((Codegen.C.check badWidth).all fun r => r.site == "func wide" && r.target == "c")
    "a refusal carries the target and the place")
  bad := bad + (← report (match Codegen.C.emit badWidth with | .refused _ => true | .ok _ => false)
    "a module with a refusal prints nothing")
  bad := bad + (← report (Codegen.C.refusedHostOps.toArray.qsort (· < ·) ==
      #["host.net.connect", "host.net.listen", "host.net.resolve", "host.tool.run"] &&
      NoemaTests.CBackend.refusedOps == Codegen.C.refusedHostOps)
    "the host operations the backend declines are the table's")
  -- the lowering's table
  let src ← IO.FS.readFile "NoemaTests/CBackend.lean"
  bad := bad + (← report (sortedUnique (primCodeNames src) == sortedUnique Codegen.C.primNames)
    "C's primitive table is what primCode accepts"
    s!"{(sortedUnique (primCodeNames src)).length} in primCode, {Codegen.C.primNames.length} in the table")
  bad := bad + (← report (spec.supports? "prim.intAdd" && !spec.supports? "prim.noSuchPrimitive")
    "a primitive outside the table is refused")
  -- flags and toolchain
  bad := bad + (← report (stepProblems spec == []) "the target's own build step carries the required flags")
  bad := bad + (← report ((flagProblems spec (NoemaTests.CBackend.cflags ++ NoemaTests.CBackend.ldflags)) == [] &&
      (flagProblems spec (Codegen.C.flagsWith ["-fno-math-errno"])) == [] && Codegen.C.flagsWith [] == Codegen.C.flags)
    "the flag sets in use (backend, whole-valley build) satisfy the contract")
  bad := bad + (← report (flagProblems spec ["-O2", "-ffast-math"] ==
      ["flag.missing:-fwrapv", "flag.missing:-fno-strict-aliasing", "flag.missing:-ffp-contract=off",
       "flag.missing:-std=gnu11", "flag.forbidden:-ffast-math"])
    "a flag set without the required flags, or with a forbidden one, is named")
  if ← System.FilePath.pathExists s!"{NoemaTests.PinnedGcc.M}/bin/gcc.exe" then
    let found ← NoemaTests.PinnedGcc.installedHashes
    bad := bad + (← report ((pinMismatches Codegen.C.gccPin found).isEmpty) "the installed MinGW files hash as the target's pin says"
      (toString (pinMismatches Codegen.C.gccPin found)))
    let wrong := (found.map fun (n, h) => (n, if n == "gcc.exe" then "0" ++ h.drop 1 else h))
    bad := bad + (← report ((pinMismatches Codegen.C.gccPin wrong).length == 1) "a changed compiler is a named mismatch")
  else IO.println "SKIP  no MinGW installation: pin check"
  -- agreement
  let h := spec.agreement
  let o : Observation := { outcome := "ok", console := "a\n", exit := 0 }
  bad := bad + (← report (disagreements h o o == [] && disagreements h o { o with console := "b" } == ["console"] &&
      disagreements h o { o with exit := 3, outcome := "fail" } == ["outcome", "exit"])
    "the agreement hook names the observable fields that differ")
  -- the build key changes with the table, the flags and the printed text
  let k0 := Codegen.C.target.buildKeyInput runLoop
  let t1 : Target Module := { Codegen.C.target with spec := { spec with version := 2 } }
  bad := bad + (← report (k0 != t1.buildKeyInput runLoop && k0 != Codegen.C.target.buildKeyInput runStack)
    "the build key input changes with the target's version and with the module")
  pure bad

/-! ## `--run` -/

def refStack : Nat := (if 10000000 % 2 == 0 then 1 else 0) + 10 * (if 10000001 % 2 == 0 then 1 else 2)
def refLoop : Nat := (List.range 10).foldl (fun a i => a + i * i) 0 + 7

def runOne (repo : System.FilePath) (snap : Noema.Snapshot) (name : String) (m : Module) (expect : Nat) : IO Nat := do
  let h := Codegen.C.spec.agreement
  let src ← match Codegen.C.emit m with
    | .ok t => pure (Text.render t)
    | .refused rs => do IO.println s!"FAIL  {name}: refused: {rs.map Refusal.text}"; return 1
  let dir := repo / "out" / "wg6497-target" / name
  IO.FS.createDirAll dir
  IO.FS.writeFile (dir / "program.c") src
  match ← NoemaTests.PinnedGcc.compileC repo snap "tool.target-test" src with
  | .error e => do IO.println s!"FAIL  {name}: gcc: {e}"; return 1
  | .ok exe =>
    IO.FS.writeBinFile (dir / "program.exe") exe
    let dirReal ← IO.FS.realPath dir
    let cfg : NoemaShell.Sandbox.SandboxConfig :=
      { memoryLimitBytes := h.memoryBytes, cpuLimitMs := h.wallMs, wallTimeoutMs := h.wallMs,
        grants := [{ path := dirReal.toString, write := true }] }
    let r ← NoemaShell.Sandbox.launch (dirReal / "program.exe").toString [] "" cfg
    let got : Observation := { outcome := if r.timedOut || r.memoryLimitHit || r.cpuLimitHit then "limit" else "ran",
                               console := r.stdout, exit := r.exitCode.toNat }
    let want : Observation := { outcome := "ran", console := "", exit := expect }
    let d := disagreements h want got
    report d.isEmpty s!"{name}: C exit code {got.exit} agrees with the reference {expect} (peak {r.peakMemBytes.getD 0} bytes, {r.wallMs.getD 0} ms)"
      s!"differs in {d}; stderr {r.stderr.take 200}"

def runMain : IO Nat := do
  let repo ← IO.currentDir
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [("tool.target-test", [])] with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL  gcc: {e}"; return 1
  let a ← runOne repo snap "runStack" (Tail.lift "cyc" [] runStack) refStack
  let b ← runOne repo snap "runLoop" runLoop refLoop
  pure (a + b)

end NoemaTests.TargetTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun rest => do
  if rest == ["--typescript-integers"] then return ← NoemaTests.TypeScriptTarget.fixture
  let bad ← NoemaTests.TargetTest.checks
  let extra ← if rest.contains "--run" then NoemaTests.TargetTest.runMain else pure 0
  let bad := bad + extra
  IO.println (if bad == 0 then "target contract: all checks passed" else s!"target contract: {bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)
