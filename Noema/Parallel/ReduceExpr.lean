import Noema.Parallel.Reduce
import Noema.Parallel.BigStep
/-!
# The reference definition of `reduce` and its correctness (WG-6306)

`reduceFn t` is `reduce` as a kernel expression: a curried function of the array `a`, the combining
function `f` and the value `z` for the empty array.  It is `Noema.Parallel.treeRange` written as a
recursion on index ranges.  The two recursive calls are the function part and the argument of one
application `f (go lo h) (go (lo + h) (n - h))`, which the reference machine evaluates as
independent parts (`Noema.Parallel.pstep_halts`: any schedule of them gives the same result), and
the cost semantics gives the balanced tree's work and span (`Noema.Cost.Examples`).

`reduceFn_eval` proves that the reference machine computes `treeFold`: for a combining function
given by a closure `fv` that implements the curried function `op` on a domain `dom` of values closed
under `op`, `reduceFn` applied to an array of elements of `dom` and to `z ∈ dom` halts with
`treeFold op z`.  Together with `Noema.Parallel.parReduce_eq`, **a reduction on any number of threads
that evaluates the same tree has the reference machine's result, bit for bit.**
-/
namespace Noema.Parallel
open Noema

/-- The body of the recursion on `(lo, n)`: environment `[n, self, lo, go, z, _, f, _, a, _]`. -/
def goBody2 (t : Ty) : Expr :=
  .ite (.prim .intLe [.var 0, .lit (.int 0)]) (.var 4)
    (.ite (.prim .intEq [.var 0, .lit (.int 1)])
      (.prim (.arrGet t) [.var 8, .var 2])
      (.letE (.prim .intDiv [.var 0, .lit (.int 2)])
        (.app
          (.app (.var 7) (.app (.app (.var 4) (.var 3)) (.var 0)))
          (.app (.app (.var 4) (.prim .intAdd [.var 3, .var 0])) (.prim .intSub [.var 1, .var 0])))))

/-- The curried recursion `go lo n`, as a function expression. -/
def goOuter (t : Ty) : Expr :=
  .fn .int [] (.arrow .int [] t) (.fn .int [] t (goBody2 t))

/-- The body of `reduce` once the array, the function and `z` are bound:
environment `[z, _, f, _, a, _]`. -/
def reduceBody (t : Ty) : Expr :=
  .app (.app (goOuter t) (.lit (.int 0))) (.prim (.arrLen t) [.var 4])

/-- **`reduce`**: `fn a => fn f => fn z => go 0 (length a)`. -/
def reduceFn (t : Ty) : Expr :=
  let ft : Ty := .arrow t [] (.arrow t [] t)
  .fn (.array t) [] (.arrow ft [] (.arrow t [] t))
    (.fn ft [] (.arrow t [] t) (.fn t [] t (reduceBody t)))

/-- `reduce a f z` for the array, function and value in the environment `[a, f, z]`. -/
def reduceEntry (t : Ty) : Expr := .app (.app (.app (reduceFn t) (.var 0)) (.var 1)) (.var 2)

/-! ## Primitive facts -/

theorem pf_lit2 {p : Prim} {l1 l2 l : Lit} (hp : p.arrOp? = none) (he : p.eval [l1, l2] = .ok l) :
    primFinish p [.lit l1, .lit l2] [] = .next (.ret (.lit l) []) := by
  simp [primFinish, hp, Value.asLit, he]

theorem pf_intLe (a b : Int) :
    primFinish .intLe [.lit (.int a), .lit (.int b)] [] = .next (.ret (.lit (.bool (decide (a ≤ b)))) []) :=
  pf_lit2 rfl (by simp [Prim.eval, litBin, Lit.getInt, Except.map])

theorem pf_intEq (a b : Int) :
    primFinish .intEq [.lit (.int a), .lit (.int b)] [] = .next (.ret (.lit (.bool (decide (a = b)))) []) :=
  pf_lit2 rfl (by simp [Prim.eval, litBin, Lit.getInt, Except.map])

theorem pf_intAdd (a b : Int) :
    primFinish .intAdd [.lit (.int a), .lit (.int b)] [] = .next (.ret (.lit (.int (a + b))) []) :=
  pf_lit2 rfl (by simp [Prim.eval, litBin, Lit.getInt, Except.map])

theorem pf_intSub (a b : Int) :
    primFinish .intSub [.lit (.int a), .lit (.int b)] [] = .next (.ret (.lit (.int (a - b))) []) :=
  pf_lit2 rfl (by simp [Prim.eval, litBin, Lit.getInt, Except.map])

theorem pf_intDiv (a b : Int) (h : b ≠ 0) :
    primFinish .intDiv [.lit (.int a), .lit (.int b)] [] = .next (.ret (.lit (.int (a / b))) []) :=
  pf_lit2 rfl (by simp [Prim.eval, litBin, Lit.getInt, Except.map, h])

