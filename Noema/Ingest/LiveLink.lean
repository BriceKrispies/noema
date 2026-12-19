import Noema.Incr.Local
import Noema.Ingest.LinkedProgram
import Noema.Ingest.Translation

/-!
# Transporting a call from a checked slice to its live snapshot (WG-7157)

The verifier supplies the live snapshot, the intended call and the original
declarations. A derivation for the slice stays indexed by that same slice.
Compare whole objects, including declared types and bodies, at every reached
key. Two missing lookups never count as agreement. A finite set of additional
roots can cover a whole input domain or an individual callback environment.
-/
namespace Noema.Ingest.LiveLink

mutual
/-- Unlike machine locality alone, also pin the type of every constructor
inside an array, field or captured environment. -/
def valueRoots : Value → List ObjId
  | .lit _ => []
  | .clo env body => argRoots env ++ body.refs
  | .con t _ fields => t :: argRoots fields
  | .arr ⟨xs⟩ => argRoots xs

def argRoots : List Value → List ObjId
  | [] => []
  | v :: vs => valueRoots v ++ argRoots vs
end

private theorem append_sub {a b c d : List ObjId} (h : a ⊆ c) (k : b ⊆ d) :
    a ++ b ⊆ c ++ d :=
  List.append_subset.mpr ⟨List.subset_append_of_subset_left _ h,
    List.subset_append_of_subset_right _ k⟩

mutual
private theorem refs_sub : (v : Value) → v.refs ⊆ valueRoots v
  | .lit _ => by simp [Value.refs, valueRoots]
  | .clo env body => append_sub (refsList_sub env) (List.Subset.refl _)
  | .con _ _ fields => (refsList_sub fields).trans (List.subset_cons_of_subset _ (List.Subset.refl _))
  | .arr ⟨xs⟩ => refsList_sub xs

private theorem refsList_sub : (vs : List Value) → Value.refsList vs ⊆ argRoots vs
  | [] => List.Subset.refl _
  | v :: vs => append_sub (refs_sub v) (refsList_sub vs)
end

/-- A single checked context works for all lengths and all list elements
whose encodings mention only the allowed identities. -/
theorem listRoots {α : Type} {tid : TypeId} {enc : α → Value} {S : List ObjId}
    (xs : List α) (ht : tid ∈ S) (he : ∀ x, valueRoots (enc x) ⊆ S) :
    valueRoots (listValue tid enc xs) ⊆ S := by
  induction xs with
  | nil => simp [listValue, valueRoots, argRoots, ht]
  | cons x xs ih => simp [listValue, valueRoots, argRoots, ht, he x, ih]

/-- The caller's identity and all runtime type arguments are mandatory.
Additional roots include anything supplied by the input encodings. -/
def roots (id : ObjId) (targs : List Ty) (extra : List ObjId) : List ObjId :=
  id :: (Ty.refsList targs ++ extra)

/-- This list is computed from the slice, independent of any certificate's
claims about which helpers, types or instances matter. -/
def dependencies (slice : Snapshot) (id : ObjId) (targs : List Ty) (extra : List ObjId) :=
  slice.closure (roots id targs extra)

/-- Require an actual callable declaration with the right type arity and
a present, identical object for each member of the computed closure. -/
def checkContext (slice live : Snapshot) (id : ObjId) (targs : List Ty) (extra : List ObjId) : Bool :=
  (slice.toProgram.def? id).any (fun d => d.params == targs.length) &&
  (dependencies slice id targs extra).all fun key =>
    (slice.get? key).isSome && decide (slice.get? key = live.get? key)

variable {slice live : Snapshot} {id : ObjId} {targs : List Ty} {extra : List ObjId}
    {args : List Value}

theorem resolved (h : checkContext slice live id targs extra = true)
    {key : ObjId} (hk : key ∈ dependencies slice id targs extra) :
    ∃ o, slice.get? key = some o ∧ live.get? key = some o := by
  have hall := List.all_eq_true.mp (Bool.and_eq_true_iff.mp h).2 key hk
  obtain ⟨hs, he⟩ := Bool.and_eq_true_iff.mp hall
  rw [← of_decide_eq_true he]
  obtain ⟨o, ho⟩ := Option.isSome_iff_exists.mp hs
  exact ⟨o, ho, ho⟩

private theorem agree (h : checkContext slice live id targs extra = true) :
    ∀ key ∈ dependencies slice id targs extra, slice.get? key = live.get? key := by
  intro key hk
  obtain ⟨_, hs, hl⟩ := resolved h hk
  exact hs.trans hl.symm

