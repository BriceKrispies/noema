import ReadbackProgram
import Noema.Optimize.Cert

/-! Prove the effect of one registry rewrite on any program containing
the original definition. The two readbacks and selection are data. No
proposed Lean text, proof or expected result is supplied by the optimizer. -/
namespace SelectedRewrite
open Noema Noema.Optimize Noema.Rewrite

elab "selection%" : term => do
  let some path ← IO.getEnv "NOEMA_SELECTION" | throwError "missing selection"
  let .ok j := Noema.Json.parse (← IO.FS.readFile path) | throwError "invalid selection"
  let some (.str "registry") := j.get? "family" | throwError "expected a registry rewrite"
  let some (.str id) := j.get? "id" | throwError "missing id"
  let some pick := j.get? "selected" | throwError "missing selection"
  let some (.str name) := pick.get? "rule" | throwError "missing rule"
  let some (.arr raw) := pick.get? "path" | throwError "missing path"
  let some pos := raw.mapM (·.getNat?) | throwError "invalid position"
  return Lean.toExpr (id, name, pos)

abbrev Rows := List (ObjId × SemObject)
def before : Rows := originalReadback%
def after : Rows := readback%
def choice : ObjId × Optimize.Step := selection%

def lookup (rows : Rows) (id : ObjId) : Option DefDecl := do
  let some (_, .defn d) := rows.find? (·.1 == id) | none
  return d

def original := (lookup before choice.1).get (by exact rfl)
def changed := (lookup after choice.1).get (by exact rfl)

theorem replay_one {e f : Expr} {s : Optimize.Step}
    (h : replay e [s] = some f) : Rw e f := by
  obtain ⟨name, pos⟩ := s
  simp only [replay] at h
  split at h
  · contradiction
  · next rule hr =>
    split at h
    · contradiction
    · next e' he =>
      cases h
      exact RewriteRule.applyAt_rw (registry_sound rule (findRule?_mem hr)) he

/-- The readbacks differ by precisely the selected rewrite. With that
definition live, replacing it preserves observations of every caller. -/
theorem verified :
    lookup before choice.1 = some original ∧
    lookup after choice.1 = some changed ∧
    after = before.map (fun r => if r.1 = choice.1 then
      (r.1, .defn { original with body := changed.body }) else r) ∧
    replay original.body [choice.2] = some changed.body ∧
    ∀ (p : Program), p.def? choice.1 = some original → ∀ (e : Expr),
      XObsEq p (setDefBody p choice.1 changed.body) (.start e) (.start e) := by
  have h : replay original.body [choice.2] = some changed.body := rfl
  exact ⟨rfl, rfl, rfl, h, fun _ hd e => Rw.obsEq_defBody hd (replay_one h) e⟩

#print axioms SelectedRewrite.verified
end SelectedRewrite
