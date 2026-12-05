import Noema.Tool.Spec
import Noema.Authority.Policy
/-!
# Authority of tool runs

`host.tool.run` is one more `Kind` (`Kind.toolRun`) of `Noema.Authority`, so the general
theorems cover it: `default_deny` (nothing granted, nothing runs), `authorize_sound`
(an allowed request is covered by requested, permitted and granted), `non_host_denied`.
This module states what is specific to tools: the grant is **scoped to the tool's identity**.

A request's scope subject is the tool id as a single path component (`rawSubject`); a grant
scoped `.path [id]` admits exactly that tool.
-/
namespace Noema.Tool

open Noema Noema.Authority

/-- The kernel value of a tool request, exactly what a program passes to `host.tool.run`. -/
def reqValue (tool values inputs : String) : Value :=
  .con ToolReqTy 0 [.lit (.str tool), .lit (.str values), .lit (.str inputs)]

/-- The authority with `host.tool.run` requested and permitted for any tool and granted only
for `tool`. -/
def grantFor (tool : String) : EffectiveAuthority :=
  ⟨[⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩], [⟨.toolRun, .path [tool]⟩]⟩

/-- **Default deny.**  No grant: no tool runs, whatever the tool and arguments. -/
theorem tool_default_deny (R P : Policy) (tool values inputs : String) :
    (authorize ⟨R, P, []⟩ "host.tool.run" (reqValue tool values inputs)).isAllow = false :=
  default_deny R P _ _

/-- **Scoped to the tool id.**  With a grant for `clang` only, `clang` is allowed ... -/
theorem grant_allows_granted_tool :
    (authorize (grantFor "clang") "host.tool.run" (reqValue "clang" "[]" "{}")).isAllow = true := by
  decide +kernel

/-- ... and every other tool is denied. -/
theorem grant_denies_other_tool :
    (authorize (grantFor "clang") "host.tool.run" (reqValue "gcc" "[]" "{}")).isAllow = false := by
  decide +kernel

/-- A tool id that is not a valid path component is denied even with an unrestricted grant. -/
theorem bad_tool_id_denied :
    (authorize ⟨[⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩], [⟨.toolRun, .any⟩]⟩ "host.tool.run"
      (reqValue "../clang" "[]" "{}")).isAllow = false := by
  decide +kernel

/-- Soundness for tools: an allowed run's tool id is covered by the requested, permitted and
granted authority for `host.tool.run`. -/
theorem tool_allow_covered {eff : EffectiveAuthority} {tool values inputs : String}
    (h : (authorize eff "host.tool.run" (reqValue tool values inputs)).isAllow = true) :
    ∃ x, subjectOf .toolRun (reqValue tool values inputs) = .ok x ∧
      eff.requested.allows .toolRun x = true ∧ eff.permitted.allows .toolRun x = true ∧
      eff.granted.allows .toolRun x = true := by
  obtain ⟨k, x, _, hk, hx, hr, hp, hg⟩ := authorize_sound h
  have h0 : Kind.ofOp "host.tool.run" = some Kind.toolRun := Kind.ofOp_op Kind.toolRun
  have : k = .toolRun := Option.some.inj (hk.symm.trans h0)
  subst this
  exact ⟨x, hx, hr, hp, hg⟩

end Noema.Tool
