import Noema.Core.Syntax
/-!
# Arrays: the machine's array primitives, once for every value representation

`Ty.array τ` (WG-6253) is the type of immutable arrays of `τ`.  Its values are
held as a Lean `Array`, so `get`, `set`, `push` and `length` are `O(1)`, and `set`
and `push` update the array *in place* when it is not shared (Lean's
reference-counted runtime makes a uniquely referenced `Array` mutable).  The
semantics is still pure: `Array.set` is a function, and in-place update is only how
the runtime computes that function's value when nobody else can observe the old
array.  No proof mentions sharing.

The operations (`ArrOp`) are defined here once, generically over a value
representation `ValOps V` (`arrStep`): the kernel machine (`Noema.Core.Machine`)
and the IR machine (`Noema.Compile.IR`) instantiate it with their own values, and
`arrStep_rel` shows that *any* relation between two representations that respects
literals and arrays is preserved, which is how every simulation proof handles the
array primitives at once.

* `make n x` — `n` copies of `x`; a negative `n` is a structured failure.
* `len a`, `get a i`, `set a i x`, `push a x`.
* `slice a off len` — the `len` elements from `off`.
* `fold a init f` — `f (… (f init a[0]) …) a[n-1]`, left to right.
* `map a f` — `#[f a[0], …, f a[n-1]]`, left to right.
* An index outside the array is the structured failure `arrOob`.

