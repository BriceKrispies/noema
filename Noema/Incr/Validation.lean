import Noema.Incr.Cache
import Noema.Persist.Codec

/-!
# Fresh execution and dependency validation

The reference receives the current input only. Do not give it the candidate
cache, a previous answer, or its dependency certificate. Equality is on the
complete result. Reuse counts, timings and other incidental metadata belong
outside that result.
-/
namespace Noema.Incr.Validation

/-- A comparison never returns a disputed candidate. -/
structure Result (α : Type) where
  value : α
  matched : Bool

def compareWith (same : α → α → Bool) (candidate reference : α) : Result α :=
  if same candidate reference then ⟨candidate, true⟩ else ⟨reference, false⟩

/-- With exact equality, even an invalid candidate cannot affect the answer. -/
theorem compareWith_sound {α : Type} [DecidableEq α] (candidate reference : α) :
    (compareWith (fun a b => decide (a = b)) candidate reference).value = reference := by
  unfold compareWith
  split
  · next h => exact of_decide_eq_true h
  · rfl

/-- A lookup includes absence. Keep the full ordered request, including
duplicates. Changing lookup order, context or a negative read invalidates it. -/
structure Dependencies (κ α : Type) where
  reads : List (κ × Option α)
  deriving DecidableEq

def observe (keys : List κ) (lookup : κ → Option α) : Dependencies κ α :=
  ⟨keys.map fun k => (k, lookup k)⟩

/-- Compute from only the observations and an explicit context. -/
def reuse [DecidableEq κ] [DecidableEq α] [DecidableEq γ]
    (f : γ → Dependencies κ α → β) (old now : γ × Dependencies κ α) (saved : β) : β :=
  if old = now then saved else f now.1 now.2

theorem reuse_sound {κ α γ β : Type} [DecidableEq κ] [DecidableEq α] [DecidableEq γ]
    (f : γ → Dependencies κ α → β) (old now : γ × Dependencies κ α) (saved : β)
    (valid : saved = f old.1 old.2) : reuse f old now saved = f now.1 now.2 := by
  unfold reuse
  split
  · next h => subst now; exact valid
  · rfl

/-- Replay an edit history against a reference with no access to the carried
state. Return the first mismatching step, including its complete answers. -/
def firstMismatch (step : σ → ι → σ × α) (fresh : ι → α) (same : α → α → Bool)
    (initial : σ) (inputs : List ι) : Option (Nat × α × α) := Id.run do
  let mut state := initial
  let mut i := 0
  for input in inputs do
    let (next, candidate) := step state input
    let reference := fresh input
    if !(same candidate reference) then return some (i, candidate, reference)
    state := next
    i := i + 1
  return none

/-- Distinguish absence, success, and every diagnostic payload. The
persistence codec has a round-trip proof. Pretty-printed messages can collide. -/
abbrev CheckResult := Option (Except Check.Diag Unit)

def checkView : CheckResult → Option (Option Canon.Bytes)
  | none => none
  | some (.ok _) => some none
  | some (.error d) => some (some (Persist.encDiag d))

def checkRows (values : List (ObjId × CheckResult)) :=
  values.map fun (id, value) => (id, checkView value)

/-- Independent per-object checking over the snapshot, without the index or
dirty-set algorithm. A failed comparison replaces the entire cache. -/
def validateCheck (candidate : Refresh CheckResult) (s : Snapshot) : Result (Refresh CheckResult) :=
  let rows := s.keys.map fun id => (id, checkDef s id)
  let reference : Refresh CheckResult :=
    ⟨rows, ⟨s, rows.map fun (id,v) => ⟨"check", id, v⟩⟩, s.keys⟩
  compareWith (fun a b =>
    checkRows a.values == checkRows b.values && a.cache.base == s &&
    a.cache.entries.map (fun e => (e.kind, e.id, checkView e.val)) ==
      b.cache.entries.map (fun e => (e.kind, e.id, checkView e.val))) candidate reference

end Noema.Incr.Validation
