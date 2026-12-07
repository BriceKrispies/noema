import Noema.Txn.Pipeline
/-!
# Three-way semantic merge

Branch heads `ours` (`a`) and `theirs` (`b`) are merged against their common
ancestor `o` object by object (`mergeOne`):

* unchanged on both sides → keep; changed on one side → take that side;
  changed identically on both → take it; changed differently → **conflict**.

Conflicts are classified (`ConflictClass`): type, state machine, constraint
(proposition / resource), effect signature, authority (host operations
referenced differ), definition, removal, annotation, protected behaviour
(the object is, or is reached by, a contract or invariant of the ancestor),
dependency (an object changed on one side reaches, in the merged dependency
graph, an object changed on the other side), contract dropped (a contract or
invariant removed on one side while the other side changed something it
depends on).

Dependency conflicts are *mechanically resolvable*: they are resolved when the
merged snapshot validates and every obligation re-verifies (none disproven,
contracts accepted by the policy); otherwise they are unresolved.  Same-id
conflicts and dropped contracts are never resolved automatically.

A successful merge produces a `Txn` on the target branch with the source head
as second parent, whose operations turn the target head into the merged
snapshot (`merge_txn_snapshot`); it goes through the ordinary commit pipeline.
-/
namespace Noema
namespace Merge

open Txn Store

/-! ## Object-level merge -/

/-- `none` = conflict; `some v` = the merged value (`none` inside = absent). -/
def mergeOne (o a b : Option SemObject) : Option (Option SemObject) :=
  if a = o then some b else if b = o then some a else if a = b then some a else none

theorem mergeOne_comm (o a b : Option SemObject) : mergeOne o a b = mergeOne o b a := by
  unfold mergeOne
  by_cases ha : a = o <;> by_cases hb : b = o <;> by_cases hab : a = b <;> simp_all <;>
    exact fun h => hab h.symm

theorem mergeOne_eq_none {o a b : Option SemObject} : mergeOne o a b = none ↔ a ≠ o ∧ b ≠ o ∧ a ≠ b := by
  unfold mergeOne
  by_cases ha : a = o <;> by_cases hb : b = o <;> by_cases hab : a = b <;> simp_all

def mergeKeys (o a b : Snapshot) : List ObjId := (o.keys ++ a.keys ++ b.keys).eraseDups

theorem mem_mergeKeys {o a b : Snapshot} {k : ObjId} :
    k ∈ mergeKeys o a b ↔ k ∈ o.keys ∨ k ∈ a.keys ∨ k ∈ b.keys := by
  simp [mergeKeys, List.mem_eraseDups]

def mergedVal (o a b : Snapshot) (k : ObjId) : Option SemObject :=
  match mergeOne (o.get? k) (a.get? k) (b.get? k) with
  | some v => v
  | none => o.get? k

/-- The merged snapshot (conflicting identities keep the ancestor's object;
a merge with conflicts is rejected anyway). -/
def mergeSnap (o a b : Snapshot) : Snapshot := buildSnap (mergedVal o a b) (mergeKeys o a b)

theorem mergeSnap_wf (o a b : Snapshot) : (mergeSnap o a b).WF := buildSnap_wf _ _

theorem mergeSnap_get (o a b : Snapshot) (k : ObjId) : (mergeSnap o a b).get? k = mergedVal o a b k := by
  unfold mergeSnap
  rw [buildSnap_get]
  split
  · rfl
  · next hk =>
    rw [mem_mergeKeys] at hk
    have ho := Snapshot.get?_eq_none_of_not_mem (fun h => hk (.inl h))
    have ha := Snapshot.get?_eq_none_of_not_mem (fun h => hk (.inr (.inl h)))
    have hb := Snapshot.get?_eq_none_of_not_mem (fun h => hk (.inr (.inr h)))
    simp [mergedVal, ho, ha, hb, mergeOne]

theorem mergedVal_comm (o a b : Snapshot) (k : ObjId) : mergedVal o a b k = mergedVal o b a k := by
  simp only [mergedVal, mergeOne_comm (o.get? k) (a.get? k) (b.get? k)]

/-- The snapshot-level merge is symmetric. -/
theorem mergeSnap_comm (o a b : Snapshot) : mergeSnap o a b = mergeSnap o b a :=
  Snapshot.ext_get (mergeSnap_wf _ _ _) (mergeSnap_wf _ _ _) fun k => by
    rw [mergeSnap_get, mergeSnap_get, mergedVal_comm]

