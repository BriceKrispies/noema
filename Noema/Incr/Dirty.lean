import Noema.Incr.Index
import Noema.Graph.Deps
import Std.Data.HashSet
/-!
# Dirty set of a refresh: which objects may have changed meaning

A cached derivation of `x` made from an older snapshot `O` can be reused on the
current snapshot `s` when nothing `x` depends on has changed.  Comparing the
dependency closures of `x` in both snapshots costs time quadratic in the length
of a dependency chain (and worse), so the refresh decides reuse for *all* objects
at once:

* an identity is **dirty** if its object differs between `O` and `s`, or if it
  depends (directly or transitively, through cycles too) on a dirty identity;
* `dirtyOf` computes the dirty set by a worklist over the reverse dependency
  index of `s`, in time linear in the number of objects and references.

`dirtyOf` is not trusted.  Its result is checked by `certOk`, which tests the two
facts the proofs use and nothing else:

1. every identity of the snapshot's universe that is not in the set has the same
   object in `O` and in `s`;
2. the set is closed under reverse dependency: if `b` is in the set and `a`
   depends on `b`, then `a` is in the set.

`certOk_sound` proves that a passing certificate implies both facts.  If the
certificate fails (it never does for the worklist unless the fuel is exhausted),
the refresh reuses nothing.  Correctness therefore never depends on the
worklist, only on the checker.
-/
namespace Noema.Incr

open Std

/-- Reverse dependency index of `s`: for each identity, the objects whose declared
dependencies mention it (every entry of the list is considered, shadowed ones too:
a superset of edges only makes the dirty set larger). -/
def revIndex (s : Snapshot) : HashMap ObjId (List ObjId) :=
  s.entries.foldl
    (fun m p => p.2.deps.foldl (fun m y => m.insert y (p.1 :: m.getD y [])) m) ∅

/-- Worklist propagation: pop a dirty identity and mark its dependents dirty.  `fuel`
bounds the number of pops; it is the size of the universe, which is never exhausted
(each pop is a distinct identity of the universe). -/
def propagate (rev : HashMap ObjId (List ObjId)) : Nat → List ObjId → HashSet ObjId → HashSet ObjId
  | 0, _, D => D
  | _, [], D => D
  | n + 1, y :: rest, D =>
    let r := (rev.getD y []).foldl
      (fun (r : HashSet ObjId × List ObjId) a =>
        if r.1.contains a then r else (r.1.insert a, a :: r.2)) (D, rest)
    propagate rev n r.2 r.1

/-- The identities of `s` whose object differs between the old snapshot (indexed by
`iO`) and `s` (indexed by `iS`), and everything that depends on one of them. -/
def dirtyOf (iO iS : SnapIndex) (s : Snapshot) : HashSet ObjId :=
  let univ := s.universe
  let seeds := univ.filter fun x => !(decide (iO[x]? = iS[x]?))
  let D0 : HashSet ObjId := seeds.foldl (fun D x => D.insert x) ∅
  propagate (revIndex s) (univ.length + 1) D0.toList D0

/-- The certificate check: see the module documentation. -/
def certOk (iO iS : SnapIndex) (s : Snapshot) (D : HashSet ObjId) : Bool :=
  s.universe.all (fun x => D.contains x || decide (iO[x]? = iS[x]?)) &&
  s.entries.all (fun p => p.2.deps.all fun y => !D.contains y || D.contains p.1)

/-- A passing certificate gives both facts: identities outside `D` are unchanged, and
`D` is closed under reverse dependency. -/
theorem certOk_sound {O s : Snapshot} {D : HashSet ObjId}
    (h : certOk (SnapIndex.of O) (SnapIndex.of s) s D = true) :
    (∀ y ∈ s.universe, D.contains y = false → O.get? y = s.get? y) ∧
    (∀ a b, b ∈ s.depsOf a → D.contains b = true → D.contains a = true) := by
  simp only [certOk, Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true, decide_eq_true_eq,
    SnapIndex.get?_of, Bool.not_eq_true'] at h
  obtain ⟨h1, h2⟩ := h
  refine ⟨fun y hy hD => ?_, fun a b hb hD => ?_⟩
  · rcases h1 y hy with h | h
    · rw [hD] at h; exact absurd h (by simp)
    · exact h
  · unfold Snapshot.depsOf at hb
    cases hg : s.get? a with
    | none => simp [hg] at hb
    | some o =>
      rw [hg] at hb
      have hmem : (a, o) ∈ s.entries := mem_of_lookup_eq_some hg
      have := h2 (a, o) hmem b hb
      rcases this with h | h
      · rw [hD] at h; exact absurd h (by simp)
      · exact h

/-- The reuse decision of a refresh: `none` means nothing is reused, `some D` that an
identity outside `D` is.  The certificate is checked here. -/
def reuseDirty (O s : Snapshot) (iS : SnapIndex) : Option (HashSet ObjId) :=
  let iO := SnapIndex.of O
  let D := dirtyOf iO iS s
  if certOk iO iS s D then some D else none

/-- Is identity `x` reusable under the decision `r`? -/
def reusable (r : Option (HashSet ObjId)) (x : ObjId) : Bool :=
  match r with
  | some D => !D.contains x
  | none => false

end Noema.Incr
