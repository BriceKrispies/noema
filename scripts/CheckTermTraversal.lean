import CheckMutualTraversal
import CheckArrayRefCases

/-! WG-7203. Apply the general simultaneous call rule to three original
Lean functions. The bodies below come from the extracted dependency closure.
This check adds no declaration recognizers to the frontend or verifier. -/
namespace TermTraversal
open Noema Noema.Ingest Noema.Parallel Noema.Ingest.RecursiveCalls
open Traversal (l ap stringVal out cod)

inductive Input where
  | term (x : IngestTerm)
  | terms (xs : List IngestTerm)
  | alts (xs : List IngestAlt)

def t := "grp.Noema.Ingest.IngestTerm"
def a := "grp.Noema.Ingest.IngestAlt"
def op := "grp.Noema.Ingest.arrOpRefs"

mutual
def encode : IngestTerm → Value
  | .var x => .con t 0 [stringVal x]
  | .natLit n => .con t 1 [natValue n]
  | .intLit n => .con t 2 [.lit (.int n)]
  | .boolLit b => .con t 3 [.lit (.bool b)]
  | .strLit s => .con t 4 [stringVal s]
  | .charLit c => .con t 5 [.lit (.char c)]
  | .unitLit => .con t 6 []
  | .prim n xs => .con t 7 [stringVal n, terms xs]
  | .lam n d c b => .con t 8 [stringVal n, Traversal.encode d, Traversal.encode c, encode b]
  | .app f xs => .con t 9 [encode f, terms xs]
  | .letE n v b => .con t 10 [stringVal n, encode v, encode b]
  | .call n ts xs => .con t 11 [stringVal n, Traversal.encodeList ts, terms xs]
  | .con n ts k xs => .con t 12 [stringVal n, Traversal.encodeList ts, stringVal k, terms xs]
  | .matchE n x ys => .con t 13 [stringVal n, encode x, alts ys]
  | .ite c x y => .con t 14 [encode c, encode x, encode y]
  | .arr n d xs => .con t 15 [stringVal n, Traversal.encode d, terms xs]
def terms : List IngestTerm → Value
  | [] => .con l 0 []
  | x :: xs => .con l 1 [encode x, terms xs]
def alts : List IngestAlt → Value
  | [] => .con l 0 []
  | .mk k fs b :: ys => .con l 1 [.con a 0 [stringVal k, out fs, encode b], alts ys]
end

def arg : Input → Value
  | .term x => encode x
  | .terms xs => terms xs
  | .alts ys => alts ys

def source : Input → List String
  | .term x => x.refs
  | .terms xs => IngestTerm.refsList xs
  | .alts ys => IngestTerm.refsAlts ys

noncomputable def weight : Input → Nat
  | .term x => sizeOf x
  | .terms xs => sizeOf xs
  | .alts ys => sizeOf ys

def target : Input → DefId
  | .term _ => "grp.Noema.Ingest.IngestTerm.refs"
  | .terms _ => "grp.Noema.Ingest.IngestTerm.refsList"
  | .alts _ => "grp.Noema.Ingest.IngestTerm.refsAlts"

def dom : Input → Ty
  | .term _ => .adt t []
  | .terms _ => .adt l [.adt t []]
  | .alts _ => .adt l [.adt a []]

open Lean.Elab.Term in
elab "extractTerms%" : term => do
  let es ← LeanElab.MutualGroup.extract ``IngestTerm.refs "grp"
  for root in [``IngestTerm.refsList, ``IngestTerm.refsAlts] do
    unless (← LeanElab.MutualGroup.extract root "grp") = es do
      throwError "entry point {root} changed the dependency closure"
  LeanElab.quoteProgram es

def entries : List (ObjId × SemObject) := extractTerms%
def snapshot := Snapshot.ofList entries

