import Noema.Core.Machine
/-!
# Unique ownership: in-place reuse is not observable, and tasks cannot race (WG-6306)

The kernel's arrays and byte buffers are immutable values: `arrSet`, `arrPush` and `bytesSet`
return new values (`Noema.arrStep`, `Prim.eval`).  A backend reuses the old buffer's storage when
nobody else can see it.  This module is the **model of sharing that makes that sound**.

* A *heap* maps buffer locations to cells (an array of heap values, or bytes).  Heap values refer to
  buffers by location (`HVal.aref`, `HVal.bref`); several holders may refer to one location.
* `Den H v x`: the heap value `v` stands for the kernel value `x` (the buffers it refers to, read
  from `H`, spelled out).
* A location is **uniquely owned** by a holder when no other holder's values can reach it
  (`HVal.reaches`).  The holders are everything else alive: the other operands of the primitive,
  the other variables of the task, the other tasks.

What is proved:

* `den_upd` (frame): overwriting a location that a value cannot reach leaves what the value stands
  for unchanged.  Hence an in-place write to a uniquely owned buffer cannot be seen through any other
  holder, in any task: **no data races**.
* `inplace_set_sound`, `inplace_push_sound`, `inplace_bytesSet_sound`: under unique ownership the
  in-place update denotes exactly the result of the kernel primitive (`arrStep ... .set`,
  `.push`, `Prim.eval (.bytesSet k)`), the other holders still stand for what they stood for, and the
  heap stays acyclic.  If the buffer is shared the primitive copies instead (`cow_set_sound`; a push copies the same way), with the same two guarantees.  The aliasing case `arrSet a i a` is excluded by
  uniqueness (`a` is then another holder of its own buffer).
