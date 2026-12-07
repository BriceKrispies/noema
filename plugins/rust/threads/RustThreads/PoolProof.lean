import RustThreads.Pool
set_option linter.unusedSimpArgs false
namespace RustThreads.Pool

variable {A : Type}

/-- A worker's program, having last seen the cursor at `lo`. -/
def W (count : Nat) (f : Nat → A) (lo : Nat) : Thr (PSt A) :=
  workerFrom count (slotTask count f) cursorL lo (fun _ => .done)

/-- About to run `get_or_init` on slot `i`. -/
def initT (count : Nat) (f : Nat → A) (i : Nat) : Thr (PSt A) :=
  getOrInit (slotL i) (M.pure (f i)) (fun _ => W count f (i + 1))

/-- The initialiser has run: about to store `f i` in slot `i`. -/
def fillT (count : Nat) (f : Nat → A) (i : Nat) : Thr (PSt A) :=
  .step fun s => some (W count f (i + 1), (slotL i).set s (.full (f i)))

def wnext (count : Nat) (f : Nat → A) (lo i : Nat) : Thr (PSt A) :=
  (if _h : lo ≤ i ∧ i < count then M.bind (slotTask count f i) fun _ => workerFrom count (slotTask count f) cursorL (i + 1)
   else if i < count then M.stuck else M.pure ()) (fun _ => .done)

theorem W_eq (count : Nat) (f : Nat → A) (lo : Nat) :
    W count f lo = .step fun s => some (wnext count f lo s.cursor, { s with cursor := s.cursor + 1 }) := by
  unfold W
  rw [workerFrom]
  rfl

theorem wnext_take {count : Nat} {f : Nat → A} {lo i : Nat} (h1 : lo ≤ i) (h2 : i < count) :
    wnext count f lo i = initT count f i := by
  simp only [wnext, h1, h2, and_self, dite_true, slotTask, ite_true, M.bind, M.pure, initT, W]

theorem wnext_end {count : Nat} {f : Nat → A} {lo i : Nat} (h2 : ¬ i < count) : wnext count f lo i = .done := by
  simp [wnext, h2, M.pure]

theorem wnext_back {count : Nat} {f : Nat → A} {lo i : Nat} (h1 : ¬ lo ≤ i) (h2 : i < count) :
    wnext count f lo i = .step fun _ => none := by
  simp [wnext, h1, h2, M.stuck]

theorem initT_eq (count : Nat) (f : Nat → A) (i : Nat) :
    initT count f i = .step fun s =>
      match s.slots.getD i .empty with
      | .full _ => some (W count f (i + 1), s)
      | .busy => none
      | .empty => some (fillT count f i, (slotL i).set s .busy) := rfl


/-! ## List facts -/

theorem mem_set_of_ne {α : Type} {l : List α} {q : Nat} {x y z : α} (hy : y ∈ l) (hq : l[q]? = some z)
    (hne : y ≠ z) : y ∈ l.set q x := by
  obtain ⟨k, hk, hky⟩ := List.getElem_of_mem hy
  have hkq : q ≠ k := by
    intro h
    subst h
    rw [List.getElem?_eq_getElem hk] at hq
    exact hne (hky ▸ Option.some.inj hq)
  have : (l.set q x)[k]? = some y := by
    simp [List.getElem?_set, hkq, List.getElem?_eq_getElem hk, hky]
  exact List.mem_of_getElem? this

theorem mem_of_mem_set_ne {α : Type} {l : List α} {q : Nat} {x y : α} (h : y ∈ l.set q x) (hne : y ≠ x) : y ∈ l :=
  (List.mem_or_eq_of_mem_set h).resolve_right hne

theorem mem_set_self {α : Type} {l : List α} {q : Nat} {x : α} (hq : q < l.length) : x ∈ l.set q x := by
  have : (l.set q x)[q]? = some x := by simp [List.getElem?_set, hq]
  exact List.mem_of_getElem? this

/-! ## The threaded branch -/

/-- A worker's state: about to take an index (having seen the cursor at `lo`), about to run `get_or_init` on slot
`i`, about to store slot `i`, finished. -/
inductive WS where
  | take (lo : Nat)
  | init (i : Nat)
  | fill (i : Nat)
  | fin
  deriving DecidableEq

def concrW (count : Nat) (f : Nat → A) : WS → Thr (PSt A)
  | .take lo => W count f lo
  | .init i => initT count f i
  | .fill i => fillT count f i
  | .fin => .done

/-- The calling thread's state: about to open the scope, spawning (`j` threads still to spawn; with none left it
waits for the scope), finished. -/
inductive MS where
  | opening
  | spawning (j : Nat)
  | fin

def wk (count : Nat) (f : Nat → A) : M (PSt A) Unit := workerFrom count (slotTask count f) cursorL 0

def concrM (workers count : Nat) (f : Nat → A) : MS → Thr (PSt A)
  | .opening => program workers count f
  | .spawning j => spawnAll 1 (wk count f) j (fun _ => .wait 1 .done)
  | .fin => .done

def wth (count : Nat) (f : Nat → A) (p : Nat × WS) : Th (PSt A) := ⟨p.1, 1, concrW count f p.2⟩

def concr (workers count : Nat) (f : Nat → A) (ms : MS) (ws : List (Nat × WS)) : List (Th (PSt A)) :=
  ⟨0, 0, concrM workers count f ms⟩ :: ws.map (wth count f)

def MainOk (workers count : Nat) (c : Cfg (PSt A)) : MS → List (Nat × WS) → Prop
  | .opening, ws => ws = [] ∧ c.nextScope = 1
  | .spawning j, ws => j + ws.length = min workers count
  | .fin, ws => ws.length = min workers count ∧ ∀ p ∈ ws, p.2 = .fin

