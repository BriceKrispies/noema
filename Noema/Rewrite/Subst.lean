import Noema.Graph.Deps
/-!
# de Bruijn renaming: shifting and unshifting

The kernel machine works with environments and never substitutes, so the
kernel has no syntactic substitution.  Rewriting needs it: eliminating a
`let` whose variable is unused shifts the body's free variables down, and
turning a `case` of a known constructor into nested `let`s shifts the field
expressions up.

* `Ren` is a partial renaming of de Bruijn indices (`none` = "this variable
  must not occur").  `Ren.lift` goes under one binder, `Ren.drop` deletes the
  innermost variable, `Ren.addR` inserts a fresh innermost variable on the
  target side.
* `rename f c e` renames the variables of `e` at or above the cutoff `c` with
  `f` (relative to `c`); it is partial (`none`) when a variable that `f`
  deletes occurs, *or* when a `case` alternative mentions a variable that is
  not bound inside the alternative itself.

  The second restriction is forced by the kernel: alternative `k` of a `case`
  binds as many variables as the scrutinee's constructor has fields *at run
  time*, and that number is not part of the syntax (the machine is untyped and
  effect environments may answer requests with values of any shape).  A
  renaming that changes an index visible inside an alternative is therefore
  not even well defined without knowing that number, and rewriting through it
  is unsound for the untyped machine.  Alternatives whose free variables are
  all below the cutoff are left unchanged, which is correct for every arity.
* `shift c d` / `unshift c` are the usual operations.

Standard lemmas: `closed_rename` (terms closed below the cutoff are fixed),
`shift_zero`, `unshift_shift` (shifting up then down is the identity),
`rename_refs` (renaming never changes the referenced identities).  The binding
correctness lemma `rename_spec` (in `Noema.Rewrite.Rel`) relates `rename` to
the renaming relation used by the soundness proof.
-/
namespace Noema.Rewrite

/-- A partial renaming of de Bruijn indices. -/
abbrev Ren := Nat → Option Nat

namespace Ren

/-- Go under one binder (index 0 is mapped to itself). -/
def lift (r : Ren) : Ren := fun i => match i with
  | 0 => some 0
  | i + 1 => (r i).map (· + 1)

/-- Go under `n` binders. -/
def liftN : Nat → Ren → Ren
  | 0, r => r
  | n + 1, r => lift (liftN n r)

/-- The innermost source variable has no counterpart (it is deleted). -/
def drop (r : Ren) : Ren := fun i => match i with
  | 0 => none
  | i + 1 => r i

/-- The target has one more innermost variable (with no source counterpart). -/
def addR (r : Ren) : Ren := fun i => (r i).map (· + 1)

def addRN : Nat → Ren → Ren
  | 0, r => r
  | n + 1, r => addR (addRN n r)

theorem lift_some : lift some = some := by
  funext i; cases i <;> rfl

theorem liftN_some : ∀ n, liftN n some = some
  | 0 => rfl
  | n + 1 => by simp only [liftN, liftN_some n, lift_some]

theorem liftN_lt : ∀ (n : Nat) (r : Ren) (i : Nat), i < n → liftN n r i = some i
  | 0, _, _, h => absurd h (Nat.not_lt_zero _)
  | _ + 1, _, 0, _ => rfl
  | n + 1, r, i + 1, h => by
    show (liftN n r i).map (· + 1) = some (i + 1)
    rw [liftN_lt n r i (by omega)]; rfl

theorem liftN_ge : ∀ (n : Nat) (r : Ren) (i : Nat), liftN n r (i + n) = (r i).map (· + n)
  | 0, r, i => by show r i = (r i).map (· + 0); cases r i <;> rfl
  | n + 1, r, i => by
    show (liftN n r (i + n)).map (· + 1) = _
    rw [liftN_ge n r i]; cases r i <;> simp [Nat.add_assoc]

/-- `liftN` keeps an identity prefix an identity prefix. -/
theorem liftN_id_below {r : Ren} {k : Nat} (h : ∀ i, i < k → r i = some i) :
    ∀ (m i : Nat), i < k → liftN m r i = some i := by
  intro m i hi
  by_cases him : i < m
  · exact liftN_lt m r i him
  · obtain ⟨j, rfl⟩ : ∃ j, i = j + m := ⟨i - m, by omega⟩
    rw [liftN_ge, h j (by omega)]; rfl

theorem addRN_apply : ∀ (n : Nat) (r : Ren) (i : Nat), addRN n r i = (r i).map (· + n)
  | 0, r, i => by show r i = (r i).map (· + 0); cases r i <;> rfl
  | n + 1, r, i => by
    show (addRN n r i).map (· + 1) = _
    rw [addRN_apply n r i]; cases r i <;> simp [Nat.add_assoc]

end Ren

/-! ## Syntactic classes used by side conditions -/

/-- Value forms: evaluating them takes one machine step and has no effect. -/
def isValueForm : Expr → Bool
  | .var _ | .lit _ | .fn _ _ _ _ => true
  | _ => false

/-- Value forms whose evaluation can never fail or get stuck (a variable can
be unbound, so it is excluded). -/
def isTotalValue : Expr → Bool
  | .lit _ | .fn _ _ _ _ => true
  | _ => false

mutual
/-- Every variable of the expression has index `< k` (binders inside the
expression counted; `case` alternatives are counted as binding nothing, which
is conservative because their arity is not syntactic). -/
def closedAt (k : Nat) : Expr → Bool
  | .var i => decide (i < k)
  | .lit _ | .ref _ _ | .fail _ _ => true
  | .fn _ _ _ b => closedAt (k + 2) b
  | .app f a => closedAt k f && closedAt k a
  | .letE v b => closedAt k v && closedAt (k + 1) b
  | .con _ _ _ as => closedAtList k as
  | .case s alts => closedAt k s && closedAtList k alts
  | .prim _ as => closedAtList k as
  | .ite c t e => closedAt k c && closedAt k t && closedAt k e
  | .perform _ a => closedAt k a
def closedAtList (k : Nat) : List Expr → Bool
  | [] => true
  | e :: es => closedAt k e && closedAtList k es
end

/-! ## Renaming -/

mutual
/-- Rename the variables at or above cutoff `c` by `f` (indices relative to
`c`).  Partial: see the module documentation. -/
def rename (f : Ren) (c : Nat) : Expr → Option Expr
  | .var i => if i < c then some (.var i) else (f (i - c)).map fun j => .var (j + c)
  | .lit l => some (.lit l)
  | .fn d L t b => (rename f (c + 2) b).map (.fn d L t)
  | .app g a =>
    match rename f c g, rename f c a with
    | some g', some a' => some (.app g' a')
    | _, _ => none
  | .letE v b =>
    match rename f c v, rename f (c + 1) b with
    | some v', some b' => some (.letE v' b')
    | _, _ => none
  | .ref d ts => some (.ref d ts)
  | .con t ts k as => (renameList f c as).map (.con t ts k)
  | .case s alts =>
    match rename f c s with
    | some s' => if closedAtList c alts then some (.case s' alts) else none
    | none => none
  | .prim p as => (renameList f c as).map (.prim p)
  | .ite a b e =>
    match rename f c a, rename f c b, rename f c e with
    | some a', some b', some e' => some (.ite a' b' e')
    | _, _, _ => none
  | .perform op a => (rename f c a).map (.perform op)
  | .fail ty m => some (.fail ty m)
