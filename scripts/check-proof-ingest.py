"""Regression for the general Lean proof catalog.

From the repository root, build the prerequisites and run the probe with
    lake build noemacli noemaleanindex Noema LeanElab.SharedTheorems LeanElab.Application LeanElab.ExtractClosure LeanElab.ExtractNat LeanElab.CallOccurrences
    lake env python scripts/check-proof-ingest.py

Optionally pass --capture-dependencies NEW_PRIVATE_DIR to preserve the fresh
ingest for challenge-lean-dependencies.py before any mutation or caller probe.

The binary arithmetic probe kernel-checks the generated proof against the
fresh fixture build. Repository ingestion consumes its installed catalog
and must discard stale evidence in a populated store.
"""
from contextlib import ExitStack
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from check_beq_observations import CUSTOM, check_beq_invalidation, check_beq_observations
from check_decision_observations import DECISIONS, check_decision_invalidation, check_decision_observations
from check_lean_impact import (EXPORT, FIXTURES, SHARED_THEOREMS, SHARED_CONSUMERS,
                               check_impact, check_impact_recovery, check_observation)


def check_equation_families(root):
    # Keep the compiler probes together in the existing Lean invocation.
    # MapSpec realizes both public and private equations for imported owners.
    path = json.dumps((root / "Noema/Lib/MapSpec.lean").as_posix(), ensure_ascii=False)
    return r"""
def checkEquationFamilies : Lean.CoreM Unit := do
  let parser ← Lean.getEnv
  let mn := `Noema.Lib.MapSpec
  let env ← Lean.importModules #[{module := mn}, {module := `Noema.Core.NumFacts}] {}
  let some idx := env.getModuleIdx? mn | throwError "missing equation fixture"
  let some md := env.header.moduleData[idx.toNat]? | throwError "missing module data"
  let src ← IO.FS.readFile """ + path + r"""
  let base ← Lean.importModules md.imports {}
  let load := fun (imports : Array Lean.Import) => do
    unless imports == md.imports do throw (IO.userError "equation probe changed imports")
    pure base
  let check (constants : Array Lean.ConstantInfo) (ok : Bool) : Lean.CoreM Unit := do
    let data := { md with constants, constNames := constants.map (·.name) }
    let (covered, _, why) ← LeanElab.Proof.commands parser mn data src.crlfToLf env (some load)
    unless covered == ok && why == (if ok then "" else "unbound-generated-declaration") do
      throwError "unexpected equation coverage {covered}, reason {why}"
  check md.constants true
  let some (.thmInfo equation) := md.constants.find? (·.name == `Noema.Lib.Map.find?.eq_1)
    | throwError "fixture must include an unused public equation"
  let some (.thmInfo stray) := parser.find? ``strayProof | throwError "missing stray proof"
  -- The right name and type with a changed proof is not compiler evidence.
  let changed := Lean.ConstantInfo.thmInfo { equation with
    value := .letE `unused (.const ``True []) (.const ``True.intro []) equation.value false }
  check (md.constants.map fun ci => if ci.name == equation.name then changed else ci) false
  -- Neither a second private proof with the same statement and body nor a
  -- public axiom in the equation namespace is part of the generated family.
  let copy := Lean.ConstantInfo.thmInfo { equation with name := stray.name, all := [stray.name] }
  check (md.constants.push copy) false
  let forged := Lean.ConstantInfo.axiomInfo {
    name := `Noema.Lib.Map.find?.eq_99, type := equation.type,
    levelParams := equation.levelParams, isUnsafe := false }
  check (md.constants.push forged) false

  -- The splitter for overlapping patterns also generates private sparse
  -- eliminators. A changed child must invalidate the splitter comparison.
  let some idx := env.getModuleIdx? `Noema.Core.NumFacts | throwError "missing sparse fixture"
  let some sparse := env.header.moduleData[idx.toNat]? | throwError "missing sparse data"
  let defs := sparse.constants.filter (· matches .defnInfo _)
  let some (.defnInfo child) := defs.find? (Lean.isSparseCasesOn env ·.name)
    | throwError "fixture must include a sparse eliminator"
  let some root := defs.find? (·.getUsedConstantsAsSet.contains child.name)
    | throwError "fixture must include a splitter using the eliminator"
  let loadSparse := fun imports => Lean.importModules imports {}
  let original ← LeanElab.Proof.importedEquations loadSparse `Noema.Core.NumFacts sparse #[root]
  unless original.contains root.name && original.contains child.name do
    throwError "missing regenerated splitter or child"
  let altered := Lean.ConstantInfo.defnInfo { child with
    value := .letE `unused (.const ``True []) (.const ``True.intro []) child.value false }
  let constants := sparse.constants.map fun ci => if ci.name == child.name then altered else ci
  let bad ← LeanElab.Proof.importedEquations loadSparse `Noema.Core.NumFacts {sparse with constants} #[root]
  if bad.contains root.name then throwError "accepted a modified sparse eliminator"

#eval checkEquationFamilies

-- Keep every name and kernel body, but replace the predicate by a helper
-- and remove the remaining logical roles. The theorem remains a proof.
def checkRoleLoss : Except String Unit := do
  let empty := SourceSeq.pack #[]
  let label := fun (i : Nat) => DataVal.lit (.str (toString i))
  let kinds := #[2, 1, 1, 5, 6, 7]
  let rows := kinds.mapIdx fun i kind => DataVal.con LeanElab.Closure.rowTy kind
    [label i,.lit (.bool false),label i,label i,empty,empty,empty]
  let verified := kinds.mapIdx fun i _ => DataVal.con LeanElab.Proof.logicDeclTy i
    [label i,label i,empty,empty]
  let graph := DataVal.con LeanElab.Closure.modTy 0 [.lit (.str "M"),empty,SourceSeq.pack rows]
  let receipt := DataVal.con LeanElab.Proof.logicTy 0
    [.lit (.str "M"),empty,empty,empty,empty,SourceSeq.pack verified,empty,empty,.lit (.bool true)]
  let old ← Coverage.index #[⟨"M.lean","sha",graph,some receipt,none⟩] false
  unless old.checked.isEmpty && old.proofs.size == 1 && old.bodies.size == 2 do
    throw "logical coverage changed executable, proof or body counts"
  let changed := {old with logicalRoles := ({} : Std.HashMap Coverage.Key String).insert ("M","1") "ProofHelper"}
  let delta := Coverage.compare "before" "after" old changed
  let some (.arr []) := delta.get? "lostBodies" | throw "unexpected body loss"
  let some (.arr lost) := delta.get? "lostLogicalRoles" | throw "missing logical role diff"
  let roles := lost.filterMap fun r => (r.get? "kind").bind Json.J.getStr?
  unless roles == ["Predicate","ProofHelper","Inductive","Constructor","Recursor"] do
    throw "missing or misclassified role loss"
  let some (.arr []) := (Coverage.compare "before" "same" old old).get? "lostLogicalRoles"
    | throw "unchanged logical roles were reported lost"

#guard checkRoleLoss.toOption.isSome

-- Challenge conflicting definitions directly, including local and self edges.
-- The diagnostic may list possible callers but must never resolve a tie.
def checkAmbiguousImpact : Except String Unit := do
  let seq := fun (xs : Array String) => SourceSeq.pack (xs.map strD)
  let row := fun (n : String) (refs : Array String) => DataVal.con Closure.rowTy 1
    [strD n,.lit (.bool false),.lit (.int 1),.lit (.int 2),seq #[],seq #[],seq refs]
  let mod := fun (n : String) (imps : Array String) (ds : Array DataVal) =>
    DataVal.con Closure.modTy 0 [strD n,seq imps,SourceSeq.pack ds]
  let graph := fun (ms : Array DataVal) => DataVal.con Closure.graphTy 0 [strD "fixture",seq #[],SourceSeq.pack ms]
  let params := Json.J.obj [("module",.str "A"),("impact",.str "root")]
  let query := fun ms => Closure.describe (graph ms) params
  let inspect := fun ms => Closure.inspectDependencies (graph ms) params
  let a := row "root" #["root"]
  let b := mod "B" #[] #[a]
  let valid := mod "A" #[] #[a]
  let answer ← query #[valid,b]
  let some (.arr [_]) := answer.get? "affectedDeclarations" | throw "crossed executable scope"
  if (query #[mod "A" #[] #[a,a]]).toOption.isSome then throw "accepted duplicate declaration"
  if (inspect #[mod "A" #[] #[a,a]]).toOption.isSome then throw "inspected duplicate declaration"
  if (query #[b,mod "A" #["B"] #[a]]).toOption.isSome then throw "accepted shadowed local"
  let c := mod "C" #["A","B"] #[row "consumer" #["root"]]
  if (query #[valid,b,c]).toOption.isSome then throw "accepted shadowed imports"
  let d := mod "D" #["C","Missing"] #[row "further" #["consumer","outside"]]
  let detached := mod "Other" #["B"] #[row "unrelated" #["root"]]
  let diagnostic ← inspect #[valid,b,c,d,detached]
  let some (.arr [consumer,further,root]) := diagnostic.get? "possibleDeclarations"
    | throw "lost a possible caller or crossed into an unrelated executable"
  let field := fun (r : Json.J) (k : String) => (r.get? k).bind Json.J.getStr?
  unless [consumer,further,root].map (field · "module") == [some "C",some "D",some "A"] do
    throw "wrong possible caller"
  let some (.arr [edge]) := consumer.get? "dependencies" | throw "missing ambiguous edge"
  unless (edge.get? "ownerCandidates" matches some (.arr [.str "A",.str "B"])) &&
      (edge.get? "module").isNone && (edge.get? "body" matches some .null) do throw "guessed dependency"
  let some (.arr [_,missing]) := further.get? "dependencies" | throw "missing external reference"
  unless (missing.get? "ownerCandidates" matches some (.arr [])) &&
      (diagnostic.get? "unindexedImports" matches some (.arr [.str "Missing"])) do throw "hid missing import"
  let some (.arr [first,second]) := diagnostic.get? "ambiguousOwners" | throw "missing conflicts"
  unless [first,second].map (field · "scope") == [some "C",some "D"] do
    throw "lost a transitive conflict"
  -- No reference to the colliding name, not even a self-edge. Visibility
  -- alone makes the owner ambiguous, including through transitive imports.
  let leaf := row "root" #[]
  let left := mod "A" #[] #[leaf]
  let right := mod "B" #[] #[leaf]
  let importA := mod "ImportA" #["A"] #[]
  let importB := mod "ImportB" #["B"] #[]
  let separate ← query #[left,right,importA,importB]
  let some (.arr [_]) := separate.get? "affectedDeclarations" | throw "merged separate import trees"
  if (query #[right,mod "A" #["B"] #[leaf]]).toOption.isSome then throw "accepted unused shadow"
  let both := mod "Both" #["ImportA","ImportB"] #[]
  if (query #[left,right,importA,importB,both]).toOption.isSome then throw "accepted unused conflict"
  -- Two sibling modules may each realize an equation for the same imported
  -- definition. Retain both declarations and the caller beyond their join.
  let equation := DataVal.con Closure.rowTy 2
    [strD "eqn",.lit (.bool false),.lit (.int 3),.lit (.int 4),seq #[],seq #["root"],seq #["root"]]
  let diamond := #[left,mod "L" #["A"] #[equation],mod "R" #["A"] #[equation],
    mod "Join" #["L","R"] #[row "law" #["eqn"]],mod "After" #["Join"] #[row "use" #["law"]]]
  if (query diamond).toOption.isSome then throw "used a possible equation as strict impact"
  let possible ← inspect diamond
  let some (.arr ds) := possible.get? "possibleDeclarations" | throw "missing equation consumers"
  unless ds.filterMap (field · "module") == ["L","R","Join","A","After"] do
    throw "merged sibling equation realizations or lost a caller"
  unless (possible.get? "affectedProofs").isNone && (possible.get? "impactSha256").isNone &&
      ds.all (fun r => (r.get? "checkedMember").isNone) do throw "diagnostic returned proof evidence"
  -- The caller mentions only root. A different, unused name can still
  -- collide in its scope, including through a transitive import.
  let helper := row "helper" #[]
  let base := mod "A" #[] #[leaf,helper]
  let other := mod "B" #[] #[helper]
  let useRoot := row "useRoot" #["root"]
  let isolated ← query #[base,other,importA,importB,mod "C" #["ImportA"] #[useRoot]]
  let some (.arr [_,_]) := isolated.get? "affectedDeclarations" | throw "lost disjoint caller"
  for imps in [#["A","B"],#["ImportA","ImportB"]] do
    let .error msg := query #[base,other,importA,importB,mod "C" imps #[useRoot]]
      | throw "accepted an unused shadowed helper in a caller's scope"
    unless msg == "multiple visible definitions of helper in C" do throw msg
    let report ← inspect #[base,other,importA,importB,mod "C" imps #[useRoot]]
    let some (.arr [clash]) := report.get? "ambiguousOwners" | throw "lost unused conflict"
    unless field clash "name" == some "helper" do throw "wrong unused conflict"

#guard checkAmbiguousImpact.toOption.isSome

-- A new numeral can split a shared expression in the Lean export. Follow
-- indices through that split, keeping the sibling theorem and all its pins.
def checkReboundEvidence : Except String Unit := do
  let ids := ({} : Std.HashMap String String).insert "lean.eval.old.inc" "lean.eval.new.inc"
  let seq := fun (xs : Array String) => SourceSeq.pack (xs.map strD)
  let empty := seq #[]
  let scalar := fun (key carrier : String) => DataVal.con Finite.symbolicTy 0
    [strD "inc",strD key,seq #["Nat",carrier],strD "digest"]
  let original := scalar "lean.eval.old.inc" "Nat"
  RebindEvidence.checkCall ids original (scalar "lean.eval.new.inc" "Nat")
  if (RebindEvidence.checkCall ids original (scalar "lean.eval.new.inc" "Int")).toOption.isSome then
    throw "accepted a changed scalar carrier"
  let structural := fun (key carrier : String) =>
    let g : Structural.Layout := ⟨[0,1],#[⟨carrier,[],[]⟩,⟨"Nat",[],[]⟩]⟩
    DataVal.con Structural.tableTy 0 [strD "inc",strD key,g.encode (seq #[key]),strD "digest"]
  let old := structural "lean.eval.old.inc" "Nat"
  RebindEvidence.checkCall ids old (structural "lean.eval.new.inc" "Nat")
  if (RebindEvidence.checkCall ids old (structural "lean.eval.new.inc" "Int")).toOption.isSome then
    throw "accepted a changed structural carrier"
  let probe := fun (split : Bool) (mutation : String) =>
    let name := fun (n : Nat) (s : String) => Json.J.obj
      [("in",.num n),("str",.obj [("pre",.num 0),("str",.str s)])]
    let lit := fun (i : Nat) (s : String) => Json.J.obj [("ie",.num i),("natVal",.str s)]
    let lam := fun (i n body : Nat) (mode : String) => Json.J.obj [("ie",.num i),("lam",
      .obj [("binderInfo",.str mode),("body",.num body),("name",.num n),("type",.num 0)])]
    let decl := fun (kind : String) (n ty i : Nat) => Json.J.obj [(kind,
      .obj [("all",.arr [.num n]),("name",.num n),("type",.num ty),("value",.num i)])]
    -- The original sibling shares inc's lambda. After splitting, a new
    -- local binder name shifts all following names as well as expressions.
    let n := if split then 4 else 3
    let t : Nat := if split then 5 else 3
    let rows := [name 1 "inc",name 2 "x",lit 0 "0",lit 1 (if split then "2" else "1"),
      lam 2 2 1 "default",decl "def" 1 0 2] ++
      (if split then [name 3 "n",lit 3 "1",lam 4 3 3 (if mutation == "binder" then "implicit" else "default")]
       else []) ++ [name n "stable",name (n+1) (if mutation == "constant" then "Int" else "Nat"),
       .obj [("ie",.num t),("const",.obj [("name",.num (n+1)),("us",.arr [])])],
       decl "thm" n t (if split && mutation != "proof" then 4 else 2)]
    let text := String.join (rows.map fun j => j.render ++ "\n")
    DataVal.con Proof.termsTy 0 [natD rows.length,bytesD text.toUTF8]
  let row := fun (t : String) (ax : Array String) (k : Nat) => DataVal.con Proof.proofTy k
    [strD "stable",strD t,seq ax,empty]
  let accepted := #["propext","Quot.sound"]
  let sibling := row "stable statement" accepted 0
  let receipt := fun (member archive : DataVal) (covered : Bool) =>
    DataVal.con Proof.moduleTy 0 [strD "M",strD "version",strD "source",.lit (.bool false),empty,
      SourceSeq.pack #[.con Proof.proofTy 1 [strD "inc",strD "Nat → Nat",empty,empty],member],
      archive,strD "graph",.lit (.bool covered)]
  let a := receipt sibling (probe false "") true
  let compare := RebindEvidence.checkProof ids Snapshot.empty (some "inc") a
  compare (receipt sibling (probe true "") true)
  if (compare a).toOption.isSome then throw "accepted unchanged target archive"
  for bad in [row "another statement" accepted 0,row "stable statement" accepted.reverse 0,
      row "stable statement" #["propext"] 0,row "stable statement" accepted 1] do
    if (compare (receipt bad (probe true "") true)).toOption.isSome then
      throw "accepted changed proof metadata"
  for change in ["proof","binder","constant"] do
    if (compare (receipt sibling (probe true change) true)).toOption.isSome then
      throw s!"accepted a changed sibling {change}"
  if (compare (receipt sibling (probe true "") false)).toOption.isSome then
    throw "accepted changed proof provenance"

#guard checkReboundEvidence.toOption.isSome

-- Hold every qualified name fixed while changing effects, proof pins or
-- coverage. Both a legitimately refreshed proof and another module's
-- declaration of the same spelling must survive the join.
def checkReboundImpact : Except String Unit := do
  let ids := ({} : Std.HashMap String String).insert "graph" "graph"
    |>.insert "old" "new" |>.insert "f" "f"
  let row := fun (mn kind receipt : String) (program : Json.J) => Json.J.obj
    [("module",.str mn),("name",.str "f"),("kind",.str kind),("path",.str (mn ++ ".lean")),
     ("typeHash",.str "1"),("graph",.str "graph"),("storedProgram",program),
     ("checkedMember",.str receipt)]
  let effects := fun (xs : List String) => Json.J.obj
    [("id",.str "f"),("entryEffects",.arr (xs.map Json.J.str))]
  let scope := fun (xs : List Json.J) => Json.J.obj
    [("impactSha256",.str "pin"),("unindexedLean",.arr []),("unindexedImports",.arr []),
     ("wholeTreeTraceChecked",.bool true),("affectedDeclarations",.arr xs)]
  let target := row "A" "definition" "graph" (effects [])
  let caller := row "B" "definition" "graph"
  let proof := row "C" "theorem"
  let io := caller (effects ["host.read"])
  let prev := scope [target,io,proof "old" .null]
  let check := fun xs => RebindImpact.pair ids ("A","f") prev (scope xs)
  let law := proof "new" .null
  let _ ← check [law,target,io]
  for (rows,reason) in [
      ([target,law],"removed caller"), ([target,io],"removed proof"),
      ([target,io,law,law],"duplicate impacted"),
      ([target,io,law,row "D" "definition" "graph" .null],"introduced impact"),
      ([target,io,proof "old" .null],"unmapped checked member"),
      ([target,caller .null,law],"changed program or effect coverage"),
      ([target,caller (effects []),law],"changed entry effects"),
      ([target,caller (effects ["host.write"]),law],"changed entry effects")] do
    let .error why := check rows | throw s!"accepted {reason}"
    unless why.startsWith reason do throw s!"unexpected rejection for {reason}: {why}"

#guard checkReboundImpact.toOption.isSome
"""


