import Noema.Ingest.Application
import Noema.Ingest.CallArguments
import Noema.Rewrite.Bisim

/-!
# Pure calls under two independently checked key prefixes (WG-7211)

The verifier fixes one extracted declaration group, its ordered compiler
uses, and the consumer to call. Each side supplies its own lowering, live
snapshot and occurrence evidence. The structural replay is separate from
the source interpretation: both live heads require a derivation for the
same source function, before any argument is chosen.
-/
namespace Noema.Ingest.ApplicationTransport
open LogicalRelation Application

/-- The compiler inventory and extracted IR are common. The kernel routes
and de Bruijn operands are checked against each side's actual live objects. -/
structure Side where
  pre : String
  slice : Snapshot
  live : Snapshot
  rows : List CallOccurrences.Row
  reports : List (List CallArguments.Application)
  submitted : ObjId
  arguments : List Value

def Side.check (s : Side) (ds : List IngestDecl) (compiler : CallOccurrences.Compiler)
    (name : String) (args : List Value) : Bool :=
  LiveLink.checkOccurrence s.slice s.live (objId s.pre name) [] args s.submitted [] s.arguments &&
  CallArguments.replay s.pre ds compiler s.live s.rows s.reports &&
  LiveLink.checkLowering s.pre ds s.slice s.live (objId s.pre name)

/-- No lookup in the candidate can supply a missing original member. -/
def check (ds : List IngestDecl) (compiler : CallOccurrences.Compiler) (name : String)
    (old new : Side) (xs ys : List Value) : Bool :=
  old.check ds compiler name xs && new.check ds compiler name ys

def Bound (s : Side) (ds : List IngestDecl) (compiler : CallOccurrences.Compiler)
    (name : String) (args : List Value) : Prop :=
  translate s.pre ds = .ok s.slice.entries ∧
  ds.length = s.rows.length ∧
  CallArguments.Paired (CallArguments.Verified s.pre ds compiler s.live)
    (ds.zip s.rows) s.reports ∧
  s.submitted = objId s.pre name ∧ s.arguments = args ∧
  LiveLink.check s.slice s.live (objId s.pre name) [] args = true ∧
  ∀ fuel, run s.slice.toProgram fuel (LiveLink.config s.submitted [] s.arguments) =
    run s.live.toProgram fuel (LiveLink.config (objId s.pre name) [] args)

variable {ds : List IngestDecl} {compiler : CallOccurrences.Compiler} {name : String}
  {old new : Side} {xs ys : List Value}

private theorem bound {s : Side} (ok : s.check ds compiler name xs = true) :
    Bound s ds compiler name xs := by
  simp only [Side.check, Bool.and_eq_true] at ok
  obtain ⟨⟨occurrence, uses⟩, lower⟩ := ok
  obtain ⟨_, n, pairs⟩ := CallArguments.replay_sound (live := s.live) (fun _ _ h => h) uses
  obtain ⟨key, _, args, context⟩ := LiveLink.occurrence occurrence
  exact ⟨(LiveLink.lowering lower).1, n, pairs, key.symm, args.symm, context,
    LiveLink.occurrence_eq occurrence⟩

/-- A single source argument at each position, including when the result
of a preceding application is itself a function. Environments need not be
byte-identical: both implementations must realize the chosen source value. -/
inductive SpinePair (P Q : Program) :
    {α : Type} → {a : Ty} → Code α a → α → List Value → List Value →
    {β : Type} → {b : Ty} → Code β b → β → Prop where
  | nil {α : Type} {a : Ty} {A : Code α a} {x : α} : SpinePair P Q A x [] [] A x
  | cons {α β γ F : Type} {a b c : Ty} {A : Code α a} {B : Code β b} {C : Code γ c}
      {act : F → α → β} {inj : Function.Injective act} {f : F} {x : α} {y : γ} {v w vs ws} :
      A.Rel P x v → A.Rel Q x w → SpinePair P Q B (act f x) vs ws C y →
      SpinePair P Q (.fn A B act inj) f (v :: vs) (w :: ws) C y

