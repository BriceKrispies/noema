import Noema.Sim.Lockstep
import Noema.Compile.IRSim
import Noema.Backend.Host

/-!
# Stateful effects through closure conversion (WG-7160)

The outgoing observation boundary consists of data. A lifted closure has
no recoverable kernel body, so exposing the runtime's placeholder for one
would lose information. A host can still *supply* functions, including
captured environments and references, by giving both representations and
their checked code-table relation. The kernel and IR receive different
runtime values in that case. The response event records the original value.

Only the host and its world are shared. The target computes its requests,
continuations and final observations from irStep, without a kernel oracle.
-/
namespace Noema.IRLockstep
open Compile Lockstep

mutual
/-- All fields and array elements must be observable without code erasure. -/
def Data : Value → Prop
  | .lit _ => True
  | .clo .. => False
  | .con _ _ vs => DataList vs
  | .arr ⟨vs⟩ => DataList vs
def DataList : List Value → Prop
  | [] => True
  | v :: vs => Data v ∧ DataList vs
end

variable {P : Program} {g : IRProgram} {E : List EffId} {R : Ty} {σ : Type} {Inv : σ → Prop}

mutual
private theorem read_value : ∀ {v w}, ValRel g v w → Data v → Backend.irToKernel w = v
  | _, _, .lit, _ => rfl
  | _, _, .clo .., h => False.elim h
  | _, _, .con hs, h => by rw [Backend.irToKernel, read_list hs h]
  | .arr ⟨_⟩, .arr ⟨_⟩, .arr hs, h => by
    rw [Backend.irToKernel]
    exact congrArg (fun xs => Value.arr ⟨xs⟩) (read_list hs h)
private theorem read_list : ∀ {vs ws}, EnvRel g vs ws → DataList vs →
    Backend.irToKernelList ws = vs
  | _, _, .nil, _ => rfl
  | _, _, .cons hv hs, h => by
    rw [Backend.irToKernelList, read_value hv h.1, read_list hs h.2]
end

/-- A condition on the source signature. Internal expressions, response
types and continuations are unrestricted. -/
structure Boundary (P : Program) (E : List EffId) (R : Ty) : Prop where
  result : ∀ {v}, ValTy P v R → Data v
  argument : ∀ {op sig v}, op ∈ E → P.eff? op = some sig → ValTy P v sig.arg → Data v

/-- Every literal type, including byte buffers, admits this boundary. -/
theorem base_boundary (res : R.isBase = true)
    (args : ∀ op ∈ E, ∀ sig, P.eff? op = some sig → sig.arg.isBase = true) :
    Boundary P E R where
  result h := by obtain ⟨_, rfl, _⟩ := h.base res; trivial
  argument hop hs h := by obtain ⟨_, rfl, _⟩ := h.base (args _ hop _ hs); trivial

inductive Reply (g : IRProgram) where
  | abort (why : String)
  | respond (v : Value) (w : IRValue) (code : ValRel g v w)

def handler (act : σ → EffId → Value → σ × Reply g) : Handler σ where
  handle s op v := match act s op v with
    | (s', .abort why) => (s', .abort why)
    | (s', .respond r _ _) => (s', .respond r)

/-- Each history entry chooses a total handler preserving one invariant.
Host nondeterminism can be fixed externally by the choice at every tick. -/
structure Host (P : Program) (g : IRProgram) (E : List EffId) (Inv : σ → Prop) where
  act : σ → EffId → Value → σ × Reply g
  reference : Handler σ := handler act
  typed : HandlerWT P E reference Inv
  agree : ∀ s op v sig, Inv s → op ∈ E → P.eff? op = some sig → ValTy P v sig.arg →
    reference.handle s op v = (handler act).handle s op v

/-- The environment type is inhabited for every program and invariant. -/
def refuse (why : String) : Host P g E Inv where
  act s _ _ := (s, .abort why)
  agree _ _ _ _ _ _ _ _ := rfl
  typed := ⟨fun _ _ _ _ hi _ _ _ => ⟨hi, by intro r h; cases h⟩⟩

