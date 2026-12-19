import Noema.Ingest.MutualCalls

/-!
The list member constructs an optional tail and calls the option member.
The option member calls back on the unpacked list. Both compute a length.
-/
namespace MutualCallsChecks
open Noema Noema.Ingest Noema.Parallel

private abbrev Input := List Bool ⊕ Option (List Bool)

private def target : Input → DefId
  | .inl _ => "length"
  | .inr _ => "optionalLength"

private def dom : Input → Ty
  | .inl _ => .adt "Bits" []
  | .inr _ => .adt "MaybeBits" []

private def body : Input → Expr
  | .inl _ => .case (.var 0) [.lit (.int 0), .prim .intAdd [
      .app (.ref "optionalLength" []) (.con "MaybeBits" [] 1 [.var 0]), .lit (.int 1)]]
  | .inr _ => .case (.var 0) [.lit (.int 0), .app (.ref "length" []) (.var 0)]

private def decl (i : Input) : DefDecl :=
  ⟨0, .arrow (dom i) [] .int, .fn (dom i) [] .int (body i)⟩

private def program (callee : Option DefDecl) : Program where
  type? t :=
    if t = "Bits" then some ⟨0, [⟨"nil", []⟩, ⟨"cons", [.bool, .adt "Bits" []]⟩]⟩
    else if t = "MaybeBits" then some ⟨0, [⟨"none", []⟩, ⟨"some", [.adt "Bits" []]⟩]⟩
    else none
  eff? _ := none
  def? d :=
    if d = "length" then some (decl (.inl []))
    else if d = "optionalLength" then callee
    else none

private def linked := program (some (decl (.inr none)))

private def bits := listValue "Bits" (fun b => .lit (.bool b))

private def arg : Input → Value
  | .inl xs => bits xs
  | .inr none => .con "MaybeBits" 0 []
  | .inr (some xs) => .con "MaybeBits" 1 [bits xs]

private def source : Input → Nat
  | .inl xs | .inr (some xs) => xs.length
  | .inr none => 0

private def rank : Input → Nat
  | .inl xs => 2 * xs.length
  | .inr (some xs) => 2 * xs.length + 1
  | .inr none => 0

private theorem lengths (i : Input) :
    (∃ fuel, (run linked fuel (callConfig (target i) [arg i])).1 = .value (natValue (source i))) ∧
    ∀ fuel w, (run linked fuel (callConfig (target i) [arg i])).1 = .value w →
      w = natValue (source i) := by
  refine MutualCalls.unary_run (measure rank).wf target dom .int body arg natValue source ?_ ?_ i
  · intro j
    cases j <;> rfl
  intro j ih
  match j with
  | .inl [] =>
    exact ev_case (t := "Bits") (i := 0) (vs := []) (ev_var rfl) rfl ev_lit
  | .inl (b :: xs) =>
    refine ev_case (t := "Bits") (i := 1) (vs := [.lit (.bool b), bits xs]) (ev_var rfl) rfl ?_
    refine ev_nat_add (x := xs.length) (y := 1) (ih (.inr (some xs)) ?_ (ev_con1 (ev_var rfl))) ev_lit
    change 2 * xs.length + 1 < 2 * (xs.length + 1)
    omega
  | .inr none =>
    exact ev_case (t := "MaybeBits") (i := 0) (vs := []) (ev_var rfl) rfl ev_lit
  | .inr (some xs) =>
    refine ev_case (t := "MaybeBits") (i := 1) (vs := [bits xs]) (ev_var rfl) rfl ?_
    exact ih (.inl xs) (Nat.lt_succ_self _) (ev_var rfl)

-- A missing member or a changed body with the same signature breaks live lookup.
example : ¬ (∀ i, (program none).def? (target i) = some (decl i)) := by
  intro h
  cases h (.inr none)

private def changed : DefDecl :=
  { decl (.inr none) with body := .fn (.adt "MaybeBits" []) [] .int (.lit (.int 7)) }

example : ¬ (∀ i, (program (some changed)).def? (target i) = some (decl i)) := by
  intro h
  cases h (.inr none)

-- Using the head instead of the tail cannot supply the argument required by the IH.
example (b : Bool) (xs : List Bool) (env : List Value) :
    ¬ Ev linked (bits xs :: .lit (.bool b) :: env)
      (.con "MaybeBits" [] 1 [.var 1]) (arg (.inr (some xs))) := by
  intro h
  have actual : Ev linked (bits xs :: .lit (.bool b) :: env)
      (.con "MaybeBits" [] 1 [.var 1]) (.con "MaybeBits" 1 [.lit (.bool b)]) :=
    ev_con1 (ev_var rfl)
  have bad := Res.value.inj (h.unique actual)
  cases xs <;> cases bad

-- At any fuel, a cross-member call cannot silently return the length of its tail.
example (b : Bool) (xs : List Bool) (fuel : Nat) :
    (run linked fuel (callConfig "length" [bits (b :: xs)])).1 ≠ .value (natValue xs.length) := by
  intro h
  have bad := (lengths (.inl (b :: xs))).2 fuel _ h
  simp [source, natValue] at bad
  omega

end MutualCallsChecks
