import Noema.Rev.Store
import Noema.Coherent
/-!
# The transaction pipeline

Explicit pure stages, each returning a structured report:

1. `problems` (validation): operations well formed, the resulting snapshot is
   well formed, every dependency resolves (to an object of the result or a
   built-in host declaration), `checkSnapshot` passes, required propositions
   exist;
2. `analyse`: touched identities classified (`structural` when the canonical
   encodings agree, `annotation` for notes and evidence, otherwise
   `behavioural`, plus `added`/`removed`), impact sets before and after
   (`Snapshot.affected`), host operations newly referenced;
3. `obligations`: every protected contract, every required proposition, every
   proposition whose dependencies reach a changed identity, and an
   equivalence obligation for every behavioural change (or removal) that is
   not in `authorizedChanges`;
4. `verify`: the `Verifier` runs on each obligation with the submitted
   evidence (or evidence objects of the snapshot); its answer is recorded and
   capped by the evidence's strength (`clamp`), never upgraded;
5. `preview`: all of the above, no state change;
6. `commit`: optimistic concurrency against the branch head, then the
   acceptance gates (`gates`), then one `Store.commitRev`.

`commitOrKeep` is what an API uses: the new store on acceptance, the input
store on rejection (`commit_reject_unchanged`).
-/
namespace Noema

open Store

namespace Txn

/-! ## Validation -/

/-- Identities supplied by the host vocabulary rather than the snapshot. -/
def builtinRef (d : ObjId) : Bool :=
  (Authority.Kind.ofOp d).isSome || d == Authority.FsWriteTy || d == Authority.NetReqTy
    || d == Authority.ToolReqTy

def opProblems : Snapshot → List Op → List Problem
  | _, [] => []
  | s, op :: ops =>
    (if op.target = "" then [Problem.emptyId] else []) ++
    (match op with
     | .remove id => if (s.get? id).isNone then [Problem.removeMissing id] else []
     | .put _ _ => []) ++
    opProblems (op.apply s) ops

private def fullRefProblems (s : Snapshot) : List Problem :=
  s.entries.flatMap fun e =>
    (e.2.deps.filter fun d => !(s.get? d).isSome && !builtinRef d).map (Problem.danglingRef e.1)

def refProblems (s : Snapshot) : List Problem := fullRefProblems s

/-- A successful reverse-index check establishes resolution once per
distinct target. On any negative result the full ordered diagnostic
producer still runs, including repeated edges and their source identities. -/
private def refScan (r : DRep SemObject SemObject.deps) : List Problem :=
  if r.rdeps.toList.all (fun e => (r.objs[e.1]?).isSome || builtinRef e.1) then []
  else fullRefProblems ⟨DepMap.ofRep r⟩

private theorem refScan_eq (r : DRep SemObject SemObject.deps) :
    refScan r = refProblems ⟨DepMap.ofRep r⟩ := by
  unfold refScan
  split
  · next hall =>
    symm
    rw [refProblems, fullRefProblems, List.flatMap_eq_nil_iff]
    rintro ⟨k, o⟩ ho
    rw [List.map_eq_nil_iff, List.filter_eq_nil_iff]
    intro d hd
    have dep : r.rdeps.memB d k = true :=
      (r.inv d k).2 ⟨o, Std.TreeMap.mem_toList_iff_getElem?_eq_some.1 ho, hd⟩
    cases hg : r.rdeps[d]? with
    | none => simp [RTree.memB, hg] at dep
    | some keys =>
      have ok := List.all_eq_true.1 hall (d, keys) (Std.TreeMap.mem_toList_iff_getElem?_eq_some.2 hg)
      change ¬ (!(r.objs[d]?).isSome && !builtinRef d) = true
      change ((r.objs[d]?).isSome || builtinRef d) = true at ok
      cases h : (r.objs[d]?).isSome <;> simp_all
  · rfl

def indexedRefs (s : Snapshot) : List Problem :=
  Quotient.lift refScan (fun a b h => by
    rw [refScan_eq, refScan_eq, show DepMap.ofRep a = DepMap.ofRep b from Quotient.sound h]) s.map

@[csimp] theorem refProblems_indexed : @refProblems = @indexedRefs := by
  funext s
  cases s with
  | mk m =>
    induction m using Quotient.inductionOn with
    | _ r => exact (refScan_eq r).symm

def typeProblems (s : Snapshot) : List Problem :=
  match Check.checkSnapshot s with
  | .ok () => []
  | .error ds => [.typeErrors ds]

/-- A stale inventory names a specific version of a member that the result
does not supply, even if an object with that logical id is present. -/
def inventoryProblems (s : Snapshot) : List Problem :=
  match Coherent.check s with
  | .ok () => []
  | .error reason => [.danglingRef "coherent.inventory" reason]

def propStmt (s : Snapshot) (id : ObjId) : Option PropExpr :=
  match s.get? id with
  | some (.prop p) => some p.stmt
  | _ => none

private def problemsWith (base r : Snapshot) (t : Txn) (typed inventory : List Problem) : List Problem :=
  opProblems base t.ops ++ (if r.WF then [] else [.notWF]) ++ refProblems r ++ typed ++ inventory ++
    (t.requiredProps.filter fun p => !(propStmt r p).isSome).map .requiredMissing

/-- All validation problems of applying `t` to `base` (empty = valid). -/
def problems (base : Snapshot) (t : Txn) : List Problem :=
  let r := applyOps base t.ops
  problemsWith base r t (typeProblems r) (inventoryProblems r)

/-- Every dependency of every object resolves. -/
def RefsResolve (s : Snapshot) : Prop :=
  ∀ k ∈ s.keys, ∀ d ∈ s.depsOf k, (s.get? d).isSome = true ∨ builtinRef d = true

theorem refProblems_nil {s : Snapshot} (h : refProblems s = []) : RefsResolve s := by
  intro k hk d hd
  have hs := (s.get?_isSome_iff k).2 hk
  cases hg : s.get? k with
  | none => rw [hg] at hs; simp at hs
  | some o =>
    have hmem : (k, o) ∈ s.entries := Snapshot.mem_of_get? hg
    have hd' : d ∈ o.deps := by simpa [Snapshot.depsOf, hg] using hd
    unfold refProblems fullRefProblems at h
    rw [List.flatMap_eq_nil_iff] at h
    have he := h (k, o) hmem
    rw [List.map_eq_nil_iff, List.filter_eq_nil_iff] at he
    have := he d hd'
    by_cases h1 : (s.get? d).isSome = true
    · exact .inl h1
    · right; simpa [h1] using this

