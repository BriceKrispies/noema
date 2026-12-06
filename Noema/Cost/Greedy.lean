import Noema.Cost.Graph
/-!
# Greedy scheduling of a cost graph, and Brent's bound (WG-6305)

The scheduler model.  A machine with `P` processors executes a cost graph in synchronous rounds.
In one round it picks some *ready* unit operations (those whose predecessors are all done), at most
`P` of them, and executes them.  The state between rounds is the *residual graph*: the operations
not yet executed, with the dependencies between them.

* `CG.rdy g`: how many operations of `g` are ready;
* `Take k g g'`: executing `k` ready operations of `g` leaves `g'`.  Any choice of which `k` is
  allowed: the relation says only that they are ready (for `seq a b` only operations of `a`, until
  `a` is finished; for `par a b` operations of either);
* `Sched P g t`: **`t` is the time of a greedy schedule of `g` on `P` processors**: every round
  executes `min P (rdy g)` ready operations (all of them when fewer than `P` are ready, `P` of them
  otherwise), any choice among the ready ones, until nothing is left.

`Sched.brent` proves, for every greedy schedule whatever its choices, `P * t + S <= W + P * S`, which
gives `t <= W / P + S` (`Sched.brent_div`), the sharper `t <= (W - S) / P + S` (`Sched.brent_tight`)
and, with `Run` (any schedule at all), that greedy is within a factor 2 of the best possible
(`Sched.two_competitive`).
-/
namespace Noema.Cost

/-- Number of operations of `g` that are ready to run. -/
def CG.rdy : CG → Nat
  | .nil => 0
  | .step => 1
  | .fan n => n
  | .chain k => if k = 0 then 0 else 1
  | .seq a b => if a.work = 0 then b.rdy else a.rdy
  | .par a b => a.rdy + b.rdy

/-- One round: `k` ready operations of the first graph are executed, the second graph is what is
left. -/
inductive Take : Nat → CG → CG → Prop
  | nil : Take 0 .nil .nil
  | stepWait : Take 0 .step .step
  | stepRun : Take 1 .step .nil
  | fan : k ≤ n → Take k (.fan n) (.fan (n - k))
  | chainWait : Take 0 (.chain k) (.chain k)
  | chainRun : k ≠ 0 → Take 1 (.chain k) (.chain (k - 1))
  | seqL : a.work ≠ 0 → Take k a a' → Take k (.seq a b) (.seq a' b)
  | seqR : a.work = 0 → Take k b b' → Take k (.seq a b) (.seq a b')
  | par : Take k₁ a a' → Take k₂ b b' → Take (k₁ + k₂) (.par a b) (.par a' b')

theorem Take.work : Take k g g' → g.work = g'.work + k := by
  intro h
  induction h with
  | nil => rfl
  | stepWait => rfl
  | stepRun => rfl
  | fan hk => simp only [CG.work]; omega
  | chainWait => rfl
  | chainRun hk => simp only [CG.work]; omega
  | seqL _ _ ih => simp only [CG.work]; omega
  | seqR _ _ ih => simp only [CG.work]; omega
  | par _ _ ih1 ih2 => simp only [CG.work]; omega

theorem Take.le_rdy : Take k g g' → k ≤ g.rdy := by
  intro h
  induction h with
  | nil => exact Nat.le_refl _
  | stepWait => exact Nat.zero_le _
  | stepRun => exact Nat.le_refl _
  | fan hk => exact hk
  | chainWait => exact Nat.zero_le _
  | chainRun hk => simp only [CG.rdy, hk, ite_false]; exact Nat.le_refl _
  | seqL ha _ ih => simp only [CG.rdy, ha, ite_false]; exact ih
  | seqR ha _ ih => simp only [CG.rdy, ha, ite_true]; exact ih
  | par _ _ ih1 ih2 => simp only [CG.rdy]; omega

theorem Take.span_le : Take k g g' → g'.span ≤ g.span := by
  intro h
  induction h with
  | nil => exact Nat.le_refl _
  | stepWait => exact Nat.le_refl _
  | stepRun => exact Nat.zero_le _
  | fan hk => simp only [CG.span]; split <;> split <;> omega
  | chainWait => exact Nat.le_refl _
  | chainRun hk => simp only [CG.span]; omega
  | seqL _ _ ih => simp only [CG.span]; omega
  | seqR _ _ ih => simp only [CG.span]; omega
  | par _ _ ih1 ih2 => simp only [CG.span]; omega