/-- Closure is checked in both directions. In particular a new live edge
cannot make an unchecked helper reachable. -/
theorem closed_live (h : checkContext slice live id targs extra = true) :
    Closed live (dependencies slice id targs extra) := by
  intro a ha b hb
  rw [Snapshot.depsOf, ← agree h a ha] at hb
  exact slice.closure_closed _ a ha b hb

theorem reachable (h : checkContext slice live id targs extra = true)
    {r key : ObjId} (hr : r ∈ roots id targs extra) (path : Reach live r key) :
    ∃ o, slice.get? key = some o ∧ live.get? key = some o :=
  resolved h ((closed_live h).reach (subset_closure slice _ hr) path)

/-- The check on the actual object does not change when unrelated objects
are added to the live snapshot. -/
theorem object_check (h : checkContext slice live id targs extra = true)
    {key : ObjId} (hk : key ∈ dependencies slice id targs extra)
    {o : SemObject} (ho : slice.get? key = some o) :
    Check.checkObject slice.toProgram key o = Check.checkObject live.toProgram key o :=
  checkObject_local (slice.closure_closed _) (agree h) hk ho

theorem lookup (h : checkContext slice live id targs extra = true) :
    live.toProgram.def? id = slice.toProgram.def? id :=
  (Snapshot.agreeOn_of_get (agree h) id (subset_closure slice _ (by simp [roots]))).1.symm

theorem entry (h : checkContext slice live id targs extra = true) :
    ∃ d, live.toProgram.def? id = some d ∧ d.params = targs.length := by
  rw [lookup h]
  have he := (Bool.and_eq_true_iff.mp h).1
  cases hd : slice.toProgram.def? id <;> simp [hd] at he ⊢
  exact he

/-- Polymorphic reference with the same left-to-right argument frames as
`callConfig`. Each application runs against the same program. -/
def config (id : ObjId) (targs : List Ty) (args : List Value) : Config :=
  .eval (.ref id targs) [] (args.map fun v => .appArg [v] (.var 0))

private theorem frame_refs (args : List Value) :
    Frame.refsK (args.map fun v => .appArg [v] (.var 0)) = Value.refsList args := by
  induction args with
  | nil => rfl
  | cons x xs ih => simp [Frame.refsK_cons, Frame.refs, Value.refsList, Expr.refs, ih]

/-- Equality at every fuel includes unsuccessful outcomes, step counts
and the exact environments of any closures returned to a later caller. -/
theorem run_context_eq (h : checkContext slice live id targs extra = true)
    (ha : argRoots args ⊆ extra) (fuel : Nat) :
    run slice.toProgram fuel (config id targs args) =
      run live.toProgram fuel (config id targs args) := by
  apply run_local_snapshot (slice.closure_closed _) (agree h) _ fuel
  apply List.Subset.trans _ (subset_closure slice _)
  simp only [config, Config.refs, Expr.refs, Value.refsList, List.append_nil, frame_refs]
  rw [List.cons_append]
  exact List.cons_subset_cons _ (append_sub (List.Subset.refl _)
    ((refsList_sub args).trans ha))

theorem call_context_eq (h : checkContext slice live id [] extra = true)
    (ha : argRoots args ⊆ extra) (fuel : Nat) :
    run slice.toProgram fuel (callConfig id args) =
      run live.toProgram fuel (callConfig id args) :=
  run_context_eq h ha fuel

/-- An individual call needs no caller-supplied dependency list. -/
def check (slice live : Snapshot) (id : ObjId) (targs : List Ty) (args : List Value) : Bool :=
  checkContext slice live id targs (argRoots args)

theorem run_eq (h : check slice live id targs args = true) (fuel : Nat) :
    run slice.toProgram fuel (config id targs args) =
      run live.toProgram fuel (config id targs args) :=
  run_context_eq h (List.Subset.refl _) fuel

theorem call_eq (h : check slice live id [] args = true) (fuel : Nat) :
    run slice.toProgram fuel (callConfig id args) =
      run live.toProgram fuel (callConfig id args) :=
  run_eq h fuel

