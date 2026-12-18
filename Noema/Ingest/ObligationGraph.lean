import Noema.Ingest.FormalCoverage

/-!
# Multiple obligations on a live object (WG-7156)

An obligation key identifies one role. Its object ID identifies the value
that the role is about. Explicit edges connect obligation keys. Every object
reference, including a writer input, additionally requires *all* roles on
that object. A reference with no roles is an error.

The expected rows and their source interpretations come from the verifier.
This module does not establish correspondence with any external enumerator.
-/
namespace Noema.Ingest.FormalCoverage.Graph

structure Binding where
  objectId : ObjId
  subject : Subject
  edges : List String

abbrev Rows := List (String × Binding)

structure Table where
  pins : Pins
  snapshot : Snapshot
  files : OMap SourceDecl
  rows : Rows

/-- Restore the original object-level context for the semantics of each
individual role. The closure checker uses the distinct obligation keys. -/
def Table.reference (t : Table) : Reference :=
  ⟨t.pins, t.snapshot, t.files, t.rows.map fun e => (e.2.objectId, e.2.subject)⟩

private abbrev Index := OMap (List String)

private def keys (m : Index) (id : ObjId) := (m.get? id).getD []

private def add (m : Index) (e : String × Binding) : Index :=
  m.insert e.2.objectId (e.1 :: keys m e.2.objectId)

private theorem add_keys (m : Index) (e : String × Binding) (d : ObjId) (k : String) :
    k ∈ keys (add m e) d ↔ (k = e.1 ∧ e.2.objectId = d) ∨ k ∈ keys m d := by
  unfold add keys
  by_cases h : d = e.2.objectId
  · subst d
    simp only [OMap.get?_eq_lookup, OMap.toList_insert, lookup_insertL_self]
    simp
  · rw [OMap.get?_eq_lookup, OMap.toList_insert, lookup_insertL_ne _ h]
    simp [OMap.get?_eq_lookup, Ne.symm h]

private theorem build_keys (rows : Rows) (m : Index) (d : ObjId) (k : String) :
    k ∈ keys (rows.foldl add m) d ↔
      (∃ b, (k, b) ∈ rows ∧ b.objectId = d) ∨ k ∈ keys m d := by
  induction rows generalizing m with
  | nil => simp
  | cons e rest ih =>
    obtain ⟨id, head⟩ := e
    rw [List.foldl_cons, ih, add_keys]
    simp only [List.mem_cons, Prod.mk.injEq]
    constructor
    · rintro (⟨b, mem, eq⟩ | ⟨eq, same⟩ | old)
      · exact .inl ⟨b, .inr mem, eq⟩
      · exact .inl ⟨head, .inl ⟨eq, rfl⟩, same⟩
      · exact .inr old
    · rintro (⟨b, (⟨eq, rfl⟩ | mem), same⟩ | old)
      · exact .inr (.inl ⟨eq, same⟩)
      · exact .inl ⟨b, mem, same⟩
      · exact .inr (.inr old)

private def Table.index (t : Table) : Index := t.rows.foldl add OMap.empty

private theorem key_iff {t : Table} {d : ObjId} {k : String} :
    k ∈ keys t.index d ↔ ∃ b, (k, b) ∈ t.rows ∧ b.objectId = d := by
  rw [Table.index, build_keys]
  simp [keys, OMap.get?_eq_lookup]

private def objects (s : Snapshot) (b : Binding) : List ObjId :=
  b.subject.deps ++ ((s.get? b.objectId).map SemObject.deps).getD []

private def bound (s : Snapshot) (m : Index) (b : Binding) : Bool :=
  (s.get? b.objectId).isSome && decide b.subject.deps.Nodup &&
    (objects s b).all fun d => !(keys m d).isEmpty

private def obligation (s : Snapshot) (m : Index) (b : Binding) : Obligation :=
  let inferred := (objects s b).flatMap (keys m)
  let extra := inferred.eraseDups.filter fun k => !b.edges.contains k
  ⟨b.subject.owner, b.subject.role.kind, b.subject.statement, b.objectId, b.edges ++ extra⟩

def Table.inventory (t : Table) : Inventory :=
  let m := t.index
  t.rows.map fun e => (e.1, obligation t.snapshot m e.2)

/-- Each proof is bound to its obligation, including when two claims name
the same object. A proof at another key cannot be replayed. -/
structure Witness (t : Table) where
  key : String
  present : ∃ b, (key, b) ∈ t.rows
  checked : ∀ b, (key, b) ∈ t.rows → Accurate t.reference b.objectId b.subject

def replay (t : Table) : Checker (Witness t)
    (fun _ _ k _ => ∀ b, (k, b) ∈ t.rows → Accurate t.reference b.objectId b.subject) where
  replay := fun _ _ k _ _ w => decide (k = w.key)
  sound := by
    intro _ _ k _ _ w _ same
    exact (of_decide_eq_true same : k = w.key).symm ▸ w.checked

def batch (t : Table) (certs : Certificates (Witness t)) : String → Bool :=
  let m := t.index
  let valid := t.rows.all (fun e => bound t.snapshot m e.2)
  let result := checkBatch (replay t) t.pins t.snapshot t.inventory certs
  fun path => valid && result.verdict path

def score (t : Table) (path : String) (certs : Certificates (Witness t)) : Bool :=
  batch t certs path

private theorem in_inventory {t : Table} {k : String} {b : Binding} (mem : (k, b) ∈ t.rows) :
    (k, obligation t.snapshot t.index b) ∈ t.inventory :=
  List.mem_map.mpr ⟨(k, b), mem, rfl⟩

