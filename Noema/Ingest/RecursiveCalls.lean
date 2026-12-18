import Noema.Ingest.CallComposition
import Noema.Ingest.MapSemantics
import Noema.Ingest.PrimitiveSemantics
import Noema.Ingest.IR
import Noema.Ingest.LogicalRelation

/-!
# Induction for extracted calls and the linked reference machine (WG-7157)

The source-side judgement interprets a fragment of the named ingestion IR.
It neither translates a term nor inspects the target program. Its rules require
a finite derivation of each call. A lambda retains its lexical environment,
whereas global declarations receive only their parameters. Type arguments are
erased after checking arity here. The exact signatures and type applications
are checked separately by declaration equality, lowering and kernel typing.

The machine-side rules use the actual instantiated definitions and closures.
They apply to the same program as the caller, including nested calls.
-/
namespace Noema.Ingest.RecursiveCalls
open Noema.Parallel

/-- Denotations of the supported IR fragment, before lowering. In particular,
naturals remain distinct from integers, and variables have textual names. -/
inductive Datum where
  | nat (n : Nat)
  | int (n : Int)
  | byte (n : UInt8)
  | bool (b : Bool)
  | nil
  | cons (x xs : Datum)
  | closure (env : List (String × Datum)) (param : String) (body : IngestTerm)

abbrev Bindings := List (String × Datum)

def sequence {α : Type} (enc : α → Datum) : List α → Datum
  | [] => .nil
  | x :: xs => .cons (enc x) (sequence enc xs)

mutual
inductive Eval (ds : List IngestDecl) : Bindings → IngestTerm → Datum → Prop where
  | var : env.lookup x = some v → Eval ds env (.var x) v
  | nat : Eval ds env (.natLit n) (.nat n)
  | add : Eval ds env a (.nat x) → Eval ds env b (.nat y) →
      Eval ds env (.prim "Nat.add" [a,b]) (.nat (x + y))
  | mul : Eval ds env a (.nat x) → Eval ds env b (.nat y) →
      Eval ds env (.prim "Nat.mul" [a,b]) (.nat (x * y))
  | natSub : Eval ds env a (.nat x) → Eval ds env b (.nat y) →
      Eval ds env (.prim "Nat.sub" [a,b]) (.nat (x - y))
  | natDiv : Eval ds env a (.nat x) → Eval ds env b (.nat y) →
      Eval ds env (.prim "Nat.div" [a,b]) (.nat (x / y))
  | natMod : Eval ds env a (.nat x) → Eval ds env b (.nat y) →
      Eval ds env (.prim "Nat.mod" [a,b]) (.nat (x % y))
  | le : Eval ds env a (.nat x) → Eval ds env b (.nat y) →
      Eval ds env (.prim "Nat.le" [a,b]) (.bool (decide (x ≤ y)))
  | ite : Eval ds env c (.bool v) → Eval ds env (if v then a else b) u →
      Eval ds env (.ite c a b) u
  | byteNat : Eval ds env a (.byte x) → Eval ds env (.prim "UInt8.toNat" [a]) (.nat x.toNat)
  | ofNat : Eval ds env a (.nat x) → Eval ds env (.prim "Int.ofNat" [a]) (.int (.ofNat x))
  | toNat : Eval ds env a (.int x) → Eval ds env (.prim "Int.toNat" [a]) (.nat x.toNat)
  | div : Eval ds env a (.int x) → Eval ds env b (.int y) →
      Eval ds env (.prim "Int.div" [a,b]) (.int (x / y))
  | mod : Eval ds env a (.int x) → Eval ds env b (.int y) →
      Eval ds env (.prim "Int.mod" [a,b]) (.int (x % y))
  | lam : Eval ds env (.lam x a b body) (.closure env x body)
  | app : Eval ds env f (.closure captured x body) → Eval ds env arg v →
      Eval ds ((x, v) :: captured) body u → Eval ds env (.app f [arg]) u
  | call : EvalArgs ds env args vs → Invoke ds name ts vs u →
      Eval ds env (.call name ts args) u
  | nil : Eval ds env (.con "List" [a] "List.nil" []) .nil
  | cons : Eval ds env x v → Eval ds env xs vs →
      Eval ds env (.con "List" [a] "List.cons" [x, xs]) (.cons v vs)
  | caseNil : Eval ds env s .nil → Eval ds env base u →
      Eval ds env (.matchE "List" s
        [.mk "List.nil" [] base, .mk "List.cons" [x,xs] branch]) u
  | caseCons : Eval ds env s (.cons v vs) → Eval ds ((xs,vs) :: (x,v) :: env) branch u →
      Eval ds env (.matchE "List" s
        [.mk "List.nil" [] base, .mk "List.cons" [x,xs] branch]) u