def check_descent(root):
    # Construct well-typed machine terms that Lean's termination checker would
    # never emit. Exercise the independent reader before building the fixture.
    source = """
import LeanElab.Structural
import LeanElab.ProofWorker
import LeanElab.Coverage
import LeanElab.RebindEvidence
import LeanElab.RebindImpact
open LeanElab Noema Noema.Layer1

def chainTy : Ty := .adt "Chain" []
def chain := SemObject.type ⟨0,[⟨"end",[]⟩,⟨"next",[chainTy]⟩]⟩
def graph : Structural.Layout := ⟨[0,1],#[⟨"Nat",[],[]⟩,⟨"Chain",[],[[],[1]]⟩]⟩
def zero : Expr := .lit (.int 0)
def call (x : Expr) : Expr := .app (.ref "walk" []) x
def accepts (arm : Expr) : Bool :=
  let d : DefDecl := ⟨0,.arrow chainTy [] .int,
    .fn chainTy [] .int (.case (.var 0) [zero,arm])⟩
  let objects := [("Chain",chain),("walk",SemObject.defn d)]
  (Structural.certificate "walk" "walk" objects (some graph)).isSome

-- In the second arm slot 0 is the child and slot 1 is the original node.
#guard accepts (call (.var 0))
#guard !accepts (call (.var 1))
#guard !accepts (.letE (call (.var 1)) zero)
#guard !accepts (call (.con "Chain" [] 1 [.var 0]))

-- Each of these calls descends, but in different argument positions.
def both (a b : Expr) := Expr.app (call a) b
def mixedAxes : Bool :=
  let inner := Expr.prim .intAdd [both (.var 1) (.var 2), both (.var 4) (.var 0)]
  let rest := Ty.arrow chainTy [] .int
  let body := Expr.case (.var 2) [zero, .case (.var 1) [zero, inner]]
  let d : DefDecl := ⟨0,.arrow chainTy [] rest,
    .fn chainTy [] rest (.fn chainTy [] .int body)⟩
  let objs := [("Chain",chain),("walk",SemObject.defn d)]
  (Structural.certificate "walk" "walk" objs (some {graph with roots := [0,1,1]})).isSome
#guard !mixedAxes

-- A nullary row consumes a unit too. Splitting a symbolic value has a
-- separate limit even when every constructor fits in the carrier graph.
#guard Structural.chargeConstructor 4095 0 == some 4096
#guard (Structural.chargeConstructor 4096 0).isNone
#guard (Structural.chargeConstructor 4095 1).isNone
def splitFits (width : Nat) : Bool :=
  let cs := (List.range width).map fun i => CtorDecl.mk (toString i) []
  let input := Ty.adt "Color" []
  let fn : DefDecl := ⟨0,.arrow input [] .int,
    .fn input [] .int (.case (.var 0) (List.replicate width zero))⟩
  let objs := [("Color",SemObject.type ⟨0,cs⟩),("code",SemObject.defn fn)]
  let g : Structural.Layout := ⟨[0,1],#[⟨"Nat",[],[]⟩,⟨"Color",[],List.replicate width []⟩]⟩
  (Structural.symbolic (Snapshot.ofList objs).toProgram "code" (some g)).isSome
#guard splitFits 32
#guard !splitFits 33

-- Ignoring an argument cannot erase an unguarded partial computation.
def strict : Bool := Id.run do
  let bad := Expr.prim .intDiv [.lit (.int 1),zero]
  let input := Expr.app (.fn .int [] .int zero) bad
  let some out := Specialize.specializeBody (Snapshot.ofList []).toProgram input | return false
  return out == Expr.letE bad zero
#guard strict
"""
    # Pair real compiler declarations with altered source. A normal Lake
    # build would reject several of these before the catalog reader saw them.
    source += r"""
theorem sectionPair (left right : True) : True ∧ True := ⟨left, right⟩
theorem sectionOne (left : True) : True := left
theorem sectionDependent (left middle : True) (right : left = left) : left = left ∧ True :=
  ⟨right, middle⟩
private theorem strayProof : True := True.intro
def missingBodyVar : Nat := 0
def shadowedBodyVar := fun (x : Nat) => x

def checkSectionCommands : Lean.CoreM Unit := do
  let env ← Lean.getEnv
  let pair ← Lean.getConstInfo ``sectionPair
  let one ← Lean.getConstInfo ``sectionOne
  let dependent ← Lean.getConstInfo ``sectionDependent
  let stray ← Lean.getConstInfo ``strayProof
  let missing ← Lean.getConstInfo ``missingBodyVar
  let shadowed ← Lean.getConstInfo ``shadowedBodyVar
  let check (src : String) (constants : Array Lean.ConstantInfo) (reason : String) : Lean.CoreM Unit := do
    let header ← Lean.parseImports' src "Sections"
    let md : Lean.ModuleData := {
      isModule := header.isModule, imports := header.imports,
      constNames := constants.map (·.name), constants, extraConstNames := #[], entries := #[]}
    let (ok, _, why) ← LeanElab.Proof.commands env `Sections md src
    unless ok == reason.isEmpty && why == reason do
      throwError "section command mismatch for {src}, got {ok} {why}, expected {reason}"
  let vars := "variable (left right : True)\ninclude right left\n"
  let both := "theorem sectionPair : True ∧ True := ⟨left, right⟩\n"
  let first := "theorem sectionOne : True := left\n"
  check (vars ++ both) #[pair] ""
  check (vars ++ "omit right in\n" ++ first ++ both) #[one,pair] ""
  check (vars ++ first) #[one] "section-binders"
  check (vars ++ "omit right in\n" ++ both) #[pair] "section-binders"
  check ("variable (right left : True)\ninclude right left\n" ++ both) #[pair] "section-binders"
  check ("variable {left : True}\ninclude left\n" ++ first) #[one] "section-binders"
  check ("variable {p : Prop} (left : p)\ninclude left\n" ++ first) #[one] "section-binders"
  check ("variable (left : True) (right : left = left)\ninclude right left\n" ++
    "theorem sectionPair : True ∧ True := ⟨left, left⟩") #[pair] "section-binders"
  let dep := "include middle right left\ntheorem sectionDependent : left = left ∧ True := ⟨right, middle⟩"
  check ("variable (left middle : True) (right : left = left)\n" ++ dep) #[dependent] ""
  check ("variable (left middle : True) (right : middle = middle)\n" ++ dep)
    #[dependent] "section-binders"
  check ("variable (left : True)\n" ++ first) #[one] "section-binders"
  check ("variable (left : True)\ninclude left\ntheorem sectionOne (left : True) : True := left")
    #[one] "section-binders"
  check (vars ++ "section\nvariable (left : True)\n" ++ both) #[pair] "section-variable"
  check (vars ++ both ++ "omit left in\n#check True") #[pair] "Lean.Parser.Command.check"
  check (vars ++ both ++ "variable (n : Fin (include_str \"input\").length)") #[pair] "external-read"
  check (vars ++ "theorem sectionPair : True ∧ True := by run_tac pure ()") #[pair] "run-tactic"
  check (vars ++ both) #[pair,stray] "unbound-generated-declaration"
  let ambient := "variable (x : Nat)\n"
  check (ambient ++ "def missingBodyVar := x") #[missing] "section-binders"
  check (ambient ++ "def shadowedBodyVar := fun (x : Nat) => x") #[shadowed] "section-binders"
  check ("section\n" ++ ambient ++ "end\ndef missingBodyVar : Nat := 0") #[missing] ""

#eval checkSectionCommands
"""
    source += check_equation_families(root)
    env = dict(os.environ, LEAN_PATH=str(root / ".lake/build/lib/lean"))
    subprocess.run(["lean", "--stdin"], input=source.encode(), cwd=root, env=env, check=True)