/-- The invariant of the threaded branch. -/
structure Good (workers count : Nat) (f : Nat → A) (c : Cfg (PSt A)) (ms : MS) (ws : List (Nat × WS)) : Prop where
  ths : c.ths = concr workers count f ms ws
  len : c.st.slots.length = count
  ok : ∀ i a, c.st.slots[i]? = some (.full a) → a = f i
  busy : ∀ i, c.st.slots[i]? = some .busy → ∃ t, (t, WS.fill i) ∈ ws
  empty : ∀ i, i < c.st.cursor → c.st.slots[i]? = some .empty → ∃ t, (t, WS.init i) ∈ ws
  fin : ∀ t, (t, WS.fin) ∈ ws → count ≤ c.st.cursor
  lo : ∀ t lo, (t, WS.take lo) ∈ ws → lo ≤ c.st.cursor
  held : ∀ t i, ((t, WS.init i) ∈ ws ∨ (t, WS.fill i) ∈ ws) → i < c.st.cursor
  main : MainOk workers count c ms ws

theorem program_threaded {workers count : Nat} {f : Nat → A} (h : ¬ (workers ≤ 1 ∨ count ≤ 1)) :
    program workers count f = .scope fun sid => spawnAll sid (wk count f) (min workers count) (fun _ => .wait sid .done) := by
  simp only [program, poolRun, h, ite_false, M.toThr, scope, wk]

theorem concrW_done {count : Nat} {f : Nat → A} {s : WS} (h : concrW count f s = .done) : s = .fin := by
  cases s with
  | take lo => rw [concrW, W_eq] at h; cases h
  | init i => rw [concrW, initT_eq] at h; cases h
  | fill i => cases h
  | fin => rfl

theorem concrM_done {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) {ms : MS}
    (h : concrM workers count f ms = .done) : ms = .fin := by
  cases ms with
  | opening => rw [concrM, program_threaded hb] at h; cases h
  | spawning j =>
    cases j with
    | zero => cases h
    | succ j => cases h
  | fin => rfl

theorem good_start {workers count : Nat} {f : Nat → A} :
    Good workers count f (start workers count f) .opening [] where
  ths := rfl
  len := by simp [start, Cfg.init]
  ok := by
    intro i a h
    simp only [start, Cfg.init, List.getElem?_replicate] at h
    split at h <;> cases h
  busy := by
    intro i h
    simp only [start, Cfg.init, List.getElem?_replicate] at h
    split at h <;> cases h
  empty := by intro i h; simp [start, Cfg.init] at h
  fin := by intro t h; cases h
  lo := by intro t lo h; cases h
  held := by intro t i h; simp at h
  main := ⟨rfl, rfl⟩


/-! ## A measure that falls at every move -/

def wW : WS → Nat
  | .take _ => 1
  | .init _ => 3
  | .fill _ => 2
  | .fin => 0

def mW (w : Nat) : MS → Nat
  | .opening => 2 * w + 2
  | .spawning j => 2 * j + 1
  | .fin => 0

def mu (workers count : Nat) (c : Cfg (PSt A)) (ms : MS) (ws : List (Nat × WS)) : Nat :=
  4 * (count - c.st.cursor) + mW (min workers count) ms + (ws.map fun p => wW p.2).sum

theorem sum_set {α : Type} (g : α → Nat) :
    ∀ {l : List α} {q : Nat} {y : α}, l[q]? = some y → ∀ x, ((l.set q x).map g).sum + g y = (l.map g).sum + g x
  | [], _, _, h, _ => by simp at h
  | a :: l, 0, y, h, x => by simp at h; subst h; simp; omega
  | a :: l, q + 1, y, h, x => by
    simp at h
    have := sum_set g h x
    simp only [List.set_cons_succ, List.map_cons, List.sum_cons]; omega

theorem mainOk_set {workers count : Nat} {c c' : Cfg (PSt A)} {ms : MS} {ws : List (Nat × WS)} {q t : Nat}
    {s s' : WS} (hm : MainOk workers count c ms ws) (hq : ws[q]? = some (t, s)) (hs : s ≠ .fin) :
    MainOk workers count c' ms (ws.set q (t, s')) := by
  cases ms with
  | opening => obtain ⟨h, _⟩ := hm; subst h; simp at hq
  | spawning j => simpa [MainOk] using hm
  | fin => exact absurd (hm.2 (t, s) (List.mem_of_getElem? hq)) hs

