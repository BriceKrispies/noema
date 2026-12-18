import Noema.Sim.Drive

/-!
# Lockstep trace correspondence (WG-7160)

An input can pair an environmental choice with a scheduling decision.
Fix the same history on both sides, even on silent ticks. The relations
can still admit multiple successors. Every execution must be matched,
including infinite executions with only finitely many visible events.

This is a sufficient condition for systems with matching ticks. It does
not justify erasing unbounded internal work or rescheduling a callback.
-/
namespace Noema.Lockstep

abbrev History (I : Type) := Nat → I

/-- Combine external inputs and scheduler choices at the same tick index.
For request-indexed responses, a state can carry its own response cursor. -/
def scheduled (responses : History E) (schedule : History C) : History (E × C) :=
  fun n => (responses n, schedule n)

def tail (u : History I) : History I := fun n => u (n + 1)

/-- A tick emits an ordered chunk of events, possibly empty. Only a move
can have a continuation. A stop records its result and final state. -/
structure System (I S O : Type) where
  move : S → I → Trace → S → Prop
  stop : S → I → Trace → O → S → Prop

variable {I S T X Y : Type} {A : System I S X} {B : System I T Y}
  {R : S → T → Prop} {V : X → Y → Prop} {s : S} {b : T}

/-- A finite execution records its tick count. A pause is a cut before
the next tick, without an event or a conclusion about termination. -/
inductive Run (A : System I S X) : History I → S → Nat → Trace → Option X → S → Prop
  | pause (u s) : Run A u s 0 [] none s
  | stop {u s t x f} : A.stop s (u 0) t x f → Run A u s 1 t (some x) f
  | move {u s t a n ts o f} : A.move s (u 0) t a → Run A (tail u) a n ts o f →
      Run A u s (n + 1) (t ++ ts) o f

/-- Existential closure over all choices, with a cut permitted inside a
chunk, such as between a request and its reply. -/
def Prefix (A : System I S X) (u : History I) (s : S) (t : Trace) : Prop :=
  ∃ rest n o f, Run A u s n (t ++ rest) o f

/-- One coherent stream of states, including silent moves. Arbitrarily
long finite executions need not supply such a stream. -/
def Infinite (A : System I S X) (u : History I) (s : S) (chunks : Nat → Trace) : Prop :=
  ∃ states : Nat → S, states 0 = s ∧
    ∀ n, A.move (states n) (u n) (chunks n) (states (n + 1))

def Diverges (A : System I S X) (u : History I) (s : S) : Prop :=
  ∃ chunks, Infinite A u s chunks

structure Simulation (A : System I S X) (B : System I T Y) (R : S → T → Prop)
    (V : X → Y → Prop) : Prop where
  move : ∀ {s b i t a}, R s b → A.move s i t a → ∃ d, B.move b i t d ∧ R a d
  stop : ∀ {s b i t x a}, R s b → A.stop s i t x a →
    ∃ y d, B.stop b i t y d ∧ V x y ∧ R a d

structure Bisimulation (A : System I S X) (B : System I T Y) (R : S → T → Prop)
    (V : X → Y → Prop) : Prop where
  forward : Simulation A B R V
  backward : Simulation B A (fun b s => R s b) (fun y x => V x y)

/-- A pause cannot match a return, failure or abort. -/
def Related (V : X → Y → Prop) : Option X → Option Y → Prop
  | none, none => True
  | some x, some y => V x y
  | _, _ => False

def Matches (A : System I S X) (B : System I T Y) (R : S → T → Prop)
    (V : X → Y → Prop) (u : History I) (s : S) (b : T) : Prop :=
  ∀ {n t x f}, Run A u s n t x f →
    ∃ y d, Run B u b n t y d ∧ Related V x y ∧ R f d

private theorem Simulation.runs (sim : Simulation A B R V) (rel : R s b) (u : History I) :
    Matches A B R V u s b := by
  intro n t x f run
  induction run generalizing b with
  | pause => exact ⟨none, b, .pause .., trivial, rel⟩
  | stop h =>
    obtain ⟨y, d, step, result, state⟩ := sim.stop rel h
    exact ⟨some y, d, .stop step, result, state⟩
  | move h _ ih =>
    obtain ⟨d, step, state⟩ := sim.move rel h
    obtain ⟨y, f, rest, result, final⟩ := ih state
    exact ⟨y, f, .move step rest, result, final⟩

