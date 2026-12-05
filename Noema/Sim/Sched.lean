import Noema.Sim.Drive
/-!
# Deterministic simulation scheduler

A pure discrete-event simulator for several machine processes.

* **Virtual time** (`World.now : Nat`) advances only when no process can run:
  to the next wake-up or message delivery.  It never goes backwards.
* **Randomness** is a pure splitmix64 stream seeded once (`World.rng`).  The
  seed resolves every nondeterministic choice: which enabled process runs next,
  `sim.choose n`, environment random words, and fault decisions.
* **Effects**.  `sim.send` (argument: a constructor value whose fields are
  `[lit (int dst), payload]`), `sim.recv` (blocks until the inbox is non-empty;
  response: the payload), `sim.choose` (argument `lit (int n)`, `n > 0`;
  response a seed-chosen `lit (int k)`, `k < n`) and `sim.now` are handled by
  the scheduler; every other effect goes to the pluggable `Env` handler, whose
  result carries a latency in virtual time.
* **Faults** are a handler transformer (`Env.withFaults`) and a message-level
  policy (`SimConfig.msgFaults`), both decided from the seeded stream.
* The whole state is the value `World`; a `SimSnapshot` is a copy of it.
* The **trace** (`Log`) carries causal links: each event has an id (its index)
  and the ids of the events it happens-after.  The type `Log` itself guarantees
  that dependencies point strictly backwards.
-/
namespace Noema

/-! ## Seeded pseudo-random stream (splitmix64) -/