inductive EvalArgs (ds : List IngestDecl) : Bindings → List IngestTerm → List Datum → Prop where
  | nil : EvalArgs ds env [] []
  | cons : Eval ds env e v → EvalArgs ds env es vs → EvalArgs ds env (e :: es) (v :: vs)

inductive Invoke (ds : List IngestDecl) : String → List IngestTy → List Datum → Datum → Prop where
  | func : ds.find? (·.name == name) = some (.func name tps ps r body) →
      ts.length = tps.length → vs.length = ps.length →
      Eval ds ((ps.map Prod.fst).zip vs).reverse body u → Invoke ds name ts vs u
end

abbrev Call (ds : List IngestDecl) (name : String) := Invoke ds name []

variable {ds : List IngestDecl} {name : String} {α β : Type}

theorem Eval.max {env : Bindings} {a b : IngestTerm} {x y : Nat}
    (ha : Eval ds env a (.nat x)) (hb : Eval ds env b (.nat y)) :
    Eval ds env (.ite (.prim "Nat.le" [a,b]) b a) (.nat (max x y)) := by
  refine .ite (.le ha hb) ?_
  by_cases h : x ≤ y
  · simpa only [h, decide_true, ↓reduceIte, Nat.max_eq_right h] using hb
  · simpa only [h, decide_false, Bool.false_eq_true, ↓reduceIte,
      Nat.max_eq_left (Nat.le_of_not_ge h)] using ha

/-- A cons arm gets an induction hypothesis for the actual recursive call
on the named tail, in the environment that also binds the head and list. -/
theorem list_eval {elem : IngestTy} {arg x xs : String} {base branch : IngestTerm}
    (enc : α → Datum) (f : List α → Nat)
    (shape : ds.find? (·.name == name) = some (.func name [] [(arg, .adt "List" [elem])] .nat
      (.matchE "List" (.var arg) [.mk "List.nil" [] base, .mk "List.cons" [x,xs] branch])))
    (hn : Eval ds [(arg, .nil)] base (.nat (f [])))
    (hc : ∀ y ys,
      let env := [(xs, sequence enc ys), (x, enc y), (arg, sequence enc (y :: ys))]
      Eval ds env (.call name [] [.var xs]) (.nat (f ys)) →
      Eval ds env branch (.nat (f (y :: ys))))
    (ys : List α) : Call ds name [sequence enc ys] (.nat (f ys)) := by
  induction ys with
  | nil => exact .func shape rfl rfl (.caseNil (.var (by simp [sequence])) hn)
  | cons y ys ih =>
    refine .func shape rfl rfl (.caseCons (.var ?_) (hc y ys (.call (.cons (.var ?_) .nil) ih)))
    · simp [sequence]
    · simp

/-- The named IR of the polymorphic list helper, including the type
parameters used in both constructors and in its recursive application. -/
def mapDecl (name a b fn arg x xs : String) : IngestDecl :=
  .func name [a,b] [(fn, .fn (.tvar a) (.tvar b)), (arg, .adt "List" [.tvar a])]
    (.adt "List" [.tvar b])
    (.matchE "List" (.var arg) [
      .mk "List.nil" [] (.con "List" [.tvar b] "List.nil" []),
      .mk "List.cons" [x,xs] (.con "List" [.tvar b] "List.cons" [
        .app (.var fn) [.var x],
        .call name [.tvar a, .tvar b] [.var fn, .var xs]])])

