import Noema.Ingest.LiveBytes
import Noema.Ingest.RecursiveCalls

/-!
# Applications of a linked, extracted helper (WG-7203)

Only pure calls are admitted. A returned function is observed by running it,
and can itself be supplied to a higher-order caller in the same program.
The source domain is unbounded. Limits on a wire request do not restrict it.
-/
namespace Noema.Ingest.Application
open Noema.Parallel LogicalRelation RecursiveCalls

variable {P : Program} {c : Config} {v : Value}

/-- At any fuel the only alternative to the specified value is exhaustion
with a continuation that still computes that value. -/
def Returns (P : Program) (c : Config) (v : Value) : Prop :=
  ∀ fuel, (run P fuel c).1 = .value v ∨
    ∃ rest, (run P fuel c).1 = .exhausted rest ∧ ∃ more, (run P more rest).1 = .value v

theorem returns (success : ∃ n, (run P n c).1 = .value v) : Returns P c v := by
  obtain ⟨n, hn⟩ := success
  intro fuel
  have combined : (run P (fuel + n) c).1 = .value v := by
    rw [Nat.add_comm, run_add]
    cases h : run P n c with
    | mk o count =>
      rw [h] at hn
      change o = _ at hn
      subst o
      rfl
  rw [run_add] at combined
  cases h : run P fuel c with
  | mk o count =>
    rw [h] at combined
    cases o with
    | exhausted rest => exact .inr ⟨rest, rfl, n, combined⟩
    | _ => exact .inl combined

theorem Returns.success (h : Returns P c v) : ∃ n, (run P n c).1 = .value v := by
  rcases h 0 with done | ⟨rest, exhausted, next⟩
  · exact ⟨0, done⟩
  · cases exhausted
    exact next

/-- This rule can be repeated at any returned arrow, including a function
inside a constructor. It uses the CEK application frame with the actual closure. -/
theorem apply_returned {α β F : Type} {a b : Ty} {A : Code α a} {B : Code β b}
    {act : F → α → β} {inj : Function.Injective act} {f : F} {x : α} {w : Value}
    (hf : (Code.fn A B act inj).Rel P f v) (hx : A.Rel P x w) :
    ∃ u, Returns P (.ret w [.appFun v]) u ∧ B.Rel P (act f x) u := by
  obtain ⟨u, hu, ru⟩ := hf.2 x w hx
  refine ⟨u, returns ((halts_iff_run P _ (.value u)).mp ?_), ru⟩
  rw [halts_iff_step]
  cases v <;> exact hu

variable {t : TypeId} {entry : DefId}

private theorem list_exact {α : Type} {a : Ty} {A : Code α a} {enc : α → Value}
    (ht : P.type? t = some (listDefinition t))
    (exactA : ∀ x w, A.Rel P x w ↔ w = enc x) :
    ∀ xs w, (Code.list t A).Rel P xs w ↔ w = listValue t enc xs := by
  intro xs w
  constructor
  · rintro ⟨typed, vs, rfl, hs⟩
    clear typed
    induction hs with
    | nil => rfl
    | cons h _ ih => simp only [listValue, id, (exactA _ _).mp h, ih]
  · rintro rfl
    have layout : ListLayout P t a :=
      ⟨_, ⟨"List.nil", []⟩, ⟨"List.cons", [.tvar 0, .adt t [.tvar 0]]⟩, ht, rfl, rfl, rfl, rfl, rfl⟩
    have hs : Forall2 (A.Rel P) xs (xs.map enc) := by
      induction xs with
      | nil => exact .nil
      | cons _ _ ih => exact .cons ((exactA _ _).mpr rfl) ih
    have eq : listValue t enc xs = listValue t id (xs.map enc) := by
      clear hs
      induction xs with
      | nil => rfl
      | cons _ _ ih => simp only [listValue, List.map_cons, id, ih]
    rw [eq]
    exact ⟨list_typed layout hs, _, rfl, hs⟩

abbrev row (t : TypeId) := listValue t natValue
abbrev matrix (t : TypeId) := listValue t (row t)
abbrev mapper (t : TypeId) := Code.arrow (.list t .nat) (.list t .nat)

/-- Observe the escaped result on arbitrary rows. Reuse that very value as
the callback of a second instantiation of the live polymorphic definition. -/
theorem nested (ht : P.type? t = some (listDefinition t))
    (hd : P.def? entry = some (mapDefinition t entry)) (n : Nat)
    (cb : Value) (hc : Code.adder.Rel P n cb) :
    ∃ f, Returns P (config entry [.int,.int] [cb]) f ∧
      (mapper t).Rel P (List.map (Nat.add n)) f ∧
      (∀ xs, Returns P (.ret (row t xs) [.appFun f]) (row t (xs.map (Nat.add n)))) ∧
      ∀ xss : List (List Nat), Returns P
        (config entry [.adt t [.int], .adt t [.int]] [f, matrix t xss])
        (matrix t (xss.map (List.map (Nat.add n)))) := by
  have rows := list_exact (A := .nat) (enc := natValue) ht (fun _ _ => Iff.rfl)
  have matrices := list_exact ht rows
  obtain ⟨head, runHead, relHead⟩ :=
    (map_reference .nat .nat Nat.add (by intro i j h; exact congrFun h 0) ht hd).sound
  obtain ⟨f, hf, rf⟩ := relHead.2 n cb hc
  refine ⟨f, returns (run_inst runHead ⟨f, hf, rfl⟩), rf, ?_, ?_⟩
  · intro xs
    obtain ⟨u, hu, ru⟩ := apply_returned rf ((rows xs _).mpr rfl)
    rwa [(rows _ _).mp ru] at hu
  · intro xss
    obtain ⟨g, hg, rg⟩ :=
      (map_reference (.list t .nat) (.list t .nat) id (fun _ _ h => h) ht hd).sound
    obtain ⟨h, hh, rh⟩ := rg.2 _ f rf
    obtain ⟨w, hw, rw⟩ := rh.2 xss _ ((matrices _ _).mpr rfl)
    rw [(matrices _ _).mp rw] at hw
    exact returns (run_inst hg ⟨h, hh, _, hw, rfl⟩)

