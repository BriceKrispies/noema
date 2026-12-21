import Noema.Api.Json
import Noema.Ingest.Steps
import Noema.Ingest.CallArguments
import Noema.Ingest.ApplicationTransport
import Noema.Rewrite.Sound
import NoemaShell.GitDir
/-!
# Incremental ingest equals full ingest, on a fixture repository (WG-7042)

`docs/design/incremental-ingest.md`, "The equivalence statement". A git fixture with two commits `C0` and `C1` whose
difference covers an edited file, a new file, a deleted file, a moved file, a case-only rename, a non-ASCII path, an
unchanged file whose step is reused, and a new file that a step had probed and not found (the configuration oracle's
walk of `corpus/`). Then, with `noema` on fresh stores:

* A, the full ingest of `C1`, holds nothing its head does not reach;
* B, the full ingest of `C0` then `C1`, reaches from its head exactly A's objects (id and content id, no exceptions),
  and holds nothing its roots do not reach;
* the incremental run reran only the steps whose reads changed;
* a third commit with the same tree as `C1` gives a store identical to A (equal trees, equal snapshot).

Each claim is checked once here. Two repeated-ingest claims of the same statement (ingesting `C1` again writes nothing;
moving the head back to `C0` and forward gives the same closure) and the kill and toolchain variants are checked by
`scripts/check-incremental-ingest.py`, the coordinator check, which runs them on the first pair.

Runs from the project root after `lake build noemaingesttest noemacli`; git makes the fixture.
-/
namespace NoemaTests.IngestTest

namespace ArgumentFixture
open Noema Noema.Ingest CallArguments

-- The callee ignores its second argument. Input/output agreement and
-- matching routes cannot distinguish these substitutions. Nat.sub also
-- inserts a temporary let, shifting x under the second call.
private def decls : List IngestDecl :=
  [.func "first" [] [("a", .nat), ("b", .nat)] .nat (.var "a"),
   .func "caller" [] [("x", .nat)] .nat (.prim "Nat.sub"
     [.call "first" [] [.var "x", .natLit 1], .call "first" [] [.var "x", .natLit 2]])]

private def observed : CallOccurrences.Compiler :=
  [("first", []), ("caller", [([0], "first"), ([1], "first")])]

private def useAt (i : Nat) (path : CallOccurrences.Route) (index literal : Nat) :
    CallArguments.Application :=
  ⟨[8, i], path, [⟨[8, i, 1, 0], path ++ [0, 1], .var index⟩,
                  ⟨[8, i, 1, 1], path ++ [1], .lit (.int literal)⟩]⟩

private def inspect (second : CallArguments.Application) : Option Bool := do
  let os ← (translate "scope" decls).toOption
  let live := Snapshot.ofList os
  let rows ← CallOccurrences.inventory "scope" decls observed live
  return replay "scope" decls observed live rows [[], [useAt 0 [2, 3] 0 1, second]]

example : inspect (useAt 1 [2, 4, 3] 1 2) = some true := by decide
example : inspect (useAt 1 [2, 4, 3] 1 1) = some false := by decide
example : inspect (useAt 1 [2, 4, 3] 0 2) = some false := by decide
example : inspect (useAt 0 [2, 3] 0 1) = some false := by decide

-- $a names the temporary holding 7. Resolving the source variable only
-- after lowering would validate .var 0, even when that name was free.
private def capture (param arg : String) (idx : Nat) : Option Bool := do
  let ds : List IngestDecl :=
    [.func "id" [] [("n", .nat)] .nat (.var "n"),
     .func "caller" [] [(param, .nat)] .nat
       (.prim "Nat.sub" [.natLit 7, .call "id" [] [.var arg]])]
  let compiler : CallOccurrences.Compiler := [("id", []), ("caller", [([0], "id")])]
  let os ← (translate "scope" ds).toOption
  let live := Snapshot.ofList os
  let rows ← CallOccurrences.inventory "scope" ds compiler live
  return replay "scope" ds compiler live rows
    [[], [⟨[8, 1], [2, 4, 3], [⟨[8, 1, 1, 0], [2, 4, 3, 1], .var idx⟩]⟩]]

example : capture "x" "x" 1 = some true := by decide
example : capture "$a" "$a" 0 = some false := by decide
example : capture "x" "$a" 0 = some false := by decide
example : hygienic (.func "bad" [] [] .nat (.letE "$a" (.natLit 0) (.var "$a"))) = false := by decide

end ArgumentFixture

namespace RekeyFixture
open Noema Noema.Ingest LogicalRelation ApplicationTransport

private def group (chosen : String) : List IngestDecl :=
  [.func "first" [] [("a", .nat), ("b", .nat)] .nat (.var chosen),
   .func "caller" [] [] .nat (.call "first" [] [.natLit 1, .natLit 2])]

private def compiler : CallOccurrences.Compiler := [("first", []), ("caller", [([], "first")])]

private def endpoint (pre : String) (args : List Value) (chosen := "a") : Side :=
  let live := Snapshot.ofList ((translate pre (group chosen)).toOption.getD [])
  let rows := (CallOccurrences.inventory pre (group chosen) compiler live).getD []
  ⟨pre, live, live, rows,
   [[], [⟨[], [], [⟨[1,0], [0,1], .lit (.int 1)⟩, ⟨[1,1], [1], .lit (.int 2)⟩]⟩]],
   objId pre "first", args⟩