/-- What a valid transaction guarantees about its result. -/
structure ValidResult (r : Snapshot) (t : Txn) : Prop where
  wf : r.WF
  typed : Check.checkSnapshot r = .ok ()
  coherent : Coherent.check r = .ok ()
  refs : RefsResolve r
  required : ∀ p ∈ t.requiredProps, (propStmt r p).isSome = true

theorem problems_nil {base : Snapshot} {t : Txn} (h : problems base t = []) :
    ValidResult (applyOps base t.ops) t := by
  simp only [problems, problemsWith, List.append_eq_nil_iff] at h
  obtain ⟨⟨⟨⟨⟨_, h2⟩, h3⟩, h4⟩, hi⟩, h5⟩ := h
  refine ⟨?_, ?_, ?_, refProblems_nil h3, ?_⟩
  · by_cases hw : (applyOps base t.ops).WF
    · exact hw
    · simp [hw] at h2
  · unfold typeProblems at h4
    split at h4
    · assumption
    · simp at h4
  · unfold inventoryProblems at hi
    split at hi
    · assumption
    · simp at hi
  · intro p hp
    rw [List.map_eq_nil_iff, List.filter_eq_nil_iff] at h5
    exact Option.isSome_iff_ne_none.2 (by simpa using h5 p hp)

/-! ## Analysis -/

def isAnnotation : SemObject → Bool
  | .note _ _ => true
  | .evidence _ => true
  | _ => false

def classify : Option SemObject → Option SemObject → ChangeClass
  | none, none => .structural
  | none, some _ => .added
  | some _, none => .removed
  | some a, some b =>
    if Hash.sameContent a b then .structural
    else if isAnnotation a && isAnnotation b then .annotation
    else .behavioural

/-- `structural` exactly when the objects are equal (decided on canonical encodings). -/
theorem classify_structural_iff (a b : SemObject) : classify (some a) (some b) = .structural ↔ a = b := by
  simp only [classify]
  by_cases h : Hash.sameContent a b = true
  · have he := (Hash.sameContent_iff a b).1 h
    subst he; simp [h]
  · have hne : a ≠ b := fun he => h ((Hash.sameContent_iff a b).2 he)
    simp only [h, Bool.false_eq_true, ↓reduceIte, hne, iff_false]
    split <;> simp

/-- Host operations referenced anywhere in a snapshot. -/
def hostOpsOf (s : Snapshot) : List EffId := (s.universe.filter Authority.isHostOp).eraseDups

/-- The host operations the objects at `ids` mention (themselves or their dependencies), in identity order. -/
def hostRefsAt (s : Snapshot) (ids : List ObjId) : List EffId :=
  sortedIds ((ids.flatMap fun id => match s.get? id with
    | some o => id :: o.deps
    | none => []).filter Authority.isHostOp)

def analyse (base result : Snapshot) (t : Txn) : Analysis :=
  let cls := t.touched.map fun id => (id, classify (base.get? id) (result.get? id))
  let changed := (cls.filter fun c => c.2 != .structural).map (·.1)
  { classes := cls, changed, affectedOld := base.affected changed,
    affectedNew := result.affected changed,
    newHostOps := (hostRefsAt result t.touched).filter fun op => !base.hasRef op }

