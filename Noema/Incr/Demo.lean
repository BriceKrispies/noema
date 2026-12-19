import Noema.Incr.Plan
import Noema.Incr.Validation
/-!
# Demonstration: incremental re-checking of a small snapshot

Six definitions in two independent groups:

* `a1 ← a2 ← a3` (`a2` uses `a1`, `a3` uses `a2`);
* `b1 ← b2`, `b1 ← b3`.

Changing `a2` plans exactly `a2` and its reverse dependency `a3`, in that
order, and refreshing the type-check cache recomputes exactly those two
entries; the other four are reused (confirmed by canonical bytes).  The
checks are `#guard`s, evaluated at build time.
-/
namespace Noema.Incr.Demo

def mkDef (body : Expr) : SemObject := .defn { params := 0, ty := .int, body }

def old : Snapshot := Snapshot.ofList [
  ("a1", mkDef (.lit (.int 1))),
  ("a2", mkDef (.prim .intAdd [.ref "a1" [], .lit (.int 1)])),
  ("a3", mkDef (.prim .intAdd [.ref "a2" [], .ref "a2" []])),
  ("b1", mkDef (.lit (.int 10))),
  ("b2", mkDef (.ref "b1" [])),
  ("b3", mkDef (.prim .intMul [.ref "b1" [], .lit (.int 2)]))]

/-- `a2` changed: adds 5 instead of 1. -/
def new : Snapshot := old.insert "a2" (mkDef (.prim .intAdd [.ref "a1" [], .lit (.int 5)]))

def plan : Plan := planWith old new (defaultPriority new []) 2

def isOk : Option (Except Check.Diag Unit) → Bool
  | some (.ok ()) => true
  | _ => false

def r0 : Refresh (Option (Except Check.Diag Unit)) := checkCache Cache.empty old
def r1 : Refresh (Option (Except Check.Diag Unit)) := checkCache r0.cache new

#guard old.WF ∧ new.WF
#guard Check.checkSnapshot old matches .ok ()
#guard plan.changed == ["a2"]
#guard plan.affected == ["a2", "a3"]
#guard plan.layers == [["a2"], ["a3"]]
#guard plan.jobs == [["a2"], ["a3"]]
-- clean run: everything computed
#guard r0.recomputed == ["a1", "a2", "a3", "b1", "b2", "b3"]
-- incremental run: exactly the planned objects are recomputed
#guard r1.recomputed == ["a2", "a3"]
#guard r1.recomputed == plan.affected
-- and the values are those of a clean check of the new snapshot
#guard r1.values.map Prod.fst == new.keys
#guard r1.values.all fun p => isOk p.2
#guard (r1.values.map fun p => isOk p.2) == new.keys.map fun id => isOk (checkDef new id)
-- an unchanged snapshot recomputes nothing
#guard (checkCache r1.cache new).recomputed == []

open Validation in
private def replayChecks : Bool := Id.run do
  let missing := old.erase "a1"
  let cycle := old.insert "a1" (mkDef (.ref "a3" []))
  let wrong := old.insert "a1" (mkDef (.lit .unit))
  let step := fun c s =>
    let r := checkCache c s
    (r.cache, checkRows r.values)
  let reference := fun (s : Snapshot) => checkRows (s.keys.map fun k => (k, checkDef s k))
  unless (firstMismatch step reference (· == ·) Cache.empty
      [old, new, missing, wrong, cycle, old, Snapshot.empty, missing, old, old]).isNone do return false
  let poisoned : Cache CheckResult := ⟨missing, [⟨"check", "a2", some (.ok ())⟩]⟩
  let repair := validateCheck (checkCache poisoned missing) missing
  unless !repair.matched && checkRows repair.value.values == reference missing &&
      (validateCheck (checkCache repair.value.cache missing) missing).matched do return false
  let a := checkView (some (.error (.mismatch (.array .int) .int "body")))
  let b := checkView (some (.error (.mismatch (.adt "array" [.int]) .int "body")))
  unless a != b && checkView none != checkView (some (.ok ())) do return false
  let absent := observe ["x"] fun _ => (none : Option Nat)
  let present := observe ["x"] fun _ => some 1
  let derive := fun (ctx : Nat) (deps : Dependencies String Nat) =>
    ctx + ((deps.reads.head?.bind Prod.snd).getD 0)
  return reuse derive (1, absent) (1, present) 1 == 2 &&
    reuse derive (1, present) (2, present) 2 == 3 &&
    (firstMismatch step reference (· == ·) poisoned [missing]).isSome

#guard replayChecks

end Noema.Incr.Demo