private def args := [natValue 1, natValue 2]
private def old := endpoint "old" args
private def fresh := endpoint "new" args
private def checked (s : Side) :=
  ApplicationTransport.check (group "a") compiler "first" old s args args

private theorem accepted : checked fresh = true := by
  let rows := fun pre => (LiveLink.lowerRows pre (Sig.ofDecls (group "a")) (group "a")).getD []
  refine Bool.and_eq_true_iff.mpr ⟨?_, ?_⟩
  · refine Bool.and_eq_true_iff.mpr ⟨by decide, ?_⟩
    exact LiveLink.check_of_rows (rows := rows "old") rfl rfl (by decide) (by decide) rfl
  · refine Bool.and_eq_true_iff.mpr ⟨by decide, ?_⟩
    exact LiveLink.check_of_rows (rows := rows "new") rfl rfl (by decide) (by decide) rfl

private theorem refuse {s : Side} (h : s.check (group "a") compiler "first" args = false) :
    checked s = false := by simp [checked, ApplicationTransport.check, h]

example : checked {fresh with submitted := old.submitted} = false := refuse (by decide)
example : checked {fresh with arguments := args.reverse} = false := refuse (by decide)
example : checked {fresh with rows := old.rows} = false := refuse (by decide)
example : checked {fresh with reports := [[], []]} = false := refuse (by decide)
example : checked {fresh with live := old.live} = false := refuse (by decide)

-- A different function agrees at (1,1). It must still fail the original
-- contract even when both submissions use the very same sample.
example : ApplicationTransport.check (group "a") compiler "first"
    (endpoint "old" [natValue 1, natValue 1]) (endpoint "new" [natValue 1, natValue 1] "b")
    [natValue 1, natValue 1] [natValue 1, natValue 1] = false := by
  have h : (endpoint "new" [natValue 1, natValue 1] "b").check (group "a") compiler "first"
      [natValue 1, natValue 1] = false := by decide
  simp [ApplicationTransport.check, h]

private def firstCode := Code.arrow .nat (.arrow .nat .nat)

private theorem firstMember :
    IngestDecl.func "first" [] [("a",.nat),("b",.nat)] .nat (.var "a") ∈ group "a" := .head _

private theorem firstMeaning (n m : Nat) :
    NatMeaning (fun z => if z = "b" then some m else if z = "a" then some n else none)
      (.var "a") n := .var rfl (by decide)

private theorem firstHead {s : Side} (ok : s.check (group "a") compiler "first" args = true)
    (typed : s.binaryNatTyped "first" = true) : Head s "first" firstCode (fun a _ => a) :=
  binaryNatHead (Bool.and_eq_true_iff.mp ok).2 typed firstMember (by decide) firstMeaning

-- This uses the actual translated closures. The first application captures
-- its argument under a second lambda and the second retrieves slot two.
private theorem rekeyed : Rewrite.XObsEq old.live.toProgram fresh.live.toProgram
    (LiveLink.config "old.first" [] args) (LiveLink.config "new.first" [] args) := by
  have pair : SpinePair old.live.toProgram fresh.live.toProgram firstCode (fun a _ => a)
      args args .nat 1 := .cons (x := 1) rfl rfl (.cons (x := 2) rfl rfl .nil)
  obtain ⟨l,r⟩ := Bool.and_eq_true_iff.mp accepted
  exact literal accepted (firstHead l (by decide)) (firstHead r (by decide)) pair

private def operands : List Lit := [.int 1, .int 2]

-- Execute the translated caller references, including the literal operands
-- in their stored bodies, rather than supplying an external argument frame.
example :
    Application.Returns old.live.toProgram (LiveLink.config "old.caller" [] []) (natValue 1) ∧
    Application.Returns fresh.live.toProgram (LiveLink.config "new.caller" [] []) (natValue 1) ∧
    Rewrite.XObsEq old.live.toProgram fresh.live.toProgram
      (LiveLink.config "old.caller" [] []) (LiveLink.config "new.caller" [] []) := by
  have ok : checkCallers (group "a") compiler "caller" "first" old fresh operands .int = true :=
    Bool.and_eq_true_iff.mpr ⟨by decide, accepted⟩
  exact binaryNatCallers (n := 1) (m := 2) (f := fun a _ => a) ok
    (by decide) (by decide) firstMember (by decide) firstMeaning

-- Both submissions match the reversed request. The caller still applies
-- first to (1,2), so a standalone call to first(2,1) cannot stand in for it.
example : checkCallers (group "a") compiler "caller" "first"
    {old with arguments := args.reverse} {fresh with arguments := args.reverse}
    operands.reverse .int = false := by
  have reject : ({old with arguments := args.reverse} : Side).direct
      "caller" "first" operands.reverse .int = false := by decide
  simp [checkCallers, reject]

-- Change only the ignored second operand. Keep the callee submission (1,2)
-- and keep the caller linked, so its actual body is what direct rejects.
private def changedCaller (s : Side) : Side :=
  let body := Expr.app (.app (.ref (objId s.pre "first") []) (.lit (.int 1))) (.lit (.int 3))
  let linked := Snapshot.ofList (s.live.entries ++ [(objId s.pre "caller", .defn ⟨0, .int, body⟩)])
  {s with slice := linked, live := linked}

private def validSubmission (s : Side) : Bool :=
  LiveLink.checkOccurrence s.slice s.live (objId s.pre "first") [] args s.submitted [] s.arguments