def renameList (f : Ren) (c : Nat) : List Expr → Option (List Expr)
  | [] => some []
  | e :: es =>
    match rename f c e, renameList f c es with
    | some e', some es' => some (e' :: es')
    | _, _ => none
end

def shiftF (d : Nat) : Ren := fun i => some (i + d)

def unshiftF : Ren := fun i => match i with
  | 0 => none
  | i + 1 => some i

/-- Shift the variables at or above `c` up by `d`. -/
def shift (c d : Nat) (e : Expr) : Option Expr :=
  if d = 0 then some e else rename (shiftF d) c e

/-- Remove variable `c` (which must not occur) and shift the variables above
it down by one. -/
def unshift (c : Nat) (e : Expr) : Option Expr := rename unshiftF c e

theorem shiftF_eq (d : Nat) : shiftF d = Ren.addRN d some := by
  funext i; rw [Ren.addRN_apply]; rfl

theorem unshiftF_eq : unshiftF = Ren.drop some := by
  funext i; cases i <;> rfl

theorem liftN_apply (c : Nat) (f : Ren) (i : Nat) :
    Ren.liftN c f i = if i < c then some i else (f (i - c)).map (· + c) := by
  split
  · exact Ren.liftN_lt c f i (by assumption)
  · obtain ⟨j, rfl⟩ : ∃ j, i = j + c := ⟨i - c, by omega⟩
    rw [Ren.liftN_ge]; simp

/-! ## Standard lemmas -/

theorem shift_zero (c : Nat) (e : Expr) : shift c 0 e = some e := by simp [shift]