/-- Evaluate the extracted helper on every list. The callback body is
checked under its original captures and a fresh argument at each step. -/
theorem map_eval {a b fn arg x xs z : String} {body : IngestTerm} {captured : Bindings}
    (enc : α → Datum) (out : β → Datum) (g : α → β)
    (shape : ds.find? (·.name == name) = some (mapDecl name a b fn arg x xs))
    (fresh : fn ≠ xs ∧ fn ≠ x ∧ fn ≠ arg ∧ x ≠ xs)
    (hcb : ∀ y, Eval ds ((z, enc y) :: captured) body (out (g y)))
    (ys : List α) (dom cod : IngestTy) :
    Invoke ds name [dom,cod] [.closure captured z body, sequence enc ys]
      (sequence out (ys.map g)) := by
  obtain ⟨h₁, h₂, h₃, h₄⟩ := fresh
  induction ys generalizing dom cod with
  | nil => exact .func shape rfl rfl (.caseNil (.var (by simp [sequence])) .nil)
  | cons y ys ih =>
    refine .func shape rfl rfl (.caseCons (v := enc y) (vs := sequence enc ys) (.var ?_) (.cons
      (.app (.var ?_) (.var ?_) (hcb y))
      (.call (.cons (.var ?_) (.cons (.var ?_) .nil)) (ih _ _))))
    all_goals simp [sequence, List.lookup, beq_eq_false_iff_ne.mpr h₁, beq_eq_false_iff_ne.mpr h₂,
      beq_eq_false_iff_ne.mpr h₃, beq_eq_false_iff_ne.mpr h₄]


/-- The translated outer declaration captures its list parameter when
constructing the callback. Neither the callback nor helper is assumed correct. -/
theorem map_lambda_eval {arg z a b fn l x xs : String} {body : IngestTerm}
    {dom cod : IngestTy} (enc : α → Datum) (out : β → Datum) (g : α → β)
    (shape : ds.find? (·.name == name) = some (.func name [] [(arg, .adt "List" [dom])]
      (.adt "List" [cod]) (.call "List.map" [dom, cod] [.lam z dom cod body, .var arg])))
    (helper : ds.find? (·.name == "List.map") = some (mapDecl "List.map" a b fn l x xs))
    (fresh : fn ≠ xs ∧ fn ≠ x ∧ fn ≠ l ∧ x ≠ xs)
    (ys : List α)
    (hcb : ∀ y, Eval ds [(z, enc y), (arg, sequence enc ys)] body (out (g y))) :
    Call ds name [sequence enc ys] (sequence out (ys.map g)) := by
  refine .func shape rfl rfl (.call (.cons .lam (.cons (.var ?_) .nil))
    (map_eval enc out g helper fresh hcb ys dom cod))
  simp

/-- Signed remainder with conversion to a natural number. -/
theorem low_eval {m : Nat} {v : String}
    (shape : ds.find? (·.name == name) = some (.func name [] [(v, .int)] .nat
      (.prim "Int.toNat" [.prim "Int.mod" [.var v, .prim "Int.ofNat" [.natLit m]]])))
    (x : Int) : Call ds name [.int x] (.nat (x % Int.ofNat m).toNat) :=
  .func shape rfl rfl (.toNat (.mod (.var (by simp)) (.ofNat .nat)))

/-- The caller passes the signed quotient, with fresh bindings in the
callee. The divisor can also be zero. -/
theorem high_eval {m : Nat} {low v w : String}
    (shape : ds.find? (·.name == name) = some (.func name [] [(v, .int)] .nat
      (.call low [] [.prim "Int.div" [.var v, .prim "Int.ofNat" [.natLit m]]])))
    (callee : ds.find? (·.name == low) = some (.func low [] [(w, .int)] .nat
      (.prim "Int.toNat" [.prim "Int.mod" [.var w, .prim "Int.ofNat" [.natLit m]]])))
    (x : Int) : Call ds name [.int x] (.nat (x / Int.ofNat m % Int.ofNat m).toNat) :=
  .func shape rfl rfl (.call (.cons (.div (.var (by simp)) (.ofNat .nat)) .nil)
    (low_eval callee _))



theorem sequence_injective {enc : α → Datum} (h : Function.Injective enc) :
    Function.Injective (sequence enc) := by
  intro xs ys eq
  induction xs generalizing ys with
  | nil => cases ys <;> simp [sequence] at *
  | cons x xs ih =>
    cases ys with
    | nil => simp [sequence] at eq
    | cons y ys =>
      simp only [sequence, Datum.cons.injEq] at eq
      rw [h eq.1, ih eq.2]

section Machine

