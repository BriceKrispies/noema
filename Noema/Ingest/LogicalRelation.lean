import Noema.Ingest.CallComposition
import Noema.Ingest.PrimitiveSemantics
import Noema.Core.Check
import Noema.Core.Safety

/-!
# Total translations at higher types (WG-7157)

A front end supplies the source interpretation and its representation independently
of the derivation. A function carrier may consist of source closures with explicit
captures. Its application must distinguish the carrier's inhabitants. Coverage
requires a machine realization for every member of an input carrier. In particular
it cannot be inferred for unrestricted mathematical functions on infinite domains.

The relation uses the live program even inside a constructor or a callback.
Typedness alone does not require termination. A related function must actually
apply to every related argument, with a recursively related result.
-/
namespace Noema.Ingest.LogicalRelation
open Noema.Parallel

variable {α β γ F : Type} {a b c : Ty} {P : Program} {v w u : Value}

/-- A source representation indexed by its exact kernel type. The only opaque
encoding is into a literal, so a function cannot be hidden at a leaf. -/
inductive Code : Type → Ty → Type 1 where
  | atom {α : Type} {a : Ty} (encode : α → Lit) (typed : ∀ x, (encode x).ty = a)
      (inj : Function.Injective encode) : Code α a
  | fn {α β F : Type} {a b : Ty} (dom : Code α a) (cod : Code β b) (act : F → α → β)
      (inj : Function.Injective act) : Code F (.arrow a [] b)
  | pair {α β : Type} {a b : Ty} (t : TypeId) (ts : List Ty) (tag : Nat) (left : Code α a) (right : Code β b) :
      Code (α × β) (.adt t ts)
  | list {α : Type} {a : Ty} (t : TypeId) (elem : Code α a) : Code (List α) (.adt t [a])

def Code.arrow (A : Code α a) (B : Code β b) : Code (α → β) (.arrow a [] b) :=
  .fn A B id (fun _ _ h => h)

/-- The image contains exactly the nonnegative kernel integers. -/
def Code.nat : Code Nat .int :=
  .atom (fun n => .int (.ofNat n)) (fun _ => rfl) (by intro x y h; cases h; rfl)

def Code.Rel : {α : Type} → {a : Ty} → Code α a → Program → α → Value → Prop
  | _, _, .atom enc _ _, _, x, v => v = .lit (enc x)
  | _, .arrow a [] b, .fn A B act _, P, f, v =>
    ValTy P v (.arrow a [] b) ∧
    ∀ x w, A.Rel P x w → ∃ u, ApV P v w u ∧ B.Rel P (act f x) u
  | _, .adt t ts, .pair _ _ k A B, P, x, v =>
    ValTy P v (.adt t ts) ∧
    ∃ l r, v = .con t k [l, r] ∧ A.Rel P x.1 l ∧ B.Rel P x.2 r
  | _, .adt t [a], .list _ A, P, xs, v =>
    ValTy P v (.adt t [a]) ∧
    ∃ vs, v = listValue t id vs ∧ Forall2 (A.Rel P) xs vs

/-- Realizability is required on the domain side of every arrow, recursively. -/
def Code.Total (A : Code α a) (P : Program) : Prop := ∀ x, ∃ v, A.Rel P x v

/-- The two constructors may have any names. The machine uses the index
and the instantiated layout. -/
structure ListLayout (P : Program) (t : TypeId) (a : Ty) : Prop where
  layout : ∃ td n c, P.type? t = some td ∧ td.arity = 1 ∧
    td.ctors[0]? = some n ∧ n.inst [a] = [] ∧
    td.ctors[1]? = some c ∧ c.inst [a] = [a, .adt t [a]]

def PairLayout (P : Program) (t : TypeId) (ts : List Ty) (k : Nat) (a b : Ty) : Prop :=
  ∃ td c, P.type? t = some td ∧ td.arity = ts.length ∧
    td.ctors[k]? = some c ∧ c.inst ts = [a, b]

def Code.Valid : {α : Type} → {a : Ty} → Code α a → Program → Prop
  | α, _, .atom .., _ => Nonempty α
  | F, _, .fn A B _ _, P => Nonempty F ∧ A.Valid P ∧ B.Valid P ∧ A.Total P
  | _, _, @Code.pair _ _ a b t ts k A B, P => A.Valid P ∧ B.Valid P ∧ PairLayout P t ts k a b
  | _, _, @Code.list _ a t A, P => A.Valid P ∧ ListLayout P t a