private theorem Matches.prefixes {u : History I} {t : Trace}
    (sim : Matches A B R V u s b) (h : Prefix A u s t) : Prefix B u b t := by
  obtain ⟨rest, n, o, f, run⟩ := h
  obtain ⟨y, d, run', _, _⟩ := sim run
  exact ⟨rest, n, y, d, run'⟩

/-- Choose a successor from the *current* matched state, then recur. The
subtype maintains the relation with this particular source path at every
index. No finite branching hypothesis is needed. -/
private theorem Simulation.infinite (sim : Simulation A B R V) (rel : R s b)
    {u : History I} {ts : Nat → Trace} (h : Infinite A u s ts) : Infinite B u b ts := by
  obtain ⟨a, start, step⟩ := h
  subst s
  let next := fun n (d : {d // R (a n) d}) =>
    sim.move d.property (step n)
  let states : ∀ n, {d // R (a n) d} :=
    Nat.rec ⟨b, rel⟩ fun n d =>
      ⟨Classical.choose (next n d), (Classical.choose_spec (next n d)).2⟩
  exact ⟨fun n => (states n).val, rfl,
    fun n => (Classical.choose_spec (next n (states n))).1⟩

/-- Equality of ordered prefix and infinite trace sets, with a related
outcome and final state for each finite execution in both directions.
The input history is universally quantified, so an independently justified
contract may restrict it without changing the theorem. -/
theorem correspond (sim : Bisimulation A B R V) (rel : R s b) (u : History I) :
    Matches A B R V u s b ∧ Matches B A (fun b s => R s b) (fun y x => V x y) u b s ∧
    (∀ t, Prefix A u s t ↔ Prefix B u b t) ∧
    (∀ ts, Infinite A u s ts ↔ Infinite B u b ts) ∧
    (Diverges A u s ↔ Diverges B u b) := by
  have f : Matches A B R V u s b := sim.forward.runs rel u
  have g : Matches B A (fun b s => R s b) (fun y x => V x y) u b s :=
    sim.backward.runs rel u
  have inf : ∀ ts, Infinite A u s ts ↔ Infinite B u b ts :=
    fun _ => ⟨sim.forward.infinite rel, sim.backward.infinite rel⟩
  exact ⟨f, g, fun _ => ⟨f.prefixes, g.prefixes⟩, inf, exists_congr inf⟩

/-! ## Reference machine with a stateful handler -/

/-- The replay-only and fuel diagnostics are excluded by construction. -/
def Terminal : DriveOutcome → Prop
  | .exhausted .. | .needResponse .. => False
  | .value .. | .failed .. | .aborted .. | .stuck .. => True

abbrev Exit := {o : DriveOutcome // Terminal o}

variable {σ : Type}

structure Tick (σ : Type) where
  events : Trace
  result : Option Exit
  state : Config × σ

/-- One reference machine step. A terminal tick keeps the configuration
where execution ended and the handler state *after* any abort. -/
def tick (P : Program) (h : Handler σ) (a : Config × σ) : Tick σ :=
  match step P a.1 with
  | .next c => ⟨[], none, c, a.2⟩
  | .done v => ⟨[.final v], some ⟨.value v, trivial⟩, a⟩
  | .failed m => ⟨[.failure m], some ⟨.failed m, trivial⟩, a⟩
  | .stuck w => ⟨[.stuck w], some ⟨.stuck w, trivial⟩, a⟩
  | .request op arg k =>
    match h.handle a.2 op arg with
    | (s, .abort why) =>
      ⟨[.request op arg, .abort why], some ⟨.aborted why, trivial⟩, a.1, s⟩
    | (s, .respond r) => ⟨[.request op arg, .response r], none, resume k r, s⟩

def machine (P : Program) : System (Handler σ) (Config × σ) Exit where
  move a h t f := tick P h a = ⟨t, none, f⟩
  stop a h t x f := tick P h a = ⟨t, some x, f⟩

def fixed (h : Handler σ) : History (Handler σ) := fun _ => h

/-- Reintroduce the drive diagnostic only when rendering a resumable cut. -/
def render (n : Nat) (t : Trace) (o : Option Exit) (f : Config × σ) : DriveResult σ :=
  match o with
  | none => ⟨.exhausted f.1, t ++ [.outOfFuel], n, f.2⟩
  | some x => ⟨x.val, t, n, f.2⟩

def Fits (fuel n : Nat) : Option Exit → Prop
  | none => n = fuel
  | some _ => n ≤ fuel

private def prepend (t : Trace) (d : DriveResult σ) : DriveResult σ :=
  { d with trace := t ++ d.trace, steps := d.steps + 1 }

private theorem prepend_render (t : Trace) (n : Nat) (ts : Trace) (o : Option Exit)
    (f : Config × σ) :
    prepend t (render n ts o f) = render (n + 1) (t ++ ts) o f := by
  cases o <;> simp [prepend, render, List.append_assoc]

private theorem drive_succ (P : Program) (h : Handler σ) (a : Config × σ) (fuel : Nat) :
    drive P h a.2 (fuel + 1) a.1 =
      match tick P h a with
      | ⟨t, none, f⟩ => prepend t (drive P h f.2 fuel f.1)
      | ⟨t, some x, f⟩ => render 1 t (some x) f := by
  simp only [drive, tick]
  rw [driveCore]
  cases hs : step P a.1 with
  | request op arg k =>
    simp only []
    rcases he : h.handle a.2 op arg with ⟨w, r⟩
    cases r <;> rfl
  | _ => rfl

private theorem run_drive {P : Program} {h : Handler σ} {a f : Config × σ}
    {n t o u} (run : Run (machine P) u a n t o f) (same : u = fixed h)
    {fuel} (fits : Fits fuel n o) :
    drive P h a.2 fuel a.1 = render n t o f := by
  induction run generalizing fuel with
  | pause =>
    change 0 = fuel at fits
    subst fuel
    rfl
  | @stop u a t x f step =>
    subst u
    change tick P h a = ⟨t, some x, f⟩ at step
    change 1 ≤ fuel at fits
    cases fuel with
    | zero => contradiction
    | succ n => rw [drive_succ, step]
  | @move u a t b n ts o f step _ ih =>
    subst u
    change tick P h a = ⟨t, none, b⟩ at step
    cases fuel with
    | zero => cases o <;> simp [Fits] at fits
    | succ m =>
      have small : Fits m n o := by cases o <;> simpa [Fits] using fits
      rw [drive_succ, step]
      exact (congrArg (prepend t) (ih rfl small)).trans (prepend_render ..)

/-- An exact characterisation of the actual bounded drive, including
its trace, result, tick count and final handler state. -/
theorem drive_iff (P : Program) (h : Handler σ) (a : Config × σ) (fuel : Nat)
    (d : DriveResult σ) :
    drive P h a.2 fuel a.1 = d ↔
      ∃ n t o f, Run (machine P) (fixed h) a n t o f ∧ Fits fuel n o ∧ render n t o f = d := by
  constructor
  · rintro rfl
    induction fuel generalizing a with
    | zero => exact ⟨0, [], none, a, .pause .., rfl, rfl⟩
    | succ fuel ih =>
      rw [drive_succ]
      rcases e : tick P h a with ⟨t, o, b⟩
      cases o with
      | some x => exact ⟨1, t, some x, b, .stop e, Nat.succ_pos _, rfl⟩
      | none =>
        obtain ⟨n, ts, o, f, run, fits, eq⟩ := ih b
        have more : Fits (fuel + 1) (n + 1) o := by
          cases o <;> simpa [Fits] using fits
        exact ⟨n + 1, t ++ ts, o, f, .move e run, more,
          (prepend_render t n ts o f).symm.trans (congrArg (prepend t) eq)⟩
  · rintro ⟨n, t, o, f, run, fits, rfl⟩
    exact run_drive run rfl fits

private def Exhausts (P : Program) (h : Handler σ) (a : Config × σ) : Prop :=
  ∀ fuel, ∃ c, (drive P h a.2 fuel a.1).outcome = .exhausted c

private theorem continues {P : Program} {h : Handler σ} {a : Config × σ}
    (all : Exhausts P h a) :
    (tick P h a).result = none ∧ Exhausts P h (tick P h a).state := by
  rcases e : tick P h a with ⟨t, o, b⟩
  cases o with
  | none =>
    refine ⟨rfl, fun n => ?_⟩
    obtain ⟨c, eq⟩ := all (n + 1)
    rw [drive_succ, e] at eq
    exact ⟨c, eq⟩
  | some x =>
    obtain ⟨c, eq⟩ := all 1
    rw [drive_succ P h a 0, e] at eq
    change x.val = .exhausted c at eq
    have term := x.property
    rw [eq] at term
    contradiction

/-- Only for the deterministic reference step and one fixed handler:
a coherent infinite execution exists exactly when *every* budget
exhausts. Exhaustion at a particular budget remains inconclusive. -/
theorem diverges_iff (P : Program) (h : Handler σ) (a : Config × σ) :
    Diverges (machine P) (fixed h) a ↔
      ∀ fuel, ∃ c, (drive P h a.2 fuel a.1).outcome = .exhausted c := by
  constructor
  · intro inf fuel
    induction fuel generalizing a with
    | zero => exact ⟨a.1, rfl⟩
    | succ n ih =>
      obtain ⟨ts, states, start, move⟩ := inf
      subst a
      have first : tick P h (states 0) = ⟨ts 0, none, states 1⟩ := move 0
      rw [drive_succ, first]
      exact ih (states 1) ⟨tail ts, tail states, rfl, fun i => move (i + 1)⟩
  · intro all
    let states : Nat → Config × σ := Nat.rec a (fun _ b => (tick P h b).state)
    have inexhaustible (n) : Exhausts P h (states n) := by
      induction n with
      | zero => exact all
      | succ _ ih => exact (continues ih).2
    refine ⟨fun n => (tick P h (states n)).events, states, rfl, fun n => ?_⟩
    change tick P h (states n) =
      ⟨(tick P h (states n)).events, none, (tick P h (states n)).state⟩
    rw [← (continues (inexhaustible n)).1]

/-- Transfer from any source with a proved local bisimulation to the
actual reference drive. Each source run has a matching drive at every
applicable budget. Conversely every drive has a source execution with
the same ordered events and related result and final state. -/
theorem drive_correspond {P : Program} {A : System (Handler σ) S X}
    {R : S → Config × σ → Prop} {V : X → Exit → Prop} {a : Config × σ}
    (sim : Bisimulation A (machine P) R V) (rel : R s a) (h : Handler σ) :
    (∀ {n t x f}, Run A (fixed h) s n t x f →
      ∃ y d, Related V x y ∧ R f d ∧
        ∀ fuel, Fits fuel n y → drive P h a.2 fuel a.1 = render n t y d) ∧
    (∀ fuel, ∃ n t x f y d, Run A (fixed h) s n t x f ∧ Related V x y ∧ R f d ∧
      Fits fuel n y ∧ drive P h a.2 fuel a.1 = render n t y d) ∧
    (Diverges A (fixed h) s ↔
      ∀ fuel, ∃ c, (drive P h a.2 fuel a.1).outcome = .exhausted c) := by
  obtain ⟨fw, bw, _, _, div⟩ := correspond sim rel (fixed h)
  refine ⟨?_, ?_, div.trans (diverges_iff P h a)⟩
  · intro n t x f run
    obtain ⟨y, d, run', result, state⟩ := fw run
    exact ⟨y, d, result, state, fun _ fits => run_drive run' rfl fits⟩
  · intro fuel
    obtain ⟨n, t, y, d, run, fits, eq⟩ := (drive_iff P h a fuel _).mp rfl
    obtain ⟨x, f, run', result, state⟩ := bw run
    refine ⟨n, t, x, f, y, d, run', ?_, state, fits, eq.symm⟩
    cases x <;> cases y <;> exact result

end Noema.Lockstep
