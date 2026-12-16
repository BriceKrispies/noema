import Noema.Ingest.Translation

/-!
# Composing proofs of stored calls

A call proved against one program can be used inside another body in that
same program. The machine evaluates argument expressions in the caller's
environment and starts the referenced definition in an empty environment.
The argument proofs may themselves use the same rule.
-/
namespace Noema.Ingest
open Noema.Parallel

variable {P : Program} {id : DefId} {env : List Value} {v : Value}

private theorem ev_apps {es : List Expr} {args : List Value} {e : Expr} {f : Value}
    (he : Ev P env e f) (hs : Forall2 (Ev P env) es args) (ha : ApArgs P f args v) :
    Ev P env (es.foldl Expr.app e) v := by
  induction hs generalizing e f with
  | nil =>
    change f = v at ha
    exact ha ▸ he
  | cons hx _ ih =>
    obtain ⟨g, hg, rest⟩ := ha
    exact ih (ev_app he hx hg) rest

/-- Lift a successful machine call to a nested expression at any arity.
Each argument must evaluate to the corresponding supplied runtime value. -/
theorem ev_call {es : List Expr} {args : List Value}
    (h : ∃ fuel, (run P fuel (callConfig id args)).1 = .value v)
    (hs : Forall2 (Ev P env) es args) :
    Ev P env (es.foldl Expr.app (.ref id [])) v := by
  obtain ⟨f, hf, ha⟩ := call_iff.mp h
  apply ev_apps (f := f) _ hs ha
  unfold Ev at hf ⊢
  rw [halts_iff_step] at hf ⊢
  exact hf

/-- A stored constant evaluates to the stated value. -/
structure NullaryCall (P : Program) (id : DefId) (v : Value) : Prop where
  of_run ::
  run : ∃ fuel, (Noema.run P fuel (callConfig id [])).1 = .value v

/-- The same stored definition implements the source function on every input. -/
structure UnaryCall {α β : Type} (P : Program) (id : DefId) (enc : α → Value)
    (out : β → Value) (f : α → β) : Prop where
  of_run ::
  run : ∀ x, ∃ fuel, (Noema.run P fuel (callConfig id [enc x])).1 = .value (out (f x))

/-- Curried calls can use independent encodings for both inputs and the result. -/
structure BinaryCall {α β γ : Type} (P : Program) (id : DefId) (enc₁ : α → Value)
    (enc₂ : β → Value) (out : γ → Value) (f : α → β → γ) : Prop where
  of_run ::
  run : ∀ x y, ∃ fuel,
    (Noema.run P fuel (callConfig id [enc₁ x, enc₂ y])).1 = .value (out (f x y))

variable {d : DefDecl} {a b c : Ty} {body : Expr} {α β γ : Type}

theorem NullaryCall.of_body (hd : P.def? id = some d) (h : Ev P [] (d.body.substTy []) v) :
    NullaryCall P id v :=
  .of_run (call_iff.mpr ⟨v, ev_ref hd h, rfl⟩)

theorem NullaryCall.ev (h : NullaryCall P id v) : Ev P env (.ref id []) v :=
  ev_call h.run .nil

theorem UnaryCall.of_body {enc : α → Value} {out : β → Value} {f : α → β}
    (hd : P.def? id = some d) (shape : d.body.substTy [] = .fn a [] b body)
    (h : ∀ x, Ev P [enc x, .clo [] body] body (out (f x))) :
    UnaryCall P id enc out f :=
  .of_run fun x => unary_run hd shape (h x)

theorem UnaryCall.app {enc : α → Value} {out : β → Value} {f : α → β} {e : Expr}
    (h : UnaryCall P id enc out f) (x : α) (hx : Ev P env e (enc x)) :
    Ev P env (.app (.ref id []) e) (out (f x)) :=
  ev_call (h.run x) (.cons hx .nil)

theorem BinaryCall.of_body {enc₁ : α → Value} {enc₂ : β → Value} {out : γ → Value}
    {f : α → β → γ} (hd : P.def? id = some d)
    (shape : d.body.substTy [] = .fn a [] (.arrow b [] c) (.fn b [] c body))
    (h : ∀ x y, Ev P [enc₂ y, .clo [enc₁ x, .clo [] (.fn b [] c body)] body,
      enc₁ x, .clo [] (.fn b [] c body)] body (out (f x y))) :
    BinaryCall P id enc₁ enc₂ out f :=
  .of_run fun x y => binary_run hd shape (h x y)

theorem BinaryCall.app {enc₁ : α → Value} {enc₂ : β → Value} {out : γ → Value}
    {f : α → β → γ} {e₁ e₂ : Expr} (h : BinaryCall P id enc₁ enc₂ out f)
    (x : α) (y : β) (hx : Ev P env e₁ (enc₁ x)) (hy : Ev P env e₂ (enc₂ y)) :
    Ev P env (.app (.app (.ref id []) e₁) e₂) (out (f x y)) :=
  ev_call (h.run x y) (.cons hx (.cons hy .nil))

end Noema.Ingest