theorem worker_step {workers count : Nat} {f : Nat → A} {c c' : Cfg (PSt A)} {ms : MS} {ws : List (Nat × WS)}
    (hg : Good workers count f c ms ws) {q : Nat} (hs : stepAt c (q + 1) = some c') :
    ∃ ms' ws', Good workers count f c' ms' ws' ∧ mu workers count c' ms' ws' < mu workers count c ms ws := by
  have hths := hg.ths
  cases hq : ws[q]? with
  | none =>
    have : c.ths[q + 1]? = none := by rw [hths]; simp [concr, hq]
    simp [stepAt, this] at hs
  | some e =>
    obtain ⟨t, s⟩ := e
    have hmem : (t, s) ∈ ws := List.mem_of_getElem? hq
    have hql : q < ws.length := (List.getElem?_eq_some_iff.mp hq).1
    have h1 : c.ths[q + 1]? = some (wth count f (t, s)) := by rw [hths]; simp [concr, hq]
    have hset : ∀ s', c.ths.set (q + 1) { wth count f (t, s) with prog := concrW count f s' } =
        concr workers count f ms (ws.set q (t, s')) := by
      intro s'; rw [hths]; simp [concr, List.map_set, wth]
    -- an entry of `ws` other than the moving one is still there, and an entry of the new list other than the new
    -- one was there before
    have keep : ∀ s' y, y ∈ ws → y ≠ (t, s) → y ∈ ws.set q (t, s') := fun s' y hy hne => mem_set_of_ne hy hq hne
    have back : ∀ s' y, y ∈ ws.set q (t, s') → y ≠ (t, s') → y ∈ ws := fun s' y hy hne => mem_of_mem_set_ne hy hne
    cases s with
    | take lo =>
      have hlo : lo ≤ c.st.cursor := hg.lo t lo hmem
      simp only [stepAt, h1, wth, concrW, W_eq] at hs
      cases hs
      by_cases hlt : c.st.cursor < count
      · -- took index `cursor`: about to initialise its slot
        refine ⟨ms, ws.set q (t, .init c.st.cursor), ?_, by
          have hsum := sum_set (fun p : Nat × WS => wW p.2) hq (t, .init c.st.cursor)
          simp only [mu, wW, slotL] at hsum ⊢
          omega⟩
        have e := hset (.init c.st.cursor)
        simp only [concrW] at e
        refine { ths := ?_, len := hg.len, ok := hg.ok, busy := ?_, empty := ?_, fin := ?_, lo := ?_, held := ?_,
                 main := mainOk_set hg.main hq (by simp) }
        · simp only [wth] at e ⊢; rw [wnext_take hlo hlt]; exact e
        · intro i hi
          obtain ⟨t', h'⟩ := hg.busy i hi
          exact ⟨t', keep _ _ h' (by simp)⟩
        · intro i hi he
          by_cases hic : i = c.st.cursor
          · subst hic; exact ⟨t, mem_set_self hql⟩
          · obtain ⟨t', h'⟩ := hg.empty i (by simp at hi; omega) he
            exact ⟨t', keep _ _ h' (by simp)⟩
        · intro t' h'
          have := hg.fin t' (back _ _ h' (by simp))
          simp; omega
        · intro t' lo' h'
          have := hg.lo t' lo' (back _ _ h' (by simp))
          simp; omega
        · intro t' i h'
          simp only
          rcases h' with h' | h'
          · by_cases hn : (t', WS.init i) = (t, WS.init c.st.cursor)
            · simp at hn; omega
            · have := hg.held t' i (Or.inl (back _ _ h' hn)); omega
          · have := hg.held t' i (Or.inr (back _ _ h' (by simp))); omega
      · -- the cursor is past the end: the worker finishes
        refine ⟨ms, ws.set q (t, .fin), ?_, by
          have hsum := sum_set (fun p : Nat × WS => wW p.2) hq (t, .fin)
          simp only [mu, wW, slotL] at hsum ⊢
          omega⟩
        have e := hset .fin
        simp only [concrW] at e
        refine { ths := ?_, len := hg.len, ok := hg.ok, busy := ?_, empty := ?_, fin := ?_, lo := ?_, held := ?_,
                 main := mainOk_set hg.main hq (by simp) }
        · simp only [wth] at e ⊢; rw [wnext_end hlt]; exact e
        · intro i hi
          obtain ⟨t', h'⟩ := hg.busy i hi
          exact ⟨t', keep _ _ h' (by simp)⟩
        · intro i hi he
          by_cases hic : i < c.st.cursor
          · obtain ⟨t', h'⟩ := hg.empty i hic he
            exact ⟨t', keep _ _ h' (by simp)⟩
          · have h2 : i < c.st.slots.length := (List.getElem?_eq_some_iff.mp he).1
            rw [hg.len] at h2
            dsimp only at hi
            omega
        · intro _ _; simp; omega
        · intro t' lo' h'
          have := hg.lo t' lo' (back _ _ h' (by simp))
          simp; omega
        · intro t' i h'
          simp only
          rcases h' with h' | h'
          · have := hg.held t' i (Or.inl (back _ _ h' (by simp))); omega
          · have := hg.held t' i (Or.inr (back _ _ h' (by simp))); omega
    | init i =>
      have hic : i < c.st.cursor := hg.held t i (Or.inl hmem)
      simp only [stepAt, h1, wth, concrW, initT_eq] at hs
      cases hsl : c.st.slots.getD i .empty with
      | busy => rw [hsl] at hs; cases hs
      | full a =>
        rw [hsl] at hs
        cases hs
        refine ⟨ms, ws.set q (t, .take (i + 1)), ?_, by
          have hsum := sum_set (fun p : Nat × WS => wW p.2) hq (t, .take (i + 1))
          simp only [mu, wW, slotL] at hsum ⊢
          omega⟩
        have e := hset (.take (i + 1))
        simp only [concrW] at e
        have hfull : c.st.slots[i]? = some (.full a) := by
          rw [List.getD_eq_getElem?_getD] at hsl
          cases h : c.st.slots[i]? with
          | none => rw [h] at hsl; cases hsl
          | some v => rw [h] at hsl; simp at hsl; rw [hsl]
        refine { ths := e, len := hg.len, ok := hg.ok, busy := ?_, empty := ?_, fin := ?_, lo := ?_, held := ?_,
                 main := mainOk_set hg.main hq (by simp) }
        · intro j hj
          obtain ⟨t', h'⟩ := hg.busy j hj
          exact ⟨t', keep _ _ h' (by simp)⟩
        · intro j hj he
          obtain ⟨t', h'⟩ := hg.empty j hj he
          have hji : j ≠ i := by intro h; subst h; rw [hfull] at he; cases he
          exact ⟨t', keep _ _ h' (by simp [hji])⟩
        · intro t' h'
          exact hg.fin t' (back _ _ h' (by simp))
        · intro t' lo' h'
          by_cases hn : (t', WS.take lo') = (t, WS.take (i + 1))
          · simp at hn; dsimp only; omega
          · exact hg.lo t' lo' (back _ _ h' hn)
        · intro t' j h'
          rcases h' with h' | h'
          · exact hg.held t' j (Or.inl (back _ _ h' (by simp)))
          · exact hg.held t' j (Or.inr (back _ _ h' (by simp)))
      | empty =>
        rw [hsl] at hs
        cases hs
        refine ⟨ms, ws.set q (t, .fill i), ?_, by
          have hsum := sum_set (fun p : Nat × WS => wW p.2) hq (t, .fill i)
          simp only [mu, wW, slotL] at hsum ⊢
          omega⟩
        have e := hset (.fill i)
        simp only [concrW] at e
        refine { ths := e, len := ?_, ok := ?_, busy := ?_, empty := ?_, fin := ?_, lo := ?_, held := ?_,
                 main := mainOk_set hg.main hq (by simp) }
        · simp [slotL, hg.len]
        · intro j a h
          simp only [slotL, List.getElem?_set] at h
          split at h
          · split at h <;> cases h
          · exact hg.ok j a h
        · intro j h
          simp only [slotL, List.getElem?_set] at h
          split at h
          · rename_i hij; subst hij; exact ⟨t, mem_set_self hql⟩
          · obtain ⟨t', h'⟩ := hg.busy j h
            exact ⟨t', keep _ _ h' (by simp)⟩
        · intro j hj h
          simp only [slotL, List.getElem?_set] at h
          split at h
          · split at h <;> cases h
          · rename_i hij
            obtain ⟨t', h'⟩ := hg.empty j hj h
            exact ⟨t', keep _ _ h' (by simp; omega)⟩
        · intro t' h'
          exact hg.fin t' (back _ _ h' (by simp))
        · intro t' lo' h'
          exact hg.lo t' lo' (back _ _ h' (by simp))
        · intro t' j h'
          rcases h' with h' | h'
          · exact hg.held t' j (Or.inl (back _ _ h' (by simp)))
          · by_cases hn : (t', WS.fill j) = (t, WS.fill i)
            · simp at hn; obtain ⟨_, rfl⟩ := hn; exact hic
            · exact hg.held t' j (Or.inr (back _ _ h' hn))
    | fill i =>
      have hic : i < c.st.cursor := hg.held t i (Or.inr hmem)
      simp only [stepAt, h1, wth, concrW, fillT] at hs
      cases hs
      refine ⟨ms, ws.set q (t, .take (i + 1)), ?_, by
          have hsum := sum_set (fun p : Nat × WS => wW p.2) hq (t, .take (i + 1))
          simp only [mu, wW, slotL] at hsum ⊢
          omega⟩
      have e := hset (.take (i + 1))
      simp only [concrW] at e
      refine { ths := e, len := ?_, ok := ?_, busy := ?_, empty := ?_, fin := ?_, lo := ?_, held := ?_,
               main := mainOk_set hg.main hq (by simp) }
      · simp [slotL, hg.len]
      · intro j a h
        simp only [slotL, List.getElem?_set] at h
        split at h
        · rename_i hij; subst hij; split at h
          · cases h; rfl
          · cases h
        · exact hg.ok j a h
      · intro j h
        simp only [slotL, List.getElem?_set] at h
        split at h
        · split at h <;> cases h
        · rename_i hij
          obtain ⟨t', h'⟩ := hg.busy j h
          exact ⟨t', keep _ _ h' (by simp; omega)⟩
      · intro j hj h
        simp only [slotL, List.getElem?_set] at h
        split at h
        · split at h <;> cases h
        · obtain ⟨t', h'⟩ := hg.empty j hj h
          exact ⟨t', keep _ _ h' (by simp)⟩
      · intro t' h'
        exact hg.fin t' (back _ _ h' (by simp))
      · intro t' lo' h'
        by_cases hn : (t', WS.take lo') = (t, WS.take (i + 1))
        · simp at hn; simp only [slotL]; omega
        · exact hg.lo t' lo' (back _ _ h' hn)
      · intro t' j h'
        rcases h' with h' | h'
        · exact hg.held t' j (Or.inl (back _ _ h' (by simp)))
        · exact hg.held t' j (Or.inr (back _ _ h' (by simp)))
    | fin =>
      simp [stepAt, h1, wth, concrW] at hs