/-- One round shortens the longest chain by at most one. -/
theorem Take.span_ge : Take k g g' → g.span ≤ g'.span + 1 := by
  intro h
  induction h with
  | nil => exact Nat.zero_le _
  | stepWait => exact Nat.le_succ _
  | stepRun => exact Nat.le_refl _
  | fan hk => simp only [CG.span]; split <;> omega
  | chainWait => exact Nat.le_succ _
  | chainRun hk => simp only [CG.span]; omega
  | seqL _ _ ih => simp only [CG.span]; omega
  | seqR hz _ ih => have := CG.span_eq_zero_of_work hz; simp only [CG.span]; omega
  | par _ _ ih1 ih2 => simp only [CG.span]; omega

/-- A round that executes **every** ready operation shortens the longest chain by one (unless
nothing is left). -/
theorem Take.span_all : Take k g g' → k = g.rdy → g'.span + 1 ≤ g.span ∨ g.work = 0 := by
  intro h
  induction h with
  | nil => intro _; exact Or.inr rfl
  | stepWait => intro hk; simp [CG.rdy] at hk
  | stepRun => intro _; left; simp [CG.span]
  | @fan k n hk =>
    intro hk'
    simp only [CG.rdy] at hk'
    subst hk'
    by_cases hn : k = 0
    · right; simp [CG.work, hn]
    · left; simp [CG.span, hn]
  | @chainWait k =>
    intro hk
    simp only [CG.rdy] at hk
    right
    by_cases hk0 : k = 0
    · simp [CG.work, hk0]
    · simp [hk0] at hk
  | @chainRun k hk0 =>
    intro _
    left; simp only [CG.span]; omega
  | @seqL a k a' b ha _ ih =>
    intro hk
    simp only [CG.rdy, ha, ite_false] at hk
    rcases ih hk with h1 | h1
    · left; simp only [CG.span]; omega
    · exact absurd h1 ha
  | @seqR a k b b' ha hb ih =>
    intro hk
    simp only [CG.rdy, ha, ite_true] at hk
    have hs := CG.span_eq_zero_of_work ha
    rcases ih hk with h1 | h1
    · left; simp only [CG.span]; omega
    · right; simp only [CG.work]; omega
  | @par k₁ a a' k₂ b b' h1 h2 ih1 ih2 =>
    intro hk
    simp only [CG.rdy] at hk
    have e1 := h1.le_rdy
    have e2 := h2.le_rdy
    have w1 := h1.work
    have w2 := h2.work
    have s1 := a'.span_le_work
    have s2 := b'.span_le_work
    have s3 := a.span_le_work
    have s4 := b.span_le_work
    rcases ih1 (by omega) with r1 | r1 <;> rcases ih2 (by omega) with r2 | r2
    all_goals first
      | (left; simp only [CG.span]; omega)
      | (right; simp only [CG.work]; omega)

/-- If anything is left, something is ready. -/
theorem CG.rdy_pos : ∀ g : CG, g.work ≠ 0 → 0 < g.rdy
  | .nil, h => absurd rfl h
  | .step, _ => by simp [CG.rdy]
  | .fan n, h => by simp only [CG.work] at h; simp only [CG.rdy]; omega
  | .chain k, h => by simp only [CG.work] at h; simp only [CG.rdy, h]; decide
  | .seq a b, h => by
      simp only [CG.work] at h; simp only [CG.rdy]
      by_cases ha : a.work = 0
      · simp only [ha, ite_true]; exact CG.rdy_pos b (by omega)
      · simp only [ha, ite_false]; exact CG.rdy_pos a ha
  | .par a b, h => by
      simp only [CG.work] at h; simp only [CG.rdy]
      by_cases ha : a.work = 0
      · have := CG.rdy_pos b (by omega); omega
      · have := CG.rdy_pos a ha; omega

