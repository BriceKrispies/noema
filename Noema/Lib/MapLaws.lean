import Noema.Lib.Map
/-!
# Laws of the finite maps (WG-6259)

Reference semantics: sorted association lists (`insL`, `lookupL`), then the 2-3 tree
operations, which are shown to agree with them.  A list of entries is `Sorted` when its keys are
strictly increasing under `cmp`.
-/
namespace Noema.Lib

variable {κ τ : Type} {cmp : κ → κ → Cmp}

/-- The keys of a list of entries are strictly increasing. -/
def Sorted (cmp : κ → κ → Cmp) (L : List (Entry κ τ)) : Prop :=
  L.Pairwise (fun a b => cmp a.key b.key = .lt)

/-! ## Lookup and insertion on lists -/

theorem insL_lookup_self (hc : OrdCmp cmp) (L : List (Entry κ τ)) (k : κ) (v : τ) :
    lookupL cmp (insL cmp L k v) k = some v := by
  have hk : cmp k k = .eq := (hc.eq_iff k k).2 rfl
  induction L with
  | nil => simp [insL, lookupL, Entry.key, Entry.val, hk]
  | cons e es ih =>
    unfold insL
    cases h : cmp k e.key
    · simp [lookupL, Entry.key, Entry.val, hk]
    · simp [lookupL, Entry.key, Entry.val, hk]
    · simp only [lookupL, h]
      exact ih

theorem insL_lookup_other (hc : OrdCmp cmp) (L : List (Entry κ τ)) (k k' : κ) (v : τ)
    (hne : cmp k' k ≠ .eq) : lookupL cmp (insL cmp L k v) k' = lookupL cmp L k' := by
  induction L with
  | nil =>
    unfold insL
    cases h : cmp k' k <;> simp_all [lookupL, Entry.key]
  | cons e es ih =>
    unfold insL
    cases hke : cmp k e.key
    · cases h : cmp k' k <;> simp_all [lookupL, Entry.key, Entry.val]
    · have h1 : k = e.key := (hc.eq_iff k e.key).1 hke
      have key_ne : cmp k' e.key ≠ .eq := fun h2 =>
        hne ((hc.eq_iff k' k).2 (((hc.eq_iff k' e.key).1 h2).trans h1.symm))
      cases h : cmp k' e.key <;> simp_all [lookupL, Entry.key]
    · cases h : cmp k' e.key <;> simp_all [lookupL, Entry.key, Entry.val]

theorem insL_mem_key (L : List (Entry κ τ)) (k : κ) (v : τ) :
    ∀ x ∈ insL cmp L k v, x.key = k ∨ x ∈ L := by
  induction L with
  | nil =>
    intro x hx
    simp [insL] at hx
    simp [hx, Entry.key]
  | cons e es ih =>
    intro x hx
    unfold insL at hx
    cases h : cmp k e.key
    · simp only [h, List.mem_cons] at hx
      rcases hx with hx | hx | hx
      · exact Or.inl (by simp [hx, Entry.key])
      · exact Or.inr (by simp [hx])
      · exact Or.inr (by simp [hx])
    · simp only [h, List.mem_cons] at hx
      rcases hx with hx | hx
      · exact Or.inl (by simp [hx, Entry.key])
      · exact Or.inr (by simp [hx])
    · simp only [h, List.mem_cons] at hx
      rcases hx with hx | hx
      · exact Or.inr (by simp [hx])
      · rcases ih x hx with h' | h'
        · exact Or.inl h'
        · exact Or.inr (by simp [h'])

theorem insL_sorted (hc : OrdCmp cmp) (L : List (Entry κ τ)) (k : κ) (v : τ) (hL : Sorted cmp L) :
    Sorted cmp (insL cmp L k v) := by
  induction L with
  | nil => simp [insL, Sorted]
  | cons e es ih =>
    have hS : Sorted cmp es := (List.pairwise_cons.1 hL).2
    have hR : ∀ b ∈ es, cmp e.key b.key = .lt := (List.pairwise_cons.1 hL).1
    unfold insL
    cases h : cmp k e.key
    · unfold Sorted
      rw [List.pairwise_cons]
      refine ⟨?_, hL⟩
      intro b hb
      rcases List.mem_cons.1 hb with hb | hb
      · subst hb; simpa [Entry.key] using h
      · exact hc.trans _ _ _ (by simpa [Entry.key] using h) (hR b hb)
    · unfold Sorted
      have hk : k = e.key := (hc.eq_iff k e.key).1 h
      rw [List.pairwise_cons]
      refine ⟨?_, hS⟩
      intro b hb
      rw [hk]
      exact hR b hb
    · unfold Sorted
      rw [List.pairwise_cons]
      refine ⟨?_, ih hS⟩
      intro b hb
      rcases insL_mem_key es k v b hb with hb' | hb'
      · have : cmp e.key k = .lt := (hc.swap k e.key).1 h
        simp only [Entry.key] at hb' ⊢
        rw [hb']
        exact this
      · exact hR b hb'

/-- Inserting before a block of entries that all have larger keys splits the list there. -/
theorem insL_append_lt (A B : List (Entry κ τ)) (k : κ) (v : τ)
    (hB : ∀ b ∈ B, cmp k b.key = .lt) : insL cmp (A ++ B) k v = insL cmp A k v ++ B := by
  induction A with
  | nil =>
    cases B with
    | nil => simp [insL]
    | cons b bs =>
      have hb : cmp k b.key = .lt := hB b (by simp)
      simp [insL, hb]
  | cons a as ih =>
    have ih' := ih
    simp only [List.cons_append, insL]
    split <;> simp [ih']

/-- Inserting after a block of entries that all have smaller keys. -/
theorem insL_append_gt (A B : List (Entry κ τ)) (k : κ) (v : τ)
    (hA : ∀ a ∈ A, cmp k a.key = .gt) : insL cmp (A ++ B) k v = A ++ insL cmp B k v := by
  induction A with
  | nil => simp
  | cons a as ih =>
    have ha : cmp k a.key = .gt := hA a (by simp)
    have ih' := ih (fun b hb => hA b (by simp [hb]))
    simp only [List.cons_append, insL, ha, List.cons_append]
    simp [ih']

theorem lookupL_none_of (L : List (Entry κ τ)) (k : κ)
    (h : ∀ e ∈ L, cmp k e.key ≠ .eq) : lookupL cmp L k = none := by
  induction L with
  | nil => rfl
  | cons e es ih =>
    have he : cmp k e.key ≠ .eq := h e (by simp)
    unfold lookupL
    cases hc : cmp k e.key
    · exact ih (fun b hb => h b (by simp [hb]))
    · exact absurd hc he
    · exact ih (fun b hb => h b (by simp [hb]))

theorem lookupL_append_of_ne (A B : List (Entry κ τ)) (k : κ)
    (h : ∀ e ∈ B, cmp k e.key ≠ .eq) : lookupL cmp (A ++ B) k = lookupL cmp A k := by
  induction A with
  | nil =>
    simp only [List.nil_append, lookupL]
    exact lookupL_none_of B k h
  | cons a as ih =>
    simp only [List.cons_append, lookupL]
    cases hc : cmp k a.key
    · exact ih
    · rfl
    · exact ih

end Noema.Lib