-- Check the ordering, field types and nested list instantiations used by
-- the input encoders independently of the reference computations.
def termLayout : TypeDecl :=
  let term := Ty.adt t []
  let ty := Ty.adt Traversal.t []
  let list (x : Ty) := Ty.adt l [x]
  let ctor (name : String) (fields : List Ty) : CtorDecl :=
    ⟨"Noema.Ingest.IngestTerm." ++ name, fields⟩
  ⟨0, [ctor "var" [.str], ctor "natLit" [.int], ctor "intLit" [.int],
    ctor "boolLit" [.bool], ctor "strLit" [.str], ctor "charLit" [.char], ctor "unitLit" [],
    ctor "prim" [.str, list term], ctor "lam" [.str, ty, ty, term],
    ctor "app" [term, list term], ctor "letE" [.str, term, term],
    ctor "call" [.str, list ty, list term], ctor "con" [.str, list ty, .str, list term],
    ctor "matchE" [.str, term, list (.adt a [])], ctor "ite" [term, term, term],
    ctor "arr" [.str, ty, list term]]⟩

def altLayout : TypeDecl :=
  ⟨0, [⟨"Noema.Ingest.IngestAlt.mk", [.str, .adt l [.str], .adt t []]⟩]⟩

theorem layouts :
    snapshot.toProgram.type? t = some termLayout ∧
    snapshot.toProgram.type? a = some altLayout ∧
    snapshot.toProgram.type? Traversal.t = some Traversal.layout ∧
    snapshot.toProgram.type? l = some (listDefinition l) :=
  ⟨rfl, rfl, rfl, rfl⟩

-- Check the complete calling convention before selecting an open body.
def payload (i : Input) : Option Expr := do
  let .defn ⟨0, .arrow x [] y, .fn x' [] y' b⟩ ← entries.lookup (target i) | none
  guard (x = dom i ∧ x' = x ∧ y = cod ∧ y' = y)
  return b

theorem complete (i : Input) : (payload i).isSome := by cases i <;> rfl

def body (i : Input) : Expr := (payload i).get (complete i)
def decl (i : Input) : DefDecl :=
  ⟨0, .arrow (dom i) [] cod, .fn (dom i) [] cod (body i)⟩

def Correct (p : Program) (i : Input) : Prop :=
  (∃ fuel, (run p fuel (callConfig (target i) [arg i])).1 = .value (out (source i))) ∧
    ∀ fuel w, (run p fuel (callConfig (target i) [arg i])).1 = .value w → w = out (source i)