theorem main_step {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) {c c' : Cfg (PSt A)}
    {ms : MS} {ws : List (Nat × WS)} (hg : Good workers count f c ms ws) (hs : stepAt c 0 = some c') :
    ∃ ms' ws', Good workers count f c' ms' ws' ∧ mu workers count c' ms' ws' < mu workers count c ms ws := by
  have h0 : c.ths[0]? = some ⟨0, 0, concrM workers count f ms⟩ := by rw [hg.ths]; rfl
  cases ms with
  | opening =>
    obtain ⟨hw, hsc⟩ := hg.main
    subst hw
    simp only [stepAt, h0, concrM, program_threaded hb] at hs
    cases hs
    refine ⟨.spawning (min workers count), [], ?_, by simp [mu, mW]⟩
    refine { ths := ?_, len := hg.len, ok := hg.ok, busy := hg.busy, empty := hg.empty, fin := hg.fin, lo := hg.lo,
             held := hg.held, main := by simp [MainOk] }
    rw [hg.ths, hsc]
    rfl
  | spawning j =>
    cases j with
    | zero =>
      -- waiting: the scope's threads have all finished
      simp only [stepAt, h0, concrM, spawnAll, M.pure] at hs
      split at hs
      · rename_i hd
        cases hs
        have hall : ∀ p ∈ ws, p.2 = .fin := by
          intro p hp
          have hm : wth count f p ∈ c.ths := by rw [hg.ths]; simp [concr]; exact Or.inr ⟨p.1, p.2, hp, rfl⟩
          have := List.all_eq_true.mp hd _ hm
          simp [wth] at this
          exact concrW_done (isDone_iff.mp this)
        refine ⟨.fin, ws, ?_, by simp [mu, mW]⟩
        refine { ths := ?_, len := hg.len, ok := hg.ok, busy := hg.busy, empty := hg.empty, fin := hg.fin,
                 lo := hg.lo, held := hg.held, main := ⟨by simpa [MainOk] using hg.main, hall⟩ }
        rw [hg.ths]; rfl
      · cases hs
    | succ j =>
      simp only [stepAt, h0, concrM, spawnAll, M.bind, spawn] at hs
      cases hs
      refine ⟨.spawning j, ws ++ [(c.nextTid, .take 0)], ?_, by simp [mu, mW, wW]; omega⟩
      have keep : ∀ y, y ∈ ws → y ∈ ws ++ [(c.nextTid, .take 0)] := fun y hy => List.mem_append_left _ hy
      have back : ∀ y, y ∈ ws ++ [(c.nextTid, .take 0)] → y ≠ (c.nextTid, .take 0) → y ∈ ws := by
        intro y hy hne
        rcases List.mem_append.mp hy with h | h
        · exact h
        · simp at h; exact absurd h hne
      refine { ths := ?_, len := hg.len, ok := hg.ok, busy := ?_, empty := ?_, fin := ?_, lo := ?_, held := ?_,
               main := ?_ }
      · rw [hg.ths]; simp [concr, wth, concrW, W, M.toThr, wk]; rfl
      · intro i hi; obtain ⟨t, h⟩ := hg.busy i hi; exact ⟨t, keep _ h⟩
      · intro i hi he; obtain ⟨t, h⟩ := hg.empty i hi he; exact ⟨t, keep _ h⟩
      · intro t h; exact hg.fin t (back _ h (by simp))
      · intro t lo h
        by_cases hn : (t, WS.take lo) = (c.nextTid, .take 0)
        · simp at hn; omega
        · exact hg.lo t lo (back _ h hn)
      · intro t i h
        rcases h with h | h
        · exact hg.held t i (Or.inl (back _ h (by simp)))
        · exact hg.held t i (Or.inr (back _ h (by simp)))
      · have := hg.main
        simp only [MainOk, List.length_append, List.length_singleton] at this ⊢
        omega
  | fin => simp [stepAt, h0, concrM] at hs

theorem good_step {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) {c c' : Cfg (PSt A)}
    {ms : MS} {ws : List (Nat × WS)} (hg : Good workers count f c ms ws) (hs : Step c c') :
    ∃ ms' ws', Good workers count f c' ms' ws' ∧ mu workers count c' ms' ws' < mu workers count c ms ws := by
  obtain ⟨p, hp⟩ := hs
  cases p with
  | zero => exact main_step hb hg hp
  | succ q => exact worker_step hg hp

theorem good_steps {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) {c c' : Cfg (PSt A)}
    (h : Steps c c') : ∀ {ms ws}, Good workers count f c ms ws → ∃ ms' ws', Good workers count f c' ms' ws' := by
  induction h with
  | refl => intro ms ws hg; exact ⟨ms, ws, hg⟩
  | head s _ ih =>
    intro ms ws hg
    obtain ⟨ms1, ws1, hg1, _⟩ := good_step hb hg s
    exact ih hg1

/-- At the end of every interleaving of the threaded branch the slots hold `f 0 .. f (count - 1)`. -/
theorem good_terminal {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) {c : Cfg (PSt A)}
    {ms : MS} {ws : List (Nat × WS)} (hg : Good workers count f c ms ws) (ht : Terminal c) :
    result c = expected count f := by
  have hmain : concrM workers count f ms = .done := by
    have := ht ⟨0, 0, concrM workers count f ms⟩ (by rw [hg.ths]; simp [concr])
    exact this
  have hms := concrM_done hb hmain
  subst hms
  obtain ⟨hlen, hall⟩ := hg.main
  have hw : 0 < ws.length := by rw [hlen]; omega
  obtain ⟨p, hp⟩ : ∃ p, p ∈ ws := ⟨ws[0], List.getElem_mem hw⟩
  have hcur : count ≤ c.st.cursor := by
    have := hall p hp
    obtain ⟨t, s⟩ := p
    simp at this
    subst this
    exact hg.fin t hp
  apply List.ext_getElem?
  intro i
  simp only [result, expected, List.getElem?_map]
  by_cases hi : i < count
  · rw [List.getElem?_range hi]
    have hil : i < c.st.slots.length := by rw [hg.len]; exact hi
    cases hsl : c.st.slots[i]? with
    | none => rw [List.getElem?_eq_getElem hil] at hsl; cases hsl
    | some v =>
      cases v with
      | empty =>
        obtain ⟨t, h⟩ := hg.empty i (by omega) hsl
        have := hall _ h
        simp at this
      | busy =>
        obtain ⟨t, h⟩ := hg.busy i hsl
        have := hall _ h
        simp at this
      | full a =>
        rw [hg.ok i a hsl]
        rfl
  · have h1 : c.st.slots[i]? = none := by
      apply List.getElem?_eq_none
      rw [hg.len]; omega
    have h2 : (List.range count)[i]? = none := by
      apply List.getElem?_eq_none
      simp; omega
    rw [h1, h2]; rfl


/-! ## Every schedule ends, with every thread finished -/

theorem worker_moves {workers count : Nat} {f : Nat → A} {c : Cfg (PSt A)} {ms : MS} {ws : List (Nat × WS)}
    (hg : Good workers count f c ms ws) {q t : Nat} {s : WS} (hq : ws[q]? = some (t, s)) (hs : s ≠ .fin)
    (hnb : ∀ i, s = .init i → c.st.slots.getD i .empty ≠ .busy) : (stepAt c (q + 1)).isSome := by
  have h1 : c.ths[q + 1]? = some (wth count f (t, s)) := by rw [hg.ths]; simp [concr, hq]
  cases s with
  | take lo => simp [stepAt, h1, wth, concrW, W_eq]
  | init i =>
    have hn := hnb i rfl
    simp only [stepAt, h1, wth, concrW, initT_eq]
    cases hsl : c.st.slots.getD i .empty with
    | busy => exact absurd hsl hn
    | full a => rfl
    | empty => rfl
  | fill i => simp [stepAt, h1, wth, concrW, fillT]
  | fin => exact absurd rfl hs

theorem index_of_mem {α : Type} {l : List α} {x : α} (h : x ∈ l) : ∃ q : Nat, l[q]? = some x := by
  obtain ⟨q, hq, hx⟩ := List.getElem_of_mem h
  exact ⟨q, by rw [List.getElem?_eq_getElem hq, hx]⟩

/-- In the threaded branch, a configuration where not every thread has finished has a thread that can move. -/
theorem progress {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) {c : Cfg (PSt A)}
    {ms : MS} {ws : List (Nat × WS)} (hg : Good workers count f c ms ws) (ht : ¬ Terminal c) :
    ∃ p, (stepAt c p).isSome := by
  have h0 : c.ths[0]? = some ⟨0, 0, concrM workers count f ms⟩ := by rw [hg.ths]; rfl
  cases ms with
  | opening => exact ⟨0, by simp [stepAt, h0, concrM, program_threaded hb]⟩
  | spawning j =>
    cases j with
    | succ j => exact ⟨0, by simp [stepAt, h0, concrM, spawnAll, M.bind, spawn]⟩
    | zero =>
      cases hd : scopeDone c.ths 1 with
      | true => exact ⟨0, by simp [stepAt, h0, concrM, spawnAll, M.pure, hd]⟩
      | false =>
        obtain ⟨u, hu, hnu⟩ := List.all_eq_false.mp hd
        rw [hg.ths] at hu
        simp only [concr, List.mem_cons, List.mem_map] at hu
        rcases hu with hu | ⟨⟨t, s⟩, hp, hu⟩
        · subst hu; simp at hnu
        · subst hu
          have hs : s ≠ .fin := by intro h; subst h; simp [wth, concrW, Thr.isDone] at hnu
          obtain ⟨q, hq⟩ := index_of_mem hp
          cases s with
          | init i =>
            cases hbusy : c.st.slots.getD i .empty with
            | busy =>
              have hsl : c.st.slots[i]? = some .busy := by
                rw [List.getD_eq_getElem?_getD] at hbusy
                cases h : c.st.slots[i]? with
                | none => rw [h] at hbusy; cases hbusy
                | some v => rw [h] at hbusy; simp at hbusy; rw [hbusy]
              obtain ⟨t', h'⟩ := hg.busy i hsl
              obtain ⟨q', hq'⟩ := index_of_mem h'
              exact ⟨q' + 1, worker_moves hg hq' (by simp) (by simp)⟩
            | full a => exact ⟨q + 1, worker_moves hg hq hs (fun i' h => by cases h; rw [hbusy]; simp)⟩
            | empty => exact ⟨q + 1, worker_moves hg hq hs (fun i' h => by cases h; rw [hbusy]; simp)⟩
          | take lo => exact ⟨q + 1, worker_moves hg hq hs (by simp)⟩
          | fill i => exact ⟨q + 1, worker_moves hg hq hs (by simp)⟩
          | fin => exact absurd rfl hs
  | fin =>
    exfalso
    apply ht
    intro u hu
    rw [hg.ths] at hu
    simp only [concr, List.mem_cons, List.mem_map] at hu
    rcases hu with hu | ⟨p, hp, hu⟩
    · subst hu; rfl
    · subst hu; simp [wth, hg.main.2 p hp, concrW]

theorem getD_mem {α : Type} {e : α} {es : List α} (k : Nat) :
    (e :: es).getD (k % (es.length + 1)) e ∈ e :: es := by
  have hk : k % (es.length + 1) < (e :: es).length := by simp; exact Nat.mod_lt _ (by omega)
  rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hk]
  exact List.getElem_mem hk

/-- In the threaded branch, every schedule ends with every thread finished once the fuel exceeds the measure. -/
theorem run_ok_threaded {workers count : Nat} {f : Nat → A} (hb : ¬ (workers ≤ 1 ∨ count ≤ 1)) :
    ∀ (n : Nat) {c : Cfg (PSt A)} {ms : MS} {ws : List (Nat × WS)}, Good workers count f c ms ws →
      mu workers count c ms ws < n → ∀ sched, ∃ c', run n sched c = .ok c'
  | 0, _, _, _, _, hmu, _ => absurd hmu (Nat.not_lt_zero _)
  | n + 1, c, ms, ws, hg, hmu, sched => by
    by_cases ht : Terminal c
    · exact ⟨c, by simp [run, enabled_terminal ht, (terminal_iff c).mpr ht]⟩
    · obtain ⟨p, hp⟩ := progress hb hg ht
      have hpe : p ∈ enabled c := mem_enabled.mpr hp
      cases he : enabled c with
      | nil => rw [he] at hpe; cases hpe
      | cons e es =>
        have hi : (e :: es).getD (sched.headD 0 % (es.length + 1)) e ∈ enabled c := by
          rw [he]; exact getD_mem (sched.headD 0)
        obtain ⟨c', hc'⟩ := Option.isSome_iff_exists.mp (mem_enabled.mp hi)
        obtain ⟨ms', ws', hg', hmu'⟩ := good_step hb hg ⟨_, hc'⟩
        obtain ⟨c'', hr⟩ := run_ok_threaded hb n hg' (by omega) sched.tail
        refine ⟨c'', ?_⟩
        simp only [run, he]
        rw [hc']
        exact hr

/-! ## The sequential branch (one worker, or at most one index) -/

/-- Running `task(j) .. task(count - 1)` in order on the calling thread. -/
def Q (count : Nat) (f : Nat → A) (j : Nat) : Thr (PSt A) :=
  seqAll (slotTask count f) (List.range' j (count - j)) (fun _ => .done)

def initG (f : Nat → A) (i : Nat) (r : Thr (PSt A)) : Thr (PSt A) := getOrInit (slotL i) (M.pure (f i)) (fun _ => r)

def fillG (f : Nat → A) (i : Nat) (r : Thr (PSt A)) : Thr (PSt A) :=
  .step fun s => some (r, (slotL i).set s (.full (f i)))

theorem initG_eq (f : Nat → A) (i : Nat) (r : Thr (PSt A)) :
    initG f i r = .step fun s =>
      match s.slots.getD i .empty with
      | .full _ => some (r, s)
      | .busy => none
      | .empty => some (fillG f i r, (slotL i).set s .busy) := rfl

theorem Q_lt {count : Nat} {f : Nat → A} {j : Nat} (h : j < count) : Q count f j = initG f j (Q count f (j + 1)) := by
  have : count - j = (count - (j + 1)) + 1 := by omega
  simp only [Q, this, List.range'_succ, seqAll, M.bind, slotTask, h, ite_true, M.pure, initG]

theorem Q_end {count : Nat} {f : Nat → A} : Q count f count = .done := by
  simp [Q, seqAll, M.pure]

theorem program_seq {workers count : Nat} {f : Nat → A} (h : workers ≤ 1 ∨ count ≤ 1) :
    program workers count f = Q count f 0 := by
  simp only [program, poolRun, h, ite_true, M.toThr, Q, Nat.sub_zero, List.range_eq_range']

inductive SS where
  | next (j : Nat)
  | filling (j : Nat)

def concrS (count : Nat) (f : Nat → A) : SS → Thr (PSt A)
  | .next j => Q count f j
  | .filling j => fillG f j (Q count f (j + 1))

def slotsAt (count : Nat) (f : Nat → A) (slots : List (Once A)) : SS → Prop
  | .next j => j ≤ count ∧ ∀ k, k < count → slots[k]? = some (if k < j then .full (f k) else .empty)
  | .filling j => j < count ∧
      ∀ k, k < count → slots[k]? = some (if k < j then .full (f k) else if k = j then .busy else .empty)

structure SGood (count : Nat) (f : Nat → A) (c : Cfg (PSt A)) (ss : SS) : Prop where
  ths : c.ths = [⟨0, 0, concrS count f ss⟩]
  len : c.st.slots.length = count
  slots : slotsAt count f c.st.slots ss

theorem sgood_start {workers count : Nat} {f : Nat → A} (h : workers ≤ 1 ∨ count ≤ 1) :
    SGood count f (start workers count f) (.next 0) where
  ths := by simp [start, Cfg.init, concrS, program_seq h]
  len := by simp [start, Cfg.init]
  slots := ⟨Nat.zero_le _, fun k hk => by simp [start, Cfg.init, List.getElem?_replicate, hk]⟩

def smu (count : Nat) : SS → Nat
  | .next j => 2 * (count - j) + 1
  | .filling j => 2 * (count - j)

theorem sgood_step {count : Nat} {f : Nat → A} {c c' : Cfg (PSt A)} {ss : SS} (hg : SGood count f c ss)
    (hs : Step c c') : ∃ ss', SGood count f c' ss' ∧ smu count ss' < smu count ss := by
  obtain ⟨p, hp⟩ := hs
  cases p with
  | succ q => have : c.ths[q + 1]? = none := by rw [hg.ths]; simp
              simp [stepAt, this] at hp
  | zero =>
    have h0 : c.ths[0]? = some ⟨0, 0, concrS count f ss⟩ := by rw [hg.ths]; rfl
    cases ss with
    | next j =>
      obtain ⟨hj, hsl⟩ := hg.slots
      by_cases hjc : j < count
      · have hempty : c.st.slots.getD j .empty = .empty := by
          rw [List.getD_eq_getElem?_getD, hsl j hjc]; simp
        simp only [stepAt, h0, concrS, Q_lt hjc, initG_eq] at hp
        rw [hempty] at hp
        cases hp
        refine ⟨.filling j, { ths := ?_, len := ?_, slots := ⟨hjc, ?_⟩ }, by simp [smu]⟩
        · rw [hg.ths]; rfl
        · simp [slotL, hg.len]
        · intro k hk
          simp only [slotL, List.getElem?_set, hg.len, hjc, ite_true]
          by_cases hkj : k = j
          · subst hkj; simp
          · have : ¬ j = k := fun h => hkj h.symm
            simp only [this, ite_false, hsl k hk, hkj]
      · have : j = count := by omega
        subst this
        simp [stepAt, h0, concrS, Q_end] at hp
    | filling j =>
      obtain ⟨hjc, hsl⟩ := hg.slots
      simp only [stepAt, h0, concrS, fillG] at hp
      cases hp
      refine ⟨.next (j + 1), { ths := ?_, len := ?_, slots := ⟨hjc, ?_⟩ }, by simp [smu]; omega⟩
      · rw [hg.ths]; rfl
      · simp [slotL, hg.len]
      · intro k hk
        simp only [slotL, List.getElem?_set, hg.len, hjc, ite_true]
        by_cases hkj : k = j
        · subst hkj; simp
        · have : ¬ j = k := fun h => hkj h.symm
          simp only [this, ite_false, hsl k hk, hkj]
          by_cases hkl : k < j
          · simp [hkl, Nat.lt_succ_of_lt hkl]
          · have : ¬ k < j + 1 := by omega
            simp [hkl, this]

theorem sgood_steps {count : Nat} {f : Nat → A} {c c' : Cfg (PSt A)} (h : Steps c c') :
    ∀ {ss}, SGood count f c ss → ∃ ss', SGood count f c' ss' := by
  induction h with
  | refl => intro ss hg; exact ⟨ss, hg⟩
  | head s _ ih =>
    intro ss hg
    obtain ⟨ss1, hg1, _⟩ := sgood_step hg s
    exact ih hg1

theorem sgood_terminal {count : Nat} {f : Nat → A} {c : Cfg (PSt A)} {ss : SS} (hg : SGood count f c ss)
    (ht : Terminal c) : result c = expected count f := by
  have hd : concrS count f ss = .done := ht ⟨0, 0, concrS count f ss⟩ (by rw [hg.ths]; simp)
  cases ss with
  | filling j => cases hd
  | next j =>
    obtain ⟨hj, hsl⟩ := hg.slots
    have hjc : j = count := by
      by_cases h : j < count
      · simp only [concrS, Q_lt h, initG_eq] at hd; cases hd
      · omega
    subst hjc
    apply List.ext_getElem?
    intro i
    simp only [result, expected, List.getElem?_map]
    by_cases hi : i < j
    · rw [hsl i hi, List.getElem?_range hi]; simp [hi, Once.toOption]
    · have h1 : c.st.slots[i]? = none := by apply List.getElem?_eq_none; rw [hg.len]; omega
      have h2 : (List.range j)[i]? = none := by apply List.getElem?_eq_none; simp; omega
      rw [h1, h2]; rfl


theorem sprogress {count : Nat} {f : Nat → A} {c : Cfg (PSt A)} {ss : SS} (hg : SGood count f c ss)
    (ht : ¬ Terminal c) : (stepAt c 0).isSome := by
  have h0 : c.ths[0]? = some ⟨0, 0, concrS count f ss⟩ := by rw [hg.ths]; rfl
  cases ss with
  | filling j => simp [stepAt, h0, concrS, fillG]
  | next j =>
    obtain ⟨hj, hsl⟩ := hg.slots
    by_cases hjc : j < count
    · have hempty : c.st.slots.getD j .empty = .empty := by
        rw [List.getD_eq_getElem?_getD, hsl j hjc]; simp
      simp only [stepAt, h0, concrS, Q_lt hjc, initG_eq]
      rw [hempty]; rfl
    · exfalso; apply ht
      have : j = count := by omega
      subst this
      intro u hu
      rw [hg.ths] at hu
      simp at hu
      subst hu
      exact Q_end

theorem run_ok_seq {count : Nat} {f : Nat → A} :
    ∀ (n : Nat) {c : Cfg (PSt A)} {ss : SS}, SGood count f c ss → smu count ss < n →
      ∀ sched, ∃ c', run n sched c = .ok c'
  | 0, _, _, _, hmu, _ => absurd hmu (Nat.not_lt_zero _)
  | n + 1, c, ss, hg, hmu, sched => by
    by_cases ht : Terminal c
    · exact ⟨c, by simp [run, enabled_terminal ht, (terminal_iff c).mpr ht]⟩
    · have hpe : 0 ∈ enabled c := mem_enabled.mpr (sprogress hg ht)
      cases he : enabled c with
      | nil => rw [he] at hpe; cases hpe
      | cons e es =>
        have hi : (e :: es).getD (sched.headD 0 % (es.length + 1)) e ∈ enabled c := by
          rw [he]; exact getD_mem (sched.headD 0)
        obtain ⟨c', hc'⟩ := Option.isSome_iff_exists.mp (mem_enabled.mp hi)
        obtain ⟨ss', hg', hmu'⟩ := sgood_step hg ⟨_, hc'⟩
        obtain ⟨c'', hr⟩ := run_ok_seq n hg' (by omega) sched.tail
        refine ⟨c'', ?_⟩
        simp only [run, he]
        rw [hc']
        exact hr

/-! ## The results -/

/-- **Schedule independence of `map_indexed` over nyn's pool**: for every worker count, every count and every task
`f` that writes only its own slot, every interleaving that ends with all threads finished reads back the slots
`[some (f 0), .., some (f (count - 1))]`. -/
theorem schedule_independent (workers count : Nat) (f : Nat → A) {c : Cfg (PSt A)}
    (h : Steps (start workers count f) c) (ht : Terminal c) : result c = expected count f := by
  by_cases hb : workers ≤ 1 ∨ count ≤ 1
  · obtain ⟨ss, hg⟩ := sgood_steps h (sgood_start hb)
    exact sgood_terminal hg ht
  · obtain ⟨ms, ws, hg⟩ := good_steps hb h good_start
    exact good_terminal hb hg ht

/-- **Every schedule ends, and with that answer**: for every schedule there is a fuel at which the run ends with every
thread finished (no interleaving deadlocks or runs for ever), and what it reads back is the sequential answer. -/
theorem every_schedule_answers (workers count : Nat) (f : Nat → A) (sched : List Nat) :
    ∃ n c, run n sched (start workers count f) = .ok c ∧ result c = expected count f := by
  by_cases hb : workers ≤ 1 ∨ count ≤ 1
  · obtain ⟨c, hr⟩ := run_ok_seq (smu count (.next 0) + 1) (sgood_start (f := f) hb) (by omega) sched
    exact ⟨_, c, hr, schedule_independent workers count f (run_sound _ _ _ _ hr).1 (run_sound _ _ _ _ hr).2⟩
  · have hg := good_start (workers := workers) (count := count) (f := f)
    obtain ⟨c, hr⟩ := run_ok_threaded hb (mu workers count (start workers count f) .opening [] + 1) hg (by omega) sched
    exact ⟨_, c, hr, schedule_independent workers count f (run_sound _ _ _ _ hr).1 (run_sound _ _ _ _ hr).2⟩

/-- The sequential schedule gives the same answer as any other. -/
theorem sequential_answer (workers count : Nat) (f : Nat → A) :
    ∃ n c, run n sequential (start workers count f) = .ok c ∧ result c = expected count f :=
  every_schedule_answers workers count f sequential

end RustThreads.Pool