mutual
/-- Terms whose variables are all below the cutoff are not changed by renaming. -/
theorem closed_rename (f : Ren) : ∀ (c : Nat) (e : Expr), closedAt c e = true → rename f c e = some e
  | c, .var i, h => by simp [closedAt] at h; simp [rename, h]
  | _, .lit _, _ | _, .ref _ _, _ | _, .fail _ _, _ => rfl
  | c, .fn d L t b, h => by
    simp only [closedAt] at h; simp [rename, closed_rename f (c + 2) b h]
  | c, .app g a, h => by
    simp only [closedAt, Bool.and_eq_true] at h
    simp [rename, closed_rename f c g h.1, closed_rename f c a h.2]
  | c, .letE v b, h => by
    simp only [closedAt, Bool.and_eq_true] at h
    simp [rename, closed_rename f c v h.1, closed_rename f (c + 1) b h.2]
  | c, .con t ts k as, h => by
    simp only [closedAt] at h; simp [rename, closed_renameList f c as h]
  | c, .case s alts, h => by
    simp only [closedAt, Bool.and_eq_true] at h
    simp [rename, closed_rename f c s h.1, h.2]
  | c, .prim p as, h => by
    simp only [closedAt] at h; simp [rename, closed_renameList f c as h]
  | c, .ite a b e, h => by
    simp only [closedAt, Bool.and_eq_true] at h
    simp [rename, closed_rename f c a h.1.1, closed_rename f c b h.1.2, closed_rename f c e h.2]
  | c, .perform op a, h => by
    simp only [closedAt] at h; simp [rename, closed_rename f c a h]
theorem closed_renameList (f : Ren) : ∀ (c : Nat) (es : List Expr),
    closedAtList c es = true → renameList f c es = some es
  | _, [], _ => rfl
  | c, e :: es, h => by
    simp only [closedAtList, Bool.and_eq_true] at h
    simp [renameList, closed_rename f c e h.1, closed_renameList f c es h.2]
end

mutual
/-- Shifting up by one and then removing the cutoff variable is the identity. -/
theorem unshift_rename_shift : ∀ (c : Nat) (e e' : Expr),
    rename (shiftF 1) c e = some e' → rename unshiftF c e' = some e
  | c, .var i, e', h => by
    simp only [rename] at h
    by_cases hi : i < c
    · simp [hi] at h; subst h; simp [rename, hi]
    · simp [hi, shiftF] at h; subst h
      have h1 : ¬ (i - c + 1 + c < c) := by omega
      have h2 : i - c + 1 + c - c = (i - c) + 1 := by omega
      simp only [rename, h1, ite_false, h2, unshiftF, Option.map_some]
      congr 2; omega
  | _, .lit _, e', h | _, .ref _ _, e', h | _, .fail _ _, e', h => by
    simp [rename] at h; subst h; rfl
  | c, .fn d L t b, e', h => by
    simp only [rename] at h
    cases hb : rename (shiftF 1) (c + 2) b with
    | none => simp [hb] at h
    | some b' =>
      simp [hb] at h; subst h
      simp [rename, unshift_rename_shift (c + 2) b b' hb]
  | c, .app g a, e', h => by
    simp only [rename] at h
    cases hg : rename (shiftF 1) c g <;> cases ha : rename (shiftF 1) c a <;> simp [hg, ha] at h
    subst h; simp [rename, unshift_rename_shift c g _ hg, unshift_rename_shift c a _ ha]
  | c, .letE v b, e', h => by
    simp only [rename] at h
    cases hv : rename (shiftF 1) c v <;> cases hb : rename (shiftF 1) (c + 1) b <;> simp [hv, hb] at h
    subst h; simp [rename, unshift_rename_shift c v _ hv, unshift_rename_shift (c + 1) b _ hb]
  | c, .con t ts k as, e', h => by
    simp only [rename] at h
    cases has : renameList (shiftF 1) c as with
    | none => simp [has] at h
    | some as' => simp [has] at h; subst h; simp [rename, unshift_renameList_shift c as as' has]
  | c, .case s alts, e', h => by
    simp only [rename] at h
    cases hs : rename (shiftF 1) c s with
    | none => simp [hs] at h
    | some s' =>
      simp only [hs] at h
      by_cases hc : closedAtList c alts = true
      · simp [hc] at h; subst h; simp [rename, unshift_rename_shift c s s' hs, hc]
      · simp [hc] at h
  | c, .prim p as, e', h => by
    simp only [rename] at h
    cases has : renameList (shiftF 1) c as with
    | none => simp [has] at h
    | some as' => simp [has] at h; subst h; simp [rename, unshift_renameList_shift c as as' has]
  | c, .ite a b e, e', h => by
    simp only [rename] at h
    cases ha : rename (shiftF 1) c a <;> cases hb : rename (shiftF 1) c b <;>
      cases he : rename (shiftF 1) c e <;> simp [ha, hb, he] at h
    subst h
    simp [rename, unshift_rename_shift c a _ ha, unshift_rename_shift c b _ hb,
      unshift_rename_shift c e _ he]
  | c, .perform op a, e', h => by
    simp only [rename] at h
    cases ha : rename (shiftF 1) c a with
    | none => simp [ha] at h
    | some a' => simp [ha] at h; subst h; simp [rename, unshift_rename_shift c a a' ha]