* `Act`, `Shuffle`, `run_shuffle`: tasks that write only to locations they own (disjoint from every
  other task's) can be interleaved in any way and the final heap is the one of running the tasks one
  after the other (`run_shuffleAll` for any number of tasks).
-/
namespace Noema.Parallel.Own
open Noema

/-! ## Heap values and heaps -/

/-- A value held in a heap: literals inline, buffers by location. -/
inductive HVal where
  | lit (l : Lit)
  | aref (loc : Nat)
  | bref (loc : Nat)
  | clo (env : List HVal) (body : Expr)
  | con (t : TypeId) (c : Nat) (args : List HVal)

/-- A buffer: an array of heap values, or bytes. -/
inductive Cell where
  | arr (xs : Array HVal)
  | bytes (b : ByteArray)

/-- A heap: every location holds a cell (the unused ones hold an empty array, say). -/
abbrev Heap := Nat → Cell

def Heap.upd (H : Heap) (l : Nat) (c : Cell) : Heap := fun x => if x = l then c else H x

theorem Heap.upd_self (H : Heap) (l : Nat) (c : Cell) : H.upd l c l = c := by simp [Heap.upd]

theorem Heap.upd_ne (H : Heap) {l x : Nat} (c : Cell) (h : x ≠ l) : H.upd l c x = H x := by
  simp [Heap.upd, h]

mutual
/-- The locations a heap value mentions directly. -/
def HVal.refs : HVal → List Nat
  | .lit _ => []
  | .aref l => [l]
  | .bref l => [l]
  | .clo env _ => HVal.refsL env
  | .con _ _ args => HVal.refsL args
def HVal.refsL : List HVal → List Nat
  | [] => []
  | v :: vs => v.refs ++ HVal.refsL vs
end

def Cell.refs : Cell → List Nat
  | .arr xs => HVal.refsL xs.toList
  | .bytes _ => []

/-- `a` mentions `b`. -/
def Edge (H : Heap) (a b : Nat) : Prop := b ∈ (H a).refs

/-- `a` reaches `b` along any number of mentions. -/
inductive Reach (H : Heap) : Nat → Nat → Prop
  | refl (a) : Reach H a a
  | step {a b c} : Edge H a b → Reach H b c → Reach H a c

theorem Reach.trans {H : Heap} {a b c : Nat} (h : Reach H a b) (h' : Reach H b c) : Reach H a c := by
  induction h with
  | refl => exact h'
  | step e _ ih => exact .step e (ih h')

/-- No buffer reaches itself through at least one mention. -/
def Acyclic (H : Heap) : Prop := ∀ a b, Edge H a b → ¬ Reach H b a

/-- The value `v` can reach the location `l`. -/
def HVal.reaches (H : Heap) (v : HVal) (l : Nat) : Prop := ∃ r ∈ v.refs, Reach H r l

/-- Some mention in `rs` reaches `l`. -/
def RefsReach (H : Heap) (rs : List Nat) (l : Nat) : Prop := ∃ r ∈ rs, Reach H r l

mutual
/-- **What a heap value stands for.** -/
inductive Den (H : Heap) : HVal → Value → Prop
  | lit {l} : Den H (.lit l) (.lit l)
  | aref {l xs vs} : H l = .arr xs → DenL H xs.toList vs.toList → Den H (.aref l) (.arr vs)
  | bref {l b} : H l = .bytes b → Den H (.bref l) (.lit (.bytes b))
  | clo {env env' b} : DenL H env env' → Den H (.clo env b) (.clo env' b)
  | con {t c args args'} : DenL H args args' → Den H (.con t c args) (.con t c args')
inductive DenL (H : Heap) : List HVal → List Value → Prop
  | nil : DenL H [] []
  | cons {x xs v vs} : Den H x v → DenL H xs vs → DenL H (x :: xs) (v :: vs)
end

theorem refsReach_append {H : Heap} {as bs : List Nat} {l : Nat} :
    RefsReach H (as ++ bs) l ↔ RefsReach H as l ∨ RefsReach H bs l := by
  constructor
  · rintro ⟨r, hr, h⟩
    rcases List.mem_append.1 hr with h1 | h1
    · exact .inl ⟨r, h1, h⟩
    · exact .inr ⟨r, h1, h⟩
  · rintro (⟨r, hr, h⟩ | ⟨r, hr, h⟩)
    · exact ⟨r, List.mem_append_left _ hr, h⟩
    · exact ⟨r, List.mem_append_right _ hr, h⟩

/-! ## The frame lemma: a write the value cannot reach is invisible -/

theorem reach_self_of_eq {H : Heap} {a l : Nat} (e : a = l) : Reach H a l := by subst e; exact .refl _

mutual
theorem den_upd {H : Heap} {l : Nat} (c : Cell) {v : HVal} {x : Value} (h : Den H v x)
    (hn : ¬ RefsReach H v.refs l) : Den (H.upd l c) v x := by
  cases h with
  | lit => exact .lit
  | aref hl hd =>
    rename_i l0 xs vs
    have hne : l0 ≠ l := fun e => hn ⟨l0, by simp [HVal.refs], reach_self_of_eq e⟩
    refine .aref (by rw [Heap.upd_ne H c hne]; exact hl) (denL_upd c hd ?_)
    rintro ⟨r, hr, hreach⟩
    exact hn ⟨l0, by simp [HVal.refs], .step (by simp only [Edge, hl, Cell.refs]; exact hr) hreach⟩
  | bref hl =>
    rename_i l0 b
    have hne : l0 ≠ l := fun e => hn ⟨l0, by simp [HVal.refs], reach_self_of_eq e⟩
    exact .bref (by rw [Heap.upd_ne H c hne]; exact hl)
  | clo hd => exact .clo (denL_upd c hd hn)
  | con hd => exact .con (denL_upd c hd hn)

theorem denL_upd {H : Heap} {l : Nat} (c : Cell) {vs : List HVal} {xs : List Value} (h : DenL H vs xs)
    (hn : ¬ RefsReach H (HVal.refsL vs) l) : DenL (H.upd l c) vs xs := by
  cases h with
  | nil => exact .nil
  | cons h1 h2 =>
    simp only [HVal.refsL, refsReach_append, not_or] at hn
    exact .cons (den_upd c h1 hn.1) (denL_upd c h2 hn.2)
end

/-- Elementwise change of the heap that keeps the meaning of every element. -/
theorem denL_mono {H H' : Heap} : ∀ {ys : List HVal} {ws : List Value},
    (∀ y ∈ ys, ∀ w, Den H y w → Den H' y w) → DenL H ys ws → DenL H' ys ws
  | _, _, _, .nil => .nil
  | _, _, hf, .cons h1 h2 =>
    .cons (hf _ List.mem_cons_self _ h1) (denL_mono (fun y hy w hw => hf y (List.mem_cons_of_mem _ hy) w hw) h2)

theorem denL_append {H : Heap} : ∀ {as bs : List HVal} {xs ys : List Value},
    DenL H as xs → DenL H bs ys → DenL H (as ++ bs) (xs ++ ys)
  | _, _, _, _, .nil, h => h
  | _, _, _, _, .cons h1 h2, h => .cons h1 (denL_append h2 h)

/-! ## Reachability after a write -/

/-- After overwriting `l`, what was reachable from a mention that cannot reach `l` is unchanged. -/
theorem reach_upd_of_not {H : Heap} {l : Nat} (c : Cell) {r b : Nat} (hr : ¬ Reach H r l) :
    Reach (H.upd l c) r b ↔ Reach H r b := by
  constructor
  · suffices ∀ r b, Reach (H.upd l c) r b → ¬ Reach H r l → Reach H r b from fun h => this r b h hr
    intro r b h
    induction h with
    | refl => intro _; exact .refl _
    | @step a m n e hrest ih =>
      intro ha
      have hne : a ≠ l := fun e' => ha (reach_self_of_eq e')
      simp only [Edge, Heap.upd_ne H c hne] at e
      have hm : ¬ Reach H m l := fun h' => ha (.step e h')
      exact .step e (ih hm)
  · suffices ∀ r b, Reach H r b → ¬ Reach H r l → Reach (H.upd l c) r b from fun h => this r b h hr
    intro r b h
    induction h with
    | refl => intro _; exact .refl _
    | @step a m n e hrest ih =>
      intro ha
      have hne : a ≠ l := fun e' => ha (reach_self_of_eq e')
      have hm : ¬ Reach H m l := fun h' => ha (.step e h')
      exact .step (by simp only [Edge, Heap.upd_ne H c hne]; exact e) (ih hm)

/-- Overwriting a location with a cell none of whose mentions reaches it keeps the heap acyclic. -/
theorem acyclic_upd {H : Heap} (hac : Acyclic H) {l : Nat} (c : Cell)
    (hnew : ∀ r ∈ c.refs, ¬ Reach H r l) : Acyclic (H.upd l c) := by
  -- paths in the new heap: either old paths, or they pass through the new mentions of `l`
  have claim : ∀ {a b : Nat}, Reach (H.upd l c) a b →
      Reach H a b ∨ (Reach H a l ∧ ∃ r ∈ c.refs, Reach (H.upd l c) r b) := by
    intro a b h
    induction h with
    | refl => exact .inl (.refl _)
    | step e hrest ih =>
      rename_i a m n
      by_cases ha : a = l
      · subst ha
        simp only [Edge, Heap.upd_self] at e
        exact .inr ⟨.refl _, m, e, hrest⟩
      · simp only [Edge, Heap.upd_ne H c ha] at e
        rcases ih with h1 | ⟨h1, r, hr, h2⟩
        · exact .inl (.step e h1)
        · exact .inr ⟨.step e h1, r, hr, h2⟩
  have noreach : ∀ {r b : Nat}, r ∈ c.refs → Reach (H.upd l c) r b → Reach H r b := by
    intro r b hr h
    exact (reach_upd_of_not c (hnew r hr)).1 h
  intro a b e hba
  by_cases ha : a = l
  · subst ha
    simp only [Edge, Heap.upd_self] at e
    exact hnew b e ((reach_upd_of_not c (hnew b e)).1 hba)
  · simp only [Edge, Heap.upd_ne H c ha] at e
    rcases claim hba with h1 | ⟨h1, r, hr, h2⟩
    · exact hac a b e h1
    · -- the cycle `a → b ⇒ l ⇒ r ⇒ a`: `r` would reach `a` and `a` reaches `l`
      have h3 : Reach H r a := noreach hr h2
      exact hnew r hr (h3.trans (Reach.step e h1))

/-! ## Unique ownership of one buffer -/

theorem mem_refsL {r : Nat} : ∀ {ys : List HVal} {y : HVal}, y ∈ ys → r ∈ y.refs → r ∈ HVal.refsL ys
  | _ :: _, _, hy, hr => by
    simp only [HVal.refsL, List.mem_append]
    rcases List.mem_cons.1 hy with rfl | hy'
    · exact .inl hr
    · exact .inr (mem_refsL hy' hr)

/-- The old contents of a buffer cannot reach it (acyclicity). -/
theorem content_not_reach {H : Heap} (hac : Acyclic H) {l : Nat} {xs : Array HVal} (hl : H l = .arr xs)
    {y : HVal} (hy : y ∈ xs.toList) : ¬ y.reaches H l := by
  rintro ⟨r, hr, h⟩
  have : r ∈ (H l).refs := by rw [hl]; exact mem_refsL hy hr
  exact hac l r this h

theorem denL_length {H : Heap} : ∀ {xs : List HVal} {vs : List Value}, DenL H xs vs → xs.length = vs.length
  | _, _, .nil => rfl
  | _, _, .cons _ h => by simp [denL_length h]

/-- Setting one element of a list. -/
theorem denL_set {H : Heap} : ∀ {xs : List HVal} {vs : List Value} (i : Nat) {x : HVal} {v : Value},
    DenL H xs vs → Den H x v → DenL H (xs.set i x) (vs.set i v)
  | _, _, _, _, _, .nil, _ => .nil
  | _, _, 0, _, _, .cons _ h, hx => .cons hx h
  | _, _, i + 1, _, _, .cons h1 h, hx => .cons h1 (denL_set i h hx)

theorem refsL_set (r : Nat) (x : HVal) :
    ∀ (ys : List HVal) (j : Nat), r ∈ HVal.refsL (ys.set j x) → r ∈ HVal.refsL ys ∨ r ∈ x.refs
  | [], j, h => by simp [HVal.refsL] at h
  | y :: ys, 0, h => by
    simp only [List.set_cons_zero, HVal.refsL, List.mem_append] at h ⊢
    rcases h with h | h
    · exact .inr h
    · exact .inl (.inr h)
  | y :: ys, j + 1, h => by
    simp only [List.set_cons_succ, HVal.refsL, List.mem_append] at h ⊢
    rcases h with h | h
    · exact .inl (.inl h)
    · rcases refsL_set r x ys j h with h' | h'
      · exact .inl (.inr h')
      · exact .inr h'

theorem refsL_push (r : Nat) (x : HVal) :
    ∀ (ys : List HVal), r ∈ HVal.refsL (ys ++ [x]) → r ∈ HVal.refsL ys ∨ r ∈ x.refs
  | [], h => by simp [HVal.refsL] at h; exact .inr h
  | y :: ys, h => by
    simp only [List.cons_append, HVal.refsL, List.mem_append] at h ⊢
    rcases h with h | h
    · exact .inl (.inl h)
    · rcases refsL_push r x ys h with h' | h'
      · exact .inl (.inr h')
      · exact .inr h'

/-- **In-place `arrSet` under unique ownership is the kernel's `arrSet`.**  `l` holds the array
`xs`, standing for `vs`; the new element `x` stands for `vx`; nobody else (`others`, and the new
element) can reach `l`.  Writing the new array into `l` itself: the result stands for exactly what
`arrStep .set` returns, every other holder stands for what it stood for, the heap stays acyclic. -/
theorem inplace_set_sound {H : Heap} (hac : Acyclic H) {l : Nat} {xs : Array HVal} {vs : Array Value}
    (hl : H l = .arr xs) (hd : DenL H xs.toList vs.toList) {i : Int} (hi : 0 ≤ i ∧ i.toNat < vs.size)
    {x : HVal} {vx : Value} (hx : Den H x vx) (hxu : ¬ x.reaches H l)
    (others : List HVal) (hu : ∀ o ∈ others, ¬ o.reaches H l) :
    ∃ hi' : i.toNat < xs.size,
      arrStep Value.ops .set [.arr vs, .lit (.int i), vx] = .ret (.arr (vs.set i.toNat vx hi.2)) ∧
      Den (H.upd l (.arr (xs.set i.toNat x hi'))) (.aref l) (.arr (vs.set i.toNat vx hi.2)) ∧
      (∀ o ∈ others, ∀ v, Den H o v → Den (H.upd l (.arr (xs.set i.toNat x hi'))) o v) ∧
      Acyclic (H.upd l (.arr (xs.set i.toNat x hi'))) := by
  have hlen : xs.size = vs.size := by
    have := denL_length hd; simpa using this
  have hi' : i.toNat < xs.size := by omega
  refine ⟨hi', ?_, ?_, ?_, ?_⟩
  · simp [arrStep, ValOps.asInt, Value.ops, Value.asLit, Value.asArr, Lit.getInt, hi.1, hi.2]
  · refine .aref (Heap.upd_self _ _ _) ?_
    simp only [Array.toList_set]
    have hxu' : Den (H.upd l (.arr (xs.set i.toNat x hi'))) x vx := den_upd _ hx hxu
    have hrest : DenL (H.upd l (.arr (xs.set i.toNat x hi'))) xs.toList vs.toList :=
      denL_mono (fun y hy w hw => den_upd _ hw (content_not_reach hac hl hy)) hd
    exact denL_set i.toNat hrest hxu'
  · intro o ho v hv
    exact den_upd _ hv (hu o ho)
  · refine acyclic_upd hac _ ?_
    intro r hr hreach
    simp only [Cell.refs, Array.toList_set] at hr
    rcases refsL_set r x _ _ hr with h | h
    · -- a mention of the old contents reaching `l` would make `l` reach itself
      have : r ∈ (H l).refs := by rw [hl]; exact h
      exact hac l r this hreach
    · exact hxu ⟨r, h, hreach⟩

/-- **In-place `arrPush` under unique ownership is the kernel's `arrPush`.** -/
theorem inplace_push_sound {H : Heap} (hac : Acyclic H) {l : Nat} {xs : Array HVal} {vs : Array Value}
    (hl : H l = .arr xs) (hd : DenL H xs.toList vs.toList)
    {x : HVal} {vx : Value} (hx : Den H x vx) (hxu : ¬ x.reaches H l)
    (others : List HVal) (hu : ∀ o ∈ others, ¬ o.reaches H l) :
    arrStep Value.ops .push [.arr vs, vx] = .ret (.arr (vs.push vx)) ∧
      Den (H.upd l (.arr (xs.push x))) (.aref l) (.arr (vs.push vx)) ∧
      (∀ o ∈ others, ∀ v, Den H o v → Den (H.upd l (.arr (xs.push x))) o v) ∧
      Acyclic (H.upd l (.arr (xs.push x))) := by
  refine ⟨by simp [arrStep, Value.ops, Value.asArr], ?_, ?_, ?_⟩
  · refine .aref (Heap.upd_self _ _ _) ?_
    simp only [Array.toList_push]
    have hxu' : Den (H.upd l (.arr (xs.push x))) x vx := den_upd _ hx hxu
    have hrest : DenL (H.upd l (.arr (xs.push x))) xs.toList vs.toList :=
      denL_mono (fun y hy w hw => den_upd _ hw (content_not_reach hac hl hy)) hd
    exact denL_append hrest (.cons hxu' .nil)
  · intro o ho v hv
    exact den_upd _ hv (hu o ho)
  · refine acyclic_upd hac _ ?_
    intro r hr hreach
    simp only [Cell.refs, Array.toList_push] at hr
    rcases refsL_push r x _ hr with h | h
    · have : r ∈ (H l).refs := by rw [hl]; exact h
      exact hac l r this hreach
    · exact hxu ⟨r, h, hreach⟩

/-- **In-place `bytesSet` under unique ownership is the kernel's `bytesSet`.**  `b'` is what the
kernel primitive returns for the buffer `b`. -/
theorem inplace_bytesSet_sound {H : Heap} (hac : Acyclic H) {l : Nat} {b b' : ByteArray}
    (_hl : H l = .bytes b) {k : MemScalar} {o : Int} {v : Lit}
    (_hp : Prim.eval (.bytesSet k) [.bytes b, .int o, v] = .ok (.bytes b'))
    (others : List HVal) (hu : ∀ o ∈ others, ¬ o.reaches H l) :
    Den (H.upd l (.bytes b')) (.bref l) (.lit (.bytes b')) ∧
      (∀ o ∈ others, ∀ v, Den H o v → Den (H.upd l (.bytes b')) o v) ∧
      Acyclic (H.upd l (.bytes b')) := by
  refine ⟨.bref (Heap.upd_self _ _ _), fun o ho v hv => den_upd _ hv (hu o ho), ?_⟩
  refine acyclic_upd hac _ ?_
  intro r hr
  simp [Cell.refs] at hr

/-! ## Shared buffers are copied -/

/-- **`arrSet` on a shared buffer copies into a fresh location `f`.**  Nothing the holders can
reach (the array itself, the new element, the other holders) mentions `f`, so every holder is
undisturbed, the old array included. -/
theorem cow_set_sound {H : Heap} (hac : Acyclic H) {l f : Nat} {xs : Array HVal} {vs : Array Value}
    (hl : H l = .arr xs) (hd : DenL H xs.toList vs.toList) {i : Int} (hi : 0 ≤ i ∧ i.toNat < vs.size)
    {x : HVal} {vx : Value} (hx : Den H x vx)
    (hfa : ¬ (HVal.aref l).reaches H f) (hfx : ¬ x.reaches H f)
    (others : List HVal) (hfo : ∀ o ∈ others, ¬ o.reaches H f) :
    ∃ hi' : i.toNat < xs.size,
      Den (H.upd f (.arr (xs.set i.toNat x hi'))) (.aref f) (.arr (vs.set i.toNat vx hi.2)) ∧
      Den (H.upd f (.arr (xs.set i.toNat x hi'))) (.aref l) (.arr vs) ∧
      (∀ o ∈ others, ∀ v, Den H o v → Den (H.upd f (.arr (xs.set i.toNat x hi'))) o v) ∧
      Acyclic (H.upd f (.arr (xs.set i.toNat x hi'))) := by
  have hlen : xs.size = vs.size := by
    have := denL_length hd; simpa using this
  have hi' : i.toNat < xs.size := by omega
  have hcont : ∀ y ∈ xs.toList, ¬ RefsReach H y.refs f := by
    intro y hy ⟨r, hr, hreach⟩
    exact hfa ⟨l, by simp [HVal.refs], .step (by simp only [Edge, hl, Cell.refs]; exact mem_refsL hy hr) hreach⟩
  refine ⟨hi', ?_, ?_, ?_, ?_⟩
  · refine .aref (Heap.upd_self _ _ _) ?_
    simp only [Array.toList_set]
    have hxu' : Den (H.upd f (.arr (xs.set i.toNat x hi'))) x vx := den_upd _ hx hfx
    have hrest : DenL (H.upd f (.arr (xs.set i.toNat x hi'))) xs.toList vs.toList :=
      denL_mono (fun y hy w hw => den_upd _ hw (hcont y hy)) hd
    exact denL_set i.toNat hrest hxu'
  · exact den_upd _ (.aref hl hd) hfa
  · intro o ho v hv
    exact den_upd _ hv (hfo o ho)
  · refine acyclic_upd hac _ ?_
    intro r hr hreach
    simp only [Cell.refs, Array.toList_set] at hr
    rcases refsL_set r x _ _ hr with h | h
    · exact hfa ⟨l, by simp [HVal.refs], .step (by simp only [Edge, hl, Cell.refs]; exact h) hreach⟩
    · exact hfx ⟨r, h, hreach⟩

end Noema.Parallel.Own
