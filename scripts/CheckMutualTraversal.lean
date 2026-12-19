import LeanElab.MutualExtract
import LeanElab.QuoteProgram
import Noema.Persist.Decode
import Noema.Persist.Encode
import Noema.Ingest.MutualCalls
import Noema.Ingest.AppendSemantics

/-! WG-7203. A production instance of the general simultaneous induction rule.
The source side uses the original mutually defined constants. -/
namespace Traversal
open Noema Noema.Ingest Noema.Parallel Noema.Ingest.RecursiveCalls

abbrev Input := IngestTy ⊕ List IngestTy
def t := "grp.Noema.Ingest.IngestTy"
def l := "grp.List"
def ap := "grp.List.append"
def one := "grp.Noema.Ingest.IngestTy.refs"
def many := "grp.Noema.Ingest.IngestTy.refsList"
def stringVal (s : String) : Value := .lit (.str s)
def out := listValue l stringVal

mutual
def encode : IngestTy → Value
  | .nat => .con t 0 []
  | .int => .con t 1 []
  | .bool => .con t 2 []
  | .str => .con t 3 []
  | .unit => .con t 4 []
  | .tvar n => .con t 5 [stringVal n]
  | .fn a b => .con t 6 [encode a, encode b]
  | .adt n xs => .con t 7 [stringVal n, encodeList xs]
  | .array a => .con t 8 [encode a]
  | .u8 => .con t 9 []
  | .u16 => .con t 10 []
  | .u32 => .con t 11 []
  | .u64 => .con t 12 []
  | .bytes => .con t 13 []
  | .char => .con t 14 []
def encodeList : List IngestTy → Value
  | [] => .con l 0 []
  | x :: xs => .con l 1 [encode x, encodeList xs]
end

def arg : Input → Value := Sum.elim encode encodeList
def source : Input → List String := Sum.elim IngestTy.refs IngestTy.refsList
noncomputable def weight : Input → Nat := Sum.elim sizeOf sizeOf
def target : Input → DefId := Sum.elim (fun _ => one) (fun _ => many)
def dom : Input → Ty := Sum.elim (fun _ => .adt t []) (fun _ => .adt l [.adt t []])
def cod : Ty := .adt l [.str]
def nilE : Expr := .con l [.str] 0 []
def call (f : DefId) (i : Nat) : Expr := .app (.ref f []) (.var i)
def join (f : DefId) : Expr := .app (.app (.ref ap [.str]) (call one 1)) (call f 0)
def body : Input → Expr
  | .inl _ => .case (.var 0) [nilE, nilE, nilE, nilE, nilE, nilE,
      join one, .con l [.str] 1 [.var 1, call many 0], call one 0,
      nilE, nilE, nilE, nilE, nilE, nilE]
  | .inr _ => .case (.var 0) [nilE, join many]
def decl (i : Input) : DefDecl :=
  ⟨0, .arrow (dom i) [] cod, .fn (dom i) [] cod (body i)⟩

def Correct (p : Program) (i : Input) : Prop :=
  (∃ fuel, (run p fuel (callConfig (target i) [arg i])).1 = .value (out (source i))) ∧
    ∀ fuel w, (run p fuel (callConfig (target i) [arg i])).1 = .value w → w = out (source i)

set_option maxHeartbeats 1200000 in
theorem linked {p : Program} (live : ∀ i, p.def? (target i) = some (decl i))
    (hd : p.def? ap = some (appendDefinition l ap)) (i : Input) : Correct p i := by
  refine MutualCalls.unary_run (measure weight).wf target dom cod body arg out source live ?_ i
  intro j ih
  match j with
  | .inl (.nat) =>
    exact ev_case (t := t) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl (.int) =>
    exact ev_case (t := t) (i := 1) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl (.bool) =>
    exact ev_case (t := t) (i := 2) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl (.str) =>
    exact ev_case (t := t) (i := 3) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl (.unit) =>
    exact ev_case (t := t) (i := 4) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl (.tvar n) =>
    exact ev_case (t := t) (i := 5) (vs := [stringVal n]) (ev_var rfl) rfl ev_con0
  | .inl (.fn a b) =>
    refine ev_case (t := t) (i := 6) (vs := [encode a, encode b]) (ev_var rfl) rfl ?_
    refine ev_list_append (a := .str) (enc := stringVal) (xs := a.refs) (ys := b.refs) hd
      (ih (.inl a) ?_ (ev_var rfl)) (ih (.inl b) ?_ (ev_var rfl))
    · change sizeOf a < sizeOf (IngestTy.fn a b)
      simp <;> omega
    · change sizeOf b < sizeOf (IngestTy.fn a b)
      simp <;> omega
  | .inl (.adt n xs) =>
    refine ev_case (t := t) (i := 7) (vs := [stringVal n, encodeList xs]) (ev_var rfl) rfl ?_
    refine ev_con2 (ev_var rfl) (ih (.inr xs) ?_ (ev_var rfl))
    change sizeOf xs < sizeOf (IngestTy.adt n xs)
    simp <;> omega
  | .inl (.array a) =>
    refine ev_case (t := t) (i := 8) (vs := [encode a]) (ev_var rfl) rfl ?_
    refine ih (.inl a) ?_ (ev_var rfl)
    change sizeOf a < sizeOf (IngestTy.array a)
    simp <;> omega
  | .inl .u8 =>
    exact ev_case (t := t) (i := 9) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl .u16 =>
    exact ev_case (t := t) (i := 10) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl .u32 =>
    exact ev_case (t := t) (i := 11) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl .u64 =>
    exact ev_case (t := t) (i := 12) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl .bytes =>
    exact ev_case (t := t) (i := 13) (vs := []) (ev_var rfl) rfl ev_con0
  | .inl .char =>
    exact ev_case (t := t) (i := 14) (vs := []) (ev_var rfl) rfl ev_con0
  | .inr [] =>
    exact ev_case (t := l) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
  | .inr (a :: xs) =>
    refine ev_case (t := l) (i := 1) (vs := [encode a, encodeList xs]) (ev_var rfl) rfl ?_
    refine ev_list_append (a := .str) (enc := stringVal) (xs := a.refs) (ys := IngestTy.refsList xs) hd
      (ih (.inl a) ?_ (ev_var rfl)) (ih (.inr xs) ?_ (ev_var rfl))
    · change sizeOf a < sizeOf (a :: xs)
      simp <;> omega
    · change sizeOf xs < sizeOf (a :: xs)
      simp <;> omega

