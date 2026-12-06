import NoemaShell.Telemetry
import Noema
import NoemaTests.WindowPolicyCheck
import NoemaShell.ExecMethods
import NoemaShell.ProofCheck
import NoemaShell.Rpc
/-!
# Primitives as data, end to end (`lake exe noemaprimitivetest` = `noema-primitive-test`)

Plays `examples/rpc/primitive-f32.jsonl` through the JSON-RPC step function with the shell's
attestation hook (`ProofCheck.attestPrimitives`) and `exec.native`, as `noema rpc` would, and
checks every answer:

* (a) an f32 negation is registered as a `primitive` object: reference definition = flip the sign
  bit of the bit pattern (`fOfBits (fToBits x xor 0x80000000)`), fast path = the kernel primitive,
  evidence `proven` by a Lean proof of the `primAgree` obligation, accepted by the sandboxed
  `lean` (`Noema.Prim.eval_f32_neg` and friends);
* (b) under the default operator policy the backend compiles the fast path of the proven primitive
  and the reference definition of the one whose evidence is only `tested` (bounded-verified), and
  says so; under a policy that also accepts `bounded-verified` both use the fast path; the Wasm
  backend always uses the reference definitions; the program computes the same value with
  either; the native executable agrees with the reference machine;
* (c) a primitive whose fast path disagrees is refused: its Lean proof is rejected by
  `evidence.check` and its `proven` claim is not admitted; differential evidence with a
  disagreeing row is refused; a reference definition that does not type check, a fast path
  without evidence, evidence that does not match its label and a fast path of the wrong
  signature are all refused with structured reasons.

Also round-trips a primitive object through the canonical and JSON codecs and shows that the
kernel's view of a snapshot with primitives is the snapshot with plain definitions.  Prints every
answer (the demo) and one PASS/FAIL line per check; exits non-zero on any failure.
-/
open Noema Noema.Json Noema.Api NoemaShell

namespace PrimitiveTest

def cut (s : String) (n : Nat) : String := String.ofList (s.toList.take n)

def tally (b : Bool) : Nat := if b then 0 else 1

def report (ok : Bool) (name : String) (detail : String := "") : IO Bool := do
  IO.println s!"{if ok then "PASS" else "FAIL"}  {name}{if ok || detail.isEmpty then "" else "  -- " ++ detail}"
  pure ok

def at? (j : J) : List String → Option J
  | [] => some j
  | k :: ks => (j.get? k).bind fun x => at? x ks

def str? (j : J) (path : List String) : Option String :=
  match at? j path with | some (.str s) => some s | _ => none