-- Every external call is proved in the very same program and caller environment.
set_option maxHeartbeats 3500000 in
theorem linked {p : Program}
    (live : ∀ i, p.def? (target i) = some (decl i))
    (hd : p.def? ap = some (appendDefinition l ap))
    (ht : ∀ j, Traversal.Correct p j)
    (hop : p.def? op = some ArrayRefCases.decl)
    (i : Input) : Correct p i := by
  have ty (j : Traversal.Input) {env e} (he : Ev p env e (Traversal.arg j)) :
      Ev p env (.app (.ref (Traversal.target j) []) e) (out (Traversal.source j)) :=
    ev_call (ht j).1 (.cons he .nil)
  have cat {env x y xs ys} (hx : Ev p env x (out xs)) (hy : Ev p env y (out ys)) :
      Ev p env (.app (.app (.ref ap [.str]) x) y) (out (xs ++ ys)) :=
    ev_list_append (a := .str) (enc := stringVal) hd hx hy
  -- Reassociating two applications changes the stored expression, while
  -- the original source still specifies a left-associated result. Evaluate
  -- all three operands in order, using the same live append declaration.
  have catRight {env x y z xs ys zs} (hx : Ev p env x (out xs)) (hy : Ev p env y (out ys))
      (hz : Ev p env z (out zs)) :
      Ev p env (.app (.app (.ref ap [.str]) x) (.app (.app (.ref ap [.str]) y) z))
        (out ((xs ++ ys) ++ zs)) := by
    rw [List.append_assoc]
    exact cat hx (cat hy hz)
  refine MutualCalls.unary_run (measure weight).wf target dom cod body arg out source live ?_ i
  intro j ih
  change (∀ k, weight k < weight j → _) at ih
  match j with
  | .term (.var x) =>
    exact ev_case (t := t) (i := 0) (vs := [stringVal x]) (ev_var rfl) rfl ev_con0
  | .term (.natLit n) =>
    exact ev_case (t := t) (i := 1) (vs := [natValue n]) (ev_var rfl) rfl ev_con0
  | .term (.intLit n) =>
    exact ev_case (t := t) (i := 2) (vs := [.lit (.int n)]) (ev_var rfl) rfl ev_con0
  | .term (.boolLit b) =>
    exact ev_case (t := t) (i := 3) (vs := [.lit (.bool b)]) (ev_var rfl) rfl ev_con0
  | .term (.strLit s) =>
    exact ev_case (t := t) (i := 4) (vs := [stringVal s]) (ev_var rfl) rfl ev_con0
  | .term (.charLit c) =>
    exact ev_case (t := t) (i := 5) (vs := [.lit (.char c)]) (ev_var rfl) rfl ev_con0
  | .term (.unitLit) =>
    exact ev_case (t := t) (i := 6) (vs := []) (ev_var rfl) rfl ev_con0
  | .term (.prim n xs) =>
    refine ev_case (t := t) (i := 7) (vs := [stringVal n, terms xs]) (ev_var rfl) rfl ?_
    refine ih (.terms xs) (by simp [weight] <;> omega) (ev_var rfl)
  | .term (.lam n d c b) =>
    refine ev_case (t := t) (i := 8)
      (vs := [stringVal n, Traversal.encode d, Traversal.encode c, encode b]) (ev_var rfl) rfl ?_
    first | refine cat (cat ?_ ?_) ?_ | refine catRight ?_ ?_ ?_ | refine cat ?_ (cat ?_ ?_)
    · exact ty (.inl d) (ev_var rfl)
    · exact ty (.inl c) (ev_var rfl)
    · exact ih (.term b) (by simp [weight] <;> omega) (ev_var rfl)
  | .term (.app f xs) =>
    refine ev_case (t := t) (i := 9) (vs := [encode f, terms xs]) (ev_var rfl) rfl ?_
    refine cat (ih (.term f) (by simp [weight] <;> omega) (ev_var rfl)) (ih (.terms xs) (by simp [weight] <;> omega) (ev_var rfl))
  | .term (.letE n v b) =>
    refine ev_case (t := t) (i := 10) (vs := [stringVal n, encode v, encode b]) (ev_var rfl) rfl ?_
    refine cat (ih (.term v) (by simp [weight] <;> omega) (ev_var rfl)) (ih (.term b) (by simp [weight] <;> omega) (ev_var rfl))
  | .term (.call n ts xs) =>
    refine ev_case (t := t) (i := 11)
      (vs := [stringVal n, Traversal.encodeList ts, terms xs]) (ev_var rfl) rfl ?_
    refine ev_con2 (ev_var rfl)
      (cat (ty (.inr ts) (ev_var rfl)) (ih (.terms xs) (by simp [weight] <;> omega) (ev_var rfl)))
  | .term (.con n ts k xs) =>
    refine ev_case (t := t) (i := 12)
      (vs := [stringVal n, Traversal.encodeList ts, stringVal k, terms xs]) (ev_var rfl) rfl ?_
    refine ev_con2 (ev_var rfl)
      (cat (ty (.inr ts) (ev_var rfl)) (ih (.terms xs) (by simp [weight] <;> omega) (ev_var rfl)))
  | .term (.matchE n x ys) =>
    refine ev_case (t := t) (i := 13) (vs := [stringVal n, encode x, alts ys]) (ev_var rfl) rfl ?_
    refine ev_con2 (ev_var rfl)
      (cat (ih (.term x) (by simp [weight] <;> omega) (ev_var rfl)) (ih (.alts ys) (by simp [weight] <;> omega) (ev_var rfl)))
  | .term (.ite c x y) =>
    refine ev_case (t := t) (i := 14) (vs := [encode c, encode x, encode y]) (ev_var rfl) rfl ?_
    first | refine cat (cat ?_ ?_) ?_ | refine catRight ?_ ?_ ?_ | refine cat ?_ (cat ?_ ?_)
    · exact ih (.term c) (by simp [weight] <;> omega) (ev_var rfl)
    · exact ih (.term x) (by simp [weight] <;> omega) (ev_var rfl)
    · exact ih (.term y) (by simp [weight] <;> omega) (ev_var rfl)
  | .term (.arr n d xs) =>
    refine ev_case (t := t) (i := 15)
      (vs := [stringVal n, Traversal.encode d, terms xs]) (ev_var rfl) rfl ?_
    first | refine cat (cat ?_ ?_) ?_ | refine catRight ?_ ?_ ?_ | refine cat ?_ (cat ?_ ?_)
    · exact ArrayRefCases.ev_refs (s := n) hop (ev_var rfl)
    · exact ty (.inl d) (ev_var rfl)
    · exact ih (.terms xs) (by simp [weight] <;> omega) (ev_var rfl)
  | .terms [] =>
    exact ev_case (t := l) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
  | .terms (x :: xs) =>
    refine ev_case (t := l) (i := 1) (vs := [encode x, terms xs]) (ev_var rfl) rfl ?_
    refine cat (ih (.term x) (by simp [weight] <;> omega) (ev_var rfl)) (ih (.terms xs) (by simp [weight] <;> omega) (ev_var rfl))
  | .alts [] =>
    exact ev_case (t := l) (i := 0) (vs := []) (ev_var rfl) rfl ev_con0
  | .alts (.mk k fs b :: ys) =>
    refine ev_case (t := l) (i := 1)
      (vs := [.con a 0 [stringVal k, out fs, encode b], alts ys]) (ev_var rfl) rfl ?_
    refine ev_case (t := a) (i := 0) (vs := [stringVal k, out fs, encode b]) (ev_var rfl) rfl ?_
    refine cat (ih (.term b) (by simp [weight] <;> omega) (ev_var rfl)) (ih (.alts ys) (by simp [weight] <;> omega) (ev_var rfl))