theorem unshift_renameList_shift : ∀ (c : Nat) (es es' : List Expr),
    renameList (shiftF 1) c es = some es' → renameList unshiftF c es' = some es
  | _, [], es', h => by simp [renameList] at h; subst h; rfl
  | c, e :: es, es', h => by
    simp only [renameList] at h
    cases he : rename (shiftF 1) c e <;> cases hes : renameList (shiftF 1) c es <;> simp [he, hes] at h
    subst h
    simp [renameList, unshift_rename_shift c e _ he, unshift_renameList_shift c es _ hes]
end

theorem unshift_shift {c : Nat} {e e' : Expr} (h : shift c 1 e = some e') : unshift c e' = some e :=
  unshift_rename_shift c e e' (by simpa [shift] using h)

mutual
/-- Renaming never changes the identities (definitions, types, effects) an
expression references. -/
theorem rename_refs : ∀ (f : Ren) (c : Nat) (e e' : Expr), rename f c e = some e' → e'.refs = e.refs
  | f, c, .var i, e', h => by
    simp only [rename] at h
    split at h
    · simp at h; subst h; rfl
    · cases hf : f (i - c) <;> simp [hf] at h; subst h; rfl
  | _, _, .lit _, e', h | _, _, .ref _ _, e', h | _, _, .fail _ _, e', h => by
    simp [rename] at h; subst h; rfl
  | f, c, .fn d L t b, e', h => by
    simp only [rename] at h
    cases hb : rename f (c + 2) b with
    | none => simp [hb] at h
    | some b' => simp [hb] at h; subst h; simp [Expr.refs, rename_refs f (c + 2) b b' hb]
  | f, c, .app g a, e', h => by
    simp only [rename] at h
    cases hg : rename f c g <;> cases ha : rename f c a <;> simp [hg, ha] at h
    subst h; simp [Expr.refs, rename_refs f c g _ hg, rename_refs f c a _ ha]
  | f, c, .letE v b, e', h => by
    simp only [rename] at h
    cases hv : rename f c v <;> cases hb : rename f (c + 1) b <;> simp [hv, hb] at h
    subst h; simp [Expr.refs, rename_refs f c v _ hv, rename_refs f (c + 1) b _ hb]
  | f, c, .con t ts k as, e', h => by
    simp only [rename] at h
    cases has : renameList f c as with
    | none => simp [has] at h
    | some as' => simp [has] at h; subst h; simp [Expr.refs, renameList_refs f c as as' has]
  | f, c, .case s alts, e', h => by
    simp only [rename] at h
    cases hs : rename f c s with
    | none => simp [hs] at h
    | some s' =>
      simp only [hs] at h
      split at h
      · simp at h; subst h; simp [Expr.refs, rename_refs f c s s' hs]
      · simp at h
  | f, c, .prim p as, e', h => by
    simp only [rename] at h
    cases has : renameList f c as with
    | none => simp [has] at h
    | some as' => simp [has] at h; subst h; simp [Expr.refs, renameList_refs f c as as' has]
  | f, c, .ite a b e, e', h => by
    simp only [rename] at h
    cases ha : rename f c a <;> cases hb : rename f c b <;> cases he : rename f c e <;>
      simp [ha, hb, he] at h
    subst h
    simp [Expr.refs, rename_refs f c a _ ha, rename_refs f c b _ hb, rename_refs f c e _ he]
  | f, c, .perform op a, e', h => by
    simp only [rename] at h
    cases ha : rename f c a with
    | none => simp [ha] at h
    | some a' => simp [ha] at h; subst h; simp [Expr.refs, rename_refs f c a a' ha]
theorem renameList_refs : ∀ (f : Ren) (c : Nat) (es es' : List Expr),
    renameList f c es = some es' → Expr.refsList es' = Expr.refsList es
  | _, _, [], es', h => by simp [renameList] at h; subst h; rfl
  | f, c, e :: es, es', h => by
    simp only [renameList] at h
    cases he : rename f c e <;> cases hes : renameList f c es <;> simp [he, hes] at h
    subst h; simp [Expr.refsList, rename_refs f c e _ he, renameList_refs f c es _ hes]
end

end Noema.Rewrite