/-- Merging with an unchanged side yields the changed side. -/
theorem mergeSnap_identity (o a : Snapshot) (ha : a.WF) : mergeSnap o a o = a :=
  Snapshot.ext_get (mergeSnap_wf _ _ _) ha fun k => by
    rw [mergeSnap_get]
    simp only [mergedVal, mergeOne]
    by_cases h : a.get? k = o.get? k
    · simp [h]
    · simp [h]

theorem mergeSnap_identity_left (o b : Snapshot) (hb : b.WF) : mergeSnap o o b = b := by
  rw [mergeSnap_comm]; exact mergeSnap_identity o b hb

/-! ## Conflicts -/

inductive ConflictClass where
  | typeChange
  | stateChange
  | constraintChange
  | effectSignature
  | authority
  | definition
  | removal
  | annotation
  | protectedBehaviour
  | dependency
  | contractDropped
  deriving Repr, DecidableEq, Inhabited

structure Conflict where
  id : ObjId
  cls : ConflictClass
  /-- For dependency / dropped-contract conflicts: the identity changed on the other side. -/
  other : Option ObjId := none
  deriving Repr, DecidableEq, Inhabited

def kindClass : SemObject → ConflictClass
  | .type _ => .typeChange
  | .machine _ => .stateChange
  | .prop _ => .constraintChange
  | .resource _ => .constraintChange
  | .effect _ => .effectSignature
  | .defn _ => .definition
  | .evidence _ => .annotation
  | .note _ _ => .annotation
  | .foreign _ | .mir _ _ | .spirv _ | .tool _ | .primitive _ | .cmdschema _ | .value _ | .source _ | .census _ =>
    .definition

def hostRefs (x : SemObject) : List EffId := (x.deps.filter Authority.isHostOp).eraseDups

/-- Class of a same-identity conflict at `k`. -/
def rawClass (o a b : Snapshot) (k : ObjId) : ConflictClass :=
  if (o.affected [k]).any (fun p => (guardedIds o).contains p) then .protectedBehaviour
  else
    match a.get? k, b.get? k with
    | some x, some y => if hostRefs x = hostRefs y then kindClass x else .authority
    | _, _ => .removal

/-- Identities changed differently on both sides. -/
def rawIds (o a b : Snapshot) : List ObjId :=
  (mergeKeys o a b).filter fun k => (mergeOne (o.get? k) (a.get? k) (b.get? k)).isNone

def rawConflicts (o a b : Snapshot) : List Conflict :=
  (rawIds o a b).map fun k => { id := k, cls := rawClass o a b k }

def depConflicts (o a b m : Snapshot) : List Conflict :=
  (changedIds o a).flatMap fun x =>
    ((changedIds o b).filter fun y =>
        x != y && ((m.closure [x]).contains y || (m.closure [y]).contains x)).map
      fun y => { id := x, cls := .dependency, other := some y }

/-- Contracts/invariants of `o` removed on `side` (and untouched on `other`)
while `other` changed something they depend on. -/
def droppedOne (o side other : Snapshot) : List Conflict :=
  (guardedIds o).filterMap fun p =>
    if (side.get? p).isNone && decide (other.get? p = o.get? p) then
      match (changedIds o other).find? (fun y => y != p && (o.closure [p]).contains y) with
      | some y => some { id := p, cls := .contractDropped, other := some y }
      | none => none
    else none

def droppedConflicts (o a b : Snapshot) : List Conflict := droppedOne o a b ++ droppedOne o b a

structure MergeReport where
  ancestor : RevId
  base : Snapshot
  ours : Snapshot
  theirs : Snapshot
  merged : Snapshot
  raw : List Conflict
  dependency : List Conflict
  dropped : List Conflict
  /-- Mechanically resolved (dependency conflicts whose merged snapshot validates and re-verifies). -/
  resolved : List Conflict
  unresolved : List Conflict
  deriving Repr

inductive MergeError where
  | missing (msg : String)
  | conflicts (r : MergeReport)
  deriving Repr

/-- The merge commit transaction on `target` (base = target head, second parent = source head). -/
def mergeTxnOf (ht hs : RevId) (o a b : Snapshot) (target author role : String) (time : Nat) : Txn :=
  let m := mergeSnap o a b
  { branch := target, base := ht, extraParents := [hs], ops := diffOps a m, author, role, time,
    message := "merge",
    authorizedChanges := changedIds a m,
    protectedContracts := (guardedIds a ++ guardedIds b).eraseDups.filter fun p => (m.get? p).isSome }