variable {α β : Type} {a b : Ty} {A : Code α a} {B : Code β b} {x : α} {y : β}

private theorem spines {P Q : Program} (pair : SpinePair P Q A x xs ys B y) :
    Spine P A x xs B y ∧ Spine Q A x ys B y := by
  induction pair with
  | nil => exact ⟨.nil, .nil⟩
  | cons hv hw _ ih => exact ⟨.cons hv ih.1, .cons hw ih.2⟩

/-- Derive the head itself. Agreement on an observed set of outputs cannot
supply the arrow case of this premise. -/
def Head (s : Side) (name : String) (A : Code α a) (x : α) : Prop :=
  A.Valid s.live.toProgram ∧ Deriv s.live.toProgram [] (.ref (objId s.pre name) []) A x

/-- The same live reference at the same representation cannot be certified
against a different function even when its sampled outputs coincide. -/
theorem Head.unique {s : Side} {z : α} (h : Head s name A x) (k : Head s name A z) : x = z := by
  obtain ⟨_, hv, rx⟩ := h.2.sound
  obtain ⟨w, hw, rz⟩ := k.2.sound
  have eq := Parallel.Res.value.inj (Parallel.Halts.unique hv hw)
  subst w
  exact Code.faithful h.1 rx rz

def Result (s : Side) (name : String) (args : List Value) (B : Code β b) (y : β) : Prop :=
  B.Valid s.live.toProgram ∧ ∃ w,
    Returns s.live.toProgram (LiveLink.config (objId s.pre name) [] args) w ∧
    B.Rel s.live.toProgram y w ∧ ∀ z, B.Rel s.live.toProgram z w → z = y

private theorem result {s : Side} (head : Head s name A x)
    (spine : Spine s.live.toProgram A x xs B y) : Result s name xs B y := by
  obtain ⟨_, eval, rel⟩ := head.2.sound
  obtain ⟨valid, w, applied, related⟩ := spine.sound head.1 rel
  exact ⟨valid, w, returns (run_inst eval applied), related, fun _ h => Code.faithful valid h related⟩

/-- Membership, lowering, all consumers' ordered uses and exact arguments
are checked on each snapshot. All fuel bounds and further application
obligations are retained even when the spine ends at a partial application. -/
theorem transport (ok : check ds compiler name old new xs ys = true)
    (left : Head old name A x) (right : Head new name A x)
    (pair : SpinePair old.live.toProgram new.live.toProgram A x xs ys B y) :
    Bound old ds compiler name xs ∧ Bound new ds compiler name ys ∧
    Result old name xs B y ∧ Result new name ys B y := by
  obtain ⟨l, r⟩ := Bool.and_eq_true_iff.mp ok
  obtain ⟨u, v⟩ := spines pair
  exact ⟨bound l, bound r, result left u, result right v⟩

/-- At an identically encoded literal leaf the two live calls agree under
every effect environment, even when their step counts differ. -/
theorem literal {enc : β → Lit} {typed : ∀ z, (enc z).ty = b} {inj : Function.Injective enc}
    (ok : check ds compiler name old new xs ys = true)
    (left : Head old name A x) (right : Head new name A x)
    (pair : SpinePair old.live.toProgram new.live.toProgram A x xs ys (.atom enc typed inj) y) :
    Rewrite.XObsEq old.live.toProgram new.live.toProgram
      (LiveLink.config (objId old.pre name) [] xs) (LiveLink.config (objId new.pre name) [] ys) := by
  obtain ⟨_, _, ⟨_, v, hv, rv, _⟩, ⟨_, w, hw, rw, _⟩⟩ := transport ok left right pair
  apply Rewrite.halts_xobsEq
    ((Parallel.halts_iff_run _ _ (.value v)).mpr hv.success)
    ((Parallel.halts_iff_run _ _ (.value w)).mpr hw.success)
  exact congrArg Value.observe (Eq.trans rv (Eq.symm rw))

end Noema.Ingest.ApplicationTransport