/-- A concrete consumer of escaped functions separates any two captures.
One opaque token could not implement both, even if the sample lists were empty. -/
theorem distinguish (ht : P.type? t = some (listDefinition t))
    {n m : Nat} (hne : n ≠ m) {f g : Value}
    (hf : (mapper t).Rel P (List.map (Nat.add n)) f)
    (hg : (mapper t).Rel P (List.map (Nat.add m)) g) :
    Returns P (.ret (row t [0]) [.appFun f]) (row t [n]) ∧
    Returns P (.ret (row t [0]) [.appFun g]) (row t [m]) ∧ f ≠ g := by
  have rows := list_exact (A := .nat) (enc := natValue) ht (fun _ _ => Iff.rfl)
  have observe {i : Nat} {v : Value} (hv : (mapper t).Rel P (List.map (Nat.add i)) v) :
      Returns P (.ret (row t [0]) [.appFun v]) (row t [i]) := by
    obtain ⟨u, hu, ru⟩ := apply_returned hv ((rows [0] _).mpr rfl)
    rwa [(rows _ _).mp ru] at hu
  refine ⟨observe hf, observe hg, ?_⟩
  rintro rfl
  obtain ⟨i, hi⟩ := (observe hf).success
  obtain ⟨j, hj⟩ := (observe hg).success
  have eq := Res.value.inj ((halts_of_run _ i _ (.value _) hi).unique
    (halts_of_run _ j _ (.value _) hj))
  cases eq
  exact hne rfl

/-- A source closure with an actual lexical capture. -/
def addIR (n : Nat) : Datum :=
  .closure [("n", .nat n)] "x" (.prim "Nat.add" [.var "n", .var "x"])

/-- The callback domain is every captured natural and all its related
implementations in this program. No claim about arbitrary raw values. -/
def MapAgreement (pre : String) (ds : List IngestDecl) (slice live : Snapshot)
    (t : TypeId) (entry : DefId) (n : Nat) (ys : List Nat) : Prop :=
    t = objId pre "List" ∧ entry = objId pre "List.map" ∧ translate pre ds = .ok slice.entries ∧
    Invoke ds "List.map" [.nat,.nat] [addIR n, sequence Datum.nat ys]
      (sequence Datum.nat (ys.map (Nat.add n))) ∧
    (∃ cb, Code.adder.Rel live.toProgram n cb) ∧
    ∀ cb, Code.adder.Rel live.toProgram n cb →
      Returns live.toProgram (config entry [.int,.int] [cb, row t ys])
        (row t (ys.map (Nat.add n))) ∧
      ∃ f, Returns live.toProgram (config entry [.int,.int] [cb]) f ∧
        (mapper t).Rel live.toProgram (List.map (Nat.add n)) f ∧
        (∀ zs, Returns live.toProgram (.ret (row t zs) [.appFun f]) (row t (zs.map (Nat.add n)))) ∧
        ∀ zss : List (List Nat), Returns live.toProgram
          (config entry [.adt t [.int], .adt t [.int]] [f, matrix t zss])
          (matrix t (zss.map (List.map (Nat.add n))))

/-- The extracted declaration and both generic layouts come from the
authenticated slice at the actual keys produced by the lowering. -/
theorem linked_map {ds : List IngestDecl} {slice live : Snapshot}
    {pre root a b fn arg x xs : String}
    (lower : LiveLink.checkLowering pre ds slice slice root = true)
    (pins : LiveBytes.Pins live slice.entries)
    (shape : ds.find? (·.name == "List.map") = some (mapDecl "List.map" a b fn arg x xs))
    (fresh : fn ≠ xs ∧ fn ≠ x ∧ fn ≠ arg ∧ x ≠ xs)
    (typeKey : t = objId pre "List") (helperKey : entry = objId pre "List.map")
    (layout : slice.get? t = some (.type (listDefinition t)))
    (helper : slice.get? entry = some (.defn (mapDefinition t entry)))
    (n : Nat) (ys : List Nat) : MapAgreement pre ds slice live t entry n ys := by
  have ht : live.toProgram.type? t = some (listDefinition t) := by
    simp [Snapshot.toProgram, pins.lookup layout]
  have hd : live.toProgram.def? entry = some (mapDefinition t entry) := by
    simp [Snapshot.toProgram, pins.lookup helper]
  refine ⟨typeKey, helperKey, (LiveLink.lowering lower).1, ?_, adder_total _ n, fun cb hc =>
    ⟨returns (((map_add_run ht hd n ys).2 cb hc).1), nested ht hd n cb hc⟩⟩
  exact map_eval Datum.nat Datum.nat (Nat.add n) shape fresh
    (fun _ => .add (.var rfl) (.var rfl)) ys .nat .nat

end Noema.Ingest.Application