/-- Merged snapshot validates and every obligation re-verifies. -/
def resolvable (V : Verifier) (P : CommitPolicy) (a : Snapshot) (t : Txn) : Bool :=
  (preview V a t).problems.isEmpty &&
    (preview V a t).verified.all fun v => v.status != .disproven && (v.ob.kind != .contract || P.contractOk v.status)

def mergeReport (V : Verifier) (P : CommitPolicy) (ht hs anc : RevId) (o a b : Snapshot)
    (target author role : String) (time : Nat) : MergeReport :=
  let m := mergeSnap o a b
  let dep := depConflicts o a b m
  let ok := resolvable V P a (mergeTxnOf ht hs o a b target author role time)
  { ancestor := anc, base := o, ours := a, theirs := b, merged := m,
    raw := rawConflicts o a b, dependency := dep, dropped := droppedConflicts o a b,
    resolved := if ok then dep else [],
    unresolved := rawConflicts o a b ++ droppedConflicts o a b ++ (if ok then [] else dep) }

/-- Merge branch `source` into branch `target`. -/
def mergeTxn (V : Verifier) (P : CommitPolicy) (s : Store) (target source author role : String) (time : Nat) :
    Except MergeError (MergeReport × Txn) :=
  match s.head target, s.head source with
  | some ht, some hs =>
    match s.commonAncestor ht hs with
    | none => .error (.missing "no common ancestor")
    | some anc =>
      match s.getRev ht, s.getRev hs, s.getRev anc with
      | some rt, some rs, some ra =>
        if (mergeReport V P ht hs anc ra.snapshot rt.snapshot rs.snapshot target author role time).unresolved.isEmpty
        then .ok (mergeReport V P ht hs anc ra.snapshot rt.snapshot rs.snapshot target author role time,
                  mergeTxnOf ht hs ra.snapshot rt.snapshot rs.snapshot target author role time)
        else .error (.conflicts (mergeReport V P ht hs anc ra.snapshot rt.snapshot rs.snapshot target author role time))
      | _, _, _ => .error (.missing "revision")
  | _, _ => .error (.missing "branch")

/-! ## Merge theorems -/

section
variable {V : Verifier} {P : CommitPolicy} {s : Store} {target source author role : String} {time : Nat}
  {rep : MergeReport} {t : Txn}

theorem mergeTxn_ok (h : mergeTxn V P s target source author role time = .ok (rep, t)) :
    ∃ ht hs anc rt rs ra, s.head target = some ht ∧ s.head source = some hs ∧
      s.commonAncestor ht hs = some anc ∧ s.getRev ht = some rt ∧ s.getRev hs = some rs ∧
      s.getRev anc = some ra ∧
      rep = mergeReport V P ht hs anc ra.snapshot rt.snapshot rs.snapshot target author role time ∧
      t = mergeTxnOf ht hs ra.snapshot rt.snapshot rs.snapshot target author role time ∧
      rep.unresolved = [] := by
  unfold mergeTxn at h
  split at h
  · next ht hs h1 h2 =>
    split at h
    · simp at h
    · next anc hanc =>
      split at h
      · next rt rs ra h3 h4 h5 =>
        split at h
        · next hu =>
          simp only [Except.ok.injEq, Prod.mk.injEq] at h
          obtain ⟨hr, htx⟩ := h
          subst hr; subst htx
          exact ⟨ht, hs, anc, rt, rs, ra, h1, h2, hanc, h3, h4, h5, rfl, rfl, List.isEmpty_iff.1 hu⟩
        · simp at h
      · simp at h
  · simp at h

theorem mergeReport_fields (ht hs anc : RevId) (o a b : Snapshot) :
    (mergeReport V P ht hs anc o a b target author role time).base = o ∧
    (mergeReport V P ht hs anc o a b target author role time).ours = a ∧
    (mergeReport V P ht hs anc o a b target author role time).theirs = b ∧
    (mergeReport V P ht hs anc o a b target author role time).merged = mergeSnap o a b := ⟨rfl, rfl, rfl, rfl⟩