#print axioms linked
open Lean.Elab.Term in
elab "extractTraversal%" : term => do
  let entries ← LeanElab.MutualGroup.extract ``IngestTy.refs "grp"
  let other ← LeanElab.MutualGroup.extract ``IngestTy.refsList "grp"
  unless entries = other do throwError "group extraction depends on chosen root"
  LeanElab.quoteProgram entries

def entries : List (ObjId × SemObject) := extractTraversal%
def store : Store := (Store.initial.commitRev "main" [0] (Snapshot.ofList entries)
  "test" "mutual traversal" 1 []).1

def program : Program := (Snapshot.ofList entries).toProgram

-- Pin every tag and field type used by the codecs.
def layout : TypeDecl :=
  let x := Ty.adt t []
  let ctor (name : String) (fields : List Ty := []) : CtorDecl :=
    ⟨"Noema.Ingest.IngestTy." ++ name, fields⟩
  ⟨0, [ctor "nat", ctor "int", ctor "bool", ctor "str", ctor "unit",
    ctor "tvar" [.str], ctor "fn" [x, x], ctor "adt" [.str, .adt l [x]], ctor "array" [x],
    ctor "u8", ctor "u16", ctor "u32", ctor "u64", ctor "bytes", ctor "char"]⟩

theorem layouts : program.type? t = some layout ∧ program.type? l = some (listDefinition l) :=
  ⟨rfl, rfl⟩

theorem uniqueOutput : Function.Injective out :=
  listValue_injective l (by intro x y h; simpa [stringVal] using h)

set_option maxHeartbeats 1600000 in
theorem verified (i : Input) : Correct program i := by
  apply linked
  · intro j
    cases j <;> rfl
  · rfl

theorem replayed {rev : Revision} (h : rev.snapshot.entries = entries) (i : Input) :
    Correct rev.snapshot.toProgram i := by
  have eq : rev.snapshot = Snapshot.ofList entries := by
    rw [← h]
    exact (Snapshot.ofList_entries_self _).symm
  rw [eq]
  exact verified i

-- The CLI's store can contain a foundation and unrelated user definitions.
-- Pin all five entries at their actual keys without assuming a closed database.
theorem inLargerStore (s : Snapshot)
    (live : ∀ row ∈ entries, s.get? row.1 = some row.2) (i : Input) :
    Correct s.toProgram i := by
  have single := live (one, .defn (decl (.inl .nat))) (by decide +kernel)
  have group := live (many, .defn (decl (.inr []))) (by decide +kernel)
  have helper := live (ap, .defn (appendDefinition l ap)) (by decide +kernel)
  change s.get? one = some _ at single
  change s.get? many = some _ at group
  change s.get? ap = some _ at helper
  apply linked
  · intro j
    cases j with
    | inl x =>
      change s.toProgram.def? one = some (decl (.inl .nat))
      simp [Snapshot.toProgram, single]
    | inr xs =>
      change s.toProgram.def? many = some (decl (.inr []))
      simp [Snapshot.toProgram, group]
  · simp [Snapshot.toProgram, helper]

theorem stored : ∃ rev, store.getRev 1 = some rev ∧ ∀ i, Correct rev.snapshot.toProgram i :=
  ⟨_, rfl, verified⟩

-- Independently round-trip the revision through Noema's persistence codec.
run_meta do
  let .ok replay := Persist.decodeStore (Persist.encodeStore store)
    | throwError "persistence round-trip failed"
  let some rev := replay.getRev 1 | throwError "missing revision"
  unless rev.snapshot.entries = entries do throwError "persisted closure changed"

-- Both calls still target the same function. A destination multiset or
-- signature check alone cannot distinguish this edit.
private def swapped : Expr :=
  .app (.app (.ref ap [.str]) (call one 0)) (call one 1)

private def changeArms (edit : List Expr → List Expr) : DefDecl :=
  let d := decl (.inl .nat)
  match d.body with
  | .fn a eff b (.case s alts) => { d with body := .fn a eff b (.case s (edit alts)) }
  | _ => d

example : program.def? one ≠ some (changeArms (fun alts => alts.set 6 swapped)) := by
  intro same
  have bad : some (decl (.inl .nat)) = some (changeArms (fun alts => alts.set 6 swapped)) :=
    same
  cases bad

example : program.def? one ≠ some (changeArms List.dropLast) := by
  intro same
  have bad : some (decl (.inl .nat)) = some (changeArms List.dropLast) := same
  cases bad

#print axioms verified
#print axioms stored
#print axioms layouts
#print axioms replayed
#print axioms uniqueOutput
#print axioms inLargerStore
end Traversal
