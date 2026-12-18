import Noema.Semantics.Machine
import Noema.Graph.DataEval
import Noema.Backend.Host
import Noema.Compile.IRSim

/-!
# Denial at the first effect boundary

The kernel suspends before asking the handler. A refusal is a handler abort,
distinct from a program failure. The exact result below also accounts for the
implicit pure steps before suspension. No rollback of earlier effects is assumed.
-/

namespace Noema.Denial

open Authority Backend Compile

/-- Adapt the host authority decision to the kernel's pure handler interface.
The caller supplies the behavior of allowed requests. -/
def guarded (eff : EffectiveAuthority) (allowed : Handler σ) : Handler σ where
  handle s op arg :=
    match authorize eff op arg with
    | .allow => allowed.handle s op arg
    | .deny why => (s, .abort why)

private theorem first_abort {P : Program}
    {resp : σ → EffId → Value → Option (σ × HandlerResult)} {s s' : σ}
    {op : EffId} {arg : Value} {why : String} {k : List Frame}
    (abort : resp s op arg = some (s', .abort why)) {fuel : Nat} {c : Config} {n : Nat}
    (request : run P fuel c = (.request op arg k, n)) :
    driveCore P resp fuel s c = ⟨.aborted why, [.request op arg, .abort why], n, s'⟩ := by
  induction fuel generalizing c n with
  | zero => simp [run] at request
  | succ fuel ih =>
    cases hs : step P c with
    | next c' =>
      cases hr : run P fuel c' with
      | mk o m =>
        simp [run, hs, hr] at request
        obtain ⟨rfl, rfl⟩ := request
        simp only [driveCore, hs, ih hr]
    | request o a l =>
      simp [run, hs] at request
      obtain ⟨⟨rfl, rfl, rfl⟩, rfl⟩ := request
      simp only [driveCore, hs, abort]
    | _ => simp [run, hs] at request

/-- A denied first request stops before its continuation. The delegated handler
can be arbitrary. Even an unlimited choice of extra replies cannot alter replay. -/
theorem drive_denied {P : Program} {fuel n : Nat} {c : Config} {k : List Frame}
    {eff : EffectiveAuthority} {op : EffId} {arg : Value} {why : String}
    (request : run P fuel c = (.request op arg k, n))
    (deny : authorize eff op arg = .deny why) (allowed : Handler σ) (s : σ) :
    drive P (guarded eff allowed) s fuel c =
      ⟨.aborted why, [.request op arg, .abort why], n, s⟩ ∧
    ∀ extra, driveReplay P (.abort why :: extra) fuel c =
      ⟨.aborted why, [.request op arg, .abort why], n, extra⟩ := by
  constructor
  · unfold drive
    apply first_abort _ request
    simp only [guarded, deny]
  · intro extra
    unfold driveReplay
    exact first_abort rfl request

/-- A passing guard followed by a denied first update request preserves both
the machine state and the handler state. -/
theorem transition_denied {P : Program} {M : MachineDecl} {t : TransitionDecl}
    {fuel n : Nat} {st param : Value} {name : String} {k : List Frame}
    {eff : EffectiveAuthority} {op : EffId} {arg : Value} {why : String}
    (found : M.transitions.find? (fun x => x.name == name) = some t)
    (guardOk : evalGuard P fuel t.guard st param = .ok true)
    (request : run P fuel (applyConfig2 t.update st param) = (.request op arg k, n))
    (deny : authorize eff op arg = .deny why) (allowed : Handler σ) (s : σ) :
    applyTransition P M fuel (guarded eff allowed) s st name param =
      ⟨st, s, [.request op arg, .abort why], .rejected (.updateAborted why)⟩ := by
  simp only [applyTransition, found, guardOk, (drive_denied request deny allowed s).1]

/-- The runtime's reference loop takes no host action and consumes no further
rounds after a policy rejection, for any model console and file contents. -/
theorem refRun_denied {prog : IRProgram} {fuel : Nat} {c : IRConfig} {k : List IRFrame}
    {eff : EffectiveAuthority} {op : EffId} {arg : IRValue} {why : String}
    (request : (irRun prog fuel c).1 = .request op arg k)
    (deny : authorize eff op (irToKernel arg) = .deny why) (rounds : Nat) (h : RefHost) :
    hostPlan eff op arg = .error (.denied op why) ∧
    refRun prog eff fuel (rounds + 1) h c = (.denied op why, h) := by
  have plan : hostPlan eff op arg = .error (.denied op why) := by
    simp only [hostPlan, deny]
  exact ⟨plan, by simp only [refRun, irDrive_eq, request, plan]⟩

/-- A stored unary definition that forwards its argument unchanged. -/
def forward (op : EffId) (sig : EffDecl) : DefDecl :=
  ⟨0, .arrow sig.arg [op] sig.res, .fn sig.arg [op] sig.res (.perform op (.var 0))⟩

/-- Derive the first suspension from the live object lookup, for every caller
value and all fuel budgets covering the eight kernel steps. -/
theorem stored_request {snap : Snapshot} {key : DefId} {op : EffId} {sig : EffDecl}
    (live : snap.get? key = some (.defn (forward op sig))) (arg : Value) (extra : Nat) :
    run snap.toProgram (8 + extra) (applyConfig (.ref key []) arg) =
      (.request op arg [], 8) := by
  have lookup : snap.toProgram.def? key = some (forward op sig) := by
    simp [Snapshot.toProgram, live]
  have first : run snap.toProgram 8 (applyConfig (.ref key []) arg) =
      (.request op arg [], 8) := by
    simp [run, step, applyConfig, lookup, forward, Expr.substTy]
  rw [run_add, first]

/-- The same denied literal, trace, unused replay tail and protected state in
the kernel adapter, together with the lowered request and model host result. -/
structure StoredDenial (snap : Snapshot) (key : DefId) (prog : IRProgram)
    (eff : EffectiveAuthority) (op : EffId) (arg : Lit) (why : String) : Prop where
  source : ∀ extra, run snap.toProgram (8 + extra) (applyConfig (.ref key []) (.lit arg)) =
    (.request op (.lit arg) [], 8)
  stopped : ∀ {σ : Type} (allowed : Handler σ) (s : σ) (extra : Nat),
    drive snap.toProgram (guarded eff allowed) s (8 + extra) (applyConfig (.ref key []) (.lit arg)) =
      ⟨.aborted why, [.request op (.lit arg), .abort why], 8, s⟩
  replay : ∀ extra tail, driveReplay snap.toProgram (.abort why :: tail) (8 + extra)
    (applyConfig (.ref key []) (.lit arg)) =
      ⟨.aborted why, [.request op (.lit arg), .abort why], 8, tail⟩
  lowered : ∀ extra, irRun prog (8 + extra) (.eval prog.entry [] [.appArg [.lit arg] (.var 0)]) =
    (.request op (.lit arg) [], 8)
  decision : authorize eff op (.lit arg) = .deny why
  plan : hostPlan eff op (.lit arg) = .error (.denied op why)
  host : ∀ extra rounds h, refRun prog eff (8 + extra) (rounds + 1) h
    (.eval prog.entry [] [.appArg [.lit arg] (.var 0)]) = (.denied op why, h)

/-- A single successful lowering works for every denied literal argument.
The IR simulation fixes the operation, argument, continuation and step count. -/
theorem stored_denied {snap : Snapshot} {key : DefId} {op : EffId} {sig : EffDecl}
    {prog : IRProgram} {eff : EffectiveAuthority} {arg : Lit} {why : String}
    (live : snap.get? key = some (.defn (forward op sig)))
    (compiled : lower snap (.ref key []) = .ok prog)
    (deny : authorize eff op (.lit arg) = .deny why) :
    StoredDenial snap key prog eff op arg why := by
  have source := stored_request live (.lit arg)
  obtain ⟨hR, he, _, _⟩ := lower_sound compiled
  have rel : CfgRel prog (applyConfig (.ref key []) (.lit arg))
      (.eval prog.entry [] [.appArg [.lit arg] (.var 0)]) :=
    .eval .nil he (.cons (.appArg (.cons .lit .nil) .var) .nil)
  have lowered : ∀ extra, irRun prog (8 + extra)
      (.eval prog.entry [] [.appArg [.lit arg] (.var 0)]) = (.request op (.lit arg) [], 8) := by
    intro extra
    obtain ⟨hout, hn⟩ := irRun_sim hR (8 + extra) rel
    rw [source] at hout hn
    generalize irRun prog (8 + extra) _ = out at hout hn ⊢
    rcases out with ⟨o, n⟩
    change OutRel prog (.request op (.lit arg) []) o at hout
    cases hout with
    | request hv hk =>
      cases hv
      cases hk
      exact Prod.ext rfl hn.symm
  have denyIR : authorize eff op (irToKernel (.lit arg)) = .deny why := by
    simpa only [irToKernel] using deny
  refine ⟨source, fun h s extra => (drive_denied (source extra) deny h s).1, ?_, lowered,
    deny, by simp only [hostPlan, denyIR], ?_⟩
  · intro extra tail
    unfold driveReplay
    exact first_abort rfl (source extra)
  · intro extra rounds h
    exact (refRun_denied (congrArg Prod.fst (lowered extra)) denyIR rounds h).2

/-- Denying a valid console write requires no assumptions about the requested
or permitted scopes when the execution policy grants nothing. -/
theorem stored_console_denied {snap : Snapshot} {key : DefId} {prog : IRProgram}
    (live : snap.get? key = some (.defn (forward Kind.consoleWrite.op Kind.consoleWrite.decl)))
    (decl : snap.get? Kind.consoleWrite.op = some (.effect Kind.consoleWrite.decl))
    (compiled : lower snap (.ref key []) = .ok prog)
    (requested permitted : Policy) (text : String) :
    HasType snap.toProgram [] [] (forward Kind.consoleWrite.op Kind.consoleWrite.decl).body
      (.arrow .str [Kind.consoleWrite.op] .unit) ∧
    ConfigTy snap.toProgram [Kind.consoleWrite.op]
      (applyConfig (.ref key []) (.lit (.str text))) .unit ∧
    StoredDenial snap key prog ⟨requested, permitted, []⟩ Kind.consoleWrite.op (.str text)
      "not authorized by requested, permitted and granted authority" := by
  have effect : snap.toProgram.eff? Kind.consoleWrite.op = some Kind.consoleWrite.decl := by
    simp [Snapshot.toProgram, decl]
  have defn : snap.toProgram.def? key =
      some (forward Kind.consoleWrite.op Kind.consoleWrite.decl) := by
    simp [Snapshot.toProgram, live]
  refine ⟨.fn (.perform (by simp) effect (.var rfl)), ?_, stored_denied live compiled ?_⟩
  · exact applyConfig_typed (A := .str) (L := [Kind.consoleWrite.op])
      (.ref defn rfl) (by simp) .lit
  · simp only [authorize, effective_nil_granted, Kind.op_isHost, Kind.ofOp_op]
    rfl

/-- An inhabited source and lowering contract, independent of caller data. -/
theorem console_contract :
    ∃ (snap : Snapshot) (key : DefId) (prog : IRProgram),
      snap.get? key = some (.defn (forward Kind.consoleWrite.op Kind.consoleWrite.decl)) ∧
      snap.get? Kind.consoleWrite.op = some (.effect Kind.consoleWrite.decl) ∧
      lower snap (.ref key []) = .ok prog := by
  exact ⟨Snapshot.ofList [("emit", .defn (forward Kind.consoleWrite.op Kind.consoleWrite.decl)),
    (Kind.consoleWrite.op, .effect Kind.consoleWrite.decl)], "emit",
    ⟨[⟨.perform Kind.consoleWrite.op (.var 0)⟩], [⟨"emit", .mkClo 0⟩], .global 0⟩, rfl, rfl, rfl⟩

end Noema.Denial