/-- **New host operations**: the host operations the result mentions that the base does not, found from the
touched objects alone, when the result differs from the base only at the touched identities. -/
theorem mem_newHostOps {base result : Snapshot} {t : Txn}
    (hu : ∀ k, k ∉ t.touched → base.get? k = result.get? k) {op : EffId} :
    op ∈ (analyse base result t).newHostOps ↔
      Authority.isHostOp op = true ∧ result.hasRef op = true ∧ base.hasRef op = false := by
  simp only [analyse, List.mem_filter, hostRefsAt, mem_sortedIds, List.mem_flatMap, Bool.not_eq_true']
  constructor
  · rintro ⟨⟨⟨id, hid, hm⟩, hh⟩, hb⟩
    refine ⟨hh, ?_, hb⟩
    rw [Snapshot.hasRef_iff]
    cases hg : result.get? id with
    | none => simp [hg] at hm
    | some o =>
      simp only [hg, List.mem_cons] at hm
      rcases hm with rfl | hm
      · exact .inl ⟨o, hg⟩
      · exact .inr ⟨id, o, hg, hm⟩
  · rintro ⟨hh, hr, hb⟩
    refine ⟨⟨?_, hh⟩, hb⟩
    rw [Snapshot.hasRef_iff] at hr
    rcases hr with ⟨o, ho⟩ | ⟨k, o, ho, hd⟩
    · by_cases hk : op ∈ t.touched
      · exact ⟨op, hk, by simp [ho]⟩
      · exfalso
        have : base.hasRef op = true := by
          rw [Snapshot.hasRef_iff]; exact .inl ⟨o, by rw [hu op hk]; exact ho⟩
        rw [hb] at this; simp at this
    · by_cases hk : k ∈ t.touched
      · exact ⟨k, hk, by simp [ho, hd]⟩
      · exfalso
        have : base.hasRef op = true := by
          rw [Snapshot.hasRef_iff]; exact .inr ⟨k, o, by rw [hu k hk]; exact ho, hd⟩
        rw [hb] at this; simp at this

/-! ## Obligations -/

def guardedRole : PropRole → Bool
  | .contract => true
  | .invariant _ => true
  | .property => false

/-- Contracts and invariants of a snapshot. -/
private def guardedRows (rows : List (ObjId × SemObject)) : List PropId :=
  rows.filterMap fun e =>
    match e.2 with
    | .prop p => if guardedRole p.role then some e.1 else none
    | _ => none

def guardedIds (s : Snapshot) : List PropId := guardedRows s.entries

/-- Protected propositions: those the transaction names, plus every contract
and invariant of the base snapshot not explicitly authorized to change. -/
def protectedSet (base : Snapshot) (t : Txn) : List PropId :=
  (t.protectedContracts ++ (guardedIds base).filter fun p => !t.authorizedChanges.contains p).eraseDups

theorem mem_protectedSet {base : Snapshot} {t : Txn} {c : PropId} (h : c ∈ t.protectedContracts) :
    c ∈ protectedSet base t := by
  simp [protectedSet, List.mem_eraseDups, h]

/-- The equivalence an unauthorized change must preserve, when expressible:
observational equivalence of definition bodies, mutual implication of
propositions. -/
def equivStmt : Option SemObject → Option SemObject → Option PropExpr
  | some (.defn a), some (.defn b) => some (.obsEq a.body b.body)
  | some (.prop a), some (.prop b) => some (.and (.imp a.stmt b.stmt) (.imp b.stmt a.stmt))
  | _, _ => none

def equivKey (id : ObjId) : PropId := "equiv:" ++ id

def needsEquiv (t : Txn) (c : ObjId × ChangeClass) : Bool :=
  (c.2 == .behavioural || c.2 == .removed) && !t.authorizedChanges.contains c.1

private def obligationsWith (base result : Snapshot) (t : Txn) (an : Analysis)
    (prot : List PropId) : List TxnObligation :=
  prot.map (fun c => ⟨c, .contract, propStmt result c⟩) ++
  (t.requiredProps.filter fun p => !prot.contains p).map (fun p => ⟨p, .required, propStmt result p⟩) ++
  (an.affectedNew.filter fun p =>
      (propStmt result p).isSome && !prot.contains p && !t.requiredProps.contains p).map
    (fun p => ⟨p, .reverify, propStmt result p⟩) ++
  (an.classes.filter (needsEquiv t)).map
    (fun c => ⟨equivKey c.1, .equivalence c.1, equivStmt (base.get? c.1) (result.get? c.1)⟩)

def obligations (base result : Snapshot) (t : Txn) (an : Analysis) : List TxnObligation :=
  obligationsWith base result t an (protectedSet base t)

/-! ## Verification -/

def VStatus.rank : VStatus → Nat
  | .proven => 3
  | .boundedVerified => 2
  | .runtimeEnforced => 2
  | .assumed => 1
  | .unresolved => 0
  | .disproven => 0

/-- The strongest status a kind of evidence can support. -/
def Evidence.ceiling : Evidence → VStatus
  | .decide _ => .proven
  | .leanTerm _ => .proven
  | .bounded _ _ => .boundedVerified
  | .assume _ => .assumed
  | .rewrite _ => .proven

/-- Cap a verifier answer by the evidence's ceiling (never upgrade). -/
def clamp (e : Evidence) (st : VStatus) : VStatus :=
  if st != .disproven && (VStatus.rank (Evidence.ceiling e)) < VStatus.rank st then Evidence.ceiling e else st

private def evidenceRows (rows : List (ObjId × SemObject)) : List (PropId × Evidence) :=
  rows.filterMap fun e =>
    match e.2 with
    | .evidence d => some (d.prop, d.evidence)
    | _ => none

def snapshotEvidence (s : Snapshot) : List (PropId × Evidence) := evidenceRows s.entries

def verifyOne (V : Verifier) (prog : Program) (ev : List (PropId × Evidence)) (ob : TxnObligation) : Verified :=
  match ob.stmt, ev.lookup ob.key with
  | some st, some e => ⟨ob, clamp e (V.check prog st e).1, (V.check prog st e).2⟩
  | none, _ => ⟨ob, .unresolved, "statement unavailable"⟩
  | some _, none => ⟨ob, .unresolved, "no evidence"⟩

def verify (V : Verifier) (result : Snapshot) (t : Txn) (obs : List TxnObligation) : List Verified :=
  obs.map (verifyOne V result.toProgram (t.evidence ++ snapshotEvidence result))

theorem verifyOne_ob (V : Verifier) (prog : Program) (ev : List (PropId × Evidence)) (ob : TxnObligation) :
    (verifyOne V prog ev ob).ob = ob := by
  unfold verifyOne; split <;> rfl

/-- **No upgrade**: `proven` is recorded only when the obligation is stated,
evidence for it was found, that evidence can support a proof (a decision
procedure, a kernel-checked term or a rewrite certificate) and the verifier
answered `proven`. -/
theorem verify_no_upgrade {V : Verifier} {prog : Program} {ev : List (PropId × Evidence)} {ob : TxnObligation}
    (h : (verifyOne V prog ev ob).status = .proven) :
    ∃ st e, ob.stmt = some st ∧ ev.lookup ob.key = some e ∧ Evidence.ceiling e = .proven ∧
      (V.check prog st e).1 = .proven := by
  unfold verifyOne at h
  split at h
  · next st e hs he =>
    refine ⟨st, e, hs, he, ?_⟩
    simp only [clamp] at h
    split at h
    · next hc =>
      refine ⟨h, ?_⟩
      have : VStatus.rank (Evidence.ceiling e) < VStatus.rank (V.check prog st e).1 := by
        simp at hc; exact hc.2
      rw [h] at this
      exfalso
      generalize (V.check prog st e).1 = x at this
      cases x <;> simp [VStatus.rank] at this
    · next hc =>
      refine ⟨?_, h⟩
      rw [h] at hc
      cases e <;> simp_all [Evidence.ceiling, VStatus.rank]
  · simp at h
  · simp at h

/-- Without evidence an obligation stays `unresolved`. -/
theorem verify_no_evidence {V : Verifier} {prog : Program} {ev : List (PropId × Evidence)} {ob : TxnObligation}
    (h : ev.lookup ob.key = none) : (verifyOne V prog ev ob).status = .unresolved := by
  unfold verifyOne; split
  · next he => rw [h] at he; simp at he
  · rfl
  · rfl

/-! ## Preview -/

def preview (V : Verifier) (base : Snapshot) (t : Txn) : Preview :=
  let r := applyOps base t.ops
  let an := analyse base r t
  let obs := obligations base r t an
  { result := r, diff := diffTouched base r t.touched, problems := problems base t, analysis := an,
    obligations := obs, verified := verify V r t obs }

/-- Every difference between the base and the result lies among the identities the transaction touches. -/
theorem applyOps_diff_touched (base : Snapshot) (t : Txn) (k : ObjId)
    (h : base.get? k ≠ (applyOps base t.ops).get? k) : k ∈ t.touched := by
  by_cases hk : k ∈ t.touched
  · exact hk
  · exfalso
    apply h
    rw [applyOps_get_untouched base t.ops]
    intro op hop e
    exact hk (e ▸ Txn.mem_touched hop)

/-- **The preview's diff is the diff** between the base and the result (found from the touched
identities alone). -/
theorem preview_diff (V : Verifier) (base : Snapshot) (t : Txn) :
    (preview V base t).diff = diff base (applyOps base t.ops) :=
  diffTouched_eq (applyOps_diff_touched base t)

