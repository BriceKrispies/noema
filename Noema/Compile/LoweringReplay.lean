import Noema.Compile.IRSim
import Noema.Compile.IRFold
import Noema.Compile.IRDle
import Noema.Core.Check
import Noema.Backend.LeanGen

/-!
# WG-7213 — replay lowered programs from their emitted bytes

The input format is exactly `IRProgram.encode`. Byte identity is checked against
the independently supplied snapshot and entry. The decoder gives those bytes
executable meaning, including the entire global and lifted-function tables.
-/
namespace Noema.Compile.LoweringReplay

open Noema Canon Backend Authority

/-! The nested decoder follows the fuel argument of `Canon.decExprF`.
Each subexpression has fewer encoded bytes than its parent. -/

private theorem encIRExpr_con (t : TypeId) (k : Nat) (as : List IRExpr) :
    encIRExpr (.con t k as) = encNat 6 ++ encStr t ++ encNat k ++ encList encIRExpr as := by
  simp [encIRExpr, encList, List.append_assoc]
private theorem encIRExpr_case (s : IRExpr) (as : List IRExpr) :
    encIRExpr (.case s as) = encNat 7 ++ encIRExpr s ++ encList encIRExpr as := by
  simp [encIRExpr, encList, List.append_assoc]
private theorem encIRExpr_prim (p : Prim) (as : List IRExpr) :
    encIRExpr (.prim p as) = encNat 8 ++ encPrim p ++ encList encIRExpr as := by
  simp [encIRExpr, encList, List.append_assoc]

private def decIRExprF : Nat → Dec IRExpr
  | 0, _ => none
  | f + 1, bs => do
    let (t, r) ← decNat bs
    match t with
    | 0 => do let (i, r) ← decNat r; some (.var i, r)
    | 1 => do let (l, r) ← decLit r; some (.lit l, r)
    | 2 => do let (i, r) ← decNat r; some (.mkClo i, r)
    | 3 => do
        let (a, r) ← decIRExprF f r
        let (b, r) ← decIRExprF f r
        some (.app a b, r)
    | 4 => do
        let (a, r) ← decIRExprF f r
        let (b, r) ← decIRExprF f r
        some (.letE a b, r)
    | 5 => do let (i, r) ← decNat r; some (.global i, r)
    | 6 => do
        let (n, r) ← decStr r
        let (k, r) ← decNat r
        let (as, r) ← decList (decIRExprF f) r
        some (.con n k as, r)
    | 7 => do
        let (s, r) ← decIRExprF f r
        let (as, r) ← decList (decIRExprF f) r
        some (.case s as, r)
    | 8 => do
        let (p, r) ← decPrim r
        let (as, r) ← decList (decIRExprF f) r
        some (.prim p as, r)
    | 9 => do
        let (c, r) ← decIRExprF f r
        let (a, r) ← decIRExprF f r
        let (b, r) ← decIRExprF f r
        some (.ite c a b, r)
    | 10 => do
        let (o, r) ← decStr r
        let (a, r) ← decIRExprF f r
        some (.perform o a, r)
    | 11 => do
        let (m, r) ← decStr r
        some (.fail m, r)
    | _ => none

private def decIRExpr : Dec IRExpr := fun bs => decIRExprF bs.length bs

private theorem encIRExpr_length_pos (e : IRExpr) : 1 ≤ (encIRExpr e).length := by
  cases e <;> simp only [encIRExpr, List.length_append] <;> lenpos