/-- Any number of ready operations up to `rdy` can be executed. -/
theorem Take.exists : ∀ (g : CG) (k : Nat), k ≤ g.rdy → ∃ g', Take k g g'
  | .nil, k, h => by
      have : k = 0 := by simp [CG.rdy] at h; omega
      subst this; exact ⟨_, .nil⟩
  | .step, k, h => by
      simp only [CG.rdy] at h
      rcases Nat.le_one_iff_eq_zero_or_eq_one.1 h with rfl | rfl
      · exact ⟨_, .stepWait⟩
      · exact ⟨_, .stepRun⟩
  | .fan n, k, h => ⟨_, .fan h⟩
  | .chain n, k, h => by
      by_cases hn : n = 0
      · have : k = 0 := by simp [CG.rdy, hn] at h; omega
        subst this; exact ⟨_, .chainWait⟩
      · simp only [CG.rdy, hn, ite_false] at h
        rcases Nat.le_one_iff_eq_zero_or_eq_one.1 h with rfl | rfl
        · exact ⟨_, .chainWait⟩
        · exact ⟨_, .chainRun hn⟩
  | .seq a b, k, h => by
      by_cases ha : a.work = 0
      · simp only [CG.rdy, ha, ite_true] at h
        obtain ⟨b', hb⟩ := Take.exists b k h
        exact ⟨_, .seqR ha hb⟩
      · simp only [CG.rdy, ha, ite_false] at h
        obtain ⟨a', hb⟩ := Take.exists a k h
        exact ⟨_, .seqL ha hb⟩
  | .par a b, k, h => by
      simp only [CG.rdy] at h
      obtain ⟨a', h1⟩ := Take.exists a (min k a.rdy) (Nat.min_le_right _ _)
      obtain ⟨b', h2⟩ := Take.exists b (k - min k a.rdy) (by omega)
      have : min k a.rdy + (k - min k a.rdy) = k := by omega
      exact ⟨_, this ▸ Take.par h1 h2⟩

/-- **Greedy schedule of `g` on `P` processors in `t` rounds**: each round executes
`min P (rdy g)` ready operations, whichever ones. -/
inductive Sched (P : Nat) : CG → Nat → Prop
  | done : g.work = 0 → Sched P g 0
  | step : g.work ≠ 0 → Take (min P g.rdy) g g' → Sched P g' t → Sched P g (t + 1)

/-- **Brent's bound, exact form**: every greedy schedule on `P ≥ 1` processors of a graph of work
`W` and span `S` takes `t` rounds with `P * t + S <= W + P * S`. -/
theorem Sched.brent (hP : 0 < P) : Sched P g t → P * t + g.span ≤ g.work + P * g.span := by
  intro h
  induction h with
  | done hw => have := CG.span_eq_zero_of_work hw; simp [this]
  | @step g g' t hw htake _ ih =>
    have hk := htake.work
    have hspan := htake.span_le
    have hrdy := CG.rdy_pos g hw
    rw [Nat.mul_succ]
    by_cases hc : P ≤ g.rdy
    · -- a complete round: `P` operations executed
      have hm : min P g.rdy = P := Nat.min_eq_left hc
      rw [hm] at hk
      obtain ⟨d, hd⟩ : ∃ d, g.span = g'.span + d := ⟨g.span - g'.span, by omega⟩
      have hmul : P * g.span = P * g'.span + P * d := by rw [hd, Nat.mul_add]
      have hd1 : d ≤ P * d := Nat.le_mul_of_pos_left d hP
      omega
    · -- an incomplete round: every ready operation executed
      have hm : min P g.rdy = g.rdy := Nat.min_eq_right (by omega)
      rw [hm] at htake hk
      rcases htake.span_all rfl with h1 | h1
      · obtain ⟨e, he⟩ : ∃ e, g.span = g'.span + 1 + e := ⟨g.span - g'.span - 1, by omega⟩
        have hmul : P * g.span = P * g'.span + P + P * e := by
          rw [he, Nat.mul_add, Nat.mul_add, Nat.mul_one]
        have he1 : e ≤ P * e := Nat.le_mul_of_pos_left e hP
        omega
      · exact absurd h1 hw