theorem pf_arrGet (t : Ty) (vs : Array Value) (i : Nat) (h : i < vs.size) :
    primFinish (.arrGet t) [.arr vs, .lit (.int i)] [] = .next (.ret vs[i] []) := by
  simp [primFinish, Prim.arrOp?, arrStep, ValOps.asInt, Value.ops, Value.asLit, Value.asArr, Lit.getInt, ArrAct.toStep, h]

theorem pf_arrLen (t : Ty) (vs : Array Value) :
    primFinish (.arrLen t) [.arr vs] [] = .next (.ret (.lit (.int vs.size)) []) := by
  simp [primFinish, Prim.arrOp?, arrStep, Value.ops, Value.asArr, ArrAct.toStep]

/-! ## Correctness of the reference definition -/

/-- The closure of the recursion, with the environment of `reduceBody`. -/
def goClo (t : Ty) (cenv : List Value) : Value := .clo cenv (.fn .int [] t (goBody2 t))

/-- The recursion at the start index `lo`. -/
def goInner (t : Ty) (cenv : List Value) (lo : Nat) : Value :=
  .clo (.lit (.int lo) :: goClo t cenv :: cenv) (goBody2 t)

/-- A recursive call `go x y` from inside the recursion. -/
theorem ev_call {P : Program} {t : Ty} {cenv env : List Value} {X Y : Expr} {lo n : Nat} {r : Value}
    (hg : env[4]? = some (goClo t cenv)) (hX : Ev P env X (.lit (.int lo))) (hY : Ev P env Y (.lit (.int n)))
    (hr : Ev P (.lit (.int n) :: goInner t cenv lo :: .lit (.int lo) :: goClo t cenv :: cenv) (goBody2 t) r) :
    Ev P env (.app (.app (.var 4) X) Y) r := by
  refine ev_app (fv := goInner t cenv lo) (av := .lit (.int n)) ?_ hY hr
  exact ev_app (ev_var hg) hX (apv_clo ev_fn)

/-- A combining function: the closure `fv` implements `op` on `dom`, curried. -/
structure CombOp (P : Program) (fv : Value) (op : Value → Value → Value) (dom : Value → Prop) : Prop where
  closed : ∀ x y, dom x → dom y → dom (op x y)
  curried : ∀ x, dom x → ∃ c1, ApV P fv x c1 ∧ ∀ y, dom y → ApV P c1 y (op x y)

theorem treeRange_dom {op : Value → Value → Value} {dom : Value → Prop} {z : Value} {vs : Array Value}
    (hz : dom z) (hvs : ∀ x ∈ vs, dom x) (hop : ∀ x y, dom x → dom y → dom (op x y)) :
    ∀ n lo, dom (treeRange op z vs lo n) := by
  intro n
  induction n using Nat.strongRecOn with
  | _ n ih =>
    intro lo
    by_cases h : 2 ≤ n
    · rw [treeRange_step op z vs lo n h]
      exact hop _ _ (ih _ (by omega) _) (ih _ (by omega) _)
    · by_cases h0 : n = 0
      · subst h0; rw [treeRange_zero]; exact hz
      · have : n = 1 := by omega
        subst this; rw [treeRange_one]
        by_cases hl : lo < vs.size
        · simp [Array.getD, hl]; exact hvs _ (Array.getElem_mem hl)
        · simp [Array.getD, hl]; exact hz