`fold` and `map` apply a function value, which only the machine can do: `arrStep`
answers `call1 f x done` / `call2 f a b done` ("apply `f`, then resume the
primitive `p.arrK` with the earlier arguments `done` and the result"), and the
machine pushes ordinary frames for it.  The resumption points `foldK a f i acc`
and `mapK a f i out y` are themselves total primitives: continue a fold from index
`i`, or push `y` onto `out` and continue a map from index `i`.  `f` is pure (its
type has no latent effects), so typing needs no effect side condition.
-/
namespace Noema

/-- Pointwise relation between two lists. -/
inductive Forall2 (R : α → β → Prop) : List α → List β → Prop
  | nil : Forall2 R [] []
  | cons : R a b → Forall2 R as bs → Forall2 R (a :: as) (b :: bs)

theorem forall2_append {R : α → β → Prop} : ∀ {a : List α} {b : List β} {c : List α} {d : List β},
    Forall2 R a b → Forall2 R c d → Forall2 R (a ++ c) (b ++ d)
  | _, _, _, _, .nil, h => h
  | _, _, _, _, .cons h1 h2, h => .cons h1 (forall2_append h2 h)

theorem forall2_length {R : α → β → Prop} : ∀ {a : List α} {b : List β}, Forall2 R a b → a.length = b.length
  | _, _, .nil => rfl
  | _, _, .cons _ h => by simp [forall2_length h]

theorem forall2_getElem {R : α → β → Prop} : ∀ {a : List α} {b : List β} (h : Forall2 R a b) (i : Nat)
    (hi : i < a.length), R a[i] (b[i]'(by rw [← forall2_length h]; exact hi))
  | _, _, .nil, _, hi => by simp at hi
  | _, _, .cons hab _, 0, _ => hab
  | _, _, .cons _ h, i + 1, hi => forall2_getElem h i (by simp at hi; omega)

theorem forall2_set {R : α → β → Prop} {x : α} {y : β} (hxy : R x y) : ∀ {a : List α} {b : List β} (i : Nat),
    Forall2 R a b → Forall2 R (a.set i x) (b.set i y)
  | _, _, _, .nil => .nil
  | _, _, 0, .cons _ h => .cons hxy h
  | _, _, i + 1, .cons h1 h => .cons h1 (forall2_set hxy i h)

theorem forall2_drop {R : α → β → Prop} : ∀ {a : List α} {b : List β} (i : Nat),
    Forall2 R a b → Forall2 R (a.drop i) (b.drop i)
  | _, _, 0, h => h
  | _, _, _ + 1, .nil => .nil
  | _, _, i + 1, .cons _ h => forall2_drop i h

theorem forall2_take {R : α → β → Prop} : ∀ {a : List α} {b : List β} (i : Nat),
    Forall2 R a b → Forall2 R (a.take i) (b.take i)
  | _, _, 0, _ => .nil
  | _, _, _ + 1, .nil => .nil
  | _, _, i + 1, .cons h1 h => .cons h1 (forall2_take i h)

theorem forall2_replicate {R : α → β → Prop} {x : α} {y : β} (hxy : R x y) :
    ∀ n, Forall2 R (List.replicate n x) (List.replicate n y)
  | 0 => .nil
  | n + 1 => .cons hxy (forall2_replicate hxy n)

/-- Two optional values, both absent or both present and related. -/
inductive OptRel (R : α → β → Prop) : Option α → Option β → Prop
  | none : OptRel R none none
  | some : R a b → OptRel R (some a) (some b)

/-- What the machine needs to know about its values to run array primitives. -/
structure ValOps (V : Type) where
  lit : Lit → V
  asLit : V → Option Lit
  arr : Array V → V
  asArr : V → Option (Array V)

def ValOps.asInt (I : ValOps V) (v : V) : Option Int := (I.asLit v).bind Lit.getInt

/-- What an array primitive asks the machine to do next. -/
inductive ArrAct (V : Type) where
  | ret (v : V)
  | fail (msg : String)
  | stuck (why : String)
  /-- Apply `f` to `x`, then resume primitive `p.arrK` with earlier arguments `done`
  (reversed, as in `Frame.primArgs`) and the result as its last argument. -/
  | call1 (f x : V) (done : List V)
  /-- Apply `f` to `a` and the result to `b`, then resume as for `call1`. -/
  | call2 (f a b : V) (done : List V)

def arrOob : String := "array: out of bounds"
def arrNegLen : String := "array: negative length"

/-- **The array primitives**, for any value representation. -/
def arrStep (I : ValOps V) : ArrOp → List V → ArrAct V
  | .make, [n, x] =>
    match I.asInt n with
    | some n => if 0 ≤ n then .ret (I.arr (Array.replicate n.toNat x)) else .fail arrNegLen
    | none => .stuck illTypedPrim
  | .len, [a] =>
    match I.asArr a with
    | some xs => .ret (I.lit (.int xs.size))
    | none => .stuck illTypedPrim
  | .get, [a, i] =>
    match I.asArr a, I.asInt i with
    | some xs, some i => if h : 0 ≤ i ∧ i.toNat < xs.size then .ret xs[i.toNat] else .fail arrOob
    | _, _ => .stuck illTypedPrim
  | .set, [a, i, x] =>
    match I.asArr a, I.asInt i with
    | some xs, some i =>
      if h : 0 ≤ i ∧ i.toNat < xs.size then .ret (I.arr (xs.set i.toNat x h.2)) else .fail arrOob
    | _, _ => .stuck illTypedPrim
  | .push, [a, x] =>
    match I.asArr a with
    | some xs => .ret (I.arr (xs.push x))
    | none => .stuck illTypedPrim
  | .slice, [a, o, n] =>
    match I.asArr a, I.asInt o, I.asInt n with
    | some xs, some o, some n =>
      if 0 ≤ o ∧ 0 ≤ n ∧ o.toNat + n.toNat ≤ xs.size then
        .ret (I.arr (xs.extract o.toNat (o.toNat + n.toNat)))
      else .fail arrOob
    | _, _, _ => .stuck illTypedPrim
  | .fold, [a, init, f] =>
    match I.asArr a with
    | some xs => if h : 0 < xs.size then .call2 f init xs[0] [I.lit (.int 1), f, a] else .ret init
    | none => .stuck illTypedPrim
  | .foldK, [a, f, i, acc] =>
    match I.asArr a, I.asInt i with
    | some xs, some i =>
      if 0 ≤ i then
        if h : i.toNat < xs.size then .call2 f acc xs[i.toNat] [I.lit (.int (i + 1)), f, a] else .ret acc
      else .fail arrOob
    | _, _ => .stuck illTypedPrim
  | .map, [a, f] =>
    match I.asArr a with
    | some xs =>
      if h : 0 < xs.size then .call1 f xs[0] [I.arr (Array.emptyWithCapacity xs.size), I.lit (.int 1), f, a]
      else .ret (I.arr #[])
    | none => .stuck illTypedPrim
  | .mapK, [a, f, i, out, y] =>
    match I.asArr a, I.asInt i, I.asArr out with
    | some xs, some i, some ys =>
      if 0 ≤ i then
        if h : i.toNat < xs.size then .call1 f xs[i.toNat] [I.arr (ys.push y), I.lit (.int (i + 1)), f, a]
        else .ret (I.arr (ys.push y))
      else .fail arrOob
    | _, _, _ => .stuck illTypedPrim
  | .empty, [] => .ret (I.arr #[])
  | _, _ => .stuck illTypedPrim

/-! ## Representation independence -/

/-- A relation between two value representations that respects literals and arrays. -/
structure ValOps.Rel (I : ValOps V) (J : ValOps W) (R : V → W → Prop) : Prop where
  lit : ∀ l, R (I.lit l) (J.lit l)
  asLit : ∀ {v w}, R v w → I.asLit v = J.asLit w
  asArr : ∀ {v w}, R v w → OptRel (fun xs ys => Forall2 R (Array.toList xs) (Array.toList ys)) (I.asArr v) (J.asArr w)
  arr : ∀ {xs ys}, Forall2 R (Array.toList xs) (Array.toList ys) → R (I.arr xs) (J.arr ys)

/-- Related actions: same kind, related values, same failure message. -/
inductive ArrActRel (R : V → W → Prop) : ArrAct V → ArrAct W → Prop
  | ret : R v w → ArrActRel R (.ret v) (.ret w)
  | fail : ArrActRel R (.fail m) (.fail m)
  | stuck : ArrActRel R (.stuck a) (.stuck b)
  | call1 : R f f' → R x x' → Forall2 R d d' → ArrActRel R (.call1 f x d) (.call1 f' x' d')
  | call2 : R f f' → R a a' → R b b' → Forall2 R d d' → ArrActRel R (.call2 f a b d) (.call2 f' a' b' d')

theorem ValOps.Rel.asInt (h : ValOps.Rel I J R) {v w} (hr : R v w) : I.asInt v = J.asInt w := by
  simp [ValOps.asInt, h.asLit hr]

/-- **Representation independence of the array primitives**: related arguments give
related actions. -/
theorem arrStep_rel {I : ValOps V} {J : ValOps W} {R : V → W → Prop} (h : ValOps.Rel I J R) (op : ArrOp)
    {vs : List V} {ws : List W} (hv : Forall2 R vs ws) : ArrActRel R (arrStep I op vs) (arrStep J op ws) := by
  cases op with
  | make =>
    match vs, ws, hv with
    | [n, x], [n', x'], .cons hn (.cons hx .nil) =>
      simp only [arrStep, h.asInt hn]
      split
      · split
        · exact .ret (h.arr (by simpa using forall2_replicate hx _))
        · exact .fail
      · exact .stuck
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | _ :: _ :: _ :: _, _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ _)) => exact .stuck
  | len =>
    match vs, ws, hv with
    | [a], [a'], .cons ha .nil =>
      simp only [arrStep]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | some hx =>
        simp only [Array.size_eq_length_toList, forall2_length hx]; exact .ret (h.lit _)
    | [], [], .nil => exact .stuck
    | _ :: _ :: _, _ :: _ :: _, .cons _ (.cons _ _) => exact .stuck
  | get =>
    match vs, ws, hv with
    | [a, i], [a', i'], .cons ha (.cons hi .nil) =>
      simp only [arrStep, h.asInt hi]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        cases J.asInt i' with
        | none => exact .stuck
        | some j =>
          simp only [hl]
          split
          · next hj =>
            have := forall2_getElem hx j.toNat (by simpa [hl] using hj.2)
            exact .ret (by simpa using this)
          · exact .fail
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | _ :: _ :: _ :: _, _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ _)) => exact .stuck
  | set =>
    match vs, ws, hv with
    | [a, i, x], [a', i', x'], .cons ha (.cons hi (.cons hx' .nil)) =>
      simp only [arrStep, h.asInt hi]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        cases J.asInt i' with
        | none => exact .stuck
        | some j =>
          simp only [hl]
          split
          · exact .ret (h.arr (by simpa [Array.toList_set] using forall2_set hx' j.toNat hx))
          · exact .fail
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | [_, _], [_, _], .cons _ (.cons _ .nil) => exact .stuck
    | _ :: _ :: _ :: _ :: _, _ :: _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ (.cons _ _))) => exact .stuck
  | push =>
    match vs, ws, hv with
    | [a, x], [a', x'], .cons ha (.cons hx' .nil) =>
      simp only [arrStep]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | some hx => exact .ret (h.arr (by simpa using forall2_append hx (.cons hx' .nil)))
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | _ :: _ :: _ :: _, _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ _)) => exact .stuck
  | slice =>
    match vs, ws, hv with
    | [a, o, n], [a', o', n'], .cons ha (.cons ho (.cons hn .nil)) =>
      simp only [arrStep, h.asInt ho, h.asInt hn]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        cases J.asInt o' with
        | none => exact .stuck
        | some o =>
          cases J.asInt n' with
          | none => exact .stuck
          | some n =>
            simp only [hl]
            split
            · refine .ret (h.arr ?_)
              simp only [Array.toList_extract, List.extract]
              exact forall2_take _ (forall2_drop _ hx)
            · exact .fail
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | [_, _], [_, _], .cons _ (.cons _ .nil) => exact .stuck
    | _ :: _ :: _ :: _ :: _, _ :: _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ (.cons _ _))) => exact .stuck
  | fold =>
    match vs, ws, hv with
    | [a, init, f], [a', init', f'], .cons ha (.cons hi (.cons hf .nil)) =>
      simp only [arrStep]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        simp only [hl]
        split
        · next h0 =>
          have := forall2_getElem hx 0 (by simpa [hl] using h0)
          exact .call2 hf hi (by simpa using this) (.cons (h.lit _) (.cons hf (.cons ha .nil)))
        · exact .ret hi
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | [_, _], [_, _], .cons _ (.cons _ .nil) => exact .stuck
    | _ :: _ :: _ :: _ :: _, _ :: _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ (.cons _ _))) => exact .stuck
  | foldK =>
    match vs, ws, hv with
    | [a, f, i, acc], [a', f', i', acc'], .cons ha (.cons hf (.cons hi (.cons hacc .nil))) =>
      simp only [arrStep, h.asInt hi]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        cases J.asInt i' with
        | none => exact .stuck
        | some j =>
          simp only [hl]
          split
          · split
            · next hj =>
              have := forall2_getElem hx j.toNat (by simpa [hl] using hj)
              exact .call2 hf hacc (by simpa using this) (.cons (h.lit _) (.cons hf (.cons ha .nil)))
            · exact .ret hacc
          · exact .fail
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | [_, _], [_, _], .cons _ (.cons _ .nil) => exact .stuck
    | [_, _, _], [_, _, _], .cons _ (.cons _ (.cons _ .nil)) => exact .stuck
    | _ :: _ :: _ :: _ :: _ :: _, _ :: _ :: _ :: _ :: _ :: _,
      .cons _ (.cons _ (.cons _ (.cons _ (.cons _ _)))) => exact .stuck
  | map =>
    match vs, ws, hv with
    | [a, f], [a', f'], .cons ha (.cons hf .nil) =>
      simp only [arrStep]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        simp only [hl]
        split
        · next h0 =>
          have := forall2_getElem hx 0 (by simpa [hl] using h0)
          refine .call1 hf (by simpa using this)
            (.cons (h.arr (by simp [Array.emptyWithCapacity_eq]; exact .nil)) (.cons (h.lit _) (.cons hf (.cons ha .nil))))
        · exact .ret (h.arr .nil)
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | _ :: _ :: _ :: _, _ :: _ :: _ :: _, .cons _ (.cons _ (.cons _ _)) => exact .stuck
  | mapK =>
    match vs, ws, hv with
    | [a, f, i, out, y], [a', f', i', out', y'], .cons ha (.cons hf (.cons hi (.cons ho (.cons hy .nil)))) =>
      simp only [arrStep, h.asInt hi]
      have hA := h.asArr ha; revert hA; generalize I.asArr a = oa; generalize J.asArr a' = ob; intro hA
      cases hA with
      | none => exact .stuck
      | @some xs ys hx =>
        have hl : xs.size = ys.size := by simpa using forall2_length hx
        cases J.asInt i' with
        | none =>
          have hO := h.asArr ho; revert hO; generalize I.asArr out = oc; generalize J.asArr out' = od; intro hO
          cases hO <;> exact .stuck
        | some j =>
          have hO := h.asArr ho; revert hO; generalize I.asArr out = oc; generalize J.asArr out' = od; intro hO
          cases hO with
          | none => exact .stuck
          | @some zs zs' hz =>
            have hp : R (I.arr (Array.push zs y)) (J.arr (Array.push zs' y')) :=
              h.arr (by simpa using forall2_append hz (.cons hy .nil))
            simp only [hl]
            split
            · split
              · next hj =>
                have := forall2_getElem hx j.toNat (by simpa [hl] using hj)
                exact .call1 hf (by simpa using this) (.cons hp (.cons (h.lit _) (.cons hf (.cons ha .nil))))
              · exact .ret hp
            · exact .fail
    | [], [], .nil => exact .stuck
    | [_], [_], .cons _ .nil => exact .stuck
    | [_, _], [_, _], .cons _ (.cons _ .nil) => exact .stuck
    | [_, _, _], [_, _, _], .cons _ (.cons _ (.cons _ .nil)) => exact .stuck
    | [_, _, _, _], [_, _, _, _], .cons _ (.cons _ (.cons _ (.cons _ .nil))) => exact .stuck
    | _ :: _ :: _ :: _ :: _ :: _ :: _, _ :: _ :: _ :: _ :: _ :: _ :: _,
      .cons _ (.cons _ (.cons _ (.cons _ (.cons _ (.cons _ _))))) => exact .stuck
  | empty =>
    match vs, ws, hv with
    | [], [], .nil => exact .ret (h.arr .nil)
    | _ :: _, _ :: _, .cons _ _ => exact .stuck

/-! ## Value facts (array laws) -/

section Laws
variable (I : ValOps V) (hlit : ∀ l, I.asLit (I.lit l) = some l)
  (harr : ∀ xs, I.asArr (I.arr xs) = some xs)
include hlit harr

omit hlit harr in
/-- The empty array. -/
theorem arrStep_empty : arrStep I .empty [] = .ret (I.arr #[]) := rfl

omit hlit in
/-- The length of an array. -/
theorem arrStep_len (xs : Array V) : arrStep I .len [I.arr xs] = .ret (I.lit (.int xs.size)) := by
  simp [arrStep, harr]

/-- Reading an index inside the array gives its element. -/
theorem arrStep_get (xs : Array V) (i : Nat) (hi : i < xs.size) :
    arrStep I .get [I.arr xs, I.lit (.int i)] = .ret xs[i] := by
  simp [arrStep, harr, ValOps.asInt, hlit, Lit.getInt, hi]

/-- Reading outside the array is the structured failure `arrOob`. -/
theorem arrStep_get_oob (xs : Array V) (i : Int) (hi : ¬ (0 ≤ i ∧ i.toNat < xs.size)) :
    arrStep I .get [I.arr xs, I.lit (.int i)] = .fail arrOob := by
  simp [arrStep, harr, ValOps.asInt, hlit, Lit.getInt, hi]

/-- Writing inside the array gives the array with that element replaced. -/
theorem arrStep_set (xs : Array V) (i : Nat) (x : V) (hi : i < xs.size) :
    arrStep I .set [I.arr xs, I.lit (.int i), x] = .ret (I.arr (xs.set i x hi)) := by
  simp [arrStep, harr, ValOps.asInt, hlit, Lit.getInt, hi]

omit hlit in
theorem arrStep_push (xs : Array V) (x : V) : arrStep I .push [I.arr xs, x] = .ret (I.arr (xs.push x)) := by
  simp [arrStep, harr]

end Laws

end Noema