/-- A live dependency has at least one binding. All its bindings belong to
the required closure, independently of the explicit obligation edges. -/
def ObjectRequired (t : Table) (path : String) (d : ObjId) : Prop :=
  (∃ k b, (k, b) ∈ t.rows ∧ b.objectId = d) ∧
  ∀ k b, (k, b) ∈ t.rows → b.objectId = d → Required t.inventory path k

structure Covered (t : Table) (path : String) (certs : Certificates (Witness t))
    (k : String) : Prop where
  present : ∃ b, (k, b) ∈ t.rows
  verified : ∃ c, Verified (replay t) t.pins t.snapshot t.inventory certs k c
  accurate : ∀ b, (k, b) ∈ t.rows → Accurate t.reference b.objectId b.subject
  explicitEdges : ∀ b, (k, b) ∈ t.rows → ∀ v ∈ b.edges, Required t.inventory path v
  objectEdges : ∀ b, (k, b) ∈ t.rows → ∀ obj, t.snapshot.get? b.objectId = some obj →
    ∀ d ∈ b.subject.deps ++ obj.deps, ObjectRequired t path d

/-- A passing score checks all mandatory file roots, every explicit edge
and every role on every referenced live object, including through cycles. -/
theorem score_sound {t : Table} {path : String} {certs : Certificates (Witness t)}
    (ok : score t path certs = true) :
    t.pins.present = true ∧ t.pins.snapshotRoot = (Hash.snapshotId t.snapshot).hex ∧
    SortedL t.inventory ∧ SortedL certs ∧
    (∃ e ∈ t.inventory, e.2.owner = path ∧ e.2.kind = .reconstruction) ∧
    (∃ e ∈ t.inventory, e.2.owner = path ∧ (e.2.kind = .semantics ∨ e.2.kind = .allInputs)) ∧
    ∀ k, Required t.inventory path k → Covered t path certs k := by
  change (t.rows.all (fun e => bound t.snapshot t.index e.2) &&
    formalFile (replay t) t.pins t.snapshot t.inventory path certs) = true at ok
  simp only [bound, Bool.and_eq_true, List.all_eq_true] at ok
  obtain ⟨valid, accepted⟩ := ok
  obtain ⟨pins, root, ordered, unique, write, meaning, proofs⟩ := formalFile_sound accepted
  refine ⟨pins, root, ordered, unique, write, meaning, ?_⟩
  intro k needed
  obtain ⟨c, checked⟩ := proofs k needed
  obtain ⟨⟨key, row⟩, membership, eq⟩ := List.mem_map.mp checked.identified
  have same : key = k := congrArg Prod.fst eq
  subst key
  refine ⟨⟨row, membership⟩, ⟨c, checked⟩, checked.proven, ?_, ?_⟩
  · intro b mem v edge
    exact .edge needed (in_inventory mem) (List.mem_append_left _ edge)
  · intro b mem obj live d edge
    have dep : d ∈ objects t.snapshot b := by simpa [objects, live] using edge
    have existsKey := (valid (k, b) mem).2 d dep
    change (!(keys t.index d).isEmpty) = true at existsKey
    obtain ⟨v, keyMem⟩ := List.exists_mem_of_ne_nil _ (by simpa using existsKey :
      keys t.index d ≠ [])
    refine ⟨⟨v, key_iff.mp keyMem⟩, ?_⟩
    intro target r targetMem objectEq
    have mapped : target ∈ (objects t.snapshot b).flatMap (keys t.index) :=
      List.mem_flatMap.mpr ⟨d, dep, key_iff.mpr ⟨r, targetMem, objectEq⟩⟩
    apply Required.edge needed (in_inventory mem)
    by_cases direct : target ∈ b.edges <;> simp [obligation, direct, mapped]

/-- The independent specification must enumerate every authoritative role
with its exact key, object, source interpretation and dependency lists. -/
theorem score_covers {t : Table} {path : String} {certs : Certificates (Witness t)}
    (authoritative : String → Binding → Prop)
    (complete : ∀ k b, authoritative k b → (k, b) ∈ t.rows)
    (ok : score t path certs = true) :
    ∀ k b, authoritative k b → b.subject.owner = path →
      Covered t path certs k ∧ Accurate t.reference b.objectId b.subject := by
  intro k b required owner
  have mem := complete k b required
  obtain ⟨_, _, _, _, _, _, all⟩ := score_sound ok
  have covered := all k (.root (in_inventory mem) owner)
  exact ⟨covered, covered.accurate b mem⟩

/-- An executable role is proved at its live object ID, regardless of
which other obligation keys refer to the same object. -/
theorem score_executable {t : Table} {path : String} {certs : Certificates (Witness t)}
    {k : String} {b : Binding} {f : FunctionSpec}
    (ok : score t path certs = true) (mem : (k, b) ∈ t.rows)
    (owner : b.subject.owner = path) (role : b.subject.role = .executable f) :
    (∃ o, (k, o) ∈ t.inventory ∧ o.kind = .allInputs ∧ o.objectId = b.objectId) ∧
    t.snapshot.get? b.objectId = some (.defn f.translation) ∧
    (∃ args, ValsTy t.snapshot.toProgram args f.domains) ∧
    ∃ src, t.files.get? path = some src ∧ AllInputs t.snapshot b.objectId src f := by
  obtain ⟨_, _, _, _, _, _, all⟩ := score_sound ok
  have proof := (all k (.root (in_inventory mem) owner)).accurate b mem
  obtain ⟨src, obj, file, _, _, _, live, actual⟩ := proof
  rw [role] at actual
  obtain ⟨object, agreement⟩ := actual
  rw [owner] at file
  exact ⟨⟨_, in_inventory mem, by simp [obligation, role, Role.kind], rfl⟩,
    live.trans (congrArg some object), ⟨_, agreement.wellTyped f.exampleInput⟩,
    src, file, agreement⟩

end Noema.Ingest.FormalCoverage.Graph