-- A larger store may add other definitions, but must preserve every entry
-- needed by the traversal, including the polymorphic append and type codecs.
set_option maxHeartbeats 2000000 in
theorem inLargerStore (s : Snapshot)
    (live : ∀ row ∈ entries, s.get? row.1 = some row.2) (i : Input) :
    Correct s.toProgram i := by
  have sub : Traversal.entries ⊆ entries := by decide +kernel
  have fn (k : DefId) (d : DefDecl) (h : (k, .defn d) ∈ entries) : s.toProgram.def? k = some d := by
    have exactRow : s.get? k = some (.defn d) := live _ h
    simp [Snapshot.toProgram, exactRow]
  refine linked ?_ (fn _ _ (by decide +kernel))
    (Traversal.inLargerStore s (fun row h => live row (sub h))) (fn _ _ (by decide +kernel)) i
  intro j
  apply fn
  cases j with
  | term x =>
    change (target (.term .unitLit), SemObject.defn (decl (.term .unitLit))) ∈ entries
    decide +kernel
  | terms xs =>
    change (target (.terms []), SemObject.defn (decl (.terms []))) ∈ entries
    decide +kernel
  | alts ys =>
    change (target (.alts []), SemObject.defn (decl (.alts []))) ∈ entries
    decide +kernel

theorem verified (i : Input) : Correct snapshot.toProgram i := by
  apply inLargerStore
  intro row h
  have listing : snapshot.entries = entries := rfl
  rw [Snapshot.get?_eq_lookup]
  exact (lookup_eq_some_iff_mem snapshot.wf).2 (by rw [listing]; exact h)

-- Every matching key is fixed, even for same-signature replacements that
-- retain the call graph or change only an unsampled branch.
theorem reject_substitution (s : Snapshot) {id : ObjId} {obj : SemObject}
    (present : snapshot.get? id = some obj) (changed : s.get? id ≠ some obj) :
    ¬ ∀ row ∈ entries, s.get? row.1 = some row.2 := by
  intro live
  have row := Snapshot.mem_of_get? present
  have listing : snapshot.entries = entries := rfl
  rw [listing] at row
  exact changed (live (id, obj) row)

#print axioms ArrayRefCases.ev_refs
#print axioms layouts
#print axioms reject_substitution
#print axioms complete
#print axioms linked
#print axioms inLargerStore
#print axioms verified
end TermTraversal