/-! ## Revision-local validation

Only a proof of exact projection membership can supply the rows below.
Validation still consults the full result program and the complete dependency
index. Data with a malformed inventory key cannot disappear from a check. -/

private theorem checkRows (P : Program) (es : List (ObjId × SemObject)) :
    Check.checkEntries P (es.filter validationRow) = Check.checkEntries P es := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    rcases e with ⟨k,o⟩
    rw [List.filter_cons]
    split
    · simp only [Check.checkEntries, ih]
    · next h =>
      have ok : Check.checkObject P k o = .ok () := by
        cases o <;> first | rfl | simp [validationRow] at h
      simp only [Check.checkEntries, ok, ih]

private theorem guardedRows_filter (es : List (ObjId × SemObject)) :
    guardedRows (es.filter validationRow) = guardedRows es := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    rcases e with ⟨k,o⟩
    unfold guardedRows at ih ⊢
    rw [List.filter_cons]
    split
    · simp only [List.filterMap_cons, ih]
    · next h =>
      rw [ih]
      cases o <;> first | rfl | simp [validationRow] at h

private theorem evidenceRows_filter (es : List (ObjId × SemObject)) :
    evidenceRows (es.filter validationRow) = evidenceRows es := by
  induction es with
  | nil => rfl
  | cons e es ih =>
    rcases e with ⟨k,o⟩
    unfold evidenceRows at ih ⊢
    rw [List.filter_cons]
    split
    · simp only [List.filterMap_cons, ih]
    · next h =>
      rw [ih]
      cases o <;> first | rfl | simp [validationRow] at h