def SplitMix.next (s : UInt64) : UInt64 × UInt64 :=
  let s' := s + 0x9E3779B97F4A7C15
  let z1 := (s' ^^^ (s' >>> 30)) * 0xBF58476D1CE4E5B9
  let z2 := (z1 ^^^ (z1 >>> 27)) * 0x94D049BB133111EB
  (z2 ^^^ (z2 >>> 31), s')

/-- A number below `n` (0 when `n = 0`) and the next stream state. -/
def SplitMix.below (s : UInt64) (n : Nat) : Nat × UInt64 :=
  let (r, s') := SplitMix.next s
  (if n = 0 then 0 else r.toNat % n, s')

theorem SplitMix.below_lt (s : UInt64) (n : Nat) (hn : 0 < n) : (SplitMix.below s n).1 < n := by
  have hn0 : n ≠ 0 := by omega
  simp only [SplitMix.below, hn0, ite_false]
  exact Nat.mod_lt _ hn

/-! ## Faults -/

inductive Fault where
  | pass
  | drop
  | delay (by_ : Nat)
  | error (v : Value)

/-- A fault policy decides, from the operation and a seeded random word. -/
abbrev FaultPolicy := EffId → UInt64 → Fault

/-- Probabilistic rule (probabilities in permille, applied in order drop,
delay, error). -/
structure FaultRule where
  applies : EffId → Bool
  dropPm : Nat
  delayPm : Nat
  delayBy : Nat
  errorPm : Nat
  errorValue : Value

def FaultRule.decide (r : FaultRule) (op : EffId) (w : UInt64) : Fault :=
  if r.applies op then
    let x := w.toNat % 1000
    if x < r.dropPm then .drop
    else if x < r.dropPm + r.delayPm then .delay r.delayBy
    else if x < r.dropPm + r.delayPm + r.errorPm then .error r.errorValue
    else .pass
  else .pass

/-- The first rule that decides on something other than `pass` wins. -/
def faultsOfRules (rules : List FaultRule) : FaultPolicy := fun op w =>
  rules.foldr (fun r acc => match r.decide op w with | .pass => acc | f => f) .pass

def noFaults : FaultPolicy := fun _ _ => .pass

/-- The simulated environment: effect handler with state `ε`.  Arguments: state,
virtual time, process id, operation, argument, a random word.  Result: new
state, answer, latency (virtual time until the process resumes). -/
structure Env (ε : Type) where
  handle : ε → Nat → Nat → EffId → Value → UInt64 → ε × HandlerResult × Nat

/-- Fault injection as a handler transformer. -/
def Env.withFaults (pol : FaultPolicy) (e : Env ε) : Env ε where
  handle s now pid op arg w :=
    match pol op w with
    | .pass => e.handle s now pid op arg (SplitMix.next w).1
    | .drop => (s, .abort "fault: dropped", 0)
    | .delay n =>
      let (s', r, l) := e.handle s now pid op arg (SplitMix.next w).1
      (s', r, l + n)
    | .error v => (s, .respond v, 0)

/-! ## The trace with causal links -/

inductive EvKind where
  | send (dst : Nat) (payload : Value) (deliverAt : Option Nat)
  | recv (payload : Value)
  | choice (n k : Nat)
  | effect (op : EffId) (arg : Value) (res : HandlerResult)
  | finish (v : Value)
  | fail (msg : String)
  | stuck (why : String)
  | abort (reason : String)
  deriving Repr, Inhabited

structure SimEvent where
  /-- Equal to the event's index in the trace. -/
  id : Nat
  time : Nat
  pid : Nat
  kind : EvKind
  /-- Events this one happens-after. -/
  deps : List Nat
  deriving Repr, Inhabited

/-- Ids are indices and dependencies point strictly backwards. -/
def CausalWF (l : List SimEvent) : Prop :=
  ∀ (i : Nat) (e : SimEvent), l[i]? = some e → e.id = i ∧ ∀ d ∈ e.deps, d < i

theorem CausalWF.snoc {l : List SimEvent} (h : CausalWF l) (e : SimEvent)
    (hid : e.id = l.length) (hd : ∀ d ∈ e.deps, d < l.length) : CausalWF (l ++ [e]) := by
  intro i e' hi
  by_cases hlt : i < l.length
  · rw [List.getElem?_append_left hlt] at hi
    exact h i e' hi
  · have hge : l.length ≤ i := by omega
    rw [List.getElem?_append_right hge] at hi
    cases hk : i - l.length with
    | zero =>
      rw [hk] at hi
      simp at hi
      subst hi
      have hi' : i = l.length := by omega
      subst hi'
      exact ⟨hid, hd⟩
    | succ m => rw [hk] at hi; simp at hi

/-- An append-only event log; well-formedness is part of the type. -/
structure Log where
  events : List SimEvent
  wf : CausalWF events

def Log.empty : Log := ⟨[], fun i e h => by simp at h⟩

/-- Append an event.  Dependencies are restricted to already issued ids (the
simulator only ever passes such ids, in which case nothing is dropped:
`Log.emit_deps`). -/
def Log.emit (l : Log) (time pid : Nat) (kind : EvKind) (deps : List Nat) : Log × Nat :=
  let ev : SimEvent := ⟨l.events.length, time, pid, kind, deps.filter (· < l.events.length)⟩
  (⟨l.events ++ [ev], l.wf.snoc ev rfl (fun d hd => by simp [ev, List.mem_filter] at hd; exact hd.2)⟩,
    l.events.length)

/-- If all given dependencies are already issued ids, none is dropped. -/
theorem Log.emit_deps (l : Log) (time pid : Nat) (kind : EvKind) (deps : List Nat)
    (h : ∀ d ∈ deps, d < l.events.length) :
    ((l.emit time pid kind deps).1.events[l.events.length]?).map (·.deps) = some deps := by
  simp only [Log.emit]
  rw [List.getElem?_append_right (Nat.le_refl _)]
  simp only [Nat.sub_self, List.getElem?_cons_zero, Option.map_some]
  congr 1
  exact List.filter_eq_self.mpr (fun d hd => by simpa using h d hd)

/-- Every causal dependency of an event appears earlier in the trace. -/
theorem trace_causal_order (l : Log) :
    ∀ (i : Nat) (e : SimEvent), l.events[i]? = some e →
      ∀ d ∈ e.deps, ∃ (j : Nat) (e' : SimEvent), j < i ∧ l.events[j]? = some e' ∧ e'.id = d := by
  intro i e hi d hd
  obtain ⟨_, hdep⟩ := l.wf i e hi
  have hlt := hdep d hd
  obtain ⟨hlen, _⟩ := List.getElem?_eq_some_iff.mp hi
  have hj : d < l.events.length := by omega
  refine ⟨d, l.events[d], hlt, List.getElem?_eq_getElem hj, ?_⟩
  exact (l.wf d _ (List.getElem?_eq_getElem hj)).1

/-! ## World -/

inductive PStatus where
  /-- Runnable from this virtual time on, from `Proc.cfg`. -/
  | ready (at_ : Nat)
  /-- Blocked in `sim.recv`; resumes with the continuation `k`. -/
  | waitingRecv (k : List Frame)
  | done (v : Value)
  | failed (msg : String)
  | stuck (why : String)
  | aborted (reason : String)
  deriving Repr, Inhabited

structure Proc where
  cfg : Config
  status : PStatus
  /-- Delivered messages: payload and the id of the send event. -/
  inbox : List (Value × Nat)
  /-- Last event of this process (program order). -/
  last : Option Nat
  deriving Repr, Inhabited

def Proc.init (c : Config) : Proc := ⟨c, .ready 0, [], none⟩

/-- A message in flight. -/
structure Msg where
  dst : Nat
  payload : Value
  deliverAt : Nat
  cause : Nat
  deriving Repr, Inhabited

structure World (ε : Type) where
  now : Nat
  rng : UInt64
  procs : List Proc
  net : List Msg
  env : ε
  log : Log

/-- Static simulation parameters. -/
structure SimConfig (ε : Type) where
  P : Program
  env : Env ε
  /-- Fault policy applied to `sim.send`. -/
  msgFaults : FaultPolicy
  /-- Base network latency. -/
  netLatency : Nat
  /-- Machine steps a process runs between scheduling decisions. -/
  slice : Nat

def World.init (seed : UInt64) (env : ε) (cfgs : List Config) : World ε :=
  ⟨0, seed, cfgs.map Proc.init, [], env, Log.empty⟩

def World.trace (w : World ε) : List SimEvent := w.log.events

/-- A snapshot is the whole scheduler state. -/
structure SimSnapshot (ε : Type) where
  world : World ε

def World.snapshot (w : World ε) : SimSnapshot ε := ⟨w⟩
def SimSnapshot.restore (s : SimSnapshot ε) : World ε := s.world

def World.setProc (w : World ε) (i : Nat) (p : Proc) : World ε :=
  { w with procs := w.procs.set i p }

/-- Record an event of process `i`; returns the id. -/
def World.emit (w : World ε) (i : Nat) (kind : EvKind) (deps : List Nat) : World ε × Nat :=
  let (log', id) := w.log.emit w.now i kind deps
  ({ w with log := log' }, id)

def World.deliverDue (w : World ε) : World ε :=
  let part := w.net.partition (·.deliverAt ≤ w.now)
  let w1 := { w with net := part.2 }
  part.1.foldl (fun w m =>
    match w.procs[m.dst]? with
    | none => w
    | some p => w.setProc m.dst { p with inbox := p.inbox ++ [(m.payload, m.cause)] }) w1

def Proc.enabled (now : Nat) (p : Proc) : Bool :=
  match p.status with
  | .ready t => t ≤ now
  | .waitingRecv _ => !p.inbox.isEmpty
  | _ => false

def World.enabled (w : World ε) : List Nat :=
  (List.range w.procs.length).filter fun i =>
    match w.procs[i]? with
    | some p => p.enabled w.now
    | none => false

/-- Earliest strictly-future wake-up or delivery time. -/
def World.nextWake (w : World ε) : Option Nat :=
  let ts : List Nat :=
    (w.procs.filterMap fun p => match p.status with | .ready t => if w.now < t then some t else none | _ => none)
    ++ (w.net.filterMap fun m => if w.now < m.deliverAt then some m.deliverAt else none)
  ts.foldl (fun acc t => match acc with | none => some t | some a => some (min a t)) none

/-- Complete a receive: pop `(v, cause)`, resume the process. -/
def World.completeRecv (w : World ε) (i : Nat) (p : Proc) (k : List Frame) (v : Value)
    (cause : Nat) (rest : List (Value × Nat)) : World ε :=
  let (w1, id) := w.emit i (.recv v) (cause :: p.last.toList)
  w1.setProc i { p with cfg := resume k v, status := .ready w.now, inbox := rest, last := some id }

def parseSend : Value → Option (Nat × Value)
  | .con _ _ [.lit (.int d), payload] => if 0 ≤ d then some (d.toNat, payload) else none
  | _ => none

/-- Process `i` aborts: its request was malformed or the environment refused. -/
def World.abortProc (w : World ε) (i : Nat) (p : Proc) (why : String) : World ε :=
  let (w1, id) := w.emit i (.abort why) p.last.toList
  w1.setProc i { p with status := .aborted why, last := some id }

/-- Handle one effect request of process `i`. -/
def handleRequest (sc : SimConfig ε) (w : World ε) (i : Nat) (p : Proc) (op : EffId)
    (arg : Value) (k : List Frame) : World ε :=
  if op = "sim.send" then
    match parseSend arg with
    | none => w.abortProc i p "sim.send: malformed argument"
    | some (dst, payload) =>
      let (r, rng') := SplitMix.next w.rng
      let w0 := { w with rng := rng' }
      let fault := sc.msgFaults op r
      let (deliverAt, reply) : Option Nat × Value := match fault with
        | .pass => (some (w.now + sc.netLatency), .lit .unit)
        | .delay n => (some (w.now + sc.netLatency + n), .lit .unit)
        | .drop => (none, .lit .unit)
        | .error v => (none, v)
      let (w1, id) := w0.emit i (.send dst payload deliverAt) p.last.toList
      let w2 := match deliverAt with
        | some t => { w1 with net := w1.net ++ [({ dst := dst, payload := payload, deliverAt := t, cause := id } : Msg)] }
        | none => w1
      w2.setProc i { p with cfg := resume k reply, status := .ready w.now, last := some id }
  else if op = "sim.recv" then
    match p.inbox with
    | (v, cause) :: rest => w.completeRecv i p k v cause rest
    | [] => w.setProc i { p with status := .waitingRecv k }
  else if op = "sim.choose" then
    match arg with
    | .lit (.int n) =>
      if 0 < n then
        let (c, rng') := SplitMix.below w.rng n.toNat
        let w0 := { w with rng := rng' }
        let (w1, id) := w0.emit i (.choice n.toNat c) p.last.toList
        w1.setProc i { p with cfg := resume k (.lit (.int c)), status := .ready w.now, last := some id }
      else w.abortProc i p "sim.choose: non-positive bound"
    | _ => w.abortProc i p "sim.choose: malformed argument"
  else if op = "sim.now" then
    let res := Value.lit (.int w.now)
    let (w1, id) := w.emit i (.effect op arg (.respond res)) p.last.toList
    w1.setProc i { p with cfg := resume k res, status := .ready w.now, last := some id }
  else
    let (r, rng') := SplitMix.next w.rng
    let (env', res, lat) := sc.env.handle w.env w.now i op arg r
    let w0 := { w with rng := rng', env := env' }
    let (w1, id) := w0.emit i (.effect op arg res) p.last.toList
    match res with
    | .respond v =>
      w1.setProc i { p with cfg := resume k v, status := .ready (w.now + lat), last := some id }
    | .abort why =>
      w1.setProc i { p with status := .aborted why, last := some id }

/-- Run process `i` for one scheduling slice. -/
def runSlice (sc : SimConfig ε) (w : World ε) (i : Nat) : World ε :=
  match w.procs[i]? with
  | none => w
  | some p =>
    match p.status with
    | .waitingRecv k =>
      match p.inbox with
      | [] => w
      | (v, cause) :: rest => w.completeRecv i p k v cause rest
    | .ready _ =>
      match (run sc.P sc.slice p.cfg).1 with
      | .exhausted c => w.setProc i { p with cfg := c }
      | .value v =>
        let r := w.emit i (.finish v) p.last.toList
        r.1.setProc i { p with status := .done v, last := some r.2 }
      | .failed m =>
        let r := w.emit i (.fail m) p.last.toList
        r.1.setProc i { p with status := .failed m, last := some r.2 }
      | .stuck m =>
        let r := w.emit i (.stuck m) p.last.toList
        r.1.setProc i { p with status := .stuck m, last := some r.2 }
      | .request op arg k => handleRequest sc w i p op arg k
    | _ => w

/-- One scheduler step: deliver due messages; run a seed-chosen enabled process
for a slice; if none is enabled, jump virtual time to the next wake-up. -/
def simStep (sc : SimConfig ε) (w : World ε) : World ε :=
  let w := w.deliverDue
  match w.enabled with
  | [] =>
    match w.nextWake with
    | none => w
    | some t => { w with now := max w.now t }.deliverDue
  | ps =>
    let (k, rng') := SplitMix.below w.rng ps.length
    match ps[k]? with
    | none => { w with rng := rng' }
    | some i => runSlice sc { w with rng := rng' } i

/-- Run `n` scheduler steps. -/
def simRun (sc : SimConfig ε) : Nat → World ε → World ε
  | 0, w => w
  | n + 1, w => simRun sc n (simStep sc w)

/-- A complete simulation from explicit inputs. -/
def simulate (sc : SimConfig ε) (seed : UInt64) (env : ε) (cfgs : List Config) (n : Nat) : World ε :=
  simRun sc n (World.init seed env cfgs)

/-! ## Theorems -/

/-- Determinism: the simulation depends on nothing but its explicit inputs
(program, environment, fault policy, seed, initial processes, step count). -/
theorem sched_deterministic (sc : SimConfig ε) (seed seed' : UInt64) (env env' : ε)
    (cfgs cfgs' : List Config) (n : Nat) (h1 : seed = seed') (h2 : env = env') (h3 : cfgs = cfgs') :
    (simulate sc seed env cfgs n).trace = (simulate sc seed' env' cfgs' n).trace := by
  subst h1; subst h2; subst h3; rfl

/-- Running `n + m` steps equals running `n`, snapshotting, and running `m`
from the restored snapshot. -/
theorem simRun_add (sc : SimConfig ε) : ∀ (n m : Nat) (w : World ε),
    simRun sc (n + m) w = simRun sc m (simRun sc n w)
  | 0, m, w => by simp [simRun]
  | n + 1, m, w => by
    rw [Nat.add_right_comm]
    simp only [simRun]
    exact simRun_add sc n m _

theorem snapshot_restore (sc : SimConfig ε) (n m : Nat) (w : World ε) :
    simRun sc (n + m) w = simRun sc m (simRun sc n w).snapshot.restore := by
  rw [simRun_add]; rfl

theorem World.setProc_now (w : World ε) (i : Nat) (p : Proc) : (w.setProc i p).now = w.now := rfl
theorem World.emit_now (w : World ε) (i : Nat) (k : EvKind) (d : List Nat) :
    (w.emit i k d).1.now = w.now := rfl

end Noema

namespace Noema

theorem World.completeRecv_now (w : World ε) (i : Nat) (p : Proc) (k : List Frame) (v : Value)
    (cause : Nat) (rest : List (Value × Nat)) : (w.completeRecv i p k v cause rest).now = w.now := rfl

theorem World.abortProc_now (w : World ε) (i : Nat) (p : Proc) (why : String) :
    (w.abortProc i p why).now = w.now := rfl

theorem handleRequest_now (sc : SimConfig ε) (w : World ε) (i : Nat) (p : Proc) (op : EffId)
    (arg : Value) (k : List Frame) : (handleRequest sc w i p op arg k).now = w.now := by
  unfold handleRequest
  repeat' (first | split | (dsimp only; done))
  all_goals (try dsimp only)
  all_goals (repeat' split)
  all_goals rfl

theorem World.deliverDue_now (w : World ε) : w.deliverDue.now = w.now := by
  unfold World.deliverDue
  dsimp only
  generalize (w.net.partition (·.deliverAt ≤ w.now)).1 = ms
  suffices ∀ (ms : List Msg) (w1 : World ε), (ms.foldl (fun w m =>
      match w.procs[m.dst]? with
      | none => w
      | some p => w.setProc m.dst { p with inbox := p.inbox ++ [(m.payload, m.cause)] }) w1).now = w1.now from
    this ms _
  intro ms
  induction ms with
  | nil => intro w1; rfl
  | cons m rest ih =>
    intro w1
    simp only [List.foldl_cons]
    rw [ih]
    split <;> rfl

theorem runSlice_now (sc : SimConfig ε) (w : World ε) (i : Nat) : (runSlice sc w i).now = w.now := by
  unfold runSlice
  repeat' (first | split | (dsimp only; done))
  all_goals first | rfl | exact handleRequest_now ..

/-- Virtual time never goes backwards. -/
theorem simStep_now_ge (sc : SimConfig ε) (w : World ε) : w.now ≤ (simStep sc w).now := by
  unfold simStep
  dsimp only
  have hd := World.deliverDue_now w
  split
  · next hen =>
    split
    · rw [hd]; exact Nat.le_refl _
    · rw [World.deliverDue_now]; dsimp only; rw [hd] at *; exact Nat.le_max_left _ _
  · next hen =>
    split
    · rw [hd]; exact Nat.le_refl _
    · rw [runSlice_now]; dsimp only; omega

theorem virtual_time_monotone (sc : SimConfig ε) :
    ∀ (n : Nat) (w : World ε), w.now ≤ (simRun sc n w).now
  | 0, _ => Nat.le_refl _
  | n + 1, w => Nat.le_trans (simStep_now_ge sc w) (virtual_time_monotone sc n (simStep sc w))

end Noema
