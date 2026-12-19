import Noema.Ingest.Repo
import Noema.Ingest.Steps

/-!
# Exact inputs to an adaptive repository reader (WG-7225)

The verifier supplies a reader and independently selected full-path Git files.
A continuation can choose its next request from earlier answers. A trace is
temporary evidence, never a new store of source bytes. To compare with a
stored step, project the observations to its ordered `Read` list. This
projection alone cannot establish equality of bytes or directory order.

The tree is the shell's selected listing with bytes populated. Only regular
files are visible to SourceInputs. Tool identities, the subject and any
other inputs are fixed by the reader. Applying these results to an external
elaborator requires proving it uses these operations with that interpretation.
-/
namespace Noema.Ingest.ReaderObservations

/-- Supplied in repository order, with a unique full path per entry. -/
structure Tree where
  files : List FileIn
  unique : (files.map FileIn.path).Nodup

structure Blob where
  mode : String
  id : String
  bytes : List UInt8
  deriving DecidableEq

abbrev Listing := List (String × String)

private def regular (f : FileIn) : Bool := f.mode == "100644" || f.mode == "100755"

def Tree.lookup (t : Tree) (path : String) : Option Blob :=
  (t.files.find? fun f => f.path == path && regular f).map fun f =>
    ⟨f.mode, f.gitBlob, f.bytes⟩

def Tree.entries (t : Tree) : List (String × String × String) :=
  (t.files.filter regular).map fun f => (f.path, f.mode, f.gitBlob)

def Tree.walk (t : Tree) (pre : String) : Listing :=
  (t.entries.filter fun (p, _, _) => p.startsWith pre && walkMatches "**" p).map
    fun (p, m, _) => (p, m)

/-- Exact values underlying the shell's blob and walk receipts. -/
inductive Observation where
  | blob (path : String) (value : Option Blob)
  | walk (pre : String) (entries : Listing)
  deriving DecidableEq

def Observation.read : Observation → Read
  | .blob p none => .blob p "" ""
  | .blob p (some b) => .blob p b.mode b.id
  | .walk pre rows => .walk pre "**" (walkDigest (rows.map fun (p, m) => (p, m, "")) pre "**")

/-- Projecting the exact ordered listing gives the shell's digest over all
regular entries, even though a walk does not open the blobs. -/
theorem walk_read (t : Tree) (pre : String) :
    (Observation.walk pre (t.walk pre)).read = .walk pre "**" (walkDigest t.entries pre "**") := by
  let rows := fun (xs : List (String × String × String)) =>
    (xs.filter fun (p, _, _) => p.startsWith pre && walkMatches "**" p).map
      fun (p, m, _) => s!"{p}\t{m}\n"
  have same : rows ((t.walk pre).map fun (p, m) => (p, m, "")) = rows t.entries := by
    simp only [rows, Tree.walk, List.filter_map, List.map_map, List.filter_filter,
      Function.comp_def, Bool.and_self]
  exact congrArg (fun xs : List String => Read.walk pre "**"
    (Hash.sha256HexBA (String.join (xs.toArray.qsort (· < ·)).toList).toUTF8)) same

def Observation.holds (tree : Tree) : Observation → Bool
  | .blob p b => decide (tree.lookup p = b)
  | .walk pre rows => decide (tree.walk pre = rows)

/-- A branch can fail deterministically after any number of requests. -/
inductive Reader (α : Type) where
  | done (result : Except String α)
  | blob (path : String) (next : Option Blob → Reader α)
  | walk (pre : String) (next : Listing → Reader α)

variable {α : Type}

def Reader.bytes (p : String) (next : Except String ByteArray → Reader α) : Reader α :=
  .blob p fun
    | none => next (.error s!"missing input {p}")
    | some b => next (.ok ⟨b.bytes.toArray⟩)

def Reader.textDigest (p : String) (next : Option String → Reader α) : Reader α :=
  .blob p fun b => next do
    let file ← b
    let text ← String.fromUTF8? ⟨file.bytes.toArray⟩
    return Hash.sha256HexBA text.crlfToLf.toUTF8

def Reader.list (pre : String) (next : Array String → Reader α) : Reader α :=
  .walk pre fun rows => next (rows.map Prod.fst).toArray

abbrev Trace := List Observation