def check(tmp, capture_dependencies=None):
    with ExitStack() as sessions:
        check_fixture(tmp, sessions, capture_dependencies)


def check_logical_records(root, project):
    # Challenge the parser with a different source or compiler table from
    # the one Lean accepted. Equal-typed fields must still keep their order.
    probe = r"""
import LeanElab.ProofWorker
import LeanElab.ImportPool
import LeanElab.SharedTheorems
import Fixture.ProofRecord
import Fixture.Predicate
import Fixture.ImpactJoin
import Fixture.SharedJoin
open Lean
run_meta do
  let env ← getEnv
  let mn := `Fixture.ProofRecord
  let some idx := env.getModuleIdx? mn | throwError "missing fixture"
  let some md := env.header.moduleData[idx.toNat]? | throwError "missing module data"
  let src ← IO.FS.readFile "Fixture/ProofRecord.lean"
  let check (name : Name) (data : ModuleData) (text : String) (expected : Bool) : CoreM Unit := do
    let (ok,proofOnly,why) ← LeanElab.Proof.commands env name data text env
    unless ok == expected && (!ok || proofOnly) do
      throwError "unexpected record coverage {ok} {why} for {name}, expected {expected}"
  check mn md src true
  check `LeanElab.ProofWorker md src false
  check mn md (src.replace "first : p" "missing : p") false
  check mn md (src.replace "first : p" "first : False") false
  check mn md (src.replace "first : p" "first : ¬ p") false
  check mn md (src.replace "first : p\n  second : p" "second : p\n  first : p") false
  check mn md (src.replace "first : p\n  " "") false
  check mn md (src.replace "intro ::" "other ::") false
  for n in [`PairLaw.first, `PairLaw.intro, `PairLaw.rec, `PairLaw.casesOn] do
    let subset := md.constants.filter (·.name != n)
    unless subset.size < md.constants.size do throwError "missing test declaration {n}"
    check mn { md with constants := subset, constNames := subset.map (·.name) } src false
  let some i := env.getModuleIdx? `Fixture.Predicate | throwError "missing predicate fixture"
  let some data := env.header.moduleData[i.toNat]? | throwError "missing predicate module data"
  let predicate ← IO.FS.readFile "Fixture/Predicate.lean"
  let (ok,_,_) ← LeanElab.Proof.commands env `Fixture.Predicate data predicate env
  unless ok do throwError "predicate declaration coverage missing"
  for line in predicate.splitOn "\n" do
    if line.isEmpty then continue
    let (covered,_,_) ← LeanElab.Proof.commands env `Fixture.Predicate data line env
    if covered then throwError "missing logical declaration accepted"
"""
    probe += EXPORT + SHARED_THEOREMS
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(str(p / ".lake/build/lib/lean") for p in [project, root]))
    subprocess.run(["lean", "-DwarningAsError=true", "--stdin"], input=probe.encode(),
                   cwd=project, env=env, check=True)