variable {P : Program} {entry low : DefId} {d helper : DefDecl} {m : Nat}

private theorem ev_toNat {env : List Value} {a : Expr} {x : Int}
    (ha : Ev P env a (.lit (.int x))) :
    Ev P env (.letE a (.ite (.prim .intLt [.var 0, .lit (.int 0)])
      (.lit (.int 0)) (.var 0))) (natValue x.toNat) := by
  refine ev_let ha (ev_ite (b := decide (x < 0)) (ev_prim2 (ev_var rfl) ev_lit rfl) ?_)
  by_cases hx : x < 0
  · rw [ite_eq_left (decide_eq_true hx), Int.toNat_of_nonpos (Int.le_of_lt hx)]
    exact ev_lit
  · rw [ite_eq_right (by simp [hx])]
    change Ev _ _ _ (.lit (.int (x.toNat : Int)))
    rw [Int.toNat_of_nonneg (Int.le_of_not_gt hx)]
    exact ev_var rfl

/-- The remainder and quotient use the two-let lowering of signed
arithmetic, with the source's total behavior for a zero divisor. -/
def lowBody (m : Nat) : Expr :=
  .fn .int [] .int
    (.letE (.letE (.var 0) (.letE (.lit (.int m))
      (.ite (.prim .intEq [.var 0, .lit (.int 0)]) (.var 1) (.prim .intMod [.var 1, .var 0]))))
      (.ite (.prim .intLt [.var 0, .lit (.int 0)]) (.lit (.int 0)) (.var 0)))

def highBody (low : DefId) (m : Nat) : Expr :=
  .fn .int [] .int (.app (.ref low []) (.letE (.var 0) (.letE (.lit (.int m))
    (.ite (.prim .intEq [.var 0, .lit (.int 0)]) (.lit (.int 0)) (.prim .intDiv [.var 1, .var 0])))))

theorem low_run (hd : P.def? low = some helper) (shape : helper.body.substTy [] = lowBody m)
    (x : Int) : ∃ fuel, (run P fuel (callConfig low [.lit (.int x)])).1 =
      .value (natValue (x % Int.ofNat m).toNat) :=
  unary_run hd shape (ev_toNat (ev_int_mod (ev_var rfl) ev_lit))

/-- Derive the callee's guarantee from its looked-up body and invoke it on
the runtime quotient through the caller's application frames. -/
theorem high_run (hd : P.def? entry = some d) (shape : d.body.substTy [] = highBody low m)
    (hl : P.def? low = some helper) (callee : helper.body.substTy [] = lowBody m)
    (x : Int) : ∃ fuel, (run P fuel (callConfig entry [.lit (.int x)])).1 =
      .value (natValue (x / Int.ofNat m % Int.ofNat m).toNat) := by
  refine unary_run hd shape ?_
  exact ev_call (low_run hl callee (x / Int.ofNat m))
    (.cons (ev_int_div (ev_var rfl) ev_lit) .nil)

variable {t : TypeId} {a b : Ty} {R : α → Value → Prop} {S : β → Value → Prop}