theorem Code.inhabited {A : Code α a} (h : A.Valid P) : Nonempty α := by
  induction A with
  | atom => exact h
  | fn => exact h.1
  | pair _ _ _ _ _ l r =>
    obtain ⟨x⟩ := l h.1
    obtain ⟨y⟩ := r h.2.1
    exact ⟨(x, y)⟩
  | list => exact ⟨[]⟩

theorem Code.typed {A : Code α a} {x : α} (h : A.Rel P x v) : ValTy P v a := by
  cases A with
  | atom enc ty _ =>
    change v = .lit (enc x) at h
    rw [h, ← ty x]
    exact .lit
  | fn | pair | list => exact h.1

theorem Code.inputs {A : Code α a} {B : Code β b} {act : F → α → β}
    {inj : Function.Injective act} (h : (Code.fn A B act inj).Valid P) :
    (∃ x v, A.Rel P x v) ∧ ∀ x, ∃ v, A.Rel P x v ∧ ValTy P v a := by
  obtain ⟨x⟩ := Code.inhabited h.2.1
  refine ⟨⟨x, h.2.2.2 x⟩, fun y => ?_⟩
  obtain ⟨v, hv⟩ := h.2.2.2 y
  exact ⟨v, hv, Code.typed hv⟩

private theorem app_halts {f x y : Value} (h : ApV P f x y) :
    Halts P (.ret x [.appFun f]) (.value y) := by
  rw [halts_iff_step]
  cases f <;> exact h

/-- Any successful observation of a related function, including a second
application after a closure has escaped, must satisfy its codomain relation. -/
theorem Code.observe {A : Code α a} {B : Code β b} {act : F → α → β}
    {inj : Function.Injective act} {f : F} {x : α}
    (hf : (Code.fn A B act inj).Rel P f v) (hx : A.Rel P x w)
    (h : ApV P v w u) : B.Rel P (act f x) u := by
  obtain ⟨z, hz, rz⟩ := hf.2 x w hx
  have same := Res.value.inj ((app_halts hz).unique (app_halts h))
  exact same ▸ rz

theorem app_typed {f x y : Value} (hp : P.WellTyped)
    (hf : ValTy P f (.arrow a [] b)) (hx : ValTy P x a) (h : ApV P f x y) :
    ValTy P y b := by
  obtain ⟨n, run⟩ := (halts_iff_run _ _ _).mp (app_halts h)
  have safe := run_safe hp n (E := []) (.ret hx (.cons (.appFun hf (by simp)) .nil))
  rw [run] at safe
  exact safe

private theorem same_list {R : α → Value → Prop}
    (inj : ∀ x y v, R x v → R y v → x = y) {xs ys : List α} {vs : List Value}
    (hx : Forall2 R xs vs) (hy : Forall2 R ys vs) : xs = ys := by
  induction hx generalizing ys with
  | nil => cases hy; rfl
  | cons h _ ih =>
    cases hy with
    | cons g gs => rw [inj _ _ _ h g, ih gs]