private theorem decIRExprF_enc : ∀ (f : Nat) (e : IRExpr) (rest : Bytes), (encIRExpr e).length ≤ f →
    decIRExprF f (encIRExpr e ++ rest) = some (e, rest) := by
  intro f
  induction f with
  | zero =>
    intro e rest h
    have := encIRExpr_length_pos e
    omega
  | succ f ih =>
    intro e rest h
    cases e with
    | var i => simp [encIRExpr, decIRExprF, List.append_assoc]
    | lit l => simp [encIRExpr, decIRExprF, List.append_assoc]
    | mkClo i => simp [encIRExpr, decIRExprF, List.append_assoc]
    | app a b =>
      simp only [encIRExpr, List.length_append] at h
      have hp := encNat_length_pos 3
      have hb : (encIRExpr b).length ≤ f := by omega
      have ha : (encIRExpr a).length ≤ f := by omega
      simp [encIRExpr, decIRExprF, List.append_assoc, ih a (encIRExpr b ++ rest) ha, ih b rest hb]
    | letE a b =>
      simp only [encIRExpr, List.length_append] at h
      have hp := encNat_length_pos 4
      have hb : (encIRExpr b).length ≤ f := by omega
      have ha : (encIRExpr a).length ≤ f := by omega
      simp [encIRExpr, decIRExprF, List.append_assoc, ih a (encIRExpr b ++ rest) ha, ih b rest hb]
    | global i => simp [encIRExpr, decIRExprF, List.append_assoc]
    | con t k as =>
      rw [encIRExpr_con] at h
      simp only [List.length_append, encList_length] at h
      have hp := encNat_length_pos 6
      have hm : ∀ x ∈ as, ∀ rest, decIRExprF f (encIRExpr x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encIRExpr hx
        exact ih x r (by omega)
      simp [encIRExpr_con, decIRExprF, List.append_assoc, decList_enc_mem encIRExpr (decIRExprF f) as hm]
    | case s as =>
      rw [encIRExpr_case] at h
      simp only [List.length_append, encList_length] at h
      have hp := encNat_length_pos 7
      have hm : ∀ x ∈ as, ∀ rest, decIRExprF f (encIRExpr x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encIRExpr hx
        exact ih x r (by omega)
      have hs : (encIRExpr s).length ≤ f := by omega
      simp [encIRExpr_case, decIRExprF, List.append_assoc, decList_enc_mem encIRExpr (decIRExprF f) as hm,
        ih s (encList encIRExpr as ++ rest) hs]
    | prim p as =>
      rw [encIRExpr_prim] at h
      simp only [List.length_append, encList_length] at h
      have hp := encNat_length_pos 8
      have hm : ∀ x ∈ as, ∀ rest, decIRExprF f (encIRExpr x ++ rest) = some (x, rest) := by
        intro x hx r
        have := len_le_flatMap encIRExpr hx
        exact ih x r (by omega)
      simp [encIRExpr_prim, decIRExprF, List.append_assoc, decList_enc_mem encIRExpr (decIRExprF f) as hm]
    | ite c a b =>
      simp only [encIRExpr, List.length_append] at h
      have hp := encNat_length_pos 9
      have hc : (encIRExpr c).length ≤ f := by omega
      have ha : (encIRExpr a).length ≤ f := by omega
      have hb : (encIRExpr b).length ≤ f := by omega
      simp [encIRExpr, decIRExprF, List.append_assoc, ih c (encIRExpr a ++ (encIRExpr b ++ rest)) hc,
        ih a (encIRExpr b ++ rest) ha, ih b rest hb]
    | perform o a =>
      simp only [encIRExpr, List.length_append] at h
      have hp := encNat_length_pos 10
      have ha : (encIRExpr a).length ≤ f := by omega
      simp [encIRExpr, decIRExprF, List.append_assoc, ih a rest ha]
    | fail m => simp [encIRExpr, decIRExprF, List.append_assoc]

@[simp] private theorem decIRExpr_enc (e : IRExpr) (rest : Bytes) :
    decIRExpr (encIRExpr e ++ rest) = some (e, rest) := by
  unfold decIRExpr
  apply decIRExprF_enc
  simp [List.length_append]

private def decGlobal : Dec IRGlobal := fun bs => do
  let (name, r) ← decStr bs
  let (body, r) ← decIRExpr r
  some (⟨name, body⟩, r)

private def decFun : Dec IRFun := fun bs => do
  let (body, r) ← decIRExpr bs
  some (⟨body⟩, r)

private def decProgram : Dec IRProgram := fun bs => do
  let (version, r) ← decStr bs
  if version != "noema-ir/1" then none else
    let (gs, r) ← decList decGlobal r
    let (fs, r) ← decList decFun r
    let (entry, r) ← decIRExpr r
    some (⟨fs, gs, entry⟩, r)

private theorem rt_program : RT IRProgram.encode decProgram := by
  have hg : RT (fun g : IRGlobal => encStr g.name ++ encIRExpr g.body) decGlobal := by
    intro g rest
    simp [decGlobal, List.append_assoc]
  have hf : RT (fun f : IRFun => encIRExpr f.body) decFun := by
    intro f rest
    simp [decFun]
  intro p rest
  simp [IRProgram.encode, decProgram, List.append_assoc, decList_enc hg, decList_enc hf]

/-- Consume all bytes and reject noncanonical fields, including overlong LEB128. -/
def decode (bs : Bytes) : Option IRProgram := do
  let p ← decodeAll decProgram bs
  if p.encode = bs then some p else none

theorem decode_encode (p : IRProgram) : decode p.encode = some p := by
  simp [decode, decodeAll_enc rt_program]

theorem decode_iff (bs : Bytes) (p : IRProgram) : decode bs = some p ↔ p.encode = bs := by
  constructor
  · unfold decode
    cases hd : decodeAll decProgram bs with
    | none => simp
    | some q =>
      by_cases h : q.encode = bs
      · simp [h]
        rintro rfl
        exact h
      · simp [h]
  · intro h
    rw [← h, decode_encode]

/-- The verifier supplies the post-specialization snapshot, closed entry,
its signature and the manifest. No external argument is read at startup. -/
structure Inputs where
  snapshot : Snapshot
  entry : Expr
  effects : List EffId
  result : Ty
  manifest : AuthorityManifest

/-- The native generator consumes the raw IR. The two optimizer outputs
are separate observations in the order constant folding, dead-let elimination. -/
structure Emission where
  raw : Bytes
  folded : Bytes
  optimized : Bytes
  nativeSource : String

/-- Compare the actual code, including every table row, before trusting any
decoding. No digest or statement submitted by the producer is consulted. -/
def check (i : Inputs) (a : Emission) : Except String Unit :=
  if !(Check.wfSnapshot i.snapshot).isEmpty ||
      !(Check.wfExpr i.snapshot.toProgram 0 i.entry).isEmpty then .error "input.wf" else
  match Check.checkSnapshot i.snapshot with
  | .error _ => .error "snapshot.type"
  | .ok () =>
    match Check.infer i.snapshot.toProgram [] i.effects i.entry with
    | .error _ => .error "entry.type"
    | .ok ty =>
      if ty ≠ i.result then .error "entry.result" else
      match lower i.snapshot i.entry with
      | .error _ => .error "lower"
      | .ok p =>
        if p.encode ≠ a.raw then .error "ir.raw" else
        let folded := p.cfold
        if folded.encode ≠ a.folded then .error "ir.fold" else
        if folded.dle.encode ≠ a.optimized then .error "ir.dle" else
        match genLeanChecked p i.manifest (snapshotTypes i.snapshot p) false with
        | .error reason => .error reason
        | .ok src =>
          if src ≠ a.nativeSource then .error "native.source" else .ok ()

/-- Each segment begins at the four machine entry points or at the four
continuations suspended by the preceding request. -/
structure Positions where
  kernel : Config
  raw : IRConfig
  folded : IRConfig
  optimized : IRConfig

def Positions.start (i : Inputs) (p : IRProgram) : Positions :=
  ⟨.start i.entry, p.start, p.cfold.start, p.cfold.dle.start⟩

def Positions.resume (k : List Frame) (kr kf kd : List IRFrame)
    (v : Value) (w : IRValue) : Positions :=
  ⟨Noema.resume k v, irResume kr w, irResume kf w, irResume kd w⟩

/-- All four observations come from actual runs. The optimizers may take
different numbers of steps, so their fuel bounds are independent. -/
def ObservedFrom (i : Inputs) (p : IRProgram) (c : Positions) (n f d : Nat) : Prop :=
  OutRel p (run i.snapshot.toProgram n c.kernel).1 (irRun p n c.raw).1 ∧
  OptOut FStack (irRun p n c.raw).1 (irRun p.cfold f c.folded).1 ∧
  OptOut DStack (irRun p.cfold f c.folded).1 (irRun p.cfold.dle d c.optimized).1

def Observed (i : Inputs) (p : IRProgram) : Nat → Nat → Nat → Prop :=
  ObservedFrom i p (.start i p)

/-- Agreement through a value, failure or the next request. Lock-step fuel
and step counts apply only to the kernel and the unoptimized IR. -/
def SimulatesFrom (i : Inputs) (p : IRProgram) (c : Positions) : Prop :=
  (∀ n, OutRel p (run i.snapshot.toProgram n c.kernel).1 (irRun p n c.raw).1 ∧
    (run i.snapshot.toProgram n c.kernel).2 = (irRun p n c.raw).2) ∧
  (∀ n why, (irRun p n c.raw).1 ≠ .stuck why) ∧
  (∀ n, (∀ x, (run i.snapshot.toProgram n c.kernel).1 ≠ .exhausted x) →
    ∃ f d, d ≤ f ∧ f ≤ n ∧ ObservedFrom i p c n f d) ∧
  (∀ d, (∀ x, (irRun p.cfold.dle d c.optimized).1 ≠ .exhausted x) →
    ∃ n f, ObservedFrom i p c n f d)

def Simulates (i : Inputs) (p : IRProgram) : Prop := SimulatesFrom i p (.start i p)

private theorem segment {i : Inputs} {p : IRProgram} (hs : i.snapshot.toProgram.WellTyped)
    (hl : lower i.snapshot i.entry = .ok p) (c : Positions)
    (ht : ConfigTy i.snapshot.toProgram i.effects c.kernel i.result)
    (hr : CfgRel p c.kernel c.raw) (hf : FCfg c.raw c.folded)
    (hd : DCfg c.folded c.optimized) : SimulatesFrom i p c := by
  have hraw := fun n => irRun_sim (lower_sound hl).1 n hr
  have hfold := cfold_plusSim (FProg.cfold p)
  have hdle := dle_plusSim (DProg.dle p.cfold)
  refine ⟨hraw, irRun_not_stuck hs (lower_sound hl).1 hr ht, ?_, ?_⟩
  · intro n hn
    have hnr : ∀ x, (irRun p n c.raw).1 ≠ .exhausted x := by
      intro x hx
      have h := (hraw n).1
      rw [hx] at h
      generalize (run i.snapshot.toProgram n c.kernel).1 = o at h hn
      cases h
      exact hn _ rfl
    obtain ⟨f, hfn, hrf⟩ := plusSim_forward hfold n _ _ hf hnr
    have hnf : ∀ x, (irRun p.cfold f c.folded).1 ≠ .exhausted x := by
      intro x hx
      rw [hx] at hrf
      generalize (irRun p n c.raw).1 = original at hrf
      cases hrf
    obtain ⟨d, hdf, hfd⟩ := plusSim_forward hdle f _ _ hd hnf
    exact ⟨f, d, hdf, hfn, (hraw n).1, hrf, hfd⟩
  · intro d hnd
    obtain ⟨f, hfd⟩ := plusSim_backward hdle d _ _ hd hnd
    have hnf : ∀ x, (irRun p.cfold f c.folded).1 ≠ .exhausted x := by
      intro x hx
      rw [hx] at hfd
      cases hfd
    obtain ⟨n, hrf⟩ := plusSim_backward hfold f _ _ hf hnf
    exact ⟨n, f, (hraw n).1, hrf, hfd⟩

private theorem simulation {i : Inputs} {p : IRProgram} (hs : i.snapshot.toProgram.WellTyped)
    (ht : HasType i.snapshot.toProgram [] i.effects i.entry i.result)
    (hl : lower i.snapshot i.entry = .ok p) : Simulates i p :=
  segment hs hl (.start i p) (start_safe ht) (start_sim (lower_sound hl).2.1)
    (.eval (cfold_FR _) .nil) (.eval (m := []) rfl (dle_DR _) .nil)

/-- Simulation from the entry to a value, failure or first request, plus
exact regeneration of native Lean source. See `check_resume` for later segments. -/
theorem check_sound {i : Inputs} {a : Emission} (h : check i a = .ok ()) :
    i.snapshot.toProgram.WellTyped ∧ HasType i.snapshot.toProgram [] i.effects i.entry i.result ∧
    ∃ p, lower i.snapshot i.entry = .ok p ∧ p.wf = true ∧
      decode a.raw = some p ∧ decode a.folded = some p.cfold ∧
      decode a.optimized = some p.cfold.dle ∧ Simulates i p ∧
      foreignCalls p = [] ∧
      genLeanChecked p i.manifest (snapshotTypes i.snapshot p) false = .ok a.nativeSource := by
  unfold check at h
  split at h
  · contradiction
  split at h
  · contradiction
  rename_i hs
  split at h
  · contradiction
  rename_i ty ht
  split at h
  · contradiction
  rename_i heq
  have hty := Check.infer_sound ht
  rw [Decidable.of_not_not heq] at hty
  have hP := Check.checkSnapshot_ok hs
  split at h
  · contradiction
  rename_i p hl
  split at h
  · contradiction
  rename_i raw
  dsimp only at h
  split at h
  · contradiction
  rename_i folded
  split at h
  · contradiction
  rename_i optimized
  split at h
  · contradiction
  rename_i src gen
  split at h
  · contradiction
  rename_i source
  rw [Decidable.of_not_not source] at gen
  refine ⟨hP, hty, p, hl, lower_wf hl, (decode_iff ..).2 (Decidable.of_not_not raw),
    (decode_iff ..).2 (Decidable.of_not_not folded),
    (decode_iff ..).2 (Decidable.of_not_not optimized), simulation hP hty hl, ?_, gen⟩
  unfold genLeanChecked at gen
  split at gen
  · assumption
  · contradiction


/-- The request, argument and continuation stacks belong to the four runs.
For any typed response and related IR representation, use that same IR
response at all three stages. The returned typing and simulation are enough
to repeat the rule when another request is observed. -/
def CanResume (i : Inputs) (p : IRProgram) (c : Positions) (n f d : Nat)
    (op : EffId) (arg : Value) (k : List Frame) : Prop :=
  op ∈ i.effects ∧ ∃ sig w kr kf kd,
    i.snapshot.toProgram.eff? op = some sig ∧ ValTy i.snapshot.toProgram arg sig.arg ∧
    ValRel p arg w ∧
    (irRun p n c.raw).1 = .request op w kr ∧
    (irRun p.cfold f c.folded).1 = .request op w kf ∧
    (irRun p.cfold.dle d c.optimized).1 = .request op w kd ∧
    StackRel p k kr ∧ FStack kr kf ∧ DStack kf kd ∧
    ∀ v r, ValTy i.snapshot.toProgram v sig.res → ValRel p v r →
      ConfigTy i.snapshot.toProgram i.effects (resume k v) i.result ∧
      SimulatesFrom i p (.resume k kr kf kd v r)

/-- Recover all three actual IR suspensions from a matched kernel request.
This is conditional on typed, related responses, without a host model. -/
theorem check_resume {i : Inputs} {a : Emission} {p : IRProgram} {c : Positions}
    {n f d : Nat} {op : EffId} {arg : Value} {k : List Frame}
    (h : check i a = .ok ()) (hp : decode a.raw = some p)
    (ht : ConfigTy i.snapshot.toProgram i.effects c.kernel i.result)
    (ho : ObservedFrom i p c n f d)
    (hk : (run i.snapshot.toProgram n c.kernel).1 = .request op arg k) :
    CanResume i p c n f d op arg k := by
  obtain ⟨hs, _, q, hl, _, hq, _⟩ := check_sound h
  have eq := Option.some.inj (hq.symm.trans hp)
  subst q
  have safe := run_safe hs n ht
  rw [hk] at safe
  obtain ⟨he, sig, hsig, harg, hstack⟩ := safe
  obtain ⟨hkr, hrf, hfd⟩ := ho
  rw [hk] at hkr
  generalize hr : (irRun p n c.raw).1 = raw at hkr hrf
  generalize hf : (irRun p.cfold f c.folded).1 = folded at hrf hfd
  generalize hd : (irRun p.cfold.dle d c.optimized).1 = optimized at hfd
  cases hkr with
  | request hw skr =>
    cases hrf with
    | request srf =>
      cases hfd with
      | request sfd =>
        refine ⟨he, sig, _, _, _, _, hsig, harg, hw, hr, hf, hd, skr, srf, sfd, ?_⟩
        intro v r hv hvr
        have typed := resume_safe hstack hv
        exact ⟨typed, segment hs hl _ typed (irResume_sim skr hvr) (.ret srf) (.ret sfd)⟩

/-- Even a second internally consistent submission for the same trusted inputs
must contain the identical three images and source text. -/
theorem check_unique {i : Inputs} {a b : Emission}
    (ha : check i a = .ok ()) (hb : check i b = .ok ()) : a = b := by
  obtain ⟨_, _, p, hp, _, ar, af, ad, _, _, ag⟩ := check_sound ha
  obtain ⟨_, _, q, hq, _, br, bf, bd, _, _, bg⟩ := check_sound hb
  rw [hp] at hq
  cases Except.ok.inj hq
  have hr := ((decode_iff ..).1 ar).symm.trans ((decode_iff ..).1 br)
  have hf := ((decode_iff ..).1 af).symm.trans ((decode_iff ..).1 bf)
  have hd := ((decode_iff ..).1 ad).symm.trans ((decode_iff ..).1 bd)
  have hg := Except.ok.inj (ag.symm.trans bg)
  cases a
  cases b
  simp_all only

/-! Independent IR fixture. Only the verifier calls `lower`. Mutations regenerate
all downstream evidence, including the full native source, from the changed IR. -/
namespace Controls

private def spec : Inputs where
  snapshot := Snapshot.ofList [
    ("Pair", .type ⟨0, [⟨"Mk", [.i32, .i32]⟩]⟩),
    ("half", .defn ⟨0, .arrow .i32 [] .i32, .fn .i32 [] .i32
      (.prim (.iBin .shr .i32) [.var 0, .lit (.i32 1)])⟩),
    ("id", .defn ⟨1, .arrow (.tvar 0) [] (.tvar 0), .fn (.tvar 0) [] (.tvar 0) (.var 0)⟩)]
  entry := .letE (.prim .intAdd [.lit (.int 1), .lit (.int 2)]) (.con "Pair" [] 0 [
    .app (.ref "half" []) (.app (.ref "id" [.i32]) (.lit (.i32 0x80000000))),
    .app (.ref "half" []) (.lit (.i32 2))])
  effects := []
  result := .adt "Pair" []
  manifest := defaultManifest

private def raw (width : IntWidth := .i32) (slot : Nat := 0) (swap : Bool := false) : IRProgram :=
  let x := IRExpr.app (.global 0) (.app (.global 1) (.lit (.i32 0x80000000)))
  let y := IRExpr.app (.global 0) (.lit (.i32 2))
  { funs := [⟨.prim (.iBin .shr width) [.var slot, .lit (.i32 1)]⟩, ⟨.var 0⟩]
    globals := [⟨"half", .mkClo 0⟩, ⟨"id", .mkClo 1⟩]
    entry := .letE (.prim .intAdd [.lit (.int 1), .lit (.int 2)])
      (.con "Pair" 0 (if swap then [y, x] else [x, y])) }

private def emit (i : Inputs) (p : IRProgram) : Emission :=
  ⟨p.encode, p.cfold.encode, p.cfold.dle.encode, genLean p i.manifest (snapshotTypes i.snapshot p)⟩

private def sample := emit spec (raw .i32)

private def refusal (i : Inputs) (a : Emission) : String :=
  match check i a with
  | .ok () => ""
  | .error reason => reason

#guard refusal spec sample == ""
#guard refusal spec (emit spec (raw .u32)) == "ir.raw"
#guard refusal spec (emit spec (raw .i32 1)) == "ir.raw"
#guard refusal spec (emit spec (raw .i32 0 true)) == "ir.raw"
#guard refusal spec { sample with folded := sample.raw } == "ir.fold"
#guard refusal spec { sample with optimized := sample.folded } == "ir.dle"
#guard refusal spec
  { sample with nativeSource := sample.nativeSource.replace "G0 (x0 : UInt32)" "G0 (x0 : UInt64)" }
  == "native.source"
#guard refusal { spec with result := .i32 } sample == "entry.result"
#guard (decode (sample.raw ++ [0])).isNone
#guard (decode ([138, 0] ++ sample.raw.drop 1)).isNone
#guard match decode sample.optimized with
  | none => false
  | some p => match (irRun p 100 p.start).1 with
    | .value (.con "Pair" 0 [.lit (.i32 0xc0000000), .lit (.i32 1)]) => true
    | _ => false

private def division : Inputs :=
  ⟨.empty, .prim (.iBin .div .i32) [.lit (.i32 0x80000000), .lit (.i32 0xffffffff)],
    [], .i32, defaultManifest⟩

private def overflow := emit division
  ⟨[], [], .prim (.iBin .div .i32) [.lit (.i32 0x80000000), .lit (.i32 0xffffffff)]⟩

#guard refusal division overflow == ""
#guard match decode overflow.optimized with
  | none => false
  | some p => match (irRun p 10 p.start).1 with
    | .failed "signed division overflow" => true
    | _ => false

private def foreignSpec : Inputs :=
  ⟨Snapshot.ofList [("ffi", .foreign ⟨[], .i32, "ffi", "test"⟩)],
    .prim (.callForeign "ffi" [] .i32) [], [], .i32, defaultManifest⟩

#guard refusal foreignSpec (emit foreignSpec ⟨[], [], .prim (.callForeign "ffi" [] .i32) []⟩) ==
  "unsupported in the native backend: foreign call 'ffi'"

private def request : Inputs :=
  ⟨Snapshot.ofList [("ask", .effect ⟨.int, .bool⟩)],
    .letE (.prim .intAdd [.lit (.int 2), .lit (.int 3)])
      (.ite (.perform "ask" (.lit (.int 5)))
        (.ite (.perform "ask" (.lit (.int 6)))
          (.prim .intAdd [.lit (.int 40), .lit (.int 2)]) (.lit (.int 0)))
        (.fail .int "declined")),
    ["ask"], .int, defaultManifest⟩

-- The first response selects a second request or failure. Folding changes
-- both suspended branches, and dead-let elimination changes their environments.
private def dialog (second : Int) : IRProgram :=
  ⟨[], [], .letE (.prim .intAdd [.lit (.int 2), .lit (.int 3)])
    (.ite (.perform "ask" (.lit (.int 5)))
      (.ite (.perform "ask" (.lit (.int second)))
        (.prim .intAdd [.lit (.int 40), .lit (.int 2)]) (.lit (.int 0)))
      (.fail "declined"))⟩

private def suspended := emit request (dialog 6)

private def replayDialog (bs : Bytes) (depth : Nat) : Bool :=
  match decode bs with
  | none => false
  | some p =>
    match (irRun p 40 p.start).1 with
    | .request "ask" (.lit (.int 5)) (k₁@(.iteBranch env₁ _ _ :: [])) =>
      let answer := fun k b => (irRun p 40 (irResume k (.lit (.bool b)))).1
      match answer k₁ false, answer k₁ true with
      | .failed "declined", .request "ask" (.lit (.int 6)) (k₂@(.iteBranch env₂ _ _ :: [])) =>
        match answer k₂ false, answer k₂ true with
        | .value (.lit (.int 0)), .value (.lit (.int 42)) =>
          env₁.length == depth && env₂.length == depth
        | _, _ => false
      | _, _ => false
    | _ => false

#guard refusal request suspended == ""
#guard refusal { request with effects := [] } suspended == "entry.type"
-- Changing the second request preserves the first operation and argument.
#guard refusal request (emit request (dialog 7)) == "ir.raw"
#guard replayDialog suspended.raw 1
#guard replayDialog suspended.folded 1
#guard replayDialog suspended.optimized 0
#guard
  let program := request.snapshot.toProgram
  let answer := fun k b => (run program 40 (resume k (.lit (.bool b)))).1
  match (run program 40 (.start request.entry)).1 with
  | .request "ask" (.lit (.int 5)) (k₁@(_ :: [])) =>
    match answer k₁ false, answer k₁ true with
    | .failed "declined", .request "ask" (.lit (.int 6)) (k₂@(_ :: [])) =>
      match answer k₂ false, answer k₂ true with
      | .value (.lit (.int 0)), .value (.lit (.int 42)) => true
      | _, _ => false
    | _, _ => false
  | _ => false

end Controls
end Noema.Compile.LoweringReplay