mutual
private def sameValue : Value → Value → Bool
  | .lit x, .lit y => decide (x = y)
  | .clo env b, .clo env' b' => decide (b = b') && sameArgs env env'
  | .con t k vs, .con t' k' vs' => t == t' && k == k' && sameArgs vs vs'
  | .arr ⟨xs⟩, .arr ⟨ys⟩ => sameArgs xs ys
  | _, _ => false

private def sameArgs : List Value → List Value → Bool
  | [], [] => true
  | v :: vs, w :: ws => sameValue v w && sameArgs vs ws
  | _, _ => false
end

mutual
private theorem sameValue_sound : ∀ (v w : Value), sameValue v w = true → v = w
  | .lit _, w, h => by cases w <;> simp_all [sameValue]
  | .clo env b, w, h => by
    cases w <;> simp [sameValue] at h
    rw [h.1, sameArgs_sound env _ h.2]
  | .con t k vs, w, h => by
    cases w <;> simp [sameValue] at h
    rw [h.1.1, h.1.2, sameArgs_sound vs _ h.2]
  | .arr ⟨xs⟩, w, h => by
    cases w <;> try contradiction
    case arr ys =>
      cases ys with
      | mk ys => rw [sameArgs_sound xs ys h]

private theorem sameArgs_sound : ∀ (vs ws : List Value), sameArgs vs ws = true → vs = ws
  | [], ws, h => by cases ws <;> simp_all [sameArgs]
  | v :: vs, ws, h => by
    cases ws <;> simp [sameArgs] at h
    rw [sameValue_sound v _ h.1, sameArgs_sound vs _ h.2]
end

/-- If a certificate supplies a call, compare it to the verifier's intended
call before transport. This checks order and multiplicity, every application,
constructor tag, type argument, closure body and recursively captured value. -/
def checkOccurrence (slice live : Snapshot) (id : ObjId) (targs : List Ty) (args : List Value)
    (submittedId : ObjId) (submittedTypes : List Ty) (submittedArgs : List Value) : Bool :=
  id == submittedId && decide (targs = submittedTypes) && sameArgs args submittedArgs &&
    check slice live id targs args

variable {submittedId : ObjId} {submittedTypes : List Ty} {submittedArgs : List Value}

theorem occurrence (h : checkOccurrence slice live id targs args
    submittedId submittedTypes submittedArgs = true) :
    id = submittedId ∧ targs = submittedTypes ∧ args = submittedArgs ∧
    check slice live id targs args = true := by
  simp only [checkOccurrence, Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
  exact ⟨h.1.1.1, h.1.1.2, sameArgs_sound _ _ h.1.2, h.2⟩

theorem occurrence_eq (h : checkOccurrence slice live id targs args
    submittedId submittedTypes submittedArgs = true) (fuel : Nat) :
    run slice.toProgram fuel (config submittedId submittedTypes submittedArgs) =
      run live.toProgram fuel (config id targs args) := by
  obtain ⟨rfl, rfl, rfl, hc⟩ := occurrence h
  exact run_eq hc fuel

/-- Ordered objects before helper injection and snapshot sorting. -/
def lowerRows (pre : String) (sg : Sig) (ds : List IngestDecl) :=
  ds.mapM fun d => (d.toObject pre sg).toOption

private theorem lowerRows_sound {pre : String} {sg : Sig} {ds : List IngestDecl}
    {rows : List (ObjId × SemObject)} (h : lowerRows pre sg ds = some rows) :
    Forall2 (fun (d : IngestDecl) o => d.toObject pre sg = .ok o) ds rows := by
  induction ds generalizing rows with
  | nil =>
    simp [lowerRows] at h
    subst rows
    exact .nil
  | cons d ds ih =>
    cases hd : d.toObject pre sg with
    | error _ => simp [lowerRows, List.mapM_cons, hd, Except.toOption] at h
    | ok row =>
      rw [lowerRows, List.mapM_cons, hd] at h
      cases hr : lowerRows pre sg ds with
      | none =>
        unfold lowerRows at hr
        rw [hr] at h
        contradiction
      | some rest =>
        have ht := ih hr
        unfold lowerRows at hr
        rw [hr] at h
        change some (row :: rest) = some rows at h
        cases Option.some.inj h
        exact .cons hd ht

/-- Replay the whole lowering against the original signature. The entry must
come from a source declaration. Reject duplicate ids even when insertion
would silently overwrite an injected helper. The linked slice must be the
one used by the derivation, and every translated row must be live. -/
def checkLowering (pre : String) (ds : List IngestDecl) (slice live : Snapshot) (id : ObjId) : Bool :=
  match lowerRows pre (Sig.ofDecls ds) ds, translate pre ds with
  | some rows, .ok entries =>
    let linked := StrBytes.link rows ++ rows
    decide (id ∈ rows.map Prod.fst) && decide (linked.map Prod.fst).Nodup &&
      decide (entries = slice.entries) && decide (slice = Snapshot.ofList linked) &&
      linked.all (fun row => decide (live.get? row.1 = some row.2))
  | _, _ => false

variable {pre : String} {ds : List IngestDecl}

/-- Build the Boolean check from independently proved ordered rows. This
avoids reducing equality on the entire linked snapshot during elaboration. -/
theorem check_of_rows {rows : List (ObjId × SemObject)}
    (ordered : lowerRows pre (Sig.ofDecls ds) ds = some rows)
    (output : translate pre ds = .ok slice.entries)
    (member : id ∈ rows.map Prod.fst)
    (unique : ((StrBytes.link rows ++ rows).map Prod.fst).Nodup)
    (layout : slice.entries = (Snapshot.ofList (StrBytes.link rows ++ rows)).entries) :
    checkLowering pre ds slice slice id = true := by
  have same := Snapshot.ext_entries layout
  unfold checkLowering
  rw [ordered, output]
  simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true]
  refine ⟨⟨⟨⟨member, unique⟩, trivial⟩, same⟩, ?_⟩
  rintro ⟨k, o⟩ h
  rw [same]
  exact get?_of_objects unique h

/-- Reuse the translator's sorted output without reducing the map representation
or relying on any particular traversal order of the extractor. -/
theorem check_of_translation {rows objects : List (ObjId × SemObject)}
    (ordered : lowerRows pre (Sig.ofDecls ds) ds = some rows)
    (output : translate pre ds = .ok objects)
    (sorted : SortedL objects)
    (member : id ∈ rows.map Prod.fst)
    (unique : ((StrBytes.link rows ++ rows).map Prod.fst).Nodup) :
    checkLowering pre ds (Snapshot.ofList objects) (Snapshot.ofList objects) id = true := by
  have listing := Snapshot.ofList_entries sorted
  have same := translate_entries (lowerRows_sound ordered)
  refine check_of_rows ordered ?_ member unique ?_
  · rw [listing]
    exact output
  · rw [listing]
    exact Except.ok.inj (output.symm.trans same)

/-- Replay recovers the exact linked program and the original declarations
paired in order with their live objects. -/
theorem lowering (h : checkLowering pre ds slice live id = true) :
    translate pre ds = .ok slice.entries ∧
    ∃ rows : List (ObjId × SemObject),
      Forall2 (fun (d : IngestDecl) o => d.toObject pre (Sig.ofDecls ds) = .ok o) ds rows ∧
      id ∈ rows.map Prod.fst ∧ ((StrBytes.link rows ++ rows).map Prod.fst).Nodup ∧
      ∀ key o, (key, o) ∈ StrBytes.link rows ++ rows →
        slice.get? key = some o ∧ live.get? key = some o := by
  unfold checkLowering at h
  split at h
  · next rows entries hrows hentries =>
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at h
    obtain ⟨⟨⟨⟨hid, hdist⟩, rfl⟩, linked⟩, hall⟩ := h
    have hr := lowerRows_sound hrows
    refine ⟨hentries, rows, hr, hid, hdist, ?_⟩
    intro key o ho
    refine ⟨?_, hall (key, o) ho⟩
    rw [linked]
    exact get?_of_objects hdist ho
  · contradiction

/-- Combine lowering, exact occurrence and the derivation's machine witness.
Existence and uniqueness refer to the intended call on the live snapshot.
The source semantics and its relation to the witness are separate obligations. -/
theorem linked_result {v : Value}
    (hl : checkLowering pre ds slice live id = true)
    (hc : checkOccurrence slice live id targs args submittedId submittedTypes submittedArgs = true)
    (hv : ∃ n, (run slice.toProgram n (config submittedId submittedTypes submittedArgs)).1 = .value v) :
    translate pre ds = .ok slice.entries ∧
    (∃ n, (run live.toProgram n (config id targs args)).1 = .value v) ∧
    ∀ n w, (run live.toProgram n (config id targs args)).1 = .value w → w = v := by
  obtain ⟨fuel, h⟩ := hv
  rw [occurrence_eq hc fuel] at h
  refine ⟨(lowering hl).1, ⟨fuel, h⟩, ?_⟩
  intro n w hw
  exact Parallel.Res.value.inj ((Parallel.halts_of_run _ n _ (.value w) hw).unique
    (Parallel.halts_of_run _ fuel _ (.value v) h))

end Noema.Ingest.LiveLink
