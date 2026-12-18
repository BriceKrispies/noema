import NoemaShell.Rt
import Noema.Sim.Denial

/-!
# Runtime dispatch at a denied request

These equations concern one invocation of the shell dispatch action. Literal
conversion is exact. For compound values the recursive conversion remains
opaque. There is no claim about earlier effects or subsequent invocations.
-/

namespace NoemaShell.Rt

open Noema Noema.Authority Noema.Backend

/-- Denial selects the error action before dispatching to the host. -/
theorem performV_denied (ctx : RtCtx) (op : EffId) (v : NV) {why : String}
    (deny : authorize ctx.authority op (irToKernel (v.toIR ctx.tys)) = .deny why) :
    performV op v ctx = throw (RunOutcome.denied op why) := by
  simp only [performV, hostPlan, deny]

/-- No additional action in the success continuation can run. -/
theorem performV_denied_bind (ctx : RtCtx) (op : EffId) (v : NV) {why : String}
    (deny : authorize ctx.authority op (irToKernel (v.toIR ctx.tys)) = .deny why)
    (next : NV → RtM α) :
    (performV op v >>= next) ctx = throw (RunOutcome.denied op why) := by
  change (performV op v ctx >>= fun x => next x ctx) = _
  rw [performV_denied ctx op v deny]
  rfl

/-- With no grants every native argument is refused after conversion, regardless
of the converted shape. An ill-formed argument may have its own rejection reason. -/
theorem performV_no_grants (ctx : RtCtx) (empty : ctx.authority.granted = [])
    (op : EffId) (v : NV) (next : NV → RtM α) :
    ∃ why, authorize ctx.authority op (irToKernel (v.toIR ctx.tys)) = .deny why ∧
      (performV op v >>= next) ctx = throw (RunOutcome.denied op why) := by
  cases hd : authorize ctx.authority op (irToKernel (v.toIR ctx.tys)) with
  | deny why => exact ⟨why, rfl, performV_denied_bind ctx op v hd next⟩
  | allow =>
    obtain ⟨k, x, _, _, _, _, _, h⟩ := authorize_sound (congrArg Decision.isAllow hd)
    simp [empty, Policy.allows] at h

/-- When dispatch receives the same literal as the stored call, it returns
the model's exact denial before entering any success continuation. -/
theorem stored_denied_dispatch {snap : Snapshot} {key : DefId} {prog : Compile.IRProgram}
    {op : EffId} {arg : Lit} {why : String} (ctx : RtCtx) (v : NV)
    (proof : Denial.StoredDenial snap key prog ctx.authority op arg why)
    (converted : v.toIR ctx.tys = .lit arg) (next : NV → RtM α) :
    (performV op v >>= next) ctx = throw (RunOutcome.denied op why) := by
  apply performV_denied_bind
  simpa only [converted, irToKernel] using proof.decision

/-- Native literals are converted exactly, independent of the type table. -/
theorem toIR_lit (tys : Array TypeId) (arg : Lit) :
    (nlit arg).toIR tys = .lit arg := rfl

/-- A literal needs no conversion premise. Both direct dispatch and the
runtime's continuation helper give the same terminal denial. -/
theorem stored_literal_dispatch {snap : Snapshot} {key : DefId} {prog : Compile.IRProgram}
    {op : EffId} {arg : Lit} {why : String} (ctx : RtCtx)
    (proof : Denial.StoredDenial snap key prog ctx.authority op arg why) (next : NV → RtM α) :
    performV op (nlit arg) ctx = throw (RunOutcome.denied op why) ∧
    bindV (performV op (nlit arg)) next ctx = throw (RunOutcome.denied op why) := by
  refine ⟨performV_denied ctx op _ ?_, stored_denied_dispatch ctx _ proof (toIR_lit _ _) next⟩
  simpa only [toIR_lit, irToKernel] using proof.decision

/-- For every caller string and empty grant set, the stored console call and
the corresponding invocation of the shell agree on the exact denial. -/
theorem stored_console_dispatch {snap : Snapshot} {key : DefId} {prog : Compile.IRProgram}
    (live : snap.get? key = some (.defn (Denial.forward Kind.consoleWrite.op Kind.consoleWrite.decl)))
    (decl : snap.get? Kind.consoleWrite.op = some (.effect Kind.consoleWrite.decl))
    (compiled : Compile.lower snap (.ref key []) = .ok prog)
    (ctx : RtCtx) (empty : ctx.authority.granted = []) (text : String) (next : NV → RtM α) :
    let why := "not authorized by requested, permitted and granted authority"
    Denial.StoredDenial snap key prog ctx.authority Kind.consoleWrite.op (.str text) why ∧
    performV Kind.consoleWrite.op (nlit (.str text)) ctx =
      throw (RunOutcome.denied Kind.consoleWrite.op why) ∧
    bindV (performV Kind.consoleWrite.op (nlit (.str text))) next ctx =
      throw (RunOutcome.denied Kind.consoleWrite.op why) := by
  have proof := (Denial.stored_console_denied live decl compiled
    ctx.authority.requested ctx.authority.permitted text).2.2
  have eq : EffectiveAuthority.mk ctx.authority.requested ctx.authority.permitted [] =
      ctx.authority := by rw [← empty]
  rw [eq] at proof
  exact ⟨proof, stored_literal_dispatch ctx proof next⟩

/-- A single stored object and lowering witness support every caller string,
type table, file root and success continuation under the empty grant policy. -/
theorem console_dispatch_witness :
    ∃ (snap : Snapshot) (key : DefId) (prog : Compile.IRProgram),
      snap.get? key = some (.defn (Denial.forward Kind.consoleWrite.op Kind.consoleWrite.decl)) ∧
      snap.get? Kind.consoleWrite.op = some (.effect Kind.consoleWrite.decl) ∧
      Compile.lower snap (.ref key []) = .ok prog ∧
      ∀ {α : Type} (requested permitted : Policy) (root : Option System.FilePath) (tys : Array TypeId)
        (text : String) (next : NV → RtM α),
        let ctx : RtCtx := ⟨⟨requested, permitted, []⟩, root, tys⟩
        let why := "not authorized by requested, permitted and granted authority"
        Denial.StoredDenial snap key prog ctx.authority Kind.consoleWrite.op (.str text) why ∧
        bindV (performV Kind.consoleWrite.op (nlit (.str text))) next ctx =
          throw (RunOutcome.denied Kind.consoleWrite.op why) := by
  obtain ⟨snap, key, prog, live, decl, compiled⟩ := Denial.console_contract
  refine ⟨snap, key, prog, live, decl, compiled, ?_⟩
  intro α requested permitted root tys text next
  have h := stored_console_dispatch live decl compiled
    ⟨⟨requested, permitted, []⟩, root, tys⟩ rfl text next
  exact ⟨h.1, h.2.2⟩

end NoemaShell.Rt
