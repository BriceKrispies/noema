import Noema.Compile.IR
import Noema.Core.Typing
import Noema.Graph.Object
/-!
# Lowering kernel programs to the IR

`lower s entry` closure-converts and erases types:

* every definition of the snapshot becomes a global (index = position in `defNames s`);
* every `fn` becomes a lifted function in the table and a `mkClo` at its site;
* `ref d targs` becomes `global g` with `names[g] = d` (types erased).

The declarative relation `LowE prog e e'` ("IR expression `e'` is a lowering of kernel
expression `e` in IR program `prog`") is what the simulation proof uses;
`lower_sound` shows the executable lowering produces it, `lower_complete` shows the
lowering succeeds on well-typed programs.
-/
namespace Noema.Compile

open Noema

/-- Lowering diagnostics. -/
inductive Diag where
  /-- A reference to an identity that is not a definition of the snapshot. -/
  | unknownDef (d : DefId)
  deriving Repr, DecidableEq, Inhabited

/-! ## The lowering relation -/

mutual
inductive LowE (prog : IRProgram) : Expr → IRExpr → Prop
  | var : LowE prog (.var i) (.var i)
  | lit : LowE prog (.lit l) (.lit l)
  | fn : prog.funs[f]? = some fn → LowE prog b fn.body → LowE prog (.fn dom L cod b) (.mkClo f)
  | app : LowE prog f f' → LowE prog a a' → LowE prog (.app f a) (.app f' a')
  | letE : LowE prog v v' → LowE prog b b' → LowE prog (.letE v b) (.letE v' b')
  | ref : prog.globals[g]? = some gl → gl.name = d → LowE prog (.ref d targs) (.global g)
  | con : LowEs prog args args' → LowE prog (.con t targs k args) (.con t k args')
  | case : LowE prog s s' → LowEs prog alts alts' → LowE prog (.case s alts) (.case s' alts')
  | prim : LowEs prog args args' → LowE prog (.prim p args) (.prim p.erase args')
  | ite : LowE prog c c' → LowE prog t t' → LowE prog e e' → LowE prog (.ite c t e) (.ite c' t' e')
  | perform : LowE prog a a' → LowE prog (.perform op a) (.perform op a')
  | fail : LowE prog (.fail ty m) (.fail m)
inductive LowEs (prog : IRProgram) : List Expr → List IRExpr → Prop
  | nil : LowEs prog [] []
  | cons : LowE prog e e' → LowEs prog es es' → LowEs prog (e :: es) (e' :: es')
end