-- Check each direct guard separately. Whole-group replay would also reject
-- a changed caller, so rejection of the combined check alone is insufficient.
example : validSubmission (changedCaller old) = true ∧
    (changedCaller old).direct "caller" "first" [.int 1, .int 3] .int = true ∧
    fresh.direct "caller" "first" operands .int = true ∧
    checkCallers (group "a") compiler "caller" "first" (changedCaller old) fresh operands .int = false := by
  refine ⟨by decide, by decide, by decide, ?_⟩
  have reject : (changedCaller old).direct "caller" "first" operands .int = false := by decide
  rw [checkCallers, reject, Bool.and_false, Bool.false_and, Bool.false_and]

example : validSubmission (changedCaller fresh) = true ∧
    (changedCaller fresh).direct "caller" "first" [.int 1, .int 3] .int = true ∧
    old.direct "caller" "first" operands .int = true ∧
    checkCallers (group "a") compiler "caller" "first" old (changedCaller fresh) operands .int = false := by
  refine ⟨by decide, by decide, by decide, ?_⟩
  have reject : (changedCaller fresh).direct "caller" "first" operands .int = false := by decide
  rw [checkCallers, reject, Bool.and_false, Bool.false_and]

example : ¬ Head fresh "first" firstCode (fun _ b => b) := by
  intro other
  have same := (firstHead (Bool.and_eq_true_iff.mp accepted).2 (by decide)).unique other
  exact Nat.zero_ne_one (congrFun (congrFun same 0) 1)

-- Subtraction inserts temporary binders. The proof covers both branches
-- and rejects reversed operands even though they agree on the diagonal.
private def minusTerm : IngestTerm := .prim "Nat.sub" [.var "a", .var "b"]
private def minusGroup : List IngestDecl :=
  [.func "minus" [] [("a",.nat),("b",.nat)] .nat minusTerm]
private def minusSide : Side :=
  let live := Snapshot.ofList ((translate "sub" minusGroup).toOption.getD [])
  ⟨"sub",live,live,[],[],"sub.minus",[]⟩

example : Head minusSide "minus" firstCode Nat.sub ∧
    ¬ Head minusSide "minus" firstCode (fun a b => b - a) := by
  let rows := (LiveLink.lowerRows "sub" (Sig.ofDecls minusGroup) minusGroup).getD []
  have lower : LiveLink.checkLowering "sub" minusGroup minusSide.slice minusSide.live "sub.minus" = true :=
    LiveLink.check_of_rows (rows := rows) rfl rfl (by decide) (by decide) rfl
  have h : Head minusSide "minus" firstCode Nat.sub :=
    binaryNatHead (u := "a") (v := "b") (term := minusTerm) lower (by decide) (.head _)
      (by decide) (fun _ _ => .sub (.var rfl (by decide)) (.var rfl (by decide)))
  exact ⟨h, fun other => Nat.zero_ne_one (congrFun (congrFun (h.unique other) 0) 1)⟩

-- A missing entry and a present, well-typed scalar caller both fail
-- the live binary function check.
example : minusSide.binaryNatTyped "caller" = false ∧ fresh.binaryNatTyped "caller" = false := by decide

example : Rewrite.XObsEq old.live.toProgram fresh.live.toProgram
    (.eval (.ite (.lit (.bool true)) (.ref "old.first" []) (.lit .unit)) []
      (args.map fun v => .appArg [v] (.var 0)))
    (.eval (.ite (.lit (.bool false)) (.lit .unit) (.ref "new.first" [])) []
      (args.map fun v => .appArg [v] (.var 0))) :=
  Rewrite.RwStar.applied (xs := args) (ys := args)
    (.single (.base .iteTrue)) (.single (.base .iteFalse)) rekeyed

private def closure (n : Nat) : Value := .clo [natValue n] (.var 2)
example : LiveLink.checkOccurrence old.slice old.live old.submitted [] [closure 1]
    old.submitted [] [closure 2] = false := by decide

-- Substituting the candidate program on the left makes both bodies
-- return one. Running the old body against the original exposes zero.
private def helperGroup (n : Nat) : List IngestDecl :=
  [.func "helper" [] [] .nat (.natLit n),
   .func "caller" [] [] .nat (if n == 0 then .call "helper" [] [] else .natLit 1)]

private def helper (n : Nat) : Snapshot :=
  Snapshot.ofList ((translate "s" (helperGroup n)).toOption.getD [])

private def helperSites : CallOccurrences.Compiler := [("helper", []), ("caller", [([], "helper")])]
private def helperSide (n : Nat) : Side :=
  ⟨"s", helper n, helper n,
    (CallOccurrences.inventory "s" (helperGroup 0) helperSites (helper 0)).getD [],
    [[], [⟨[], [], []⟩]], "s.caller", []⟩

private def observe (s : Snapshot) (e : Expr) : Option Int :=
  match (run s.toProgram 8 (.start e)).1 with
  | .value (.lit (.int n)) => some n
  | _ => none

example : observe (helper 0) (.ref "s.caller" []) = some 0 := by decide
example : observe (helper 1) (.ref "s.caller" []) = some 1 := by decide
example : observe (helper 1) (.ref "s.helper" []) = some 1 := by decide
example : (helperSide 0).check (helperGroup 0) helperSites "caller" [] = true := by
  let rows := (LiveLink.lowerRows "s" (Sig.ofDecls (helperGroup 0)) (helperGroup 0)).getD []
  refine Bool.and_eq_true_iff.mpr ⟨by decide, ?_⟩
  exact LiveLink.check_of_rows (rows := rows) rfl rfl (by decide) (by decide) rfl