/-- Even when different closure implementations are allowed, a machine value
determines at most one source value. Arrows use application determinism and
input coverage. The proof descends into lists and constructor fields. -/
theorem Code.faithful {A : Code α a} (valid : A.Valid P) {x y : α}
    (hx : A.Rel P x v) (hy : A.Rel P y v) : x = y := by
  induction A generalizing v with
  | atom enc _ inj =>
    exact inj (Value.lit.inj (Eq.trans (Eq.symm hx) hy))
  | fn A B act inj _ ih =>
    apply inj
    funext z
    obtain ⟨w, hw⟩ := valid.2.2.2 z
    obtain ⟨u, hu, ru⟩ := hx.2 z w hw
    obtain ⟨u', hu', ru'⟩ := hy.2 z w hw
    have eq := Res.value.inj ((app_halts hu).unique (app_halts hu'))
    subst u'
    exact ih valid.2.2.1 ru ru'
  | pair _ _ _ A B ih₁ ih₂ =>
    obtain ⟨l, r, eq, hl, hr⟩ := hx.2
    obtain ⟨l', r', eq', hl', hr'⟩ := hy.2
    cases eq.symm.trans eq'
    exact Prod.ext (ih₁ valid.1 hl hl') (ih₂ valid.2.1 hr hr')
  | list t A ih =>
    obtain ⟨vs, eq, hs⟩ := hx.2
    obtain ⟨ws, eq', hs'⟩ := hy.2
    have same := listValue_injective t (encode := id) (fun _ _ h => h) (eq.symm.trans eq')
    subst ws
    exact same_list (R := A.Rel P) (fun _ _ _ => ih valid.1) hs hs'

theorem pair_typed {t : TypeId} {ts : List Ty} {k : Nat}
    (layout : PairLayout P t ts k a b) (hv : ValTy P v a) (hw : ValTy P w b) :
    ValTy P (.con t k [v, w]) (.adt t ts) := by
  obtain ⟨td, ctor, ht, _, hc, fields⟩ := layout
  apply ValTy.con ht hc
  rw [fields]
  exact .cons hv (.cons hw .nil)

theorem Code.pair_total {t : TypeId} {ts : List Ty} {k : Nat} {A : Code α a} {B : Code β b}
    (layout : PairLayout P t ts k a b) (left : A.Total P) (right : B.Total P) :
    (Code.pair t ts k A B).Total P := by
  intro x
  obtain ⟨v, hv⟩ := left x.1
  obtain ⟨w, hw⟩ := right x.2
  exact ⟨_, pair_typed layout (Code.typed hv) (Code.typed hw), v, w, rfl, hv, hw⟩

theorem list_typed {t : TypeId} {A : Code α a} {xs : List α} {vs : List Value}
    (layout : ListLayout P t a) (h : Forall2 (A.Rel P) xs vs) :
    ValTy P (listValue t id vs) (.adt t [a]) := by
  obtain ⟨td, n, c, ht, _, hn, fn, hc, fc⟩ := layout.layout
  induction h with
  | nil =>
    apply ValTy.con ht hn
    rw [fn]
    exact .nil
  | cons hv _ ih =>
    apply ValTy.con ht hc
    rw [fc]
    exact .cons (Code.typed hv) (.cons ih .nil)

theorem Code.list_total {t : TypeId} {A : Code α a}
    (layout : ListLayout P t a) (total : A.Total P) : (Code.list t A).Total P := by
  intro xs
  have fields : ∃ vs, Forall2 (A.Rel P) xs vs := by
    induction xs with
    | nil => exact ⟨[], .nil⟩
    | cons x xs ih =>
      obtain ⟨v, hv⟩ := total x
      obtain ⟨vs, hvs⟩ := ih
      exact ⟨v :: vs, .cons hv hvs⟩
  obtain ⟨vs, hvs⟩ := fields
  exact ⟨_, list_typed layout hvs, vs, rfl, hvs⟩

/-- Kernel-checked proof trees. A closure body is checked with the actual
self and capture bindings, universally over related arguments. Leaf rules
allow independent induction proofs about concrete machine evaluations. -/
inductive Deriv (P : Program) :
    List Value → Expr → {α : Type} → {a : Ty} → Code α a → α → Prop where
  | atom {α : Type} {a : Ty} {enc : α → Lit} {ty : ∀ x, (enc x).ty = a}
      {inj : Function.Injective enc} {x : α} {env e} :
      Ev P env e (.lit (enc x)) → Deriv P env e (.atom enc ty inj) x
  | var {α : Type} {a : Ty} {A : Code α a} {x : α} {env : List Value} {i : Nat} {v} :
      env[i]? = some v → A.Rel P x v → Deriv P env (.var i) A x
  | fn {α β F : Type} {a b : Ty} {A : Code α a} {B : Code β b}
      {act : F → α → β} {inj : Function.Injective act} {f : F} {env body} :
      ValTy P (.clo env body) (.arrow a [] b) →
      (∀ x v, A.Rel P x v → Deriv P (v :: .clo env body :: env) body B (act f x)) →
      Deriv P env (.fn a [] b body) (.fn A B act inj) f
  | app {α β F : Type} {a b : Ty} {A : Code α a} {B : Code β b}
      {act : F → α → β} {inj : Function.Injective act} {f : F} {x : α} {env e r} :
      Deriv P env e (.fn A B act inj) f → Deriv P env r A x →
      Deriv P env (.app e r) B (act f x)
  | letE {α β : Type} {a b : Ty} {A : Code α a} {B : Code β b}
      {x : α} {y : β} {env e r} :
      Deriv P env e A x → (∀ v, A.Rel P x v → Deriv P (v :: env) r B y) →
      Deriv P env (.letE e r) B y
  | ref {α : Type} {d : DefDecl} {ts : List Ty} {A : Code α (d.ty.subst ts)}
      {id env} {x : α} :
      P.def? id = some d → ts.length = d.params → Deriv P [] (d.body.substTy ts) A x →
      Deriv P env (.ref id ts) A x
  | pair {α β : Type} {a b : Ty} {A : Code α a} {B : Code β b}
      {x : α} {y : β} {env t ts k e r} :
      PairLayout P t ts k a b →
      Deriv P env e A x → Deriv P env r B y →
      Deriv P env (.con t ts k [e, r]) (.pair t ts k A B) (x, y)
  | list {α : Type} {a : Ty} {A : Code α a} {xs : List α} {vs : List Value} {env e t} :
      ListLayout P t a → Ev P env e (listValue t id vs) → Forall2 (A.Rel P) xs vs →
      Deriv P env e (.list t A) xs

theorem Deriv.sound {A : Code α a} {x : α} {env e}
    (d : Deriv P env e A x) : ∃ v, Ev P env e v ∧ A.Rel P x v := by
  induction d with
  | atom h => exact ⟨_, h, rfl⟩
  | var hv rel => exact ⟨_, ev_var hv, rel⟩
  | fn ty _ ih =>
    refine ⟨_, ev_fn, ty, fun x v hv => ?_⟩
    obtain ⟨w, hw, rw⟩ := ih x v hv
    exact ⟨w, apv_clo hw, rw⟩
  | app _ _ ihf ihx =>
    obtain ⟨f, hf, rf⟩ := ihf
    obtain ⟨v, hv, rv⟩ := ihx
    obtain ⟨w, hw, rw⟩ := rf.2 _ v rv
    exact ⟨_, ev_app hf hv hw, rw⟩
  | letE _ _ ih₁ ih₂ =>
    obtain ⟨v, hv, rv⟩ := ih₁
    obtain ⟨w, hw, rw⟩ := ih₂ v rv
    exact ⟨w, ev_let hv hw, rw⟩
  | ref hd _ _ ih =>
    obtain ⟨v, hv, rv⟩ := ih
    exact ⟨v, .next (by simp [step, hd]) hv, rv⟩
  | pair ty _ _ ih₁ ih₂ =>
    obtain ⟨v, hv, rv⟩ := ih₁
    obtain ⟨w, hw, rw⟩ := ih₂
    exact ⟨_, ev_con2 hv hw, pair_typed ty (Code.typed rv) (Code.typed rw), v, w, rfl, rv, rw⟩
  | list layout he hs => exact ⟨_, he, list_typed layout hs, _, rfl, hs⟩

/-- The left-to-right application spine records every argument, its
independently specified source value, and the result after that application.
An empty spine may return a function, with all its obligations intact. -/
inductive Spine (P : Program) :
    {α : Type} → {a : Ty} → Code α a → α → List Value →
    {β : Type} → {b : Ty} → Code β b → β → Prop where
  | nil {α : Type} {a : Ty} {A : Code α a} {x : α} : Spine P A x [] A x
  | cons {α β γ F : Type} {a b c : Ty} {A : Code α a} {B : Code β b} {C : Code γ c}
      {act : F → α → β} {inj : Function.Injective act} {f : F} {x : α} {y : γ} {v vs} :
      A.Rel P x v → Spine P B (act f x) vs C y →
      Spine P (.fn A B act inj) f (v :: vs) C y

theorem Spine.sound {A : Code α a} {B : Code β b} {x : α} {y : β} {args}
    (s : Spine P A x args B y) (valid : A.Valid P) (r : A.Rel P x v) :
    B.Valid P ∧ ∃ w, ApArgs P v args w ∧ B.Rel P y w := by
  induction s generalizing v with
  | nil => exact ⟨valid, v, rfl, r⟩
  | cons hx _ ih =>
    obtain ⟨u, hu, ru⟩ := r.2 _ _ hx
    obtain ⟨ok, w, hw, rw⟩ := ih valid.2.2.1 ru
    exact ⟨ok, w, ⟨u, hu, hw⟩, rw⟩

/-- The usual call configuration with explicit reference type arguments. -/
def config (id : DefId) (ts : List Ty) (args : List Value) : Config :=
  .eval (.ref id ts) [] (args.map fun v => .appArg [v] (.var 0))

private theorem args_halt {args : List Value} (h : ApArgs P v args w) :
    Halts P (.ret v (args.map fun x => .appArg [x] (.var 0))) (.value w) := by
  induction args generalizing v with
  | nil =>
    change v = w at h
    subst w
    exact .done rfl
  | cons x xs ih =>
    obtain ⟨u, hu, tail⟩ := h
    have single : Halts P (.ret v [.appArg [x] (.var 0)]) (.value u) :=
      .next (c' := .eval (.var 0) [x] [.appFun v]) rfl
        (.next (c' := .ret x [.appFun v]) rfl (app_halts hu))
    change Halts P (Config.pushK (.ret v [.appArg [x] (.var 0)])
      (xs.map fun z => .appArg [z] (.var 0))) _
    exact (halts_pushK_iff ..).mpr (.inl ⟨_, halts_fin_iff.mp single, ih tail⟩)

theorem run_inst {id : DefId} {ts : List Ty} {args : List Value}
    (head : Ev P [] (.ref id ts) v) (apps : ApArgs P v args w) :
    ∃ fuel, (run P fuel (config id ts args)).1 = .value w := by
  apply (halts_iff_run P (config id ts args) (.value w)).mp
  change Halts P (Config.pushK (.eval (.ref id ts) [] [])
    (args.map fun z => .appArg [z] (.var 0))) _
  exact (halts_pushK_iff ..).mpr (.inl ⟨_, halts_fin_iff.mp head, args_halt apps⟩)

theorem unique_inst {id : DefId} {ts : List Ty} {args : List Value} {fuel : Nat}
    (h : ∃ n, (run P n (config id ts args)).1 = .value v)
    (h' : (run P fuel (config id ts args)).1 = .value w) : w = v := by
  cases ts with
  | nil => exact call_unique h h'
  | cons =>
    exact Res.value.inj ((halts_of_run P fuel _ (.value w) h').unique
      ((halts_iff_run P _ (.value v)).mpr h))

/-- Match the kernel's reference arity and the checker's diagnostics for
closed type arguments, including live type lookup and ADT arity. -/
def Inst (P : Program) (d : DefDecl) (ts : List Ty) : Prop :=
  ts.length = d.params ∧ Check.wfTyList P 0 "reference type argument" ts = []

theorem inst_nonempty (P : Program) (d : DefDecl) : ∃ ts, Inst P d ts := by
  refine ⟨List.replicate d.params .unit, List.length_replicate, ?_⟩
  generalize d.params = n
  induction n with
  | zero => rfl
  | succ n ih =>
    rw [List.replicate_succ]
    exact ih

/-- Trusted occurrence-specific claim. The replaying front end fixes this
family from the original declaration, including any admissibility invariant
on source values. A proof producer cannot choose the signature or the domain. -/
structure Claim (P : Program) (d : DefDecl) where
  Source : List Ty → Type
  signature : ∀ ts, Inst P d ts → Code (Source ts) (d.ty.subst ts)
  source : ∀ ts, Inst P d ts → Source ts

/-- Every admissible substitution requires a derivation for the exact
instantiated body. No correctness hypothesis for the recursive group. -/
structure Certificate (P : Program) (d : DefDecl) (q : Claim P d) where
  occurrence : String
  typed : HasType P [] [] d.body d.ty
  valid : ∀ ts h, (q.signature ts h).Valid P
  derive : ∀ ts h, Deriv P [] (d.body.substTy ts) (q.signature ts h) (q.source ts h)

variable {s : Snapshot} {d : DefDecl} {q : Claim s.toProgram d} {key id : String}
  {cert : Certificate s.toProgram d q}

/-- Proof terms are checked by the kernel. Replay also compares the occurrence
and the entire declaration at the independently chosen live object id. -/
def check (s : Snapshot) (key id : String) (d : DefDecl) (q : Claim s.toProgram d)
    (cert : Certificate s.toProgram d q) : Bool :=
  !key.isEmpty && decide (cert.occurrence = key) && decide (s.get? id = some (.defn d))

theorem check_of_live (live : s.get? id = some (.defn d)) (present : key.isEmpty = false)
    (same : cert.occurrence = key) : check s key id d q cert = true := by
  simp [check, live, present, same]

theorem check_lookup (ok : check s key id d q cert = true) :
    cert.occurrence = key ∧ s.get? id = some (.defn d) ∧ s.toProgram.def? id = some d := by
  simp only [check, Bool.and_eq_true, decide_eq_true_eq] at ok
  exact ⟨ok.1.2, ok.2, by simp [Snapshot.toProgram, ok.2]⟩

theorem reject_changed (changed : s.get? id ≠ some (.defn d)) :
    check s key id d q cert = false := by
  simp [check, changed]

/-- An accepted derivation evaluates through the live reference, for every
well-formed type substitution and every related application spine. Both the
machine value and the source value it represents are unambiguous. -/
theorem check_sound (ok : check s key id d q cert = true) (ts : List Ty)
    (h : Inst s.toProgram d ts) {B : Code β b} {y : β} {args : List Value}
    (spine : Spine s.toProgram (q.signature ts h) (q.source ts h) args B y) :
    HasType s.toProgram [] [] (.ref id ts) (d.ty.subst ts) ∧
    B.Valid s.toProgram ∧
    ∃ v, B.Rel s.toProgram y v ∧
      (∃ fuel, (run s.toProgram fuel (config id ts args)).1 = .value v) ∧
      (∀ fuel w, (run s.toProgram fuel (config id ts args)).1 = .value w → w = v) ∧
      (∀ z, B.Rel s.toProgram z v → z = y) := by
  obtain ⟨_, _, lookup⟩ := check_lookup ok
  have ref : Deriv s.toProgram [] (.ref id ts) (q.signature ts h) (q.source ts h) :=
    .ref lookup h.1 (cert.derive ts h)
  obtain ⟨f, hf, rf⟩ := ref.sound
  obtain ⟨valid, v, apps, rv⟩ := spine.sound (cert.valid ts h) rf
  have succeeds := run_inst hf apps
  exact ⟨.ref lookup h.1, valid, v, rv, succeeds, fun _ _ => unique_inst succeeds,
    fun _ hz => Code.faithful valid hz rv⟩

/-- Split the integer representation by sign. The invariant rules out
negative raw integers, which cannot be values of the source type. -/
theorem nat_image (P : Program) (i : Int) :
    (∃ n, Code.nat.Rel P n (.lit (.int i))) ↔ 0 ≤ i := by
  cases i with
  | ofNat n => exact ⟨fun _ => Int.natCast_nonneg n, fun _ => ⟨n, rfl⟩⟩
  | negSucc n =>
    constructor
    · rintro ⟨x, h⟩
      change Value.lit (.int (.negSucc n)) = .lit (.int (.ofNat x)) at h
      cases h
    · intro h
      omega

/-- First field of a two-field constructor. In particular the field may
itself return another closure. Evaluation performs the case and application. -/
theorem apply_field {t : TypeId} {ts : List Ty} {A : Code α a} {B : Code β b}
    {C : Code γ c} {act : F → α → β} {inj : Function.Injective act}
    {f : F} {x : α} {y : γ} {env e r}
    (he : Ev P env e v) (h : (Code.pair t ts 0 (.fn A B act inj) C).Rel P (f, y) v)
    (hr : Ev P env r w) (arg : A.Rel P x w) :
    ∃ u, Ev P env (.app (.case e [.var 1]) r) u ∧ B.Rel P (act f x) u := by
  obtain ⟨l, right, eq, hl, _⟩ := h.2
  subst v
  obtain ⟨u, hu, ru⟩ := hl.2 x w arg
  exact ⟨_, ev_app (ev_case (alt := .var 1) he rfl (ev_var rfl)) hr hu, ru⟩

/-- A callback carrier indexed by an arbitrary captured natural. Distinct
captures are distinguishable by applying the source function to zero. -/
def Code.adder : Code Nat (.arrow .int [] .int) :=
  .fn .nat .nat Nat.add (by
    intro m n h
    exact congrFun h 0)

theorem adder_total (P : Program) : Code.adder.Total P := by
  intro n
  refine ⟨.clo [natValue n] (.prim .intAdd [.var 2, .var 0]), ?_, ?_⟩
  · exact .clo (.cons (.lit (l := .int (.ofNat n))) .nil)
      (.prim (.cons (.var rfl) (.cons (.var rfl) .nil)))
  · intro x v hv
    change v = natValue x at hv
    subst v
    exact ⟨_, apv_clo (ev_nat_add (ev_var rfl) (ev_var rfl)), rfl⟩

/-- The generic forwarding expression captures its callback and returns a
function whose application runs the callback. -/
def forward (a b : Ty) : DefDecl :=
  ⟨0, .arrow (.arrow a [] b) [] (.arrow a [] b),
    .fn (.arrow a [] b) [] (.arrow a [] b)
      (.fn a [] b (.app (.var 2) (.var 0)))⟩

theorem forward_derive {A : Code α a} {B : Code β b}
    {act : F → α → β} {inj : Function.Injective act} (P : Program) :
    Deriv P [] (forward a b).body (.arrow (.fn A B act inj) (.arrow A B)) act := by
  have body : HasType P [a, .arrow a [] b, .arrow a [] b,
      .arrow (.arrow a [] b) [] (.arrow a [] b)] [] (.app (.var 2) (.var 0)) b :=
    .app (.var rfl) (.var rfl) (List.Subset.refl [])
  have outer : ValTy P (.clo [] (.fn a [] b (.app (.var 2) (.var 0))))
      (.arrow (.arrow a [] b) [] (.arrow a [] b)) :=
    .clo .nil (.fn body)
  refine .fn outer (fun f v hv => .fn (.clo (.cons (Code.typed hv) (.cons outer .nil)) body) ?_)
  intro x w hw
  exact .app (act := act) (inj := inj) (.var rfl hv) (.var rfl hw)

private def forwardClaim (P : Program) : Claim P (forward .int .int) where
  Source _ := Nat → Nat → Nat
  signature _ _ := .arrow .adder (.arrow .nat .nat)
  source _ _ := Nat.add

private def forwardCertificate (P : Program) (key : String) :
    Certificate P (forward .int .int) (forwardClaim P) where
  occurrence := key
  typed := .fn (.fn (.app (.var rfl) (.var rfl) (List.Subset.refl [])))
  valid _ _ := by
    have nv : Code.nat.Valid P := ⟨0⟩
    have nt : Code.nat.Total P := fun n => ⟨natValue n, rfl⟩
    exact ⟨⟨Nat.add⟩, ⟨⟨0⟩, nv, nv, nt⟩, ⟨⟨fun x => x⟩, nv, nv, nt⟩, adder_total P⟩
  derive _ _ := forward_derive P

/-- An inhabited use of the checker at a higher type. The first application
captures a callback. The second invokes it. For each capture this works with
every related implementation of the callback and every source argument. -/
theorem forward_run (live : s.get? id = some (.defn (forward .int .int))) (n x : Nat) :
    (∃ v, Code.adder.Rel s.toProgram n v) ∧
    ∀ v, Code.adder.Rel s.toProgram n v →
      (∃ fuel, (run s.toProgram fuel (callConfig id [v, natValue x])).1 = .value (natValue (n + x))) ∧
      ∀ fuel w, (run s.toProgram fuel (callConfig id [v, natValue x])).1 = .value w →
        w = natValue (n + x) := by
  refine ⟨adder_total s.toProgram n, fun v hv => ?_⟩
  have accepted := check_of_live (cert := forwardCertificate s.toProgram "forward")
    (key := "forward") live rfl rfl
  have path : Spine s.toProgram (Code.arrow .adder (.arrow .nat .nat))
      Nat.add [v, natValue x] .nat (n + x) :=
    .cons (x := n) hv (.cons (x := x) rfl .nil)
  obtain ⟨_, _, w, hw, succeeds, unique, _⟩ := check_sound accepted [] ⟨rfl, rfl⟩ path
  change w = natValue (n + x) at hw
  subst w
  exact ⟨succeeds, unique⟩

end Noema.Ingest.LogicalRelation