private def sealsFrom {s : Snapshot} (v : ValidationView s) : { xs // xs = Coherent.seals s } :=
  ⟨v.val.toList.filter Coherent.isSeal, by
    rw [v.property, List.filter_filter]
    have he : (fun e => Coherent.isSeal e && validationRow e) = Coherent.isSeal := by
      funext e
      rcases e with ⟨k,o⟩
      cases o <;> simp [validationRow]
    rw [he]
    rfl⟩

private theorem sealsFrom_eq {s : Snapshot} (v : ValidationView s) :
    sealsFrom v = ⟨Coherent.seals s, rfl⟩ := Subtype.ext (sealsFrom v).property

private def checkedTypes (s : Snapshot) (v : ValidationView s) : Except (List (ObjId × Check.Diag)) Unit :=
  match Check.checkEntries s.toProgram v.val.toList with
  | [] => .ok ()
  | ds => .error ds

private theorem checkedTypes_eq (s : Snapshot) (v : ValidationView s) :
    checkedTypes s v = Check.checkSnapshot s := by
  simp only [checkedTypes, Check.checkSnapshot, v.property, checkRows]
  rfl

private def protectedView (br : Revision) (t : Txn) : List PropId :=
  (t.protectedContracts ++ (guardedRows br.validation.get.val.toList).filter
      fun p => !t.authorizedChanges.contains p).eraseDups

private theorem protectedView_eq (br : Revision) (t : Txn) :
    protectedView br t = protectedSet br.snapshot t := by
  simp only [protectedView, br.validation.get.property, guardedRows_filter]
  rfl

/-- Proof-indexed validation avoids re-enumerating all stored objects while
preserving every problem, obligation, verdict and the submitted evidence order. -/
def indexedPreview (V : Verifier) (br : Revision) (t : Txn) : Preview :=
  let base := br.snapshot
  let r := applyOps base t.ops
  let v := Selection.refresh br.validation.get r t.touched
    (fun k h => Classical.byContradiction fun ne => h (applyOps_diff_touched base t k ne))
  let typed := match checkedTypes r v with
    | .ok () => []
    | .error ds => [Problem.typeErrors ds]
  let inventory := match Coherent.checkWith r (sealsFrom v) with
    | .ok () => []
    | .error reason => [Problem.danglingRef "coherent.inventory" reason]
  let an := analyse base r t
  let obs := obligationsWith base r t an (protectedView br t)
  let verified := obs.map (verifyOne V r.toProgram (t.evidence ++ evidenceRows v.val.toList))
  { result := r, diff := diffTouched base r t.touched,
    problems := problemsWith base r t typed inventory, analysis := an, obligations := obs, verified }

theorem indexedPreview_eq (V : Verifier) (br : Revision) (t : Txn) :
    indexedPreview V br t = preview V br.snapshot t := by
  have ev (s : Snapshot) (v : ValidationView s) :
      evidenceRows v.val.toList = snapshotEvidence s := by
    rw [v.property, evidenceRows_filter]
    rfl
  simp only [indexedPreview, checkedTypes_eq, sealsFrom_eq, protectedView_eq, ev]
  rfl

/-- Referencing the revision explicitly makes its persistent index available
to both preview and commit. The logical definition is the original preview. -/
private def previewAt (V : Verifier) (br : Revision) (t : Txn) := preview V br.snapshot t

@[csimp] private theorem previewAt_indexed : @previewAt = @indexedPreview :=
  funext fun V => funext fun br => funext fun t => (indexedPreview_eq V br t).symm

/-- Preview against the transaction's base revision (no state change). -/
def previewIn (V : Verifier) (s : Store) (t : Txn) : Except Rejection Preview :=
  match s.getRev t.base with
  | some br => .ok (previewAt V br t)
  | none => .error (.noRevision t.base)

/-! ## Acceptance gates -/

/-- Primitives written by the transaction whose fast path is not admissible. -/
def primRefusals (P : CommitPolicy) (r : Snapshot) (t : Txn) : List (ObjId × String) :=
  Primitive.refusals P.primAccept P.primAttested r t.touched

/-- Each gate: (fails?, rejection).  All must pass. -/
private def gatesWith (P : CommitPolicy) (approvals : List String) (t : Txn) (pv : Preview)
    (prot : List PropId) : List (Bool × Rejection) :=
  [ (!pv.problems.isEmpty, .invalid pv.problems),
    (decide (approvals.length < P.approvalsNeeded), .needsApproval approvals.length P.approvalsNeeded),
    (t.touched.any (fun id => !P.writable t.role id),
      .unauthorizedWrite (t.touched.filter fun id => !P.writable t.role id)),
    (pv.analysis.newHostOps.any (fun op => !P.hostAllowed t.role op),
      .authorityForbidden (pv.analysis.newHostOps.filter fun op => !P.hostAllowed t.role op)),
    (prot.any (fun c => (propStmt pv.result c).isNone),
      .contractRemoved (prot.filter fun c => (propStmt pv.result c).isNone)),
    (pv.verified.any (fun v => v.status == .disproven),
      .disproven ((pv.verified.filter fun v => v.status == .disproven).map (·.ob.key))),
    (pv.verified.any (fun v => v.ob.kind == .contract && !P.contractOk v.status),
      .contractUnverified ((pv.verified.filter fun v => v.ob.kind == .contract && !P.contractOk v.status).map
        fun v => (v.ob.key, v.status))),
    (pv.verified.any (fun v => v.ob.kind.isEquiv && v.status != .proven),
      .unauthorizedChange ((pv.verified.filter fun v => v.ob.kind.isEquiv && v.status != .proven).map
        fun v => (v.ob.key, v.status))),
    (!(primRefusals P pv.result t).isEmpty, .primitiveRefused (primRefusals P pv.result t)) ]

def gates (P : CommitPolicy) (approvals : List String) (t : Txn) (base : Snapshot) (pv : Preview) :
    List (Bool × Rejection) :=
  gatesWith P approvals t pv (protectedSet base t)

def firstFailure (gs : List (Bool × Rejection)) : Option Rejection := (gs.find? (·.1)).map (·.2)

theorem firstFailure_none {gs : List (Bool × Rejection)} (h : firstFailure gs = none) :
    ∀ g ∈ gs, g.1 = false := by
  unfold firstFailure at h
  cases hf : gs.find? (·.1) with
  | some g => rw [hf] at h; simp at h
  | none =>
    intro g hg
    have := List.find?_eq_none.1 hf g hg
    simpa using this

/-- What passing every gate means. -/
structure GatesPass (P : CommitPolicy) (approvals : List String) (t : Txn) (base : Snapshot)
    (pv : Preview) : Prop where
  valid : pv.problems = []
  approved : P.approvalsNeeded ≤ approvals.length
  writable : ∀ id ∈ t.touched, P.writable t.role id = true
  host : ∀ op ∈ pv.analysis.newHostOps, P.hostAllowed t.role op = true
  present : ∀ c ∈ protectedSet base t, (propStmt pv.result c).isSome = true
  notDisproven : ∀ v ∈ pv.verified, v.status ≠ .disproven
  contracts : ∀ v ∈ pv.verified, v.ob.kind = .contract → P.contractOk v.status = true
  equivalences : ∀ v ∈ pv.verified, v.ob.kind.isEquiv = true → v.status = .proven
  primitives : primRefusals P pv.result t = []

theorem gates_pass {P : CommitPolicy} {approvals : List String} {t : Txn} {base : Snapshot} {pv : Preview}
    (h : firstFailure (gates P approvals t base pv) = none) : GatesPass P approvals t base pv := by
  have hg := firstFailure_none h
  simp only [gates, gatesWith, List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at hg
  obtain ⟨g1, g2, g3, g4, g5, g6, g7, g8, g9⟩ := hg
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · simpa using g1
  · simpa using g2
  · intro id hid; simp only [List.any_eq_false] at g3; simpa using g3 id hid
  · intro op hop; simp only [List.any_eq_false] at g4; simpa using g4 op hop
  · intro c hc; simp only [List.any_eq_false] at g5
    exact Option.isSome_iff_ne_none.2 (by simpa using g5 c hc)
  · intro v hv; simp only [List.any_eq_false] at g6; simpa using g6 v hv
  · intro v hv hk; simp only [List.any_eq_false] at g7; simpa [hk] using g7 v hv
  · intro v hv hk; simp only [List.any_eq_false] at g8; simpa [hk] using g8 v hv
  · simpa using g9

/-! ## Commit -/

def summaryOf (vs : List Verified) : List (PropId × VStatus) := vs.map fun v => (v.ob.key, v.status)

/-- The result of a transaction differs from its base revision's snapshot only at the touched ids, and that base
is the first parent of the commit: what `Store.commitRevT` needs to write only those ids. -/
theorem untouched_first {s : Store} {h : RevId} {br : Revision} (hbr : s.getRev h = some br) (t : Txn)
    (ps : List RevId) : ∀ p r, ((h :: ps).filter (· < s.revs.length)).head? = some p → s.revs[p]? = some r →
      ∀ k, k ∉ t.touched → r.snapshot.get? k = (applyOps br.snapshot t.ops).get? k := by
  intro p r hp hr k hk
  have hlt : h < s.revs.length := getRev_lt hbr
  rw [List.filter_cons_of_pos (by simpa using hlt)] at hp
  simp only [List.head?_cons, Option.some.injEq] at hp
  subst hp
  have hrb : r = br := by
    have : s.getRev h = some r := hr
    rw [hbr] at this; exact (Option.some.inj this).symm
  subst hrb
  rw [applyOps_get_untouched]
  intro op hop e
  exact hk (e ▸ Txn.mem_touched hop)

private def gatesAt (P : CommitPolicy) (approvals : List String) (t : Txn)
    (br : Revision) (pv : Preview) := gates P approvals t br.snapshot pv

private def indexedGates (P : CommitPolicy) (approvals : List String) (t : Txn)
    (br : Revision) (pv : Preview) := gatesWith P approvals t pv (protectedView br t)

@[csimp] private theorem gatesAt_indexed : @gatesAt = @indexedGates := by
  funext P a t br pv
  simp only [gatesAt, indexedGates, protectedView_eq, gates]

private def deniedAt (producer : Option String) (br : Revision) (next : Snapshot) :=
  Coherent.denied? producer br.snapshot next

private def indexedDenial (producer : Option String) (br : Revision) (next : Snapshot) :=
  Coherent.deniedWith? producer br.snapshot next (sealsFrom br.validation.get)

@[csimp] private theorem deniedAt_indexed : @deniedAt = @indexedDenial := by
  funext p br s
  unfold deniedAt indexedDenial Coherent.denied?
  exact congrArg (Coherent.deniedWith? p br.snapshot s) (sealsFrom_eq br.validation.get).symm

/-- Producer scope is supplied by the checked integration, never taken from
transaction data, a caller's role, an approval or the list of authorized changes. -/
private def commitUsing (producer : Option String) (V : Verifier) (P : CommitPolicy)
    (approvals : List String) (s : Store) (t : Txn) :
    Except Rejection (Store × RevId) :=
  match s.head t.branch with
  | none => .error (.noBranch t.branch)
  | some h =>
    if t.base = h then
      match hbr : s.getRev h with
      | none => .error (.noRevision h)
      | some br =>
        if t.draft then .error .draft
        else
          let pv := previewAt V br t
          match firstFailure (gatesAt P approvals t br pv) with
          | some r => .error r
          | none =>
            match deniedAt producer br pv.result with
            | some id => .error (.unauthorizedWrite [id])
            | none => .ok (s.commitRevT t.branch (h :: t.extraParents) pv.result
                t.author t.message t.time (summaryOf pv.verified) t.touched (untouched_first hbr t t.extraParents))
    else .error (.conflict h)

/-- Commit with the given approvals (used by `land`). -/
def commitWith (V : Verifier) (P : CommitPolicy) (approvals : List String) (s : Store) (t : Txn) :
    Except Rejection (Store × RevId) :=
  commitUsing none V P approvals s t

/-- Checked producers may replace the seal of their own unit. All validation,
approval and verification requirements of an ordinary direct commit apply. -/
def commitCoherent (unit : String) (V : Verifier) (P : CommitPolicy) (s : Store) (t : Txn) :
    Except Rejection (Store × RevId) :=
  commitUsing (some unit) V P [] s t

/-- Commit without approvals (direct commit). -/
def commit (V : Verifier) (P : CommitPolicy) (s : Store) (t : Txn) : Except Rejection (Store × RevId) :=
  commitWith V P [] s t

/-- The API's view: the new store on acceptance, the same store on rejection. -/
def commitOrKeep (V : Verifier) (P : CommitPolicy) (s : Store) (t : Txn) : Store :=
  match commit V P s t with
  | .ok p => p.1
  | .error _ => s

/-- Inversion of an accepted commit. -/
theorem commitWith_ok {V : Verifier} {P : CommitPolicy} {approvals : List String} {s s' : Store} {t : Txn}
    {id : RevId} (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ br, s.head t.branch = some t.base ∧ s.getRev t.base = some br ∧ t.draft = false ∧
      GatesPass P approvals t br.snapshot (preview V br.snapshot t) ∧
      (s', id) = s.commitRev t.branch (t.base :: t.extraParents) (preview V br.snapshot t).result
        t.author t.message t.time (summaryOf (preview V br.snapshot t).verified) := by
  unfold commitWith commitUsing previewAt gatesAt deniedAt at hc
  split at hc
  · simp at hc
  · next h hh =>
    split at hc
    · next hb =>
      subst hb
      split at hc
      · simp at hc
      · next br hbr =>
        split at hc
        · simp at hc
        · next hd =>
          simp only at hc
          split at hc
          · simp at hc
          · next hf =>
            split at hc
            · simp at hc
            · simp only [Except.ok.injEq] at hc
              have hc' := (Store.commitRevT_eq s t.branch (t.base :: t.extraParents) (preview V br.snapshot t).result
                t.author t.message t.time (summaryOf (preview V br.snapshot t).verified) t.touched _).symm.trans hc
              exact ⟨br, hh, hbr, by simpa using hd, gates_pass hf, hc'.symm⟩
    · simp at hc

/-! ## Commit theorems -/

section
variable {V : Verifier} {P : CommitPolicy} {s s' : Store} {t : Txn} {id : RevId}

/-- Rejection leaves the store the API holds unchanged. -/
theorem commit_reject_unchanged {r : Rejection} (h : commit V P s t = .error r) : commitOrKeep V P s t = s := by
  simp [commitOrKeep, h]

theorem commitOrKeep_accept (h : commit V P s t = .ok (s', id)) : commitOrKeep V P s t = s' := by
  simp [commitOrKeep, h]

/-- **Optimistic concurrency**: a transaction whose base is not the branch head is rejected. -/
theorem conflict_detected {h : RevId} (hh : s.head t.branch = some h) (hne : t.base ≠ h) :
    commitWith V P approvals s t = .error (.conflict h) := by
  simp [commitWith, commitUsing, hh, hne]

/-- Drafts never commit. -/
theorem commit_draft_rejected (hd : t.draft = true) (approvals : List String) :
    ∀ x, commitWith V P approvals s t ≠ .ok x := by
  intro ⟨s', id⟩ hc
  obtain ⟨_, _, _, hnd, _⟩ := commitWith_ok hc
  rw [hd] at hnd; exact Bool.noConfusion hnd

/-- Without approvals a policy that requires them rejects every direct commit. -/
theorem commit_requires_approval (hp : 0 < P.approvalsNeeded) : ∀ x, commit V P s t ≠ .ok x := by
  intro ⟨s', id⟩ hc
  obtain ⟨_, _, _, _, hg, _⟩ := commitWith_ok hc
  have := hg.approved
  simp at this; omega

/-- **Atomicity**: the accepted revision's snapshot is exactly the base
snapshot with every operation applied in order, and it is the new head. -/
theorem commit_atomic (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ br r, s.getRev t.base = some br ∧ s'.getRev id = some r ∧ r.snapshot = applyOps br.snapshot t.ops ∧
      s'.head t.branch = some id := by
  obtain ⟨br, _, hbr, _, _, he⟩ := commitWith_ok hc
  obtain ⟨r, hr, hs, _⟩ := commitRev_get s t.branch (t.base :: t.extraParents) (preview V br.snapshot t).result
    t.author t.message t.time (summaryOf (preview V br.snapshot t).verified)
  rw [← he] at hr
  refine ⟨br, r, hbr, hr, hs, ?_⟩
  have := commitRev_head s t.branch (t.base :: t.extraParents) (preview V br.snapshot t).result
    t.author t.message t.time (summaryOf (preview V br.snapshot t).verified)
  rw [← he] at this
  exact this

/-- **Snapshot reconstruction**: reading the committed id returns exactly the
committed snapshot, with its content id and verification summary. -/
theorem snapshot_reconstruct (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ br r, s.getRev t.base = some br ∧ s'.getRev id = some r ∧
      r.snapshot = (preview V br.snapshot t).result ∧ r.snapId = Hash.snapshotId r.snapshot ∧
      r.info.summary = summaryOf (preview V br.snapshot t).verified ∧ r.parents = t.base :: t.extraParents.filter (· < s.revs.length) := by
  obtain ⟨br, _, hbr, _, _, he⟩ := commitWith_ok hc
  obtain ⟨r, hr, hs, _, hp, hid, hsum⟩ := commitRev_get s t.branch (t.base :: t.extraParents)
    (preview V br.snapshot t).result t.author t.message t.time (summaryOf (preview V br.snapshot t).verified)
  rw [← he] at hr
  refine ⟨br, r, hbr, hr, hs, by rw [hid, hs], hsum, ?_⟩
  rw [hp, List.filter_cons_of_pos (by simpa using getRev_lt hbr)]

/-- **Immutability**: every revision existing before a commit is unchanged after it. -/
theorem commit_immutable (hc : commitWith V P approvals s t = .ok (s', id)) {i : RevId} {r : Revision}
    (hr : s.getRev i = some r) : s'.getRev i = some r := by
  obtain ⟨br, _, _, _, _, he⟩ := commitWith_ok hc
  have := commitRev_immutable s t.branch (t.base :: t.extraParents) (preview V br.snapshot t).result
    t.author t.message t.time (summaryOf (preview V br.snapshot t).verified) hr
  rw [← he] at this; exact this

/-- **Branch isolation**: committing to `t.branch` leaves every other branch pointer unchanged. -/
theorem branch_isolation (hc : commitWith V P approvals s t = .ok (s', id)) {b : String}
    (hb : b ≠ t.branch) : s'.head b = s.head b := by
  obtain ⟨br, _, _, _, _, he⟩ := commitWith_ok hc
  have := commitRev_branch_isolation s t.branch (t.base :: t.extraParents) (preview V br.snapshot t).result
    t.author t.message t.time (summaryOf (preview V br.snapshot t).verified) hb
  rw [← he] at this; exact this

/-- The accepted snapshot passes validation. -/
theorem commit_valid_result (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.getRev id = some r ∧ ValidResult r.snapshot t := by
  obtain ⟨br, r, hbr, hr, hs, _⟩ := commit_atomic hc
  obtain ⟨br', _, hbr', _, hg, _⟩ := commitWith_ok hc
  rw [hbr] at hbr'; cases hbr'
  refine ⟨r, hr, ?_⟩
  rw [hs]
  exact problems_nil hg.valid

/-- **Well-formedness** of the accepted head snapshot. -/
theorem commit_wf (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.getRev id = some r ∧ s'.head t.branch = some id ∧ r.snapshot.WF := by
  obtain ⟨r, hr, hv⟩ := commit_valid_result hc
  obtain ⟨_, _, _, _, _, hh⟩ := commit_atomic hc
  exact ⟨r, hr, hh, hv.wf⟩

/-- **Well-typedness** of the accepted head snapshot's program. -/
theorem commit_welltyped (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.getRev id = some r ∧ s'.head t.branch = some id ∧ r.snapshot.toProgram.WellTyped := by
  obtain ⟨r, hr, hv⟩ := commit_valid_result hc
  obtain ⟨_, _, _, _, _, hh⟩ := commit_atomic hc
  exact ⟨r, hr, hh, Check.checkSnapshot_ok hv.typed⟩

/-- References of the accepted snapshot resolve. -/
theorem commit_refs (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.getRev id = some r ∧ RefsResolve r.snapshot :=
  let ⟨r, hr, hv⟩ := commit_valid_result hc; ⟨r, hr, hv.refs⟩

/-- **Authority**: every identity an accepted transaction writes is writable
by the committer's role (in particular none is in a trusted namespace). -/
theorem commit_authority (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∀ op ∈ t.ops, P.writable t.role op.target = true ∧ trustedNs op.target = false := by
  obtain ⟨_, _, _, _, hg, _⟩ := commitWith_ok hc
  intro op hop
  have hw := hg.writable _ (mem_touched hop)
  refine ⟨hw, ?_⟩
  cases ht : trustedNs op.target
  · rfl
  · rw [trusted_never_writable P t.role ht] at hw; exact absurd hw (by simp)

/-- Newly referenced host operations are allowed for the committer's role. -/
theorem commit_host (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ br, s.getRev t.base = some br ∧
      ∀ op ∈ (preview V br.snapshot t).analysis.newHostOps, P.hostAllowed t.role op = true := by
  obtain ⟨br, _, hbr, _, hg, _⟩ := commitWith_ok hc
  exact ⟨br, hbr, hg.host⟩

theorem mem_summary {vs : List Verified} {v : Verified} (h : v ∈ vs) : (v.ob.key, v.status) ∈ summaryOf vs :=
  List.mem_map.2 ⟨v, h, rfl⟩

/-- **Contracts**: every protected proposition (those named by the
transaction, and every contract/invariant of the base not authorized to
change) has a contract obligation in the accepted revision's verification
summary whose status is not `disproven` and is accepted by the policy. -/
theorem commit_contracts (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ br r, s.getRev t.base = some br ∧ s'.getRev id = some r ∧
      ∀ c ∈ protectedSet br.snapshot t, ∃ st, (c, st) ∈ r.info.summary ∧ st ≠ .disproven ∧
        P.contractOk st = true ∧ (propStmt r.snapshot c).isSome = true := by
  obtain ⟨br, r, hbr, hr, hs, -, hsum, -⟩ := snapshot_reconstruct hc
  obtain ⟨br', _, hbr', _, hg, _⟩ := commitWith_ok hc
  rw [hbr] at hbr'; cases hbr'
  refine ⟨br, r, hbr, hr, fun c hc' => ?_⟩
  let ob : TxnObligation := ⟨c, .contract, propStmt (applyOps br.snapshot t.ops) c⟩
  have hob : ob ∈ (preview V br.snapshot t).obligations := by
    simp only [preview, obligations, obligationsWith, List.mem_append, List.mem_map]
    exact .inl (.inl (.inl ⟨c, hc', rfl⟩))
  let v := verifyOne V (applyOps br.snapshot t.ops).toProgram
    (t.evidence ++ snapshotEvidence (applyOps br.snapshot t.ops)) ob
  have hv : v ∈ (preview V br.snapshot t).verified := by
    simp only [preview, verify]
    exact List.mem_map.2 ⟨ob, hob, rfl⟩
  have hvob : v.ob = ob := verifyOne_ob _ _ _ _
  have hok := hg.contracts v hv (by rw [hvob])
  refine ⟨v.status, ?_, contractOk_not_disproven hok, hok, ?_⟩
  · rw [hsum]; have := mem_summary hv; rwa [hvob] at this
  · rw [hs]; exact hg.present c hc'

/-- Corollary for the contracts the transaction names explicitly. -/
theorem commit_protected (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ r, s'.getRev id = some r ∧
      ∀ c ∈ t.protectedContracts, ∃ st, (c, st) ∈ r.info.summary ∧ st ≠ .disproven ∧ P.contractOk st = true := by
  obtain ⟨br, r, _, hr, h⟩ := commit_contracts hc
  exact ⟨r, hr, fun c hc' => let ⟨st, h1, h2, h3, _⟩ := h c (mem_protectedSet hc'); ⟨st, h1, h2, h3⟩⟩

/-- **Unauthorized behavioural changes need a proven equivalence**: every
touched identity whose object changed behaviourally (or was removed) and is
not in `authorizedChanges` has a `proven` equivalence obligation in the
accepted revision's summary. -/
theorem commit_equivalence (hc : commitWith V P approvals s t = .ok (s', id)) :
    ∃ br r, s.getRev t.base = some br ∧ s'.getRev id = some r ∧
      ∀ c ∈ (preview V br.snapshot t).analysis.classes, needsEquiv t c = true →
        (equivKey c.1, VStatus.proven) ∈ r.info.summary := by
  obtain ⟨br, r, hbr, hr, -, -, hsum, -⟩ := snapshot_reconstruct hc
  obtain ⟨br', _, hbr', _, hg, _⟩ := commitWith_ok hc
  rw [hbr] at hbr'; cases hbr'
  refine ⟨br, r, hbr, hr, fun c hcm hne => ?_⟩
  let res := applyOps br.snapshot t.ops
  let ob : TxnObligation := ⟨equivKey c.1, .equivalence c.1, equivStmt (br.snapshot.get? c.1) (res.get? c.1)⟩
  have hob : ob ∈ (preview V br.snapshot t).obligations := by
    simp only [preview, obligations, obligationsWith, List.mem_append, List.mem_map]
    exact .inr ⟨c, List.mem_filter.2 ⟨hcm, hne⟩, rfl⟩
  let v := verifyOne V res.toProgram (t.evidence ++ snapshotEvidence res) ob
  have hv : v ∈ (preview V br.snapshot t).verified := by
    simp only [preview, verify]
    exact List.mem_map.2 ⟨ob, hob, rfl⟩
  have hvob : v.ob = ob := verifyOne_ob _ _ _ _
  have hp := hg.equivalences v hv (by rw [hvob]; rfl)
  rw [hsum]
  have := mem_summary hv
  rwa [hvob, hp] at this

/-- Accepted commits preserve the store invariant. -/
theorem commit_valid (hv : s.Valid) (hc : commitWith V P approvals s t = .ok (s', id)) : s'.Valid := by
  obtain ⟨br, _, _, _, hg, he⟩ := commitWith_ok hc
  have hw : (preview V br.snapshot t).result.WF := (problems_nil hg.valid).wf
  have := commitRev_valid hv t.branch (t.base :: t.extraParents) hw t.author t.message t.time
    (summaryOf (preview V br.snapshot t).verified)
  rw [← he] at this; exact this

end

/-! ## Rollback -/

/-- A transaction restoring branch `b` to the snapshot of revision `target`:
its operations are the object-level difference from the current head.  It
goes through the same pipeline (authority, contracts) as any commit. -/
def rollbackTxn (s : Store) (b : String) (target : RevId) (author role : String) (time : Nat) :
    Except Rejection Txn :=
  match s.head b with
  | none => .error (.noBranch b)
  | some h =>
    match s.getRev h, s.getRev target with
    | some hr, some tr =>
      .ok { branch := b, base := h, ops := diffOps hr.snapshot tr.snapshot, author, role, time,
            message := "rollback to revision " ++ toString target,
            authorizedChanges := changedIds hr.snapshot tr.snapshot }
    | none, _ => .error (.noRevision h)
    | _, none => .error (.noRevision target)

/-- **Rollback**: an accepted rollback creates a new revision whose snapshot
equals the target revision's snapshot. -/
theorem rollback_snapshot {V : Verifier} {P : CommitPolicy} {s s' : Store} {b : String} {target : RevId}
    {author role : String} {time : Nat} {t : Txn} {id : RevId} (hv : s.Valid)
    (ht : rollbackTxn s b target author role time = .ok t) (hc : commit V P s t = .ok (s', id)) :
    ∃ r tr, s'.getRev id = some r ∧ s.getRev target = some tr ∧ r.snapshot = tr.snapshot ∧
      id = s.revs.length := by
  obtain ⟨br, r, hbr, hr, hs, _⟩ := commit_atomic hc
  obtain ⟨_, _, _, _, _, he⟩ := commitWith_ok hc
  unfold rollbackTxn at ht
  split at ht
  · simp at ht
  · next h _ =>
    split at ht
    · next hr' tr hhr htr =>
      simp only [Except.ok.injEq] at ht
      subst ht
      simp only at hbr hs
      rw [hhr] at hbr; cases hbr
      refine ⟨r, tr, hr, htr, ?_, ?_⟩
      · rw [hs]; exact applyOps_diffOps (hv.wf _ _ hhr) (hv.wf _ _ htr)
      · have := congrArg Prod.snd he; simpa [commitRev] using this
    · simp at ht
    · simp at ht

end Txn
end Noema