/-- **The recursion computes the reduction tree.** -/
theorem go_sound {P : Program} {t : Ty} {fv z : Value} {op : Value → Value → Value}
    {dom : Value → Prop} (hop : CombOp P fv op dom) {vs : Array Value}
    (hz : dom z) (hvs : ∀ x ∈ vs, dom x) (c1 c2 sA : Value) (rest : List Value) :
    let cenv : List Value := z :: c2 :: fv :: c1 :: .arr vs :: sA :: rest
    ∀ n lo, lo + n ≤ vs.size →
      Ev P (.lit (.int n) :: goInner t cenv lo :: .lit (.int lo) :: goClo t cenv :: cenv) (goBody2 t)
        (treeRange op z vs lo n) := by
  intro cenv n
  induction n using Nat.strongRecOn with
  | _ n ih =>
    intro lo hlo
    unfold goBody2
    by_cases h0 : n = 0
    · subst h0
      refine ev_ite (b := true) (ev_prim2 (ev_var rfl) ev_lit (by simpa using pf_intLe (0 : Nat) 0)) ?_
      rw [treeRange_zero]
      exact ev_var rfl
    · have hn0 : (n : Int) ≠ 0 := by omega
      by_cases h1 : n = 1
      · subst h1
        refine ev_ite (b := false) (ev_prim2 (ev_var rfl) ev_lit (by simpa using pf_intLe (1 : Nat) 0)) ?_
        refine ev_ite (b := true) (ev_prim2 (ev_var rfl) ev_lit (by simpa using pf_intEq (1 : Nat) 1)) ?_
        have hlt : lo < vs.size := by omega
        rw [treeRange_one]
        have : vs.getD lo z = vs[lo] := by simp [Array.getD, hlt]
        rw [this]
        exact ev_prim2 (ev_var rfl) (ev_var rfl) (pf_arrGet t vs lo hlt)
      · have h2 : 2 ≤ n := by omega
        refine ev_ite (b := false) (ev_prim2 (ev_var rfl) ev_lit ?_) ?_
        · have := pf_intLe (n : Int) 0
          have e : decide ((n : Int) ≤ 0) = false := by simp; omega
          rwa [e] at this
        refine ev_ite (b := false) (ev_prim2 (ev_var rfl) ev_lit ?_) ?_
        · have := pf_intEq (n : Int) 1
          have e : decide ((n : Int) = 1) = false := by simp; omega
          rwa [e] at this
        have hdiv : ((n : Int) / 2) = ((n / 2 : Nat) : Int) := by omega
        refine ev_let (x := .lit (.int ((n / 2 : Nat) : Int)))
          (ev_prim2 (ev_var rfl) ev_lit (by rw [← hdiv]; exact pf_intDiv n 2 (by omega))) ?_
        have hdom := treeRange_dom hz hvs hop.closed
        obtain ⟨c1', hc1, hc2⟩ := hop.curried (treeRange op z vs lo (n / 2)) (hdom _ _)
        rw [treeRange_step op z vs lo n h2]
        have hL : Ev P (.lit (.int ((n / 2 : Nat) : Int)) :: .lit (.int n) :: goInner t cenv lo :: .lit (.int lo) ::
            goClo t cenv :: cenv) (.app (.app (.var 4) (.var 3)) (.var 0)) (treeRange op z vs lo (n / 2)) :=
          ev_call rfl (ev_var rfl) (ev_var rfl) (ih (n / 2) (by omega) lo (by omega))
        have hR : Ev P (.lit (.int ((n / 2 : Nat) : Int)) :: .lit (.int n) :: goInner t cenv lo :: .lit (.int lo) ::
            goClo t cenv :: cenv) (.app (.app (.var 4) (.prim .intAdd [.var 3, .var 0])) (.prim .intSub [.var 1, .var 0]))
            (treeRange op z vs (lo + n / 2) (n - n / 2)) := by
          refine ev_call (lo := lo + n / 2) (n := n - n / 2) rfl ?_ ?_
            (ih (n - n / 2) (by omega) (lo + n / 2) (by omega))
          · have := ev_prim2 (P := P) (env := .lit (.int ((n / 2 : Nat) : Int)) :: .lit (.int n) :: goInner t cenv lo ::
              .lit (.int lo) :: goClo t cenv :: cenv) (p := .intAdd) (a := .var 3) (b := .var 0)
              (x := .lit (.int lo)) (y := .lit (.int ((n / 2 : Nat) : Int))) (ev_var rfl) (ev_var rfl)
              (v := .lit (.int ((lo + n / 2 : Nat) : Int))) (by simpa using pf_intAdd lo ((n / 2 : Nat) : Int))
            exact this
          · have := ev_prim2 (P := P) (env := .lit (.int ((n / 2 : Nat) : Int)) :: .lit (.int n) :: goInner t cenv lo ::
              .lit (.int lo) :: goClo t cenv :: cenv) (p := .intSub) (a := .var 1) (b := .var 0)
              (x := .lit (.int n)) (y := .lit (.int ((n / 2 : Nat) : Int))) (ev_var rfl) (ev_var rfl)
              (v := .lit (.int ((n - n / 2 : Nat) : Int))) (by
                have := pf_intSub (n : Int) ((n / 2 : Nat) : Int)
                have e : (n : Int) - ((n / 2 : Nat) : Int) = ((n - n / 2 : Nat) : Int) := by omega
                rw [e] at this; exact this)
            exact this
        refine ev_app (fv := c1') (av := treeRange op z vs (lo + n / 2) (n - n / 2)) ?_ hR (hc2 _ (hdom _ _))
        exact ev_app (ev_var rfl) hL hc1

/-- The body of `reduce`, in its environment, computes the reduction tree. -/
theorem reduceBody_eval {P : Program} {t : Ty} {fv z : Value} {op : Value → Value → Value}
    {dom : Value → Prop} (hop : CombOp P fv op dom) (vs : Array Value)
    (hz : dom z) (hvs : ∀ x ∈ vs, dom x) (c1 c2 sA : Value) (rest : List Value) :
    Ev P (z :: c2 :: fv :: c1 :: .arr vs :: sA :: rest) (reduceBody t) (treeFold op z vs) := by
  have hg := go_sound (t := t) hop hz hvs c1 c2 sA rest vs.size 0 (by omega)
  refine ev_app (fv := goInner t (z :: c2 :: fv :: c1 :: .arr vs :: sA :: rest) 0)
    (av := .lit (.int vs.size)) ?_ (ev_prim1 (ev_var rfl) (pf_arrLen t vs)) (apv_clo hg)
  exact ev_app ev_fn ev_lit (apv_clo ev_fn)

/-- **The reference machine computes the reduction tree.**  `reduceFn t` applied to the array `vs`,
to a function that implements `op` on `dom` and to `z`, halts with `treeFold op z vs`. -/
theorem reduceFn_eval {P : Program} {t : Ty} {fv z : Value} {op : Value → Value → Value}
    {dom : Value → Prop} (hop : CombOp P fv op dom) (vs : Array Value)
    (hz : dom z) (hvs : ∀ x ∈ vs, dom x) :
    Ev P [.arr vs, fv, z] (reduceEntry t) (treeFold op z vs) := by
  -- the three closures made by the three applications
  let env0 : List Value := [.arr vs, fv, z]
  let ft : Ty := .arrow t [] (.arrow t [] t)
  let B2 : Expr := .fn t [] t (reduceBody t)
  let B1 : Expr := .fn ft [] (.arrow t [] t) B2
  let c0 : Value := .clo env0 B1
  let c1 : Value := .clo (.arr vs :: c0 :: env0) B2
  let c2 : Value := .clo (fv :: c1 :: .arr vs :: c0 :: env0) (reduceBody t)
  have hB := reduceBody_eval (t := t) hop vs hz hvs c1 c2 c0 env0
  refine ev_app (fv := c2) (av := z) ?_ (ev_var rfl) (apv_clo hB)
  refine ev_app (fv := c1) (av := fv) ?_ (ev_var rfl) (apv_clo ev_fn)
  exact ev_app (fv := c0) (av := .arr vs) ev_fn (ev_var rfl) (apv_clo ev_fn)

/-! ## Floating-point reductions -/

/-- The combining closure of a floating-point operation: `fn x => fn y => x ⊕ y`. -/
def fbinClosure (o : FloatOp) (w : FloatWidth) : Value :=
  .clo [] (.fn w.ty [] w.ty (.prim (.fBin o w) [.var 2, .var 0]))

/-- The values the closure works on: float literals of the width. -/
def FloatDom (w : FloatWidth) (v : Value) : Prop := ∃ l n, v = .lit l ∧ w.get l = some n

/-- What the closure computes on those values. -/
def fOp (o : FloatOp) (w : FloatWidth) : Value → Value → Value
  | .lit lx, .lit ly =>
    match w.get lx, w.get ly with
    | some a, some b => .lit (w.lit (w.binop o a b))
    | _, _ => .lit .unit
  | _, _ => .lit .unit

theorem fbinClosure_comb (P : Program) (o : FloatOp) (w : FloatWidth) :
    CombOp P (fbinClosure o w) (fOp o w) (FloatDom w) where
  closed := by
    rintro x y ⟨lx, a, rfl, hx⟩ ⟨ly, b, rfl, hy⟩
    refine ⟨w.lit (w.binop o a b), (w.get (w.lit (w.binop o a b))).getD 0, ?_, ?_⟩
    · simp [fOp, hx, hy]
    · cases w <;> simp [FloatWidth.get, FloatWidth.lit]
  curried := by
    rintro x ⟨lx, a, rfl, hx⟩
    refine ⟨.clo [.lit lx, fbinClosure o w] (.prim (.fBin o w) [.var 2, .var 0]), apv_clo ev_fn, ?_⟩
    rintro y ⟨ly, b, rfl, hy⟩
    have hv : fOp o w (.lit lx) (.lit ly) = .lit (w.lit (w.binop o a b)) := by simp [fOp, hx, hy]
    rw [hv]
    refine apv_clo (ev_prim2 (ev_var rfl) (ev_var rfl) ?_)
    exact pf_lit2 rfl (by simp [Prim.eval, litBin, hx, hy, Except.map])

/-- **A floating-point reduction on the reference machine is the fixed tree.**  `reduce` with
`fbinClosure o w` over an array of `w`-floats with the empty value `z`. -/
theorem reduceFn_float_eval (P : Program) (o : FloatOp) (w : FloatWidth) (vs : Array Value) (z : Value)
    (hz : FloatDom w z) (hvs : ∀ x ∈ vs, FloatDom w x) :
    Ev P [.arr vs, fbinClosure o w, z] (reduceEntry w.ty) (treeFold (fOp o w) z vs) :=
  reduceFn_eval (fbinClosure_comb P o w) vs hz hvs

end Noema.Parallel