def hasSub (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- The entry of a `primitives` report for `id`. -/
def planEntry (r : J) (id : String) : J :=
  match r.get? "primitives" with
  | some (.arr xs) => (xs.find? fun x => str? x ["primitive"] == some id).getD .null
  | _ => .null

def pd0 : PrimitiveDecl :=
  { ref := { params := 0, ty := .arrow .f32 [] .f32,
             body := .fn .f32 [] .f32 (.prim (.fOfBits .f32) [.prim (.iBin .xor .u32)
               [.prim (.fToBits .f32) [.var 0], .lit (.u32 2147483648)]]) },
    fast := some (.prim (.fUn .neg .f32)),
    agreement := some { status := .proven, evidence := .leanTerm "intro x\nsimp", binders := [("x", "UInt32")],
                        fast := "fun x => x", reference := "fun x => x" } }

def main : IO UInt32 := do
  let repo ← IO.currentDir
  let mut bad := 0
  -- codec round trips
  let o : SemObject := .primitive pd0
  bad := bad + tally (← report (Canon.decodeObject (Canon.encObject o) == some o) "primitive object: canonical round trip")
  bad := bad + tally (← report (match decObject (encObject o) with | .ok o' => o' == o | .error _ => false)
    "primitive object: JSON round trip")
  let o2 : SemObject := .primitive { pd0 with fast := some (.foreign "f"), agreement := none }
  bad := bad + tally (← report (Canon.decodeObject (Canon.encObject o2) == some o2 &&
    (match decObject (encObject o2) with | .ok o' => o' == o2 | .error _ => false)) "primitive object (foreign fast path, no evidence): round trips")
  bad := bad + tally (← report (o.deps == [] && o2.deps == ["f"]) "primitive object: dependencies are the references of its definition and its foreign fast path")
  -- the kernel's view: a snapshot with a primitive is the snapshot with the plain definition
  let s : Snapshot := Snapshot.empty.insert "p" o
  let s' := s.lowerPrims
  bad := bad + tally (← report (s.toProgram.def? "p" == s'.toProgram.def? "p" && (s'.toProgram.def? "p").isSome)
    "kernel view: the primitive is its reference definition (Snapshot.toProgram_lowerPrims)")
  -- exhaustive decide over a finite domain (u8): an agreeing fast path is admitted; a changed fast
  -- path is refused by the exhaustive check; stale evidence for the old fast path is refused by the
  -- stored-statement check
  let refNot : DefDecl := { params := 0, ty := .arrow .u8 [] .u8,
                            body := .fn .u8 [] .u8 (.prim (.iUn .not .u8) [.var 0]) }
  let pdNot : PrimitiveDecl := { ref := refNot, fast := some (.prim (.iUn .not .u8)), agreement := none }
  let withDecide (pd : PrimitiveDecl) : PrimitiveDecl :=
    match Primitive.renderStatement pd with
    | .ok r => { pd with agreement := some { status := .proven, evidence := .decide 100000,
                                              binders := r.binders, fast := r.fast, reference := r.reference } }
    | .error _ => pd
  let pNot0 : Program := (Snapshot.empty.insert "f" (.primitive pdNot)).toProgram
  let changedFast : PrimitiveDecl := { pdNot with fast := some (.prim (.iUn .neg .u8)) }
  let admitsOk := (Primitive.admission [.proven] [] pNot0 "f" (withDecide pdNot)) == none
  let refusesChanged := (Primitive.admission [.proven] [] pNot0 "f" (withDecide changedFast)).isSome
  let refusesStale := (Primitive.admission [.proven] [] pNot0 "f"
    { changedFast with agreement := (withDecide pdNot).agreement }).isSome
  bad := bad + tally (← report admitsOk "decide: an agreeing u8 fast path is admitted by exhaustive enumeration")
  bad := bad + tally (← report refusesChanged "decide: a changed u8 fast path is refused by the exhaustive check")
  bad := bad + tally (← report refusesStale "decide: a changed fast path with the old evidence is refused (stored statement)")
  -- the demo
  let text ← IO.FS.readFile (repo / "examples" / "rpc" / "primitive-f32.jsonl")
  let lines := (text.splitOn "\n").filter (· ≠ "")
  -- every Lean proof the script submits (a primitive object's agreement evidence in a commit, or an
  -- `evidence.check` request) is checked in ONE sandboxed Lean process up front (`checkMany`: one import of
  -- the Noema oleans, not one per request).  The verdicts land in the checker's verdict cache, so the
  -- hooks below, which go through `ProofCheck.check` as production does, answer from it.
  let mut proofs : Array (Evidence.Obligation × String × Bool) := #[]
  for l in lines do
    let some req := (parse l).toOption | continue
    let params := (req.get? "params").getD (.obj [])
    match req.get? "method" with
    | some (.str "evidence.check") =>
      if let .ok (o, pf) := (do pure (← Evidence.decObligation (← field params "obligation"), ← fieldStr params "proof") : D _) then
        proofs := proofs.push (o, pf, true)
    | some (.str m) =>
      if m == "txn.commit" then
        if let some opsJ := params.get? "ops" then
          if let .ok ops := decList decOp opsJ then
            for op in ops do
              if let .put _ (.primitive pd) := op then
                if let some (o, pf) := ProofCheck.primObligation pd then proofs := proofs.push (o, pf, true)
    | _ => pure ()
  let _ ← ProofCheck.checkMany repo proofs
  let permit : Authority.Policy := []
  let hooks : Rpc.Hooks :=
    { shell := [("exec.native", "", fun (sv : Server) (j : J) => Exec.execNative repo sv permit j)] ++
        ProofCheck.methods repo,
      prepare := fun sv j => ProofCheck.attestPrimitives repo sv j }
  let mut st : Server := Server.init
  let mut answers : List (Nat × J) := []
  for l in lines do
    let (st', resp) ← Rpc.step hooks st l
    st := st'
    IO.println s!">> {cut l 160}{if l.length > 160 then " ..." else ""}"
    IO.println s!"<< {cut resp 1500}{if resp.length > 1500 then " ..." else ""}\n"
    if let .ok j := parse resp then
      if let some (.num i) := j.get? "id" then answers := answers ++ [(i.toNat, j)]
  let ans (i : Nat) : J := ((answers.find? (·.1 == i)).map (·.2)).getD .null
  let res (i : Nat) : J := ((ans i).get? "result").getD .null
  let rejection (i : Nat) : Option String := str? (ans i) ["error", "data", "rejection"]
  bad := bad + tally (← report ((ans 1).get? "result" |>.isSome)
    "1 (a) commit: proven f32 negation, tested copy and a program using the primitive are admitted" (cut (ans 1).render 400))
  let p2 := planEntry (res 2) "prim.f32.neg"
  let t2 := planEntry (res 2) "prim.f32.neg.tested"
  bad := bad + tally (← report (str? p2 ["choice"] == some "fast" && str? p2 ["evidence"] == some "proven")
    "2 (b) default policy: proven primitive compiles its fast path")
  bad := bad + tally (← report (str? t2 ["choice"] == some "reference" && str? t2 ["evidence"] == some "bounded-verified"
      && (str? t2 ["reason"]).any (hasSub · "does not accept"))
    "2 (b) default policy: tested primitive compiles the reference definition, with the reason" (t2.render))
  bad := bad + tally (← report (str? (planEntry (res 3) "prim.f32.neg") ["choice"] == some "reference")
    "3 Wasm: reference definition only")
  -- 4: the native executable computes -pi through the fast path and agrees with the reference machine
  let r4 := res 4
  bad := bad + tally (← report (hasSub (r4.get? "outcome" |>.map (·.render) |>.getD "") "3226013659")
    "4 exec.native: value 0xC0490FDB (-pi_f32 bits)" (cut r4.render 500))
  bad := bad + tally (← report ((at? r4 ["reference", "agrees"]).any fun j => match j with | .bool true => true | _ => false)
    "4 exec.native agrees with the reference machine" (cut r4.render 500))
  bad := bad + tally (← report (str? (planEntry r4 "prim.f32.neg") ["choice"] == some "fast")
    "4 compile output reports the choice (fast for the proven primitive)")
  -- (c)
  bad := bad + tally (← report (rejection 5 == some "primitiveRefused")
    "5 (c) disagreeing fast path claimed proven: refused (proof not accepted)" (cut (ans 5).render 400))
  bad := bad + tally (← report (rejection 6 == some "primitiveRefused" && (str? (ans 6) ["error", "data", "primitives"]).isNone)
    "6 (c) disagreeing fast path with differential evidence: refused" (cut (ans 6).render 400))
  bad := bad + tally (← report (str? (res 7) ["status"] == some "refused" && str? (res 7) ["reason"] == some "elaboration-error")
    "7 (c) evidence.check: the false agreement statement has no proof" (cut (res 7).render 300))
  bad := bad + tally (← report (str? (res 8) ["status"] == some "proven")
    "8 evidence.check: the true agreement statement is proven" (cut (res 8).render 300))
  bad := bad + tally (← report (rejection 9 == some "invalid" && hasSub (ans 9).render "typeErrors")
    "9 reference definition that does not type check: rejected with the type error" (cut (ans 9).render 300))
  bad := bad + tally (← report (rejection 10 == some "primitiveRefused" && hasSub (ans 10).render "does not support")
    "10 evidence that does not match its label: refused")
  bad := bad + tally (← report (rejection 11 == some "primitiveRefused" && hasSub (ans 11).render "needs agreement evidence")
    "11 fast path without evidence: refused")
  bad := bad + tally (← report (rejection 12 == some "invalid" && hasSub (ans 12).render "different signature")
    "12 fast path of the wrong signature: rejected by the checker")
  -- a valid proof about another function (the stored statement is the negation; the fast path is abs)
  bad := bad + tally (← report (rejection 15 == some "primitiveRefused" && hasSub (ans 15).render "stored agreement statement differs")
    "15 (c) stored statement of another function, with a valid proof of it: refused" (cut (ans 15).render 400))
  -- the commit state: only the admitted revision exists
  let heads := st.api.store.revs.length
  bad := bad + tally (← report (heads == 3) s!"rejections left the store unchanged (revisions: {heads})")
  -- operator policy that also accepts differential evidence: both use the fast path
  let pol2 : Primitive.Policy := { accept := [.proven, .boundedVerified] }
  let st2 : Server := { st with api := { st.api with primPolicy := pol2 } }
  let (_, resp2) ← Rpc.step hooks st2 ((Json.J.obj [("jsonrpc", .str "2.0"), ("id", .num 30), ("method", .str "primitive.plan"),
    ("params", .obj [])]).render)
  let r2 : J := match parse resp2 with | .ok j => (j.get? "result").getD .null | .error _ => .null
  IO.println s!">> primitive.plan under --prim-accept proven,bounded-verified\n<< {cut resp2 900}\n"
  bad := bad + tally (← report (str? (planEntry r2 "prim.f32.neg.tested") ["choice"] == some "fast")
    "13 (b) policy accepting bounded-verified: the tested primitive compiles its fast path")
  -- the program computes the same value with the fast path and with the reference definition
  let snap := (st.api.store.getRev 2).map (·.snapshot) |>.getD Snapshot.empty
  let entry : Expr := .app (.ref "main" []) (.lit .unit)
  let run' (s : Snapshot) : String :=
    match (run s.toProgram 1000000 (Config.start entry)).1 with
    | .value v => v.fmt
    | _ => "no value"
  -- compile re-checks admission: the checker's verdicts on the revision's proofs are the attestation
  let att ← ProofCheck.attestSnapshot repo snap
  bad := bad + tally (← report (att.length == 1 && att.all (fun (id, _) => id == "prim.f32.neg"))
    "14 compile: the sandboxed checker attests exactly the proven primitive of the revision" s!"{att.map (·.1)}")
  let fastS := Primitive.specializeChecked { attested := att } snap
  let refS := Primitive.specializeChecked ⟨[], false, [], []⟩ snap
  -- a persisted `proven` label without an attestation is not substituted
  bad := bad + tally (← report ((Primitive.report {} snap).all fun (_, c) =>
      match c with | .reference _ => true | .fast _ => false)
    "14 compile without attestation: no fast path is substituted for a proven label")
  bad := bad + tally (← report ((match Check.checkSnapshot fastS with | .ok () => true | .error _ => false) &&
    (match Check.checkSnapshot refS with | .ok () => true | .error _ => false))
    "14 compiled snapshots (fast and reference) type check")
  bad := bad + tally (← report (fastS != refS && run' fastS == run' refS && hasSub (run' fastS) "3226013659")
    "14 fast and reference compilations differ as programs but compute the same value" s!"{run' fastS} / {run' refS}")
  IO.println (if bad == 0 then "\nall primitive checks passed" else s!"\n{bad} check(s) failed")
  pure (if bad == 0 then 0 else 1)

end PrimitiveTest

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun _ => PrimitiveTest.main