example : ApplicationTransport.check (helperGroup 0) helperSites "caller"
    (helperSide 0) (helperSide 1) [] [] = false := by
  have h : (helperSide 1).check (helperGroup 0) helperSites "caller" [] = false := by decide
  simp [ApplicationTransport.check, h]

end RekeyFixture

namespace UnaryNatFixture
open Noema Noema.Ingest LogicalRelation ApplicationTransport

private def square := IngestTerm.prim "Nat.mul" [.var "x", .var "x"]
private def group : List IngestDecl :=
  [.func "square" [] [("x",.nat)] .nat square,
   .func "caller" [] [] .nat (.call "square" [] [.natLit 3])]
private def compiler : CallOccurrences.Compiler := [("square", []), ("caller", [([], "square")])]

private def endpoint (pre : String) : Side :=
  let live := Snapshot.ofList ((translate pre group).toOption.getD [])
  let rows := (CallOccurrences.inventory pre group compiler live).getD []
  ⟨pre, live, live, rows, [[], [⟨[], [], [⟨[1,0], [1], .lit (.int 3)⟩]⟩]],
    objId pre "square", [natValue 3]⟩

private def old := endpoint "before"
private def fresh := endpoint "after"

private theorem accepted : checkCallers group compiler "caller" "square" old fresh [.int 3] .int = true := by
  let rows := fun pre => (LiveLink.lowerRows pre (Sig.ofDecls group) group).getD []
  refine Bool.and_eq_true_iff.mpr ⟨by decide, Bool.and_eq_true_iff.mpr ⟨?_, ?_⟩⟩
  · refine Bool.and_eq_true_iff.mpr ⟨by decide, ?_⟩
    exact LiveLink.check_of_rows (rows := rows "before") rfl rfl (by decide) (by decide) rfl
  · refine Bool.and_eq_true_iff.mpr ⟨by decide, ?_⟩
    exact LiveLink.check_of_rows (rows := rows "after") rfl rfl (by decide) (by decide) rfl

private theorem meaning (n : Nat) :
    NatMeaning (fun z => if z = "x" then some n else none) square (n * n) :=
  .mul (.var rfl (by decide)) (.var rfl (by decide))

example :
    Application.Returns old.live.toProgram (LiveLink.config "before.caller" [] []) (natValue 9) ∧
    Application.Returns fresh.live.toProgram (LiveLink.config "after.caller" [] []) (natValue 9) ∧
    Rewrite.XObsEq old.live.toProgram fresh.live.toProgram
      (LiveLink.config "before.caller" [] []) (LiveLink.config "after.caller" [] []) :=
  unaryNatCallers (n := 3) (u := "x") (term := square) (g := fun n => n * n)
    accepted (by decide) (by decide) (.head _) meaning

-- The constant agrees at the stored argument. The live head must also
-- realize the source at zero, which distinguishes the two functions.
example : ¬ Head fresh "square" (.arrow .nat .nat) (fun _ => 9) := by
  have right := (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp accepted).2).2
  have h := unaryNatHead (u := "x") (term := square) (g := fun n => n * n)
    (Bool.and_eq_true_iff.mp right).2 (by decide) (.head _) meaning
  intro other
  exact (by decide : (0 : Nat) ≠ 9) (congrFun (h.unique other) 0)

example : fresh.unaryNatTyped "caller" = false ∧ fresh.binaryNatTyped "square" = false := by decide

example : checkCallers group compiler "caller" "square" old
    {fresh with arguments := [natValue 4]} [.int 3] .int = false := by
  have bad : ({fresh with arguments := [natValue 4]} : Side).check
      group compiler "square" [.lit (.int 3)] = false := by decide
  simp only [checkCallers, ApplicationTransport.check, List.map_cons, List.map_nil, bad, Bool.and_false]

end UnaryNatFixture

/-- `noema`, built next to this test. -/
def dist : IO String := do pure ((← IO.appDir) / "noema.exe").toString