private def record (o : Observation) (tail : Except String α × Trace) :=
  (tail.1, o :: tail.2)

/-- Execute the reader directly against the supplied tree. -/
def run (t : Tree) : Reader α → Except String α × Trace
  | .done result => (result, [])
  | .blob p next => record (.blob p (t.lookup p)) (run t (next (t.lookup p)))
  | .walk pre next => record (.walk pre (t.walk pre)) (run t (next (t.walk pre)))

/-- Consume exactly the requests made on this branch. A malformed trace
returns none. A replayed refusal returns some (.error reason). -/
def replay : Reader α → Trace → Option (Except String α)
  | .done result, [] => some result
  | .blob p next, .blob q b :: rest => if p = q then replay (next b) rest else none
  | .walk pre next, .walk q rows :: rest => if pre = q then replay (next rows) rest else none
  | _, _ => none

theorem replay_run (t : Tree) (r : Reader α) :
    replay r (run t r).2 = some (run t r).1 := by
  induction r <;> simp [run, record, replay, *]

/-- Neither an output supplied by the producer nor a run of the build
is needed. Matching a consumed trace pins the actual result and trace. -/
theorem replay_sound {t : Tree} {r : Reader α} {trace : Trace} {result : Except String α}
    (consumed : replay r trace = some result)
    (agree : trace.all (Observation.holds t) = true) :
    run t r = (result, trace) := by
  induction r generalizing trace with
  | done out =>
    cases trace <;> simp [replay] at consumed
    exact Prod.ext consumed rfl
  | blob p next ih =>
    cases trace with
    | nil => simp [replay] at consumed
    | cons head rest =>
      cases head with
      | walk => simp [replay] at consumed
      | blob q b =>
        simp [replay] at consumed
        simp only [List.all_cons, Bool.and_eq_true, Observation.holds, decide_eq_true_eq] at agree
        obtain ⟨rfl, tail⟩ := consumed
        rw [run, agree.1, ih b tail agree.2]
        rfl
  | walk pre next ih =>
    cases trace with
    | nil => simp [replay] at consumed
    | cons head rest =>
      cases head with
      | blob => simp [replay] at consumed
      | walk q rows =>
        simp [replay] at consumed
        simp only [List.all_cons, Bool.and_eq_true, Observation.holds, decide_eq_true_eq] at agree
        obtain ⟨rfl, tail⟩ := consumed
        rw [run, agree.1, ih rows tail agree.2]
        rfl

/-- The independently supplied tree may differ everywhere the reader
did not look. Repeated reads and failure reasons are retained exactly. -/
theorem run_eq_of_agree {old new : Tree} {r : Reader α}
    (agree : (run old r).2.all (Observation.holds new) = true) :
    run new r = run old r :=
  replay_sound (replay_run old r) agree

private theorem run_holds (t : Tree) (r : Reader α) :
    (run t r).2.all (Observation.holds t) = true := by
  induction r <;> simp only [run, record, List.all_nil, List.all_cons, Observation.holds,
    decide_true, Bool.true_and, *]

private instance : DecidableEq Read := by
  intro a b
  cases a <;> cases b <;> simp only [Read.blob.injEq, Read.walk.injEq, reduceCtorEq] <;> infer_instance

/-- Check the exact evidence against an independent tree and the recorded
step reads. Step identity, tool pin and output authentication are separate. -/
def check (t : Tree) (r : Reader α) (reads : List Read) (trace : Trace) :
    Option (Except String α) :=
  if trace.map Observation.read = reads ∧ trace.all (Observation.holds t) = true then
    replay r trace
  else none

theorem check_sound {t : Tree} {r : Reader α} {reads : List Read} {trace : Trace}
    {result : Except String α} (ok : check t r reads trace = some result) :
    run t r = (result, trace) ∧ (run t r).2.map Observation.read = reads := by
  unfold check at ok
  split at ok
  · rename_i h
    have actual := replay_sound ok h.2
    exact ⟨actual, by rw [actual]; exact h.1⟩
  · contradiction

theorem check_run (t : Tree) (r : Reader α) :
    check t r ((run t r).2.map Observation.read) (run t r).2 = some (run t r).1 := by
  simp only [check, run_holds, and_self, ↓reduceIte, replay_run]

end Noema.Ingest.ReaderObservations