abbrev State (σ : Type) := IRConfig × σ

structure Observation (σ : Type) where
  events : Trace
  result : Option Exit
  state : State σ

def observe (g : IRProgram) (act : σ → EffId → Value → σ × Reply g)
    (a : State σ) : Observation σ :=
  match irStep g a.1 with
  | .next c => ⟨[], none, c, a.2⟩
  | .done w => ⟨[.final (Backend.irToKernel w)], some ⟨.value (Backend.irToKernel w), trivial⟩, a⟩
  | .failed m => ⟨[.failure m], some ⟨.failed m, trivial⟩, a⟩
  | .stuck m => ⟨[.stuck m], some ⟨.stuck m, trivial⟩, a⟩
  | .request op w k =>
    let v := Backend.irToKernel w
    match act a.2 op v with
    | (s, .abort why) =>
      ⟨[.request op v, .abort why], some ⟨.aborted why, trivial⟩, a.1, s⟩
    | (s, .respond r r' _) =>
      ⟨[.request op v, .response r], none, irResume k r', s⟩

def target (P : Program) (g : IRProgram) (E : List EffId) (Inv : σ → Prop) :
    System (Host P g E Inv) (State σ) Exit where
  move a h t f := observe g h.act a = ⟨t, none, f⟩
  stop a h t x f := observe g h.act a = ⟨t, some x, f⟩

private def source (P : Program) (g : IRProgram) (E : List EffId) (Inv : σ → Prop) :
    System (Host P g E Inv) (Config × σ) Exit where
  move a h := (machine P).move a h.reference
  stop a h := (machine P).stop a h.reference

/-- Exact world equality plus the lowering relation for every live frame. -/
def StateRel (P : Program) (g : IRProgram) (E : List EffId) (R : Ty) (Inv : σ → Prop)
    (a : Config × σ) (b : State σ) : Prop :=
  a.2 = b.2 ∧ Inv a.2 ∧ ConfigTy P E a.1 R ∧ CfgRel g a.1 b.1

private theorem ticks (hp : P.WellTyped) (low : ProgRel P g) (bound : Boundary P E R)
    (h : Host P g E Inv) {a : Config × σ} {b : State σ} (rel : StateRel P g E R Inv a b) :
    let x := tick P h.reference a
    let y := observe g h.act b
    x.events = y.events ∧ x.result = y.result ∧ StateRel P g E R Inv x.state y.state := by
  rcases a with ⟨c, s⟩
  rcases b with ⟨d, z⟩
  obtain ⟨eq, hi, ht, hc⟩ := rel
  change s = z at eq
  subst z
  have ok : StepOk P E R (step P c) := step_safe hp ht
  have sim : StepRel g (step P c) (irStep g d) := irStep_sim low hc
  simp only [tick, observe]
  generalize step P c = x at ok sim ⊢
  generalize irStep g d = y at sim ⊢
  cases sim with
  | next hnext => exact ⟨rfl, rfl, rfl, hi, ok, hnext⟩
  | failed => exact ⟨rfl, rfl, rfl, hi, ht, hc⟩
  | stuck => exact False.elim ok
  | done hv =>
    simp only [read_value hv (bound.result ok)]
    exact ⟨trivial, trivial, rfl, hi, ht, hc⟩
  | @request v w k k' op hv hk =>
    obtain ⟨hop, sig, hs, ha, stack⟩ := ok
    have heq := read_value hv (bound.argument hop hs ha)
    obtain ⟨hi', resp⟩ := h.typed.ok s op v sig hi hop hs ha
    rw [h.agree s op v sig hi hop hs ha] at hi' resp
    simp only [heq, h.agree s op v sig hi hop hs ha, handler] at hi' resp ⊢
    rcases hact : h.act s op v with ⟨s', ans⟩
    rw [hact] at hi' resp
    cases ans with
    | abort => exact ⟨rfl, rfl, rfl, hi', ht, hc⟩
    | respond r w hr =>
      exact ⟨rfl, rfl, rfl, hi', resume_safe stack (resp r rfl), irResume_sim hk hr⟩

private theorem bisim (hp : P.WellTyped) (low : ProgRel P g) (bound : Boundary P E R) :
    Bisimulation (source P g E Inv) (target P g E Inv) (StateRel P g E R Inv) Eq := by
  have same {a b} (h : Host P g E Inv) (rel : StateRel P g E R Inv a b) :
      ∃ t x f d, tick P h.reference a = ⟨t, x, f⟩ ∧
        observe g h.act b = ⟨t, x, d⟩ ∧ StateRel P g E R Inv f d := by
    have eq := ticks hp low bound h rel
    generalize tick P h.reference a = x at eq ⊢
    generalize observe g h.act b = y at eq ⊢
    cases x
    cases y
    dsimp only at eq
    obtain ⟨rfl, rfl, hr⟩ := eq
    exact ⟨_, _, _, _, rfl, rfl, hr⟩
  constructor <;> constructor
  · intro a b h t f rel step
    obtain ⟨_, _, _, d, first, second, hr⟩ := same h rel
    change tick P h.reference a = ⟨t, none, f⟩ at step
    cases first.symm.trans step
    exact ⟨d, second, hr⟩
  · intro a b h t x f rel step
    obtain ⟨_, _, _, d, first, second, hr⟩ := same h rel
    change tick P h.reference a = ⟨t, some x, f⟩ at step
    cases first.symm.trans step
    exact ⟨x, d, second, rfl, hr⟩
  · intro b a h t d rel step
    obtain ⟨_, _, f, _, first, second, hr⟩ := same h rel
    change observe g h.act b = ⟨t, none, d⟩ at step
    cases second.symm.trans step
    exact ⟨f, first, hr⟩
  · intro b a h t x d rel step
    obtain ⟨_, _, f, _, first, second, hr⟩ := same h rel
    change observe g h.act b = ⟨t, some x, d⟩ at step
    cases second.symm.trans step
    exact ⟨x, f, first, rfl, hr⟩

def handlers (u : History (Host P g E Inv)) : History (Handler σ) :=
  fun n => (u n).reference

private theorem runs {u : History (Host P g E Inv)} {a n t x f} :
    Run (source P g E Inv) u a n t x f ↔ Run (machine P) (handlers u) a n t x f := by
  constructor
  · intro run
    induction run with
    | pause => exact .pause ..
    | stop h => exact .stop h
    | move h _ ih => exact .move h ih
  · generalize eq : handlers u = hs
    intro run
    induction run generalizing u with
    | pause => exact .pause ..
    | stop h => cases eq; exact .stop h
    | move h _ ih => cases eq; exact .move h (ih (u := tail u) rfl)

private theorem related_eq {x y : Option Exit} (h : Related Eq x y) : x = y := by
  cases x <;> cases y
  · rfl
  · contradiction
  · contradiction
  · exact congrArg some h

/-- For every history, pair all finite executions with exactly the same
tick count, ordered events, optional exit and world state. Keep each
resumable machine configuration related, in both directions. -/
structure Agreement (P : Program) (g : IRProgram) (E : List EffId) (R : Ty) (Inv : σ → Prop)
    (hs : History (Handler σ)) (u : History (Host P g E Inv)) (a : Config × σ) (b : State σ) : Prop where
  forward : ∀ {n t x f}, Run (machine P) hs a n t x f →
    ∃ d, Run (target P g E Inv) u b n t x d ∧ StateRel P g E R Inv f d
  backward : ∀ {n t x d}, Run (target P g E Inv) u b n t x d →
    ∃ f, Run (machine P) hs a n t x f ∧ StateRel P g E R Inv f d
  prefixes : ∀ t, Prefix (machine P) hs a t ↔ Prefix (target P g E Inv) u b t
  infinite : ∀ ts, Infinite (machine P) hs a ts ↔ Infinite (target P g E Inv) u b ts
  diverges : Diverges (machine P) hs a ↔ Diverges (target P g E Inv) u b

variable {s : Snapshot} {e : Expr}

/-- The local proof is discharged by the actual lowering and step theorems.
There is no simulation, termination or confluence hypothesis. -/
theorem lower_agreement (hp : s.toProgram.WellTyped) (ht : HasType s.toProgram [] E e R)
    (low : lower s e = .ok g) (bound : Boundary s.toProgram E R)
    (u : History (Host s.toProgram g E Inv)) {z : σ} (hz : Inv z) :
    Agreement s.toProgram g E R Inv (handlers u) u (Config.start e, z) (g.start, z) := by
  obtain ⟨prog, entry, _⟩ := lower_sound low
  have rel : StateRel s.toProgram g E R Inv (Config.start e, z) (g.start, z) :=
    ⟨rfl, hz, start_safe ht, start_sim entry⟩
  obtain ⟨fw, bw, pre, inf, div⟩ := correspond (bisim hp prog bound) rel u
  refine ⟨?_, ?_, ?_, inf, div⟩
  · intro n t x f run
    obtain ⟨y, d, rest, result, state⟩ := fw (runs.mpr run)
    cases related_eq result
    exact ⟨d, rest, state⟩
  · intro n t x d run
    obtain ⟨y, f, rest, result, state⟩ := bw run
    have eq : y = x := related_eq (show Related Eq y x from by
      cases x <;> cases y <;> exact result)
    cases eq
    exact ⟨f, runs.mp rest, state⟩
  · intro t
    rw [← pre]
    simp only [Prefix, runs]

/-- An ordinary reference handler supplies the environment independently of
the target. A nonliteral reply is explicitly refused outside the typed
domain. On that domain the reply type rules this branch out. -/
def liftBase (base : ∀ op ∈ E, ∀ sig, P.eff? op = some sig → sig.res.isBase = true)
    (h : Handler σ) (wt : HandlerWT P E h Inv) : Host P g E Inv where
  reference := h
  typed := wt
  act s op v := match h.handle s op v with
    | (z, .abort why) => (z, .abort why)
    | (z, .respond (.lit l)) => (z, .respond (.lit l) (.lit l) .lit)
    | (z, .respond _) => (z, .abort "expected a literal host reply")
  agree s op v sig hi hop hs hv := by
    have hr := (wt.ok s op v sig hi hop hs hv).2
    simp only [handler]
    rcases he : h.handle s op v with ⟨z, ans⟩
    rw [he] at hr
    cases ans with
    | abort => rfl
    | respond r =>
      obtain ⟨l, rfl, _⟩ := (hr r rfl).base (base op hop sig hs)
      rfl

/-- A callback returned by an external host cannot be smuggled into
an empty lifted function table, even when its source type is correct. -/
theorem no_callback (empty : g.funs = []) (env : List Value) (body : Expr) (w : IRValue) :
    ¬ ValRel g (.clo env body) w := by
  intro rel
  cases rel with
  | clo _ code _ => simp [empty] at code

/-- Quantify directly over independent source handler histories. No
paired host, code table coverage or response representation is assumed. -/
theorem lower_base_history (hp : s.toProgram.WellTyped) (ht : HasType s.toProgram [] E e R)
    (low : lower s e = .ok g) (bound : Boundary s.toProgram E R)
    (base : ∀ op ∈ E, ∀ sig, s.toProgram.eff? op = some sig → sig.res.isBase = true)
    (u : History (Handler σ)) (wt : ∀ n, HandlerWT s.toProgram E (u n) Inv)
    {z : σ} (hz : Inv z) :
    Agreement s.toProgram g E R Inv u (fun n => liftBase base (u n) (wt n))
      (Config.start e, z) (g.start, z) :=
  lower_agreement hp ht low bound (fun n => liftBase base (u n) (wt n)) hz

/-- Every drive has a matching target cut. Conversely, for each target
run, the same source continuation works at every fitting budget. We
retain the actual continuation because erasure need not be injective. -/
theorem lower_drive (hp : s.toProgram.WellTyped) (ht : HasType s.toProgram [] E e R)
    (low : lower s e = .ok g) (bound : Boundary s.toProgram E R)
    (h : Host s.toProgram g E Inv) {z : σ} (hz : Inv z) :
    (∀ fuel, ∃ n t x f b, Run (target s.toProgram g E Inv) (fun _ => h) (g.start, z) n t x b ∧
        StateRel s.toProgram g E R Inv f b ∧ Fits fuel n x ∧
        drive s.toProgram h.reference z fuel (Config.start e) = render n t x f) ∧
    (∀ {n t x b}, Run (target s.toProgram g E Inv) (fun _ => h) (g.start, z) n t x b →
      ∃ f, StateRel s.toProgram g E R Inv f b ∧ ∀ fuel, Fits fuel n x →
        drive s.toProgram h.reference z fuel (Config.start e) = render n t x f) ∧
    (Diverges (target s.toProgram g E Inv) (fun _ => h) (g.start, z) ↔
      ∀ fuel, ∃ c, (drive s.toProgram h.reference z fuel (Config.start e)).outcome =
        .exhausted c) := by
  have eq := lower_agreement hp ht low bound (fun _ => h) hz
  refine ⟨?_, ?_, eq.diverges.symm.trans (diverges_iff _ _ _)⟩
  · intro fuel
    obtain ⟨n, t, x, f, run, fit, out⟩ :=
      (drive_iff s.toProgram h.reference (Config.start e, z) fuel _).mp rfl
    obtain ⟨b, next, rel⟩ := eq.forward run
    exact ⟨n, t, x, f, b, next, rel, fit, out.symm⟩
  · intro n t x b next
    obtain ⟨f, run, rel⟩ := eq.backward next
    exact ⟨f, rel, fun fuel fit =>
      (drive_iff s.toProgram h.reference (Config.start e, z) fuel _).mpr
        ⟨n, t, x, f, run, fit, rfl⟩⟩


/-! A closed application of the translation theorem. The recursive closure
sends one request per iteration, using the host reply as its next input. -/
namespace Pulse

def store := Snapshot.ofList [("pulse", .effect ⟨.unit, .unit⟩)]
def body : Expr := .app (.var 1) (.perform "pulse" (.var 0))
def entry : Expr := .app (.fn .unit ["pulse"] .unit body) (.lit .unit)
def compiled : IRProgram :=
  ⟨[⟨.app (.var 1) (.perform "pulse" (.var 0))⟩], [], .app (.mkClo 0) (.lit .unit)⟩

private theorem lookup {op sig} (hs : store.toProgram.eff? op = some sig) :
    sig = ⟨.unit, .unit⟩ := by
  have es : store.entries = [("pulse", .effect ⟨.unit, .unit⟩)] := rfl
  simp only [Snapshot.toProgram, Snapshot.get?_eq_lookup, es, List.lookup] at hs
  cases eq : op == "pulse" <;> rw [eq] at hs <;> cases hs
  rfl

private theorem wf : store.toProgram.WellTyped where
  eff_closed _ _ hs := by cases lookup hs; exact ⟨rfl, rfl⟩
  def_typed key _ hs := by
    have es : store.entries = [("pulse", .effect ⟨.unit, .unit⟩)] := rfl
    simp only [Snapshot.toProgram, Snapshot.get?_eq_lookup, es, List.lookup] at hs
    cases eq : key == "pulse" <;> rw [eq] at hs <;> cases hs

private theorem typed : HasType store.toProgram [] ["pulse"] entry .unit :=
  .app (.fn (.app (L := ["pulse"]) (A := .unit) (.var rfl)
    (.perform (sig := ⟨.unit, .unit⟩) (by simp) rfl (.var rfl)) (List.Subset.refl _)))
    .lit (List.Subset.refl _)

private theorem boundary : Boundary store.toProgram ["pulse"] .unit :=
  base_boundary rfl (fun _ _ _ hs => by cases lookup hs; rfl)

def counter : Handler Nat where
  handle s _ _ := (s + 1, .respond (.lit .unit))

private theorem counter_typed :
    HandlerWT store.toProgram ["pulse"] counter (fun _ => True) := by
  constructor
  intro s op v sig _ _ hs _
  cases lookup hs
  refine ⟨trivial, ?_⟩
  intro r hr
  cases hr
  exact .lit

def count : Host store.toProgram compiled ["pulse"] (fun _ : Nat => True) :=
  liftBase (fun _ _ _ hs => by cases lookup hs; rfl) counter counter_typed

private def again : Config := .eval body [.lit .unit, .clo [] body] []

def events : Nat → Trace
  | 0 => []
  | n + 1 => .request "pulse" (.lit .unit) :: .response (.lit .unit) :: events n

private theorem rounds : ∀ n z : Nat,
    Run (machine store.toProgram) (fixed counter) (again, z)
      (n * 7) (events n) none (again, z + n)
  | 0, _ => .pause ..
  | n + 1, z => by
    rw [Nat.succ_mul, ← Nat.add_assoc, Nat.add_right_comm z n 1]
    exact .move (t := []) rfl (.move (t := []) rfl (.move (t := []) rfl
      (.move (t := []) rfl (.move (t := []) rfl
        (.move (t := [.request "pulse" (.lit .unit), .response (.lit .unit)]) rfl
          (.move (t := []) rfl (rounds n (z + 1))))))))

/-- An arbitrary number of successful requests on the actual lifted
closure, with the exact replies, counter value and resumable boundary. -/
theorem trace (n z : Nat) :
    ∃ c, Run (target store.toProgram compiled ["pulse"] (fun _ : Nat => True))
      (fun _ => count) (compiled.start, z) (n * 7 + 5) (events n) none (c, z + n) := by
  have run : Run (machine store.toProgram) (fixed counter)
      (Config.start entry, z) (n * 7 + 5) (events n) none (again, z + n) :=
    .move (t := []) rfl (.move (t := []) rfl (.move (t := []) rfl
      (.move (t := []) rfl (.move (t := []) rfl (rounds n z)))))
  have eq := lower_base_history wf typed (g := compiled) rfl boundary
    (fun _ _ _ hs => by cases lookup hs; rfl) (fixed counter) (fun _ => counter_typed)
    (z := z) trivial
  obtain ⟨⟨c, w⟩, path, rel⟩ := eq.forward run
  have hw : z + n = w := rel.1
  exact ⟨c, hw.symm ▸ path⟩

private theorem endless : ∀ (fuel z : Nat), ∃ c,
    (drive store.toProgram counter z fuel again).outcome = .exhausted c
  | 0, _ | 1, _ | 2, _ | 3, _ | 4, _ | 5, _ | 6, _ => ⟨_, rfl⟩
  | n + 7, z => endless n (z + 1)

private theorem starts : ∀ (fuel z : Nat), ∃ c,
    (drive store.toProgram counter z fuel (Config.start entry)).outcome = .exhausted c
  | 0, _ | 1, _ | 2, _ | 3, _ | 4, _ => ⟨_, rfl⟩
  | n + 5, z => endless n z

/-- A concrete successful lowering with an infinite, state-changing run. -/
theorem diverges (z : Nat) :
    lower store entry = .ok compiled ∧
    Diverges (target store.toProgram compiled ["pulse"] (fun _ : Nat => True))
      (fun _ => count) (compiled.start, z) :=
  ⟨rfl, (lower_drive wf typed rfl boundary count (z := z) trivial).2.2.mpr
    (fun fuel => starts fuel z)⟩

end Pulse

end Noema.IRLockstep