/-- `PATH` with the Lean toolchain's `bin` first: the Lean index exporter `noema` starts finds the toolchain there, as under `lake env`. -/
def toolchainPath : IO String := do
  let r ← IO.Process.output { cmd := "lean", args := #["--print-prefix"] }
  unless r.exitCode == 0 do throw (IO.userError s!"lean --print-prefix: {r.stderr}")
  let bin := (System.FilePath.mk r.stdout.trimAscii.toString) / "bin"
  pure (bin.toString ++ System.SearchPath.separator.toString ++ ((← IO.getEnv "PATH").getD ""))

def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (env : Array (String × Option String) := #[]) : IO String := do
  let r ← IO.Process.output { cmd, args, cwd, env }
  unless r.exitCode == 0 do
    throw (IO.userError s!"{cmd} {args}: exit {r.exitCode}: {r.stderr}")
  pure r.stdout

def git (repo : System.FilePath) (args : Array String) : IO String :=
  run "git" (#["-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.autocrlf=false",
    "-c", "core.ignorecase=false", "-c", "commit.gpgsign=false", "-c", "maintenance.auto=false",
    "-c", "gc.auto=0"] ++ args) (some repo)

def write (repo : System.FilePath) (path : String) (text : String) : IO Unit := do
  let f := repo / path
  if let some d := f.parent then IO.FS.createDirAll d
  IO.FS.writeFile f text

/-- The last JSON line of an ingest's output. -/
def ingest (path : String) (db repo : System.FilePath) (rev : String) : IO Noema.Json.J := do
  let out ← run (← dist) #["--db", db.toString, "ingest", repo.toString, "--rev", rev]
    (env := #[("PATH", some path), ("NOEMA_VALIDATE_REUSE", some "1")])
  let line := ((out.splitOn "\n").filter (·.startsWith "{")).getLastD "{}"
  IO.ofExcept (Noema.Json.parse line)

/-- The listings `whats` of one store, from one load: one list of lines per listing (as the coordinator check reads them). -/
def idsMany (path : String) (db : System.FilePath) (whats : List String) : IO (List (List String)) := do
  let arg := String.intercalate "," whats ++ (if whats.length == 1 then "," else "")
  let out ← run (← dist) #["--db", db.toString, "ingest", "--ids", arg] (env := #[("PATH", some path)])
  let lines := (out.splitOn "\n").filter (· != "")
  pure <| whats.map fun w => lines.filterMap fun ln =>
    match ln.splitOn "\t" with
    | k :: rest => if k == w then some (String.intercalate "\t" rest) else none
    | [] => none

def num (j : Noema.Json.J) (k : String) : Nat :=
  match j.get? k with
  | some (.num n) => n.toNat
  | _ => 1000000

def check (failures : IO.Ref (Array String)) (name : String) (ok : Bool) : IO Unit := do
  IO.println s!"{if ok then "ok  " else "FAIL"} {name}"
  unless ok do failures.modify (·.push name)

open Noema.Git NoemaShell

open Noema Noema.Ingest in
/-- Two grammars represent one blob differently. The input store also holds
an alias of the original and a model that only the other grammar produced. -/
private def writerChecks (failures : IO.Ref (Array String)) : IO Unit := do
  let bytes := "42\n".toUTF8
  let path := "value"
  let tool := "generation"
  let f : FileIn := ⟨path, "100644", objectName .blob bytes, bytes.toList⟩
  let src := sourceOf "fixture" f
  let source := sourceId src.repo src.mode src.gitBlob path
  let model := fun (n : Int) => SemObject.value ⟨.int, .lit (.int n)⟩
  let makeStep := fun (name id : String) (o : SemObject) =>
    ({name, tool, path, mode := f.mode, blob := f.gitBlob, reads := [],
      outputs := [(id, (Hash.contentIdOfBA o).hex)], level := "syntax", reason := name} : StepRec)
  let a := makeStep "direct" "a" (model 42)
  let b := makeStep "offset" "b" (model 41)
  let census := fun (s : StepRec) =>
    ({repo := src.repo, tree := objectName .tree s.name.toUTF8,
      entries := [⟨path, source, "syntax", s.name⟩]} : CensusDecl)
  let root := fun (s : StepRec) =>
    ({repo := src.repo, path := "", tree := (census s).tree, census := censusIdOf (census s),
      tool := toolId tool, steps := [s.id]} : RootRec)
  let rid := fun (s : StepRec) => rootId src.repo (census s).tree tool
  let put := fun (store : Snapshot) (s : StepRec) =>
    ((store.insert (rid s) (root s).toValue).insert (root s).census (.census (census s))).insert s.id s.toValue
  let snap := put (put (Snapshot.ofList [
    (source, .source src), ("alias", .source src), ("a", model 42), ("b", model 41),
    (toolId tool, toolValue tool "version")]) a) b
  let foundation := Snapshot.ofList [("base", model 0)]
  let write := fun (id : String) (add : Int) (view : Snapshot) (_ _ : String) => do
    let .value ⟨.int, .lit (.int n)⟩ ← view.get? id | none
    return Except.ok (ε := String) (toString (n + add) ++ "\n").toUTF8
  let specs := [WriterSpec.step a.name (write "a" 0), WriterSpec.step b.name (write "b" 1)]
  let prepare := fun (store : Snapshot) (s : StepRec) (ws : List WriterSpec) => do
    let calls ← projectWriters foundation store ws (rid s) tool "version" (root s) (census s)
    let some call := calls[path]? | throw "missing call"
    pure call
  for (s, id) in [(a, "a"), (b, "b")] do
    let call ← IO.ofExcept (prepare snap s specs)
    check failures s!"{s.name} sees only its own structured model and foundation"
      (call.name == s.name && call.inputs.size == 2 && call.inputs.get? "base" == some (model 0) &&
        call.inputs.get? id == snap.get? id && (← IO.ofExcept call.render) == bytes)
  let refused := fun {α : Type} (result : Except String α) (why : String) =>
    match result with | .error e => e.contains why | .ok _ => false
  let copySource := fun (id : String) (view : Snapshot) (_ _ : String) => do
    let .source original ← view.get? id | none
    return Except.ok (ε := String) original.bytes.toByteArray
  for (id, reader) in [("b", write "b" 1), ("alias", copySource "alias"), (source, copySource source)] do
    let call ← IO.ofExcept (prepare snap a [.step a.name reader])
    check failures s!"writer cannot look up undeclared input {id}" (refused call.render "declared inputs")
  let alias := makeStep a.name "alias" (.source src)
  check failures "raw source disguised as declared output" (refused (prepare (put snap alias) alias specs) "source payload")
  check failures "stale output" (refused (prepare (snap.insert "a" (model 41)) a specs) "stale writer input")
  check failures "missing output" (refused (prepare (snap.erase "a") a specs) "missing writer input")
  check failures "wrong writer root" (refused
    (projectWriters foundation snap specs (rid b) tool "version" (root a) (census a)) "wrong writer root")
  check failures "wrong writer tool" (refused
    (prepare (snap.insert (toolId tool) (toolValue "other" "version")) a specs) "wrong writer tool")
  let wrongMode := {a with mode := "100755"}
  check failures "wrong writer mode" (refused (prepare (put snap wrongMode) wrongMode specs) "wrong writer step subject")
  let stale := {a with reads := [.blob path f.mode "old-blob"]}
  let competing := fun (steps : List ObjId) => ({root a with steps} : RootRec).stepIndex
  let distinct ← IO.ofExcept (competing [a.id, b.id])
  check failures "two writers of the same blob have distinct trace identities"
    (distinct[a.identity]? == some a.id && distinct[b.identity]? == some b.id)
  for other in [a.id, stale.id] do
    check failures "selection cannot choose a duplicate or competing trace"
      (refused (competing [a.id, other]) "ambiguous writer step")
  check failures "selection requires a complete canonical trace digest"
    (refused (competing [stepPrefix a.identity ++ "0"]) "malformed writer step")
  check failures "stale grammar input" (refused (prepare (put snap stale) stale specs) "stale writer read")
  check failures "ambiguous registration" (refused (prepare snap a (specs ++ specs)) "ambiguous writer")
  let diagnostic := SemObject.value ⟨.bytes, .lit (.bytes bytes)⟩
  let enriched := {a with outputs := a.outputs ++ [("diagnostic", (Hash.contentIdOfBA diagnostic).hex)]}
  let store := put (snap.insert "diagnostic" diagnostic) enriched
  let call ← IO.ofExcept (prepare store enriched specs)
  check failures "opaque diagnostics are checked without entering the writer view"
    (call.inputs.get? "diagnostic" == none && (← IO.ofExcept call.render) == bytes)
  check failures "stale opaque diagnostic" (refused (prepare (store.insert "diagnostic" (model 0)) enriched specs)
    "stale writer input")
  let untrusted := {enriched with level := "bytes"}
  check failures "refused step cannot conceal a stale dependency"
    (refused (prepare (put (store.erase "diagnostic") untrusted) untrusted specs) "missing writer input")
  let raw := SemObject.value ⟨.adt Layer1.tRaw [], Layer1.rawD source "alias" bytes⟩
  let rawStep := makeStep a.name "disguised" raw
  check failures "raw source encoding under unrelated id"
    (refused (prepare (put (snap.insert "disguised" raw) rawStep) rawStep specs) "source payload")
  let post : IndependentWriter := {name := "post", inputs := fun _ _ => ["b"], write := write "b" 1}
  let subject ← IO.ofExcept (writerSubject snap src.repo ⟨path, source, "syntax", a.name⟩)
  check failures "independent writer cannot borrow the other grammar's output"
    (refused (prepare snap a [.independent post]) "missing call")
  check failures "independent writer cannot declare a source alias"
    (refused (independentObjects (root a) subject post [("b", .source src)]) "source payload")
  check failures "independent writer cannot declare opaque bytes"
    (refused (independentObjects (root a) subject post [("b", diagnostic)]) "opaque")
  let fresh ← IO.ofExcept (independentObjects (root a) subject post [("b", model 41)])
  let [(_, _), (input, _)] := fresh | throw (IO.userError "missing independent receipt or input")
  let bound := fresh.foldl (fun acc (key, obj) => acc.insert key obj) snap
  let call ← IO.ofExcept (prepare bound a [.independent post])
  let stripped := Snapshot.ofList fresh
  let view ← IO.ofExcept (independentView foundation stripped (root a) subject post)
  check failures "scoped post-ingest model renders without either source or the original store"
    (view.size == 2 && (← IO.ofExcept ({call with inputs := view} : WriterCall).render) == bytes)
  check failures "independent receipt cannot cross roots"
    (refused (prepare bound b [.independent post]) "missing call")
  check failures "independent receipt rejects a missing dependency even with an unscoped copy"
    (refused (prepare (bound.erase input) a [.independent post]) "missing independent input")
  check failures "independent receipt binds the dependency content"
    (refused (prepare (bound.insert input (model 42)) a [.independent post]) "stale independent receipt")

/-- Publish only the named objects. Leave a writable copy of the index for the corruption control. -/
private def publish (repo : System.FilePath) (ids : List String) : IO System.FilePath := do
  let r ← IO.Process.output {
    cmd := "git", cwd := some repo
    args := #["pack-objects", "-q", "--index-version=2", "--threads=1", "--window=10", "--depth=10", ".git/staged"]}
    (some (String.join (ids.map (· ++ "\n"))))
  unless r.exitCode == 0 do throw (IO.userError r.stderr)
  let suffix := r.stdout.trimAscii.toString
  let dir := repo / ".git" / "objects" / "pack"
  for ext in [".pack", ".idx"] do
    let bytes ← IO.FS.readBinFile (repo / ".git" / ("staged-" ++ suffix ++ ext))
    IO.FS.writeBinFile (dir / ("pack-" ++ suffix ++ ext)) bytes
  discard <| git repo #["prune-packed"]
  return dir / ("pack-" ++ suffix)

/-- Deterministic loose-to-packed transition after enumeration (WG-7178). The replacement pack
reuses (pack 0, offset 12) for an unrelated delta base. Keep the old index without its pack. -/
private def packTransition (failures : IO.Ref (Array String)) (repo linked : System.FilePath) : IO Unit := do
  let old := "k\tv\nunchanged\t1\n".toUTF8
  let oldId := objectName .blob old
  let common := String.join ((List.range 256).map fun i => s!"line {i} for a shared delta base\n")
  let a := (common ++ "first\n").toUTF8
  let b := (common ++ "second\n").toUTF8
  let aId := objectName .blob a
  let bId := objectName .blob b
  IO.FS.writeBinFile (repo / "left") a
  IO.FS.writeBinFile (repo / "right") b
  discard <| git repo #["add", "left", "right"]
  discard <| git repo #["commit", "-qm", "pack transition"]
  discard <| git repo #["worktree", "add", "--detach", "--no-checkout", linked.toString, "HEAD"]
  let first ← publish repo [oldId]
  let readers ← [repo, linked].mapM fun root => do
    let src ← GitDir.openRepo root
    let cache ← IO.mkRef ({} : Cache)
    let entries ← GitDir.runIn cache do listCommit src (← resolveCommit src "HEAD") ""
    unless entries.any (fun e => e.path == "left" && e.id == aId) &&
        entries.any (fun e => e.path == "right" && e.id == bId) &&
        findPacked src oldId == some (0, 12) && (findPacked src aId).isNone do
      throw (IO.userError "unexpected initial pack or tree")
    discard <| GitDir.runIn cache (readObj src chainFuel oldId)
    return (src, cache)
  let control ← GitDir.openRepo repo
  let bad ← GitDir.openRepo linked
  let second ← publish repo [aId, bId]
  IO.FS.removeFile (first.addExtension "pack")
  unless (← control.readLoose aId).isNone && (← control.readLoose bId).isNone do
    throw (IO.userError "Git did not prune the newly packed loose files")
  let #[p] ← GitDir.loadPacks (repo / ".git") | throw (IO.userError "unexpected replacement packs")
  let delta := fun (id : String) => match (unhex? id).bind p.find? with
    | some off => match p.entryAt off with
      | .ok (.refDelta ..) | .ok (.ofsDelta ..) => true
      | _ => false
    | none => false
  check failures "replacement pack exercises delta resolution" (delta aId || delta bId)
  for (src, cache) in readers do
    for (id, bytes) in [(aId, a), (oldId, old), (bId, b), (oldId, old)] do
      let obj ← GitDir.runIn cache (readObj src chainFuel id)
      check failures s!"interleaved Git read {id}" (obj.kind == .blob && obj.content == bytes)
  let absent := objectName .blob "absent".toUTF8
  let missing ← ((readObj control chainFuel absent).run {}).run
  check failures "genuinely missing Git object" (match missing with
    | .error e => e == s!"object {absent}: not found"
    | _ => false)
  -- Redirect a valid index entry to a different object. Both payloads inflate
  -- correctly, so this fails only if the refreshed result is checked by name.
  let idx := second.addExtension "idx"
  let raw ← IO.FS.readBinFile idx
  let j := if beNat raw (Pack.off32At 2 0) 4 == 12 then 1 else 0
  let i := Pack.off32At 2 j
  IO.FS.writeBinFile idx (raw.extract 0 i ++ ByteArray.mk #[0,0,0,12] ++ raw.extract (i+4) raw.size)
  let victim := hexOf (raw.extract (Pack.shaAt j) (Pack.shaAt (j+1)))
  let rejected ← ((readObj bad chainFuel victim).run {}).run
  check failures "corrupt published pack refused by object name" (match rejected with
    | .error e => e.contains victim && e.contains "content hashes to"
    | _ => false)

open Noema Noema.Ingest in
/-- Reads through submodules (WG-7309): the trace of a step that reads a file below a gitlink holds the pinned commit
and then the file, each pin of nested gitlinks outermost first, and stops holding when a pin moves; a read below an
absent submodule fails naming the gitlink path and its commit. These are the functions the ingest's step host calls. -/
private def gitlinkChecks (failures : IO.Ref (Array String)) : IO Unit := do
  let gitlinks := [("sub/nest", "bbbb"), ("sub/nest/deepmod", "cccc"), ("sub/init", "aaaa")]
  check failures "a read under nested gitlinks records every pin, outermost first"
    (pinReads gitlinks "sub/nest/deepmod/l.tsv" == [.blob "sub/nest" "160000" "bbbb", .blob "sub/nest/deepmod" "160000" "cccc"])
  check failures "a read outside every gitlink, or of a gitlink itself, records no pin"
    (pinReads gitlinks "sub/nested.txt" == [] && pinReads gitlinks "s.tsv" == [] && pinReads gitlinks "sub/nest" == [])
  let trace := pinReads gitlinks "sub/init/a.tsv" ++ [Read.blob "sub/init/a.tsv" "100644" "b1"]
  let at_ := fun (pin : String) (p : String) =>
    if p == "sub/init" then ("160000", pin) else if p == "sub/init/a.tsv" then ("100644", "b1") else ("", "")
  check failures "the (child commit, path, blob) trace holds while the pin and the blob are unchanged"
    (trace.all (Read.holds (at_ "aaaa") fun _ _ => ""))
  check failures "the trace stops holding when the pin moves, even if the file's blob is the same"
    (!(trace.all (Read.holds (at_ "eeee") fun _ _ => "")))
  let absent := [("sub/ghost", "dddd")]
  check failures "a read below an absent submodule fails naming the gitlink path and its commit"
    (match absentRead absent "sub/ghost/g.tsv" with
      | some why => (why.splitOn "'sub/ghost'").length == 2 && (why.splitOn "dddd").length == 2
      | none => false)
  check failures "a read beside an absent submodule is possible"
    ((absentRead absent "sub/ghostly/x").isNone && (absentRead absent "sub/init/a.tsv").isNone)

def main : IO UInt32 := do
  let tmp ← IO.FS.createTempDir
  let failures ← IO.mkRef #[]
  try
    gitlinkChecks failures
    writerChecks failures
    let repo := tmp / "fixture"
    IO.FS.createDirAll repo
    discard <| git repo #["init", "-q", "-b", "main"]
    write repo "keep.tsv" "k\tv\nunchanged\t1\n"
    write repo "a.tsv" "k\tv\n1\t2\n"
    write repo "Foo.txt" "case\n"
    write repo "gone.txt" "deleted at C1\n"
    write repo "moved/m.txt" "moved at C1\n"
    write repo "plugins/data/oracle/expected/json/x.txt" "expectation\n"
    discard <| git repo #["add", "-A"]
    discard <| git repo #["commit", "-qm", "C0"]
    let c0 := (← git repo #["rev-parse", "HEAD"]).trimAscii.toString
    write repo "a.tsv" "k\tv\n1\t3\n"
    write repo "c.tsv" "new\ttable\n"
    discard <| git repo #["rm", "-q", "gone.txt"]
    IO.FS.createDirAll (repo / "other")
    discard <| git repo #["mv", "moved/m.txt", "other/m.txt"]
    -- a case-only rename, in two moves so a case-insensitive file system allows it
    discard <| git repo #["mv", "Foo.txt", "foo.tmp"]
    discard <| git repo #["mv", "foo.tmp", "foo.txt"]
    write repo "é.txt" "non-ASCII path\n"
    write repo "corpus/x" "{\"a\": 1}\n"
    discard <| git repo #["add", "-A"]
    discard <| git repo #["commit", "-qm", "C1"]
    let c1 := (← git repo #["rev-parse", "HEAD"]).trimAscii.toString
    discard <| git repo #["commit", "-q", "--allow-empty", "-m", "C2, the tree of C1"]
    let c2 := (← git repo #["rev-parse", "HEAD"]).trimAscii.toString
    -- Keep the Git fixture read-only until all ingest tasks finish. Each independent database gets a
    -- task, with a fresh CLI process for each ingest and listing. B alone
    -- needs a prior revision. Join all tasks before checking results so a
    -- failed command cannot race another task's temporary directory cleanup.
    let path ← toolchainPath
    let build := fun (db root : System.FilePath) (rev : String) (whats : List String)
        (prev : Option String) => IO.asTask (do
      if let some base := prev then discard <| ingest path db root base
      let result ← ingest path db root rev
      if prev.isSome then
        let repeated ← ingest path db root rev
        unless num repeated "written" == 0 && num repeated "stepsReused" > 0 do
          throw (IO.userError "validated same-root replay must reuse steps without writing")
      pure (result, ← idsMany path db whats)) Task.Priority.dedicated
    let b ← build (tmp / "b.db") repo c1 ["closure", "all", "roots"] (some c0)
    let a ← build (tmp / "a.db") repo c1 ["all", "closure"] none
    let d ← build (tmp / "d.db") repo c2 ["all"] none
    let e ← build (tmp / "e.db") (repo / "other") c1 ["all"] none
    let ra ← IO.wait a
    let rb ← IO.wait b
    let rd ← IO.wait d
    let re ← IO.wait e
    let (full, [allA, cloA]) ← IO.ofExcept ra | throw (IO.userError "listings of A")
    let (incr, [cloB, allB, rootsB]) ← IO.ofExcept rb | throw (IO.userError "listings of B")
    let (_, [allD]) ← IO.ofExcept rd | throw (IO.userError "listing of D")
    let (_, [allE]) ← IO.ofExcept re | throw (IO.userError "listing of E")
    check failures "full: A holds nothing its head does not reach" (allA == cloA)
    check failures "incremental: B's head closure equals A, id and content id" (cloB == allA)
    check failures "history kept: B holds nothing its roots do not reach" (allB == rootsB)
    check failures s!"incremental reran only changed steps (full ran {num full "stepsRun"}; incremental ran {num incr "stepsRun"}, reused {num incr "stepsReused"})"
      -- The unchanged table and the expectation's text are reused. The oracle
      -- itself depends on the changed corpus. Three text paths changed identity.
      (num incr "stepsReused" == 2 && num incr "stepsRun" == 6)
    check failures "equal trees give an identical store" (allD == allA)
    check failures "the census lists the case-only rename and the non-ASCII path"
      ((allA.any (·.endsWith ":foo.txt")) && (allA.any (·.endsWith ":é.txt")) && !(allA.any (·.endsWith ":Foo.txt")))
    -- a project inside the repository (WG-7063): ingested by its directory, named and rooted as its own repository
    check failures "a project directory inside a repository is ingested as a subtree named for the project"
      (allE.any (·.contains "source:other:") && allE.any (·.endsWith ":m.txt") && !(allE.any (·.endsWith ":other/m.txt")))
    packTransition failures repo (tmp / "linked")
  catch e =>
    failures.modify (·.push e.toString)
    IO.eprintln s!"FAIL {e}"
  IO.FS.removeDirAll tmp
  let f ← failures.get
  IO.println (if f.isEmpty then "ingest equivalence: all passed" else s!"ingest equivalence: {f.size} failed")
  pure (if f.isEmpty then 0 else 1)

end NoemaTests.IngestTest

def main : IO UInt32 := NoemaTests.IngestTest.main