theorem mem_rawIds {o a b : Snapshot} {k : ObjId} (hoa : o.get? k ≠ a.get? k) (hob : o.get? k ≠ b.get? k)
    (hab : a.get? k ≠ b.get? k) : k ∈ rawIds o a b := by
  unfold rawIds
  rw [List.mem_filter, mem_mergeKeys]
  refine ⟨?_, by simp [mergeOne_eq_none.2 ⟨Ne.symm hoa, Ne.symm hob, hab⟩]⟩
  cases ha : a.get? k with
  | some x => exact .inr (.inl (Snapshot.mem_keys_of_get? ha))
  | none =>
    cases hb : b.get? k with
    | some y => exact .inr (.inr (Snapshot.mem_keys_of_get? hb))
    | none => rw [ha, hb] at hab; exact absurd rfl hab

/-- **Conflict soundness**: an identity changed differently on both sides is
always reported as an unresolved conflict. -/
theorem merge_conflict_sound (ht hs anc : RevId) (o a b : Snapshot) {k : ObjId}
    (hoa : o.get? k ≠ a.get? k) (hob : o.get? k ≠ b.get? k) (hab : a.get? k ≠ b.get? k) :
    ∃ c ∈ (mergeReport V P ht hs anc o a b target author role time).unresolved, c.id = k := by
  refine ⟨{ id := k, cls := rawClass o a b k }, ?_, rfl⟩
  simp only [mergeReport, List.mem_append]
  exact .inl (.inl (List.mem_map.2 ⟨k, mem_rawIds hoa hob hab, rfl⟩))

/-- Never silently resolved: an accepted merge has no identity changed
differently on both sides. -/
theorem merge_no_silent_resolution (h : mergeTxn V P s target source author role time = .ok (rep, t))
    (k : ObjId) : ¬ (rep.base.get? k ≠ rep.ours.get? k ∧ rep.base.get? k ≠ rep.theirs.get? k ∧
      rep.ours.get? k ≠ rep.theirs.get? k) := by
  obtain ⟨ht, hs, anc, rt, rs, ra, _, _, _, _, _, _, hr, _, hu⟩ := mergeTxn_ok h
  intro ⟨h1, h2, h3⟩
  subst hr
  obtain ⟨c, hc, _⟩ := merge_conflict_sound (V := V) (P := P) (target := target) (author := author)
    (role := role) (time := time) ht hs anc ra.snapshot rt.snapshot rs.snapshot h1 h2 h3
  rw [hu] at hc; simp at hc

theorem merge_report_merged (h : mergeTxn V P s target source author role time = .ok (rep, t)) :
    rep.merged = mergeSnap rep.base rep.ours rep.theirs := by
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, hr, _, _⟩ := mergeTxn_ok h
  subst hr; rfl

/-- The report's snapshots are the snapshots of the target head, the source
head and their common ancestor. -/
theorem merge_report_heads (h : mergeTxn V P s target source author role time = .ok (rep, t)) :
    ∃ ht hs, s.head target = some ht ∧ s.head source = some hs ∧ t.base = ht ∧ t.extraParents = [hs] ∧
      (∃ rt, s.getRev ht = some rt ∧ rt.snapshot = rep.ours) ∧
      (∃ rs, s.getRev hs = some rs ∧ rs.snapshot = rep.theirs) ∧
      (∃ ra, s.getRev rep.ancestor = some ra ∧ ra.snapshot = rep.base ∧
        s.commonAncestor ht hs = some rep.ancestor) := by
  obtain ⟨ht, hs, anc, rt, rs, ra, h1, h2, h3, h4, h5, h6, hr, htx, _⟩ := mergeTxn_ok h
  subst hr; subst htx
  exact ⟨ht, hs, h1, h2, rfl, rfl, ⟨rt, h4, rfl⟩, ⟨rs, h5, rfl⟩, ⟨ra, h6, rfl, h3⟩⟩

/-- **Propositions are kept**: a proposition present in both heads is present
(as a proposition) in the merge result. -/
theorem merge_keeps_props (h : mergeTxn V P s target source author role time = .ok (rep, t)) {k : ObjId}
    {pa pb : PropDecl} (ha : rep.ours.get? k = some (.prop pa)) (hb : rep.theirs.get? k = some (.prop pb)) :
    ∃ p, rep.merged.get? k = some (.prop p) := by
  have hnc := merge_no_silent_resolution h k
  rw [merge_report_merged h, mergeSnap_get]
  simp only [mergedVal, mergeOne]
  rw [ha, hb]
  by_cases h1 : some (SemObject.prop pa) = rep.base.get? k
  · simp [h1]
  · by_cases h2 : some (SemObject.prop pb) = rep.base.get? k
    · simp [h1, h2]
    · by_cases h3 : pa = pb
      · subst h3; simp [h1]
      · exfalso; apply hnc
        rw [ha, hb]
        exact ⟨Ne.symm h1, Ne.symm h2, by simpa using h3⟩

