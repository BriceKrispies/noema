import Noema.Ingest.CallSemantics

/-!
# Bounded decimal conversion on the reference machine (WG-7170)

The guards run in order, so even an empty interval has a defined result on
every input. Bounds, messages and the definition name are independent of the
program. A stored call and a closed expression use different entry frames.
-/
namespace Noema.GuardedInt

private def upper (hi : Int) (above : String) : Expr :=
  .ite (.prim .intLt [.lit (.int hi), .var 0]) (.fail .str above) (.prim .strOfInt [.var 0])

private def body (lo hi : Int) (below above : String) : Expr :=
  .ite (.prim .intLt [.var 0, .lit (.int lo)]) (.fail .str below) (upper hi above)

/-- The exact monomorphic kernel declaration, including the signature and both failures. -/
def decl (lo hi : Int) (below above : String) : DefDecl :=
  ⟨0, .arrow .int [] .str, .fn .int [] .str (body lo hi below above)⟩

/-- Each comparison and branch takes seven machine steps. Conversion takes
four more, including the final return. The outer environment is unused. -/
private theorem body_eq (P : Program) (lo hi : Int) (below above : String)
    (n : Int) (tail : List Value) (extra acc : Nat) :
    (runTR P (extra + 18) (.eval (body lo hi below above) (.lit (.int n) :: tail) []) acc).1 =
      if n < lo then .failed below else if hi < n then .failed above
      else .value (.lit (.str (toString n))) := by
  let env := Value.lit (.int n) :: tail
  change (runTR P (extra + 11)
    (.eval (if decide (n < lo) then .fail .str below else upper hi above) env []) (acc + 7)).1 = _
  simp only [decide_eq_true_eq]
  split
  · rfl
  · change (runTR P (extra + 4)
      (.eval (if decide (hi < n) then .fail .str above else .prim .strOfInt [.var 0])
        env []) (acc + 14)).1 = _
    simp only [decide_eq_true_eq]
    split <;> rfl

private theorem ref_step (P : Program) (id : DefId) (d : DefDecl) (h : P.def? id = some d)
    (k : List Frame) (fuel acc : Nat) :
    runTR P (fuel + 1) (.eval (.ref id []) [] k) acc =
      runTR P fuel (.eval (d.body.substTy []) [] k) (acc + 1) := by
  simp only [runTR, step, h]

/-- The stored call convention supplies its argument through a frame. -/
theorem call_eq (P : Program) (id : DefId) (lo hi : Int) (below above : String)
    (h : P.def? id = some (decl lo hi below above)) (n : Int) (fuel : Nat) (hf : 23 ≤ fuel) :
    (run P fuel (Ingest.callConfig id [.lit (.int n)])).1 =
      if n < lo then .failed below else if hi < n then .failed above
      else .value (.lit (.str (toString n))) := by
  obtain ⟨extra, rfl⟩ := Nat.exists_eq_add_of_le hf
  rw [Nat.add_comm, run_eq_runFast, runFast, Ingest.callConfig, ref_step P id _ h]
  exact body_eq P lo hi below above n [.clo [] (body lo hi below above)] extra 5

/-- A closed application first evaluates the application node itself. -/
theorem run_eq (P : Program) (id : DefId) (lo hi : Int) (below above : String)
    (h : P.def? id = some (decl lo hi below above)) (n : Int) (fuel : Nat) (hf : 24 ≤ fuel) :
    (run P fuel (.start (.app (.ref id []) (.lit (.int n))))).1 =
      if n < lo then .failed below else if hi < n then .failed above
      else .value (.lit (.str (toString n))) := by
  obtain ⟨extra, rfl⟩ := Nat.exists_eq_add_of_le hf
  rw [Nat.add_comm, run_eq_runFast, runFast]
  change (runTR P (extra + 23) (.eval (.ref id []) [] [.appArg [] (.lit (.int n))]) 1).1 = _
  rw [ref_step P id _ h]
  exact body_eq P lo hi below above n [.clo [] (body lo hi below above)] extra 6

/-- Structural equality at the live key suffices, regardless of the rest of the snapshot. -/
theorem stored_call_eq (s : Snapshot) (id : DefId) (lo hi : Int) (below above : String)
    (h : s.get? id = some (.defn (decl lo hi below above))) (n : Int) (fuel : Nat) (hf : 23 ≤ fuel) :
    (run s.toProgram fuel (Ingest.callConfig id [.lit (.int n)])).1 =
      if n < lo then .failed below else if hi < n then .failed above
      else .value (.lit (.str (toString n))) :=
  call_eq s.toProgram id lo hi below above (by simp [Snapshot.toProgram, h]) n fuel hf

/-- The closed application of the same live definition agrees on every integer. -/
theorem stored_eq (s : Snapshot) (id : DefId) (lo hi : Int) (below above : String)
    (h : s.get? id = some (.defn (decl lo hi below above))) (n : Int) (fuel : Nat) (hf : 24 ≤ fuel) :
    (run s.toProgram fuel (.start (.app (.ref id []) (.lit (.int n))))).1 =
      if n < lo then .failed below else if hi < n then .failed above
      else .value (.lit (.str (toString n))) :=
  run_eq s.toProgram id lo hi below above (by simp [Snapshot.toProgram, h]) n fuel hf

end Noema.GuardedInt