def check_fixture(tmp, sessions, capture_dependencies=None):
    project = tmp / "example"
    package = project / "Fixture"
    package.mkdir(parents=True)
    binaries = tmp / "bin"
    binaries.mkdir()
    root = Path(__file__).resolve().parents[1]
    check_descent(root)
    system = Path(subprocess.check_output(["lean", "--print-prefix"], text=True).strip())
    exe = ".exe" if os.name == "nt" else ""
    env = dict(os.environ, LEAN_SYSROOT=str(system))
    env.pop("LEAN_PATH", None)
    env["PATH"] = str(system / "bin") + os.pathsep + env["PATH"]
    for name in ["noema", "noema-lean-index"]:
        shutil.copy2(root / ".lake/build/bin" / (name + exe), binaries)

    def run(*args, rc=0):
        result = subprocess.run(args, cwd=project, env=env, capture_output=True)
        if result.returncode != rc:
            raise RuntimeError((args, result.returncode, result.stderr[-1000:], result.stdout[-1000:]))
        return result.stdout

    git = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    run(*git, "init", "-q")
    shutil.copy2(root / "lean-toolchain", project)
    (project / "lakefile.lean").write_text("import Lake\nopen Lake DSL\npackage fixture\n"
                                           "input_file evidenceText where\n  path := \"message.txt\"\n"
                                           "lean_lib Embedded where\n  needs := #[evidenceText]\n"
                                           "lean_lib Fixture\n", encoding="utf-8")
    (project / "Embedded.lean").write_bytes(b'def embeddedText : String := include_str "message.txt"\n')
    (project / "message.txt").write_bytes(b"original\n")
    fixture = {
        **FIXTURES,
        "WithEmbedded": 'import Embedded\ntheorem embedded_matches : embeddedText = "original\\n" := rfl\n',
        "Seed": "namespace Fixture\ndef n : Nat := 3\ndef flip (b : Bool) : Bool := !b\nend Fixture\n",
        "Evidence": "import Fixture.Seed\nnamespace Fixture\n"
                    "theorem equal : n = 3 := rfl\nend Fixture\n",
        "Header": "import Fixture.Evidence\n",
        "Flags": "structure FlagPair where\n  enabled : Bool\n  visible : Bool\n",
        "DataRecord": "structure SampleRecord where\n  left : String\n  right : String\n  label : String\n",
        "ParamRecord": "structure SampleParam (A B : Type) where\n"
                       "  first : A\n  second : B\n  spare : A\n"
                       "  count : Nat\n  change : Int\n  label : String\n  active : Bool\n  code : UInt8\n",
        "DerivedRecord": "structure DerivedSample where\n  mark : Bool\n  count : Nat\n"
                         "  deriving Inhabited, BEq, Repr\n",
        "Dictionary": CUSTOM,
        "Decisions": DECISIONS,
        "Indexed": "inductive SampleRel : Nat → Prop where\n"
                   "  | base : SampleRel 0\n  | next (x : Nat) : SampleRel x → SampleRel (Nat.succ x)\n",
        "MutualIndexed": "mutual\ninductive SampleEven : Nat → Prop where\n"
                         "  | zero : SampleEven 0\n  | next (x : Nat) : SampleOdd x → SampleEven (Nat.succ x)\n"
                         "inductive SampleOdd : Nat → Prop where\n"
                         "  | next (x : Nat) : SampleEven x → SampleOdd (Nat.succ x)\nend\n",
        "ProofRecord": "variable (p : Prop)\nstructure PairLaw : Prop where\n"
                       "  intro ::\n  first : p\n  second : p\n"
                       "theorem firstOf (x : PairLaw p) : p := x.first\n",
        "Predicate": "def sameParity (a b : Nat) : Prop := a % 2 = b % 2\n"
                     "theorem sameSelf (n : Nat) : sameParity n n := rfl\n",
        "MixedLogic": "structure Law (p : Prop) : Prop where\n  holds : p\n"
                      "def admissible (p : Prop) : Prop := Law p\n",
        "NonPredicate": "def witnesses (p : Prop) : Type := Subtype (fun _ : Nat => p)\n",
        "UnsafePredicate": "import Fixture.Untrusted\ndef bogus : Prop := untrusted.elim\n",
        "Sections": "namespace Outer.Inner\nvariable {p : Prop} (a b : p)\ninclude b a\n"
                    "section Named\nomit b\ntheorem first : p := a\n"
                    "include b in theorem both : p ∧ p := ⟨a, b⟩\n"
                    "theorem stillFirst : p := a\nend Named\n"
                    "omit a in theorem second : p := b\n"
                    "theorem restored : p ∧ p := ⟨a, b⟩\nend Outer.Inner\n"
                    "theorem outside : True := True.intro\n",
        "Untrusted": "axiom untrusted : False\n",
        "Dependent": "import Fixture.Untrusted\ntheorem wrong : False := untrusted\n",
        "Diagnostic": "#check Nat\n",
        "Mixed": "theorem other : True := True.intro\n#check Nat\n",
        "Checked": "def negateIt (b : Bool) := !b\n"
                   "theorem negate_true : negateIt true = false := rfl\n",
        "Partial": "def passThrough (a : List Nat) := a\n"
                   "theorem pass_nil : passThrough [] = [] := rfl\n",
        "Assumed": "axiom unknownFact : False\n"
                   "theorem cannotTrust : False := unknownFact\n"
                   "theorem independent : True := True.intro\n",
        "Annotated": "@[inline] def flag : Bool := true\n",
        "Conditional": "def bump (n : Nat) : Nat := n + 1\n"
                       "theorem bump_zero : bump 0 = 1 := rfl\n",
        "Record": "structure Packet where\n  name : String\n  pairs : List (String × List String)\n",
        "Routes": ("inductive Route where\n" + "".join(f"  | stop{i}\n" for i in range(96))
                   + "  | custom (delta : Int) (rank : Nat)\n"
                     "structure Envelope where\n  route : Route\n  stamp : Nat\n"),
        "Routing": "import Fixture.Routes\n"
                   "def routeOf (e : Envelope) := e.route\n"
                   "def stampOf (e : Envelope) := e.stamp\n"
                   "def customRoute (d : Int) (r : Nat) : Route := .custom d r\n",
        "Payload": 'import Fixture.Record\n'
                   'def nested : Packet := {name := "demo", pairs := [("x", ["one","two"])]}\n'
                   'theorem payload_name : nested.name = "demo" := rfl\n',
        "Payloads": "import Fixture.Payload\ndef many : List Packet := [nested, nested]\n",
        "Classify": "def classify (p : Option Bool) : Bool := match p with\n"
                    "  | none => true\n  | some _ => false\n",
        "Split": "import Fixture.Classify\n"
                 "theorem classify_cases (p : Option Bool) : classify p = true ∨ classify p = false := by\n"
                 "  unfold classify\n  split <;> decide\n",
        "Private": "private def hidden (a : List Nat) := a\n"
                   "theorem hidden_nil : hidden [] = [] := rfl\n",
        "Composed": "def cut (m n : Nat) := m - n\n"
                    "def addBoth (m n : Nat) := m + n\n"
                    "def larger (m n : Nat) := cut (m + 1) n\n"
                    "def count (s : String) := s.length\n"
                    "def mix (a b : UInt32) := a ^^^ b\n",
        "Combinators": "def repeatFn (f : Nat → Nat) (n : Nat) := f (f n)\n"
                       "def composeFn {α β γ : Type} (f : β → γ) (g : α → β) (a : α) := f (g a)\n"
                       "def applyOnce (f : Nat → Nat) (n : Nat) := f n\n",
        "Higher": "import Fixture.Combinators\n"
                  "def capture (k n : Nat) := repeatFn (fun x => x + k) n\n"
                  "def partially (k n : Nat) := repeatFn (Nat.add k) n\n"
                  "def piped (a b n : Nat) := composeFn (Nat.add a) (Nat.mul b) n\n"
                  "def localCapture (a : Option Nat) : Nat := match a with\n"
                  "  | none => 0 | some x => applyOnce (fun y => y + x) x\n",
        "Recursive": "import Fixture.Shapes\n"
                     "def tally : List Nat → Nat | [] => 0 | x :: xs => x + tally xs\n"
                     "def addFrom (a : Nat) : List Nat → Nat\n"
                     "  | [] => a | x :: xs => addFrom (a + x) xs\n"
                     "def totalTree : Branch → Nat\n"
                     "  | .leaf n => n | .fork a b => totalTree a + totalTree b\n"
                     "def keepList : List Nat → List Nat | [] => [] | x :: xs => x :: keepList xs\n"
                     "def doubleText (s : String) : List Nat → String\n"
                     "  | [] => s | _ :: xs => doubleText (s ++ s) xs\n",
        "Traversal": "def increment (xs : List Nat) := xs.map (fun x => x + 1)\n"
                     "def shifted (k : Nat) (xs : List Nat) := xs.map (fun x => x + k)\n"
                     "def collectSum (init : Nat) (xs : List Nat) := xs.foldl (fun a x => a + x) init\n"
                     "def countRight (init : Nat) (xs : List Nat) := xs.foldr (fun _x a => a + 1) init\n",
        "Collections": "import Fixture.Shapes\n"
                       "def mapped : List Nat := [1,2,3].map (fun n => n + 1)\n"
                       "def filtered : List Bool := [true,false,true].filter (fun b => b)\n"
                       "def folded : List Nat := [1,2,3].foldl (fun acc x => x :: acc) []\n"
                       "def leaves : List Branch := [1,2,3].map Branch.leaf\n",
        "Shapes": "inductive Hue where | red | green | blue\n"
                  "inductive Branch where | leaf (n : Nat) | fork (a b : Branch)\n"
                  "abbrev Count := Nat\n"
                  "structure Grid where\n  rows : Array (Array Nat)\n  offsets : Array Int\n"
                  "structure Inner where\n  count : Nat\n  title : String\n"
                  "structure Box where\n  inner : Inner\n  enabled : Bool\n"
                  "structure Delta where\n  change : Int\n  size : Nat\n"
                  "structure Switch where\n  active : Bool\n  mode : Option Hue\n"
                  "structure Wide where\n  a : Bool\n  b : Bool\n  c : Bool\n  d : Bool\n"
                  "  e : Bool\n  f : Bool\n  g : Bool\n",
        "Products": "import Fixture.Shapes\n"
                    "def keepSwitch (x : Switch) := x\n"
                    "def pairFlag (x : Bool × Bool) : Bool := x.1\n"
                    "def maybeFlag : Option Bool → Bool | none => false | some b => b\n"
                    "def twice (x : Option (Option Bool)) := x\n"
                    "def keepEither (x : Sum Bool Hue) := x\n",
        "Scalar": "def ascii (x : UInt8) := 48 ≤ x && x ≤ 57\n"
                  "def letter (c : Char) := 'a' ≤ c && c ≤ 'z'\n"
                  "def colon (c : Char) := c == ':' || c == '.'\n"
                  "def choose (a b : String) := if a = b then a else a ++ b\n"
                  "def earlier (a b : String) := if a < b then a else b\n"
                  "def neq (i j : Nat) := if i ≠ j then i else j\n"
                  "def inRange (i : Nat) := if (2 ≤ i ∧ i < 50) ∨ i = 0 then i else 9\n"
                  "def codepoint (c : Char) := c.toNat\n"
                  "def scalar (c : Char) := c.val\n"
                  "def snow : Char := '雪'\n"
                  "def signedEq (a b : Int) := decide (a = b)\n"
                  "def fromCode (n : Nat) := Char.ofNat n\n"
                  "def hexDigit (n : Nat) := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)\n",
        "Carriers": "import Fixture.Shapes\n"
                    "def asNats (x : Option Count) : Option Nat := x\n"
                    "def asCounts (x : List (Option Nat)) : List (Option Count) := x\n"
                    "def signed (x : Option Int) := x\n"
                    "def gridRows (g : Grid) := g.rows\n"
                    "def bundle (rows : Array (Array Nat)) (offsets : Array Int) : Grid := ⟨rows, offsets⟩\n",
        "Enum": "import Fixture.Shapes\n"
                "def flipHue : Hue → Hue | .red => .blue | .green => .green | .blue => .red\n"
                "def tagged (x : Hue) (b : Bool) : Option Hue := if b then some x else none\n"
                "def code : Hue → Nat | .red => 1 | .green => 2 | .blue => 3\n",
        "Structural": "import Fixture.Shapes\n"
                      "def makeBox (n : Nat) (s : String) (b : Bool) : Box := ⟨⟨n, s⟩, b⟩\n"
                      "def countOf (x : Box) : Nat := x.inner.count\n"
                      "def combine (x : Box) (y : Inner) : Box := ⟨y, x.enabled⟩\n"
                      "def wrap (x : Inner) : Option Inner := some x\n"
                      "def compose (x : Box) : Box := makeBox (countOf x) x.inner.title x.enabled\n"
                      "def bumpField (b : Box) : Nat := b.inner.count + 1\n"
                      "def advance (r : Inner) := {r with count := r.count + 2}\n"
                      "def offset (o : Option Nat) : Nat := match o with | none => 4 | some n => n + 3\n"
                      "def after (p : Option Nat) := (match p with | none => 2 | some n => n) + 1\n"
                      "def overLimit (w : Wide) := w\n"
                      "def recursiveInput (xs : List Bool) := xs\n"
                      "def cutField (b : Box) (n : Nat) := b.inner.count - n\n"
                      "def enabled (b : Box) := !b.enabled\n"
                      "def delta (d : Delta) := d.change\n",
        "Choice": "def chooseField (p : Option Nat) (fallback : Nat) : Nat := match p with\n"
                  "  | none => fallback\n  | some n => n\n",
        "Rejected": "import Fixture.Shapes\n"
                    "axiom missing : Nat\n"
                    "noncomputable def unknownBranch : Hue → Nat | .red => 1 | _ => missing\n"
                    "def effectful (s : String) : IO Unit := IO.println s\n"
                    "def indirect (f : Nat → Nat) (n : Nat) := f n\n"
                    "def alternate (a b : Char) := @BEq.beq Char ⟨fun _ _ => true⟩ a b\n"
                    "def captureWhole (xs : List Nat) := xs.map (fun _ => xs)\n"
                    "def varying (f : Nat → Nat) : List Nat → List Nat\n"
                    "  | [] => [] | x :: xs => f x :: varying (fun y => f y + 1) xs\n"
                    "def changedCallback (xs : List Nat) := varying Nat.succ xs\n"
                    "def untouched (x : Nat) := x + 1\n",
        "Tables": 'abbrev Text := String\nstructure Row where\n  key : Text\n  value : Nat\n',
        "Lists": 'import Fixture.Tables\ndef rows : List Row := [⟨"a", 42⟩]\n'
                 'def repeated := let xs := rows ++ rows; xs ++ [⟨"b", 0⟩]\n',
    }
    # Nested products repeat their type arguments in Lean's elaborated
    # expression. The compact result must still fit the ordinary replay limits.
    rows = ["[" + ",".join(f"({i}, {j}, some {i+j}, false)" for j in range(12)) + "]"
            for i in range(32)]
    fixture["Collections"] += ("def gridData : List (List (Nat × Nat × Option Nat × Bool)) := ["
                               + ",".join(rows) + "]\n")
    for mod, text in fixture.items():
        (package / (mod + ".lean")).write_bytes(text.encode())
    (project / "Fixture.lean").write_bytes(
        "".join(f"import Fixture.{mod}\n" for mod in fixture).encode())
    # The same qualified name in two independent programs. Only the left
    # binding calls Seed.n. A name-only graph reports both theorems or fails.
    extra = []
    for side, body in [("Left", "Fixture.n"), ("Right", "4")]:
        (package / (side + ".lean")).write_text(
            "import Fixture.Seed\ndef shared : Nat := " + body + "\n", encoding="utf-8")
        (package / (side + "User.lean")).write_text(
            f"import Fixture.{side}\ntheorem {side}Law : shared = shared := rfl\n", encoding="utf-8")
        extra.append(f"Fixture.{side}User")
    run("lake", "build", "Fixture", *extra)
    check_logical_records(root, project)
    consumers = tmp / "consumers.json"
    consumers.write_bytes(json.dumps(SHARED_CONSUMERS).encode())
    observation = tmp / "observations.json"
    run(binaries / ("noema-lean-index" + exe), "--build-catalog", binaries / "lean.catalog",
        project, project / ".lake/build/lib/lean", system, "Fixture", "--modules", *extra,
        "--shared-theorems", observation, consumers)
    observed_sha = sha256(observation.read_bytes()).hexdigest()
    # Git's physical encoding may differ from the source used in the build.
    header = package / "Header.lean"
    header.write_bytes(header.read_bytes().replace(b"\n", b"\r\n"))
    run(*git, "add", "Fixture", "Fixture.lean", "lean-toolchain", "lakefile.lean",
        "Embedded.lean", "message.txt")
    run(*git, "commit", "-qm", "Fixture")
    cli = [binaries / ("noema" + exe), "--db", tmp / "proofs.db"]

    def rpc(method, **params):
        return json.loads(run(*cli, "call", method, json.dumps(params)))["result"]

    def ingest(*flags):
        receipt = json.loads(run(*cli, "ingest", project))
        report = json.loads(run(*cli, "ingest", project, "--verify", "--depth", "meaning",
                                "--json", *flags, rc=1))["result"]
        assert not report["problems"], report
        if "--inventory" in flags:
            if capture_dependencies is not None:
                import runpy
                challenge = runpy.run_path(str(root / "scripts/challenge-lean-dependencies.py"))
                challenge["capture"](capture_dependencies, project, binaries, tmp / "proofs.db",
                                     report, observation, observed_sha)
            diagnostic = rpc("lean.inspectDependencies", root=report["root"],
                             path="Fixture/SharedBase.lean", name="sharedFlip")
            check_observation(project, tmp / "proofs.db", report, diagnostic, observation,
                              observed_sha, binaries / "lean.catalog")
        levels = {r["path"]: r["level"] for r in report["belowDepth"]}
        return receipt["root"], levels, report.get("entries")

    initial, levels, inventory = ingest("--inventory")
    assert levels["Embedded.lean"] == "semantics", levels
    for name in ["Evidence", "Header", "Sections", "Predicate", "ProofRecord", "MixedLogic",
                 "DataRecord", "ParamRecord", "Flags", "Indexed", "MutualIndexed",
                 "WithEmbedded", "Seed", "Checked", "Conditional",
                 "Payload", "Payloads", "Split", "Composed", "Enum", "Structural", "Lists", "Choice",
                 "Products", "Scalar", "Carriers", "Higher", "Traversal", "Collections", "Routing"]:
        assert f"Fixture/{name}.lean" not in levels, levels
    for name in ["Untrusted", "Dependent", "Diagnostic", "Mixed", "Assumed", "Annotated",
                 "NonPredicate", "UnsafePredicate", "DerivedRecord",
                 "Rejected", "Shapes", "Tables", "Combinators"]:
        assert levels[f"Fixture/{name}.lean"] == "semantics", levels

    # One RPC stream for the immutable initial snapshot. Reopen the store
    # after every mutation so invalidation still exercises persisted evidence.
    reader = sessions.enter_context(subprocess.Popen(
        [*cli, "rpc"], cwd=project, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE))
    serial = 0

    def declarations(params, method="lean.sourceDeclarations"):
        nonlocal serial
        if reader.stdin.closed:
            return json.loads(run(*cli, "call", method, json.dumps(params)))
        serial += 1
        request = dict(jsonrpc="2.0", id=serial, method=method, params=params)
        reader.stdin.write(json.dumps(request).encode() + b"\n")
        reader.stdin.flush()
        reply = json.loads(reader.stdout.readline())
        assert reply["id"] == serial, reply
        return reply

    def query(snapshot):
        params = dict(root=snapshot, path="Fixture/Evidence.lean", name="Fixture.equal",
                      module="Fixture.Evidence", termsFrom=0)
        return declarations(params)

    proof, = query(initial)["result"]["proofs"]
    assert proof["checked"] == 1 and proof["matches"][0]["axioms"] == [], proof
    assert proof["imports"][-1]["module"] == "Fixture.Seed"
    assert proof["matches"][0]["type"]
    assert 0 < len(proof["terms"]) <= 64 and proof["termCount"] >= len(proof["terms"])
    assert any("thm" in row and "value" in row["thm"] for row in proof["terms"]), proof
    params = dict(root=initial, path="Fixture/Seed.lean")
    checked = declarations(params)["result"]
    tables = {row["name"]: row["calls"] for row in checked["checkedDefinitions"]}
    assert tables["Fixture.n"] == [{"args": [], "result": {"int": 3}}], tables
    assert tables["Fixture.flip"] == [
        {"args": [{"bool": b}], "result": {"bool": not b}} for b in (False, True)
    ], tables

    def evidence(module):
        params = dict(root=initial, path=f"Fixture/{module}.lean", module=f"Fixture.{module}", termsFrom=0)
        return declarations(params)["result"]

    complete = evidence("Checked")
    mixed, = complete["kernelBodies"]
    assert mixed["checked"] == mixed["checkedBodies"] == mixed["agreements"] == 1, mixed
    assert mixed["commandsCovered"] and mixed["definitions"][0]["executableAgreement"], mixed
    assert mixed["matches"][0]["name"] == "negate_true", mixed
    assert any("value" in row.get("def", {}) for row in mixed["terms"]), mixed
    partial, = evidence("Partial")["kernelBodies"]
    assert partial["checked"] == partial["agreements"] == 1, partial
    assert partial["definitions"][0]["executableAgreement"], partial
    assert "Fixture/Partial.lean" not in levels
    assert not evidence("Mixed")["proofs"][0]["commandsCovered"]
    sections, = evidence("Sections")["proofs"]
    assert sections["commandsCovered"] and sections["checked"] == 6, sections
    logical = evidence("Predicate")
    predicate, = logical["kernelBodies"]
    assert not logical["checkedDefinitions"] and predicate["logicalPredicates"] == 1, predicate
    assert predicate["checked"] == 1 and predicate["agreements"] == 0, predicate
    assert predicate["definitions"][0]["logicalPredicate"], predicate
    assert not predicate["definitions"][0]["executableAgreement"], predicate
    flags, = evidence("Flags")["kernelBodies"]
    assert flags["dataFamilyMembers"] == 3 and flags["agreements"] == 2, flags
    data, = evidence("DataRecord")["kernelBodies"]
    assert data["commandsCovered"] and data["agreements"] == 3 and data["dataAuxiliaries"] == 9, data
    assert data["dataFamilyMembers"] == 3 and not data["logicalFamilyMembers"], data
    assert {r["kind"] for r in data["dataDeclarations"]} == {"Inductive", "Constructor", "Recursor"}
    assert all(r["family"] == "SampleRecord" for r in data["dataDeclarations"])
    projected = {r["name"] for r in data["definitions"] if r["dataProjection"] == "SampleRecord"
                 and r["executableAgreement"] and not r["dataAuxiliary"]}
    assert projected == {"SampleRecord.left", "SampleRecord.right", "SampleRecord.label"}, data
    # Verified generated instance bodies count toward source coverage. They
    # still need their own executable agreement before the file reaches meaning.
    derived = evidence("DerivedRecord")
    receipt, = derived["kernelBodies"]
    assert receipt["commandsCovered"] and receipt["dataFamilyMembers"] == 3, receipt
    assert not receipt["logicalFamilyMembers"], receipt
    assert {d["family"] for d in receipt["dataDeclarations"]} == {"DerivedSample"}, receipt
    instances = {"inst" + cls + "DerivedSample" for cls in ("Inhabited", "BEq", "Repr")}
    operations = {r["name"]: r["executableAgreement"] for r in receipt["definitions"]
                  if r.get("derivedOperation") is True and not r["dataAuxiliary"]}
    assert instances <= operations.keys(), operations
    checked_names = {r["name"] for r in derived["checkedDefinitions"]}
    assert all(ok == (name in checked_names) for name, ok in operations.items()), operations
    assert operations["instInhabitedDerivedSample.default"], operations
    assert operations["instInhabitedDerivedSample"] and operations["instBEqDerivedSample.beq"], operations
    assert not operations["instReprDerivedSample"] and not operations["instBEqDerivedSample"], operations
    check_beq_observations(declarations, initial, fixture["DerivedRecord"])
    check_decision_observations(declarations, initial)
    for mod, families, total in [("Indexed", ["SampleRel"], 8),
                                 ("MutualIndexed", ["SampleEven", "SampleOdd"], 14)]:
        receipt, = evidence(mod)["kernelBodies"]
        assert receipt["commandsCovered"] and receipt["agreements"] == 0, receipt
        assert receipt["logicalFamilyMembers"] == total and receipt["dataFamilyMembers"] == 0, receipt
        assert {r["family"] for r in receipt["logicalDeclarations"]} == {
            n + suffix for n in families for suffix in ("", ".below")}
    record = evidence("ProofRecord")
    law, = record["kernelBodies"]
    assert law["commandsCovered"] and not record["checkedDefinitions"], law
    assert law["checked"] == 3 and law["logicalFamilyMembers"] == 3, law
    assert law["proofAuxiliaries"] == law["checkedBodies"] == 3 and law["agreements"] == 0, law
    assert {r["name"]: r["kind"] for r in law["logicalDeclarations"]} == {
        "PairLaw": "Inductive", "PairLaw.intro": "Constructor", "PairLaw.rec": "Recursor"}, law
    assert not evidence("UnsafePredicate")["kernelBodies"]
    combination, = evidence("MixedLogic")["kernelBodies"]
    assert combination["logicalFamilyMembers"] == 3 and combination["logicalPredicates"] == 1, combination
    assert combination["agreements"] == 0, combination
    independent, = evidence("Assumed")["proofs"]
    assert [item["name"] for item in independent["matches"]] == ["independent"], independent
    symbolic, = evidence("Conditional")["checkedDefinitions"]
    assert symbolic["agreement"] == "kernelDefEq" and symbolic["domains"] == ["Nat"], symbolic
    assert symbolic["calls"] == [], symbolic
    payload, = evidence("Payload")["checkedDefinitions"]
    assert payload["agreement"] == "closedKernelDefEq" and payload["name"] == "nested", payload
    call, = payload["calls"]
    assert call["args"] == []
    packet = call["result"]["con"]
    assert packet["ctor"] == 0 and packet["args"][0] == {"str": "demo"}, packet
    pair = packet["args"][1]["con"]["args"][0]["con"]["args"]
    assert pair[0] == {"str": "x"} and pair[1]["con"]["args"][0] == {"str": "one"}, pair
    assert pair[1]["con"]["args"][1]["con"]["args"][0] == {"str": "two"}, pair
    many, = evidence("Payloads")["checkedDefinitions"]
    first, rest = many["calls"][0]["result"]["con"]["args"]
    assert first == rest["con"]["args"][0] and rest["con"]["args"][1]["con"]["args"] == [], many
    split, = evidence("Split")["proofs"]
    assert split["commandsCovered"] and split["proofAuxiliaries"] == split["checkedBodies"] > 0, split
    assert all(d["proofAuxiliary"] and not d["executableAgreement"] for d in split["definitions"]), split
    private, = evidence("Private")["proofs"]
    assert private["proofAuxiliaries"] == 0 and private["agreements"] == 1, private
    assert "Fixture/Private.lean" not in levels
    assert "Fixture/Classify.lean" not in levels
    classified, = evidence("Classify")["checkedDefinitions"]
    assert classified["agreement"] == "exhaustiveKernelDefEq" and len(classified["calls"]) == 3
    rejected = evidence("Rejected")
    assert [r["name"] for r in rejected["checkedDefinitions"]] == ["untouched"], rejected
    assert all(not d["executableAgreement"] for d in rejected["kernelBodies"][0]["definitions"]
               if d["name"] != "untouched")
    enumeration = evidence("Enum")
    by_name = {r["name"]: r for r in enumeration["checkedDefinitions"]}
    assert set(by_name) == {"flipHue", "tagged", "code"}, by_name
    assert {r["agreement"] for r in by_name.values()} == {"exhaustiveKernelDefEq"}
    assert [c["result"]["con"]["ctor"] for c in by_name["flipHue"]["calls"]] == [2, 1, 0]
    assert [c["result"]["int"] for c in by_name["code"]["calls"]] == [1, 2, 3]
    assert len(by_name["tagged"]["calls"]) == 6
    assert enumeration["kernelBodies"][0]["inlinedMatchers"] > 0
    structures = evidence("Structural")["checkedDefinitions"]
    assert {r["name"] for r in structures} == {
        "makeBox", "countOf", "combine", "wrap", "compose", "bumpField", "advance",
        "offset", "cutField", "enabled", "delta", "after", "overLimit", "recursiveInput"}
    assert all(r["agreement"] == "structuralKernelDefEq" and r["calls"] == [] for r in structures)
    products = {r["name"]: r for r in evidence("Products")["checkedDefinitions"]}
    assert {r["agreement"] for r in products.values()} == {"exhaustiveKernelDefEq"}
    assert {k: len(r["calls"]) for k, r in products.items()} == {
        "keepSwitch": 8, "pairFlag": 4, "maybeFlag": 3, "twice": 4, "keepEither": 5}
    for k in ["keepSwitch", "twice", "keepEither"]:
        calls = products[k]["calls"]
        assert len({json.dumps(c["args"]) for c in calls}) == len(calls)
        assert all(c["args"] == [c["result"]] for c in calls)
    assert [c["result"]["bool"] for c in products["pairFlag"]["calls"]] == [False, False, True, True]

    def invoke(module, name, args, snapshot=initial, fail=False, type_args=None):
        params = dict(root=snapshot, path=f"Fixture/{module}.lean", name=name, arguments=args)
        if type_args is not None:
            params["typeArguments"] = type_args
        reply = declarations(params)
        if fail:
            assert "error" in reply, reply
            return
        row, = reply["result"]["checkedDefinitions"]
        if type_args is not None:
            assert row["name"] == name and row["agreement"] == "parametricProjection", row
            assert row["invocation"]["typeArguments"] == type_args and row["invocation"]["args"] == args, row
        return row["invocation"]["result"]

    assert invoke("Composed", "larger", [{"int": 9}, {"int": 4}]) == {"int": 6}
    assert invoke("Composed", "larger", [{"int": 2}, {"int": 99}]) == {"int": 0}
    assert invoke("Composed", "count", [{"str": "Éλ"}]) == {"int": 2}
    assert invoke("Composed", "mix", [{"u32": 0xFF00}, {"u32": 0xFFFF}]) == {"u32": 0xFF}
    def con(ty, k, *fields):
        return {"con": {"type": ty, "ctor": k, "args": list(fields)}}

    def seq(ty, ns):
        out = con(ty, 0)
        for n in reversed(ns):
            out = con(ty, 1, {"int": n}, out)
        return out

    def unpack(v):
        fields = []
        while v["con"]["ctor"] == 1:
            head, v = v["con"]["args"]
            fields.append(head)
        assert v["con"]["ctor"] == 0 and not v["con"]["args"]
        return fields

    def checked(module):
        return {row["name"]: row for row in evidence(module)["checkedDefinitions"]}

    # The catalog binds one generic declaration per projection. Concrete
    # arguments belong to the call, even when Nat and Int both lower to int.
    generic = evidence("ParamRecord")
    receipt, = generic["kernelBodies"]
    labels = ["first", "second", "spare", "count", "change", "label", "active", "code"]
    assert receipt["commandsCovered"] and receipt["dataFamilyMembers"] == 3, receipt
    assert receipt["agreements"] == len(labels), receipt
    family = "SampleParam"
    tid = "lean.eval." + sha256(fixture["ParamRecord"].encode()).hexdigest() + "." + family
    projections = {r["name"]: r for r in generic["checkedDefinitions"]}
    assert set(projections) == {family + "." + field for field in labels}, projections
    for field in labels:
        row = projections[family + "." + field]
        assert row["agreement"] == "parametricProjection" and row["id"] == tid + "." + field, row
    assert {r["name"] for r in receipt["definitions"] if r["dataProjection"] == family
            and r["executableAgreement"] and not r["dataAuxiliary"]} == set(projections), receipt

    signed = ["Int", "Nat"]
    values = [{"int": -17}, {"int": 0}, {"int": 31}, {"int": 2}, {"int": -9},
              {"str": "éλ"}, {"bool": False}, {"u8": 255}]
    sample = con(tid, 0, *values)
    for field, value in zip(labels, values):
        assert invoke("ParamRecord", family + "." + field, [sample], type_args=signed) == value
    other = con(tid, 0, {"bool": True}, {"str": "two"}, {"bool": False}, *values[3:])
    assert invoke("ParamRecord", "SampleParam.second", [other],
                  type_args=["Bool", "String"]) == {"str": "two"}
    # A negative Int remains legal, but a negative Nat must be rejected,
    # including when it is outside the selected field.
    for types in [None, [], ["Int"], [*signed, "Bool"], "Int", ["Int", "UInt64"],
                  ["Nat", "Nat"], ["Nat", "Int"], ["Int", "Bool"]]:
        invoke("ParamRecord", "SampleParam.first", [sample], type_args=types, fail=True)
    for pos in [1, 3]:
        negative = values.copy()
        negative[pos] = {"int": -1}
        invoke("ParamRecord", "SampleParam.first", [con(tid, 0, *negative)], type_args=signed, fail=True)
    for args in [[], [sample, sample], [con(tid, 0, *values[:-1])], [con(tid, 1, *values)],
                 [con(tid + ".other", 0, *values)]]:
        invoke("ParamRecord", "SampleParam.first", args, type_args=signed, fail=True)

    routing = checked("Routing")
    assert set(routing) == {"routeOf", "stampOf", "customRoute"}, routing
    assert all(r["agreement"] == "structuralKernelDefEq" and not r["calls"] for r in routing.values())
    envelope = routing["routeOf"]["domains"][0]["adt"][0]
    route = routing["routeOf"]["returns"]["adt"][0]
    custom = con(route, 96, {"int": -3}, {"int": 5})
    assert invoke("Routing", "customRoute", [{"int": -3}, {"int": 5}]) == custom

    def envelope_value(r):
        return con(envelope, 0, r, {"int": 41})

    for value in [con(route, 0), con(route, 64), con(route, 95), custom]:
        assert invoke("Routing", "routeOf", [envelope_value(value)]) == value
    assert invoke("Routing", "stampOf", [envelope_value(custom)]) == {"int": 41}
    # Validate even the field the function discards, including the Nat
    # refinement after the erased signed field in the final constructor.
    for value in [con(route, 97), con(route, 96), con(route, 95, {"int": 1}),
                  con(route, 96, {"int": 5}, {"int": -3})]:
        invoke("Routing", "stampOf", [envelope_value(value)], fail=True)

    recursive = checked("Recursive")
    assert {n: r["decreasingArgument"] for n, r in recursive.items()} == {
        "tally": 0, "addFrom": 1, "totalTree": 0, "keepList": 0, "doubleText": 1}
    assert all(r["agreement"] == "structuralKernelDefEq" and not r["calls"]
               for r in recursive.values())
    numbers = recursive["tally"]["domains"][0]["adt"][0]
    for values in [[], [1], [7, 9, 13, 4]]:
        arg = seq(numbers, values)
        assert invoke("Recursive", "tally", [arg]) == {"int": sum(values)}
        assert invoke("Recursive", "addFrom", [{"int": 17}, arg]) == {"int": sum(values) + 17}
        assert invoke("Recursive", "keepList", [arg]) == arg
    invoke("Recursive", "tally", [seq(numbers, [0, -1])], fail=True)
    assert invoke("Recursive", "doubleText", [{"str": "X"}, seq(numbers, [1, 2, 3])]) == {"str": "XXXXXXXX"}
    invoke("Recursive", "doubleText", [{"str": "X"}, seq(numbers, [0] * 21)], fail=True)
    branch = recursive["totalTree"]["domains"][0]["adt"][0]
    a, b, c = [con(branch, 0, {"int": n}) for n in (2, 3, 5)]
    assert invoke("Recursive", "totalTree", [con(branch, 1, a, con(branch, 1, b, c))]) == {"int": 10}

    assert not checked("Combinators")
    higher = checked("Higher")
    assert set(higher) == {"capture", "partially", "piped", "localCapture"}
    assert all(r["specialized"] for r in higher.values())
    for name in ["capture", "partially"]:
        assert invoke("Higher", name, [{"int": 7}, {"int": 19}]) == {"int": 33}
    assert invoke("Higher", "piped", [{"int": 5}, {"int": 3}, {"int": 7}]) == {"int": 26}
    opt = higher["localCapture"]["domains"][0]["adt"][0]
    assert invoke("Higher", "localCapture", [con(opt, 1, {"int": 11})]) == {"int": 22}
    assert invoke("Higher", "localCapture", [con(opt, 0)]) == {"int": 0}
    traversal = checked("Traversal")
    assert {n: r["decreasingArgument"] for n, r in traversal.items()} == {
        "increment": 0, "shifted": 1, "collectSum": 1, "countRight": 1}
    assert all(r["specialized"] for r in traversal.values())
    list_type = traversal["increment"]["domains"][0]["adt"][0]
    xs = seq(list_type, [1, 4, 10])
    assert invoke("Traversal", "increment", [xs]) == seq(list_type, [2, 5, 11])
    assert invoke("Traversal", "shifted", [{"int": 8}, xs]) == seq(list_type, [9, 12, 18])
    assert invoke("Traversal", "collectSum", [{"int": 5}, xs]) == {"int": 20}
    assert invoke("Traversal", "countRight", [{"int": 5}, xs]) == {"int": 8}
    assert invoke("Traversal", "collectSum", [{"int": 5}, seq(list_type, [])]) == {"int": 5}
    assert [v["int"] for v in unpack(invoke("Collections", "mapped", []))] == [2, 3, 4]
    assert [v["bool"] for v in unpack(invoke("Collections", "filtered", []))] == [True, True]
    assert [v["int"] for v in unpack(invoke("Collections", "folded", []))] == [3, 2, 1]
    leaves = unpack(invoke("Collections", "leaves", []))
    assert [v["con"]["args"] for v in leaves] == [[{"int": n}] for n in [1, 2, 3]]
    grid_data = unpack(invoke("Collections", "gridData", []))
    assert len(grid_data) == 32
    for i, row in enumerate(grid_data):
        cells = unpack(row)
        assert len(cells) == 12
        for j, cell in enumerate(cells):
            first, rest = cell["con"]["args"]
            second, rest = rest["con"]["args"]
            total, flag = rest["con"]["args"]
            assert (first, second, flag) == ({"int": i}, {"int": j}, {"bool": False})
            assert total["con"]["ctor"] == 1 and total["con"]["args"] == [{"int": i + j}]
    invoke("Composed", "cut", [{"int": -1}, {"int": 1}], fail=True)
    invoke("Composed", "cut", [{"int": 1}], fail=True)
    invoke("Composed", "cut", [{"int": 1}, {"bool": True}], fail=True)
    invoke("Rejected", "unknownBranch", [], fail=True)
    for case in by_name["flipHue"]["calls"]:
        assert invoke("Enum", "flipHue", case["args"]) == case["result"]
    box = invoke("Structural", "makeBox", [{"int": 7}, {"str": "seven"}, {"bool": False}])
    assert invoke("Structural", "countOf", [box]) == {"int": 7}
    assert invoke("Structural", "compose", [box]) == box
    assert invoke("Structural", "bumpField", [box]) == {"int": 8}
    assert invoke("Structural", "cutField", [box, {"int": 13}]) == {"int": 0}
    assert invoke("Structural", "enabled", [box]) == {"bool": True}
    inner = box["con"]["args"][0]
    assert invoke("Structural", "advance", [inner])["con"]["args"] == [{"int": 9}, {"str": "seven"}]
    types = {r["name"]: r["domains"][0]["adt"][0] for r in structures if r["name"] in {"delta", "offset"}}
    delta = {"con": {"type": types["delta"], "ctor": 0, "args": [{"int": -4}, {"int": 2}]}}
    assert invoke("Structural", "delta", [delta]) == {"int": -4}
    delta["con"]["args"][1] = {"int": -2}
    invoke("Structural", "delta", [delta], fail=True)
    for index, fields, expected in [(0, [], 4), (1, [{"int": 11}], 14)]:
        value = {"con": {"type": types["offset"], "ctor": index, "args": fields}}
        assert invoke("Structural", "offset", [value]) == {"int": expected}
        assert invoke("Structural", "after", [value]) == {"int": 12 if index else 3}
    switch = products["keepSwitch"]["calls"][-1]
    assert invoke("Products", "keepSwitch", switch["args"]) == switch["result"]
    assert invoke("Scalar", "snow", []) == {"char": ord("雪")}
    for c in ["a", "z", "A", ":", ".", "雪", "🦦"]:
        arg = [{"char": ord(c)}]
        assert invoke("Scalar", "codepoint", arg) == {"int": ord(c)}
        assert invoke("Scalar", "scalar", arg) == {"u32": ord(c)}
        assert invoke("Scalar", "letter", arg) == {"bool": "a" <= c <= "z"}
        assert invoke("Scalar", "colon", arg) == {"bool": c in ":."}
    for n in [-1, 0xd800, 0x110000]:
        invoke("Scalar", "codepoint", [{"char": n}], fail=True)
    for n in [47, 48, 57, 58]:
        assert invoke("Scalar", "ascii", [{"u8": n}]) == {"bool": 48 <= n <= 57}
    for n in [0, 1, 2, 49, 50]:
        assert invoke("Scalar", "inRange", [{"int": n}]) == {"int": n if n == 0 or 2 <= n < 50 else 9}
    assert invoke("Scalar", "choose", [{"str": "a"}, {"str": "a"}]) == {"str": "a"}
    assert invoke("Scalar", "earlier", [{"str": "雪"}, {"str": "a"}]) == {"str": "a"}
    assert invoke("Scalar", "neq", [{"int": 3}, {"int": 4}]) == {"int": 3}
    for a, b in [(-1, -1), (-1, 1), (0, 0)]:
        assert invoke("Scalar", "signedEq", [{"int": a}, {"int": b}]) == {"bool": a == b}
    for n in [0, 65, 0xd7ff, 0xd800, 0xdfff, 0xe000, 0x10ffff, 0x110000, 2**32 + 65]:
        expected = 0 if n > 0x10ffff or 0xd800 <= n <= 0xdfff else n
        assert invoke("Scalar", "fromCode", [{"int": n}]) == {"char": expected}
    for n in [0, 9, 10, 15]:
        assert invoke("Scalar", "hexDigit", [{"int": n}]) == {"char": ord(format(n, "x"))}
    carriers = {r["name"]: r for r in evidence("Carriers")["checkedDefinitions"]}
    assert set(carriers) == {"asNats", "asCounts", "signed", "gridRows", "bundle"}
    assert all(r["agreement"] == "structuralKernelDefEq" for r in carriers.values())
    def some(value):
        ty = carriers["asNats"]["domains"][0]["adt"][0]
        return {"con": {"type": ty, "ctor": 1, "args": [{"int": value}]}}
    assert invoke("Carriers", "asNats", [some(5)]) == some(5)
    invoke("Carriers", "asNats", [some(-1)], fail=True)
    assert invoke("Carriers", "signed", [some(-1)]) == some(-1)
    rows = {"array": [{"array": []}, {"array": [{"int": 0}, {"int": 11}]}]}
    offsets = {"array": [{"int": -8}]}
    grid = invoke("Carriers", "bundle", [rows, offsets])
    assert grid["con"]["args"] == [rows, offsets]
    assert invoke("Carriers", "gridRows", [grid]) == rows
    for invalid in [{"int": 0}, {"array": [{"bool": False}]}, {"array": [{"int": -1}]}]:
        bad_rows = {"array": [invalid]}
        invoke("Carriers", "bundle", [bad_rows, offsets], fail=True)
        grid["con"]["args"][0] = bad_rows
        invoke("Carriers", "gridRows", [grid], fail=True)
    invoke("Structural", "countOf", by_name["flipHue"]["calls"][0]["args"], fail=True)
    choice, = evidence("Choice")["checkedDefinitions"]
    option = choice["domains"][0]["adt"][0]
    for index, fields, expected in [(0, [], 19), (1, [{"int": 32}], 32)]:
        arg = {"con": {"type": option, "ctor": index, "args": fields}}
        assert invoke("Choice", "chooseField", [arg, {"int": 19}]) == {"int": expected}
    bad = {"con": {"type": option, "ctor": 1, "args": []}}
    invoke("Choice", "chooseField", [bad, {"int": 19}], fail=True)
    boxes = invoke("Lists", "repeated", [])
    assert boxes["con"]["args"][0]["con"]["args"] == [{"str": "a"}, {"int": 42}]

    def impact(symbol, **kwargs):
        params = dict(root=initial, impact=symbol, **kwargs)
        return declarations(params)

    check_impact(project, declarations, initial)
    seed_impact = impact("Fixture.n", path="Fixture/Seed.lean", name="Fixture.n", arguments=[])["result"]
    reached = seed_impact["affectedProofs"]
    seed = next(d for d in seed_impact["affectedDeclarations"] if d["name"] == "Fixture.n")
    assert seed["storedProgram"]["entryEffects"] == []
    assert seed["storedProgram"]["id"] == seed_impact["checkedDefinitions"][0]["id"]
    assert seed_impact["checkedDefinitions"][0]["invocation"]["result"] == {"int": 3}
    assert {"module": "Fixture.LeftUser", "name": "LeftLaw"} in reached, reached
    assert not any(row["name"] == "RightLaw" for row in reached), reached
    assert "error" in impact("shared")
    assert "error" in impact("Fixture.n", module="Fixture.Right")
    selected = impact("shared", module="Fixture.Right")["result"]
    assert selected["affectedTheorems"] == ["RightLaw"]
    assert not selected["proofs"]
    assert all(row["module"] == "Fixture.Right" for row in selected["checkedDefinitions"])
    sessions.close()
    assert reader.returncode == 0, reader.returncode
    check_impact_recovery(declarations, rpc, initial, seed_impact, inventory)
    # The Lean sources are unchanged. A binary input must preserve even CRLF.
    (project / "message.txt").write_bytes(b"original\r\n")
    run(*git, "commit", "-qam", "Change embedded bytes")
    with_missing, levels, _ = ingest()
    assert levels["Embedded.lean"] == levels["Fixture/WithEmbedded.lean"] == "syntax", levels
    assert "Fixture/Evidence.lean" not in levels, levels
    # A surviving target remains queryable, with missing compiler records
    # reported even outside the selected path. Its old impact pin is stale.
    target = dict(root=with_missing, path="Fixture/Seed.lean", impact="Fixture.n")
    assert "error" in declarations(dict(target, expectedImpactSha256=seed_impact["impactSha256"]))
    partial_impact = declarations(target)["result"]
    assert {"Embedded.lean", "Fixture/WithEmbedded.lean"} <= set(partial_impact["unindexedLean"])
    assert partial_impact["impactSha256"] != seed_impact["impactSha256"]
    (package / "Seed.lean").write_bytes(fixture["Seed"].replace(":= 3", ":= 4").encode())
    run(*git, "commit", "-qam", "Change imported assumption")
    changed, levels, _ = ingest()
    assert "error" in declarations(dict(root=changed, path="Fixture/Seed.lean", impact="Fixture.n",
                                        expectedImpactSha256=seed_impact["impactSha256"]))
    invoke("Seed", "Fixture.n", [], snapshot=changed, fail=True)
    assert invoke("Seed", "Fixture.n", []) == {"int": 3}
    for name in ["Evidence", "Header"]:
        assert levels[f"Fixture/{name}.lean"] == "syntax", levels
    assert "error" in query(changed)
    assert query(initial)["result"]["proofs"] == [proof]

    check_beq_invalidation(declarations, initial, rpc)
    check_decision_invalidation(declarations, initial, rpc)

    # Both concrete calls used the same generic constructor and accessor.
    formal = [{"tvar": 0}, {"tvar": 1}]
    layout = rpc("object.get", id=tid)["object"]["type"]
    assert layout == {"arity": 2, "ctors": [{"name": family + ".mk", "fields": [
        *formal, formal[0], "int", "int", "str", "bool", "u8"]}]}, layout
    # Select spare instead of first. Both have type parameter zero, so the
    # mutation typechecks even before instantiation. Invalidate the receipt.
    key = projections["SampleParam.first"]["id"]
    obj = rpc("object.get", id=key)["object"]
    assert obj["defn"]["params"] == 2
    assert obj["defn"]["ty"] == {"arrow": [{"adt": [tid, formal]}, [], formal[0]]}, obj
    body = obj["defn"]["body"]["fn"]["body"]
    assert body == {"case": [{"var": 0}, [{"var": len(labels) - 1}]]}, body
    body["case"][1][0]["var"] = len(labels) - 1 - labels.index("spare")
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])["committed"]
    invoke("ParamRecord", "SampleParam.first", [sample], type_args=signed, fail=True)

    # Swapping two nullary constructors changes no machine field type.
    # Both readers must still invalidate their receipts for the old layout.
    obj = rpc("object.get", id=route)["object"]
    ctors = obj["type"]["ctors"]
    assert len(ctors) == 97 and ctors[95]["name"] == "Route.stop95"
    ctors[64], ctors[95] = ctors[95], ctors[64]
    assert rpc("txn.commit", authorizedChanges=[route], ops=[{"put": [route, obj]}])["committed"]
    for name in ("routeOf", "stampOf"):
        invoke("Routing", name, [envelope_value(custom)], fail=True)

    # Substitute a different well-typed function for a dependency, without
    # changing the caller. Both the direct call and its caller must fail.
    members = {d["name"]: d["id"] for d in evidence("Composed")["checkedDefinitions"]}
    foreign = rpc("object.get", id=members["addBoth"])["object"]
    key = members["cut"]
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, foreign]}])["committed"]
    for name in ("cut", "larger"):
        invoke("Composed", name, [{"int": 9}, {"int": 4}], fail=True)

    # The callback helper is not callable as a first-order root. Its
    # implementation must still be bound by every caller's certificate.
    selected = higher["localCapture"]["id"].removesuffix("localCapture") + "applyOnce"
    original = rpc("object.get", id=selected)["object"]
    original["defn"]["body"]["fn"]["body"]["fn"]["body"] = {"lit": {"int": 0}}
    assert rpc("txn.commit", authorizedChanges=[selected], ops=[{"put": [selected, original]}])["committed"]
    invoke("Higher", "localCapture", [con(opt, 1, {"int": 11})], fail=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture-dependencies", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder), args.capture_dependencies)
    print("PASS: kernel replay, recursion, specialization, collections, refusals and invalidation")
