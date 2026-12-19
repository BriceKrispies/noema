import Noema.Core.Check
import Noema.Ingest.CallSemantics
import Noema.Semantics.Equiv

/-! Measure alternative bodies on the reference machine. Selection compares
complete first-order observations on a fixed ordered workload. It grants no
permission to commit. Unobserved calls still need independent evidence. -/
namespace Noema.Optimize.Workload

abbrev Call := ObjId × List Value
abbrev Trace := List (ObsVal × Nat)

mutual
/-- Machine arguments bypass expression inference. Validate every field and
array element. On output this also excludes nested closures, which would otherwise
compare equal regardless of their behavior. -/
def firstOrder (p : Program) : Ty → Value → Bool
  | ty, .lit l => l.ty == ty
  | .array t, .arr ⟨xs⟩ => fieldsMatch p (List.replicate xs.length t) xs
  | .adt t ts, .con name k xs =>
    match p.type? t with
    | none => false
    | some d =>
      match d.ctors[k]? with
      | some c => name == t && d.arity == ts.length && fieldsMatch p (c.inst ts) xs
      | none => false
  | _, _ => false
private def fieldsMatch (p : Program) : List Ty → List Value → Bool
  | [], [] => true
  | t :: ts, x :: xs => firstOrder p t x && fieldsMatch p ts xs
  | _, _ => false
end

def measureCall (p : Program) (fuel : Nat) (id : ObjId) (args : List Value) : Except String (ObsVal × Nat) := do
  let some d := p.def? id | throw s!"missing definition {id}"
  unless d.params == 0 do throw s!"{id} requires type arguments"
  let mut ty := d.ty
  for arg in args, i in [:args.length] do
    let .arrow dom _ cod := ty | throw s!"too many arguments to {id}"
    unless firstOrder p dom arg do throw s!"invalid argument {i} to {id}, expected {dom.fmt}"
    ty := cod
  let (result, steps) := runFast p fuel (Ingest.callConfig id args)
  match result with
  | .value v =>
    unless firstOrder p ty v do throw s!"{id} returned a closure or an ill-typed value"
    return (v.observe, steps)
  | .request op _ _ => throw s!"{id} requested effect {op}"
  | .exhausted _ => throw s!"{id} exhausted its fuel after {steps} steps"
  | .failed msg => throw s!"{id} failed: {msg}"
  | .stuck msg => throw s!"{id} stuck: {msg}"

def observe (p : Program) (fuel : Nat) (calls : List Call) : Except String Trace := do
  if calls.isEmpty then throw "empty workload"
  calls.mapM fun (id, args) => measureCall p fuel id args

def cost (xs : Trace) := (xs.map Prod.snd).sum

/-- Require equal observations in order, no per-call regression and a
strict reduction in total steps. Equality of the lists includes length. -/
def improves (baseline trial : Trace) : Bool :=
  decide (trial.map Prod.fst = baseline.map Prod.fst) &&
  (trial.zip baseline).all (fun (x, y) => x.2 ≤ y.2) &&
  decide (cost trial < cost baseline)

/-- Payloads can identify proposals from any source. Earlier proposals
win ties. A workload with no strict improvement has no winner. -/
def choose {α : Type} (baseline : Trace) (trials : List (α × Trace)) : Option (α × Trace) :=
  (trials.filter fun t => improves baseline t.2).minOn? fun t => cost t.2

theorem choose_spec {α : Type} {base : Trace} {xs : List (α × Trace)} {picked : α × Trace}
    (h : choose base xs = some picked) :
    picked ∈ xs ∧ picked.2.map Prod.fst = base.map Prod.fst ∧
    (∀ pair ∈ picked.2.zip base, pair.1.2 ≤ pair.2.2) ∧ cost picked.2 < cost base ∧
    ∀ x ∈ xs, improves base x.2 = true → cost picked.2 ≤ cost x.2 := by
  unfold choose at h
  obtain ⟨mem, good⟩ := List.mem_filter.mp (List.minOn?_mem h)
  simp only [improves, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at good
  refine ⟨mem, good.1.1, good.1.2, good.2, ?_⟩
  intro x hx ok
  have m : x ∈ xs.filter (fun t => improves base t.2) := List.mem_filter.mpr ⟨hx, ok⟩
  rw [← List.minOn_eq_of_minOn?_eq_some h]
  exact List.apply_minOn_le_of_mem (f := fun t => cost t.2) m

end Noema.Optimize.Workload