/-- The map closure accepts *any* related callback. Its second application
maps an arbitrary related list, including lists of closures. The same
callback value is reused at every depth. Nothing requires a canonical
encoding for functions or for their results. -/
theorem map_apply (hd : P.def? entry = some d)
    (shape : d.body.substTy [a,b] = mapBody t entry a b) :
    ∃ f, (∀ env, Ev P env (.ref entry [a,b]) f) ∧
      ∀ (g : α → β) cb, (∀ x v, R x v → ∃ u, ApV P cb v u ∧ S (g x) u) →
        ∃ h, ApV P f cb h ∧ ∀ xs vs, Forall2 R xs vs →
          ∃ ws, ApV P h (listValue t id vs) (listValue t id ws) ∧
            Forall2 S (xs.map g) ws := by
  let arm := Expr.con t [b] 1 [.app (.var 4) (.var 1),
    .app (.app (.ref entry [a,b]) (.var 4)) (.var 0)]
  let body := Expr.case (.var 0) [.con t [b] 0 [], arm]
  let inner := Expr.fn (.adt t [a]) [] (.adt t [b]) body
  let f := Value.clo [] inner
  have hf (env) : Ev P env (.ref entry [a,b]) f :=
    .next (c' := .eval (mapBody t entry a b) [] []) (by simp [step, hd, shape]) ev_fn
  refine ⟨f, hf, ?_⟩
  intro g cb hcb
  refine ⟨.clo [cb, f] body, apv_clo ev_fn, ?_⟩
  intro xs vs hxs
  induction hxs with
  | nil =>
    refine ⟨[], apv_clo ?_, .nil⟩
    exact ev_case (t := t) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
  | @cons x v xs vs hx _ ih =>
    obtain ⟨w, hw, rw⟩ := hcb x v hx
    obtain ⟨ws, hws, rws⟩ := ih
    refine ⟨w :: ws, apv_clo ?_, .cons rw rws⟩
    refine ev_case (t := t) (i := 1) (vs := [v, listValue t id vs]) (ev_var rfl) rfl ?_
    exact ev_con2 (ev_app (ev_var rfl) (ev_var rfl) hw)
      (ev_app (ev_app (hf _) (ev_var rfl) (apv_clo ev_fn)) (ev_var rfl) hws)

/-- Compose the two applications in a caller's actual environment. -/
theorem ev_map_related {env : List Value} {fn arg : Expr} {g : α → β}
    {cb : Value} {xs : List α} {vs : List Value}
    (hd : P.def? entry = some d) (shape : d.body.substTy [a,b] = mapBody t entry a b)
    (hf : Ev P env fn cb) (ha : Ev P env arg (listValue t id vs))
    (hx : Forall2 R xs vs) (hcb : ∀ x v, R x v → ∃ u, ApV P cb v u ∧ S (g x) u) :
    ∃ ws, Ev P env (.app (.app (.ref entry [a,b]) fn) arg) (listValue t id ws) ∧
      Forall2 S (xs.map g) ws := by
  obtain ⟨f, he, happ⟩ := map_apply (R := R) (S := S) hd shape
  obtain ⟨h, h₁, h₂⟩ := happ g cb hcb
  obtain ⟨ws, hw, hr⟩ := h₂ xs vs hx
  exact ⟨ws, ev_app (ev_app (he _) hf h₁) ha hw, hr⟩

open LogicalRelation

/-- Compose the helper with derivations for the two expressions actually
passed by the caller, preserving the relation on each result element. -/
theorem map_call_derive {F : Type} {A : Code α a} {B : Code β b}
    {act : F → α → β} {inj : Function.Injective act} {g : F}
    {env : List Value} {fn arg : Expr} {xs : List α}
    (hd : P.def? entry = some d) (shape : d.body.substTy [a,b] = mapBody t entry a b)
    (layout : ListLayout P t b) (hf : Deriv P env fn (.fn A B act inj) g)
    (ha : Deriv P env arg (.list t A) xs) :
    Deriv P env (.app (.app (.ref entry [a,b]) fn) arg) (.list t B) (xs.map (act g)) := by
  obtain ⟨cb, ef, rf⟩ := hf.sound
  obtain ⟨v, ev, rv⟩ := ha.sound
  obtain ⟨vs, rfl, rs⟩ := rv.2
  obtain ⟨ws, ew, rw⟩ := ev_map_related (S := B.Rel P) (g := act g) hd shape ef ev rs rf.2
  exact .list layout ew rw

private theorem map_cons {F : Type} {A : Code α a} {B : Code β b}
    {act : F → α → β} {inj : Function.Injective act} {g : F} {cb : Value}
    {x : α} {xs : List α} {w : Value} {vs : List Value} {env : List Value}
    (hd : P.def? entry = some d) (shape : d.body.substTy [a,b] = mapBody t entry a b)
    (layout : ListLayout P t b) (rcb : (A.fn B act inj).Rel P g cb)
    (hx : A.Rel P x w) (tail : Forall2 (A.Rel P) xs vs)
    (hl : env[0]? = some (listValue t id (w :: vs))) (hc : env[2]? = some cb) :
    Deriv P env (.case (.var 0) [.con t [b] 0 [], .con t [b] 1 [
      .app (.var 4) (.var 1), .app (.app (.ref entry [a,b]) (.var 4)) (.var 0)]])
      (.list t B) ((x :: xs).map (act g)) := by
  obtain ⟨u, hu, ru⟩ := rcb.2 x w hx
  obtain ⟨ws, hw, rw⟩ := ev_map_related (S := B.Rel P) (g := act g)
    (env := listValue t id vs :: w :: env) (cb := cb) hd shape
    (ev_var (i := 4) hc) (ev_var (i := 0) rfl) tail rcb.2
  refine .list layout ?_ (.cons ru rw)
  refine ev_case (t := t) (i := 1) (vs := [w, listValue t id vs]) (ev_var hl) rfl ?_
  exact ev_con2 (ev_app (ev_var hc) (ev_var rfl) hu) hw

/-- Derive the entire stored map body at a given type substitution. The
callback carrier and its extensional interpretation are fixed by the claim.
Its values need not have a unique implementation as machine closures. -/
theorem map_derive {F : Type} (A : Code α a) (B : Code β b)
    (act : F → α → β) (inj : Function.Injective act)
    (hd : P.def? entry = some d) (shape : d.body.substTy [a,b] = mapBody t entry a b)
    (typed : HasType P [] [] (d.body.substTy [a,b])
      (.arrow (.arrow a [] b) [] (.arrow (.adt t [a]) [] (.adt t [b]))))
    (layout : ListLayout P t b) :
    Deriv P [] (d.body.substTy [a,b])
      (.arrow (.fn A B act inj) (.arrow (.list t A) (.list t B)))
      (fun g => List.map (act g)) := by
  rw [shape] at typed ⊢
  cases typed with
  | fn h =>
    refine .fn (.clo .nil h) ?_
    intro g cb rcb
    cases h with
    | fn hbody =>
      refine .fn (.clo (.cons (Code.typed rcb) (.cons (.clo .nil (.fn hbody)) .nil)) hbody) ?_
      intro xs v rv
      obtain ⟨vs, rfl, rs⟩ := rv.2
      cases rs with
      | nil =>
        refine .list (vs := []) layout ?_ .nil
        exact ev_case (t := t) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
      | @cons x w xs vs hx tail =>
        exact map_cons hd shape layout rcb hx tail rfl rfl

/-- Full generic layouts, checked before any substitution. Swapping the
two type parameters cannot be hidden by choosing equal ground types. -/
def listDefinition (t : TypeId) : TypeDecl :=
  ⟨1, [⟨"List.nil", []⟩, ⟨"List.cons", [.tvar 0, .adt t [.tvar 0]]⟩]⟩

def mapDefinition (t : TypeId) (entry : DefId) : DefDecl :=
  ⟨2, .arrow (.arrow (.tvar 0) [] (.tvar 1)) []
    (.arrow (.adt t [.tvar 0]) [] (.adt t [.tvar 1])), mapBody t entry (.tvar 0) (.tvar 1)⟩

private theorem list_layout (ht : P.type? t = some (listDefinition t)) : ListLayout P t a :=
  ⟨_, ⟨"List.nil", []⟩, ⟨"List.cons", [.tvar 0, .adt t [.tvar 0]]⟩, ht, rfl, rfl, rfl, rfl, rfl⟩

/-- Type and derive the real reference at arbitrary element codes and
callback carriers, using just the two generic live lookups. -/
theorem map_reference {F : Type} (A : Code α a) (B : Code β b)
    (act : F → α → β) (inj : Function.Injective act)
    (ht : P.type? t = some (listDefinition t)) (hd : P.def? entry = some (mapDefinition t entry)) :
    Deriv P [] (.ref entry [a,b])
      (.arrow (.fn A B act inj) (.arrow (.list t A) (.list t B)))
      (fun g => List.map (act g)) := by
  refine .ref hd rfl (map_derive A B act inj hd (t := t) rfl ?_ (list_layout ht))
  refine .fn (.fn (.case (t := t) (targs := [a]) (.var rfl) ht (.cons ?_ (.cons ?_ .nil))))
  · exact .con (c := ⟨"List.nil", []⟩) ht rfl rfl .nil
  · refine .con (c := ⟨"List.cons", [.tvar 0, .adt t [.tvar 0]]⟩) ht rfl rfl
      (.cons (.app (.var rfl) (.var rfl) (List.Subset.refl [])) (.cons ?_ .nil))
    exact .app (.app (.ref hd rfl) (.var rfl) (List.Subset.refl [])) (.var rfl) (List.Subset.refl [])

private theorem nat_elements (P : Program) (xs : List Nat) :
    Forall2 (Code.nat.Rel P) xs (xs.map natValue) := by
  induction xs with
  | nil => exact .nil
  | cons _ _ ih => exact .cons rfl ih

private theorem nat_list_value {vs : List Value} {xs : List Nat} (t : TypeId)
    (hs : Forall2 (Code.nat.Rel P) xs vs) :
    listValue t id vs = listValue t natValue xs := by
  induction hs with
  | nil => rfl
  | @cons x v xs vs hv _ ih =>
    change v = natValue x at hv
    simp only [listValue, id, hv, ih]

/-- For every captured natural there exists a callback implementation.
Every related implementation computes the same list through both applications
of the actual polymorphic reference, at every successful fuel. -/
theorem map_add_run (ht : P.type? t = some (listDefinition t))
    (hd : P.def? entry = some (mapDefinition t entry)) (n : Nat) (xs : List Nat) :
    (∃ v, Code.adder.Rel P n v) ∧
    ∀ v, Code.adder.Rel P n v →
      (∃ fuel, (run P fuel (config entry [.int,.int] [v, listValue t natValue xs])).1 =
        .value (listValue t natValue (xs.map (Nat.add n)))) ∧
      ∀ fuel w, (run P fuel (config entry [.int,.int] [v, listValue t natValue xs])).1 = .value w →
        w = listValue t natValue (xs.map (Nat.add n)) := by
  refine ⟨adder_total P n, fun v hv => ?_⟩
  have deriv : Deriv P [] (.ref entry [.int,.int])
      (.arrow .adder (.arrow (.list t .nat) (.list t .nat))) (fun m => List.map (Nat.add m)) :=
    map_reference .nat .nat Nat.add (by intro i j h; exact congrFun h 0) ht hd
  obtain ⟨f, ef, rf⟩ := deriv.sound
  obtain ⟨h, hh, rh⟩ := rf.2 n v hv
  have elems := nat_elements P xs
  have input : (Code.list t .nat).Rel P xs (listValue t natValue xs) := by
    rw [← nat_list_value t elems]
    exact ⟨list_typed (list_layout ht) elems, _, rfl, elems⟩
  obtain ⟨w, hw, rw⟩ := rh.2 xs _ input
  obtain ⟨ws, rfl, hs⟩ := rw.2
  rw [nat_list_value t hs] at hw
  have run := run_inst (args := [v, listValue t natValue xs]) ef ⟨_, hh, _, hw, rfl⟩
  exact ⟨run, fun _ _ => unique_inst run⟩

/-- A well-founded family of machine calls. An index can contain a function
tag as well as its arguments, so distinct declarations can recurse mutually.
The step may use smaller calls with any caller environment, only after
evaluating all actual arguments. Its own body must come from live lookup.
The postcondition may relate a returned closure to a source function. -/
theorem group_run {ι : Type} {before : ι → ι → Prop} (wf : WellFounded before)
    (target : ι → DefId) (args : ι → List Value) (post : ι → Value → Prop)
    (body : ∀ i, (∀ j, before j i → ∀ env es, Forall2 (Ev P env) es (args j) →
      ∃ u, Ev P env (es.foldl Expr.app (.ref (target j) [])) u ∧ post j u) →
      ∃ d f v, P.def? (target i) = some d ∧ Ev P [] (d.body.substTy []) f ∧
        ApArgs P f (args i) v ∧ post i v)
    (i : ι) : ∃ v, post i v ∧ (∃ fuel, (run P fuel (callConfig (target i) (args i))).1 = .value v) ∧
      ∀ fuel w, (run P fuel (callConfig (target i) (args i))).1 = .value w → w = v := by
  induction i using wf.induction with
  | h i ih =>
    obtain ⟨d, f, v, hd, hf, ha, hv⟩ := body i (by
      intro j hj env es hs
      obtain ⟨u, hu, run, _⟩ := ih j hj
      exact ⟨u, ev_call run hs, hu⟩)
    have run := call_iff.mpr ⟨f, ev_ref hd hf, ha⟩
    exact ⟨v, hv, run, fun _ _ => call_unique run⟩

end Machine

end Noema.Ingest.RecursiveCalls
