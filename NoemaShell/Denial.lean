import NoemaShell.Rt
import Noema.Sim.Denial

/-!
# Runtime dispatch at a denied request

These equations are about the actual shell action after conversion of the
native value. They do not assert termination or correctness of that conversion.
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

end NoemaShell.Rt