theorem LowEs.getElem? : ∀ {es : List Expr} {es' : List IRExpr} {i : Nat}, LowEs prog es es' →
    (es[i]? = none ∧ es'[i]? = none) ∨ ∃ e e', es[i]? = some e ∧ es'[i]? = some e' ∧ LowE prog e e'
  | _, _, _, .nil => by simp
  | _, _, 0, .cons h _ => by simp; exact h
  | _, _, i + 1, .cons _ hs => by simpa using LowEs.getElem? (i := i) hs

/-! Type erasure: instantiating type parameters does not change the lowering.  This is
the formal content of "the kernel machine is type-erasing": `step` never inspects a
type (`fn`, `ref`, `con`, `fail` drop their type annotations), so one IR body serves
every instantiation of a generic definition. -/
mutual
theorem LowE.substTy (σ : List Ty) : LowE prog e e' → LowE prog (e.substTy σ) e'
  | .var => .var
  | .lit => .lit
  | .fn h hb => .fn h (hb.substTy σ)
  | .app hf ha => .app (hf.substTy σ) (ha.substTy σ)
  | .letE hv hb => .letE (hv.substTy σ) (hb.substTy σ)
  | .ref h1 h2 => .ref h1 h2
  | .con h => .con (h.substTy σ)
  | .case hs ha => .case (hs.substTy σ) (ha.substTy σ)
  | .prim (p := p) h => by
    have := LowE.prim (p := p.substTy σ) (h.substTy σ)
    rw [Prim.erase_substTy] at this
    exact this
  | .ite hc ht he => .ite (hc.substTy σ) (ht.substTy σ) (he.substTy σ)
  | .perform h => .perform (h.substTy σ)
  | .fail => .fail
theorem LowEs.substTy (σ : List Ty) : LowEs prog es es' → LowEs prog (Expr.substTyList σ es) es'
  | .nil => .nil
  | .cons h hs => .cons (h.substTy σ) (hs.substTy σ)
end

/-- The IR program implements the kernel program's definitions: global `g` is named by
a definition whose body lowers to the global's body. -/
abbrev ProgRel (P : Program) (prog : IRProgram) : Prop :=
  ∀ (g : Nat) (gl : IRGlobal), prog.globals[g]? = some gl → ∃ dd, P.def? gl.name = some dd ∧ LowE prog dd.body gl.body

/-! ## The executable lowering -/

/-- Position of `d` in a list of identities. -/
def lookupIdx (d : DefId) : List DefId → Option Nat
  | [] => none
  | x :: xs => if x = d then some 0 else (lookupIdx d xs).map (· + 1)

theorem lookupIdx_some : ∀ {xs : List DefId} {i : Nat}, lookupIdx d xs = some i → xs[i]? = some d
  | [], _, h => by simp [lookupIdx] at h
  | x :: xs, i, h => by
    simp only [lookupIdx] at h
    split at h
    · next hx => cases h; simp [hx]
    · cases hj : lookupIdx d xs with
      | none => rw [hj] at h; cases h
      | some j => rw [hj] at h; cases h; simpa using lookupIdx_some hj

theorem lookupIdx_mem : ∀ {xs : List DefId}, d ∈ xs → ∃ i, lookupIdx d xs = some i
  | [], h => by simp at h
  | x :: xs, h => by
    simp only [lookupIdx]
    split
    · exact ⟨0, rfl⟩
    · next hx =>
      have : d ∈ xs := by
        rcases List.mem_cons.mp h with h | h
        · exact absurd h.symm hx
        · exact h
      obtain ⟨i, hi⟩ := lookupIdx_mem this
      exact ⟨i + 1, by rw [hi]; rfl⟩

mutual
/-- Lower an expression, appending lifted functions to the table `fs`. -/
def lowerE (names : List DefId) : Expr → List IRFun → Except Diag (IRExpr × List IRFun)
  | .var i, fs => .ok (.var i, fs)
  | .lit l, fs => .ok (.lit l, fs)
  | .fn _ _ _ b, fs =>
    match lowerE names b fs with
    | .error d => .error d
    | .ok (b', fs1) => .ok (.mkClo fs1.length, fs1 ++ [⟨b'⟩])
  | .app f a, fs =>
    match lowerE names f fs with
    | .error d => .error d
    | .ok (f', fs1) =>
      match lowerE names a fs1 with
      | .error d => .error d
      | .ok (a', fs2) => .ok (.app f' a', fs2)
  | .letE v b, fs =>
    match lowerE names v fs with
    | .error d => .error d
    | .ok (v', fs1) =>
      match lowerE names b fs1 with
      | .error d => .error d
      | .ok (b', fs2) => .ok (.letE v' b', fs2)
  | .ref d _, fs =>
    match lookupIdx d names with
    | some g => .ok (.global g, fs)
    | none => .error (.unknownDef d)
  | .con t _ k args, fs =>
    match lowerEs names args fs with
    | .error d => .error d
    | .ok (args', fs1) => .ok (.con t k args', fs1)
  | .case s alts, fs =>
    match lowerE names s fs with
    | .error d => .error d
    | .ok (s', fs1) =>
      match lowerEs names alts fs1 with
      | .error d => .error d
      | .ok (alts', fs2) => .ok (.case s' alts', fs2)
  | .prim p args, fs =>
    match lowerEs names args fs with
    | .error d => .error d
    | .ok (args', fs1) => .ok (.prim p.erase args', fs1)
  | .ite c t e, fs =>
    match lowerE names c fs with
    | .error d => .error d
    | .ok (c', fs1) =>
      match lowerE names t fs1 with
      | .error d => .error d
      | .ok (t', fs2) =>
        match lowerE names e fs2 with
        | .error d => .error d
        | .ok (e', fs3) => .ok (.ite c' t' e', fs3)
  | .perform op a, fs =>
    match lowerE names a fs with
    | .error d => .error d
    | .ok (a', fs1) => .ok (.perform op a', fs1)
  | .fail _ m, fs => .ok (.fail m, fs)
def lowerEs (names : List DefId) : List Expr → List IRFun → Except Diag (List IRExpr × List IRFun)
  | [], fs => .ok ([], fs)
  | e :: es, fs =>
    match lowerE names e fs with
    | .error d => .error d
    | .ok (e', fs1) =>
      match lowerEs names es fs1 with
      | .error d => .error d
      | .ok (es', fs2) => .ok (e' :: es', fs2)
end

/-- Lower the bodies of the definitions `ds` (in order). -/
def lowerGlobals (names : List DefId) (P : Program) :
    List DefId → List IRFun → Except Diag (List IRGlobal × List IRFun)
  | [], fs => .ok ([], fs)
  | d :: ds, fs =>
    match P.def? d with
    | none => .error (.unknownDef d)
    | some dd =>
      match lowerE names dd.body fs with
      | .error e => .error e
      | .ok (b, fs1) =>
        match lowerGlobals names P ds fs1 with
        | .error e => .error e
        | .ok (gs, fs2) => .ok (⟨d, b⟩ :: gs, fs2)

/-- The definitions of a snapshot, in canonical (key) order. -/
def defNames (s : Snapshot) : List DefId :=
  (s.entries.map Prod.fst).filter fun k => (s.toProgram.def? k).isSome

/-- Lower a snapshot and an entry expression to an IR program.  Every definition of the
snapshot becomes a global (so recursive and mutually recursive definitions are plain
indices into the global table). -/
def lower (s : Snapshot) (entry : Expr) : Except Diag IRProgram :=
  let names := defNames s
  match lowerGlobals names s.toProgram names [] with
  | .error d => .error d
  | .ok (gs, fs1) =>
    match lowerE names entry fs1 with
    | .error d => .error d
    | .ok (e', fs2) => .ok { funs := fs2, globals := gs, entry := e' }

/-! ## Soundness of the executable lowering -/

/-- Global `i` of `prog` is named `names[i]`. -/
abbrev GlobOk (names : List DefId) (prog : IRProgram) : Prop :=
  ∀ (i : Nat) (d : DefId), names[i]? = some d → ∃ gl : IRGlobal, prog.globals[i]? = some gl ∧ gl.name = d

theorem prefix_getElem? {l₁ l₂ : List α} (h : l₁ <+: l₂) {i : Nat} {x : α} (hx : l₁[i]? = some x) :
    l₂[i]? = some x := by
  obtain ⟨t, rfl⟩ := h
  have hi : i < l₁.length := by
    false_or_by_contra
    rw [List.getElem?_eq_none (by omega)] at hx; cases hx
  rw [List.getElem?_append_left hi]; exact hx

/-- What lowering one expression guarantees: the table only grows, and in every final
program extending the table (with correctly named globals) the result is a lowering of
the input and every new table entry is the lowering of some kernel expression. -/
abbrev LowerOk (names : List DefId) (fs : List IRFun) (r : α × List IRFun) (rel : IRProgram → α → Prop) : Prop :=
  fs <+: r.2 ∧ ∀ prog, r.2 <+: prog.funs → GlobOk names prog →
    rel prog r.1 ∧ ∀ fn ∈ r.2, fn ∈ fs ∨ ∃ src, LowE prog src fn.body

theorem LowerOk.chain {fs fs1 fs2 : List IRFun}
    (h1p : fs <+: fs1) (h1 : ∀ prog, fs1 <+: prog.funs → GlobOk names prog → ∀ fn ∈ fs1, fn ∈ fs ∨ ∃ src, LowE prog src fn.body)
    (h2p : fs1 <+: fs2) (h2 : ∀ prog, fs2 <+: prog.funs → GlobOk names prog → ∀ fn ∈ fs2, fn ∈ fs1 ∨ ∃ src, LowE prog src fn.body) :
    fs <+: fs2 ∧ ∀ prog, fs2 <+: prog.funs → GlobOk names prog → ∀ fn ∈ fs2, fn ∈ fs ∨ ∃ src, LowE prog src fn.body := by
  refine ⟨h1p.trans h2p, fun prog hp hg fn hfn => ?_⟩
  rcases h2 prog hp hg fn hfn with h | h
  · exact h1 prog (h2p.trans hp) hg fn h
  · exact .inr h

mutual
theorem lowerE_sound (names : List DefId) : (e : Expr) → ∀ fs r, lowerE names e fs = .ok r →
    LowerOk names fs r (fun prog e' => LowE prog e e')
  | .var i, fs, r, h => by
    simp only [lowerE] at h; cases h
    exact ⟨List.prefix_refl _, fun _ _ _ => ⟨.var, fun fn h => .inl h⟩⟩
  | .lit l, fs, r, h => by
    simp only [lowerE] at h; cases h
    exact ⟨List.prefix_refl _, fun _ _ _ => ⟨.lit, fun fn h => .inl h⟩⟩
  | .fail ty m, fs, r, h => by
    simp only [lowerE] at h; cases h
    exact ⟨List.prefix_refl _, fun _ _ _ => ⟨.fail, fun fn h => .inl h⟩⟩
  | .ref d ts, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · next g hg =>
      cases h
      refine ⟨List.prefix_refl _, fun prog _ hG => ⟨?_, fun fn h => .inl h⟩⟩
      obtain ⟨gl, h1, h2⟩ := hG g d (lookupIdx_some hg)
      exact .ref h1 h2
    · cases h
  | .fn dom L cod b, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next b' fs1 hb =>
      cases h
      obtain ⟨hp, hb⟩ := lowerE_sound names b fs _ hb
      refine ⟨hp.trans (List.prefix_append _ _), fun prog hpp hG => ?_⟩
      have hp1 : fs1 <+: prog.funs := (List.prefix_append _ _).trans hpp
      obtain ⟨hl, ht⟩ := hb prog hp1 hG
      refine ⟨.fn (fn := ⟨b'⟩) (prefix_getElem? hpp (by simp)) hl, fun fn hfn => ?_⟩
      rcases List.mem_append.mp hfn with h | h
      · exact ht fn h
      · simp at h; subst h; exact .inr ⟨b, hl⟩
  | .app f a, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next f' fs1 hf =>
      split at h
      · cases h
      · next a' fs2 ha =>
        cases h
        obtain ⟨hp1, h1⟩ := lowerE_sound names f fs _ hf
        obtain ⟨hp2, h2⟩ := lowerE_sound names a fs1 _ ha
        obtain ⟨hp, ht⟩ := LowerOk.chain hp1 (fun p hp hg => (h1 p hp hg).2) hp2 (fun p hp hg => (h2 p hp hg).2)
        exact ⟨hp, fun prog hpp hG =>
          ⟨.app (h1 prog (hp2.trans hpp) hG).1 (h2 prog hpp hG).1, ht prog hpp hG⟩⟩
  | .letE v b, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next v' fs1 hv =>
      split at h
      · cases h
      · next b' fs2 hb =>
        cases h
        obtain ⟨hp1, h1⟩ := lowerE_sound names v fs _ hv
        obtain ⟨hp2, h2⟩ := lowerE_sound names b fs1 _ hb
        obtain ⟨hp, ht⟩ := LowerOk.chain hp1 (fun p hp hg => (h1 p hp hg).2) hp2 (fun p hp hg => (h2 p hp hg).2)
        exact ⟨hp, fun prog hpp hG =>
          ⟨.letE (h1 prog (hp2.trans hpp) hG).1 (h2 prog hpp hG).1, ht prog hpp hG⟩⟩
  | .con t ts k args, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next args' fs1 ha =>
      cases h
      obtain ⟨hp, h1⟩ := lowerEs_sound names args fs _ ha
      exact ⟨hp, fun prog hpp hG => ⟨.con (h1 prog hpp hG).1, (h1 prog hpp hG).2⟩⟩
  | .prim p args, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next args' fs1 ha =>
      cases h
      obtain ⟨hp, h1⟩ := lowerEs_sound names args fs _ ha
      exact ⟨hp, fun prog hpp hG => ⟨.prim (h1 prog hpp hG).1, (h1 prog hpp hG).2⟩⟩
  | .case s alts, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next s' fs1 hs =>
      split at h
      · cases h
      · next alts' fs2 ha =>
        cases h
        obtain ⟨hp1, h1⟩ := lowerE_sound names s fs _ hs
        obtain ⟨hp2, h2⟩ := lowerEs_sound names alts fs1 _ ha
        obtain ⟨hp, ht⟩ := LowerOk.chain hp1 (fun p hp hg => (h1 p hp hg).2) hp2 (fun p hp hg => (h2 p hp hg).2)
        exact ⟨hp, fun prog hpp hG =>
          ⟨.case (h1 prog (hp2.trans hpp) hG).1 (h2 prog hpp hG).1, ht prog hpp hG⟩⟩
  | .ite c t e, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next c' fs1 hc =>
      split at h
      · cases h
      · next t' fs2 ht =>
        split at h
        · cases h
        · next e' fs3 he =>
          cases h
          obtain ⟨hp1, h1⟩ := lowerE_sound names c fs _ hc
          obtain ⟨hp2, h2⟩ := lowerE_sound names t fs1 _ ht
          obtain ⟨hp3, h3⟩ := lowerE_sound names e fs2 _ he
          obtain ⟨hp12, ht12⟩ := LowerOk.chain hp1 (fun p hp hg => (h1 p hp hg).2) hp2 (fun p hp hg => (h2 p hp hg).2)
          obtain ⟨hp, htt⟩ := LowerOk.chain hp12 ht12 hp3 (fun p hp hg => (h3 p hp hg).2)
          exact ⟨hp, fun prog hpp hG =>
            ⟨.ite (h1 prog ((hp2.trans hp3).trans hpp) hG).1 (h2 prog (hp3.trans hpp) hG).1
              (h3 prog hpp hG).1, htt prog hpp hG⟩⟩
  | .perform op a, fs, r, h => by
    simp only [lowerE] at h
    split at h
    · cases h
    · next a' fs1 ha =>
      cases h
      obtain ⟨hp, h1⟩ := lowerE_sound names a fs _ ha
      exact ⟨hp, fun prog hpp hG => ⟨.perform (h1 prog hpp hG).1, (h1 prog hpp hG).2⟩⟩
theorem lowerEs_sound (names : List DefId) : (es : List Expr) → ∀ fs r, lowerEs names es fs = .ok r →
    LowerOk names fs r (fun prog es' => LowEs prog es es')
  | [], fs, r, h => by
    simp only [lowerEs] at h; cases h
    exact ⟨List.prefix_refl _, fun _ _ _ => ⟨.nil, fun fn h => .inl h⟩⟩
  | e :: es, fs, r, h => by
    simp only [lowerEs] at h
    split at h
    · cases h
    · next e' fs1 he =>
      split at h
      · cases h
      · next es' fs2 hes =>
        cases h
        obtain ⟨hp1, h1⟩ := lowerE_sound names e fs _ he
        obtain ⟨hp2, h2⟩ := lowerEs_sound names es fs1 _ hes
        obtain ⟨hp, ht⟩ := LowerOk.chain hp1 (fun p hp hg => (h1 p hp hg).2) hp2 (fun p hp hg => (h2 p hp hg).2)
        exact ⟨hp, fun prog hpp hG =>
          ⟨.cons (h1 prog (hp2.trans hpp) hG).1 (h2 prog hpp hG).1, ht prog hpp hG⟩⟩
end

theorem lowerGlobals_sound (names : List DefId) (P : Program) : (ds : List DefId) → ∀ fs gs fs',
    lowerGlobals names P ds fs = .ok (gs, fs') →
    gs.map IRGlobal.name = ds ∧ fs <+: fs' ∧ ∀ prog, fs' <+: prog.funs → GlobOk names prog →
      (∀ gl ∈ gs, ∃ dd, P.def? gl.name = some dd ∧ LowE prog dd.body gl.body) ∧
      ∀ fn ∈ fs', fn ∈ fs ∨ ∃ src, LowE prog src fn.body
  | [], fs, gs, fs', h => by
    simp only [lowerGlobals] at h; cases h
    exact ⟨rfl, List.prefix_refl _, fun _ _ _ => ⟨by simp, fun fn h => .inl h⟩⟩
  | d :: ds, fs, gs, fs', h => by
    simp only [lowerGlobals] at h
    split at h
    · cases h
    · next dd hdd =>
      split at h
      · cases h
      · next b fs1 hb =>
        split at h
        · cases h
        · next gs' fs2 hgs =>
          cases h
          obtain ⟨hp1, h1⟩ := lowerE_sound names dd.body fs _ hb
          obtain ⟨hn, hp2, h2⟩ := lowerGlobals_sound names P ds fs1 gs' fs' hgs
          obtain ⟨hp, ht⟩ := LowerOk.chain hp1 (fun p hp hg => (h1 p hp hg).2) hp2 (fun p hp hg => (h2 p hp hg).2)
          refine ⟨by simp [hn], hp, fun prog hpp hG => ⟨?_, ht prog hpp hG⟩⟩
          intro gl hgl
          rcases List.mem_cons.mp hgl with h | h
          · subst h; exact ⟨dd, hdd, (h1 prog (hp2.trans hpp) hG).1⟩
          · exact (h2 prog hpp hG).1 gl h

/-- Every function of the table is the lowering of some kernel expression. -/
abbrev TableOk (prog : IRProgram) : Prop := ∀ fn ∈ prog.funs, ∃ src, LowE prog src fn.body

/-- **Soundness of lowering.**  A successfully lowered program implements the snapshot's
definitions (`ProgRel`), its entry is a lowering of the kernel entry expression, every
global is named by the definition it implements, and every lifted function is the
lowering of a kernel expression. -/
theorem lower_sound {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog) :
    ProgRel s.toProgram prog ∧ LowE prog e prog.entry ∧
      prog.globals.map IRGlobal.name = defNames s ∧ TableOk prog := by
  simp only [lower] at h
  split at h
  · cases h
  · next gs fs1 hgs =>
    split at h
    · cases h
    · next e' fs2 he =>
      cases h
      obtain ⟨hn, _, hg⟩ := lowerGlobals_sound _ _ _ _ _ _ hgs
      obtain ⟨hp2, he⟩ := lowerE_sound _ e fs1 _ he
      let prog : IRProgram := { funs := fs2, globals := gs, entry := e' }
      have hG : GlobOk (defNames s) prog := by
        intro i d hi
        rw [← hn] at hi
        simp only [List.getElem?_map] at hi
        cases hgi : gs[i]? with
        | none => rw [hgi] at hi; cases hi
        | some gl => rw [hgi] at hi; cases hi; exact ⟨gl, by simp, rfl⟩
      obtain ⟨hgl, ht1⟩ := hg prog hp2 hG
      obtain ⟨hle, ht2⟩ := he prog (List.prefix_refl _) hG
      refine ⟨?_, hle, hn, ?_⟩
      · intro g gl hgl'
        exact hgl gl (List.mem_of_getElem? hgl')
      · intro fn hfn
        rcases ht2 fn hfn with h | h
        · rcases ht1 fn h with h | h
          · simp at h
          · exact h
        · exact h

/-! ## Completeness on well-typed programs -/

mutual
theorem lowerE_complete {names : List DefId} (hn : ∀ d dd, P.def? d = some dd → d ∈ names) :
    HasType P Γ E e τ → ∀ fs, ∃ r, lowerE names e fs = .ok r
  | .var _, fs => ⟨_, rfl⟩
  | .lit, fs => ⟨_, rfl⟩
  | .fail, fs => ⟨_, rfl⟩
  | .ref (d := d) hd _, fs => by
    obtain ⟨g, hg⟩ := lookupIdx_mem (hn _ _ hd)
    exact ⟨_, by simp only [lowerE, hg]; rfl⟩
  | .fn hb, fs => by
    obtain ⟨⟨b', fs1⟩, h1⟩ := lowerE_complete hn hb fs
    exact ⟨_, by simp only [lowerE, h1]; rfl⟩
  | .app hf ha _, fs => by
    obtain ⟨⟨f', fs1⟩, h1⟩ := lowerE_complete hn hf fs
    obtain ⟨⟨a', fs2⟩, h2⟩ := lowerE_complete hn ha fs1
    exact ⟨_, by simp only [lowerE, h1, h2]; rfl⟩
  | .letE hv hb, fs => by
    obtain ⟨⟨v', fs1⟩, h1⟩ := lowerE_complete hn hv fs
    obtain ⟨⟨b', fs2⟩, h2⟩ := lowerE_complete hn hb fs1
    exact ⟨_, by simp only [lowerE, h1, h2]; rfl⟩
  | .con _ _ _ ha, fs => by
    obtain ⟨⟨a', fs1⟩, h1⟩ := lowerEs_complete hn ha fs
    exact ⟨_, by simp only [lowerE, h1]; rfl⟩
  | .case hs _ ha, fs => by
    obtain ⟨⟨s', fs1⟩, h1⟩ := lowerE_complete hn hs fs
    obtain ⟨⟨a', fs2⟩, h2⟩ := lowerAlts_complete hn ha fs1
    exact ⟨_, by simp only [lowerE, h1, h2]; rfl⟩
  | .prim ha, fs => by
    obtain ⟨⟨a', fs1⟩, h1⟩ := lowerEs_complete hn ha fs
    exact ⟨_, by simp only [lowerE, h1]; rfl⟩
  | .ite hc ht he, fs => by
    obtain ⟨⟨c', fs1⟩, h1⟩ := lowerE_complete hn hc fs
    obtain ⟨⟨t', fs2⟩, h2⟩ := lowerE_complete hn ht fs1
    obtain ⟨⟨e', fs3⟩, h3⟩ := lowerE_complete hn he fs2
    exact ⟨_, by simp only [lowerE, h1, h2, h3]; rfl⟩
  | .perform _ _ ha, fs => by
    obtain ⟨⟨a', fs1⟩, h1⟩ := lowerE_complete hn ha fs
    exact ⟨_, by simp only [lowerE, h1]; rfl⟩
theorem lowerEs_complete {names : List DefId} (hn : ∀ d dd, P.def? d = some dd → d ∈ names) :
    HasTypes P Γ E es τs → ∀ fs, ∃ r, lowerEs names es fs = .ok r
  | .nil, fs => ⟨_, rfl⟩
  | .cons h hs, fs => by
    obtain ⟨⟨e', fs1⟩, h1⟩ := lowerE_complete hn h fs
    obtain ⟨⟨es', fs2⟩, h2⟩ := lowerEs_complete hn hs fs1
    exact ⟨_, by simp only [lowerEs, h1, h2]; rfl⟩
theorem lowerAlts_complete {names : List DefId} (hn : ∀ d dd, P.def? d = some dd → d ∈ names) :
    AltsTy P Γ E fss as τ → ∀ fs, ∃ r, lowerEs names as fs = .ok r
  | .nil, fs => ⟨_, rfl⟩
  | .cons h hs, fs => by
    obtain ⟨⟨e', fs1⟩, h1⟩ := lowerE_complete hn h fs
    obtain ⟨⟨es', fs2⟩, h2⟩ := lowerAlts_complete hn hs fs1
    exact ⟨_, by simp only [lowerEs, h1, h2]; rfl⟩
end

theorem lookup_some_mem_keys : ∀ {es : List (ObjId × SemObject)} {d : ObjId} {o : SemObject},
    es.lookup d = some o → d ∈ es.map Prod.fst
  | [], _, _, h => by simp [List.lookup] at h
  | (k, v) :: rest, d, o, h => by
    simp only [List.lookup] at h
    split at h
    · next hk => simp at hk; simp [hk]
    · exact List.mem_cons_of_mem _ (lookup_some_mem_keys h)

theorem def_mem_defNames {s : Snapshot} {d : DefId} {dd : DefDecl} (h : s.toProgram.def? d = some dd) :
    d ∈ defNames s := by
  simp only [defNames, List.mem_filter, h, Option.isSome_some, and_true]
  simp only [Snapshot.toProgram, Snapshot.get?_eq_lookup] at h
  split at h
  · next o ho => exact lookup_some_mem_keys ho
  · next p ho => exact lookup_some_mem_keys ho
  · cases h

theorem lowerGlobals_complete {names : List DefId} {P : Program} (hP : P.WellTyped)
    (hn : ∀ d dd, P.def? d = some dd → d ∈ names) :
    (ds : List DefId) → (∀ d ∈ ds, (P.def? d).isSome) → ∀ fs, ∃ r, lowerGlobals names P ds fs = .ok r
  | [], _, fs => ⟨_, rfl⟩
  | d :: ds, hds, fs => by
    have hd := hds d (by simp)
    cases hdd : P.def? d with
    | none => rw [hdd] at hd; cases hd
    | some dd =>
      obtain ⟨⟨b, fs1⟩, h1⟩ := lowerE_complete hn (hP.def_typed d dd hdd) fs
      obtain ⟨⟨gs, fs2⟩, h2⟩ := lowerGlobals_complete hP hn ds (fun d' h => hds d' (by simp [h])) fs1
      exact ⟨_, by simp only [lowerGlobals, hdd, h1, h2]; rfl⟩

/-- **Completeness of lowering.**  A well-typed snapshot with a well-typed entry
expression always lowers (with any permitted effects and any result type). -/
theorem lower_complete {s : Snapshot} {e : Expr} {E : List EffId} {τ : Ty}
    (hP : s.toProgram.WellTyped) (he : HasType s.toProgram [] E e τ) : ∃ prog, lower s e = .ok prog := by
  have hn : ∀ d dd, s.toProgram.def? d = some dd → d ∈ defNames s := fun _ _ h => def_mem_defNames h
  have hds : ∀ d ∈ defNames s, (s.toProgram.def? d).isSome := by
    intro d hd
    simp only [defNames, List.mem_filter] at hd
    exact hd.2
  obtain ⟨⟨gs, fs1⟩, h1⟩ := lowerGlobals_complete hP hn (defNames s) hds []
  obtain ⟨⟨e', fs2⟩, h2⟩ := lowerE_complete hn he fs1
  exact ⟨_, by simp only [lower, h1, h2]; rfl⟩

end Noema.Compile