/-- **Identity**: if the source head is unchanged from the ancestor, the merge
result is the target head; symmetrically for an unchanged target. -/
theorem merge_identity (hv : s.Valid) (h : mergeTxn V P s target source author role time = .ok (rep, t)) :
    (rep.theirs = rep.base → rep.merged = rep.ours) ∧ (rep.ours = rep.base → rep.merged = rep.theirs) := by
  obtain ⟨_, _, _, _, _, _, ⟨rt, hrt, hot⟩, ⟨rs, hrs, hth⟩, _⟩ := merge_report_heads h
  rw [merge_report_merged h]
  constructor
  · intro he; rw [he]; exact mergeSnap_identity _ _ (hot ▸ hv.wf _ _ hrt)
  · intro he; rw [he]; exact mergeSnap_identity_left _ _ (hth ▸ hv.wf _ _ hrs)

/-- **Commutativity**: merging `A` into `B` and `B` into `A` produce the same
snapshot.  This holds for any two sides (no disjointness assumption needed),
in particular for sides that change disjoint identity sets. -/
theorem merge_comm_independent {A B : String} {rep₁ rep₂ : MergeReport} {t₁ t₂ : Txn}
    (h₁ : mergeTxn V P s A B author role time = .ok (rep₁, t₁))
    (h₂ : mergeTxn V P s B A author role time = .ok (rep₂, t₂)) : rep₁.merged = rep₂.merged := by
  obtain ⟨ha, hb, anc, ra, rb, rc, h1, h2, h3, h4, h5, h6, hr, _, _⟩ := mergeTxn_ok h₁
  obtain ⟨hb', ha', anc', rb', ra', rc', h1', h2', h3', h4', h5', h6', hr', _, _⟩ := mergeTxn_ok h₂
  rw [h1] at h2'; cases h2'
  rw [h2] at h1'; cases h1'
  rw [commonAncestor_comm, h3] at h3'; cases h3'
  rw [h4] at h5'; cases h5'
  rw [h5] at h4'; cases h4'
  rw [h6] at h6'; cases h6'
  subst hr; subst hr'
  exact mergeSnap_comm _ _ _

/-- The merge transaction's operations turn the target head into exactly the
merged snapshot. -/
theorem merge_txn_snapshot (hv : s.Valid) (h : mergeTxn V P s target source author role time = .ok (rep, t)) :
    ∃ rt, s.getRev t.base = some rt ∧ rt.snapshot = rep.ours ∧ applyOps rt.snapshot t.ops = rep.merged := by
  obtain ⟨ht, hs, anc, rt, rs, ra, _, _, _, h4, _, _, hr, htx, _⟩ := mergeTxn_ok h
  subst hr; subst htx
  refine ⟨rt, h4, rfl, ?_⟩
  exact applyOps_diffOps (hv.wf _ _ h4) (mergeSnap_wf _ _ _)

/-- An accepted merge commit records the merged snapshot, with the target and
source heads as parents. -/
theorem merge_commit (hv : s.Valid) (h : mergeTxn V P s target source author role time = .ok (rep, t))
    {s' : Store} {id : RevId} (hc : commit V P s t = .ok (s', id)) :
    ∃ r ht hs, s'.getRev id = some r ∧ r.snapshot = rep.merged ∧ s.head target = some ht ∧
      s.head source = some hs ∧ r.parents = [ht, hs] := by
  obtain ⟨rt, hrt, _, happ⟩ := merge_txn_snapshot hv h
  obtain ⟨br, r, hbr, hr, hs', _, _, hp⟩ := snapshot_reconstruct hc
  obtain ⟨ht, hs, h1, h2, hb, he, _, ⟨rs, hrs, _⟩, _⟩ := merge_report_heads h
  rw [hrt] at hbr; cases hbr
  refine ⟨r, ht, hs, hr, ?_, h1, h2, ?_⟩
  · rw [hs']; exact happ
  · rw [hp, hb, he]
    simp [getRev_lt hrs]

end

end Merge
end Noema