/-- **Brent's theorem**: a greedy schedule on `P ≥ 1` processors takes at most `W / P + S` rounds. -/
theorem Sched.brent_div (hP : 0 < P) (h : Sched P g t) : t ≤ g.work / P + g.span := by
  have := h.brent hP
  have h2 : t * P ≤ g.work + g.span * P := by
    have : P * t ≤ g.work + P * g.span := by omega
    rw [Nat.mul_comm t P, Nat.mul_comm g.span P]; exact this
  have h3 : t ≤ (g.work + g.span * P) / P := (Nat.le_div_iff_mul_le hP).2 h2
  rwa [Nat.add_mul_div_right _ _ hP] at h3

/-- The sharper form `t <= (W - S) / P + S` (when `S <= W`, which always holds). -/
theorem Sched.brent_tight (hP : 0 < P) (h : Sched P g t) : t ≤ (g.work - g.span) / P + g.span := by
  have := h.brent hP
  have hs := g.span_le_work
  have h2 : t * P ≤ (g.work - g.span) + g.span * P := by
    have : P * t ≤ (g.work - g.span) + P * g.span := by
      have : P * t + g.span ≤ g.work + P * g.span := this
      omega
    rw [Nat.mul_comm t P, Nat.mul_comm g.span P]; exact this
  have h3 : t ≤ ((g.work - g.span) + g.span * P) / P := (Nat.le_div_iff_mul_le hP).2 h2
  rwa [Nat.add_mul_div_right _ _ hP] at h3

/-- A greedy schedule exists for every graph (the model is not vacuous).  The first argument bounds
the work and only serves the induction; use `Sched.exists hP _ _ (Nat.le_refl _)`. -/
theorem Sched.exists (hP : 0 < P) : ∀ (n : Nat) (g : CG), g.work ≤ n → ∃ t, Sched P g t
  | 0, g, h => ⟨0, .done (by omega)⟩
  | n + 1, g, h => by
      by_cases hw : g.work = 0
      · exact ⟨0, .done hw⟩
      · have hpos := CG.rdy_pos g hw
        obtain ⟨g', hg'⟩ := Take.exists g (min P g.rdy) (Nat.min_le_right _ _)
        have hk := hg'.work
        have : 0 < min P g.rdy := Nat.lt_min.2 ⟨hP, hpos⟩
        obtain ⟨t, ht⟩ := Sched.exists hP n g' (by omega)
        exact ⟨t + 1, .step hw hg' ht⟩

/-! ## Greedy is within a factor two of the best schedule -/

/-- Any schedule at all: each round executes `k` ready operations, `1 <= k <= P`, whichever. -/
inductive Run (P : Nat) : CG → Nat → Prop
  | done : g.work = 0 → Run P g 0
  | step : g.work ≠ 0 → 0 < k → k ≤ P → Take k g g' → Run P g' t → Run P g (t + 1)

/-- No schedule beats the longest chain. -/
theorem Run.span_le : Run P g t → g.span ≤ t := by
  intro h
  induction h with
  | done hw => simp [CG.span_eq_zero_of_work hw]
  | step _ _ _ htake _ ih => have := htake.span_ge; omega

/-- No schedule beats the work divided by the processors. -/
theorem Run.work_le : Run P g t → g.work ≤ P * t := by
  intro h
  induction h with
  | done hw => simp [hw]
  | step hw hk0 hkP htake _ ih =>
    have := htake.work
    rw [Nat.mul_succ]
    omega

/-- Every greedy schedule is a schedule. -/
theorem Sched.run (hP : 0 < P) : Sched P g t → Run P g t := by
  intro h
  induction h with
  | done hw => exact .done hw
  | step hw htake _ ih =>
    have hpos := CG.rdy_pos _ hw
    exact .step hw (Nat.lt_min.2 ⟨hP, hpos⟩) (Nat.min_le_left _ _) htake ih

/-- **Greedy is 2-competitive**: a greedy schedule takes at most twice as long as the best
schedule of the same graph on the same number of processors. -/
theorem Sched.two_competitive (hP : 0 < P) (hg : Sched P g t) (hr : Run P g t') : t ≤ 2 * t' := by
  have h1 := hg.brent_div hP
  have h2 := hr.span_le
  have h3 := hr.work_le
  have h4 : g.work / P ≤ t' := (Nat.div_le_iff_le_mul_add_pred hP).2 (by
    have : g.work ≤ t' * P := by rw [Nat.mul_comm]; exact h3
    omega)
  omega

end Noema.Cost
