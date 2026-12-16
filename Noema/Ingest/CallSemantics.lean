import Noema.Graph.Object
import Noema.Parallel.BigStep

/-!
# Calling stored definitions with runtime values

Each argument is supplied in its own one-element environment. The machine reads it
at index zero and applies the current function before taking the next argument.
`call_iff` characterizes successful reference runs of this configuration at every arity.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- Initial configuration for a stored call with no type arguments. -/
def callConfig (id : ObjId) (args : List Value) : Config :=
  .eval (.ref id []) [] (args.map fun v => .appArg [v] (.var 0))

/-- A reference runs the looked-up body in an empty environment. -/
theorem ev_ref {P : Program} {id : ObjId} {d : DefDecl} {env : List Value} {v : Value}
    (hd : P.def? id = some d) (h : Ev P [] (d.body.substTy []) v) :
    Ev P env (.ref id []) v :=
  .next (c' := .eval (d.body.substTy []) [] []) (by simp [step, hd]) h

/-- Left-to-right chain of applications under the reference machine's `ApV`. -/
def ApArgs (P : Program) (f : Value) : List Value → Value → Prop
  | [], y => f = y
  | x :: xs, y => ∃ g, ApV P f x g ∧ ApArgs P g xs y

private theorem halts_frames (P : Program) (c : Config) (k : List Frame) (y : Value) :
    Halts P (c.pushK k) (.value y) ↔
      ∃ f, Halts P c (.value f) ∧ Halts P (.ret f k) (.value y) := by
  rw [halts_pushK_iff]
  simp [halts_fin_iff]

private theorem halts_arg (P : Program) (f x y : Value) :
    Halts P (.ret f [.appArg [x] (.var 0)]) (.value y) ↔ ApV P f x y := by
  rw [halts_iff_step]
  change Halts P (.eval (.var 0) [x] [.appFun f]) (.value y) ↔ _
  rw [halts_iff_step]
  change Halts P (.ret x [.appFun f]) (.value y) ↔ _
  rw [halts_iff_step]
  cases f <;> rfl

private theorem halts_args (P : Program) (f : Value) (args : List Value) (y : Value) :
    Halts P (.ret f (args.map fun v => .appArg [v] (.var 0))) (.value y) ↔
      ApArgs P f args y := by
  induction args generalizing f with
  | nil => simp [halts_iff_step, step, HaltsS, ApArgs, eq_comm]
  | cons x xs ih =>
    change Halts P (Config.pushK (.ret f [.appArg [x] (.var 0)])
      (xs.map fun v => .appArg [v] (.var 0))) (.value y) ↔ _
    rw [halts_frames]
    simp only [halts_arg, ih, ApArgs]

/-- A call returns a value for some fuel exactly when evaluating the reference and
applying its arguments in order produces that value. -/
theorem call_iff {P : Program} {id : ObjId} {args : List Value} {y : Value} :
    (∃ fuel, (run P fuel (callConfig id args)).1 = .value y) ↔
      ∃ f, Ev P [] (.ref id []) f ∧ ApArgs P f args y := by
  refine (halts_iff_run P (callConfig id args) (.value y)).symm.trans ?_
  change Halts P (Config.pushK (.eval (.ref id []) [] [])
    (args.map fun v => .appArg [v] (.var 0))) (.value y) ↔ _
  rw [halts_frames]
  simp only [halts_args, Ev]

theorem call_one {P : Program} {id : ObjId} {f x y : Value}
    (hf : Ev P [] (.ref id []) f) (ha : ApV P f x y) :
    ∃ fuel, (run P fuel (callConfig id [x])).1 = .value y :=
  call_iff.mpr ⟨f, hf, y, ha, rfl⟩

theorem call_two {P : Program} {id : ObjId} {f g x y z : Value}
    (hf : Ev P [] (.ref id []) f) (h₁ : ApV P f x g) (h₂ : ApV P g y z) :
    ∃ fuel, (run P fuel (callConfig id [x, y])).1 = .value z :=
  call_iff.mpr ⟨f, hf, g, h₁, z, h₂, rfl⟩

/-- Every successful run of the same call returns the witnessed value, at any fuel. -/
theorem call_unique {P : Program} {id : ObjId} {args : List Value} {y z : Value} {fuel : Nat}
    (h : ∃ n, (run P n (callConfig id args)).1 = .value y)
    (h' : (run P fuel (callConfig id args)).1 = .value z) : z = y :=
  Res.value.inj ((halts_of_run P fuel _ (.value z) h').unique
    ((halts_iff_run P _ (.value y)).mpr h))

end Noema.Ingest
